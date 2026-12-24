import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../design_system/widgets/album_playlist_cards.dart';
import '../../design_system/widgets/viewport_lazy.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artwork_color_service.dart';
import '../../services/artist_service.dart';
import '../../services/motion_artwork_service.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../services/zen_player.dart' show AudioPlayer;
import '../../utils/media_normalizer.dart';
import 'album_screen.dart';
import 'artist_surface.dart';
import 'release_page_motion.dart';

/* ------------------------------------------------------------------ */
/*  Shared sizes & colours                                              */
/* ------------------------------------------------------------------ */
// Geometry measured against the 720px-wide reference, normalized to 360.
// Scale for phone widths, with a cap so tablets do not get oversized artwork.
double _artistUnit(BuildContext context, double value) =>
    value *
    (MediaQuery.sizeOf(context).width / 360).clamp(.85, 1.25).toDouble();

double _artistTextRoom(BuildContext context, double size, int lines) =>
    MediaQuery.textScalerOf(context).scale(_artistUnit(context, size)) *
    1.25 *
    lines;
const int _kStackSongs = 5;
const int _kSheetSongs = 50;

/// Apple Music rose.
const Color _kRose = Color(0xFFFF375F);

/// Apple-style continuous (squircle) corners.
ShapeBorder _sq(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r * 2),
      side: side,
    );

/* ------------------------------------------------------------------ */
/*  Motion primitives                                                   */
/* ------------------------------------------------------------------ */
const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 38);
const _kReveal = SpringDescription(mass: 1, stiffness: 170, damping: 26);

/// Squishy press feedback.
class _Press extends StatefulWidget {
  const _Press({required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  void _to(double v) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
      return;
    }
    final velocity = _c.velocity;
    _c.animateWith(SpringSimulation(_kPress, _c.value, v, velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _to(widget.scale),
    onTapUp: (_) => _to(1),
    onTapCancel: () => _to(1),
    onTap: widget.onTap,
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _c.value, child: child),
    ),
  );
}

/// One soft fade + small rise on page open.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    void go() => _c.animateWith(SpringSimulation(_kReveal, 0, 1, 0));
    if (widget.delay == Duration.zero) {
      go();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) go();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? widget.child
      : AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, child) => Opacity(
            opacity: _c.value.clamp(0.0, 1.0).toDouble(),
            child: Transform.translate(
              offset: Offset(0, (1 - _c.value) * 14),
              child: child,
            ),
          ),
        );
}

/// Horizontal shelf settles on a card with a spring.
class _SnapPhysics extends ScrollPhysics {
  const _SnapPhysics({super.parent, required this.itemExtent});
  final double itemExtent;

  @override
  _SnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapPhysics(parent: buildParent(ancestor), itemExtent: itemExtent);

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 120,
    ratio: 1.05,
  );

  @override
  Simulation? createBallisticSimulation(ScrollMetrics m, double velocity) {
    if ((velocity <= 0 && m.pixels <= m.minScrollExtent) ||
        (velocity >= 0 && m.pixels >= m.maxScrollExtent)) {
      return super.createBallisticSimulation(m, velocity);
    }
    final page = m.pixels / itemExtent;
    final tol = toleranceFor(m).velocity;
    final t = velocity < -tol
        ? page.floorToDouble()
        : velocity > tol
        ? page.ceilToDouble()
        : page.roundToDouble();
    final target = (t * itemExtent)
        .clamp(m.minScrollExtent, m.maxScrollExtent)
        .toDouble();
    if ((target - m.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      m.pixels,
      target,
      velocity,
      tolerance: toleranceFor(m),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/* ------------------------------------------------------------------ */
/*  Small widgets                                                       */
/* ------------------------------------------------------------------ */
class _Img extends StatelessWidget {
  const _Img(
    this.url, {
    this.radius = 6.0,
    this.circular = false,
    this.fallbackVideoId,
    this.targetSize = 400,
  });
  final String url;
  final double radius;
  final bool circular;
  final String? fallbackVideoId;
  final int targetSize;

  @override
  Widget build(BuildContext context) {
    final img = ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: targetSize,
      isArtistAvatar: circular,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 160),
      errorWidget: Container(
        color: ArtworkColorService.instance.colorForKey(url),
        child: Icon(
          circular ? CupertinoIcons.person_fill : CupertinoIcons.music_note,
          color: AppColors.textTertiary,
        ),
      ),
    );
    if (circular) return ClipOval(child: img);
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: img);
  }
}

typedef _Eq = EqualizerBars;

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) =>
        Opacity(opacity: 0.35 + 0.35 * _c.value, child: child),
    child: Column(
      children: List.generate(
        4,
        (i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: Colors.white24,
                  shape: _sq(8),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 12,
                      width: 150 + (i % 3) * 30.0,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 10,
                      width: 90,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ArtistSheetEntry {
  const _ArtistSheetEntry({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    required this.onTap,
    this.circular = false,
    this.isVideo = false,
  });
  final String title;
  final String subtitle;
  final String coverUrl;
  final VoidCallback onTap;
  final bool circular;
  final bool isVideo;
}

class ArtistSectionHeader extends StatelessWidget {
  const ArtistSectionHeader(this.title, {super.key, this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.fromLTRB(
        _artistUnit(context, 17),
        _artistUnit(context, 23),
        _artistUnit(context, 17),
        _artistUnit(context, 9),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: 'SF Pro Display',
                      fontSize: _artistUnit(context, 18.25),
                      fontWeight: FontWeight.w700,
                      shadows: [
                        Shadow(
                          color: Colors.white,
                          offset: Offset(_artistUnit(context, .34), 0),
                        ),
                      ],
                      letterSpacing: _artistUnit(context, -.2),
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  Padding(
                    padding: EdgeInsets.only(left: _artistUnit(context, 3)),
                    child: Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: _artistUnit(context, 16),
                      shadows: const [
                        Shadow(color: Colors.white, offset: Offset(.55, 0)),
                      ],
                      color: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    if (onSeeAll != null) {
      return _Press(scale: 0.985, onTap: onSeeAll, child: row);
    }
    return row;
  }
}

/// One optical material for the artist controls; the foreground remains sharp.
class _HeroGlassCircle extends StatelessWidget {
  const _HeroGlassCircle({
    required this.icon,
    required this.label,
    required this.onTap,
    this.diameter = 40,
    this.iconSize = 20,
    this.iconColor,
    this.filledWhite = false,
    this.enabled = true,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double diameter, iconSize;
  final Color? iconColor;
  final bool filledWhite;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final d = _artistUnit(context, diameter);
    final glyph = _artistUnit(context, iconSize);
    final foreground = filledWhite
        ? const Color(0xff3e393a)
        : iconColor ?? Colors.white;
    final color = enabled ? foreground : foreground.withValues(alpha: .55);
    final Widget symbol;
    if (icon == CupertinoIcons.info_circle) {
      symbol = SFIcon(
        SFIcons.sf_info,
        key: ValueKey(icon),
        fontSize: _artistUnit(context, 15),
        color: color,
      );
    } else if (icon.fontFamilyFallback?.firstOrNull == 'sf2') {
      symbol = SFIcon(icon, key: ValueKey(icon), fontSize: glyph, color: color);
    } else {
      symbol = Icon(icon, key: ValueKey(icon), size: glyph, color: color);
    }
    final content = Center(
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
        child: symbol,
      ),
    );
    return Semantics(
      button: true,
      label: label,
      enabled: enabled,
      child: _Press(
        scale: reduce ? 1 : .95,
        onTap: enabled ? onTap : null,
        child: SizedBox.square(
          dimension: math.max(44.0, d),
          child: Center(
            child: Container(
              width: d,
              height: d,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: filledWhite
                    ? Colors.white.withValues(alpha: enabled ? 1 : .48)
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: diameter < 30 ? .04 : .11,
                    ),
                    blurRadius: _artistUnit(context, 3.5),
                    offset: Offset(0, _artistUnit(context, 1.5)),
                  ),
                ],
              ),
              child: filledWhite ? content : ArtistGlass(child: content),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArtistNavButton extends StatelessWidget {
  const _ArtistNavButton(this.icon, this.label, this.tap);
  final IconData icon;
  final String label;
  final VoidCallback tap;

  @override
  Widget build(BuildContext context) {
    final d = _artistUnit(context, 32);
    return Semantics(
      button: true,
      label: label,
      child: _Press(
        onTap: tap,
        child: SizedBox.square(
          dimension: d,
          child: AppleGlass(
            borderRadius: BorderRadius.circular(d / 2),
            shadow: false,
            child: Center(
              child: Icon(
                icon,
                size: _artistUnit(context, 17),
                color: LiquidGlassController.instance.headerForeground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionCircle extends StatelessWidget {
  const _ActionCircle({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _HeroGlassCircle(
    icon: icon,
    onTap: onTap,
    label: icon == CupertinoIcons.info_circle
        ? 'Artist information'
        : 'Shuffle artist',
  );
}

/// Star presentation for the existing follow/unfollow action.
class _FollowCircle extends StatelessWidget {
  const _FollowCircle({required this.following, required this.onTap});
  final bool following;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconPressRipple(
    child: _HeroGlassCircle(
      icon: following ? SFIcons.sf_star_fill : SFIcons.sf_star,
      label: following ? 'Remove favourite artist' : 'Favourite artist',
      iconSize: 17,
      iconColor: following ? const Color(0xFFE11D48) : Colors.white,
      onTap: onTap,
    ),
  );
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.onTap, this.enabled = true});
  final bool enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _HeroGlassCircle(
    icon: SFIcons.sf_play_fill,
    label: 'Play artist',
    diameter: 61,
    iconSize: 30,
    filledWhite: true,
    enabled: enabled,
    onTap: onTap,
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.circular = false,
    this.albumPlaylistArtwork = true,
  });
  final String url, title, subtitle;
  final VoidCallback onTap;
  final bool circular, albumPlaylistArtwork;

  @override
  Widget build(BuildContext context) {
    final classic =
        albumPlaylistArtwork &&
        !circular &&
        AlbumPlaylistCards.classic(context);
    final cover = _Img(
      url,
      circular: circular,
      radius: classic ? AlbumPlaylistCards.radius : _artistUnit(context, 4),
      targetSize: circular ? 256 : 400,
    );
    final align = circular ? TextAlign.center : TextAlign.start;
    return _Press(
      onTap: onTap,
      scale: .975,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: circular
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: classic ? AlbumPlaylistCards.outline(cover) : cover,
          ),
          SizedBox(height: _artistUnit(context, circular ? 6 : 5.5)),
          Text(
            title,
            maxLines: circular ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: TextStyle(
              color: Colors.white,
              fontSize: _artistUnit(context, circular ? 12 : 11.3),
              fontFamily: circular ? null : 'SF Pro',
              height: 1.2,
              fontWeight: circular ? FontWeight.w400 : FontWeight.w500,
              letterSpacing: circular ? -.1 : -0.15,
            ),
          ),
          if (!circular && subtitle.trim().isNotEmpty)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro',
                color: const Color(0xE6FFFFFF),
                fontSize: _artistUnit(context, 11.2),
                fontWeight: FontWeight.w400,
                letterSpacing: -0.15,
                height: 1.2,
              ),
            ),
        ],
      ),
    );
  }
}

/// Album/playlist shelves show two complete covers and a peek at the third.
/// Related artists show three complete smaller portraits and a peek at the fourth.
class _Shelf extends StatelessWidget {
  const _Shelf({
    super.key,
    required this.count,
    required this.builder,
    this.people = false,
    this.albumPlaylistArtwork = true,
  });
  final int count;
  final Widget Function(int) builder;
  final bool people, albumPlaylistArtwork;

  @override
  Widget build(BuildContext context) {
    final classic =
        albumPlaylistArtwork && !people && AlbumPlaylistCards.classic(context);
    final margin = classic
        ? AlbumPlaylistCards.gutter
        : _artistUnit(context, 17);
    final gap = classic ? AlbumPlaylistCards.gap : _artistUnit(context, 10);
    final width = classic
        ? AlbumPlaylistCards.square(MediaQuery.sizeOf(context).width)
        : _artistUnit(context, people ? 94 : 146);
    final extent = width + gap;
    final labels = people
        ? _artistTextRoom(context, 12, 2)
        : _artistTextRoom(context, 12.5, 1) + _artistTextRoom(context, 11.5, 1);
    return SizedBox(
      height:
          width +
          labels +
          _artistUnit(context, people || !albumPlaylistArtwork ? 18 : 7),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        // ignore: deprecated_member_use
        cacheExtent: 0,
        addAutomaticKeepAlives: false,
        padding: EdgeInsets.only(
          left: margin,
          right: math.max(0.0, margin - gap),
        ),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: extent,
        ),
        itemExtent: extent,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: EdgeInsets.only(right: gap),
          child: ViewportLazy(
            key: ValueKey('artist-row-$i'),
            width: width,
            height: width + labels,
            borderRadius: people ? width / 2 : 10,
            builder: (_) => builder(i),
          ),
        ),
      ),
    );
  }
}

class ArtistVideoCard extends StatelessWidget {
  const ArtistVideoCard({
    super.key,
    required this.track,
    required this.onTap,
    this.fallbackYear,
    this.showArtist = false,
  });
  final Track track;
  final VoidCallback onTap;
  final String? fallbackYear;
  final bool showArtist;

  @override
  Widget build(BuildContext context) {
    final displayYear =
        MediaNormalizer.cleanYear(track.year) ??
        MediaNormalizer.cleanYear(fallbackYear) ??
        '';
    final detail = showArtist ? track.displayArtists : displayYear;

    final cleanTitle = MediaNormalizer.cleanVideoTitle(
      track.title,
      knownArtists: track.artist,
    );

    return _Press(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: _Img(
              track.coverUrl,
              radius: _artistUnit(context, 4),
              fallbackVideoId: track.id,
              targetSize: 720,
            ),
          ),
          SizedBox(height: _artistUnit(context, 5)),
          Text(
            cleanTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: _artistUnit(context, 12.5),
              height: 1.25,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
            ),
          ),
          if (detail.isNotEmpty) ...[
            SizedBox(height: _artistUnit(context, 1)),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .70),
                fontSize: _artistUnit(context, 11.5),
                height: 1.25,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ArtistVideoShelf extends StatelessWidget {
  const ArtistVideoShelf({
    super.key,
    required this.count,
    required this.builder,
  });
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final margin = _artistUnit(context, 17);
    final gap = _artistUnit(context, 10);
    final cw = _artistUnit(context, 302);
    final ext = cw + gap;
    final shelfH =
        cw * 9 / 16 +
        _artistTextRoom(context, 12.5, 1) +
        _artistTextRoom(context, 11.5, 1) +
        _artistUnit(context, 18);
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        // ignore: deprecated_member_use
        cacheExtent: 0,
        addAutomaticKeepAlives: false,
        padding: EdgeInsets.only(
          left: margin,
          right: math.max(0.0, margin - gap),
        ),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: EdgeInsets.only(right: gap),
          child: ViewportLazy(
            key: ValueKey('artist-video-$i'),
            width: cw,
            height: shelfH,
            borderRadius: 10,
            builder: (_) => builder(i),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Songs: row, paged "stack", and the See All sheet                    */
/* ------------------------------------------------------------------ */
class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.track,
    required this.current,
    required this.playing,
    required this.onTap,
    this.showDivider = true,
    this.leftPad = 17,
    this.rightPad = 8,
  });
  final Track track;
  final bool current, playing, showDivider;
  final VoidCallback onTap;
  final double leftPad, rightPad;

  @override
  Widget build(BuildContext context) {
    final coverSize = _artistUnit(context, 40);
    final gap = _artistUnit(context, 10.5);
    final left = _artistUnit(context, leftPad);
    final right = _artistUnit(context, rightPad);
    final radius = _artistUnit(context, 4);
    final rowHeight = math.max(
      coverSize + _artistUnit(context, 8),
      _artistTextRoom(context, 14, 1) + _artistTextRoom(context, 11.5, 1) + 4,
    );
    final cleanYear = MediaNormalizer.cleanYear(track.year);
    final metadata = [
      if (track.album.trim().isNotEmpty &&
          !MediaNormalizer.isMetadataNoise(track.album))
        track.album,
      if (cleanYear != null && cleanYear.isNotEmpty) cleanYear,
    ].join(' · ');
    return _Press(
      scale: 0.98,
      onTap: onTap,
      child: SizedBox(
        height: rowHeight,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(left: left, right: right),
              child: Row(
                children: [
                  SizedBox(
                    width: coverSize,
                    height: coverSize,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Img(track.coverUrl, radius: radius, targetSize: 160),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: current ? 1 : 0,
                          child: Container(
                            decoration: ShapeDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(radius),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: current ? _Eq(playing: playing) : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            color: current ? _kRose : Colors.white,
                            fontSize: _artistUnit(context, 13.8),
                            fontWeight: FontWeight.w400,
                            letterSpacing: -0.32,
                            height: 1.25,
                          ),
                          child: Text(
                            MediaNormalizer.cleanCompactTitle(track.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (metadata.isNotEmpty)
                          Text(
                            metadata,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              color: const Color(0xDDFFFFFF),
                              fontSize: _artistUnit(context, 11.6),
                              fontWeight: FontWeight.w400,
                              letterSpacing: -0.15,
                              height: 1.25,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconPressRipple(
                    child: _Press(
                      scale: 0.95,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ZenDropdown.showTrackMenu(context: context, track: track);
                      },
                      child: SizedBox(
                        width: math.max(36.0, _artistUnit(context, 24)),
                        height: rowHeight,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: _artistUnit(context, 5),
                            ),
                            child: Icon(
                              CupertinoIcons.ellipsis_vertical,
                              color: Colors.white.withValues(alpha: .92),
                              size: _artistUnit(context, 16),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (showDivider)
              Positioned(
                left: left + coverSize + gap,
                right: right,
                bottom: 0,
                child: Container(
                  height: 0.5,
                  color: Colors.white.withValues(alpha: .23),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Top five tracks in a vertical list; See All retains the existing full queue.
class _TopSongsStack extends StatelessWidget {
  const _TopSongsStack({
    required this.songs,
    required this.curId,
    required this.isPlaying,
    required this.onPlay,
  });
  final List<Track> songs;
  final String? curId;
  final bool isPlaying;
  final void Function(int) onPlay;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < songs.length; i++)
        _SongRow(
          track: songs[i],
          showDivider: i + 1 < songs.length,
          current: curId == songs[i].id,
          playing: curId == songs[i].id && isPlaying,
          leftPad: 17,
          rightPad: 8,
          onTap: () => onPlay(i),
        ),
    ],
  );
}

/// A short, vertical selection from the existing catalogue. No network calls.
class ArtistTopAlbums extends StatelessWidget {
  const ArtistTopAlbums({
    super.key,
    required this.albums,
    required this.songs,
    required this.onOpen,
  });

  final List<ArtistReleaseItem> albums;
  final List<Track> songs;
  final ValueChanged<ArtistReleaseItem> onOpen;

  // Use the order of the artist's top songs, falling back to catalogue order.
  // Keep the original objects so each row opens the correct release.
  List<({ArtistReleaseItem album, String title, String detail})> _selection() {
    final byId = <String, ArtistReleaseItem>{};
    final byTitle = <String, ArtistReleaseItem>{};
    final titles = <ArtistReleaseItem, String>{};
    for (final album in albums) {
      if (album.type.toLowerCase() != 'album' ||
          AlbumResolver.isSingleReleaseTitle(album.title)) {
        continue;
      }
      final title = MediaNormalizer.cleanAlbumTitle(album.title);
      final key = title.toLowerCase();
      if (key.isEmpty || key == 'single') continue;
      final id = album.browseId?.trim() ?? '';
      if (id.isNotEmpty) byId.putIfAbsent(id, () => album);
      byTitle.putIfAbsent(key, () => album);
      titles[album] = title;
    }
    final picks = <({ArtistReleaseItem album, String title, String detail})>[];
    final usedTitles = <String>{};
    final usedIds = <String>{};
    void add(ArtistReleaseItem album, [Track? song]) {
      final title = titles[album]!;
      final id = album.browseId?.trim() ?? '';
      if (usedTitles.contains(title.toLowerCase()) ||
          (id.isNotEmpty && usedIds.contains(id))) {
        return;
      }
      usedTitles.add(title.toLowerCase());
      if (id.isNotEmpty) usedIds.add(id);
      final year = MediaNormalizer.cleanYear(album.year) ?? '';
      final track = song?.compactTitle.trim() ?? '';
      final detail = [
        if (year.isNotEmpty) year,
        if (track.isNotEmpty) 'Includes “$track”',
      ].join(' · ');
      picks.add((
        album: album,
        title: title,
        detail: detail.isEmpty ? 'Album' : detail,
      ));
    }

    for (final song in songs) {
      if (song.isVideo) continue;
      final album =
          byId[song.albumBrowseId?.trim()] ??
          byTitle[MediaNormalizer.cleanAlbumTitle(song.album).toLowerCase()];
      if (album != null) add(album, song);
      if (picks.length == 3) return picks;
    }
    for (final album in byTitle.values) {
      add(album);
      if (picks.length == 3) break;
    }
    return picks;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _selection();
    if (rows.isEmpty) return const SizedBox.shrink();
    double u(double value) => _artistUnit(context, value);
    return Column(
      children: [
        SizedBox(height: u(3)),
        const ArtistSectionHeader('Top Albums'),
        SizedBox(height: u(1.5)),
        for (final (i, row) in rows.indexed)
          Semantics(
            button: true,
            child: _Press(
              scale: .985,
              onTap: () => onOpen(row.album),
              child: Padding(
                padding: EdgeInsets.only(left: u(17), right: u(6)),
                child: Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: u(7)),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: u(86),
                            child: _Img(
                              row.album.coverUrl,
                              radius: u(4),
                              targetSize: 320,
                            ),
                          ),
                          SizedBox(width: u(11)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontSize: u(12.8),
                                    height: 1.24,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: -.2,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  row.detail,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontSize: u(11.2),
                                    height: 1.35,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: -.12,
                                    color: const Color(0xf2ffffff),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: u(5)),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: u(16),
                            color: Colors.white,
                            shadows: const [
                              Shadow(
                                color: Colors.white,
                                offset: Offset(.55, 0),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (i + 1 < rows.length)
                      Positioned(
                        left: u(97),
                        right: u(20),
                        bottom: 0,
                        child: const ColoredBox(
                          color: Color(0x44ffffff),
                          child: SizedBox(height: .5),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        SizedBox(height: u(3)),
      ],
    );
  }
}

/// The featured release is a lightly tinted card, not a dark toolbar lens.
/// Its two independent actions share the existing album/library services.
class _LatestRelease extends StatelessWidget {
  const _LatestRelease({
    required this.release,
    required this.saved,
    required this.onTap,
    required this.onToggleSaved,
  });
  final _Release release;
  final bool saved;
  final VoidCallback onTap, onToggleSaved;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      _artistUnit(context, 17),
      _artistUnit(context, 4),
      _artistUnit(context, 17),
      0,
    ),
    child: ArtistGlass(
      card: true,
      radius: _artistUnit(context, 20),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: _artistUnit(context, 11),
          vertical: _artistUnit(context, 13.5),
        ),
        child: Row(
          children: [
            Expanded(
              child: _Press(
                scale: .98,
                onTap: onTap,
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: _artistUnit(context, 74.5),
                      child: _Img(
                        release.cover,
                        radius: _artistUnit(context, 7),
                        targetSize: 256,
                      ),
                    ),
                    SizedBox(width: _artistUnit(context, 10.5)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (release.year.trim().isNotEmpty)
                            Text(
                              release.year,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: _artistUnit(context, 9.7),
                                fontWeight: FontWeight.w400,
                                height: 1.2,
                                color: const Color(0xEEFFFFFF),
                              ),
                            ),
                          Text(
                            release.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: _artistUnit(context, 13.2),
                              height: 1.24,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.25,
                            ),
                          ),
                          Text(
                            release.type,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _artistUnit(context, 11.3),
                              fontWeight: FontWeight.w400,
                              height: 1.25,
                              color: const Color(0xEEFFFFFF),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox.square(
              dimension: math.max(44.0, _artistUnit(context, 28)),
              child: Center(
                child: _HeroGlassCircle(
                  icon: saved ? CupertinoIcons.check_mark : CupertinoIcons.add,
                  label: saved
                      ? 'Remove release from library'
                      : 'Add release to library',
                  onTap: onToggleSaved,
                  diameter: 28,
                  iconSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/* ------------------------------------------------------------------ */
/*  About                                                               */
/* ------------------------------------------------------------------ */
class _Link {
  const _Link(this.label, this.url);
  final String label, url;
}

class _ParsedBio {
  const _ParsedBio(this.text, this.links);
  final String text;
  final List<_Link> links;
}

/// Splits raw bio text into clean prose + real, tappable source links
/// (so "From Wikipedia (https://…)" never shows up as dead text).
_ParsedBio _parseBio(String raw, String name) {
  if (raw.trim().isEmpty) return const _ParsedBio('', []);
  final urlRe = RegExp(r'https?://[^\s\)\]>"]+');
  final urls = urlRe
      .allMatches(raw)
      .map((m) => m.group(0)!.replaceAll(RegExp(r'[.,;]+$'), ''))
      .toList();
  final mentionsWiki = RegExp('wikipedia', caseSensitive: false).hasMatch(raw);

  var text = raw.replaceAll(
    RegExp(r'\s*From Wikipedia[\s\S]*$', caseSensitive: false),
    '',
  );
  text = text
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</?(?:i|em|b|strong|p)>', caseSensitive: false), '')
      .replaceAll(urlRe, '')
      .replaceAll(RegExp(r'\(\s*\)'), '')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();

  String? wiki, cc;
  for (final u in urls) {
    if (wiki == null && u.contains('wikipedia.org')) wiki = u;
    if (cc == null && u.contains('creativecommons.org')) cc = u;
  }
  if (wiki == null && mentionsWiki) {
    wiki =
        'https://en.wikipedia.org/w/index.php?search=${Uri.encodeQueryComponent(name)}';
  }
  return _ParsedBio(text, [
    if (wiki != null) _Link('Wikipedia', wiki),
    if (cc != null) _Link('CC BY-SA 3.0', cc),
  ]);
}

Future<void> _openUrl(String url) async {
  HapticFeedback.selectionClick();
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.link});
  final _Link link;

  @override
  Widget build(BuildContext context) => _Press(
    scale: MediaQuery.disableAnimationsOf(context) ? 1 : .95,
    onTap: () => _openUrl(link.url),
    child: AppleGlass(
      borderRadius: BorderRadius.circular(20),
      shadow: false,
      tint: const Color(0x55FFFFFF),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: ListenableBuilder(
          listenable: LiquidGlassController.instance,
          builder: (_, _) {
            final fg = LiquidGlassController.instance.c.foreground;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.link, size: 14, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    link.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// Clean, vertical About card: photo → one audience figure → bio → sources.
/// Every block is its own row, so nothing can overlap, whatever the length
/// of the number ("12.4M", "1.2 Cr", "3,48,00,000"…).
class _AboutCard extends StatefulWidget {
  const _AboutCard({
    required this.imageUrl,
    required this.statValue,
    required this.statLabel,
    required this.bio,
  });
  final String imageUrl, statValue, statLabel;
  final _ParsedBio bio;

  @override
  State<_AboutCard> createState() => _AboutCardState();
}

class _AboutCardState extends State<_AboutCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.bio.text;
    final canExpand = text.length > 170;
    final hasStat = widget.statValue.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: _sq(18)),
        child: ColoredBox(
          color: Colors.white.withValues(alpha: .07),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1.55,
                child: widget.imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: widget.imageUrl,
                        memCacheWidth: 640,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        placeholder: (_, _) =>
                            Container(color: AppColors.surface2),
                        errorWidget: (_, _, _) => Container(
                          color: AppColors.surface2,
                          child: const Icon(
                            CupertinoIcons.person_fill,
                            color: AppColors.textTertiary,
                            size: 36,
                          ),
                        ),
                      )
                    : Container(
                        color: AppColors.surface2,
                        child: const Icon(
                          CupertinoIcons.person_fill,
                          color: AppColors.textTertiary,
                          size: 36,
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasStat) ...[
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.statValue,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.statLabel,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (text.isNotEmpty) ...[
                      if (hasStat) ...[
                        const SizedBox(height: 14),
                        Container(height: 0.5, color: AppColors.hairline),
                        const SizedBox(height: 14),
                      ],
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: canExpand
                            ? () {
                                HapticFeedback.selectionClick();
                                setState(() => _open = !_open);
                              }
                            : null,
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                text,
                                maxLines: _open ? null : 4,
                                overflow: _open
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.86),
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                              if (canExpand) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _open ? 'Less' : 'More',
                                  style: const TextStyle(
                                    color: _kRose,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (widget.bio.links.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(height: 0.5, color: AppColors.hairline),
                      const SizedBox(height: 12),
                      const Text(
                        'Source',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final l in widget.bio.links) _LinkChip(link: l),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Screen                                                              */
/* ------------------------------------------------------------------ */
class _Release {
  _Release(
    this.title,
    this.cover, {
    this.browseId,
    this.year = '',
    this.type = 'Album',
  });
  factory _Release.album(ArtistReleaseItem item) => _Release(
    item.title,
    item.coverUrl,
    browseId: item.browseId,
    year: item.year,
  );
  final String title, cover;
  final String? browseId;
  final String year;
  final String type;
  final List<Track> tracks = [];
}

class ArtistScreen extends StatefulWidget {
  const ArtistScreen({
    super.key,
    required this.artistName,
    this.imageUrl,
    this.bio,
    this.browseId,
  });

  final String artistName;
  final String? imageUrl;
  final String? bio;
  final String? browseId;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _sc = ScrollController();
  final _bioSc = ScrollController(keepScrollOffset: false);
  List<Track> _tracks = [];
  ArtistProfile? _artistProfile;
  bool _loading = true;
  bool _showBio = false;
  late final AnimationController _bioTransition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _bioReveal = _bioTransition.drive(
    CurveTween(curve: Curves.easeOutCubic),
  );
  late final Animation<Offset> _bioSlide = _bioReveal.drive(
    Tween(begin: const Offset(.035, .016), end: Offset.zero),
  );
  String? _resolvedImage;
  String? _resolvedBanner;
  String? _resolvedBio;
  String? _resolvedGenre;
  final Map<String, String> _resolvedVideoTitles = {};
  final Map<String, String> _resolvedVideoYears = {};
  final Map<String, String> _resolvedVideoArtists = {};
  final Set<String> _resolvingVideoIds = {};
  final Set<String> _attemptedVideoIds = {};

  void _resolveVideosMetadata(List<Track> videos) {
    if (videos.isEmpty) return;
    final candidates = <Track>[];
    for (final vt in videos) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (cleanId.isEmpty) continue;

      if (vt.year != null &&
          RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        _resolvedVideoYears[cleanId] ??= RegExp(
          r'\b(19\d{2}|20\d{2})\b',
        ).firstMatch(vt.year!)!.group(0)!;
      }
      if (vt.artist.isNotEmpty &&
          vt.artist.toLowerCase() != 'unknown artist' &&
          !MediaNormalizer.isDistributorOrLabel(vt.artist) &&
          !MediaNormalizer.isNonArtistCreditSegment(vt.artist)) {
        _resolvedVideoArtists[cleanId] ??= vt.artist;
      }

      // Immediately hydrate from shared InnerTube cache if already resolved elsewhere
      final cached = InnerTubeService.instance.getCachedVideoDetails(cleanId);
      if (cached != null) {
        if (cached.cleanTitle.isNotEmpty) {
          _resolvedVideoTitles[cleanId] = cached.cleanTitle;
        }
        if (cached.year != null && cached.year!.isNotEmpty) {
          _resolvedVideoYears[cleanId] ??= cached.year!;
        }
        if (cached.artists.isNotEmpty) {
          _resolvedVideoArtists[cleanId] = cached.artists;
        }
        _attemptedVideoIds.add(cleanId);
        continue;
      }

      if (_resolvingVideoIds.contains(cleanId) ||
          _attemptedVideoIds.contains(cleanId)) {
        continue;
      }
      final needsYear = !_resolvedVideoYears.containsKey(cleanId);
      final needsTitleOrArtist =
          !_resolvedVideoTitles.containsKey(cleanId) ||
          InnerTubeService.needsVideoEnrichment(vt, requireYear: needsYear);
      if (!needsYear && !needsTitleOrArtist) continue;

      _resolvingVideoIds.add(cleanId);
      _attemptedVideoIds.add(cleanId);
      candidates.add(vt);
    }
    if (candidates.isEmpty) return;

    final artistFallback = _artistProfile?.name ?? widget.artistName;
    InnerTubeService.instance
        .enrichVideoTracks(
          candidates,
          knownArtist: artistFallback,
          requireYear: true,
          maxConcurrent: 3,
          onBatchProgress: (updatedBatch) {
            if (!mounted || updatedBatch.isEmpty) return;
            var changed = false;
            for (final u in updatedBatch) {
              final cid = u.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
              if (cid.isEmpty) continue;
              if (u.title.isNotEmpty && _resolvedVideoTitles[cid] != u.title) {
                _resolvedVideoTitles[cid] = u.title;
                changed = true;
              }
              if (u.year != null &&
                  u.year!.isNotEmpty &&
                  _resolvedVideoYears[cid] != u.year) {
                _resolvedVideoYears[cid] = u.year!;
                changed = true;
              }
              if (u.artist.isNotEmpty &&
                  !MediaNormalizer.isDistributorOrLabel(u.artist) &&
                  _resolvedVideoArtists[cid] != u.artist) {
                _resolvedVideoArtists[cid] = u.artist;
                changed = true;
              }
            }
            if (changed) setState(() {});
          },
        )
        .whenComplete(() {
          for (final c in candidates) {
            _resolvingVideoIds.remove(
              c.id.replaceFirst(RegExp(r'^(yt-|yt:)'), ''),
            );
          }
        });
  }

  // ---- Living cover (same behaviour as the album page) ----
  late final AnimationController _live = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  Color _tint = const Color(0xFF3A3A3C);
  String? _coverKey;
  bool _animatedCover = false;
  bool _reduceMotion = false;
  bool _routeActive = true;
  bool _appResumed = true;
  bool _scrolling = false;
  bool _heroVisible = true;
  double _heroH = 460;
  VideoPlayerController? _heroVideo;
  bool _heroVideoReady = false;

  /// Resolves a sharp yet fast-loading artist hero picture without forced cropping.
  static String resolveFullArtistHeroUrl(String? url) {
    if (url == null || url.trim().isEmpty) return '';
    var u = url.trim();
    if (u.contains('googleusercontent.com') || u.contains('ggpht.com')) {
      final base = u.replaceAll(
        RegExp(
          r'=(?:w\d+-h\d+|s\d+|w\d+)(?:-[a-z0-9_-]+)*$',
          caseSensitive: false,
        ),
        '',
      );
      return '$base=w${switch (SettingsState.instance.imageQuality) {
        'low' => 180,
        'high' => 720,
        _ => 400,
      }}-l85-rj';
    }
    return MediaNormalizer.upgradeBannerUrl(u);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final cachedProfile = ArtistService.instance.getCached(
      widget.artistName,
      browseId: widget.browseId,
    );
    if (cachedProfile != null &&
        (cachedProfile.topSongs.isNotEmpty ||
            cachedProfile.albums.isNotEmpty ||
            cachedProfile.singles.isNotEmpty ||
            cachedProfile.musicVideos.isNotEmpty ||
            cachedProfile.featuredPlaylists.isNotEmpty ||
            cachedProfile.artistPlaylists.isNotEmpty ||
            cachedProfile.appearsOn.isNotEmpty ||
            cachedProfile.relatedArtists.isNotEmpty ||
            cachedProfile.bio.isNotEmpty ||
            cachedProfile.imageUrl.isNotEmpty ||
            cachedProfile.coverUrl.isNotEmpty ||
            cachedProfile.subscriberCount.isNotEmpty ||
            (cachedProfile.monthlyAudience?.isNotEmpty ?? false))) {
      _artistProfile = cachedProfile;
      _tracks = List.of(cachedProfile.topSongs);
      if (cachedProfile.imageUrl.isNotEmpty) {
        _resolvedImage = cachedProfile.imageUrl;
      }
      if (cachedProfile.coverUrl.isNotEmpty) {
        _resolvedBanner = cachedProfile.coverUrl;
      }
      if (cachedProfile.bio.isNotEmpty) {
        _resolvedBio = cachedProfile.bio;
      }
      _loading = false;
    } else {
      final cachedAvatar = ArtistService.getCachedAvatar(widget.artistName);
      if (cachedAvatar != null && cachedAvatar.isNotEmpty) {
        _resolvedImage = cachedAvatar;
      }
    }
    final cachedAppleHero = ArtistService.getCachedAppleHero(widget.artistName);
    if (cachedAppleHero != null && cachedAppleHero.isNotEmpty) {
      _resolvedBanner = cachedAppleHero;
    }
    final cachedAppleBio = ArtistService.getCachedAppleBio(widget.artistName);
    if (cachedAppleBio != null && cachedAppleBio.isNotEmpty) {
      _resolvedBio = cachedAppleBio;
    }
    final cachedAppleGenre = ArtistService.getCachedAppleGenre(
      widget.artistName,
    );
    if (cachedAppleGenre != null && cachedAppleGenre.isNotEmpty) {
      _resolvedGenre = cachedAppleGenre;
    }

    final seedUrl = _resolvedBanner ?? _resolvedImage ?? widget.imageUrl ?? '';
    if (seedUrl.isEmpty) {
      // Resolve the artist's hero avatar fast (~200-400ms) in parallel without waiting for full discography
      ArtistService.resolveArtistAvatar(widget.artistName).then((url) {
        if (mounted &&
            url.isNotEmpty &&
            (_resolvedImage == null || _resolvedImage!.isEmpty)) {
          setState(() {
            _resolvedImage = url;
          });
        }
      });
    }

    _load();
    LibraryStore.instance.ensureLoaded();
    LibraryStore.instance.addListener(_onLibrary);
    _sc.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  String? _decorativeVideoUrl;
  bool _motionLookupStarted = false;
  bool _motionLookupInFlight = false;
  bool _motionLookupUsedSeeds = false;

  bool get _canShowMotion =>
      !_showBio &&
      !_reduceMotion &&
      _appResumed &&
      _heroVisible &&
      _routeActive &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _loadHeroMotion(List<Track> seeds) async {
    final name = widget.artistName;
    bool isActive() => mounted && widget.artistName == name && _canShowMotion;
    _motionLookupStarted = true;
    _motionLookupInFlight = true;
    _motionLookupUsedSeeds = seeds.isNotEmpty;
    try {
      final url = await MotionArtworkService.instance.resolveArtist(
        name,
        seeds,
        isActive: isActive,
      );
      if (isActive() && url != null) _decorativeVideoUrl = url;
    } catch (_) {
      // Missing or unavailable motion falls back to the portrait.
    } finally {
      if (mounted && widget.artistName == name) {
        _motionLookupInFlight = false;
        if (isActive()) {
          _syncMotion();
        } else if (_decorativeVideoUrl == null) {
          _motionLookupStarted = false;
          _motionLookupUsedSeeds = false;
        }
      }
    }
  }

  Future<void> _initHeroVideo(String url) async {
    if (!mounted || !_canShowMotion || _heroVideo != null) {
      return;
    }
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _heroVideo = controller;
    try {
      await controller.initialize().timeout(const Duration(seconds: 10));
      if (!mounted || _heroVideo != controller) return;
      await controller.setLooping(true);
      if (!mounted || _heroVideo != controller) return;
      await controller.setVolume(0);
      if (!mounted || _heroVideo != controller) return;
      await controller.play();
      if (!mounted || _heroVideo != controller) return;
      setState(() => _heroVideoReady = true);
    } catch (_) {
      if (!mounted || _heroVideo != controller) return;
      _heroVideo = null;
      _decorativeVideoUrl = null;
      await controller.dispose();
    }
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LibraryStore.instance.removeListener(_onLibrary);
    _sc.removeListener(_onScroll);
    _live.dispose();
    _heroVideo?.dispose();
    _sc.dispose();
    _bioTransition.dispose();
    _bioSc.dispose();
    super.dispose();
  }

  /* ------------------------- living cover ------------------------ */
  double get _offset => _sc.hasClients ? _sc.offset : 0.0;

  void _onScroll() {
    final vis = _offset < _heroH * .82;
    if (vis != _heroVisible) {
      setState(() => _heroVisible = vis);
      _syncMotion();
    }
  }

  bool _onScrollNote(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification && !_scrolling) {
      _scrolling = true;
      _syncMotion();
    } else if (n is ScrollEndNotification && _scrolling) {
      _scrolling = false;
      _syncMotion();
    }
    return false;
  }

  /// Nothing moves when reduce-motion is on, the screen is covered or the
  /// hero is off-screen; drift/breathing also rest while scrolling or app is backgrounded.
  void _syncMotion() {
    if (!mounted) return;
    // Still portraits remain still; scrolling is the sole motion driver.
    _live.stop();
    _stopTilt();
    if (!_canShowMotion) {
      final controller = _heroVideo;
      if (controller != null) {
        setState(() {
          _heroVideo = null;
          _heroVideoReady = false;
        });
        unawaited(controller.dispose());
      }
      return;
    }
    final video = _heroVideo;
    if (_scrolling) {
      if (video?.value.isPlaying == true) unawaited(video!.pause());
      return;
    }
    if (video != null && _heroVideoReady && !video.value.isPlaying) {
      unawaited(video.play());
    }
    final url = _decorativeVideoUrl;
    if (_heroVideo == null && url != null) {
      unawaited(_initHeroVideo(url));
    } else if (_heroVideo == null && !_motionLookupInFlight) {
      final service = MotionArtworkService.instance;
      final seeds = service.artistSeeds(widget.artistName, _tracks);
      if (!_motionLookupStarted ||
          (!_motionLookupUsedSeeds && seeds.isNotEmpty)) {
        unawaited(_loadHeroMotion(seeds));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    if (_appResumed != isResumed) {
      _appResumed = isResumed;
      _syncMotion();
    }
  }

  void _stopTilt() {
  }

  Future<ui.Image?> _loadImage(ImageProvider provider) async {
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      final done = Completer<ui.Image>();
      final l = ImageStreamListener(
        (info, _) {
          if (!done.isCompleted) done.complete(info.image.clone());
          info.dispose();
        },
        onError: (e, _) {
          if (!done.isCompleted) done.completeError(e);
        },
      );
      try {
        stream.addListener(l);
        return await done.future.timeout(const Duration(seconds: 10));
      } finally {
        stream.removeListener(l);
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> _extractTint(String url) async {
    final image = await _loadImage(
      ResizeImage(CachedNetworkImageProvider(url), width: 32, height: 32),
    );
    if (image == null) return;
    try {
      final pixels = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (pixels == null || !mounted || _coverKey != url) return;
      final color = artistBackdropTint(pixels, image.width, image.height);
      if (color != _tint) setState(() => _tint = color);
    } catch (_) {
      // Retain the current backing colour if the codec has no pixel data.
    } finally {
      image.dispose();
    }
  }

  /// If the image is already an animated GIF / WebP, skip the fake drift.
  Future<void> _detectAnimated(String url) async {
    final lower = url.toLowerCase();
    // Google CDN `-rj` URLs always return static JPEGs; skip duplicate file download
    if (lower.contains('-rj') ||
        (!lower.contains('.gif') && !lower.contains('.webp'))) {
      return;
    }
    var animated = false;
    try {
      final file = await DefaultCacheManager().getSingleFile(url);
      if (!mounted || _coverKey != url) return;
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      final codec = await ui.instantiateImageCodecFromBuffer(
        buffer,
        targetWidth: 1,
      );
      animated = codec.frameCount > 1;
      codec.dispose();
    } catch (_) {}
    if (!mounted || _coverKey != url) return;
    if (animated != _animatedCover) setState(() => _animatedCover = animated);
  }

  /* ---------------------------- data ---------------------------- */
  Future<void> _upgradeBannerFromAppleMusic(String artistName) async {
    final current = _resolvedBanner ?? '';
    if (current.contains('mzstatic.com')) return;
    final appleBanner = await ArtistService.instance.fetchAppleMusicHeroBanner(
      artistName,
    );
    if (!mounted || appleBanner == null || appleBanner.isEmpty) return;
    if (_resolvedBanner != appleBanner) {
      setState(() => _resolvedBanner = appleBanner);
    }
  }

  Future<void> _upgradeDetailsFromAppleMusic(String artistName) async {
    final details = await ArtistService.instance.fetchAppleMusicArtistDetails(
      artistName,
    );
    if (!mounted) return;
    final nextBio = details.bio;
    final nextGenre = details.genre;
    if ((nextBio != null && nextBio.isNotEmpty && _resolvedBio != nextBio) ||
        (nextGenre != null &&
            nextGenre.isNotEmpty &&
            _resolvedGenre != nextGenre)) {
      setState(() {
        if (nextBio != null && nextBio.isNotEmpty) _resolvedBio = nextBio;
        if (nextGenre != null && nextGenre.isNotEmpty) {
          _resolvedGenre = nextGenre;
        }
      });
    }
  }

  Future<void> _load() async {
    unawaited(_upgradeBannerFromAppleMusic(widget.artistName));
    unawaited(_upgradeDetailsFromAppleMusic(widget.artistName));
    try {
      final info = await ArtistService.instance.getArtist(
        widget.artistName,
        browseId: widget.browseId,
      );
      if (info != null) {
        if (mounted) {
          setState(() {
            _artistProfile = info;
            _tracks = List.of(info.topSongs);
            if (info.imageUrl.isNotEmpty) _resolvedImage = info.imageUrl;
            if (info.coverUrl.isNotEmpty &&
                !(_resolvedBanner?.contains('mzstatic.com') ?? false)) {
              _resolvedBanner = info.coverUrl;
            }
            if (info.bio.isNotEmpty &&
                (ArtistService.getCachedAppleBio(widget.artistName) == null)) {
              _resolvedBio = info.bio;
            }
            if (info.genre != null && info.genre!.isNotEmpty) {
              _resolvedGenre = info.genre;
            }
            _loading = false;
          });
        }
        _syncMotion();
        _resolveVideosMetadata(info.musicVideos);
        final metered = await AudioPlayer.isMeteredConnection();
        if (!mounted) return;
        for (final rel in info.relatedArtists.take(metered ? 0 : 6)) {
          unawaited(
            ArtistService.instance.fetchAppleMusicHeroBanner(rel.name).then((
              url,
            ) {
              if (mounted && url != null && url.isNotEmpty) {
                setState(() {});
              }
            }),
          );
        }
        _fillSongs();
        return;
      }

      final r = await InnerTubeService.instance.search(widget.artistName);
      if (mounted) {
        setState(() {
          _tracks = r;
          _loading = false;
        });
        _syncMotion();
      }
      _fillSongs();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Tops the list up (in the background) so the See All sheet can reach 50.
  Future<void> _fillSongs() async {
    if (_tracks.length >= _kSheetSongs) return;
    final lower = widget.artistName.toLowerCase();
    final songs = List<Track>.of(_tracks);
    final seen = songs.map((s) => s.id).toSet();
    for (final q in [widget.artistName, '${widget.artistName} songs']) {
      if (songs.length >= _kSheetSongs) break;
      try {
        final r = await InnerTubeService.instance
            .search(q)
            .timeout(const Duration(seconds: 5));
        for (final s in r) {
          if (songs.length >= _kSheetSongs) break;
          if ((s.artist.toLowerCase() == lower ||
                  s.resolvedArtists.any(
                    (a) => a.name.toLowerCase() == lower,
                  )) &&
              seen.add(s.id))
            songs.add(s);
        }
      } catch (_) {}
    }
    if (mounted && songs.length > _tracks.length) {
      setState(() => _tracks = songs);
      _syncMotion();
    }
  }

  /* --------------------------- actions -------------------------- */
  void _play(List<Track> list, int i, {bool shuffle = false}) {
    if (list.isEmpty) return;
    HapticFeedback.mediumImpact();
    final startIdx = i.clamp(0, list.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.artist,
      id: widget.artistName,
      tracks: list,
      startTrack: list[startIdx],
      title: widget.artistName,
    );
    context.read<PlayerState>().setQueue(
      list,
      startIndex: startIdx,
      shuffle: shuffle,
      collectionLocked: true,
      context: ctx,
    );
  }

  String get _releaseLibraryArtist =>
      MediaNormalizer.stripIdNoise(widget.artistName);
  String _releaseLibraryTitle(_Release r) =>
      r.type.toLowerCase() == 'single' ||
          AlbumResolver.isSingleReleaseTitle(r.title)
      ? MediaNormalizer.cleanTitle(r.title)
      : MediaNormalizer.cleanAlbumTitle(r.title);

  void _openAlbum(_Release r) {
    final lowerType = r.type.toLowerCase();
    final isSingleRelease =
        lowerType == 'single' || AlbumResolver.isSingleReleaseTitle(r.title);
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (_) => AlbumScreen(
          albumTitle: _releaseLibraryTitle(r),
          artistName: _releaseLibraryArtist,
          coverUrl: r.cover,
          browseId: AlbumResolver.sanitizeAlbumBrowseId(r.browseId),
          isSingle: isSingleRelease,
        ),
      ),
    );
  }

  /// Full navigation destinations, not modal sheets: the existing AppShell
  /// mini-player, dock and notification island stay alive.
  void _showAllSongs(
    List<Track> list,
    String name, {
    ({String browseId, String? params})? endpoint,
  }) {
    if (list.isEmpty) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (_) => _PaginatedSongsPage(
          initial: list,
          artistName: name,
          endpoint: endpoint,
          onPlay: (tracks, index) => _play(tracks, index),
        ),
      ),
    );
  }

  void _showAllSection({
    required String title,
    required String subtitle,
    required List<_ArtistSheetEntry> entries,
    bool albumPlaylistArtwork = true,
    ({String browseId, String? params})? endpoint,
    Future<({List<_ArtistSheetEntry> items, String? continuation})> Function(
      String? continuation,
    )?
        loadPage,
  }) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (_) => _PaginatedEntriesPage(
          title: title,
          initial: entries,
          albumPlaylistArtwork: albumPlaylistArtwork,
          endpoint: endpoint,
          loadPage: loadPage,
        ),
      ),
    );
  }

  void _menu(String name, List<Track> songs, String img, {Offset? anchor}) {
    HapticFeedback.selectionClick();
    final following = LibraryStore.instance.isFollowing(name);
    final audience = _audienceLine;
    ZenDropdown.show<void>(
      context: context,
      showHeader: false,
      autoFloating: true,
      anchor: anchor,
      title: name,
      subtitle: audience.isNotEmpty ? audience : 'Artist',
      coverUrl: img,
      isCircularCover: true,
      shareText: '$name on Zenify',
      shareUrl: 'https://zenify.app/artist/${Uri.encodeComponent(name)}',
      items: [
        if (songs.isNotEmpty)
          ZenDropdownItem(
            title: 'Play Top Songs',
            icon: CupertinoIcons.play_fill,
            onTap: () => _play(songs, 0),
          ),
        if (songs.isNotEmpty)
          ZenDropdownItem(
            title: 'Shuffle Artist',
            icon: CupertinoIcons.shuffle,
            onTap: () => _play(songs, 0, shuffle: true),
          ),
        ZenDropdownItem(
          title: following ? 'Unfavourite' : 'Favourite',
          icon: following ? CupertinoIcons.star_fill : CupertinoIcons.star,
          onTap: () => LibraryStore.instance.toggleFollow(name, img),
        ),
      ],
    );
  }

  void _showArtistInfo() {
    if (_showBio) return;
    HapticFeedback.selectionClick();
    setState(() => _showBio = true);
    _syncMotion();
    if (_reduceMotion) {
      _bioTransition.value = 1;
    } else {
      unawaited(_bioTransition.forward());
    }
  }

  Future<void> _closeArtistInfo() async {
    if (!_showBio || _bioTransition.status == AnimationStatus.reverse) return;
    if (_reduceMotion) {
      _bioTransition.value = 0;
    } else {
      try {
        await _bioTransition.reverse().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _showBio = false);
    _syncMotion();
  }

  /* -------------------------- derived data ----------------------- */
  static String _stripUnit(String s) {
    final cleaned = s
        .replaceAll(
          RegExp(r'\s*monthly\s*(listeners|audience)?', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'\s*(listeners|audience)', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s*subscribers?', caseSensitive: false), '')
        .trim();
    return {
          'top artist',
          'verified artist',
          'artist',
        }.contains(cleaned.toLowerCase())
        ? ''
        : cleaned;
  }

  String get _monthly => _artistProfile?.monthlyAudience ?? '';
  String get _subs {
    final s = _artistProfile?.subscriberCount ?? '';
    return s == 'Top Artist' ? '' : s;
  }

  /// Listeners when available; subscribers only if there are no listeners.
  /// Strictly prevents duplicate words like "monthly audience monthly listeners".
  String get _audienceLine {
    if (_monthly.isNotEmpty) {
      final clean = _stripUnit(_monthly);
      return clean.isNotEmpty ? '$clean monthly listeners' : '';
    }
    if (_subs.isNotEmpty) {
      final clean = _stripUnit(_subs);
      return clean.isNotEmpty ? '$clean subscribers' : '';
    }
    return '';
  }

  String get _statValue => _stripUnit(_monthly.isNotEmpty ? _monthly : _subs);
  String get _statLabel =>
      _monthly.isNotEmpty ? 'Monthly Listeners' : 'Subscribers';

  TextStyle _artistNameStyle(String name) => TextStyle(
    fontFamily: 'SF Pro Display',
    color: Colors.white,
    fontSize: _artistUnit(context, name.length <= 32 ? 28 : 24),
    height: 1.09,
    fontWeight: FontWeight.w700,
    letterSpacing: _artistUnit(context, -.48),
    shadows: const [Shadow(color: Color(0x33000000), blurRadius: 9)],
  );

  /* ----------------------------- build ---------------------------- */
  @override
  Widget build(BuildContext context) {
    // Playback position updates should not rebuild the artist's shelves.
    context.select<PlayerState, (String?, String?, bool)>(
      (p) => (p.currentTrack?.id, p.currentTrack?.artist, p.isPlaying),
    );
    final player = context.read<PlayerState>();
    final width = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    final textScaler = MediaQuery.textScalerOf(context);

    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        context.select<SettingsState, bool>(
          (settings) => settings.reduceMotion,
        );
    final active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (reduce != _reduceMotion || active != _routeActive) {
      _reduceMotion = reduce;
      _routeActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
    }

    final rawCleaned = MediaNormalizer.stripIdNoise(
      MediaNormalizer.formatArtists(widget.artistName),
    );
    final name = (rawCleaned.isNotEmpty && !rawCleaned.startsWith('UC'))
        ? rawCleaned
        : (_artistProfile?.name.isNotEmpty == true
              ? _artistProfile!.name
              : 'Artist');
    final namePainter = TextPainter(
      text: TextSpan(text: name, style: _artistNameStyle(name)),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: math.max(120.0, width - _artistUnit(context, 40)));
    // Stable geometry: artwork resolution must not move the controls under a finger.
    final playAreaH =
        _artistUnit(context, 15) +
        math.max(44.0, _artistUnit(context, 61)) +
        _artistUnit(context, 17);
    final footerH = namePainter.height + playAreaH;
    namePainter.dispose();
    final heroSpace = math.max(
      MediaQuery.paddingOf(context).top + 110,
      math.min(width * .873, screenH * .44),
    );
    final heroH = heroSpace + footerH;
    final heroImgH = heroH + _artistUnit(context, 23);
    _heroH = heroH;
    final following = LibraryStore.instance.isFollowing(name);
    final curTrack = player.currentTrack;
    final curIsArtist =
        curTrack != null &&
        (curTrack.artist.toLowerCase() == name.toLowerCase() ||
            curTrack.resolvedArtists.any(
              (a) => a.name.toLowerCase() == name.toLowerCase(),
            ));
    final isArtistPlaying = player.isPlaying && curIsArtist;

    final lower = name.toLowerCase();
    final own = _tracks
        .where(
          (t) =>
              t.artist.toLowerCase() == lower ||
              t.resolvedArtists.any((a) => a.name.toLowerCase() == lower),
        )
        .toList();
    // Provider's artist-specific topSongs are authoritative. Generic search is not.
    final allSongs = _artistProfile != null ? _tracks : own;
    final audioSongs = allSongs
        .where(
          (t) =>
              !t.isVideo &&
              !Track.detectIsVideo(t.title, t.album) &&
              t.album.toLowerCase() != 'music video',
        )
        .toList();
    final songs = audioSongs.take(_kSheetSongs).toList(); // sheet + queue
    final stackSongs = songs.take(_kStackSongs).toList(); // first section

    final rawAlbums = _artistProfile?.albums ?? const <ArtistReleaseItem>[];
    final rawSingles = _artistProfile?.singles ?? const <ArtistReleaseItem>[];
    final albums = rawAlbums
        .where(
          (a) =>
              a.type.toLowerCase() == 'album' &&
              !AlbumResolver.isSingleReleaseTitle(a.title),
        )
        .map(_Release.album)
        .toList();
    final seenSingleKeys = <String>{};
    final singles = <_Release>[];
    for (final s in [
      ...rawSingles.where((s) => s.type.toLowerCase() != 'album'),
      ...rawAlbums.where(
        (a) =>
            a.type.toLowerCase() != 'album' ||
            AlbumResolver.isSingleReleaseTitle(a.title),
      ),
    ]) {
      final key = (s.browseId != null && s.browseId!.isNotEmpty)
          ? s.browseId!
          : MediaNormalizer.cleanCompactTitle(s.title).toLowerCase();
      if (key.isEmpty || !seenSingleKeys.add(key)) continue;
      singles.add(
        _Release(
          s.title,
          s.coverUrl,
          browseId: s.browseId,
          year: s.year,
          type: s.type.toLowerCase() == 'ep' ? 'EP' : 'Single',
        ),
      );
    }
    final releases = [...albums, ...singles];
    int releaseYear(_Release r) =>
        int.tryParse(
          RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(r.year)?.group(0) ?? '',
        ) ??
        0;
    _Release? latest;
    for (final release in releases) {
      if (latest == null || releaseYear(release) > releaseYear(latest))
        latest = release;
    }
    final featuredRelease = latest;
    final profileVideos = _artistProfile?.musicVideos ?? const <Track>[];
    final extraVideos = _tracks
        .where(
          (t) =>
              t.isVideo ||
              Track.detectIsVideo(t.title, t.album) ||
              t.album.toLowerCase() == 'music video',
        )
        .toList();
    final seenVidIds = <String>{};
    final musicVideos = <Track>[];
    for (final v in [...profileVideos, ...extraVideos]) {
      if (seenVidIds.add(v.id)) musicVideos.add(v);
    }
    final videoTracks = musicVideos.map((v) {
      final cleanId = v.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      var art = _resolvedVideoArtists[cleanId] ?? v.artist;
      if (art.isEmpty ||
          art.toLowerCase() == 'unknown artist' ||
          MediaNormalizer.isDistributorOrLabel(art) ||
          MediaNormalizer.isNonArtistCreditSegment(art)) {
        art = MediaNormalizer.extractArtistsFromVideoTitle(
          v.title,
          defaultArtist: name,
        );
      }
      if (art.isEmpty) art = name;
      final resolvedTitle = _resolvedVideoTitles[cleanId];
      final cleanTitle = (resolvedTitle != null && resolvedTitle.isNotEmpty)
          ? resolvedTitle
          : MediaNormalizer.cleanVideoTitle(v.title, knownArtists: art);
      final resolvedYr = _resolvedVideoYears[cleanId] ?? v.year;
      return v.copyWith(
        isVideo: true,
        title: cleanTitle,
        artist: art,
        year: resolvedYr,
      );
    }).toList();
    final featuredPlaylists = _artistProfile?.featuredPlaylists ?? const [];
    final artistPlaylists = _artistProfile?.artistPlaylists ?? const [];
    final liveReleases = _artistProfile?.liveReleases ?? const [];
    final liveVideos = _artistProfile?.liveVideos ?? const [];
    final appearsOn = _artistProfile?.appearsOn ?? const [];
    final podcasts = _artistProfile?.podcasts ?? const [];
    final inYourLibrary = LibraryStore.instance.likedTracks
        .where(
          (t) =>
              t.artist.toLowerCase().contains(lower) ||
              t.resolvedArtists.any((a) => a.name.toLowerCase() == lower),
        )
        .toList();

    String resolveVideoYear(Track vt) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (_resolvedVideoYears.containsKey(cleanId) &&
          _resolvedVideoYears[cleanId]!.isNotEmpty) {
        return _resolvedVideoYears[cleanId]!;
      }
      if (vt.year != null &&
          RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        return RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(vt.year!)!.group(0)!;
      }
      // Schedule background resolution once if not already attempted for this videoId
      if (cleanId.isNotEmpty &&
          !_attemptedVideoIds.contains(cleanId) &&
          !_resolvingVideoIds.contains(cleanId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _resolveVideosMetadata([vt]);
        });
      }
      return '';
    }

    final related =
        _artistProfile != null && _artistProfile!.relatedArtists.isNotEmpty
        ? _artistProfile!.relatedArtists
        : const <RelatedArtistItem>[];

    final rawImg = _resolvedImage ?? widget.imageUrl ?? '';
    final img = rawImg.isNotEmpty
        ? MediaNormalizer.upgradeArtworkUrl(rawImg, isArtistAvatar: true)
        : '';
    final rawBanner =
        _resolvedBanner ??
        _resolvedImage ??
        widget.imageUrl ??
        (img.isNotEmpty ? img : '');
    final bannerImg = rawBanner.isNotEmpty
        ? resolveFullArtistHeroUrl(rawBanner)
        : '';

    if (_coverKey != bannerImg && bannerImg.isNotEmpty) {
      _coverKey = bannerImg;
      _extractTint(bannerImg);
      _detectAnimated(bannerImg);
    }

    final bio = _parseBio((_resolvedBio ?? widget.bio ?? '').trim(), name);
    final backdropMode = context.select<SettingsState, String>(
      (s) => s.artistBackdropMode,
    );

    return PopScope(
      canPop: !_showBio,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _showBio) unawaited(_closeArtistInfo());
      },
      child: Scaffold(
        backgroundColor: backdropMode == 'black'
            ? Colors.black
            : const Color(0xFF101014),
        body: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: _tint),
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 450),
                  curve: Curves.easeOutCubic,
                  builder: (_, color, _) {
                    final base = color ?? _tint;
                    final meshImg = bannerImg.isNotEmpty ? bannerImg : img;
                    return Stack(
                      children: [
                        _backdrop(base, heroH, meshImg, backdropMode),
                        _heroArt(
                          backdropMode == 'black' ? Colors.black : base,
                          heroH,
                          heroImgH,
                          bannerImg,
                          img,
                          footerH,
                          fadeToMesh: backdropMode == 'art_mesh',
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            IgnorePointer(
              ignoring: _showBio,
              child: FadeTransition(
                opacity: _bioReveal.drive(Tween(begin: 1.0, end: 0.0)),
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScrollNote,
                  child: CustomScrollView(
                    controller: _sc,
                    // ignore: deprecated_member_use
                    cacheExtent: 0,
                    physics: const ClampingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      // ───────── Hero text + actions ─────────
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(height: heroSpace),
                            _Reveal(
                              delay: const Duration(milliseconds: 120),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: _artistUnit(context, 20),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(
                                      name,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: _artistNameStyle(name),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(height: _artistUnit(context, 15)),
                            // Shuffle · Play · Follow
                            _Reveal(
                              delay: const Duration(milliseconds: 220),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: _artistUnit(context, 20),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (bio.text.isNotEmpty ||
                                        _statValue.isNotEmpty ||
                                        (_resolvedGenre ??
                                                _artistProfile?.genre ??
                                                '')
                                            .trim()
                                            .isNotEmpty ||
                                        bio.links.isNotEmpty)
                                      _ActionCircle(
                                        icon: CupertinoIcons.info_circle,
                                        onTap: _showArtistInfo,
                                      )
                                    else if (songs.isNotEmpty)
                                      _ActionCircle(
                                        icon: CupertinoIcons.shuffle,
                                        onTap: () =>
                                            _play(songs, 0, shuffle: true),
                                      )
                                    else
                                      SizedBox(
                                        width: math.max(
                                          44.0,
                                          _artistUnit(context, 40),
                                        ),
                                      ),
                                    SizedBox(
                                      width:
                                          _artistUnit(context, 20.5) -
                                          (math.max(
                                                    44.0,
                                                    _artistUnit(context, 40),
                                                  ) -
                                                  _artistUnit(context, 40)) /
                                              2,
                                    ),
                                    _PlayPill(
                                      enabled: songs.isNotEmpty || curIsArtist,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        if (isArtistPlaying) {
                                          player.pause();
                                        } else if (curIsArtist) {
                                          player.resume();
                                        } else {
                                          _play(songs, 0);
                                        }
                                      },
                                    ),
                                    SizedBox(
                                      width:
                                          _artistUnit(context, 20.5) -
                                          (math.max(
                                                    44.0,
                                                    _artistUnit(context, 40),
                                                  ) -
                                                  _artistUnit(context, 40)) /
                                              2,
                                    ),
                                    _FollowCircle(
                                      following: following,
                                      onTap: () {
                                        HapticFeedback.mediumImpact();
                                        LibraryStore.instance.toggleFollow(
                                          name,
                                          img,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(height: _artistUnit(context, 17)),
                          ],
                        ),
                      ),

                      // ───────── Body: independent lazy sliver children ─────────
                      SliverList(
                        delegate: SliverChildListDelegate([
                          if (_loading)
                            const Padding(
                              padding: EdgeInsets.only(top: 28),
                              child: _Skeleton(),
                            )
                          else ...[
                            if (songs.isEmpty &&
                                inYourLibrary.isEmpty &&
                                featuredRelease == null &&
                                musicVideos.isEmpty &&
                                liveReleases.isEmpty &&
                                liveVideos.isEmpty &&
                                artistPlaylists.isEmpty &&
                                featuredPlaylists.isEmpty &&
                                appearsOn.isEmpty &&
                                podcasts.isEmpty &&
                                related.isEmpty &&
                                bio.links.isEmpty &&
                                bio.text.isEmpty &&
                                _statValue.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(40),
                                child: Center(
                                  child: Text(
                                    'No artist content available.',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            if (featuredRelease != null) ...[
                              _LatestRelease(
                                release: featuredRelease,
                                saved: LibraryStore.instance.isAlbumSaved(
                                  _releaseLibraryTitle(featuredRelease),
                                  _releaseLibraryArtist,
                                ),
                                onTap: () => _openAlbum(featuredRelease),
                                onToggleSaved: () {
                                  HapticFeedback.selectionClick();
                                  LibraryStore.instance.toggleAlbum(
                                    _releaseLibraryTitle(featuredRelease),
                                    _releaseLibraryArtist,
                                    featuredRelease.cover,
                                  );
                                },
                              ),
                            ],

                            if (stackSongs.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Top Songs',
                                onSeeAll: () => _showAllSongs(
                                  songs,
                                  name,
                                  endpoint:
                                      _artistProfile?.sectionEndpoints['songs'],
                                ),
                              ),
                              _TopSongsStack(
                                songs: stackSongs,
                                curId: curTrack?.id,
                                isPlaying: player.isPlaying,
                                onPlay: (i) => _play(songs, i),
                              ),
                            ],

                            if (inYourLibrary.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'In Your Library',
                                onSeeAll: inYourLibrary.length > _kStackSongs
                                    ? () => _showAllSongs(inYourLibrary, name)
                                    : null,
                              ),
                              _TopSongsStack(
                                songs: inYourLibrary
                                    .take(_kStackSongs)
                                    .toList(),
                                curId: curTrack?.id,
                                isPlaying: player.isPlaying,
                                onPlay: (i) => _play(inYourLibrary, i),
                              ),
                            ],

                            if (albums.isNotEmpty) ...[
                              ArtistTopAlbums(
                                albums: rawAlbums,
                                songs: songs,
                                onOpen: (item) =>
                                    _openAlbum(_Release.album(item)),
                              ),
                              ArtistSectionHeader(
                                'Albums',
                                onSeeAll: () {
                                  final ep =
                                      _artistProfile?.sectionEndpoints['albums'];
                                  _showAllSection(
                                    title: 'Albums',
                                    subtitle:
                                        '$name · ${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                                    endpoint: ep,
                                    loadPage: ep == null
                                        ? null
                                        : (cont) async {
                                            final page = await ArtistService
                                                .instance
                                                .loadSectionReleases(
                                                  browseId: cont == null
                                                      ? ep.browseId
                                                      : null,
                                                  params: cont == null
                                                      ? ep.params
                                                      : null,
                                                  continuation: cont,
                                                  defaultType: 'Album',
                                                );
                                            return (
                                              items: [
                                                for (final r in page.items)
                                                  _ArtistSheetEntry(
                                                    title: MediaNormalizer
                                                        .cleanAlbumTitle(
                                                          r.title,
                                                        ),
                                                    subtitle: r.year.isNotEmpty
                                                        ? r.year
                                                        : r.type,
                                                    coverUrl: r.coverUrl,
                                                    onTap: () => _openAlbum(
                                                      _Release(
                                                        r.title,
                                                        r.coverUrl,
                                                        browseId: r.browseId,
                                                        year: r.year,
                                                        type: r.type,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                              continuation: page.continuation,
                                            );
                                          },
                                    entries: [
                                      for (final a in albums)
                                        _ArtistSheetEntry(
                                          title: MediaNormalizer.cleanAlbumTitle(
                                            a.title,
                                          ),
                                          subtitle: a.year.isNotEmpty
                                              ? a.year
                                              : 'Album',
                                          coverUrl: a.cover,
                                          onTap: () => _openAlbum(a),
                                        ),
                                    ],
                                  );
                                },
                              ),
                              _Shelf(
                                key: const PageStorageKey('artist-albums'),
                                count: albums.length,
                                builder: (i) => _Cover(
                                  url: albums[i].cover,
                                  title: MediaNormalizer.cleanAlbumTitle(
                                    albums[i].title,
                                  ),
                                  subtitle: albums[i].year.isNotEmpty
                                      ? albums[i].year
                                      : 'Album',
                                  onTap: () => _openAlbum(albums[i]),
                                ),
                              ),
                            ],

                            if (singles.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Singles & EPs',
                                onSeeAll: () {
                                  final ep = _artistProfile
                                      ?.sectionEndpoints['singles'];
                                  _showAllSection(
                                    title: 'Singles & EPs',
                                    subtitle:
                                        '$name · ${singles.length} ${singles.length == 1 ? 'release' : 'releases'}',
                                    endpoint: ep,
                                    loadPage: ep == null
                                        ? null
                                        : (cont) async {
                                            final page = await ArtistService
                                                .instance
                                                .loadSectionReleases(
                                                  browseId: cont == null
                                                      ? ep.browseId
                                                      : null,
                                                  params: cont == null
                                                      ? ep.params
                                                      : null,
                                                  continuation: cont,
                                                  defaultType: 'Single',
                                                );
                                            return (
                                              items: [
                                                for (final r in page.items)
                                                  _ArtistSheetEntry(
                                                    title: MediaNormalizer
                                                        .cleanCompactTitle(
                                                          r.title,
                                                        ),
                                                    subtitle: r.year.isNotEmpty
                                                        ? '${r.type} · ${r.year}'
                                                        : r.type,
                                                    coverUrl: r.coverUrl,
                                                    onTap: () => _openAlbum(
                                                      _Release(
                                                        r.title,
                                                        r.coverUrl,
                                                        browseId: r.browseId,
                                                        year: r.year,
                                                        type: r.type,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                              continuation: page.continuation,
                                            );
                                          },
                                    entries: [
                                      for (final s in singles)
                                        _ArtistSheetEntry(
                                          title:
                                              MediaNormalizer.cleanCompactTitle(
                                                s.title,
                                              ),
                                          subtitle: s.year.isNotEmpty
                                              ? '${s.type} · ${s.year}'
                                              : (s.tracks.length == 1
                                                    ? 'Single'
                                                    : 'EP'),
                                          coverUrl: s.cover,
                                          onTap: () => _openAlbum(s),
                                        ),
                                    ],
                                  );
                                },
                              ),
                              _Shelf(
                                key: const PageStorageKey('artist-singles'),
                                count: singles.length,
                                builder: (i) => _Cover(
                                  url: singles[i].cover,
                                  title: MediaNormalizer.cleanCompactTitle(
                                    singles[i].title,
                                  ),
                                  subtitle: singles[i].year.isNotEmpty
                                      ? '${singles[i].type} · ${singles[i].year}'
                                      : (singles[i].tracks.length == 1
                                            ? 'Single'
                                            : 'EP'),
                                  onTap: () => _openAlbum(singles[i]),
                                ),
                              ),
                            ],

                            if (musicVideos.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Music Videos',
                                onSeeAll: musicVideos.length > 2
                                    ? () => _showAllSection(
                                        title: 'Music Videos',
                                        subtitle:
                                            '$name · ${musicVideos.length} ${musicVideos.length == 1 ? 'video' : 'videos'}',
                                        entries: [
                                          for (
                                            var idx = 0;
                                            idx < videoTracks.length;
                                            idx++
                                          )
                                            _ArtistSheetEntry(
                                              title:
                                                  MediaNormalizer.cleanVideoTitle(
                                                    videoTracks[idx].title,
                                                    knownArtists:
                                                        videoTracks[idx].artist,
                                                  ),
                                              subtitle: resolveVideoYear(
                                                videoTracks[idx],
                                              ),
                                              coverUrl:
                                                  videoTracks[idx].coverUrl,
                                              isVideo: true,
                                              onTap: () =>
                                                  _play(videoTracks, idx),
                                            ),
                                        ],
                                      )
                                    : null,
                              ),
                              ArtistVideoShelf(
                                key: const PageStorageKey('artist-videos'),
                                count: videoTracks.length,
                                builder: (i) => ArtistVideoCard(
                                  track: videoTracks[i],
                                  fallbackYear: resolveVideoYear(
                                    videoTracks[i],
                                  ),
                                  onTap: () => _play(videoTracks, i),
                                ),
                              ),
                            ],

                            if (featuredPlaylists.isNotEmpty) ...[
                              ArtistSectionHeader(
                                artistPlaylists.isNotEmpty
                                    ? 'Featured On'
                                    : 'Featured Playlists',
                                onSeeAll: () {
                                  final ep = _artistProfile
                                      ?.sectionEndpoints['featuredOn'];
                                  _showAllSection(
                                    title: artistPlaylists.isNotEmpty
                                        ? 'Featured On'
                                        : 'Featured Playlists',
                                    subtitle: 'Playlists featuring $name',
                                    endpoint: ep,
                                    loadPage: ep == null
                                        ? null
                                        : (cont) async {
                                            final page = await ArtistService
                                                .instance
                                                .loadSectionPlaylists(
                                                  browseId: cont == null
                                                      ? ep.browseId
                                                      : null,
                                                  params: cont == null
                                                      ? ep.params
                                                      : null,
                                                  continuation: cont,
                                                  defaultSubtitle: 'Featured On',
                                                );
                                            return (
                                              items: [
                                                for (final p in page.items)
                                                  _ArtistSheetEntry(
                                                    title: p.title,
                                                    subtitle:
                                                        p.subtitle ?? 'Playlist',
                                                    coverUrl: p.coverUrl,
                                                    onTap: () => Navigator.push(
                                                      context,
                                                      ZenPageRoute(
                                                        builder: (_) =>
                                                            AlbumScreen(
                                                              albumTitle:
                                                                  p.title,
                                                              artistName: name,
                                                              coverUrl:
                                                                  p.coverUrl,
                                                              browseId:
                                                                  p.browseId,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                              continuation: page.continuation,
                                            );
                                          },
                                    entries: [
                                      for (final p in featuredPlaylists)
                                        _ArtistSheetEntry(
                                          title: p.title,
                                          subtitle: p.subtitle ?? 'Playlist',
                                          coverUrl: p.coverUrl,
                                          onTap: () => Navigator.push(
                                            context,
                                            ZenPageRoute(
                                              builder: (_) => AlbumScreen(
                                                albumTitle: p.title,
                                                artistName: name,
                                                coverUrl: p.coverUrl,
                                                browseId: p.browseId,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                              _Shelf(
                                key: const PageStorageKey(
                                  'artist-featuredPlaylists',
                                ),
                                count: featuredPlaylists.length,
                                builder: (i) => _Cover(
                                  url: featuredPlaylists[i].coverUrl,
                                  title: featuredPlaylists[i].title,
                                  subtitle:
                                      featuredPlaylists[i].subtitle ??
                                      'Playlist',
                                  onTap: () => Navigator.push(
                                    context,
                                    ZenPageRoute(
                                      builder: (_) => AlbumScreen(
                                        albumTitle: featuredPlaylists[i].title,
                                        artistName: name,
                                        coverUrl: featuredPlaylists[i].coverUrl,
                                        browseId: featuredPlaylists[i].browseId,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            if (artistPlaylists.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Artist Playlists',
                                onSeeAll: () {
                                  final ep = _artistProfile
                                      ?.sectionEndpoints['playlists'];
                                  _showAllSection(
                                    title: 'Artist Playlists',
                                    subtitle: '$name · Playlists',
                                    endpoint: ep,
                                    loadPage: ep == null
                                        ? null
                                        : (cont) async {
                                            final page = await ArtistService
                                                .instance
                                                .loadSectionPlaylists(
                                                  browseId: cont == null
                                                      ? ep.browseId
                                                      : null,
                                                  params: cont == null
                                                      ? ep.params
                                                      : null,
                                                  continuation: cont,
                                                  defaultSubtitle: 'Playlist',
                                                );
                                            return (
                                              items: [
                                                for (final p in page.items)
                                                  _ArtistSheetEntry(
                                                    title: p.title,
                                                    subtitle:
                                                        p.subtitle ?? 'Playlist',
                                                    coverUrl: p.coverUrl,
                                                    onTap: () => Navigator.push(
                                                      context,
                                                      ZenPageRoute(
                                                        builder: (_) =>
                                                            AlbumScreen(
                                                              albumTitle:
                                                                  p.title,
                                                              artistName: name,
                                                              coverUrl:
                                                                  p.coverUrl,
                                                              browseId:
                                                                  p.browseId,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                              continuation: page.continuation,
                                            );
                                          },
                                    entries: [
                                      for (final p in artistPlaylists)
                                        _ArtistSheetEntry(
                                          title: p.title,
                                          subtitle: p.subtitle ?? 'Playlist',
                                          coverUrl: p.coverUrl,
                                          onTap: () => Navigator.push(
                                            context,
                                            ZenPageRoute(
                                              builder: (_) => AlbumScreen(
                                                albumTitle: p.title,
                                                artistName: name,
                                                coverUrl: p.coverUrl,
                                                browseId: p.browseId,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                              _Shelf(
                                key: const PageStorageKey('artist-playlists'),
                                count: artistPlaylists.length,
                                builder: (i) => _Cover(
                                  url: artistPlaylists[i].coverUrl,
                                  title: artistPlaylists[i].title,
                                  subtitle:
                                      artistPlaylists[i].subtitle ?? 'Playlist',
                                  onTap: () => Navigator.push(
                                    context,
                                    ZenPageRoute(
                                      builder: (_) => AlbumScreen(
                                        albumTitle: artistPlaylists[i].title,
                                        artistName: name,
                                        coverUrl: artistPlaylists[i].coverUrl,
                                        browseId: artistPlaylists[i].browseId,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            if (liveVideos.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Live Performances',
                                onSeeAll: liveVideos.length > 2
                                    ? () => _showAllSection(
                                        title: 'Live Performances',
                                        subtitle:
                                            '$name · ${liveVideos.length} ${liveVideos.length == 1 ? 'video' : 'videos'}',
                                        entries: [
                                          for (
                                            var idx = 0;
                                            idx < liveVideos.length;
                                            idx++
                                          )
                                            _ArtistSheetEntry(
                                              title: liveVideos[idx].title,
                                              subtitle:
                                                  liveVideos[idx].year ??
                                                  'Live',
                                              coverUrl:
                                                  liveVideos[idx].coverUrl,
                                              isVideo: true,
                                              onTap: () =>
                                                  _play(liveVideos, idx),
                                            ),
                                        ],
                                      )
                                    : null,
                              ),
                              ArtistVideoShelf(
                                key: const PageStorageKey('artist-live-videos'),
                                count: liveVideos.length,
                                builder: (i) => ArtistVideoCard(
                                  track: liveVideos[i],
                                  fallbackYear: resolveVideoYear(liveVideos[i]),
                                  onTap: () => _play(liveVideos, i),
                                ),
                              ),
                            ],

                            if (liveReleases.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Live Releases',
                                onSeeAll: () => _showAllSection(
                                  title: 'Live Releases',
                                  subtitle: '$name · Live',
                                  entries: [
                                    for (final r in liveReleases)
                                      _ArtistSheetEntry(
                                        title: MediaNormalizer.cleanAlbumTitle(
                                          r.title,
                                        ),
                                        subtitle: r.year.isNotEmpty
                                            ? r.year
                                            : r.type,
                                        coverUrl: r.coverUrl,
                                        onTap: () => _openAlbum(
                                          _Release(
                                            r.title,
                                            r.coverUrl,
                                            browseId: r.browseId,
                                            year: r.year,
                                            type: r.type,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              _Shelf(
                                key: const PageStorageKey(
                                  'artist-live-releases',
                                ),
                                count: liveReleases.length,
                                builder: (i) => _Cover(
                                  url: liveReleases[i].coverUrl,
                                  title: MediaNormalizer.cleanAlbumTitle(
                                    liveReleases[i].title,
                                  ),
                                  subtitle: liveReleases[i].year.isNotEmpty
                                      ? liveReleases[i].year
                                      : liveReleases[i].type,
                                  onTap: () => _openAlbum(
                                    _Release(
                                      liveReleases[i].title,
                                      liveReleases[i].coverUrl,
                                      browseId: liveReleases[i].browseId,
                                      year: liveReleases[i].year,
                                      type: liveReleases[i].type,
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            if (appearsOn.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Appears On',
                                onSeeAll: () => _showAllSection(
                                  title: 'Appears On',
                                  subtitle: 'Releases featuring $name',
                                  entries: [
                                    for (final r in appearsOn)
                                      _ArtistSheetEntry(
                                        title: MediaNormalizer.cleanAlbumTitle(
                                          r.title,
                                        ),
                                        subtitle: r.year.isNotEmpty
                                            ? r.year
                                            : r.type,
                                        coverUrl: r.coverUrl,
                                        onTap: () => _openAlbum(
                                          _Release(
                                            r.title,
                                            r.coverUrl,
                                            browseId: r.browseId,
                                            year: r.year,
                                            type: r.type,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              _Shelf(
                                key: const PageStorageKey('artist-appears-on'),
                                count: appearsOn.length,
                                builder: (i) => _Cover(
                                  url: appearsOn[i].coverUrl,
                                  title: MediaNormalizer.cleanAlbumTitle(
                                    appearsOn[i].title,
                                  ),
                                  subtitle: appearsOn[i].year.isNotEmpty
                                      ? appearsOn[i].year
                                      : appearsOn[i].type,
                                  onTap: () => _openAlbum(
                                    _Release(
                                      appearsOn[i].title,
                                      appearsOn[i].coverUrl,
                                      browseId: appearsOn[i].browseId,
                                      year: appearsOn[i].year,
                                      type: appearsOn[i].type,
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            if (podcasts.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Podcasts & Episodes',
                                onSeeAll: () => _showAllSection(
                                  title: 'Podcasts & Episodes',
                                  albumPlaylistArtwork: false,
                                  subtitle: name,
                                  entries: [
                                    for (final p in podcasts)
                                      _ArtistSheetEntry(
                                        title: p.title,
                                        subtitle: p.subtitle ?? 'Podcast',
                                        coverUrl: p.coverUrl,
                                        onTap: () => Navigator.push(
                                          context,
                                          ZenPageRoute(
                                            builder: (_) => AlbumScreen(
                                              albumTitle: p.title,
                                              artistName: name,
                                              coverUrl: p.coverUrl,
                                              browseId: p.browseId,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              _Shelf(
                                key: const PageStorageKey('artist-podcasts'),
                                albumPlaylistArtwork: false,
                                count: podcasts.length,
                                builder: (i) => _Cover(
                                  albumPlaylistArtwork: false,
                                  url: podcasts[i].coverUrl,
                                  title: podcasts[i].title,
                                  subtitle: podcasts[i].subtitle ?? 'Podcast',
                                  onTap: () => Navigator.push(
                                    context,
                                    ZenPageRoute(
                                      builder: (_) => AlbumScreen(
                                        albumTitle: podcasts[i].title,
                                        artistName: name,
                                        coverUrl: podcasts[i].coverUrl,
                                        browseId: podcasts[i].browseId,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            if (related.isNotEmpty) ...[
                              ArtistSectionHeader(
                                'Similar Artists',
                                onSeeAll: () => _showAllSection(
                                  title: 'Similar Artists',
                                  subtitle: 'Similar to $name',
                                  entries: [
                                    for (final r in related)
                                      _ArtistSheetEntry(
                                        title: r.name,
                                        subtitle: 'Artist',
                                        coverUrl: r.imageUrl,
                                        circular: true,
                                        onTap: () => Navigator.push(
                                          context,
                                          ZenPageRoute(
                                            builder: (_) => ArtistScreen(
                                              artistName: r.name,
                                              browseId:
                                                  (r.browseId != null &&
                                                      r.browseId!.isNotEmpty)
                                                  ? r.browseId
                                                  : null,
                                              imageUrl: r.imageUrl.isNotEmpty
                                                  ? r.imageUrl
                                                  : null,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              _Shelf(
                                key: const PageStorageKey('artist-related'),
                                count: related.length,
                                people: true,
                                builder: (i) => _Cover(
                                  url:
                                      ArtistService.getCachedAppleHero(
                                        related[i].name,
                                      ) ??
                                      related[i].imageUrl,
                                  title: related[i].name,
                                  subtitle: '',
                                  circular: true,
                                  onTap: () => Navigator.push(
                                    context,
                                    ZenPageRoute(
                                      builder: (_) => ArtistScreen(
                                        artistName: related[i].name,
                                        browseId:
                                            (related[i].browseId != null &&
                                                related[i].browseId!.isNotEmpty)
                                            ? related[i].browseId
                                            : null,
                                        imageUrl: related[i].imageUrl.isNotEmpty
                                            ? related[i].imageUrl
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                          SizedBox(
                            height: 180 + MediaQuery.paddingOf(context).bottom,
                          ),
                        ]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_showBio)
              Positioned.fill(
                child: FadeTransition(
                  opacity: _bioReveal,
                  child: SlideTransition(
                    position: _bioSlide,
                    child: Semantics(
                      scopesRoute: true,
                      namesRoute: true,
                      label: 'About $name',
                      explicitChildNodes: true,
                      child: _ArtistInfoPage(
                        name: name,
                        image: bannerImg.isNotEmpty ? bannerImg : img,
                        bio: bio,
                        tint: _tint,
                        statValue: _statValue,
                        statLabel: _statLabel,
                        genre: _resolvedGenre ?? _artistProfile?.genre ?? '',
                        backdropMode: backdropMode,
                        scroll: _bioSc,
                        heroHeight: heroH,
                        heroImageHeight: heroImgH,
                        introOffset: heroSpace,
                        reduceMotion: reduce,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: DynamicIslandHeader(
                title: name,
                showBack: true,
                scrollController: _showBio ? _bioSc : _sc,
                revealOffset: _showBio ? heroSpace - 52 : heroSpace - 40,
                height: _artistUnit(context, 32),
                horizontalMargin: _artistUnit(context, 8.5),
                topPadding: math.max(
                  MediaQuery.paddingOf(context).top + 4,
                  _artistUnit(context, 51),
                ),
                scrollBackdropTint: backdropMode == 'black'
                    ? Colors.black
                    : _tint,
                showProfile: false,
                leading: _ArtistNavButton(
                  _showBio ? Icons.close_rounded : Icons.arrow_back,
                  _showBio ? 'Close' : 'Back',
                  () {
                    HapticFeedback.lightImpact();
                    if (_showBio) {
                      unawaited(_closeArtistInfo());
                    } else {
                      Navigator.pop(context);
                    }
                  },
                ),
                trailingWidth: _artistUnit(context, 32),
                trailing: _showBio
                    ? null
                    : Builder(
                        builder: (button) => IconPressRipple(
                          child: _ArtistNavButton(
                            CupertinoIcons.ellipsis_vertical,
                            'More',
                            () {
                              final box =
                                  button.findRenderObject() as RenderBox?;
                              final anchor = box == null || !box.hasSize
                                  ? null
                                  : box.localToGlobal(
                                      box.size.center(Offset.zero),
                                    );
                              _menu(name, songs, img, anchor: anchor);
                            },
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  // Hold the configured surface behind the portrait, controls and shelves.
  Widget _backdrop(Color base, double heroH, String artistImg, String mode) =>
      Positioned.fill(
        child: ReleaseConfiguredBackdrop(
          mode: mode,
          scroll: _sc,
          color: base,
          coverUrl: artistImg,
          distance: heroH,
          animate: _routeActive && _appResumed && _heroVisible && !_showBio,
          maxDarken: .48,
        ),
      );

  /// Full-bleed image: slow drift + tilt parallax, liquid edge into the tint.
  Widget _fullArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    final cacheWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round()
            .clamp(480, 1200);
    final quickPreviewUrl =
        (widget.imageUrl != null &&
            widget.imageUrl!.isNotEmpty &&
            widget.imageUrl != banner)
        ? widget.imageUrl!
        : ((avatar.isNotEmpty && avatar != banner) ? avatar : '');

    final Widget imageWidget;
    if (banner.isEmpty) {
      imageWidget = quickPreviewUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: quickPreviewUrl,
              memCacheWidth: cacheWidth,
              fit: BoxFit.cover,
              width: double.infinity,
              height: heroImgH,
              alignment: Alignment.topCenter,
              fadeInDuration: Duration.zero,
              placeholder: (c, u) => ColoredBox(color: base),
              errorWidget: (c, u, e) => ColoredBox(color: base),
            )
          : ColoredBox(color: base);
    } else {
      imageWidget = Stack(
        fit: StackFit.expand,
        children: [
          if (quickPreviewUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: quickPreviewUrl,
              memCacheWidth: cacheWidth,
              fit: BoxFit.cover,
              width: double.infinity,
              height: heroImgH,
              alignment: Alignment.topCenter,
              fadeInDuration: Duration.zero,
              placeholder: (c, u) => ColoredBox(color: base),
              errorWidget: (c, u, e) => ColoredBox(color: base),
            ),
          CachedNetworkImage(
            imageUrl: banner,
            memCacheWidth: cacheWidth,
            fit: BoxFit.cover,
            width: double.infinity,
            height: heroImgH,
            alignment: Alignment.topCenter,
            useOldImageOnUrlChange: true,
            fadeInDuration: const Duration(milliseconds: 180),
            placeholder: (c, u) => quickPreviewUrl.isNotEmpty
                ? const SizedBox.shrink()
                : ColoredBox(color: base),
            errorWidget: (c, u, e) => banner != avatar && avatar.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: avatar,
                    memCacheWidth: cacheWidth,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: heroImgH,
                    alignment: Alignment.topCenter,
                    errorWidget: (_, _, _) => ColoredBox(color: base),
                  )
                : (quickPreviewUrl.isNotEmpty
                      ? const SizedBox.shrink()
                      : ColoredBox(color: base)),
          ),
        ],
      );
    }

    final Widget heroMedia =
        (_heroVideoReady &&
            _heroVideo != null &&
            _heroVideo!.value.isInitialized)
        ? Stack(
            fit: StackFit.expand,
            children: [
              imageWidget,
              Positioned.fill(
                child: FittedBox(
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: _heroVideo!.value.size.width > 0
                        ? _heroVideo!.value.size.width
                        : 1080,
                    height: _heroVideo!.value.size.height > 0
                        ? _heroVideo!.value.size.height
                        : 1080,
                    child: VideoPlayer(_heroVideo!),
                  ),
                ),
              ),
            ],
          )
        : imageWidget;

    if (banner.isEmpty && quickPreviewUrl.isEmpty && !_heroVideoReady) {
      return ColoredBox(color: base);
    }
    return ArtistPortrait(art: heroMedia, titleTop: heroH - footerH);
  }

  /// The reference holds the portrait sharp at first. The image drifts
  /// slowly, then dissolves in the final part of the hero's collapse.
  Widget _heroArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH, {
    bool fadeToMesh = false,
  }) {
    final full = _fullArt(base, heroH, heroImgH, banner, avatar, footerH);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: heroImgH,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _sc,
          child: RepaintBoundary(child: full),
          builder: (_, child) => ArtistScrollPortrait(
            offset: _offset,
            heroHeight: heroH,
            reduceMotion: _reduceMotion,
            fadeToMesh: fadeToMesh,
            child: child!,
          ),
        ),
      ),
    );
  }
}

/// Nested pages keep the original AppShell and Dynamic Island.
class ArtistSectionPage extends StatefulWidget {
  const ArtistSectionPage({
    super.key,
    required this.title,
    required this.slivers,
    this.onEndReached,
  });
  final String title;
  final List<Widget> slivers;
  final VoidCallback? onEndReached;
  @override
  State<ArtistSectionPage> createState() => _ArtistSectionPageState();
}

class _ArtistSectionPageState extends State<ArtistSectionPage> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_handleScroll);
  }

  void _handleScroll() {
    final cb = widget.onEndReached;
    if (cb == null || !_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 360) {
      cb();
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_handleScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
          controller: _scroll,
          physics: const ClampingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height:
                    math.max(
                      MediaQuery.paddingOf(context).top + 4,
                      _artistUnit(context, 51),
                    ) +
                    _artistUnit(context, 44),
              ),
            ),
            ...widget.slivers,
            SliverToBoxAdapter(
              child: SizedBox(
                height: 180 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DynamicIslandHeader(
            title: widget.title,
            showBack: true,
            showProfile: false,
            height: _artistUnit(context, 32),
            horizontalMargin: _artistUnit(context, 8.5),
            topPadding: math.max(
              MediaQuery.paddingOf(context).top + 4,
              _artistUnit(context, 51),
            ),
            backIcon: Icons.arrow_back_rounded,
            backIconSize: _artistUnit(context, 17),
            alwaysShowTitle: true,
            scrollController: _scroll,
            onBack: () => Navigator.maybePop(context),
          ),
        ),
      ],
    ),
  );
}

class _ArtistInfoPage extends StatelessWidget {
  const _ArtistInfoPage({
    required this.name,
    required this.image,
    required this.bio,
    required this.tint,
    required this.statValue,
    required this.statLabel,
    required this.genre,
    required this.backdropMode,
    required this.scroll,
    required this.heroHeight,
    required this.heroImageHeight,
    required this.introOffset,
    required this.reduceMotion,
  });

  final String name, image, statValue, statLabel, genre, backdropMode;
  final _ParsedBio bio;
  final Color tint;
  final ScrollController scroll;
  final double heroHeight, heroImageHeight, introOffset;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final hasArtwork = image.isNotEmpty;
    final base = backdropMode == 'black'
        ? Colors.black
        : Color.lerp(tint, const Color(0xFF141419), .30)!;
    final introTop = hasArtwork
        ? introOffset + 10
        : MediaQuery.paddingOf(context).top + 68;
    final bottomInset = 180 + MediaQuery.paddingOf(context).bottom;

    return ColoredBox(
      color: base,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: ReleaseConfiguredBackdrop(
              mode: backdropMode,
              scroll: scroll,
              color: base,
              coverUrl: image,
              distance: heroHeight,
              animate: false,
              maxDarken: .55,
            ),
          ),
          if (hasArtwork)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: heroImageHeight,
              child: IgnorePointer(
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: scroll,
                    child: RepaintBoundary(
                      child: CachedNetworkImage(
                        imageUrl: image,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        fadeInDuration: Duration.zero,
                        errorWidget: (_, _, _) => ColoredBox(color: base),
                      ),
                    ),
                    builder: (_, child) => ArtistScrollPortrait(
                      offset: scroll.hasClients ? scroll.offset : 0,
                      heroHeight: heroHeight,
                      reduceMotion: reduceMotion,
                      fadeToMesh: backdropMode == 'art_mesh',
                      biography: true,
                      child: child!,
                    ),
                  ),
                ),
              ),
            ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: .12),
                    Colors.black.withValues(alpha: .35),
                  ],
                  stops: const [0, .44, 1],
                ),
              ),
            ),
          ),
          CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
            controller: scroll,
            primary: false,
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(24, introTop, 24, bottomInset),
                sliver: SliverToBoxAdapter(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 32,
                                height: 1.08,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.9,
                              ),
                            ),
                          ),
                          if (genre.trim().isNotEmpty ||
                              statValue.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 28,
                              runSpacing: 12,
                              children: [
                                if (genre.trim().isNotEmpty)
                                  _BioFact(label: 'Genre', value: genre),
                                if (statValue.isNotEmpty)
                                  _BioFact(label: statLabel, value: statValue),
                              ],
                            ),
                          ],
                          if (bio.text.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            const Divider(height: 1, color: Colors.white24),
                            const SizedBox(height: 20),
                            Semantics(
                              header: true,
                              child: const Text(
                                'About',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              bio.text,
                              style: const TextStyle(
                                color: Color(0xFFF0EDF1),
                                fontSize: 16,
                                height: 1.52,
                              ),
                            ),
                          ],
                          if (bio.links.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final link in bio.links)
                                  _LinkChip(link: link),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BioFact extends StatelessWidget {
  const _BioFact({required this.label, required this.value});

  final String label, value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      const SizedBox(height: 3),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _PaginatedSongsPage extends StatefulWidget {
  const _PaginatedSongsPage({
    required this.initial,
    required this.artistName,
    required this.onPlay,
    this.endpoint,
  });

  final List<Track> initial;
  final String artistName;
  final ({String browseId, String? params})? endpoint;
  final void Function(List<Track> tracks, int index) onPlay;

  @override
  State<_PaginatedSongsPage> createState() => _PaginatedSongsPageState();
}

class _PaginatedSongsPageState extends State<_PaginatedSongsPage> {
  late final List<Track> _tracks = [...widget.initial];
  late final Set<String> _seenIds = {for (final t in widget.initial) t.id};
  String? _continuation;
  bool _loading = false;
  bool _initialLoaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.endpoint != null) {
      unawaited(_loadMore(initial: true));
    }
  }

  Future<void> _loadMore({bool initial = false}) async {
    if (_loading) return;
    if (!initial && (_continuation == null || _continuation!.isEmpty)) return;
    setState(() => _loading = true);
    try {
      final res = await ArtistService.instance.loadSectionSongs(
        browseId: initial ? widget.endpoint?.browseId : null,
        params: initial ? widget.endpoint?.params : null,
        continuation: initial ? null : _continuation,
        artistName: widget.artistName,
      );
      if (!mounted) return;
      setState(() {
        _initialLoaded = true;
        _continuation = res.continuation;
        for (final t in res.items) {
          if (_seenIds.add(t.id)) {
            _tracks.add(t);
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() => _initialLoaded = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ArtistSectionPage(
      title: 'Top Songs',
      onEndReached: _initialLoaded ? () => unawaited(_loadMore()) : null,
      slivers: [
        SliverList.builder(
          itemCount: _tracks.length,
          itemBuilder: (ctx, i) =>
              Selector<PlayerState, ({String? id, bool playing})>(
                selector: (_, p) =>
                    (id: p.currentTrack?.id, playing: p.isPlaying),
                builder: (_, p, _) => _SongRow(
                  track: _tracks[i],
                  current: p.id == _tracks[i].id,
                  playing: p.id == _tracks[i].id && p.playing,
                  onTap: () => widget.onPlay(_tracks, i),
                ),
              ),
        ),
        if (_loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CupertinoActivityIndicator(color: Colors.white70),
              ),
            ),
          ),
      ],
    );
  }
}

class _PaginatedEntriesPage extends StatefulWidget {
  const _PaginatedEntriesPage({
    required this.title,
    required this.initial,
    required this.albumPlaylistArtwork,
    this.endpoint,
    this.loadPage,
  });

  final String title;
  final List<_ArtistSheetEntry> initial;
  final bool albumPlaylistArtwork;
  final ({String browseId, String? params})? endpoint;
  final Future<({List<_ArtistSheetEntry> items, String? continuation})>
      Function(String? continuation)? loadPage;

  @override
  State<_PaginatedEntriesPage> createState() => _PaginatedEntriesPageState();
}

class _PaginatedEntriesPageState extends State<_PaginatedEntriesPage> {
  late final List<_ArtistSheetEntry> _entries = [...widget.initial];
  late final Set<String> _seen = {
    for (final e in widget.initial) '${e.title.toLowerCase()}|${e.subtitle}',
  };
  String? _continuation;
  bool _loading = false;
  bool _initialLoaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.endpoint != null && widget.loadPage != null) {
      unawaited(_loadMore(initial: true));
    }
  }

  Future<void> _loadMore({bool initial = false}) async {
    final loader = widget.loadPage;
    if (loader == null || _loading) return;
    if (!initial && (_continuation == null || _continuation!.isEmpty)) return;
    setState(() => _loading = true);
    try {
      final res = await loader(initial ? null : _continuation);
      if (!mounted) return;
      setState(() {
        _initialLoaded = true;
        _continuation = res.continuation;
        for (final e in res.items) {
          final key = '${e.title.toLowerCase()}|${e.subtitle}';
          if (_seen.add(key)) {
            _entries.add(e);
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() => _initialLoaded = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = _entries.every((e) => e.circular);
    final videos = _entries.every((e) => e.isVideo);
    final classic =
        widget.albumPlaylistArtwork &&
        !people &&
        !videos &&
        AlbumPlaylistCards.classic(context);
    final viewport = MediaQuery.sizeOf(context).width;
    final grid = AlbumPlaylistCards.grid(viewport);

    return ArtistSectionPage(
      title: widget.title,
      onEndReached: _initialLoaded ? () => unawaited(_loadMore()) : null,
      slivers: [
        if (people)
          SliverList.builder(
            itemCount: _entries.length,
            itemBuilder: (_, i) {
              final e = _entries[i];
              return _Press(
                scale: .98,
                onTap: e.onTap,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: _artistUnit(context, 17),
                  ),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: _artistUnit(context, 40),
                        child: _Img(
                          e.coverUrl,
                          circular: true,
                          targetSize: 160,
                        ),
                      ),
                      SizedBox(width: _artistUnit(context, 10)),
                      Expanded(
                        child: Container(
                          height: math.max(
                            _artistUnit(context, 48),
                            _artistTextRoom(context, 14, 1) + 8,
                          ),
                          alignment: Alignment.centerLeft,
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: Colors.white12,
                                width: .5,
                              ),
                            ),
                          ),
                          child: Text(
                            e.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _artistUnit(context, 14),
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: classic ? grid.inset : _artistUnit(context, 17),
            ),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: classic ? grid.columns : 2,
                crossAxisSpacing:
                    classic ? AlbumPlaylistCards.gap : _artistUnit(context, 10),
                mainAxisSpacing: _artistUnit(context, 14),
                mainAxisExtent:
                    (classic
                            ? grid.width
                            : (viewport - _artistUnit(context, 44)) / 2) *
                        (videos ? 9 / 16 : 1) +
                    _artistTextRoom(context, 12.5, 1) +
                    _artistTextRoom(context, 11.5, 1) +
                    _artistUnit(context, 18),
              ),
              itemCount: _entries.length,
              itemBuilder: (_, i) {
                final e = _entries[i];
                return _Press(
                  scale: .98,
                  onTap: e.onTap,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: e.isVideo ? 16 / 9 : 1,
                        child: _Img(
                          e.coverUrl,
                          radius: classic
                              ? AlbumPlaylistCards.radius
                              : _artistUnit(context, 4),
                          targetSize: e.isVideo ? 720 : 400,
                        ),
                      ),
                      SizedBox(height: _artistUnit(context, 5)),
                      Text(
                        e.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _artistUnit(context, 12.5),
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      if (e.subtitle.isNotEmpty)
                        Text(
                          e.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: _artistUnit(context, 11.5),
                            color: Colors.white70,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (_loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CupertinoActivityIndicator(color: Colors.white70),
              ),
            ),
          ),
      ],
    );
  }
}
