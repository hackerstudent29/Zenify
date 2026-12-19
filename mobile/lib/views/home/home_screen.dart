// ignore_for_file: unused_element
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../design_system/widgets/album_playlist_cards.dart';
import '../../design_system/widgets/favourite_songs_artwork.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/zen.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../details/artist_screen.dart';
import '../details/artist_popup.dart';
import '../details/category_screen.dart';
import '../../models/artist_ref.dart';
import '../../design_system/widgets/interactive_artists_text.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/country_service.dart';
import '../../services/listening_history_service.dart';
import '../../services/innertube_service.dart';
import '../../services/media_router.dart';
import '../../services/recommendation_engine.dart';
import '../../services/suggest_less_service.dart';
import '../../services/user_preferences_service.dart';
import '../../services/update_service.dart';
import '../../utils/media_normalizer.dart';
import '../../services/apple_editorial_service.dart';
import '../../services/artwork_color_service.dart';
import '../../services/auth_state.dart';
import '../../services/settings_service.dart';
import '../../services/smart_queue_engine.dart';
import '../details/album_screen.dart';
import '../new/editorial_playlist_screen.dart';
import '../insights/insights_screen.dart';
import 'home_catalog.dart';
import 'home_taste.dart';

part 'home_artwork.dart';
part 'home_cards.dart';

/* ------------------------------------------------------------------ */
/*  Physics primitives                                                  */
/* ------------------------------------------------------------------ */
const _kPressSpring = SpringDescription(mass: 1, stiffness: 430, damping: 38);
const _kRevealSpring = SpringDescription(mass: 1, stiffness: 170, damping: 22);

/// Apple Music media-card corner radius (minimal, not bubbly).
const double _kCardR = 4;

const _kGray = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
]);

const _kHeroTextShadows = <Shadow>[
  Shadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 1)),
];

/// Horizontal shelf physics: flings settle on a card with a real spring.
class SnapSpringPhysics extends ScrollPhysics {
  const SnapSpringPhysics({
    super.parent,
    required this.itemExtent,
    this.portrait = false,
  });
  final bool portrait;
  final double itemExtent;

  @override
  SnapSpringPhysics applyTo(ScrollPhysics? ancestor) => SnapSpringPhysics(
    parent: buildParent(ancestor),
    itemExtent: itemExtent,
    portrait: portrait,
  );

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: portrait ? 145 : 106,
    ratio: 1.0,
  );

  double _target(ScrollMetrics m, double velocity) {
    final page = m.pixels / itemExtent;
    final tol = toleranceFor(m).velocity;

    // Retain the drag position and project short fast throws across compact cards.
    final direction = velocity.sign;
    final extra = portrait
        ? 0
        : (velocity.abs() * .13 / itemExtent).floor().clamp(0, 2);
    final t = velocity.abs() <= tol
        ? page.roundToDouble()
        : (velocity.isNegative ? page.floorToDouble() : page.ceilToDouble()) +
              direction * extra;
    return (t * itemExtent)
        .clamp(m.minScrollExtent, m.maxScrollExtent)
        .toDouble();
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final target = _target(position, velocity);
    final delta = target - position.pixels;
    final settleVelocity = velocity.sign == delta.sign
        ? velocity.sign * math.min(velocity.abs(), delta.abs() * 14)
        : 0.0;
    if ((target - position.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      settleVelocity,
      tolerance: toleranceFor(position),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Press feedback with a real spring (squash on touch-down, bounce back on release).
class SpringPress extends StatefulWidget {
  const SpringPress({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.96,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<SpringPress> createState() => _SpringPressState();
}

class _SpringPressState extends State<SpringPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController.unbounded(vsync: this, value: 1);
  }

  void _to(double v) {
    if (SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
      return;
    }
    _c.animateWith(SpringSimulation(_kPressSpring, _c.value, v, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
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
}

/// Spring entrance (fade + rise). Slivers build lazily, so each section
/// animates in the moment it scrolls into view.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    void go() => _c.animateWith(SpringSimulation(_kRevealSpring, 0, 1, 0));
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
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) {
        final v = _c.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0).toDouble(),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 24),
            child: child,
          ),
        );
      },
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Small shared widgets                                                */
/* ------------------------------------------------------------------ */
class _Img extends StatelessWidget {
  const _Img(
    this.url, {
    this.radius = 10,
    this.circular = false,
    this.cacheWidth = 520,

    this.fallbackVideoId,
  });
  final String url;
  final double radius;
  final bool circular;
  final int cacheWidth;

  final String? fallbackVideoId;

  @override
  Widget build(BuildContext context) {
    final img = ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: cacheWidth,
      memCacheWidth: cacheWidth,
      isArtistAvatar: circular,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: Container(color: AppColors.surface2),
      errorWidget: Container(
        color: AppColors.surface2,
        child: Icon(
          circular ? CupertinoIcons.person_fill : Icons.music_note_rounded,
          color: AppColors.textTertiary,
        ),
      ),
    );
    if (circular) return ClipOval(child: img);
    if (radius <= 0) return img;
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: img);
  }
}

/// Dynamic artist avatar that checks cache and asynchronously resolves authentic InnerTube image
class _ArtistAvatarDynamic extends StatefulWidget {
  const _ArtistAvatarDynamic({
    super.key,
    this.onResolved,
    required this.artistName,
    this.initialUrl = '',
    this.size = 56,
  });
  final String artistName;
  final String initialUrl;
  final ValueChanged<String>? onResolved;
  final double size;

  @override
  State<_ArtistAvatarDynamic> createState() => _ArtistAvatarDynamicState();
}

class _ArtistAvatarDynamicState extends State<_ArtistAvatarDynamic> {
  String _url = '';

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _ArtistAvatarDynamic old) {
    super.didUpdateWidget(old);
    if (old.artistName != widget.artistName ||
        old.initialUrl != widget.initialUrl) {
      _resolve();
    }
  }

  void _resolve() {
    _url = "";
    if (widget.initialUrl.isNotEmpty) {
      _url = widget.initialUrl;
      return;
    }
    final cached = ArtistService.getCachedAvatar(widget.artistName);
    if (cached != null && cached.isNotEmpty) {
      _url = cached;
      return;
    }
    final requestName = widget.artistName;
    ArtistService.resolveArtistAvatar(requestName).then((resolved) {
      if (mounted && widget.artistName == requestName && resolved.isNotEmpty) {
        setState(() => _url = resolved);
        widget.onResolved?.call(resolved);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_url.isNotEmpty) {
      return _Img(_url, circular: true, cacheWidth: 280);
    }
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: const BoxDecoration(
        color: AppColors.surface2,
        shape: BoxShape.circle,
      ),
      child: const Icon(
        CupertinoIcons.person_fill,
        color: AppColors.textTertiary,
        size: 22,
      ),
    );
  }
}

/// Duotone artwork (grey image washed with a colour) - Apple's category look.
class _TintedArt extends StatelessWidget {
  const _TintedArt({
    required this.url,
    required this.color,
    required this.size,
  });
  final String url;
  final Color color;
  final double size;
  final double radius = 12;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColorFiltered(
              colorFilter: _kGray,
              child: _Img(url, radius: 0, cacheWidth: 300),
            ),
            ColoredBox(color: color.withValues(alpha: 0.62)),
          ],
        ),
      ),
    );
  }
}

typedef _EqBars = EqualizerBars;

/// Section title with Apple's trailing chevron. Optional small line above.
class _SecHeader extends StatelessWidget {
  const _SecHeader({required this.title, this.overline, this.onMore});
  final String title;
  final String? overline;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        rootPageUnit(context, 17),
        rootPageUnit(context, 19),
        rootPageUnit(context, 17),
        rootPageUnit(context, 10),
      ),
      child: SpringPress(
        scale: 0.985,
        onTap: onMore,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (overline != null && overline!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        overline!.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          color: AppColors.textSecondary,
                          fontSize: rootPageUnit(context, 11),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro Display',
                            color: Colors.white,
                            height: 1.2,
                            fontSize: rootPageUnit(context, 17.5),
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.45,
                          ),
                        ),
                      ),
                      if (onMore != null) ...[
                        const SizedBox(width: 4),
                        Icon(
                          CupertinoIcons.chevron_right,
                          color: AppColors.textSecondary,
                          size: rootPageUnit(context, 13),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Shelf extends StatefulWidget {
  const _Shelf({
    required this.height,
    required this.itemExtent,
    required this.count,
    required this.builder,
    this.leadId,
    this.portrait = false,
    this.classicCards = false,
  });
  final double height, itemExtent;
  final bool classicCards, portrait;
  final int count;
  final Widget Function(BuildContext, int) builder;
  final String? leadId;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  final ScrollController _sc = ScrollController();

  @override
  void didUpdateWidget(covariant _Shelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.leadId != null &&
        oldWidget.leadId != null &&
        widget.leadId != oldWidget.leadId &&
        _sc.hasClients &&
        _sc.offset > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_sc.hasClients || _sc.offset <= 0) return;
        _sc.animateTo(
          0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gap = widget.classicCards
        ? AlbumPlaylistCards.gap
        : rootPageUnit(context, 10);
    final gutter = widget.classicCards
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    return SizedBox(
      height: widget.height,
      child: ListView.builder(
        controller: _sc,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(
          left: gutter,
          right: math.max(0.0, gutter - gap),
        ),
        physics: SnapSpringPhysics(
          portrait: widget.portrait,
          parent: const BouncingScrollPhysics(),
          itemExtent: widget.itemExtent,
        ),
        itemExtent: widget.itemExtent,
        itemCount: widget.count,
        addAutomaticKeepAlives: false,
        // ignore: deprecated_member_use
        cacheExtent: widget.itemExtent,
        itemBuilder: (c, i) => RepaintBoundary(
          child: Padding(
            padding: EdgeInsets.only(right: gap),
            child: widget.builder(c, i),
          ),
        ),
      ),
    );
  }
}

/// Frosted round play button (Apple Music artwork overlay).
class _GlassPlay extends StatelessWidget {
  const _GlassPlay({required this.playing, this.size = 42, this.solid = false});
  final bool playing;
  final double size;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: a, child: c),
      ),
      child: playing
          ? _EqBars(
              key: const ValueKey('eq'),
              playing: true,
              height: size * 0.38,
            )
          : Icon(
              Icons.play_arrow_rounded,
              key: const ValueKey('pl'),
              color: solid ? Colors.black : Colors.white,
              size: size * 0.62,
            ),
    );
    if (solid) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: playing ? AppColors.accent : Colors.white,
          shape: BoxShape.circle,
        ),
        child: icon,
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.28),
        shape: BoxShape.circle,
      ),
      child: icon,
    );
  }
}

/* ------------------------------------------------------------------ */
/*  HERO - Apple Music "Top Picks" carousel                             */
/*  Caption above the artwork, big square media card, soft parallax.    */
/* ------------------------------------------------------------------ */
class _CoverCard extends StatelessWidget {
  const _CoverCard({
    required this.url,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.artists,
    this.playing = false,
    this.current = false,
    this.classicArtwork = false,
  });
  final String url, title, subtitle;
  final List<ArtistRef>? artists;
  final VoidCallback onTap;
  final bool playing, current;
  final bool classicArtwork;
  final bool circular = false;

  @override
  Widget build(BuildContext context) {
    final radius = classicArtwork
        ? AlbumPlaylistCards.radius
        : rootPageUnit(context, 6);
    return SpringPress(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: circular
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                shape: circular ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: circular ? null : BorderRadius.circular(radius),
                border: classicArtwork
                    ? Border.all(color: Colors.white12, width: .5)
                    : null,
              ),
              child: ClipRRect(
                borderRadius: circular
                    ? BorderRadius.circular(999)
                    : BorderRadius.circular(radius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Img(
                      url,
                      circular: circular,
                      radius: radius,
                      cacheWidth: 400,
                    ),
                    if (current)
                      ColoredBox(
                        color: Colors.black.withValues(alpha: 0.44),
                        child: Center(
                          child: Container(
                            width: 52.0,
                            height: 52.0,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.52),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: _EqBars(playing: playing, size: 30.0),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: rootPageUnit(context, 7)),
          Text(
            MediaNormalizer.cleanCompactTitle(title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: circular ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontFamily: 'SF Pro',
              color: current ? AppColors.accent : Colors.white,
              fontSize: rootPageUnit(context, 13),
              fontWeight: FontWeight.w500,
              letterSpacing: -0.23,
              height: 1.25,
            ),
          ),
          if (artists != null && artists!.isNotEmpty && !circular)
            InteractiveArtistsText(
              artists: artists!,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'SF Pro',
                color: Color(0xFF8E8E93),
                fontSize: rootPageUnit(context, 12),
                fontWeight: FontWeight.w400,
                letterSpacing: -0.23,
                height: 1.25,
              ),
            )
          else
            Text(
              circular
                  ? (subtitle.trim().isNotEmpty &&
                            subtitle.trim().toLowerCase() != 'unknown artist'
                        ? subtitle.trim()
                        : 'Artist')
                  : MediaNormalizer.formatArtists(subtitle),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: circular ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                fontFamily: 'SF Pro',
                color: Color(0xFF8E8E93),
                fontSize: rootPageUnit(context, 12),
                fontWeight: FontWeight.w400,
                letterSpacing: -0.23,
                height: 1.25,
              ),
            ),
        ],
      ),
    );
  }
}

/// 16:9 widescreen video card for home screen (artwork, clean title, and artist).
String _homeVideoArtistLabel(Track track) {
  final raw = track.artist.trim();
  if (raw.isEmpty ||
      raw.toLowerCase() == 'unknown artist' ||
      raw.toLowerCase() == 'youtube music' ||
      MediaNormalizer.isDistributorOrLabel(raw) ||
      MediaNormalizer.isNonArtistCreditSegment(raw)) {
    final extracted = MediaNormalizer.extractArtistsFromVideoTitle(track.title);
    if (extracted.isNotEmpty &&
        !MediaNormalizer.isDistributorOrLabel(extracted) &&
        !MediaNormalizer.isNonArtistCreditSegment(extracted)) {
      return extracted;
    }
    return '';
  }
  final formatted = MediaNormalizer.formatArtists(raw);
  if (formatted.isEmpty ||
      formatted.toLowerCase() == 'unknown artist' ||
      MediaNormalizer.isDistributorOrLabel(formatted) ||
      MediaNormalizer.isNonArtistCreditSegment(formatted)) {
    return '';
  }
  return formatted;
}

class _HomeVideoCard extends StatelessWidget {
  const _HomeVideoCard({
    required this.track,
    required this.onTap,
    this.current = false,
    this.playing = false,
  });

  final Track track;
  final VoidCallback onTap;
  final bool current, playing;

  @override
  Widget build(BuildContext context) {
    final artistLabel = _homeVideoArtistLabel(track);
    final cleanTitle = MediaNormalizer.cleanVideoTitle(
      track.title,
      knownArtists: artistLabel,
    );
    return SpringPress(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(rootPageUnit(context, 4)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(rootPageUnit(context, 4)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Img(
                      track.coverUrl,
                      radius: rootPageUnit(context, 4),
                      cacheWidth: 720,
                      fallbackVideoId: track.id,
                    ),
                    if (current)
                      ColoredBox(
                        color: Colors.black.withValues(alpha: 0.44),
                        child: Center(
                          child: Container(
                            width: 52.0,
                            height: 52.0,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.52),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: _EqBars(playing: playing, size: 30.0),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: rootPageUnit(context, 5)),
          Text(
            cleanTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro',
              color: current ? AppColors.accent : Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.23,
              height: 1.25,
            ),
          ),
          if (artistLabel.isNotEmpty)
            Text(
              artistLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'SF Pro',
                color: Color(0xFF8E8E93),
                fontSize: 15,
                fontWeight: FontWeight.w400,
                letterSpacing: -0.23,
                height: 1.25,
              ),
            ),
        ],
      ),
    );
  }
}

/// Apple-style artwork card with a frosted caption bar (time-of-day shelf).
class _FrostCard extends StatelessWidget {
  const _FrostCard({
    required this.track,
    required this.current,
    required this.playing,
    required this.onTap,
  });
  final Track track;
  final bool current, playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpringPress(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_kCardR),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_kCardR),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Img(
                track.coverUrl,
                radius: 0,
                cacheWidth: 420,
                fallbackVideoId: track.id,
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: Colors.black.withValues(alpha: 0.58),
                  padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              MediaNormalizer.cleanCompactTitle(track.title),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: current
                                    ? AppColors.accent
                                    : Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              MediaNormalizer.formatArtists(track.artist),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: current
                            ? _EqBars(playing: playing, height: 12)
                            : const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Large Apple "New Music" card: art, accent overline, title, artist.
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.track,
    required this.tag,
    required this.current,
    required this.playing,
    required this.onTap,
  });
  final Track track;
  final String tag;
  final bool current, playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpringPress(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_kCardR),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.38),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_kCardR),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Img(
                      track.coverUrl,
                      radius: 0,
                      cacheWidth: 420,
                      fallbackVideoId: track.id,
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: _GlassPlay(playing: current && playing, size: 36),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            tag.toUpperCase(),
            maxLines: 1,
            style: const TextStyle(
              color: AppColors.accent,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            MediaNormalizer.cleanCompactTitle(track.title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: current ? AppColors.accent : Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            MediaNormalizer.formatArtists(track.artist),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

/// Landscape card on a flat surface: art, index, title, artist, play.
class _WideCard extends StatelessWidget {
  const _WideCard({
    required this.track,
    required this.index,
    required this.onTap,
  });
  final Track track;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpringPress(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(_kCardR),
        ),
        child: Row(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: _Img(
                  track.coverUrl,
                  radius: 8,
                  cacheWidth: 240,
                  fallbackVideoId: track.id,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${index + 1}'.padLeft(2, '0'),
                    style: const TextStyle(
                      color: AppColors.textTertiary,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    MediaNormalizer.cleanCompactTitle(track.title),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    MediaNormalizer.formatArtists(track.artist),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const _GlassPlay(playing: false, size: 34, solid: true),
          ],
        ),
      ),
    );
  }
}

/// One editorial collage page: 1 big tile + 2 small (mirrored on odd pages). (unchanged)
class _GalleryCluster extends StatelessWidget {
  const _GalleryCluster({
    required this.tracks,
    required this.flip,
    required this.width,
    required this.height,
    required this.onPlay,
  });
  final List<Track> tracks;
  final bool flip;
  final double width, height;
  final void Function(int local) onPlay;

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    final n = tracks.length;
    final big = height;
    final rest = width - big - gap;

    Widget tile(int k, double w, double h, bool large) => SizedBox(
      width: w,
      height: h,
      child: _GalleryTile(
        track: tracks[k],
        large: large,
        onTap: () => onPlay(k),
      ),
    );

    final bigTile = tile(0, n == 1 ? width : big, height, true);
    final kids = <Widget>[bigTile];
    if (n == 2) {
      kids
        ..add(const SizedBox(width: gap))
        ..add(tile(1, rest, height, false));
    } else if (n >= 3) {
      kids
        ..add(const SizedBox(width: gap))
        ..add(
          Column(
            children: [
              tile(1, rest, (height - gap) / 2, false),
              const SizedBox(height: gap),
              tile(2, rest, (height - gap) / 2, false),
            ],
          ),
        );
    }
    return SizedBox(
      width: width,
      height: height,
      child: Row(children: flip ? kids.reversed.toList() : kids),
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    required this.track,
    required this.large,
    required this.onTap,
  });
  final Track track;
  final bool large;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = large ? 22.0 : 16.0;
    final pad = large ? 14.0 : 10.0;
    return SpringPress(
      onTap: onTap,
      scale: 0.97,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(r),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Img(
                track.coverUrl,
                radius: 0,
                cacheWidth: large ? 480 : 360,
                fallbackVideoId: track.id,
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: large ? 0.8 : 0.85),
                    ],
                    stops: const [0.4, 1],
                  ),
                ),
              ),
              if (large)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.4),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              Positioned(
                left: pad,
                right: pad,
                bottom: pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      MediaNormalizer.cleanCompactTitle(track.title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: large ? 20 : 12.5,
                        height: 1.05,
                        fontWeight: large ? FontWeight.w800 : FontWeight.w700,
                        letterSpacing: large ? -0.5 : -0.1,
                      ),
                    ),
                    if (large) ...[
                      const SizedBox(height: 3),
                      Text(
                        MediaNormalizer.formatArtists(track.artist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 13,
                        ),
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

/// Grey artwork washed with a colour (used inside mix tiles).
class _Duo extends StatelessWidget {
  const _Duo(this.url, this.color);
  final String url;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColorFiltered(
          colorFilter: _kGray,
          child: _Img(url, radius: 0, cacheWidth: 420),
        ),
        ColoredBox(color: color.withValues(alpha: 0.55)),
      ],
    );
  }
}

class _MixSpec {
  const _MixSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.gradient,
    required this.icon,
    required this.covers,
  });
  final String id, title, subtitle;
  final List<Color> gradient;
  final IconData icon;
  final List<String> covers;
}

/// Apple "Made for You" mix tile styled like Search Browse Categories poster cards.
class _MixTile extends StatelessWidget {
  const _MixTile({
    required this.spec,
    required this.active,
    required this.playing,
    required this.onTap,
  });
  final _MixSpec spec;
  final bool active, playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = spec.gradient;
    const radius = 12.0;
    final seed = spec.title.hashCode.abs();
    return SpringPress(
      onTap: onTap,
      scale: 0.97,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: g.first.withValues(alpha: 0.28),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _BrowsePosterArt(
                primary: g.first,
                secondary: g.last,
                seed: seed,
                covers: spec.covers,
                icon: spec.icon,
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 26, 12, 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.56),
                      ],
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              spec.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                height: 1.08,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                                shadows: [
                                  Shadow(
                                    color: Colors.black.withValues(alpha: 0.45),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              active && playing ? 'Now playing' : spec.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.80),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _GlassPlay(playing: active && playing, size: 34),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                top: 12,
                child: Row(
                  children: [
                    Icon(spec.icon, color: Colors.white, size: 15),
                    const SizedBox(width: 5),
                    Text(
                      'MIX',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: active ? 0.72 : 0.14,
                      ),
                      width: active ? 1.5 : 0.75,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Apple-style circular artist (shelf item).
class _ArtistCircle extends StatefulWidget {
  const _ArtistCircle({
    required this.name,
    required this.image,
    required this.onTap,
  });
  final String name, image;
  final VoidCallback onTap;

  @override
  State<_ArtistCircle> createState() => _ArtistCircleState();
}

class _ArtistCircleState extends State<_ArtistCircle> {
  String _resolvedUrl = '';

  @override
  void initState() {
    super.initState();
    _checkAvatar();
  }

  @override
  void didUpdateWidget(covariant _ArtistCircle old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image || old.name != widget.name) {
      _checkAvatar();
    }
  }

  void _checkAvatar() {
    if (widget.image.isNotEmpty) {
      _resolvedUrl = widget.image;
      return;
    }
    final cached = ArtistService.getCachedAvatar(widget.name);
    if (cached != null && cached.isNotEmpty) {
      _resolvedUrl = cached;
      return;
    }
    final requestedName = widget.name;
    _resolvedUrl = '';
    ArtistService.resolveArtistAvatar(requestedName).then((url) {
      if (mounted &&
          widget.name == requestedName &&
          widget.image.isEmpty &&
          url.isNotEmpty) {
        setState(() => _resolvedUrl = url);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final effectiveImg = widget.image.isNotEmpty ? widget.image : _resolvedUrl;
    return SpringPress(
      onTap: widget.onTap,
      scale: 0.94,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.surface2,
              ),
              child: effectiveImg.isNotEmpty
                  ? _Img(effectiveImg, circular: true, cacheWidth: 400)
                  : const Center(
                      child: Icon(
                        CupertinoIcons.person_fill,
                        color: Colors.white54,
                        size: 52,
                      ),
                    ),
            ),
          ),
          SizedBox(height: rootPageUnit(context, 7)),
          Text(
            widget.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'SF Pro Display',
              color: Colors.white,
              fontSize: rootPageUnit(context, 13),
              height: 1.2,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-width artist feature: art, gradient, name, play.
class _ArtistBanner extends StatelessWidget {
  const _ArtistBanner({
    required this.artist,
    required this.overline,
    required this.coverUrl,
    required this.onPlay,
    required this.onOpen,
  });
  final String artist, overline, coverUrl;
  final VoidCallback onPlay, onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: SpringPress(
        scale: 0.985,
        onTap: onOpen,
        child: SizedBox(
          height: 210,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_kCardR),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.38),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_kCardR),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Img(coverUrl, radius: 0, cacheWidth: 900),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.85),
                        ],
                        stops: const [0.35, 1],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 70,
                    bottom: 16,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          overline.toUpperCase(),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          artist,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'SF Pro Display',
                            color: Colors.white,
                            fontSize: 28,
                            height: 1.04,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 14,
                    bottom: 14,
                    child: SpringPress(
                      scale: 0.9,
                      onTap: onPlay,
                      child: const _GlassPlay(playing: false, size: 44),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// #1 chart feature card.
class _ChartHeroCard extends StatelessWidget {
  const _ChartHeroCard({
    required this.track,
    required this.onTap,
    required this.playing,
    required this.current,
  });
  final Track track;
  final VoidCallback onTap;
  final bool playing, current;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: SpringPress(
        scale: 0.985,
        onTap: onTap,
        child: SizedBox(
          height: 200,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_kCardR),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.38),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_kCardR),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Img(track.coverUrl, radius: 0, cacheWidth: 900),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.85),
                        ],
                        stops: const [0.35, 1],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    top: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        '#1',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 70,
                    bottom: 16,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MediaNormalizer.cleanCompactTitle(track.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: current ? AppColors.accent : Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          MediaNormalizer.formatArtists(track.artist),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 14,
                    bottom: 14,
                    child: _GlassPlay(playing: current && playing, size: 44),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _homeTrackHeight(BuildContext context) => math.max(
  rootPageUnit(context, 48),
  MediaQuery.textScalerOf(context).scale(rootPageUnit(context, 14)) * 1.2 +
      MediaQuery.textScalerOf(context).scale(rootPageUnit(context, 11.5)) *
          1.2 +
      8,
);

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.track,
    required this.current,
    required this.playing,
    required this.onTap,
    this.rank,
    this.subtitleAlbum = false,
    this.divider = true,
  });
  final dynamic track;
  final bool current, playing, subtitleAlbum, divider;
  final int? rank;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpringPress(
      scale: 0.975,
      onTap: onTap,
      child: SizedBox(
        height: _homeTrackHeight(context),
        child: Stack(
          children: [
            Row(
              children: [
                if (rank != null)
                  SizedBox(
                    width: 32,
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        color: rank! <= 3
                            ? Colors.white
                            : AppColors.textSecondary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                SizedBox(
                  width: rootPageUnit(context, 40),
                  height: rootPageUnit(context, 40),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Img(
                        track.coverUrl,
                        radius: rootPageUnit(context, 4),
                        cacheWidth: 160,
                        fallbackVideoId: track.id,
                      ),
                      if (current)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(
                              rootPageUnit(context, 4),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: _EqBars(playing: playing, height: 16),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: rootPageUnit(context, 10)),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MediaNormalizer.cleanCompactTitle(track.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: current ? AppColors.accent : Colors.white,
                          fontSize: rootPageUnit(context, 14),
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: InteractiveArtistsText(
                              artists: track is Track
                                  ? track.resolvedArtists
                                  : (track.artist as String),
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: rootPageUnit(context, 11.5),
                              ),
                              maxLines: 1,
                            ),
                          ),
                          if (subtitleAlbum &&
                              track.album != null &&
                              track.album.toString().isNotEmpty &&
                              track.album != 'Single') ...[
                            Text(
                              ' • ',
                              style: TextStyle(
                                color: AppColors.textTertiary,
                                fontSize: rootPageUnit(context, 11.5),
                              ),
                            ),
                            Flexible(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  if (track is Track) {
                                    MediaRouter.openForTrack(
                                      context,
                                      track,
                                      forceSingle:
                                          !AlbumResolver.isValidAlbumTitle(
                                            track.album,
                                          ) ||
                                          AlbumResolver.isSingleReleaseTitle(
                                            track.album,
                                          ),
                                      useShellTab: true,
                                    );
                                  } else {
                                    MediaRouter.openRelease(
                                      context,
                                      albumTitle: '${track.album ?? ''}',
                                      artistName: '${track.artist ?? ''}',
                                      coverUrl: track.coverUrl as String?,
                                      useShellTab: true,
                                    );
                                  }
                                },
                                child: Text(
                                  MediaNormalizer.cleanCompactTitle(
                                    track.album,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.textTertiary,
                                    fontSize: rootPageUnit(context, 11.5),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Builder(
                    builder: (anchorContext) => IconButton(
                      icon: const Icon(
                        CupertinoIcons.ellipsis_vertical,
                        color: AppColors.textTertiary,
                        size: 22,
                      ),
                      onPressed: () {
                        final p = context.read<PlayerState>();
                        final resolvedArtists = track is Track
                            ? track.resolvedArtists
                            : ArtistRef.splitFromName(track.artist as String?);
                        ZenDropdown.showTrackMenu(
                          context: context,
                          anchor: ZenDropdown.anchorOf(anchorContext),
                          track: track is Track ? track : null,
                          trackTitle: track.title,
                          artistName: track.artist,
                          albumName: track.album,
                          coverUrl: track.coverUrl,
                          onPlayNext: () => p.playNext(track),
                          onPlayLater: () => p.playLast(track),
                          onGoToArtist: () {
                            if (resolvedArtists.length > 1) {
                              showArtistPopup(
                                context,
                                artists: resolvedArtists,
                              );
                            } else if (resolvedArtists.isNotEmpty) {
                              Navigator.push(
                                context,
                                ZenPageRoute(
                                  builder: (_) => ArtistScreen(
                                    artistName: resolvedArtists.first.name,
                                  ),
                                ),
                              );
                            }
                          },
                          onGoToAlbum: track is Track
                              ? (AlbumResolver.isValidAlbumTitle(track.album)
                                    ? () => MediaRouter.openForTrack(
                                        context,
                                        track,
                                        forceSingle:
                                            AlbumResolver.isSingleReleaseTitle(
                                              track.album,
                                            ),
                                        useShellTab: true,
                                      )
                                    : null)
                              : (track.album.isNotEmpty &&
                                        track.album != 'Single'
                                    ? () => MediaRouter.openRelease(
                                        context,
                                        albumTitle: '${track.album}',
                                        artistName: '${track.artist ?? ''}',
                                        coverUrl: track.coverUrl as String?,
                                        useShellTab: true,
                                      )
                                    : null),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
            if (divider)
              Positioned(
                left: rootPageUnit(context, 50) + (rank != null ? 32 : 0),
                right: 0,
                bottom: 0,
                child: Container(height: 0.5, color: AppColors.hairline),
              ),
          ],
        ),
      ),
    );
  }
}

enum _RowStyle { plain, grouped, ranked }

/// Swipeable pages of song rows: plain list, rounded group, or numbered chart.
class _PagedRows extends StatefulWidget {
  const _PagedRows({
    required this.tracks,
    required this.rows,
    required this.player,
    required this.onPlay,
  });
  final List<dynamic> tracks;
  final int rows;
  final PlayerState player;
  final void Function(int index) onPlay;
  final _RowStyle style = _RowStyle.plain;
  final bool album = false;
  final int rankOffset = 0;

  @override
  State<_PagedRows> createState() => _PagedRowsState();
}

class _PagedRowsState extends State<_PagedRows> {
  final _pc = PageController(viewportFraction: 0.9);

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final tracks = widget.tracks;
    final pages = (tracks.length / rows).ceil();
    final grouped = widget.style == _RowStyle.grouped;

    return SizedBox(
      height: rows * _homeTrackHeight(context),
      child: PageView.builder(
        controller: _pc,
        padEnds: false,
        physics: const PageScrollPhysics(parent: BouncingScrollPhysics()),
        itemCount: pages,
        itemBuilder: (_, p) {
          final list = Column(
            children: List.generate(rows, (r) {
              final i = p * rows + r;
              if (i >= tracks.length)
                return SizedBox(height: _homeTrackHeight(context));
              final t = tracks[i];
              final cur = widget.player.currentTrack?.id == t.id;
              return _SongRow(
                track: t,
                current: cur,
                playing: cur && widget.player.isPlaying,
                rank: widget.style == _RowStyle.ranked
                    ? i + 1 + widget.rankOffset
                    : null,
                subtitleAlbum: widget.album,
                divider: !(grouped && r == rows - 1),
                onTap: () => widget.onPlay(i),
              );
            }),
          );
          return RepaintBoundary(
            child: Padding(
              padding: EdgeInsets.only(
                left: p == 0
                    ? rootPageUnit(context, 17)
                    : rootPageUnit(context, 8),
                right: rootPageUnit(context, 8),
              ),
              child: grouped
                  ? Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.surface2,
                        borderRadius: BorderRadius.circular(_kCardR),
                      ),
                      child: list,
                    )
                  : list,
            ),
          );
        },
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Categories - auto-drifting marquee of Apple-style browse tiles      */
/*  (unchanged)                                                         */
/* ------------------------------------------------------------------ */
class _Genre {
  const _Genre(this.name, this.icon, this.color);
  final String name;
  final IconData icon;
  final Color color;
}

const _genres = [
  _Genre('Pop', Icons.star_rounded, Color(0xFFFA2D48)),
  _Genre('Hip-Hop', Icons.mic_rounded, Color(0xFF8E5CE6)),
  _Genre('Chill', Icons.spa_rounded, Color(0xFF1FA2B8)),
  _Genre('Romance', Icons.favorite_rounded, Color(0xFFFF375F)),
  _Genre('Workout', Icons.fitness_center_rounded, Color(0xFFFF9F0A)),
  _Genre('Party', Icons.celebration_rounded, Color(0xFFBF5AF2)),
  _Genre('Focus', Icons.center_focus_strong_rounded, Color(0xFF1FB86B)),
  _Genre('Sleep', Icons.nightlight_round, Color(0xFF4A5AA8)),
  _Genre('Indie', Icons.headphones_rounded, Color(0xFF0A84FF)),
  _Genre('Dance', Icons.nightlife_rounded, Color(0xFFFF2D95)),
  _Genre('Rock', Icons.electric_bolt_rounded, Color(0xFF8B5A2B)),
  _Genre('Jazz', Icons.piano_rounded, Color(0xFFB8860B)),
];

class _ShelfArtwork extends StatelessWidget {
  const _ShelfArtwork(this.color, this.icon);

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: color,
      child: FractionallySizedBox(
        widthFactor: .65,
        heightFactor: .65,
        child: FittedBox(child: Icon(icon, color: Colors.white70)),
      ),
    );
  }
}

const _moods = {
  'Relax': (
    tint: Color(0xff34B8FF),
    query: 'calm acoustic chill',
    caption: 'Soft sounds for a slower moment.',
  ),
  'Focus': (
    tint: Color(0xffff8b01),
    query: 'focus instrumental study',
    caption: 'Instrumentals for deep concentration.',
  ),
  'Love': (
    tint: Color(0xffff52a7),
    query: 'romantic love',
    caption: 'Love songs for every kind of romance.',
  ),
  'Energy': (
    tint: Color(0xff1dbb36),
    query: 'energy workout upbeat',
    caption: 'High energy for your next workout.',
  ),
  'Heartbreak': (
    tint: Color(0xfff63a23),
    query: 'heartbreak sad breakup',
    caption: 'Songs to keep you company.',
  ),
  'Feeling Blue': (
    tint: Color(0xff283fbb),
    query: 'sad melancholic',
    caption: 'Reflective tracks for quieter days.',
  ),
  'Feel Good': (
    tint: Color(0xffffb200),
    query: 'happy feel good upbeat',
    caption: 'An upbeat mix to lift your mood.',
  ),
};
Color _browseHue(Color c, double deg, {double l = 0}) {
  final h = HSLColor.fromColor(c);
  return h
      .withHue((h.hue + deg) % 360)
      .withLightness((h.lightness + l).clamp(0.08, 0.72))
      .toColor();
}

/// Search Browse Categories duotone photo + gradient blend poster art,
/// shared by Home's Moods & Genres and Made for You cards.
class _BrowsePosterArt extends StatelessWidget {
  const _BrowsePosterArt({
    required this.primary,
    required this.secondary,
    required this.seed,
    required this.covers,
    required this.icon,
  });

  final Color primary;
  final Color secondary;
  final int seed;
  final List<String> covers;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cover = covers.isEmpty ? '' : covers[seed % covers.length];

    return ColoredBox(
      color: primary,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: 0.74,
                heightFactor: 1,
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(primary, BlendMode.multiply),
                  child: ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      0.50,
                      0.85,
                      0.17,
                      0,
                      24,
                      0.50,
                      0.85,
                      0.17,
                      0,
                      24,
                      0.50,
                      0.85,
                      0.17,
                      0,
                      24,
                      0,
                      0,
                      0,
                      1,
                      0,
                    ]),
                    child: CachedNetworkImage(
                      imageUrl: cover,
                      memCacheWidth: 360,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      fadeInDuration: const Duration(milliseconds: 260),
                      errorWidget: (_, _, _) => Align(
                        alignment: const Alignment(0.7, 0),
                        child: Icon(
                          icon,
                          size: 54,
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            Align(
              alignment: const Alignment(0.7, 0),
              child: Icon(
                icon,
                size: 54,
                color: Colors.white.withValues(alpha: 0.28),
              ),
            ),
          // Blend the duotone photo smoothly into the flat color on the left
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [primary, primary.withValues(alpha: 0)],
                stops: const [0.18, 0.62],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrowseMeshPainter extends CustomPainter {
  const _BrowseMeshPainter({required this.pal, required this.seed});
  final List<Color> pal;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = pal[0]);
    const fx = [1, 1, 2, 1];
    const fy = [1, 2, 1, 2];
    final r = math.max(size.width, size.height) * 0.8;
    for (var i = 0; i < 4; i++) {
      final ph = seed * 1.7 + i * 1.57;
      final c = Offset(
        size.width * (0.5 + 0.55 * math.sin(ph * fx[i])),
        size.height * (0.5 + 0.55 * math.cos(ph * 1.3 * fy[i])),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  pal[i + 1].withValues(alpha: 0.95),
                  pal[i + 1].withValues(alpha: 0.0),
                ],
              ).createShader(
                Rect.fromCircle(center: c, radius: r * (0.7 + 0.1 * i)),
              ),
      );
    }
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Colors.black.withValues(alpha: 0.40), Colors.transparent],
          stops: const [0.0, 0.62],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BrowseMeshPainter old) => old.seed != seed;
}

class _BrowseMiniCard extends StatelessWidget {
  const _BrowseMiniCard({
    required this.url,
    required this.size,
    required this.pal,
    required this.icon,
  });

  final String url;
  final double size;
  final List<Color> pal;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(size * 0.18);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: br,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [pal[2], pal[3]],
                ),
              ),
              child: Icon(
                icon,
                size: size * 0.4,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
            if (url.isNotEmpty)
              CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: 200,
                memCacheHeight: 200,
                fadeInDuration: const Duration(milliseconds: 220),
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  "See all" sheet (rendered above everything via the root navigator)  */
/* ------------------------------------------------------------------ */
class _ListEntry {
  const _ListEntry({
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.onTap,
    this.track,
    this.circular = false,
    this.closeOnTap = false,
  });
  final String title, subtitle, cover;
  final Track? track;
  final bool circular, closeOnTap;
  final VoidCallback onTap;
}

class _HomeSectionPage extends StatefulWidget {
  const _HomeSectionPage({
    required this.title,
    required this.entries,
    required this.player,
  });
  final String title;
  final List<_ListEntry> entries;
  final PlayerState player;

  @override
  State<_HomeSectionPage> createState() => _HomeSectionPageState();
}

class _HomeSectionPageState extends State<_HomeSectionPage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _menu(Track t) {
    HapticFeedback.selectionClick();
    ZenDropdown.showTrackMenu(context: context, track: t);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        ListenableBuilder(
          listenable: widget.player,
          builder: (context, _) {
            final cur = widget.player.currentTrack?.id;
            return CustomScrollView(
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
                          rootPageUnit(context, 51),
                        ) +
                        rootPageUnit(context, 44),
                  ),
                ),
                SliverList.builder(
                  itemCount: widget.entries.length,
                  itemBuilder: (_, i) {
                    final e = widget.entries[i];
                    final isCur = e.track != null && cur == e.track!.id;
                    return _SheetRow(
                      entry: e,
                      current: isCur,
                      playing: isCur && widget.player.isPlaying,
                      onTap: e.onTap,
                      onMenu: e.track == null ? null : () => _menu(e.track!),
                    );
                  },
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 180 + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DynamicIslandHeader(
            title: widget.title,
            showBack: true,
            showProfile: false,
            height: rootPageUnit(context, 32),
            horizontalMargin: rootPageUnit(context, 8.5),
            topPadding: math.max(
              MediaQuery.paddingOf(context).top + 4,
              rootPageUnit(context, 51),
            ),
            backIcon: Icons.arrow_back_rounded,
            backIconSize: rootPageUnit(context, 17),
            alwaysShowTitle: true,
            scrollController: _scroll,
            onBack: () => Navigator.maybePop(context),
          ),
        ),
      ],
    ),
  );
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.entry,
    required this.current,
    required this.playing,
    required this.onTap,
    this.onMenu,
  });
  final _ListEntry entry;
  final bool current, playing;
  final VoidCallback onTap;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final isVid = entry.track?.isVideo == true;
    final coverSize = rootPageUnit(context, 40);
    final gap = rootPageUnit(context, 10.5);
    final left = rootPageUnit(context, 17);
    final right = rootPageUnit(context, 8);
    final radius = rootPageUnit(context, 4);
    final rowHeight = math.max(
      coverSize + rootPageUnit(context, 8),
      rootPageUnit(context, 14) * 1.25 + rootPageUnit(context, 11.5) * 1.25 + 6,
    );
    final thumbW = isVid ? rootPageUnit(context, 64) : coverSize;
    final thumbH = isVid ? rootPageUnit(context, 36) : coverSize;
    return SpringPress(
      scale: 0.985,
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
                    width: thumbW,
                    height: thumbH,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (entry.circular)
                          _ArtistAvatarDynamic(
                            artistName: entry.title,
                            initialUrl: entry.cover,
                            size: thumbW,
                          )
                        else
                          _Img(
                            entry.cover,
                            radius: radius,
                            circular: entry.circular,
                            cacheWidth: 160,
                          ),
                        if (current)
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(radius),
                            ),
                            alignment: Alignment.center,
                            child: _EqBars(playing: playing, height: 14),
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
                        Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: current ? AppColors.accent : Colors.white,
                            fontSize: rootPageUnit(context, 14),
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          entry.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .78),
                            fontSize: rootPageUnit(context, 11.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onMenu != null)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onMenu,
                      child: SizedBox(
                        width: math.max(36.0, rootPageUnit(context, 24)),
                        height: rowHeight,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: rootPageUnit(context, 5),
                            ),
                            child: Icon(
                              CupertinoIcons.ellipsis_vertical,
                              color: Colors.white.withValues(alpha: .78),
                              size: rootPageUnit(context, 16),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              left: left + thumbW + gap,
              right: right,
              bottom: 0,
              child: Container(
                height: .5,
                color: Colors.white.withValues(alpha: .13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Screen                                                              */
/* ------------------------------------------------------------------ */
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ScrollController _homeScrollController = ScrollController();
  int _refresh = 0;
  bool _loading = true;

  // Personalized telemetry & shelves
  List<Track> _recentHistory = [];
  List<Track> _rediscover = [];
  List<Track> _watchAgainVideos = [];
  List<Track> _rediscoverVideos = [];
  List<Track> _quickPicks = [];
  List<Track> _timeOfDayTracks = [];
  String _timeOfDayGreeting = 'Good day';
  String _timeOfDayMoodLabel = 'Curated for you';

  String? _favoriteArtist;
  List<Track> _favoriteArtistTracks = [];
  String? _secondFavoriteArtist;
  List<Track> _secondFavoriteArtistTracks = [];

  List<Track> _chartTracks = [];
  List<Track> _newReleases = [];
  List<Track> _homeVideos = [];
  List<ReleaseSummary> _homeAlbums = [];
  List<ReleaseSummary> _homeSingles = [];

  static bool _isAudioTrack(Track t) =>
      !t.isVideo &&
      !Track.detectIsVideo(t.title, t.album) &&
      t.album.toLowerCase() != 'music video' &&
      t.album.toLowerCase() != 'video';

  static List<Track> _allowAudio(Iterable<Track> list) => SuggestLessService
      .instance
      .filterTracks(list)
      .where(_isAudioTrack)
      .toList();

  @override
  void initState() {
    super.initState();
    CountryService.instance.countryNotifier.addListener(_onCountryChanged);
    UserPreferencesService.instance.prefsNotifier.addListener(
      _onCountryChanged,
    );
    ListeningHistoryService.instance.historyNotifier.addListener(
      _onHistoryChanged,
    );
    SuggestLessService.instance.addListener(_onSuggestLessChanged);
    LibraryStore.instance.addListener(_libraryChanged);
    _loadAllHomeData();
  }

  void _onSuggestLessChanged() {
    if (!mounted) return;
    final sl = SuggestLessService.instance;
    setState(() {
      _quickPicks = sl.filterTracks(_quickPicks);
      _newReleases = sl.filterTracks(_newReleases);
      _timeOfDayTracks = sl.filterTracks(_timeOfDayTracks);
      _chartTracks = sl.filterTracks(_chartTracks);
      _homeVideos = sl.filterTracks(_homeVideos);
      _favoriteArtistTracks = sl.filterTracks(_favoriteArtistTracks);
      _secondFavoriteArtistTracks = sl.filterTracks(
        _secondFavoriteArtistTracks,
      );
      _rediscover = sl.filterTracks(_rediscover);
      _watchAgainVideos = sl.filterTracks(_watchAgainVideos);
      _rediscoverVideos = sl.filterTracks(_rediscoverVideos);
    });
  }

  void _onCountryChanged() {
    _request++;
    if (mounted) {
      setState(() {
        _timeOfDayTracks = [];
        _quickPicks = [];
        _favoriteArtistTracks = [];
        _secondFavoriteArtistTracks = [];
        _newReleases = [];
        _chartTracks = [];
        _portraits.clear();
        _homeAlbums = [];
        _homeSingles = [];
        _homeVideos = [];
      });
    }
    _loadAllHomeData(refresh: true);
  }

  List<String> get _effectiveLanguages =>
      UserPreferencesService.instance.effectiveLanguages;

  String get _effectivePrimaryLanguage =>
      UserPreferencesService.instance.primaryEffectiveLanguage;

  List<String> get _effectiveGenres =>
      UserPreferencesService.instance.effectiveGenres;

  List<String> get _effectiveArtists =>
      UserPreferencesService.instance.effectiveArtists;

  final Set<String> _enrichedHomeVideoIds = <String>{};

  Future<void> _enrichVideoShelf(
    List<Track> source, {
    bool isHome = false,
    bool isWatchAgain = false,
    bool isRediscover = false,
    bool persistToHistory = false,
  }) async {
    if (source.isEmpty || !mounted) return;
    final candidates = <Track>[];
    for (final v in source) {
      final cleanId = v.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '').trim();
      if (cleanId.isEmpty) continue;
      if (InnerTubeService.needsVideoEnrichment(v) &&
          _enrichedHomeVideoIds.add(cleanId)) {
        candidates.add(v);
      } else {
        // Hydrate immediately from any already-cached video details without re-fetching
        final cached = InnerTubeService.instance.getCachedVideoDetails(cleanId);
        if (cached != null) {
          candidates.add(v);
        }
      }
    }
    if (candidates.isEmpty) return;

    await InnerTubeService.instance.enrichVideoTracks(
      candidates,
      maxConcurrent: 3,
      onBatchProgress: (updatedBatch) {
        if (!mounted || updatedBatch.isEmpty) return;
        final byId = <String, Track>{
          for (final u in updatedBatch)
            u.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '').trim(): u,
        };
        List<Track> applyUpdates(List<Track> target) {
          var changed = false;
          final out = List<Track>.of(target);
          for (var i = 0; i < out.length; i++) {
            final cid = out[i].id
                .replaceFirst(RegExp(r'^(yt-|yt:)'), '')
                .trim();
            final u = byId[cid];
            if (u != null &&
                (u.title != out[i].title ||
                    u.artist != out[i].artist ||
                    u.year != out[i].year)) {
              out[i] = u;
              changed = true;
            }
          }
          return changed ? out : target;
        }

        setState(() {
          if (isHome) _homeVideos = applyUpdates(_homeVideos);
          if (isWatchAgain) {
            _watchAgainVideos = applyUpdates(_watchAgainVideos);
          }
          if (isRediscover) {
            _rediscoverVideos = applyUpdates(_rediscoverVideos);
          }
        });
        if (persistToHistory) {
          ListeningHistoryService.instance.updateTrackMetadataBatch(
            updatedBatch,
          );
        }
      },
    );
  }

  void _onHistoryChanged() {
    if (mounted) {
      setState(() {
        _recentHistory = ListeningHistoryService.instance.getRecentTracks();
        _rediscover = ListeningHistoryService.instance.getRediscoverTracks();
        _watchAgainVideos = ListeningHistoryService.instance
            .getWatchAgainVideos();
        _rediscoverVideos = ListeningHistoryService.instance
            .getRediscoverVideos();
        final userArtists = _effectiveArtists;
        final fav =
            ListeningHistoryService.instance.getFavoriteArtist() ??
            (userArtists.isNotEmpty ? userArtists.first : null);
        final secondFav =
            ListeningHistoryService.instance.getSecondFavoriteArtist() ??
            (userArtists.length > 1 ? userArtists[1] : null);
        if (fav != _favoriteArtist) {
          _favoriteArtist = fav;
          if (fav != null) _loadFavoriteArtistTracks(fav);
        }
        if (secondFav != _secondFavoriteArtist) {
          _secondFavoriteArtist = secondFav;
          if (secondFav != null) _loadSecondFavoriteArtistTracks(secondFav);
        }
      });
      _enrichVideoShelf(
        _watchAgainVideos,
        isWatchAgain: true,
        persistToHistory: true,
      );
      _enrichVideoShelf(
        _rediscoverVideos,
        isRediscover: true,
        persistToHistory: true,
      );
    }
  }

  @override
  void dispose() {
    _homeScrollController.dispose();
    CountryService.instance.countryNotifier.removeListener(_onCountryChanged);
    UserPreferencesService.instance.prefsNotifier.removeListener(
      _onCountryChanged,
    );
    ListeningHistoryService.instance.historyNotifier.removeListener(
      _onHistoryChanged,
    );
    SuggestLessService.instance.removeListener(_onSuggestLessChanged);
    LibraryStore.instance.removeListener(_libraryChanged);
    super.dispose();
  }

  Future<void> _loadAllHomeData({bool refresh = false}) async {
    if (!mounted) return;
    if (!refresh) {
      setState(() => _loading = true);
    } else {
      _enrichedHomeVideoIds.clear();
      InnerTubeService.instance.clearCache();
    }

    try {
      final country = CountryService.instance.currentCountry;
      final userLangs = _effectiveLanguages;
      final userGenres = _effectiveGenres;
      final userArtists = _effectiveArtists;
      final primaryLang = _effectivePrimaryLanguage;
      final primaryGenre = userGenres.isNotEmpty ? userGenres.first : '';

      // 1. Load User Listening Telemetry (with saved onboarding tastes as Day-1 seed)
      _recentHistory = ListeningHistoryService.instance.getRecentTracks();
      _rediscover = ListeningHistoryService.instance.getRediscoverTracks();
      _watchAgainVideos = ListeningHistoryService.instance
          .getWatchAgainVideos();
      _rediscoverVideos = ListeningHistoryService.instance
          .getRediscoverVideos();
      _enrichVideoShelf(
        _watchAgainVideos,
        isWatchAgain: true,
        persistToHistory: true,
      );
      _enrichVideoShelf(
        _rediscoverVideos,
        isRediscover: true,
        persistToHistory: true,
      );
      _favoriteArtist =
          ListeningHistoryService.instance.getFavoriteArtist() ??
          (userArtists.isNotEmpty ? userArtists.first : null);
      final histSecond = ListeningHistoryService.instance
          .getSecondFavoriteArtist();
      final secondCandidates = <String>[
        if (histSecond != null && histSecond.trim().isNotEmpty) histSecond,
        ...userArtists,
      ];
      final secondPick = secondCandidates.firstWhere(
        (a) =>
            a.trim().isNotEmpty &&
            a.trim().toLowerCase() !=
                (_favoriteArtist ?? '').trim().toLowerCase(),
        orElse: () => '',
      );
      _secondFavoriteArtist = secondPick.isNotEmpty ? secondPick : null;

      // 2. Time-of-Day Context & Greeting (personalized to user's language & mood)
      final timeCtx = ListeningHistoryService.getTimeOfDayContext(primaryLang);
      _timeOfDayGreeting = timeCtx.greeting;
      _timeOfDayMoodLabel = primaryGenre.isNotEmpty && primaryLang.isNotEmpty
          ? '$primaryLang $primaryGenre • ${timeCtx.greeting}'
          : timeCtx.moodLabel;

      final pendingTasks = <Future<void>>[];

      // 3. Time-of-day shelf powered by Global Recommendation Engine
      pendingTasks.add(
        RecommendationEngine.instance
            .getTimeOfDayRecommendations(forceRefresh: refresh)
            .then((tracks) {
              if (mounted && tracks.isNotEmpty) {
                setState(
                  () => _timeOfDayTracks = tracks.where(_isAudioTrack).toList(),
                );
              }
            })
            .catchError((_) {}),
      );

      // 4. Truly Personalized Quick Picks (Made for You):
      pendingTasks.add(
        RecommendationEngine.instance
            .getPersonalizedQuickPicks(forceRefresh: refresh)
            .then((tracks) {
              if (mounted && tracks.isNotEmpty) {
                setState(() {
                  _quickPicks = tracks.where(_isAudioTrack).toList();
                  _loading = false;
                });
              }
            })
            .catchError((_) {}),
      );

      // 5. #1 Favorite Artist Spotlight
      if (_favoriteArtist != null && _favoriteArtist!.isNotEmpty) {
        pendingTasks.add(
          RecommendationEngine.instance
              .getFavoriteArtistTracks(_favoriteArtist!, forceRefresh: refresh)
              .then((tracks) {
                if (mounted && tracks.isNotEmpty) {
                  setState(
                    () => _favoriteArtistTracks = tracks
                        .where(_isAudioTrack)
                        .toList(),
                  );
                }
              })
              .catchError((_) {}),
        );
      }

      // 6. #2 Favorite Artist Spotlight
      if (_secondFavoriteArtist != null && _secondFavoriteArtist!.isNotEmpty) {
        pendingTasks.add(
          RecommendationEngine.instance
              .getFavoriteArtistTracks(
                _secondFavoriteArtist!,
                forceRefresh: refresh,
              )
              .then((tracks) {
                if (mounted && tracks.isNotEmpty) {
                  setState(
                    () => _secondFavoriteArtistTracks = tracks
                        .where(_isAudioTrack)
                        .toList(),
                  );
                }
              })
              .catchError((_) {}),
        );
      }

      // 7. Multi-language New Releases strictly matching qualified languages & artists
      pendingTasks.add(
        RecommendationEngine.instance
            .getRecommendedNewReleases(forceRefresh: refresh)
            .then((tracks) {
              if (mounted && tracks.isNotEmpty) {
                setState(() {
                  _newReleases = tracks.where(_isAudioTrack).toList();
                  _loading = false;
                });
              }
            })
            .catchError((_) {}),
      );

      // 8. Regional Charts & Personalized Artists
      final chartsFutures = <Future>[
        InnerTubeService.instance
            .getCharts(countryCode: country.code, forceRefresh: refresh)
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () => (
                tracks: <Track>[],
                artists: <({String image, String name, String subs})>[],
              ),
            )
            .catchError(
              (_) => (
                tracks: <Track>[],
                artists: <({String image, String name, String subs})>[],
              ),
            ),
      ];
      if (primaryLang.isNotEmpty) {
        final genrePart = primaryGenre.isNotEmpty ? ' $primaryGenre' : '';
        chartsFutures.add(
          InnerTubeService.instance
              .search(
                'top $primaryLang$genrePart songs charts',
                forceRefresh: refresh,
              )
              .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
              .catchError((_) => <Track>[]),
        );
      } else if (primaryGenre.isNotEmpty) {
        chartsFutures.add(
          InnerTubeService.instance
              .search(
                'top ${country.name} $primaryGenre songs',
                forceRefresh: refresh,
              )
              .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
              .catchError((_) => <Track>[]),
        );
      }

      pendingTasks.add(
        Future.wait(chartsFutures)
            .then((results) async {
              if (!mounted) return;
              final chartData =
                  results[0]
                      as ({
                        List<({String image, String name, String subs})>
                        artists,
                        List<Track> tracks,
                      });
              final langChartTracks = results.length > 1
                  ? (results[1] as List<Track>)
                  : <Track>[];

              // Interleave language chart songs with national chart songs,
              // then filter & rank strictly by user's taste profile.
              final seen = <String>{};
              final combinedChartTracks = <Track>[];
              for (final t in langChartTracks.take(12)) {
                if (seen.add(t.id)) combinedChartTracks.add(t);
              }
              for (final t in chartData.tracks) {
                if (seen.add(t.id)) combinedChartTracks.add(t);
              }
              final recEngine = RecommendationEngine.instance;
              final tasteProfile = recEngine.buildTasteProfile();
              final rankedChartTracks =
                  (tasteProfile.recommendedLanguages.isNotEmpty ||
                      tasteProfile.favoriteArtists.isNotEmpty ||
                      tasteProfile.topListenedArtists.isNotEmpty ||
                      tasteProfile.preferredGenres.isNotEmpty)
                  ? recEngine.filterAndRankCandidates(
                      candidates: combinedChartTracks,
                      profile: tasteProfile,
                      limit: 16,
                      allowRecent: true,
                    )
                  : combinedChartTracks;

              if (!mounted) return;
              // Charts can supply a missing photo, never a recommendation seed.
              for (final a in chartData.artists) {
                if (a.image.isNotEmpty)
                  _portraits[a.name.trim().toLowerCase()] = a.image;
              }
              setState(() {
                if (rankedChartTracks.isNotEmpty) {
                  _chartTracks = _allowAudio(
                    rankedChartTracks,
                  ).take(16).toList();
                }
                _loading = false;
              });
            })
            .catchError((_) {}),
      );

      // 8b. Dedicated Verified Albums & Singles (Real AlbumItems, never raw songs)
      pendingTasks.add(
        InnerTubeService.instance
            .getHomeAlbumsAndSingles(
              countryCode: country.code,
              countryName: country.name,
              primaryLanguage: primaryLang,
              languages: userLangs,
              genres: userGenres,
              favoriteArtists: userArtists,
              forceRefresh: refresh,
            )
            .then((releases) {
              if (!mounted) return;
              final tasteProfile = RecommendationEngine.instance
                  .buildTasteProfile();
              final rankedAlbums = RecommendationEngine.instance
                  .filterAndRankReleases(
                    releases.albums,
                    profile: tasteProfile,
                    limit: 16,
                  );
              final rankedSingles = RecommendationEngine.instance
                  .filterAndRankReleases(
                    releases.singles,
                    profile: tasteProfile,
                    limit: 16,
                  );
              if (rankedAlbums.isNotEmpty || rankedSingles.isNotEmpty) {
                setState(() {
                  if (rankedAlbums.isNotEmpty) {
                    _homeAlbums = rankedAlbums;
                  }
                  if (rankedSingles.isNotEmpty) {
                    _homeSingles = rankedSingles;
                  }
                });
              }
            })
            .catchError((_) {}),
      );

      // 9. Dedicated Music Videos Shelf
      final vidGenrePart = primaryGenre.isNotEmpty ? ' $primaryGenre' : '';
      final vidQuery = primaryLang.isNotEmpty
          ? '$primaryLang$vidGenrePart music video songs'
          : '${country.name}$vidGenrePart top music video songs';
      pendingTasks.add(
        InnerTubeService.instance
            .searchVideos(vidQuery, forceRefresh: refresh)
            .then((videos) {
              if (mounted && videos.isNotEmpty) {
                final initialVids = SuggestLessService.instance
                    .filterTracks(videos)
                    .map((v) => v.copyWith(isVideo: true))
                    .take(12)
                    .toList();
                setState(() {
                  _homeVideos = initialVids;
                });
                _enrichVideoShelf(initialVids, isHome: true);
              }
            })
            .catchError((_) {}),
      );

      // Fallback guard: ensure loading spinner is dismissed after 3s on initial load
      if (!refresh) {
        Future.delayed(const Duration(milliseconds: 3000), () {
          if (mounted && _loading) setState(() => _loading = false);
        });
      } else {
        // When user pulls to refresh, actually await fresh shelf fetches (capped at 6s)
        // so the refresh indicator spins until real fresh data renders.
        await Future.wait(
          pendingTasks,
        ).timeout(const Duration(seconds: 8), onTimeout: () => const []);
        if (mounted) {
          setState(() => _loading = false);
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[HomeScreen] load error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadFavoriteArtistTracks(String artistName) async {
    try {
      final tracks = await InnerTubeService.instance.search('$artistName hits');
      if (mounted) {
        setState(() {
          _favoriteArtistTracks = _allowAudio(tracks).take(8).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _loadSecondFavoriteArtistTracks(String artistName) async {
    try {
      final tracks = await InnerTubeService.instance.search('$artistName hits');
      if (mounted) {
        setState(() {
          _secondFavoriteArtistTracks = _allowAudio(tracks).take(8).toList();
        });
      }
    } catch (_) {}
  }

  final _portraits = <String, String>{};
  HomeTaste? _taste;
  Object? _inputs;
  int _request = 0;
  void _libraryChanged() {
    if (mounted)
      setState(() {
        _taste = null;
      });
  }

  HomeTaste _personal() {
    final history = ListeningHistoryService.instance;
    final prefs = UserPreferencesService.instance.currentPrefs;
    final library = LibraryStore.instance;
    final inputs = (
      _recentHistory,
      _quickPicks,
      _newReleases,
      _favoriteArtistTracks,
      _secondFavoriteArtistTracks,
      _timeOfDayTracks,
      prefs,
      history.historyNotifier.value,
    );
    if (_inputs == inputs && _taste != null) return _taste!;
    _inputs = inputs;
    return _taste = HomeTaste(
      recent: history.getRecentTracks(limit: 60),
      liked: library.likedTracks.where(_isAudioTrack).toList(),
      candidates: [
        ..._quickPicks,
        ..._favoriteArtistTracks,
        ..._secondFavoriteArtistTracks,
        ..._timeOfDayTracks,
      ],
      releases: _newReleases,
      preferredArtists: [
        for (final a in prefs.favoriteArtists) a.name,
        for (final a in library.followedArtists) a.name,
      ],
      topArtists: history.getTopArtists(limit: 15),
      languages: [...prefs.languages, ...history.qualifiedListenedLanguages],
      genres: prefs.genres,
      sessions: history.getLocalSessions(),
      suppressed: SuggestLessService.instance.isSuppressed,
    );
  }

  void _openCollection(String key) {
    final item = homeCollections[key]!;
    _open(
      item.kind == AppleEditorialKind.album
          ? AlbumScreen(
              albumTitle: item.title,
              artistName: item.subtitle,
              coverUrl: item.artworkUrl,
            )
          : EditorialPlaylistScreen(playlist: item),
    );
  }

  Widget _editorial(String title) => _sec(
    'catalog-$title',
    _DiscoveryShelf(title, [
      for (final id in homeShelves[title]!)
        (
          name: homeCollections[id]!.title,
          subtitle: homeCollections[id]!.subtitle,
          art: _CatalogueArt(id),
          open: () => _openCollection(id),
        ),
    ]),
  );

  Future<void> _station({
    required String query,
    List<String> artists = const [],
    List<Track> local = const [],
  }) async {
    final token = ++_request;
    if (local.isNotEmpty) {
      play(local, 0);
      return;
    }
    final player = context.read<PlayerState>();
    final before = player.currentTrack?.id;
    HapticFeedback.lightImpact();
    try {
      final results = await InnerTubeService.instance
          .search(query)
          .timeout(const Duration(seconds: 12));
      if (!mounted || token != _request || before != player.currentTrack?.id)
        return;
      final allowed = _personal().clean(results);
      final pool = artists.isEmpty
          ? allowed
          : allowed
                .where(
                  (t) => t.artistNames.any(
                    (a) =>
                        artists.any((n) => n.toLowerCase() == a.toLowerCase()),
                  ),
                )
                .toList();
      if (pool.isNotEmpty) {
        play(pool, 0);
        return;
      }
    } catch (_) {
      if (!mounted || token != _request) return;
    }
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No tracks available for this station right now.'),
        ),
      );
  }

  // Sections are keyed on refresh only, so tapping a mood pill no longer rebuilds/resets every carousel.
  int get _seed => _refresh * 13;

  Widget _sec(String key, Widget child) => SliverToBoxAdapter(
    key: ValueKey('$_seed-$key'),
    child: Padding(
      padding: EdgeInsets.only(
        top: rootPageUnit(
          context,
          key == 'recent' || key == 'releases' ? 24 : 18,
        ),
      ),
      child: child,
    ),
  );

  void _open(Widget screen) =>
      Navigator.push(context, ZenPageRoute(builder: (_) => screen));

  void play(List<Track> list, int i) {
    _request++;
    if (list.isEmpty) return;
    HapticFeedback.lightImpact();
    final startIdx = i.clamp(0, list.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.homeSection,
      id: 'home',
      tracks: list,
      startTrack: list[startIdx],
    );
    context.read<PlayerState>().setQueue(
      list,
      startIndex: startIdx,
      context: ctx,
    );
  }

  List<_ListEntry> _trackEntries(List<Track> list) => [
    for (var i = 0; i < list.length; i++)
      _ListEntry(
        title: list[i].isVideo
            ? MediaNormalizer.cleanVideoTitle(
                list[i].title,
                knownArtists: _homeVideoArtistLabel(list[i]),
              )
            : MediaNormalizer.cleanCompactTitle(list[i].title),
        subtitle: list[i].isVideo
            ? (_homeVideoArtistLabel(list[i]).isNotEmpty
                  ? 'Music Video • ${_homeVideoArtistLabel(list[i])}'
                  : 'Music Video')
            : 'Song • ${MediaNormalizer.formatArtists(list[i].artist)}',
        cover: list[i].coverUrl,
        track: list[i],
        onTap: () => play(list, i),
      ),
  ];

  void _openSection({
    required String title,
    String? overline,
    required List<_ListEntry> entries,
  }) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    final player = context.read<PlayerState>();
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (_) =>
            _HomeSectionPage(title: title, entries: entries, player: player),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild only when the track / play state changes (not on every position tick).
    final player = context.read<PlayerState>();
    context.select<PlayerState, Object?>((p) => p.currentTrack?.id);
    context.select<PlayerState, bool>((p) => p.isPlaying);
    final country = CountryService.instance.currentCountry;
    final gap = rootPageUnit(context, 10);
    final cw = rootPageUnit(context, 146);
    final classicCards = AlbumPlaylistCards.classic(context);
    final releaseWidth = classicCards
        ? AlbumPlaylistCards.square(MediaQuery.sizeOf(context).width)
        : cw;
    final releaseExtent =
        releaseWidth + (classicCards ? AlbumPlaylistCards.gap : gap);
    final shelfGap = classicCards ? AlbumPlaylistCards.gap : gap;
    final artistSize = rootPageUnit(context, 134);
    final artistExt = artistSize + shelfGap;
    final videoWidth = rootPageUnit(context, 302);
    final videoExt = videoWidth + shelfGap;
    final scaler = MediaQuery.textScalerOf(context);
    final labels =
        scaler.scale(rootPageUnit(context, 12.5)) * 1.35 +
        scaler.scale(rootPageUnit(context, 11.5)) * 1.35 +
        rootPageUnit(context, 12);
    final artistLabels =
        scaler.scale(rootPageUnit(context, 13)) * 2.6 +
        rootPageUnit(context, 14);
    final videoH = videoWidth * 9 / 16 + labels;

    // Real dynamic audio-only datasets (strictly filtered from video songs)
    final audioHistory = _recentHistory.where(_isAudioTrack).toList();
    final audioRediscover = _rediscover.where(_isAudioTrack).toList();
    final audioQuickPicks = _quickPicks.where(_isAudioTrack).toList();
    final audioChartTracks = _chartTracks.where(_isAudioTrack).toList();

    final listenAgain = audioHistory.take(12).toList();
    final watchAgain = _watchAgainVideos.take(12).toList();
    final videoRediscover = _rediscoverVideos.take(12).toList();

    final quick = audioQuickPicks.take(12).toList();
    final charts = audioChartTracks.isNotEmpty
        ? audioChartTracks.take(12).toList()
        : const <Track>[];
    final taste = _personal();
    final prefs = UserPreferencesService.instance.currentPrefs;
    final displayName =
        context
            .select<AuthState?, String?>((a) => a?.user?.displayName)
            ?.trim() ??
        '';
    final firstName = (displayName.isEmpty ? prefs.displayName : displayName)
        .trim()
        .split(RegExp(r'\s+'))
        .first;
    final stationName =
        firstName.isEmpty ||
            firstName.contains('@') ||
            firstName.toLowerCase() == 'guest'
        ? 'Your Station'
        : "$firstName’s Station";
    final images = {
      ..._portraits,
      for (final a in LibraryStore.instance.followedArtists)
        if (a.cover.isNotEmpty) a.name.toLowerCase(): a.cover,
      for (final a in prefs.favoriteArtists)
        if (a.image.isNotEmpty) a.name.toLowerCase(): a.image,
    };
    _Portrait portrait(String n) => (
      name: n,
      image: images[n.toLowerCase()] ?? ArtistService.getCachedAvatar(n) ?? '',
    );
    final artistCards = taste.artists.take(10).map(portrait).toList();
    final artistStations = <_HeroItem>[];
    for (final lead in artistCards) {
      final group = taste.neighbours(lead.name);
      final groupTracks = taste.forArtists(group);
      final hasLead = groupTracks.any(
        (t) => t.artistNames.any(
          (a) => a.toLowerCase() == lead.name.toLowerCase(),
        ),
      );
      artistStations.add(
        _HeroItem(
          _HeroKind.artist,
          'Featuring ${lead.name}',
          group.length == 1
              ? "${lead.name} Station"
              : '${lead.name} & Similar Artists',
          () => _station(
            query: '${lead.name} songs',
            artists: group,
            local: hasLead ? groupTracks : const [],
          ),
          people: group.map(portrait).toList(),
        ),
      );
    }
    final picks = <_HeroItem>[], mixes = <_HeroItem>[];
    final seen = <String>{};
    void release(Iterable<Track> pool, String tag) {
      for (final track in pool) {
        if (track.coverUrl.isEmpty ||
            !seen.add(HomeTaste.signature(track.title, track.artist)))
          continue;
        picks.add(
          _HeroItem(
            _HeroKind.release,
            tag,
            MediaNormalizer.cleanCompactTitle(track.title),
            () => MediaRouter.openForTrack(
              context,
              track,
              forceSingle:
                  !AlbumResolver.isValidAlbumTitle(track.album) ||
                  AlbumResolver.isSingleReleaseTitle(track.album),
              useShellTab: true,
            ),
            art: track.coverUrl,
            subtitle: MediaNormalizer.formatArtists(track.artist),
          ),
        );
        return;
      }
    }

    void startMix(List<Track> pool) {
      final next = List<Track>.of(pool)..shuffle();
      play(next, 0);
    }

    final personal = _HeroItem(
      _HeroKind.station,
      'Made for You',
      stationName,
      () => startMix(taste.mix),
    );
    final favorites = _HeroItem(
      _HeroKind.favorites,
      'Made By You',
      'Favourite Songs',
      () => play(taste.favourites, 0),
      tint: const Color(0xff9e9e9e),
      subtitle: 'All the songs that made you reach for the star.',
    );
    final newMusic = _HeroItem(
      _HeroKind.mix,
      'Made for You',
      'New\nMusic',
      () => play(taste.fresh, 0),
      art: 'new',
      subtitle: taste.fresh
          .expand((t) => t.artistNames)
          .toSet()
          .take(5)
          .join(', '),
    );
    void moodRadio(String name) {
      final spec = _moods[name]!;
      _station(
        query: '${taste.language} ${spec.query} songs',
        local: taste.forMood(name),
      );
    }

    release(taste.fresh, 'New Release');
    release(taste.history, 'Listen Again');
    if (taste.mix.isNotEmpty) picks.add(personal);
    if (taste.favourites.isNotEmpty) picks.add(favorites);
    if (artistStations.isNotEmpty) picks.add(artistStations.first);
    if (taste.mood case final name?) {
      final spec = _moods[name]!;
      picks.add(
        _HeroItem(
          _HeroKind.mood,
          'Mood for You',
          name,
          () => moodRadio(name),
          art: name.toLowerCase().replaceAll(' ', ''),
          tint: spec.tint,
          subtitle: spec.caption,
        ),
      );
    }
    release(taste.fresh, 'New Release');
    if (taste.fresh.length >= 2) {
      picks.add(newMusic);
      mixes.add(newMusic);
    }
    if (taste.tamil)
      picks.add(
        _HeroItem(
          _HeroKind.playlist,
          'Picked for You',
          'Ultimate Tamil',
          () => _openCollection('ultimatetamil'),
          art: 'ultimatetamil',
          subtitle: 'Tamil hits and favourites from across the charts.',
        ),
      );
    if (artistStations.length > 1) picks.add(artistStations[1]);
    if (picks.isEmpty && taste.discovery.isNotEmpty)
      release(taste.discovery, 'Picked for You');
    if (taste.discovery.isNotEmpty) {
      mixes.add(
        _HeroItem(
          _HeroKind.mix,
          'Made for You',
          'Discovery\nMix',
          () => startMix(taste.discovery),
          subtitle: taste.discovery
              .expand((t) => t.artistNames)
              .toSet()
              .take(4)
              .join(', '),
        ),
      );
    }
    if (taste.favourites.isNotEmpty) mixes.add(favorites);
    final stations = <_ShelfEntry>[
      if (taste.mix.isNotEmpty)
        (
          name: stationName,
          subtitle: 'Radio Station',
          art: const _LivingArt('station'),
          open: personal.onTap,
        ),
      if (taste.discovery.isNotEmpty)
        (
          name: 'Discovery Station',
          subtitle: 'Radio Station',
          art: const _CatalogueArt('discoverystation'),
          open: () => startMix(taste.discovery),
        ),
      for (final a in artistStations)
        (
          name: a.title,
          subtitle: 'Radio Station',
          art: _ArtistDiscs(a.people),
          open: a.onTap,
        ),
    ];
    final moods = <_ShelfEntry>[
      for (final name in _moods.keys)
        (
          name: name,
          subtitle: 'Radio Station',
          art: _CatalogueArt(name.toLowerCase().replaceAll(' ', '')),
          open: () => moodRadio(name),
        ),
    ];
    Widget suggestions(
      String key,
      String heading,
      List<Track> songs, {
      String? overline,
    }) {
      return _sec(
        key,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SecHeader(
              title: heading,
              overline: overline,
              onMore: () =>
                  _openSection(title: heading, entries: _trackEntries(songs)),
            ),
            _Shelf(
              height: releaseWidth + labels,
              itemExtent: releaseExtent,
              classicCards: classicCards,
              count: songs.length,
              builder: (c, i) {
                final t = songs[i];
                return _CoverCard(
                  classicArtwork: classicCards,
                  url: t.coverUrl,
                  title: t.title,
                  subtitle: t.artist,
                  artists: t.resolvedArtists,
                  current: player.currentTrack?.id == t.id,
                  playing: player.isPlaying,
                  onTap: () => play(songs, i),
                );
              },
            ),
          ],
        ),
      );
    }

    List<Track> related(String lead) => taste
        .forArtists(taste.neighbours(lead))
        .where(
          (t) =>
              !t.artistNames.any((a) => a.toLowerCase() == lead.toLowerCase()),
        )
        .toList();
    final fans = artistCards.isEmpty
        ? <Track>[]
        : related(artistCards.first.name);
    final fans2 = artistCards.length < 2
        ? <Track>[]
        : related(artistCards[1].name);
    final source = taste.history.firstOrNull;
    final sourceGenre = source == null
        ? ''
        : SmartQueueEngine.detectGenre(source);
    final similar = source == null
        ? <Track>[]
        : taste.mix
              .where(
                (t) =>
                    t.id != source.id &&
                    (t.artistNames.any(source.artistNames.contains) ||
                        (sourceGenre.isNotEmpty &&
                            SmartQueueEngine.detectGenre(t) == sourceGenre)),
              )
              .toList();

    void playGenre(_Genre g) {
      HapticFeedback.selectionClick();
      final userLang = _effectivePrimaryLanguage;
      final q = userLang.isNotEmpty
          ? '$userLang ${g.name} hits'
          : '${g.name} hits';
      Navigator.push(
        context,
        ZenPageRoute(
          builder: (_) =>
              CategoryScreen(title: g.name, query: q, colors: [g.color]),
        ),
      );
    }

    final artistCount = artistCards.length;
    final homeHeaderTop =
        brandedRootHeaderTop(context) + rootPageUnit(context, 7);
    final homeHeaderHeight = rootPageUnit(context, 34);
    final homeHeaderExtent =
        homeHeaderTop + homeHeaderHeight + rootPageUnit(context, 6);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          RefreshIndicator(
            edgeOffset: homeHeaderExtent,
            displacement: 20.0,
            color: AppColors.crimson,
            backgroundColor: const Color(0xFF1C1C1E),
            triggerMode: RefreshIndicatorTriggerMode.anywhere,
            onRefresh: () async {
              HapticFeedback.lightImpact();
              await _loadAllHomeData(refresh: true);
              if (mounted) setState(() => _refresh++);
            },
            child: CustomScrollView(
              controller: _homeScrollController,
              physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              // ignore: deprecated_member_use
              cacheExtent: 320,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: homeHeaderExtent)),

                if (_loading && picks.isEmpty)
                  const SliverToBoxAdapter(
                    child: SizedBox(
                      height: 2,
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        backgroundColor: Colors.black,
                        color: Colors.white30,
                      ),
                    ),
                  ),
                // In-App Update Banner
                SliverToBoxAdapter(
                  child: ValueListenableBuilder<UpdateInfo?>(
                    valueListenable:
                        UpdateService.instance.availableUpdateNotifier,
                    builder: (context, update, _) {
                      if (update == null || !update.hasUpdate) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface2,
                            borderRadius: BorderRadius.circular(_kCardR),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: AppColors.crimson.withValues(
                                    alpha: 0.18,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.system_update_rounded,
                                  color: AppColors.crimson,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Zenify v${update.latestVersion} Available',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Tap to view release notes & update',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.white.withValues(
                                          alpha: 0.6,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SpringPress(
                                scale: 0.92,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  UpdateService.instance.showUpdateSheet(
                                    context,
                                    update,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.crimson,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'UPDATE',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                if (picks.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _Hero(key: ValueKey('hero-$_refresh'), items: picks),
                  ),
                if (listenAgain.isNotEmpty)
                  suggestions('recent', 'Recently Played', listenAgain),

                // Quick picks
                if (quick.isNotEmpty)
                  _sec(
                    'quick',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Quick picks',
                          onMore: () => _openSection(
                            title: 'Quick picks',
                            entries: _trackEntries(quick),
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: quick.length,
                          builder: (c, i) {
                            final t = quick[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: t.coverUrl,
                              title: t.title,
                              subtitle: t.artist,
                              artists: t.resolvedArtists,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(quick, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                // Time-of-day
                if (_timeOfDayTracks.isNotEmpty)
                  _sec(
                    'time-of-day',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: _timeOfDayGreeting.isNotEmpty
                              ? _timeOfDayGreeting
                              : _timeOfDayMoodLabel,
                          onMore: () => Navigator.push(
                            context,
                            ZenPageRoute(
                              builder: (_) => CategoryScreen(
                                title: _timeOfDayMoodLabel,
                                initialTracks: _timeOfDayTracks,
                              ),
                            ),
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: _timeOfDayTracks.length,
                          builder: (c, i) {
                            final t = _timeOfDayTracks[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: t.coverUrl,
                              title: t.title,
                              subtitle: t.artist,
                              artists: t.resolvedArtists,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(_timeOfDayTracks, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                _editorial('Tamil Music'),

                // Artists
                if (artistCards.isNotEmpty)
                  _sec(
                    'artists',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Top Artists for You',
                          onMore: () => _openSection(
                            title: 'Top Artists for You',
                            entries: [
                              for (final a in artistCards.take(10))
                                _ListEntry(
                                  title: a.name,
                                  subtitle: 'Artist',
                                  cover: a.image.isNotEmpty
                                      ? a.image
                                      : (ArtistService.getCachedAvatar(
                                              a.name,
                                            ) ??
                                            ''),
                                  circular: true,
                                  closeOnTap: true,
                                  onTap: () => _open(
                                    ArtistScreen(
                                      artistName: a.name,
                                      imageUrl: a.image.isNotEmpty
                                          ? a.image
                                          : ArtistService.getCachedAvatar(
                                              a.name,
                                            ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          height: artistSize + artistLabels,
                          itemExtent: artistExt,
                          classicCards: classicCards,
                          count: artistCount,
                          builder: (c, i) {
                            final a = artistCards[i];
                            return _ArtistCircle(
                              name: a.name,
                              image: a.image,
                              onTap: () => _open(
                                ArtistScreen(
                                  artistName: a.name,
                                  imageUrl: a.image,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                if (fans.isNotEmpty)
                  suggestions(
                    'fans',
                    '${artistCards.first.name} Fans Like',
                    fans,
                  ),
                if (taste.fresh.isNotEmpty)
                  suggestions('releases', 'New Releases for You', taste.fresh),

                _editorial('Pop'),

                // Albums for you (genuine AlbumItem releases only — never raw songs)
                if (_homeAlbums.isNotEmpty)
                  _sec(
                    'albums',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Albums for you',
                          onMore: () => _openSection(
                            title: 'Albums for you',
                            entries: [
                              for (final alb in _homeAlbums)
                                _ListEntry(
                                  title: MediaNormalizer.cleanAlbumTitle(
                                    alb.title,
                                  ),
                                  subtitle:
                                      'Album${alb.artist.isNotEmpty ? ' • ${MediaNormalizer.formatArtists(alb.artist)}' : ''}',
                                  cover: alb.coverUrl,
                                  closeOnTap: true,
                                  onTap: () => MediaRouter.openSummary(
                                    context,
                                    alb,
                                    useShellTab: true,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: _homeAlbums.length,
                          builder: (c, i) {
                            final alb = _homeAlbums[i];
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: alb.coverUrl,
                              title: MediaNormalizer.cleanAlbumTitle(alb.title),
                              subtitle: MediaNormalizer.formatArtists(
                                alb.artist,
                              ),
                              artists: ArtistRef.splitFromName(alb.artist),
                              onTap: () => MediaRouter.openSummary(
                                context,
                                alb,
                                useShellTab: true,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                _sec('moods', _DiscoveryShelf('Find Your Mood', moods)),
                if (mixes.isNotEmpty)
                  _sec(
                    'mixes',
                    _Hero(items: mixes, heading: 'Playlists Made for You'),
                  ),

                _editorial('Malayalam Music'),

                // Top Hits
                if (charts.isNotEmpty)
                  _sec(
                    'charts',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Top Hits in ${country.name}',
                          onMore: () => _openSection(
                            title: 'Top Hits in ${country.name}',
                            entries: _trackEntries(charts),
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: charts.length,
                          builder: (c, i) {
                            final t = charts[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: t.coverUrl,
                              title: t.title,
                              subtitle: t.artist,
                              artists: t.resolvedArtists,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(charts, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                if (similar.isNotEmpty && source != null)
                  suggestions(
                    'more-like',
                    source.title,
                    similar,
                    overline: 'More Like',
                  ),

                _editorial('Telugu Music'),

                // Your top artist
                if (_favoriteArtist != null && _favoriteArtistTracks.isNotEmpty)
                  _sec(
                    'similar',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: _favoriteArtist!,
                          onMore: () => _openSection(
                            title: _favoriteArtist!,
                            entries: _trackEntries(_favoriteArtistTracks),
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: _favoriteArtistTracks.length,
                          builder: (c, i) {
                            final t = _favoriteArtistTracks[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: t.coverUrl,
                              title: t.title,
                              subtitle: t.artist,
                              artists: t.resolvedArtists,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(_favoriteArtistTracks, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                // Singles & EPs (opens Singles page, never auto-redirects to album)
                if (_homeSingles.isNotEmpty)
                  _sec(
                    'singles',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Singles',
                          onMore: () => _openSection(
                            title: 'Singles',
                            entries: [
                              for (final sgl in _homeSingles)
                                _ListEntry(
                                  title: MediaNormalizer.cleanTitle(sgl.title),
                                  subtitle:
                                      'Single${sgl.artist.isNotEmpty ? ' • ${MediaNormalizer.formatArtists(sgl.artist)}' : ''}',
                                  cover: sgl.coverUrl,
                                  closeOnTap: true,
                                  onTap: () => MediaRouter.openSummary(
                                    context,
                                    sgl,
                                    useShellTab: true,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: _homeSingles.length,
                          builder: (c, i) {
                            final sgl = _homeSingles[i];
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: sgl.coverUrl,
                              title: MediaNormalizer.cleanTitle(sgl.title),
                              subtitle: MediaNormalizer.formatArtists(
                                sgl.artist,
                              ),
                              artists: ArtistRef.splitFromName(sgl.artist),
                              onTap: () => MediaRouter.openSummary(
                                context,
                                sgl,
                                useShellTab: true,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                _editorial('Alternative'),

                if (stations.isNotEmpty)
                  _sec(
                    'stations',
                    _DiscoveryShelf('Stations for You', stations),
                  ),

                // Rediscover favorites (strictly audio songs in square cards)
                if (audioRediscover.isNotEmpty)
                  _sec(
                    'rediscover',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Rediscover your favorites',
                          onMore: () => _openSection(
                            title: 'Rediscover your favorites',
                            entries: _trackEntries(audioRediscover),
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: audioRediscover.length,
                          leadId: audioRediscover.firstOrNull?.id,
                          builder: (c, i) {
                            final t = audioRediscover[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: t.coverUrl,
                              title: t.title,
                              subtitle: t.artist,
                              artists: t.resolvedArtists,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(audioRediscover, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                _editorial('Dance'),

                // Dedicated Music Videos Shelf
                if (_homeVideos.isNotEmpty)
                  _sec(
                    'music-videos',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Music Videos',
                          onMore: () => _openSection(
                            title: 'Music Videos',
                            overline: 'Official Releases',
                            entries: _trackEntries(_homeVideos),
                          ),
                        ),
                        _Shelf(
                          height: videoH,
                          itemExtent: videoExt,
                          classicCards: classicCards,
                          count: _homeVideos.length,
                          builder: (c, i) {
                            final t = _homeVideos[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _HomeVideoCard(
                              track: t,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(_homeVideos, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                // Dedicated "Watch again" (Music videos from listening history)
                if (watchAgain.isNotEmpty)
                  _sec(
                    'watch-again',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Watch again',
                          overline: 'Recent Music Videos',
                          onMore: () => _openSection(
                            title: 'Watch again',
                            overline: 'Recent Music Videos',
                            entries: _trackEntries(watchAgain),
                          ),
                        ),
                        _Shelf(
                          height: videoH,
                          itemExtent: videoExt,
                          classicCards: classicCards,
                          count: watchAgain.length,
                          leadId: watchAgain.firstOrNull?.id,
                          builder: (c, i) {
                            final t = watchAgain[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _HomeVideoCard(
                              track: t,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(watchAgain, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                _editorial('2010s'),

                if (fans2.isNotEmpty)
                  suggestions(
                    'fans2',
                    '${artistCards[1].name} Fans Like',
                    fans2,
                  ),

                _sec(
                  'genres',
                  _DiscoveryShelf('Explore Genres', [
                    for (final index in [0, 1, 8, 9, 10, 11])
                      (
                        name: _genres[index].name,
                        subtitle: 'Genre',
                        art: _ShelfArtwork(
                          _genres[index].color,
                          _genres[index].icon,
                        ),
                        open: () => playGenre(_genres[index]),
                      ),
                  ]),
                ),

                _editorial('Regional Indian'),

                // Second favorite artist
                if (_secondFavoriteArtist != null &&
                    _secondFavoriteArtistTracks.isNotEmpty)
                  _sec(
                    'similar-second',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: _secondFavoriteArtist!,
                          onMore: () => _openSection(
                            title: _secondFavoriteArtist!,
                            entries: _trackEntries(_secondFavoriteArtistTracks),
                          ),
                        ),
                        _Shelf(
                          height: releaseWidth + labels,
                          itemExtent: releaseExtent,
                          classicCards: classicCards,
                          count: _secondFavoriteArtistTracks.length,
                          builder: (c, i) {
                            final t = _secondFavoriteArtistTracks[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _CoverCard(
                              classicArtwork: classicCards,
                              url: t.coverUrl,
                              title: t.title,
                              subtitle: t.artist,
                              artists: t.resolvedArtists,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(_secondFavoriteArtistTracks, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                if (taste.history.isNotEmpty)
                  _sec(
                    'replay',
                    _Hero(
                      heading: 'Replay: Your Top Music',
                      items: [
                        _HeroItem(
                          _HeroKind.replay,
                          'Replay ${DateTime.now().year}',
                          "Replay’${DateTime.now().year % 100}",
                          () => _open(const InsightsScreen()),
                          subtitle:
                              'Revisit your most played music and artists.',
                        ),
                        _HeroItem(
                          _HeroKind.mix,
                          'Made for You',
                          'On\nRepeat',
                          () => startMix(taste.history),
                          art: 'new',
                          subtitle: taste.history
                              .expand((t) => t.artistNames)
                              .toSet()
                              .take(4)
                              .join(', '),
                        ),
                      ],
                    ),
                  ),

                // Dedicated "Rediscover music videos" (video classics from history in 16:9 cards)
                if (videoRediscover.isNotEmpty)
                  _sec(
                    'rediscover-videos',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SecHeader(
                          title: 'Rediscover music videos',
                          overline: 'Visual Classics',
                          onMore: () => _openSection(
                            title: 'Rediscover music videos',
                            overline: 'Visual Classics',
                            entries: _trackEntries(videoRediscover),
                          ),
                        ),
                        _Shelf(
                          height: videoH,
                          itemExtent: videoExt,
                          classicCards: classicCards,
                          count: videoRediscover.length,
                          leadId: videoRediscover.firstOrNull?.id,
                          builder: (c, i) {
                            final t = videoRediscover[i];
                            final cur = player.currentTrack?.id == t.id;
                            return _HomeVideoCard(
                              track: t,
                              current: cur,
                              playing: cur && player.isPlaying,
                              onTap: () => play(videoRediscover, i),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                // Clearance for floating mini player + persistent dock
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 180 + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: 'Home',
              leading: AnimatedBuilder(
                animation: _homeScrollController,
                child: GestureDetector(
                  onTap: () {
                    if (_homeScrollController.hasClients)
                      _homeScrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                      );
                  },
                  child: Text(
                    'Home',
                    style: TextStyle(
                      fontSize: rootPageUnit(context, 29),
                      height: 1.1,
                      fontFamily: 'SF Pro Display',
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -.65,
                    ),
                  ),
                ),
                builder: (_, child) {
                  final offset = _homeScrollController.hasClients
                      ? _homeScrollController.offset
                      : 0.0;
                  return Opacity(
                    opacity: (1 - offset / homeHeaderHeight).clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, -offset),
                      child: child,
                    ),
                  );
                },
              ),
              brandedRoot: true,
              showRootMenu: true,
              height: homeHeaderHeight,
              topPadding: homeHeaderTop,
              horizontalMargin: rootPageUnit(context, 17),
              showBack: false,
              isDockPage: true,
              scrollController: _homeScrollController,
              showProfile: true,
            ),
          ),
        ],
      ),
    );
  }
}
