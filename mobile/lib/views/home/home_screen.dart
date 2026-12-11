// ignore_for_file: unused_element
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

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

/// +70% saturation matrix matching Zenify Liquid Glass over artwork.
const _kHeroGlassSat = ColorFilter.matrix(<double>[
  1.5512, -0.5006, -0.0506, 0, 0, //
  -0.1488, 1.1994, -0.0506, 0, 0,
  -0.1488, -0.5006, 1.6494, 0, 0,
  0, 0, 0, 1, 0,
]);

const _kHeroTextShadows = <Shadow>[
  Shadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 1)),
];

/// Horizontal shelf physics: flings settle on a card with a real spring.
class SnapSpringPhysics extends ScrollPhysics {
  const SnapSpringPhysics({super.parent, required this.itemExtent});
  final double itemExtent;

  @override
  SnapSpringPhysics applyTo(ScrollPhysics? ancestor) =>
      SnapSpringPhysics(parent: buildParent(ancestor), itemExtent: itemExtent);

  @override
  SpringDescription get spring =>
      SpringDescription.withDampingRatio(mass: 0.5, stiffness: 110, ratio: 1.0);

  double _target(ScrollMetrics m, double velocity) {
    final page = m.pixels / itemExtent;
    final tol = toleranceFor(m).velocity;
    final double t;
    if (velocity < -tol) {
      t = page.floorToDouble();
    } else if (velocity > tol) {
      t = page.ceilToDouble();
    } else {
      t = page.roundToDouble();
    }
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
    if ((target - position.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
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
    if (MediaQuery.disableAnimationsOf(context)) {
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
    this.fit = BoxFit.cover,
    this.fallbackVideoId,
  });
  final String url;
  final double radius;
  final bool circular;
  final int cacheWidth;
  final BoxFit fit;
  final String? fallbackVideoId;

  @override
  Widget build(BuildContext context) {
    final img = ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: cacheWidth,
      memCacheWidth: cacheWidth,
      isArtistAvatar: circular,
      fit: fit,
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
    required this.artistName,
    this.initialUrl = '',
    this.size = 56,
  });
  final String artistName;
  final String initialUrl;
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
    if (widget.initialUrl.isNotEmpty) {
      _url = widget.initialUrl;
      return;
    }
    final cached = ArtistService.getCachedAvatar(widget.artistName);
    if (cached != null && cached.isNotEmpty) {
      _url = cached;
      return;
    }
    ArtistService.resolveArtistAvatar(widget.artistName).then((resolved) {
      if (mounted && resolved.isNotEmpty) {
        setState(() => _url = resolved);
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
        rootPageUnit(context, 24),
        rootPageUnit(context, 17),
        rootPageUnit(context, 9),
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
                          style: const TextStyle(
                            fontFamily: 'SF Pro Display',
                            color: Colors.white,
                            fontSize: 20,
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
    this.classicCards = false,
  });
  final double height, itemExtent;
  final bool classicCards;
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
    return ClipOval(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          color: Colors.white.withValues(alpha: 0.24),
          child: icon,
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  HERO - Apple Music "Top Picks" carousel                             */
/*  Caption above the artwork, big square media card, soft parallax.    */
/* ------------------------------------------------------------------ */
enum _HeroKind { release, artist, collage, station, favorites }

class _HeroItem {
  const _HeroItem(
    this.kind,
    this.tag,
    this.title,
    this.onTap, {
    this.subtitle = '',
    this.images = const [],
    this.track,
    this.stationIcon = Icons.graphic_eq_rounded,
    this.accent = const Color(0xFFFFAABF),
  });

  final _HeroKind kind;
  final String tag, title, subtitle;
  final List<String> images;
  final Track? track;
  final IconData stationIcon;
  final Color accent;
  final VoidCallback onTap;
}

class _Hero extends StatelessWidget {
  const _Hero({super.key, required this.items});

  final List<_HeroItem> items;

  @override
  Widget build(BuildContext context) {
    final width = math.min(MediaQuery.sizeOf(context).width * .62, 280.0);
    final captions = MediaQuery.textScalerOf(context).scale(16) * 3.5 + 32;
    final height = math.max(width * 4 / 3, width * .62 + captions);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SecHeader(title: 'Top Picks for You'),
        _Shelf(
          height: height,
          itemExtent: width + AlbumPlaylistCards.gap,
          count: items.length,
          builder: (context, index) => _card(items[index], width, height),
        ),
      ],
    );
  }

  Widget _card(_HeroItem item, double width, double height) {
    final cover = item.images.firstOrNull ?? '';
    final palette = Color.lerp(item.accent, const Color(0xFF21142C), .56)!;
    final station = item.kind == _HeroKind.station;
    final collage = item.kind == _HeroKind.collage;
    final workout = station && item.stationIcon == Icons.bolt_rounded;

    return SpringPress(
      scale: .97,
      onTap: item.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                palette,
                collage
                    ? item.accent.withValues(alpha: .82)
                    : const Color(0xFF14121C),
              ],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.kind == _HeroKind.release) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: height * .42,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 22,
                      sigmaY: 22,
                      tileMode: ui.TileMode.clamp,
                    ),
                    child: _Img(
                      cover,
                      radius: 0,
                      cacheWidth: 80,
                      fit: BoxFit.fill,
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: width,
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white, Colors.white, Colors.transparent],
                      stops: [0, .78, 1],
                    ).createShader(bounds),
                    child: _Img(cover, radius: 0, cacheWidth: 640),
                  ),
                ),
              ],
              if (item.kind == _HeroKind.artist)
                _Img(cover, radius: 0, cacheWidth: 640),
              if (collage) _ArtistShelfArt(item.images),
              if (item.kind == _HeroKind.favorites)
                Positioned(
                  left: 14,
                  right: 14,
                  top: 14,
                  height: width - 28,
                  child: const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    child: FavouriteSongsArtwork(),
                  ),
                ),
              if (station)
                _ShelfArtwork(item.accent, item.stationIcon, station: true),
              if (workout)
                Align(
                  alignment: const Alignment(0, .04),
                  child: Text(
                    item.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: width * .155,
                      fontWeight: FontWeight.w700,
                      shadows: _kHeroTextShadows,
                    ),
                  ),
                ),
              if (item.kind != _HeroKind.favorites)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      const Color(0xFF10101C).withValues(alpha: collage ? .56 : .88),
                    ],
                    stops: const [0, .46, 1],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: _buildCaption(item, width - 28, hideTitle: workout),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaption(
    _HeroItem item,
    double maxWidth, {
    bool hideTitle = false,
  }) {
    final titleStyle = const TextStyle(
      color: Colors.white,
      fontSize: 15.5,
      shadows: _kHeroTextShadows,
      height: 19.5 / 15.5,
      fontWeight: FontWeight.w600,
    );
    final twoLineTitle = !hideTitle &&
        (TextPainter(
          text: TextSpan(text: item.title, style: titleStyle),
          maxLines: 2,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: math.max(1.0, maxWidth)))
                .computeLineMetrics()
                .length >
            1;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _caption(item.tag, Colors.white70, size: 12.5, height: 15.5 / 12.5),
        if (!hideTitle)
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
        if (!twoLineTitle && item.subtitle.isNotEmpty)
          _caption(
            item.subtitle,
            Colors.white.withValues(alpha: .80),
            size: 12.0,
            height: 15.0 / 12.0,
          ),
      ],
    );
  }

  Widget _caption(
    String value,
    Color color, {
    double size = 12.5,
    double height = 15.5 / 12.5,
  }) {
    return Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: size,
        shadows: _kHeroTextShadows,
        height: height,
        fontWeight: FontWeight.w400,
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Card layouts                                                        */
/* ------------------------------------------------------------------ */

/// Compact artwork card using the shared root-page reference proportions.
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
        : rootPageUnit(context, 4);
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
          SizedBox(height: rootPageUnit(context, 5)),
          Text(
            MediaNormalizer.cleanCompactTitle(title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: circular ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontFamily: 'SF Pro',
              color: current ? AppColors.accent : Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.23,
              height: 1.25,
            ),
          ),
          if (artists != null && artists!.isNotEmpty && !circular)
            InteractiveArtistsText(
              artists: artists!,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: 'SF Pro',
                color: Color(0xFF8E8E93),
                fontSize: 15,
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
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.34),
                      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  MediaNormalizer.cleanCompactTitle(
                                    track.title,
                                  ),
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
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          color: Colors.black.withValues(alpha: 0.35),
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
                        Icons.more_vert_rounded,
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
                            showArtistPopup(context, artists: resolvedArtists);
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
                            : (track.album.isNotEmpty && track.album != 'Single'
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

class _DiscoveryShelf extends StatelessWidget {
  const _DiscoveryShelf(this.title, this.entries);

  final String title;
  final List<({
    String name,
    String subtitle,
    Widget art,
    VoidCallback open,
  })> entries;

  @override
  Widget build(BuildContext context) {
    final width = math.min(MediaQuery.sizeOf(context).width * .405, 210.0);
    final labelHeight = MediaQuery.textScalerOf(context).scale(15) * 2.6;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SecHeader(title: title),
          _Shelf(
            height: width + labelHeight + 10,
            itemExtent: width + AlbumPlaylistCards.gap,
            count: entries.length,
            builder: (context, index) {
              final entry = entries[index];
              return SpringPress(
                onTap: entry.open,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox.square(
                        dimension: width,
                        child: entry.art,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.23,
                        height: 1.25,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        letterSpacing: -0.23,
                        height: 1.25,
                        color: Color(0xFF8E8E93),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _ArtistShelfArt extends StatelessWidget {
  const _ArtistShelfArt(this.images, {this.background});

  final List<String> images;
  final Color? background;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => ColoredBox(
      color: background ?? Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final (i, image) in images.take(3).indexed)
            Positioned(
              left: size.maxWidth * [.07, .58, .38][i],
              top: size.maxWidth * [.06, .47, .67][i],
              width: size.maxWidth * [.58, .34, .26][i],
              height: size.maxWidth * [.58, .34, .26][i],
              child: _Img(image, circular: true, cacheWidth: 360),
            ),
        ],
      ),
    ),
  );
}

class _ShelfArtwork extends StatelessWidget {
  const _ShelfArtwork(this.color, this.icon, {this.station = false});

  final Color color;
  final IconData icon;
  final bool station;

  @override
  Widget build(BuildContext context) {
    final motif = switch (icon) {
      Icons.bolt_rounded when station => 'workout',
      Icons.bolt_rounded => 'energy',
      Icons.auto_awesome_outlined => 'spark',
      Icons.spa_outlined => 'relax',
      Icons.heart_broken_outlined => 'heartbreak',
      Icons.favorite_border => 'love',
      Icons.center_focus_strong_rounded => 'focus',
      Icons.water_outlined => 'blue',
      Icons.explore_outlined when station => 'discovery',
      _ when station => 'personal',
      _ => '',
    };

    return ColoredBox(
      color: color,
      child: CustomPaint(
        painter: _ShelfMotif(motif),
        child: motif.isEmpty
            ? FractionallySizedBox(
                widthFactor: .65,
                heightFactor: .65,
                child: FittedBox(child: Icon(icon, color: Colors.white70)),
              )
            : const SizedBox.expand(),
      ),
    );
  }
}

class _ShelfMotif extends CustomPainter {
  const _ShelfMotif(this.motif);

  final String motif;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) * .26);
    canvas.scale(side / 100);

    final ink = Paint()
      ..color = const Color(0xBFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.7;
    const center = Offset(50, 50);

    switch (motif) {
      case 'workout':
        final ribbon = Path()
          ..moveTo(-14, 13)
          ..cubicTo(20, -17, 62, 70, 112, 24)
          ..lineTo(111, 66)
          ..cubicTo(70, 88, 28, 29, -15, 65)
          ..close();
        canvas.drawPath(
          ribbon,
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xFFAA2027), Color(0xFFF49236), Color(0xFFAD2932)],
            ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
        );

      case 'energy':
        canvas.drawPath(
          Path()
            ..moveTo(61, 10)
            ..lineTo(21, 55)
            ..lineTo(46, 55)
            ..lineTo(34, 89)
            ..lineTo(81, 42)
            ..lineTo(55, 42)
            ..close(),
          ink,
        );

      case 'spark':
        canvas.drawPath(
          Path()
            ..moveTo(50, 9)
            ..quadraticBezierTo(56, 40, 90, 50)
            ..quadraticBezierTo(57, 59, 50, 91)
            ..quadraticBezierTo(42, 60, 10, 50)
            ..quadraticBezierTo(43, 40, 50, 9)
            ..close(),
          ink,
        );

      case 'relax':
        for (final (y, w, h) in [
          (22.0, 38.0, 14.0),
          (47.0, 59.0, 24.0),
          (75.0, 78.0, 28.0),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(center: Offset(50, y), width: w, height: h),
            ink,
          );
        }

      case 'love':
      case 'heartbreak':
        final heart = Path()
          ..moveTo(50, 84)
          ..cubicTo(36, 70, 11, 53, 11, 33)
          ..cubicTo(11, 12, 35, 10, 50, 28)
          ..cubicTo(65, 10, 89, 12, 89, 33)
          ..cubicTo(89, 53, 64, 70, 50, 84);
        if (motif == 'love') {
          canvas.drawPath(heart, ink);
        } else {
          for (final contour in heart.computeMetrics()) {
            for (double start = 0; start < contour.length; start += 12) {
              canvas.drawPath(
                contour.extractPath(start, math.min(start + 7, contour.length)),
                ink,
              );
            }
          }
        }

      case 'focus':
        for (final radius in [15.0, 28.0, 40.0]) {
          canvas.drawCircle(center, radius, ink);
        }

      case 'blue':
        ink.color = const Color(0xFF7BDAFF);
        final spiral = Path();
        for (var i = 0; i <= 170; i++) {
          final t = i / 170;
          final angle = t * math.pi * 9 - math.pi / 2;
          final x = 50 + (39 - 31 * t) * math.cos(angle);
          final y = 20 + 65 * t + (10 - 8 * t) * math.sin(angle);
          if (i == 0) {
            spiral.moveTo(x, y);
          } else {
            spiral.lineTo(x, y);
          }
        }
        canvas.drawPath(spiral, ink);

      case 'personal':
      case 'discovery':
        final discovery = motif == 'discovery';
        final colors = discovery
            ? const [
                Color(0xFF3B257E),
                Color(0xFF624CBD),
                Color(0xFF2D8B9E),
                Color(0xFF45B995),
              ]
            : const [
                Color(0xFFD42360),
                Color(0xFFFF527F),
                Color(0xFFFA7556),
                Color(0xFFFFA65B),
              ];
        for (final (i, color) in colors.indexed) {
          final inset = i * 12.0;
          final ribbon = discovery
              ? (Path()
                  ..moveTo(23 + inset, -4)
                  ..quadraticBezierTo(57 + inset, 24, 88, 49)
                  ..quadraticBezierTo(59 + inset, 76, 23 + inset, 104)
                  ..lineTo(0, 100)
                  ..lineTo(0, 0)
                  ..close())
              : (Path()
                  ..moveTo(0, inset)
                  ..lineTo(92 - inset, 48)
                  ..lineTo(0, 100 - inset)
                  ..lineTo(21 - inset * .45, 48)
                  ..close());
          canvas.drawPath(ribbon, Paint()..color = color);
        }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShelfMotif oldDelegate) => oldDelegate.motif != motif;
}

const _moodCards = [
  _Genre('Energy', Icons.bolt_rounded, Color(0xFF1DB737)),
  _Genre('Feel Good', Icons.auto_awesome_outlined, Color(0xFFFFB000)),
  _Genre('Relax', Icons.spa_outlined, Color(0xFF32B4F0)),
  _Genre('Heartbreak', Icons.heart_broken_outlined, Color(0xFFF43A23)),
  _Genre('Focus', Icons.center_focus_strong_rounded, Color(0xFFFF9000)),
  _Genre('Love', Icons.favorite_border, Color(0xFFF849A4)),
  _Genre('Feeling Blue', Icons.water_outlined, Color(0xFF2D3EAE)),
];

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
  List<({String name, String subs, String image})> _chartArtists = [];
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
    if (mounted) {
      setState(() {
        _timeOfDayTracks = [];
        _quickPicks = [];
        _favoriteArtistTracks = [];
        _secondFavoriteArtistTracks = [];
        _newReleases = [];
        _chartTracks = [];
        _chartArtists = [];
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

              final personalizedArtists =
                  <({String image, String name, String subs})>[];
              final seenArtists = <String>{};
              final prefs = UserPreferencesService.instance.currentPrefs;

              String resolveArtistImg(String artistName) {
                final target = artistName.trim().toLowerCase();
                for (final a in chartData.artists) {
                  if (a.name.trim().toLowerCase() == target &&
                      a.image.isNotEmpty) {
                    return a.image;
                  }
                }
                for (final fa in prefs.favoriteArtists) {
                  if (fa.name.trim().toLowerCase() == target &&
                      fa.image.isNotEmpty) {
                    return fa.image;
                  }
                }
                final cached = ArtistService.getCachedAvatar(artistName);
                if (cached != null && cached.isNotEmpty) {
                  return cached;
                }
                return '';
              }

              // 1. User favorite artists (already have high-res photo)
              for (final fa in prefs.favoriteArtists) {
                final split = MediaNormalizer.splitArtistNames(fa.name);
                for (final name in split) {
                  final lower = name.trim().toLowerCase();
                  if (lower.isNotEmpty && seenArtists.add(lower)) {
                    personalizedArtists.add((
                      name: name,
                      subs: 'Favorite Artist',
                      image: resolveArtistImg(name).isNotEmpty
                          ? resolveArtistImg(name)
                          : fa.image,
                    ));
                  }
                }
              }

              // 2. From user's actual listening history (proven affinity)
              final topHistory = ListeningHistoryService.instance.getTopArtists(
                limit: 10,
              );
              for (final h in topHistory) {
                final split = MediaNormalizer.splitArtistNames(h.name);
                for (final name in split) {
                  final lower = name.trim().toLowerCase();
                  if (name.isNotEmpty &&
                      lower != 'unknown artist' &&
                      seenArtists.add(lower)) {
                    personalizedArtists.add((
                      name: name,
                      subs: '${h.plays} plays • Top Artist',
                      image: resolveArtistImg(name),
                    ));
                  }
                }
              }

              // 3. Related & language/genre/region artists fetched live from InnerTube
              final innerTubeArtists = await RecommendationEngine.instance
                  .getPersonalizedArtists(limit: 10);
              for (final a in innerTubeArtists) {
                final lower = a.name.trim().toLowerCase();
                if (lower.isNotEmpty && seenArtists.add(lower)) {
                  personalizedArtists.add((
                    name: a.name,
                    subs: a.subs,
                    image: a.image.isNotEmpty
                        ? a.image
                        : resolveArtistImg(a.name),
                  ));
                }
              }

              // 4. Regional chart artists (only as cold-start discovery fill-in when no personalization)
              final hasTaste =
                  userLangs.isNotEmpty ||
                  userArtists.isNotEmpty ||
                  userGenres.isNotEmpty;
              if (!hasTaste && personalizedArtists.length < 5) {
                for (final a in chartData.artists) {
                  final split = MediaNormalizer.splitArtistNames(a.name);
                  for (final name in split) {
                    final lower = name.trim().toLowerCase();
                    if (lower.isNotEmpty && seenArtists.add(lower)) {
                      personalizedArtists.add((
                        name: name,
                        subs: a.subs.isNotEmpty
                            ? a.subs
                            : 'Top Artist • ${country.name}',
                        image: a.image.isNotEmpty
                            ? a.image
                            : resolveArtistImg(name),
                      ));
                    }
                    if (personalizedArtists.length >= 10) break;
                  }
                  if (personalizedArtists.length >= 10) break;
                }
              }

              // Pre-resolve missing authentic artist avatars in background and update UI as they arrive
              for (final a in personalizedArtists) {
                if (a.image.isEmpty) {
                  ArtistService.resolveArtistAvatar(a.name).then((url) {
                    if (mounted && url.isNotEmpty) {
                      setState(() {
                        final idx = _chartArtists.indexWhere(
                          (x) => x.name.toLowerCase() == a.name.toLowerCase(),
                        );
                        if (idx != -1) {
                          final old = _chartArtists[idx];
                          _chartArtists[idx] = (
                            name: old.name,
                            subs: old.subs,
                            image: url,
                          );
                        }
                      });
                    }
                  });
                }
              }

              // Ensure artists with resolved images appear first
              personalizedArtists.sort((a, b) {
                if (a.image.isNotEmpty && b.image.isEmpty) return -1;
                if (a.image.isEmpty && b.image.isNotEmpty) return 1;
                return 0;
              });

              setState(() {
                if (rankedChartTracks.isNotEmpty) {
                  _chartTracks = _allowAudio(
                    rankedChartTracks,
                  ).take(16).toList();
                }
                if (personalizedArtists.isNotEmpty) {
                  _chartArtists = personalizedArtists;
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

  void _playMix(String mixType) {
    HapticFeedback.mediumImpact();
    final userGenres = _effectiveGenres;
    final primaryLang = _effectivePrimaryLanguage;
    final primaryGenre = userGenres.isNotEmpty ? userGenres.first : '';
    final country = CountryService.instance.currentCountry;
    final langPrefix = primaryLang.isNotEmpty
        ? '$primaryLang '
        : '${country.name} ';

    switch (mixType) {
      case 'supermix':
        final pool = _allowAudio({
          ..._favoriteArtistTracks,
          ..._secondFavoriteArtistTracks,
          ..._quickPicks,
          ..._recentHistory,
        });
        if (pool.isNotEmpty) {
          pool.shuffle();
          play(pool, 0);
        } else {
          InnerTubeService.instance
              .search(
                '$langPrefix${primaryGenre.isNotEmpty ? "$primaryGenre " : ""}top hits supermix',
              )
              .then((tracks) {
                final filtered = SuggestLessService.instance.filterTracks(
                  tracks,
                );
                if (filtered.isNotEmpty) play(filtered, 0);
              });
        }
        break;

      case 'discover':
        final q = primaryLang.isNotEmpty
            ? '$primaryLang ${primaryGenre.isNotEmpty ? primaryGenre : "indie"} fresh discoveries'
            : '${langPrefix}fresh discoveries indie tracks';
        InnerTubeService.instance.search(q).then((tracks) {
          final filtered = SuggestLessService.instance.filterTracks(tracks);
          if (filtered.isNotEmpty) play(filtered, 0);
        });
        break;

      case 'chill':
        final q = primaryLang.isNotEmpty
            ? '$primaryLang chill acoustic melodies $primaryGenre'
            : '${langPrefix}chill acoustic melodies';
        InnerTubeService.instance.search(q).then((tracks) {
          final filtered = SuggestLessService.instance.filterTracks(tracks);
          if (filtered.isNotEmpty) play(filtered, 0);
        });
        break;

      case 'energy':
        final q = primaryLang.isNotEmpty
            ? '$primaryLang workout high energy hits $primaryGenre'
            : '${langPrefix}workout high energy dance hits';
        InnerTubeService.instance.search(q).then((tracks) {
          final filtered = SuggestLessService.instance.filterTracks(tracks);
          if (filtered.isNotEmpty) play(filtered, 0);
        });
        break;
    }
  }

  // Sections are keyed on refresh only, so tapping a mood pill no longer rebuilds/resets every carousel.
  int get _seed => _refresh * 13;

  Widget _sec(String key, Widget child) => SliverToBoxAdapter(
        key: ValueKey('$_seed-$key'),
        child: Padding(
          padding: const EdgeInsets.only(top: 28),
          child: child,
        ),
      );

  void _open(Widget screen) =>
      Navigator.push(context, ZenPageRoute(builder: (_) => screen));

  void play(List<Track> list, int i) {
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
    final releaseExtent = releaseWidth + (classicCards ? AlbumPlaylistCards.gap : gap);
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
    final audioNewReleases = _newReleases.where(_isAudioTrack).toList();

    final listenAgain = audioHistory.take(12).toList();
    final watchAgain = _watchAgainVideos.take(12).toList();
    final videoRediscover = _rediscoverVideos.take(12).toList();

    final quick = audioQuickPicks.isNotEmpty
        ? audioQuickPicks.take(12).toList()
        : audioChartTracks.take(12).toList();
    final charts = audioChartTracks.isNotEmpty
        ? audioChartTracks.take(12).toList()
        : const <Track>[];
    final fresh = audioNewReleases.isNotEmpty
        ? audioNewReleases.take(9).toList()
        : const <Track>[];

    // Genuine albums & singles come from `_homeAlbums` / `_homeSingles` (never extracted from raw tracks).

    final picks = <_HeroItem>[];
    final featured = _chartArtists
        .where((artist) => artist.image.isNotEmpty)
        .take(3)
        .toList();
    final seen = <String>{};

    void addReleases(Iterable<Track> tracks, String tag, int limit) {
      var added = 0;
      for (final track in tracks) {
        if (added >= limit) break;
        if (!_isAudioTrack(track) || !seen.add(track.id)) continue;
        picks.add(
          _HeroItem(
            _HeroKind.release,
            tag,
            MediaNormalizer.cleanCompactTitle(track.title),
            () => MediaRouter.openForTrack(
              context,
              track,
              forceSingle: !AlbumResolver.isValidAlbumTitle(track.album) ||
                  AlbumResolver.isSingleReleaseTitle(track.album),
              useShellTab: true,
            ),
            subtitle: MediaNormalizer.formatArtists(track.artist),
            images: [track.coverUrl],
            track: track,
          ),
        );
        added++;
      }
    }

    final personal = _HeroItem(
      _HeroKind.station,
      'Made for you',
      'Your Station',
      () => _playMix('supermix'),
      accent: const Color(0xFFD92054),
    );
    final discovery = _HeroItem(
      _HeroKind.station,
      'Made for you',
      'Discovery Station',
      () => _playMix('discover'),
      stationIcon: Icons.explore_outlined,
      accent: const Color(0xFF302364),
    );

    picks.add(
      _HeroItem(
        _HeroKind.station,
        'Mood for you',
        'Workout Mix',
        () => _playMix('energy'),
        subtitle: 'High-energy songs',
        stationIcon: Icons.bolt_rounded,
        accent: const Color(0xFFC43D24),
      ),
    );
    picks.add(personal);
    addReleases(fresh, 'New release', 1);

    if (featured.isNotEmpty) {
      final artist = featured.first;
      picks.add(
        _HeroItem(
          _HeroKind.artist,
          'Featured artist',
          artist.name,
          () => _open(
            ArtistScreen(artistName: artist.name, imageUrl: artist.image),
          ),
          subtitle: 'Explore songs and releases',
          images: [artist.image],
        ),
      );
    }

    if (featured.length >= 2) {
      final names =
          featured.map((artist) => artist.name.trim().toLowerCase()).toSet();
      final ids = <String>{};
      final stationTracks = [...quick, ...charts, ...fresh].where((track) {
        return _isAudioTrack(track) &&
            track.artistNames
                .any((name) => names.contains(name.trim().toLowerCase())) &&
            ids.add(track.id);
      }).toList();

      if (stationTracks.isNotEmpty) {
        picks.add(
          _HeroItem(
            _HeroKind.collage,
            'Artist mix',
            featured.map((artist) => artist.name).join(' · '),
            () => play(stationTracks, 0),
            images: featured.map((artist) => artist.image).toList(),
            accent: const Color(0xFFAEDDD9),
          ),
        );
      }
    }

    picks.add(discovery);

    if (fresh.length > 1) {
      picks.add(
        _HeroItem(
          _HeroKind.release,
          'Made for you',
          'New Release Mix',
          () => play(fresh, 0),
          subtitle: 'Recent releases picked for you',
          images: [fresh.first.coverUrl],
        ),
      );
    }

    addReleases(audioHistory, 'Jump back in', 1);
    addReleases(quick, 'Made for you', 1);
    addReleases(charts, 'Trending in ${country.name}', 1);

    // Artwork pool for category tiles
    final artPool = <String>[];
    for (final t in [
      ..._chartTracks,
      ..._newReleases,
      ..._quickPicks,
      ..._recentHistory,
      ..._timeOfDayTracks,
    ]) {
      if (t.coverUrl.isNotEmpty && !artPool.contains(t.coverUrl)) {
        artPool.add(t.coverUrl);
      }
    }

    List<String> covs(Iterable<Track> ts) {
      final out = <String>[];
      for (final t in ts) {
        if (t.coverUrl.isNotEmpty && !out.contains(t.coverUrl)) {
          out.add(t.coverUrl);
        }
        if (out.length == 4) break;
      }
      return out.isEmpty ? artPool.take(4).toList() : out;
    }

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

    final artistCount = math.min(_chartArtists.length, 10);
    final homeHeaderTop = brandedRootHeaderTop(context);
    final homeHeaderHeight = rootPageUnit(context, 32);
    final homeHeaderExtent =
        homeHeaderTop + homeHeaderHeight + rootPageUnit(context, 6);

    return Scaffold(
      backgroundColor: Colors.black,
      body:
          _loading &&
              _quickPicks.isEmpty &&
              _chartTracks.isEmpty &&
              _recentHistory.isEmpty
          ? Stack(
              children: [
                const Center(
                  child: CupertinoActivityIndicator(
                    color: Colors.white70,
                    radius: 14,
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: DynamicIslandHeader(
                    title: 'Home',
                    brandedRoot: true,
                    showRootMenu: true,
                    showBack: false,
                    isDockPage: true,
                    height: homeHeaderHeight,
                    topPadding: homeHeaderTop,
                    horizontalMargin: rootPageUnit(context, 17),
                    scrollController: _homeScrollController,
                    showProfile: true,
                  ),
                ),
              ],
            )
          : Stack(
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
                    cacheExtent: 420,
                    slivers: [
                      SliverToBoxAdapter(
                        child: SizedBox(height: homeHeaderExtent),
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
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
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
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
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

                      // HERO (Apple Music top-picks carousel) + mood pills
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            ListenableBuilder(
                              listenable: LibraryStore.instance,
                              builder: (context, _) {
                                final favorites = LibraryStore
                                    .instance
                                    .likedTracks
                                    .where(_isAudioTrack)
                                    .toList();
                                return _Hero(
                                  key: ValueKey('hero-$_refresh'),
                                  items: [
                                    picks.first,
                                    if (favorites.isNotEmpty)
                                      _HeroItem(
                                        _HeroKind.favorites,
                                        'Made by you',
                                        'Favourite Songs',
                                        () => play(favorites, 0),
                                        accent: const Color(0xFFB8A5B1),
                                      ),
                                    ...picks.skip(1),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),

                      // New releases — near the top, using the existing release feed
                      if (fresh.isNotEmpty)
                        _sec(
                          'new',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SecHeader(
                                title: 'New releases',
                                onMore: () => _openSection(
                                  title: 'New releases',
                                  entries: _trackEntries(fresh),
                                ),
                              ),
                              _Shelf(
                                height: releaseWidth + labels,
                                itemExtent: releaseExtent,
                                classicCards: classicCards,
                                count: fresh.length,
                                builder: (c, i) {
                                  final t = fresh[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
                                    classicArtwork: classicCards,
                                    url: t.coverUrl,
                                    title: t.title,
                                    subtitle: t.artist,
                                    artists: t.resolvedArtists,
                                    current: cur,
                                    playing: cur && player.isPlaying,
                                    onTap: () => play(fresh, i),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                      // 3. Listen again (audio only)
                      if (listenAgain.isNotEmpty)
                        _sec(
                          'again',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SecHeader(
                                title: 'Listen again',
                                onMore: () => _openSection(
                                  title: 'Listen again',
                                  entries: _trackEntries(listenAgain),
                                ),
                              ),
                              _Shelf(
                                height: releaseWidth + labels,
                                itemExtent: releaseExtent,
                                classicCards: classicCards,
                                count: listenAgain.length,
                                leadId: listenAgain.firstOrNull?.id,
                                builder: (c, i) {
                                  final t = listenAgain[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
                                    classicArtwork: classicCards,
                                    url: t.coverUrl,
                                    title: t.title,
                                    subtitle: t.artist,
                                    artists: t.resolvedArtists,
                                    current: cur,
                                    playing: cur && player.isPlaying,
                                    onTap: () => play(listenAgain, i),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                      // 2. Time-of-day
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

                      // 4. Quick picks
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

                      _sec(
                        'station-shelf',
                        _DiscoveryShelf('Stations for You', [
                          for (final item in [personal, discovery])
                            (
                              name: item.title,
                              subtitle: 'Radio Station',
                              art: _ShelfArtwork(
                                item.accent,
                                item.stationIcon,
                                station: true,
                              ),
                              open: item.onTap,
                            ),
                          for (final item
                              in picks.where((item) => item.kind == _HeroKind.collage))
                            (
                              name: item.title,
                              subtitle: 'Artist Mix',
                              art: _ArtistShelfArt(
                                item.images,
                                background: const Color(0xFF513341),
                              ),
                              open: item.onTap,
                            ),
                        ]),
                      ),
                      _sec(
                        'moods',
                        _DiscoveryShelf('Find Your Mood', [
                          for (final mood in _moodCards)
                            (
                              name: mood.name,
                              subtitle: 'Mood',
                              art: _ShelfArtwork(mood.color, mood.icon),
                              open: () => playGenre(mood),
                            ),
                        ]),
                      ),
                      // 5. Artists
                      if (_chartArtists.isNotEmpty)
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
                                    for (final a in _chartArtists.take(10))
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
                                  final a = _chartArtists[i];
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

                      // 7. Your top artist
                      if (_favoriteArtist != null &&
                          _favoriteArtistTracks.isNotEmpty)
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

                      // 12. Albums for you (genuine AlbumItem releases only — never raw songs)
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
                                    title: MediaNormalizer.cleanAlbumTitle(
                                      alb.title,
                                    ),
                                    subtitle: MediaNormalizer.formatArtists(
                                      alb.artist,
                                    ),
                                    artists: ArtistRef.splitFromName(
                                      alb.artist,
                                    ),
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

                      // 13. Singles & EPs (opens Singles page, never auto-redirects to album)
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
                                        title: MediaNormalizer.cleanTitle(
                                          sgl.title,
                                        ),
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
                                    title: MediaNormalizer.cleanTitle(
                                      sgl.title,
                                    ),
                                    subtitle: MediaNormalizer.formatArtists(
                                      sgl.artist,
                                    ),
                                    artists: ArtistRef.splitFromName(
                                      sgl.artist,
                                    ),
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

                      // 11. Top Hits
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

                      // 9. Rediscover favorites (strictly audio songs in square cards)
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

                      // 8. Second favorite artist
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
                                  entries: _trackEntries(
                                    _secondFavoriteArtistTracks,
                                  ),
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
                                    onTap: () =>
                                        play(_secondFavoriteArtistTracks, i),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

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
