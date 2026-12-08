# Zenify Home & Library — Complete replacement source

These three files replace the exact versions in `chatgpt home design.zip`. No new dependency, shader or asset is required. Apply the incremental patch instead if you prefer not to replace whole files. Do not apply the patch again after replacing these files.

The shared DynamicIslandHeader adds an opt-in branded root layout; other pages keep their original behavior. Home uses the original feed and user actions; Library uses the original store and category destinations. The existing create/import playlist actions are now accessible on the Library title row. Existing auto-advancing hero and drifting genre rows are now manually scrollable.

Validation: delimiter checks and clean patch application passed; Flutter SDK unavailable, so compilation and device appearance/performance are not verified.

## 1. `mobile/lib/views/home/home_screen.dart`

```dart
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

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/dynamic_island_header.dart';
import '../../design_system/zen.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/player_state.dart';
import '../details/artist_screen.dart';
import '../details/album_screen.dart';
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
      padding: EdgeInsets.fromLTRB(rootPageUnit(context, 17), rootPageUnit(context, 24), rootPageUnit(context, 17), rootPageUnit(context, 9)),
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
                          fontFamily: 'SF Pro Text',
                          color: AppColors.textSecondary,
                          fontSize: rootPageUnit(context, 10.5),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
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
                            fontSize: rootPageUnit(context, 18.5),
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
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
  });
  final double height, itemExtent;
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
    return SizedBox(
      height: widget.height,
      child: ListView.builder(
        controller: _sc,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(left: rootPageUnit(context, 17), right: rootPageUnit(context, 7)),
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
            padding: EdgeInsets.only(right: rootPageUnit(context, 10)),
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
class _HeroItem {
  const _HeroItem(this.track, this.tag);
  final Track track;
  final String tag;
}

class _Hero extends StatefulWidget {
  const _Hero({
    super.key,
    required this.items,
    required this.player,
    required this.onTapItem,
  });
  final List<_HeroItem> items;
  final PlayerState player;
  final void Function(int index) onTapItem;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  @override
  Widget build(BuildContext context) {
    final width = rootPageUnit(context, 222);
    final height = rootPageUnit(context, 296);
    final radius = rootPageUnit(context, 8);
    final gap = rootPageUnit(context, 10);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _SecHeader(title: 'Top Picks for You'),
      _Shelf(height: height, itemExtent: width + gap,
        count: widget.items.length,
        builder: (context, i) {
          final item = widget.items[i];
          final track = item.track;
          return SpringPress(scale: .975, onTap: () => widget.onTapItem(i),
            child: ClipRRect(borderRadius: BorderRadius.circular(radius),
              child: Stack(fit: StackFit.expand, children: [
                _Img(track.coverUrl, radius: 0, cacheWidth: 680, fit: BoxFit.cover),
                // Blur only the caption area of the same image. The artwork
                // is not stretched and the caption itself is never filtered.
                Positioned.fill(child: IgnorePointer(child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.transparent, Colors.white],
                    stops: [0, .56, 1],
                  ).createShader(bounds),
                  child: ImageFiltered(imageFilter: ui.ImageFilter.blur(
                    sigmaX: 12, sigmaY: 12, tileMode: ui.TileMode.clamp),
                    child: _Img(track.coverUrl, radius: 0, cacheWidth: 680,
                      fit: BoxFit.cover)),
                ))),
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter,
                    end: Alignment.bottomCenter, colors: [Colors.transparent,
                      Colors.transparent, Color(0x24000000), Color(0xA6000000)],
                    stops: [0, .40, .67, 1]),
                ))),
                Positioned(left: rootPageUnit(context, 12), right: rootPageUnit(context, 12),
                  bottom: rootPageUnit(context, 12),
                  child: Column(mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.tag.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white70, fontSize: rootPageUnit(context, 10),
                        fontWeight: FontWeight.w600, letterSpacing: .4)),
                    SizedBox(height: rootPageUnit(context, 3)),
                    Text(MediaNormalizer.cleanCompactTitle(track.title), maxLines: 2,
                      overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white,
                        fontFamily: 'SF Pro Display', fontSize: rootPageUnit(context, 20),
                        fontWeight: FontWeight.w600, height: 1.08, letterSpacing: -.35)),
                    SizedBox(height: rootPageUnit(context, 3)),
                    Text(MediaNormalizer.formatArtists(track.artist), maxLines: 1,
                      overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white70,
                        fontSize: rootPageUnit(context, 11.5), fontWeight: FontWeight.w400)),
                  ])),
              ])));
        }),
    ]);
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
  });
  final String url, title, subtitle;
  final List<ArtistRef>? artists;
  final VoidCallback onTap;
  final bool playing, current;
  final bool circular = false;


  @override
  Widget build(BuildContext context) {
    final radius = rootPageUnit(context, 4);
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
              decoration: BoxDecoration(
                shape: circular ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: circular ? null : BorderRadius.circular(radius),
              ),
              child: ClipRRect(
                borderRadius: circular
                    ? BorderRadius.circular(999)
                    : BorderRadius.circular(radius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Img(url, circular: circular, radius: radius, cacheWidth: 400),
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
              fontFamily: 'SF Pro Display',
              color: current ? AppColors.accent : Colors.white,
              fontSize: rootPageUnit(context, 12.5),
              fontWeight: FontWeight.w400,
              letterSpacing: -0.2,
            ),
          ),
          SizedBox(height: rootPageUnit(context, 1)),
          if (artists != null && artists!.isNotEmpty && !circular)
            InteractiveArtistsText(
              artists: artists!,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'SF Pro Text',
                color: AppColors.textSecondary,
                fontSize: rootPageUnit(context, 11.5),
                fontWeight: FontWeight.w400,
                letterSpacing: -0.1,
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
                fontFamily: 'SF Pro Text',
                color: AppColors.textSecondary,
                fontSize: rootPageUnit(context, 11.5),
                fontWeight: FontWeight.w400,
                letterSpacing: -0.1,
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
                    _Img(track.coverUrl, radius: rootPageUnit(context, 4), cacheWidth: 720, fallbackVideoId: track.id),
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
              fontFamily: 'SF Pro Display',
              color: current ? AppColors.accent : Colors.white,
              fontSize: rootPageUnit(context, 12.5),
              fontWeight: FontWeight.w400,
              letterSpacing: -0.2,
            ),
          ),
          if (artistLabel.isNotEmpty) ...[
            SizedBox(height: rootPageUnit(context, 1)),
            Text(
              artistLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Text',
                color: AppColors.textSecondary,
                fontSize: rootPageUnit(context, 11.5),
                fontWeight: FontWeight.w400,
                letterSpacing: -0.1,
              ),
            ),
          ],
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
              _Img(track.coverUrl, radius: 0, cacheWidth: 420, fallbackVideoId: track.id),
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
                    _Img(track.coverUrl, radius: 0, cacheWidth: 420, fallbackVideoId: track.id),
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
                child: _Img(track.coverUrl, radius: 8, cacheWidth: 240, fallbackVideoId: track.id),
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
              _Img(track.coverUrl, radius: 0, cacheWidth: large ? 480 : 360, fallbackVideoId: track.id),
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
                      color: Colors.white.withValues(alpha: active ? 0.72 : 0.14),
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
      if (mounted && widget.name == requestedName && widget.image.isEmpty && url.isNotEmpty) {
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
                  ? _Img(effectiveImg, circular: true, cacheWidth: 256)
                  : const Center(
                      child: Icon(
                        CupertinoIcons.person_fill,
                        color: Colors.white54,
                        size: 42,
                      ),
                    ),
            ),
          ),
          SizedBox(height: rootPageUnit(context, 6)),
          Text(
            widget.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'SF Pro Display',
              color: Colors.white,
              fontSize: rootPageUnit(context, 12),
              fontWeight: FontWeight.w400,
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
  MediaQuery.textScalerOf(context).scale(rootPageUnit(context, 11.5)) * 1.2 + 8,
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
                      _Img(track.coverUrl, radius: rootPageUnit(context, 4), cacheWidth: 160, fallbackVideoId: track.id),
                      if (current)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(rootPageUnit(context, 4)),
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
                          fontWeight: FontWeight.w400,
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
                  child: IconButton(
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
              if (i >= tracks.length) return SizedBox(height: _homeTrackHeight(context));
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
              padding: EdgeInsets.only(left: p == 0 ? rootPageUnit(context, 17) : rootPageUnit(context, 8), right: rootPageUnit(context, 8)),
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
/*  Mood chips (Apple filter pills, minimal radius)                     */
/* ------------------------------------------------------------------ */
const _moods = [
  'Energize',
  'Relax',
  'Workout',
  'Commute',
  'Focus',
  'Party',
  'Romance',
  'Sad',
  'Sleep',
];

class _Chips extends StatelessWidget {
  const _Chips({required this.selected, required this.onSelect});
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: rootPageUnit(context, 44),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(rootPageUnit(context, 17), rootPageUnit(context, 7), rootPageUnit(context, 17), rootPageUnit(context, 5)),
        itemCount: _moods.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (ctx, i) {
          final on = i == selected;
          return Builder(
            builder: (c) => SpringPress(
              scale: 0.93,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelect(on ? -1 : i);
                Scrollable.ensureVisible(
                  c,
                  alignment: 0.5,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                );
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? Colors.white : AppColors.surface2,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 260),
                  style: TextStyle(
                    color: on ? Colors.black : Colors.white,
                    fontSize: rootPageUnit(context, 12.5),
                    fontWeight: FontWeight.w600,
                  ),
                  child: Text(_moods[i]),
                ),
              ),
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

class _GenreTile extends StatelessWidget {
  const _GenreTile(
    this.g, {
    required this.onTap,
    this.imageUrl,
    this.seed = 0,
    this.tilt = 0.24,
  });
  final _Genre g;
  final VoidCallback onTap;
  final String? imageUrl;
  final int seed;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    const radius = 12.0;
    final secondary = Color.lerp(g.color, Colors.black, 0.42)!;
    return SpringPress(
      onTap: onTap,
      scale: 0.96,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _BrowsePosterArt(
              primary: g.color,
              secondary: secondary,
              seed: seed,
              covers: imageUrl != null && imageUrl!.isNotEmpty
                  ? [imageUrl!]
                  : const [],
              icon: g.icon,
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.38),
                    ],
                  ),
                ),
                child: Text(
                  g.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    height: 1.12,
                    shadows: [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.40),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                    width: 0.75,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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
                      0.50, 0.85, 0.17, 0, 24,
                      0.50, 0.85, 0.17, 0, 24,
                      0.50, 0.85, 0.17, 0, 24,
                      0, 0, 0, 1, 0,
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
          ..shader = RadialGradient(
            colors: [
              pal[i + 1].withValues(alpha: 0.95),
              pal[i + 1].withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r * (0.7 + 0.1 * i))),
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

/// Endlessly drifting row of genre tiles. Drag to take over, it resumes on its own.
class _MarqueeRow extends StatefulWidget {
  const _MarqueeRow({
    required this.indices,
    required this.artFor,
    required this.onTap,
    this.reverse = false,
    this.speed = 24,
    this.startOffset = 0,
  });
  final List<int> indices;
  final String? Function(int genreIndex) artFor;
  final void Function(_Genre g) onTap;
  final bool reverse;
  final double speed, startOffset;

  @override
  State<_MarqueeRow> createState() => _MarqueeRowState();
}

class _MarqueeRowState extends State<_MarqueeRow> {
  @override
  Widget build(BuildContext context) {
    final indices = widget.reverse ? widget.indices.reversed.toList() : widget.indices;
    final width = rootPageUnit(context, 146);
    return _Shelf(height: width * .68, itemExtent: width + rootPageUnit(context, 10),
      count: indices.length, builder: (_, i) {
        final gi = indices[i];
        final g = _genres[gi];
        return _GenreTile(g, imageUrl: widget.artFor(gi), seed: gi,
          tilt: gi.isEven ? .24 : -.2, onTap: () => widget.onTap(g));
      });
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

class _SectionSheet extends StatefulWidget {
  const _SectionSheet({
    required this.title,
    required this.entries,
    required this.player,
    required this.open,
    this.overline,
  });
  final String title;
  final String? overline;
  final List<_ListEntry> entries;
  final PlayerState player;
  final void Function(Widget screen) open;

  @override
  State<_SectionSheet> createState() => _SectionSheetState();
}

class _SectionSheetState extends State<_SectionSheet>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _dy = ValueNotifier<double>(0);
  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  double _from = 0;

  @override
  void initState() {
    super.initState();
    _back.addListener(
      () =>
          _dy.value = _from * (1 - Curves.easeOutCubic.transform(_back.value)),
    );
  }

  @override
  void dispose() {
    _back.dispose();
    _dy.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  void _go(Widget screen) {
    Navigator.of(context).pop();
    widget.open(screen);
  }

  void _menu(Track t) {
    final p = widget.player;
    final artists = t.resolvedArtists;
    ZenDropdown.showTrackMenu(
      context: context,
      track: t,
      trackTitle: t.title,
      artistName: t.artist,
      albumName: t.album,
      coverUrl: t.coverUrl,
      onPlayNext: () => p.playNext(t),
      onPlayLater: () => p.playLast(t),
      onGoToArtist: () {
        if (artists.length > 1) {
          showArtistPopup(context, artists: artists);
        } else if (artists.isNotEmpty) {
          _go(
            ArtistScreen(
              artistName: artists.first.name,
              browseId:
                  artists.first.id.isNotEmpty &&
                      !artists.first.id.contains('_')
                  ? artists.first.id
                  : null,
            ),
          );
        }
      },
      onGoToAlbum:
          !AlbumResolver.isVideoTrack(t) &&
              AlbumResolver.isValidAlbumTitle(t.album)
          ? () {
              final bId = AlbumResolver.sanitizeAlbumBrowseId(t.albumBrowseId);
              final isSing =
                  bId == null && AlbumResolver.isSingleReleaseTitle(t.album);
              _go(
                AlbumScreen(
                  albumTitle: isSing
                      ? MediaNormalizer.cleanTitle(t.album)
                      : MediaNormalizer.cleanAlbumTitle(t.album),
                  artistName: MediaNormalizer.formatArtists(t.artist),
                  coverUrl: t.coverUrl,
                  browseId: bId,
                  initialTracks: [t],
                  isSingle: isSing,
                ),
              );
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topGap = mq.padding.top + 10;

    return Material(
      type: MaterialType.transparency,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ValueListenableBuilder<double>(
          valueListenable: _dy,
          builder: (context, dy, child) =>
              Transform.translate(offset: Offset(0, dy), child: child),
          child: Container(
            height: mq.size.height - topGap,
            decoration: const BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              child: Column(
                children: [
                  // Header (drag down to dismiss)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (_) => _back.stop(),
                    onVerticalDragUpdate: (d) =>
                        _dy.value = math.max(0, _dy.value + d.delta.dy),
                    onVerticalDragEnd: (d) {
                      if (_dy.value > 140 || (d.primaryVelocity ?? 0) > 800) {
                        _close();
                      } else {
                        _from = _dy.value;
                        _back.forward(from: 0);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 16, 14),
                      child: Column(
                        children: [
                          Container(
                            width: 38,
                            height: 5,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (widget.overline != null)
                                      Text(
                                        widget.overline!.toUpperCase(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'SF Pro Display',
                                        color: Colors.white,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.7,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SpringPress(
                                scale: 0.9,
                                onTap: _close,
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: const BoxDecoration(
                                    color: AppColors.surface2,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    color: AppColors.textSecondary,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(height: 0.5, color: AppColors.hairline),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: widget.player,
                      builder: (context, _) {
                        final cur = widget.player.currentTrack?.id;
                        return ListView.builder(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: EdgeInsets.only(
                            bottom: mq.padding.bottom + 24,
                          ),
                          itemExtent: 76,
                          itemCount: widget.entries.length,
                          addAutomaticKeepAlives: false,
                          itemBuilder: (context, i) {
                            final e = widget.entries[i];
                            final isCur = e.track != null && cur == e.track!.id;
                            return _SheetRow(
                              entry: e,
                              current: isCur,
                              playing: isCur && widget.player.isPlaying,
                              onTap: () {
                                if (e.closeOnTap) Navigator.of(context).pop();
                                e.onTap();
                              },
                              onMenu: e.track == null
                                  ? null
                                  : () => _menu(e.track!),
                            );
                          },
                        );
                      },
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
    final thumbW = isVid ? 74.0 : 56.0;
    final thumbH = isVid ? 42.0 : 56.0;
    return SpringPress(
      scale: 0.985,
      onTap: onTap,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 20),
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
                          size: 56,
                        )
                      else
                        _Img(
                          entry.cover,
                          radius: 5,
                          circular: entry.circular,
                          cacheWidth: 220,
                        ),
                      if (current)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          alignment: Alignment.center,
                          child: _EqBars(playing: playing, height: 18),
                        ),
                      if (isVid && !current)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 10,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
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
                          fontSize: 17,
                          fontWeight: FontWeight.w400,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        entry.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onMenu != null)
                  IconButton(
                    onPressed: onMenu,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: AppColors.textSecondary,
                      size: 22,
                    ),
                  )
                else
                  const SizedBox(width: 20),
              ],
            ),
          ),
          Positioned(
            left: 90,
            right: 0,
            bottom: 0,
            child: Container(height: 0.5, color: AppColors.hairline),
          ),
        ],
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
  int _mood = -1;
  int _refresh = 0;
  bool _loading = true;
  bool _loadingMood = false;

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
  List<Track> _moodTracks = [];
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
      _moodTracks = sl.filterTracks(_moodTracks);
      _chartTracks = sl.filterTracks(_chartTracks);
      _homeVideos = sl.filterTracks(_homeVideos);
      _favoriteArtistTracks = sl.filterTracks(_favoriteArtistTracks);
      _secondFavoriteArtistTracks = sl.filterTracks(_secondFavoriteArtistTracks);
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
            final cid =
                out[i].id.replaceFirst(RegExp(r'^(yt-|yt:)'), '').trim();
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
              .search('top $primaryLang$genrePart songs charts', forceRefresh: refresh)
              .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
              .catchError((_) => <Track>[]),
        );
      } else if (primaryGenre.isNotEmpty) {
        chartsFutures.add(
          InnerTubeService.instance
              .search('top ${country.name} $primaryGenre songs', forceRefresh: refresh)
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
                  _chartTracks = _allowAudio(rankedChartTracks)
                      .take(16)
                      .toList();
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

  void _onSelectMood(int index) {
    if (_mood == index) {
      setState(() {
        _mood = -1;
        _moodTracks = [];
        _loadingMood = false;
      });
      return;
    }

    setState(() {
      _mood = index;
      _loadingMood = true;
    });

    final mood = _moods[index];
    final primaryLang = _effectivePrimaryLanguage;
    final country = CountryService.instance.currentCountry;
    final langPrefix = primaryLang.isNotEmpty
        ? '$primaryLang '
        : '${country.name} ';
    final query = '$langPrefix$mood hits';

    InnerTubeService.instance
        .search(query)
        .then((tracks) {
          if (mounted && _mood == index) {
            setState(() {
              _moodTracks = _allowAudio(tracks).take(16).toList();
              _loadingMood = false;
            });
          }
        })
        .catchError((_) {
          if (mounted && _mood == index) {
            setState(() => _loadingMood = false);
          }
        });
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
                final filtered = SuggestLessService.instance.filterTracks(tracks);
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
    key: ValueKey('$_seed-$key'), child: child,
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
    showGeneralDialog(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (ctx, _, _) => _SectionSheet(
        title: title,
        overline: overline,
        entries: entries,
        player: player,
        open: _open,
      ),
      transitionBuilder: (ctx, anim, _, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
            .animate(
              CurvedAnimation(
                parent: anim,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ),
            ),
        child: child,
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
    final ext = cw + gap;
    final artistSize = rootPageUnit(context, 94);
    final artistExt = artistSize + gap;
    final videoWidth = rootPageUnit(context, 302);
    final videoExt = videoWidth + gap;
    final scaler = MediaQuery.textScalerOf(context);
    final labels = scaler.scale(rootPageUnit(context, 12.5)) * 1.35 +
        scaler.scale(rootPageUnit(context, 11.5)) * 1.35 + rootPageUnit(context, 12);
    final artistLabels = scaler.scale(rootPageUnit(context, 12)) * 2.6 + rootPageUnit(context, 10);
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

    // Hero items (mixed from real audio data, de-duplicated, strictly NO video songs)
    final heroItems = <_HeroItem>[];
    final seen = <String>{};
    void addHero(Iterable<Track> ts, String tag, int n) {
      var c = 0;
      for (final t in ts) {
        if (c >= n) break;
        if (!_isAudioTrack(t)) continue;
        if (seen.add(t.id)) {
          heroItems.add(_HeroItem(t, tag));
          c++;
        }
      }
    }

    addHero(audioHistory, 'Jump back in', 1);
    addHero(quick, 'Made for you', 2);
    addHero(fresh, 'New release', 2);
    addHero(charts, 'Trending in ${country.name}', 2);
    final heroTracks = heroItems.map((e) => e.track).toList();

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
    String? genreArt(int i) =>
        artPool.isEmpty ? null : artPool[(i * 3 + 1) % artPool.length];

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

    return Scaffold(
      backgroundColor: Colors.black,
      body:
          _loading &&
              _quickPicks.isEmpty &&
              _chartTracks.isEmpty &&
              _recentHistory.isEmpty
          ? Stack(children: [
              const Center(child: CupertinoActivityIndicator(color: Colors.white70, radius: 14)),
              Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
                title: 'Home', brandedRoot: true, showBack: false, isDockPage: true,
                height: rootPageUnit(context, 34), topPadding: brandedRootHeaderTop(context),
                horizontalMargin: rootPageUnit(context, 17),
                scrollController: _homeScrollController, showProfile: true,
              )),
              Positioned(top: brandedRootHeaderExtent(context), left: 0, right: 0,
                child: const BrandedPageTitle(title: 'Home')),
            ])
          : Stack(
              children: [
                RefreshIndicator(
                  edgeOffset: brandedRootHeaderExtent(context),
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
                      SliverToBoxAdapter(child: SizedBox(height: brandedRootHeaderExtent(context))),
                      const SliverToBoxAdapter(child: BrandedPageTitle(title: 'Home')),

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
                            if (heroItems.isNotEmpty)
                              _Hero(
                                key: ValueKey(
                                  'hero-$_refresh-${heroItems.length}',
                                ),
                                items: heroItems,
                                player: player,
                                onTapItem: (i) {
                                  final t = heroTracks[i];
                                  final isSingleOnly =
                                      !AlbumResolver.isValidAlbumTitle(t.album) ||
                                      AlbumResolver.isSingleReleaseTitle(
                                        t.album,
                                      );
                                  MediaRouter.openForTrack(
                                    context,
                                    t,
                                    forceSingle: isSingleOnly,
                                    useShellTab: true,
                                  );
                                },
                              ),
                            _Chips(selected: _mood, onSelect: _onSelectMood),
                          ],
                        ),
                      ),

                      // 1. Mood Spotlight Shelf (Active when a mood chip is tapped)
                      if (_mood != -1)
                        _sec(
                          'mood-spotlight',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SecHeader(
                                title: '${_moods[_mood]} Spotlight',
                                overline: 'Curated for this moment',
                                onMore: () => _openSection(
                                  title: '${_moods[_mood]} Spotlight',
                                  overline: 'Curated for this moment',
                                  entries: _trackEntries(_moodTracks),
                                ),
                              ),
                              if (_loadingMood)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 36),
                                  child: Center(
                                    child: CupertinoActivityIndicator(
                                      color: Colors.white70,
                                      radius: 12,
                                    ),
                                  ),
                                )
                              else if (_moodTracks.isNotEmpty)
                                _PagedRows(
                                  tracks: _moodTracks.take(16).toList(),
                                  rows: 4,
                                  player: player,
                                  onPlay: (i) => play(_moodTracks, i),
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: fresh.length,
                                builder: (c, i) {
                                  final t = fresh[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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

                      // 2. Time-of-day
                      if (_timeOfDayTracks.isNotEmpty)
                        _sec(
                          'time-of-day',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SecHeader(
                                title: _timeOfDayMoodLabel,
                                overline: _timeOfDayGreeting,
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: _timeOfDayTracks.length,
                                builder: (c, i) {
                                  final t = _timeOfDayTracks[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: listenAgain.length,
                                leadId: listenAgain.firstOrNull?.id,
                                builder: (c, i) {
                                  final t = listenAgain[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: quick.length,
                                builder: (c, i) {
                                  final t = quick[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: _favoriteArtistTracks.length,
                                builder: (c, i) {
                                  final t = _favoriteArtistTracks[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: _secondFavoriteArtistTracks.length,
                                builder: (c, i) {
                                  final t = _secondFavoriteArtistTracks[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: audioRediscover.length,
                                leadId: audioRediscover.firstOrNull?.id,
                                builder: (c, i) {
                                  final t = audioRediscover[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: charts.length,
                                builder: (c, i) {
                                  final t = charts[i];
                                  final cur = player.currentTrack?.id == t.id;
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: _homeAlbums.length,
                                builder: (c, i) {
                                  final alb = _homeAlbums[i];
                                  return _CoverCard(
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
                                height: cw + labels,
                                itemExtent: ext,
                                count: _homeSingles.length,
                                builder: (c, i) {
                                  final sgl = _homeSingles[i];
                                  return _CoverCard(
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

                      // Existing browse categories: two manually scrolling rows
                      SliverToBoxAdapter(
                        child: KeyedSubtree(
                          key: ValueKey('$_seed-genres'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _SecHeader(
                                title: 'Moods & genres',
                                overline: 'Browse all',
                              ),
                              _MarqueeRow(
                                indices: const [0, 2, 4, 6, 8, 10],
                                artFor: genreArt,
                                onTap: playGenre,
                                speed: 26,
                              ),
                              const SizedBox(height: 6),
                              _MarqueeRow(
                                indices: const [1, 3, 5, 7, 9, 11],
                                artFor: genreArt,
                                onTap: playGenre,
                                reverse: true,
                                speed: 20,
                                startOffset: 160,
                              ),
                            ],
                          ),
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
                    height: rootPageUnit(context, 34),
                    topPadding: brandedRootHeaderTop(context),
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
```

## 2. `mobile/lib/views/library/library_screen.dart`

```dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoIcons,
        CupertinoPageRoute,
        CupertinoSearchTextField,
        CupertinoSliverRefreshControl,
        CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/datasources/catalog_datasource.dart';
import '../../design_system/tokens/app_typography.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/dynamic_island_header.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/auth_state.dart';
import '../../services/dock_visibility.dart';
import '../../services/download_service.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../../services/youtube_link_importer.dart';
import '../../utils/media_normalizer.dart';
import '../details/album_screen.dart';
import '../details/artist_screen.dart';
import '../details/release_page_motion.dart';

/* ═══════════════════════════════════════════════════════════════════
 *  Tokens (Apple Music look: pure black, rose accent, hairlines)
 * ═══════════════════════════════════════════════════════════════════ */
const _rose = Color(0xFFFA2D48);
const _fill = Color(0x1FFFFFFF); // white 12%
const _hair = Color(0x26FFFFFF); // separators
const _sub = Color(0x99EBEBF5); // secondary label
const _tile = Color(0xFFEFEFF1); // light tile (liked cover)

/// Slightly under-damped spring: settles fast with a tiny, natural overshoot.
const _springD = SpringDescription(mass: 1, stiffness: 380, damping: 26);

void _spring(AnimationController c, double to, {double v = 0}) {
  c.animateWith(SpringSimulation(_springD, c.value, to, v));
}

TextStyle _t(
  double size, {
  FontWeight w = FontWeight.w400,
  Color c = Colors.white,
  double? ls,
}) => AppTypography.headline.copyWith(
  fontSize: size,
  fontWeight: w,
  color: c,
  letterSpacing: ls,
);

String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

SliverGridDelegateWithFixedCrossAxisCount _gridDelegate(BuildContext context) {
  return const SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    crossAxisSpacing: 16,
    mainAxisSpacing: 16,
    childAspectRatio: 0.70,
  );
}

bool _looksLikeLink(String text) {
  final q = text.toLowerCase().trim();
  return q.startsWith('http://') ||
      q.startsWith('https://') ||
      q.contains('youtube.com') ||
      q.contains('youtu.be') ||
      q.contains('spotify.com') ||
      q.contains('apple.com') ||
      q.contains('jiosaavn.com');
}

enum _Sort {
  recent('Recently Added'),
  title('Title'),
  artist('Artist');

  const _Sort(this.label);
  final String label;
}

enum _Cat {
  liked('Favourite Songs', CupertinoIcons.star_fill),
  albums('Albums', Icons.album_rounded),
  artists('Artists', Icons.mic_external_on_rounded),
  playlists('Playlists', Icons.queue_music_rounded),
  downloaded('Downloaded', CupertinoIcons.arrow_down_circle_fill);

  const _Cat(this.label, this.icon);
  final String label;
  final IconData icon;
}

/* ═══════════════════════════════════════════════════════════════════
 *  Spring primitives
 * ═══════════════════════════════════════════════════════════════════ */

/// Pulses its child with a spring whenever [trigger] changes
/// (like heart, follow pill, add/check toggles).
class _Bump extends StatefulWidget {
  const _Bump({required this.trigger, required this.child});
  final Object? trigger;
  final Widget child;

  @override
  State<_Bump> createState() => _BumpState();
}

class _BumpState extends State<_Bump> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _Bump old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) {
      _c.value = 0.78;
      _spring(_c, 1, v: 5);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (_, ch) => Transform.scale(scale: _c.value, child: ch),
  );
}

/// One-shot staggered spring entrance (rise + fade + scale).
class _SpringAppear extends StatefulWidget {
  const _SpringAppear({required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  State<_SpringAppear> createState() => _SpringAppearState();
}

class _SpringAppearState extends State<_SpringAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.index >= 10) {
      _c.value = 1;
    } else {
      _timer = Timer(Duration(milliseconds: 35 * widget.index), () {
        if (mounted) _spring(_c, 1);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, ch) {
        final v = _c.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0).toDouble(),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 18),
            child: Transform.scale(scale: 0.94 + 0.06 * v, child: ch),
          ),
        );
      },
    );
  }
}

/* ═══════════════════════════════════════════════════════════════════
 *  Shared actions
 * ═══════════════════════════════════════════════════════════════════ */
void _play(BuildContext c, List<Track> l, int i) {
  if (l.isEmpty) return;
  HapticFeedback.lightImpact();
  final startIdx = i.clamp(0, l.length - 1);
  final ctx = PlaybackContext(
    type: PlaybackContextType.library,
    id: 'library',
    tracks: l,
    startTrack: l[startIdx],
  );
  c.read<PlayerState>().setQueue(
    l,
    startIndex: startIdx,
    collectionLocked: true,
    context: ctx,
  );
}

void _shuffle(BuildContext c, List<Track> l) {
  if (l.isEmpty) return;
  HapticFeedback.lightImpact();
  final ctx = PlaybackContext(
    type: PlaybackContextType.library,
    id: 'library',
    tracks: l,
    startTrack: l.first,
  );
  c.read<PlayerState>().setQueue(
    l,
    startIndex: 0,
    shuffle: true,
    collectionLocked: true,
    context: ctx,
  );
}

Future<T?> _push<T>(BuildContext c, Widget page, {bool modal = false}) {
  HapticFeedback.selectionClick();
  return Navigator.of(
    c,
  ).push(ZenPageRoute<T>(builder: (_) => page, fullscreenDialog: modal));
}

void _openArtist(BuildContext c, String name) =>
    _push(c, ArtistScreen(artistName: MediaNormalizer.stripIdNoise(name)));

void _openAlbum(BuildContext c, String title, String artist, String cover) {
  final isSing = AlbumResolver.isSingleReleaseTitle(title);
  _push(
    c,
    AlbumScreen(
      albumTitle: MediaNormalizer.stripIdNoise(title),
      artistName: MediaNormalizer.stripIdNoise(artist),
      coverUrl: cover,
      isSingle: isSing,
    ),
  );
}

Future<String?> _promptName(
  BuildContext c, {
  required String title,
  String initial = '',
  required String confirm,
}) => ZenDropdown.showInputSheet(
  context: c,
  title: title,
  initialValue: initial,
  hintText: 'Playlist Name',
  confirmLabel: confirm,
);

Future<bool> _confirm(
  BuildContext c, {
  required String title,
  required String message,
  required String action,
}) => ZenDropdown.showConfirmSheet(
  context: c,
  title: title,
  message: message,
  confirmLabel: action,
);

Future<UserPlaylist?> _createPlaylist(BuildContext c, {Track? first}) async {
  final n = await _promptName(c, title: 'New Playlist', confirm: 'Create');
  if (n == null || n.isEmpty || !c.mounted) return null;
  final store = LibraryStore.instance;
  final p = store.createPlaylist(n, first: first);
  HapticFeedback.mediumImpact();
  _push(c, _PlaylistPage(p));
  return p;
}

Future<void> _importPlaylist(
  BuildContext c, {
  UserPlaylist? targetPlaylist,
}) async {
  HapticFeedback.lightImpact();
  final imported = await DockVisibility.runModal<UserPlaylist?>(
    () => showModalBottomSheet<UserPlaylist>(
      context: c,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      isScrollControlled: true,
      enableDrag: true,
      builder: (ctx) =>
          _ImportLinkBottomSheetContent(targetPlaylist: targetPlaylist),
    ),
  );
  if (imported != null && c.mounted) {
    _push(c, _PlaylistPage(imported));
  }
}

class _ImportLinkBottomSheetContent extends StatefulWidget {
  const _ImportLinkBottomSheetContent({this.targetPlaylist});
  final UserPlaylist? targetPlaylist;

  @override
  State<_ImportLinkBottomSheetContent> createState() =>
      _ImportLinkBottomSheetContentState();
}

class _ImportLinkBottomSheetContentState
    extends State<_ImportLinkBottomSheetContent> {
  final TextEditingController _ctrl = TextEditingController();
  bool _loading = false;
  String? _statusText;
  String? _error;
  String? _clipboardCandidate;
  String _targetMode = 'new';
  String? _selectedExistingId;

  @override
  void initState() {
    super.initState();
    if (widget.targetPlaylist != null) {
      _targetMode = 'existing';
      _selectedExistingId = widget.targetPlaylist!.id;
    } else {
      final playlists = LibraryStore.instance.playlists;
      if (playlists.isNotEmpty) {
        _selectedExistingId = playlists.first.id;
      }
    }
    _checkClipboard();
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.contains('youtube.com') ||
          text.contains('youtu.be') ||
          text.contains('spotify.com') ||
          text.contains('jiosaavn.com') ||
          text.contains('apple.com') ||
          text.startsWith('PL') ||
          text.startsWith('OLAK') ||
          text.startsWith('MPREb_')) {
        if (mounted) {
          setState(() => _clipboardCandidate = text);
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      setState(
        () => _error =
            'Please paste a valid YouTube, Spotify, Apple Music, or JioSaavn link.',
      );
      return;
    }

    setState(() {
      _loading = true;
      _statusText = 'Fetching playlist & tracks…';
      _error = null;
    });

    try {
      final result = await YouTubeLinkImporter.instance.resolve(text);
      if (!mounted) return;

      if (result == null || result.tracks.isEmpty) {
        setState(() {
          _loading = false;
          _statusText = null;
          _error =
              'Could not fetch tracks. Ensure the link is public or unlisted.';
        });
        return;
      }

      final store = LibraryStore.instance;
      UserPlaylist? targetP;
      if (_targetMode == 'existing' && _selectedExistingId != null) {
        store.addTracksToPlaylist(_selectedExistingId!, result.tracks);
        targetP = store.playlistById(_selectedExistingId!);
      } else {
        targetP = store.importPlaylist(result.title, result.tracks);
      }

      HapticFeedback.mediumImpact();
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
          title: 'Imported ${result.tracks.length} Songs',
          body: result.title,
          leading: const Icon(
            CupertinoIcons.checkmark_alt_circle_fill,
            color: Color(0xFFE11D48),
            size: 18,
          ),
        ),
      );

      Navigator.of(context, rootNavigator: true).pop(targetP);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _statusText = null;
          _error = 'Error resolving link: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    final playlists = store.playlists;
    final mq = MediaQuery.of(context);
    final isTargetLocked = widget.targetPlaylist != null;

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: AppleGlass(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        blur: 32,
        tint: const Color(0xF0121214),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(
                200.0,
                mq.size.height - mq.viewInsets.bottom - mq.padding.top - 24,
              ),
            ),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                math.max(18, mq.padding.bottom + 10),
              ),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4.5,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _rose.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        CupertinoIcons.link,
                        color: _rose,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isTargetLocked
                                ? 'Add Link to ${widget.targetPlaylist!.name}'
                                : 'Import Playlist from Link',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'SF Pro Display',
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'YouTube Music, Spotify, Apple Music, or JioSaavn',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFA1A1A6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    PressableScale(
                      onTap: () =>
                          Navigator.of(context, rootNavigator: true).pop(),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const ShapeDecoration(
                          shape: CircleBorder(),
                          color: Color(0x1FFFFFFF),
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_clipboardCandidate != null && _ctrl.text.isEmpty) ...[
                  const SizedBox(height: 12),
                  PressableScale(
                    scale: 0.98,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _ctrl.text = _clipboardCandidate!;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _rose.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _rose.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            CupertinoIcons.doc_on_clipboard,
                            color: _rose,
                            size: 15,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Paste from clipboard: ${_clipboardCandidate!}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _rose,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                CupertinoTextField(
                  controller: _ctrl,
                  autofocus: true,
                  placeholder: 'https://music.youtube.com/playlist?list=…',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  style: const TextStyle(
                    fontFamily: 'SF Pro',
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  placeholderStyle: TextStyle(
                    fontFamily: 'SF Pro',
                    color: Colors.white.withValues(alpha: 0.35),
                    fontSize: 14,
                  ),
                  cursorColor: _rose,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E22),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  suffix: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _ctrl,
                    builder: (_, val, _) {
                      if (val.text.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: PressableScale(
                            onTap: () async {
                              final d = await Clipboard.getData(
                                Clipboard.kTextPlain,
                              );
                              if (d?.text != null &&
                                  d!.text!.trim().isNotEmpty) {
                                setState(() => _ctrl.text = d.text!.trim());
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Paste',
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: Colors.white54,
                          ),
                          onPressed: () => setState(() => _ctrl.clear()),
                        ),
                      );
                    },
                  ),
                ),
                if (!isTargetLocked && playlists.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: PressableScale(
                          onTap: () => setState(() => _targetMode = 'new'),
                          child: Container(
                            height: 38,
                            decoration: BoxDecoration(
                              color: _targetMode == 'new'
                                  ? _rose.withValues(alpha: 0.22)
                                  : const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _targetMode == 'new'
                                    ? _rose.withValues(alpha: 0.6)
                                    : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'New Playlist',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _targetMode == 'new'
                                    ? _rose
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PressableScale(
                          onTap: () => setState(() => _targetMode = 'existing'),
                          child: Container(
                            height: 38,
                            decoration: BoxDecoration(
                              color: _targetMode == 'existing'
                                  ? _rose.withValues(alpha: 0.22)
                                  : const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _targetMode == 'existing'
                                    ? _rose.withValues(alpha: 0.6)
                                    : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Existing Playlist',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _targetMode == 'existing'
                                    ? _rose
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_targetMode == 'existing') ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E22),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedExistingId,
                          isExpanded: true,
                          dropdownColor: const Color(0xFF1E1E22),
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          items: playlists
                              .map(
                                (p) => DropdownMenuItem<String>(
                                  value: p.id,
                                  child: Text(
                                    '${p.name} (${store.playlistTracks(p).length} songs)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id != null) {
                              setState(() => _selectedExistingId = id);
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],
                if (_statusText != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const CupertinoActivityIndicator(radius: 7, color: _rose),
                      const SizedBox(width: 8),
                      Text(
                        _statusText!,
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: _rose,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: PressableScale(
                        onTap: () =>
                            Navigator.of(context, rootNavigator: true).pop(),
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E1E22),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'Cancel',
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _ctrl,
                        builder: (_, val, _) {
                          final canSubmit =
                              val.text.trim().isNotEmpty && !_loading;
                          return PressableScale(
                            scale: 0.96,
                            onTap: canSubmit ? _submit : null,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFF18181B),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: canSubmit
                                      ? _rose.withValues(alpha: 0.5)
                                      : Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_loading) ...[
                                    const CupertinoActivityIndicator(
                                      color: _rose,
                                      radius: 8,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Text(
                                    _loading ? 'IMPORTING…' : 'FETCH & IMPORT',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2,
                                      color: canSubmit ? _rose : Colors.white38,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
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

/// Long-press / ellipsis menu for any song.
Future<void> _trackActions(BuildContext c, Track t) =>
    ZenDropdown.showTrackMenu(context: c, track: t);

Future<void> _playlistMenu(
  BuildContext c,
  UserPlaylist p, {
  bool inDetail = false,
}) async {
  HapticFeedback.mediumImpact();
  final store = LibraryStore.instance;
  final tracks = store.playlistTracks(p);
  final firstCover = tracks.isNotEmpty ? tracks.first.coverUrl : null;
  await ZenDropdown.show<void>(
    context: c,
    title: p.name,
    subtitle: _n(tracks.length, 'Song', 'Songs'),
    coverUrl: firstCover,
    shareText: '${p.name} playlist on Zenify',
    shareUrl: 'https://zenify.app/playlist/${Uri.encodeComponent(p.name)}',
    items: [
      if (tracks.isNotEmpty)
        ZenDropdownItem(
          title: 'Play',
          icon: CupertinoIcons.play_fill,
          onTap: () => _play(c, tracks, 0),
        ),
      if (tracks.isNotEmpty)
        ZenDropdownItem(
          title: 'Shuffle',
          icon: CupertinoIcons.shuffle,
          onTap: () => _shuffle(c, tracks),
        ),
      if (tracks.isNotEmpty) ...[
        () {
          final dl = DownloadService.instance;
          final allDl = tracks.every((t) => dl.isDownloaded(t.id));
          final someDownloading = tracks.any((t) => dl.isDownloading(t.id));
          if (allDl) {
            return ZenDropdownItem(
              title: 'Remove Playlist from Downloads',
              subtitle: '${tracks.length} songs stored offline',
              icon: CupertinoIcons.arrow_down_circle_fill,
              isDestructive: true,
              onTap: () async {
                for (final t in tracks) {
                  await dl.deleteDownload(t.id);
                }
                HapticFeedback.lightImpact();
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'del_playlist_dl_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'Downloads Removed',
                    body: '${p.name} removed from offline storage',
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: Colors.white70,
                      size: 18,
                    ),
                  ),
                );
              },
            );
          } else if (someDownloading) {
            return ZenDropdownItem(
              title: 'Downloading Playlist…',
              subtitle: 'Saving tracks for offline playback',
              icon: CupertinoIcons.arrow_down_circle,
              iconColor: const Color(0xFFE11D48),
              onTap: () {},
            );
          } else {
            return ZenDropdownItem(
              title: 'Download Playlist',
              subtitle:
                  '${tracks.length} songs · Under ~${(tracks.length * 3.8).toStringAsFixed(0)} MB',
              icon: CupertinoIcons.arrow_down_circle,
              iconColor: const Color(0xFFE11D48),
              onTap: () {
                HapticFeedback.mediumImpact();
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'dl_playlist_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'Downloading Playlist',
                    body:
                        'Downloading ${tracks.length} songs for offline listening',
                    leading: const Icon(
                      CupertinoIcons.arrow_down_circle,
                      color: Color(0xFFE11D48),
                      size: 18,
                    ),
                  ),
                );
                dl.downloadBulk(tracks).then((count) {
                  IslandNotifier.instance.show(
                    IslandNotification(
                      id: 'dl_playlist_done_${DateTime.now().millisecondsSinceEpoch}',
                      title: 'Playlist Downloaded',
                      body: '$count songs from ${p.name} saved offline',
                      leading: const Icon(
                        CupertinoIcons.checkmark_circle_fill,
                        color: Color(0xFFE11D48),
                        size: 18,
                      ),
                    ),
                  );
                });
              },
            );
          }
        }(),
      ],
      if (inDetail) ...[
        ZenDropdownItem(
          title: 'Add Songs…',
          icon: CupertinoIcons.plus_circle,
          onTap: () => _push(c, _AddSongsPage(p), modal: true),
        ),
        ZenDropdownItem(
          title: 'Add from Link…',
          icon: CupertinoIcons.link,
          onTap: () => _importPlaylist(c, targetPlaylist: p),
        ),
      ],
      ZenDropdownItem(
        title: 'Add to Story',
        icon: CupertinoIcons.sparkles,
        onTap: () {
          final distinctCovers = tracks
              .map((t) => t.coverUrl)
              .where((u) => u.isNotEmpty)
              .toSet()
              .toList();
          Navigator.of(c, rootNavigator: true).push(
            CupertinoPageRoute(
              builder: (_) => StoryPreviewScreen(
                content: PlaylistStoryContent(
                  playlistTitle: p.name,
                  covers: distinctCovers,
                  owner: 'Your Playlist',
                  tracks: tracks,
                ),
              ),
            ),
          );
        },
      ),
      ZenDropdownItem(
        title: 'Rename',
        icon: CupertinoIcons.pencil,
        onTap: () async {
          if (!c.mounted) return;
          final n = await _promptName(
            c,
            title: 'Rename Playlist',
            initial: p.name,
            confirm: 'Save',
          );
          if (n != null && n.isNotEmpty) store.renamePlaylist(p.id, n);
        },
      ),
      ZenDropdownItem(
        title: 'Delete Playlist',
        icon: CupertinoIcons.trash,
        isDestructive: true,
        onTap: () async {
          if (!c.mounted) return;
          final ok = await _confirm(
            c,
            title: 'Delete “${p.name}”?',
            message: 'This playlist will be removed from your library.',
            action: 'Delete',
          );
          if (!ok || !c.mounted) return;
          HapticFeedback.mediumImpact();
          if (inDetail) Navigator.of(c).pop();
          store.deletePlaylist(p.id);
        },
      ),
    ],
  );
}

Future<void> _sortSheet(
  BuildContext c,
  _Sort cur,
  ValueChanged<_Sort> onPick,
) async {
  ZenDropdown.showSortMenu<_Sort>(
    context: c,
    title: 'Sort By',
    selected: cur,
    options: const [
      (
        value: _Sort.recent,
        label: 'Recently Added',
        icon: CupertinoIcons.clock,
      ),
      (value: _Sort.title, label: 'Title', icon: CupertinoIcons.textformat_abc),
      (value: _Sort.artist, label: 'Artist', icon: CupertinoIcons.person),
    ],
    onSelected: (s) {
      if (s != cur) {
        HapticFeedback.selectionClick();
        onPick(s);
      }
    },
  );
}

List<Track> _filterTracks(List<Track> src, String query, _Sort sort) {
  final q = query.trim().toLowerCase();
  final list = q.isEmpty
      ? List<Track>.of(src)
      : src
            .where(
              (t) =>
                  t.title.toLowerCase().contains(q) ||
                  t.artist.toLowerCase().contains(q),
            )
            .toList();
  switch (sort) {
    case _Sort.recent:
      break;
    case _Sort.title:
      list.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    case _Sort.artist:
      list.sort(
        (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
      );
  }
  return list;
}

/* ═══════════════════════════════════════════════════════════════════
 *  Page shell: native-feeling large title + back swipe
 * ═══════════════════════════════════════════════════════════════════ */
Widget _page({
  required String title,
  String? previous,
  Widget? trailing,
  bool root = false,
  double revealOffset = 50,
  VoidCallback? onOpenProfile,
  Widget Function(ScrollController)? headerActions,
  required List<Widget> slivers,
}) => _LibraryPageShell(
  title: title,
  previous: previous,
  trailing: trailing,
  root: root,
  revealOffset: revealOffset,
  headerActions: headerActions,
  onOpenProfile: onOpenProfile,
  slivers: slivers,
);

class _LibraryPageShell extends StatefulWidget {
  const _LibraryPageShell({
    required this.title,
    this.previous,
    this.trailing,
    this.root = false,
    this.revealOffset = 50,
    this.headerActions,
    this.onOpenProfile,
    required this.slivers,
  });

  final String title;
  final String? previous;
  final Widget? trailing;
  final bool root;
  final double revealOffset;
  final Widget Function(ScrollController)? headerActions;
  final VoidCallback? onOpenProfile;
  final List<Widget> slivers;

  @override
  State<_LibraryPageShell> createState() => _LibraryPageShellState();
}

class _LibraryPageShellState extends State<_LibraryPageShell> {
  late final ScrollController _sc = ScrollController();

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Builder(
        builder: (context) {
          final top = MediaQuery.paddingOf(context).top;
          return Stack(
            children: [
              CustomScrollView(
                controller: _sc,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const ClampingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: widget.root ? brandedRootHeaderExtent(context) : top + 56)),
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
                  showBack: !widget.root,
                  isDockPage: widget.root,
                  brandedRoot: widget.root,
                  topPadding: widget.root ? brandedRootHeaderTop(context) : null,
                  horizontalMargin: widget.root ? rootPageUnit(context, 17) : 16,
                  scrollController: _sc,
                  revealOffset: widget.revealOffset,
                  onBack: () => Navigator.maybePop(context),
                  showProfile: widget.root,
                  onProfileTap: widget.onOpenProfile,
                  trailing: widget.headerActions?.call(_sc) ?? widget.trailing,
                  trailingWidth: widget.headerActions == null ? null : 79,
                  height: widget.root ? rootPageUnit(context, 34) : (widget.headerActions == null ? 46 : 36),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  LIBRARY (root)
 * ═══════════════════════════════════════════════════════════════════ */
class _Item {
  const _Item({
    required this.title,
    required this.sub,
    required this.cover,
    required this.onTap,
    this.onLong,
  });
  final String title, sub;
  final Widget cover;
  final VoidCallback onTap;
  final VoidCallback? onLong;
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.onOpenProfile, this.onRefresh});

  final VoidCallback? onOpenProfile;
  final Future<void> Function()? onRefresh;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  @override
  void initState() {
    super.initState();
    LibraryStore.instance.ensureLoaded();
  }

  void _open(_Cat c) {
    switch (c) {
      case _Cat.liked:
        _push(context, const _LikedPage());
      case _Cat.albums:
        _push(context, const _AlbumsPage());
      case _Cat.artists:
        _push(context, const _ArtistsPage());
      case _Cat.playlists:
        _push(context, const _PlaylistsPage());
      case _Cat.downloaded:
        _push(context, const _DownloadedPage());
    }
  }

  Future<void> _rootLibraryMenu(BuildContext context) async {
    var importRequested = false;
    await ZenDropdown.show<void>(context: context, title: 'Library', items: [
      ZenDropdownItem(icon: CupertinoIcons.link, title: 'Import Link',
        onTap: () => importRequested = true),
    ]);
    if (importRequested && context.mounted) await _importPlaylist(context);
  }

  List<_Item> _recent(LibraryStore s) {
    final items = <_Item>[
      _Item(
        title: 'Favourite Songs',
        sub: _n(s.likedCount, 'song', 'songs'),
        cover: const _LikedCover(),
        onTap: () => _push(context, const _LikedPage()),
      ),
      for (final p in s.playlists)
        _Item(
          title: p.name,
          sub: _n(p.trackIds.length, 'song', 'songs'),
          cover: _Collage(
            s.playlistTracks(p).take(4).map((t) => t.coverUrl).toList(),
            radius: 0,
          ),
          onTap: () => _push(context, _PlaylistPage(p)),
          onLong: () => _playlistMenu(context, p),
        ),
      for (final a in s.savedAlbums)
        if (!Track.detectIsVideo(a.title, a.title) &&
            a.title.toLowerCase() != 'music video' &&
            a.title.toLowerCase() != 'video' &&
            !CatalogDataSource.allTracks.any(
              (t) =>
                  (t.title.toLowerCase() == a.title.toLowerCase() ||
                      t.album.toLowerCase() == a.title.toLowerCase()) &&
                  (t.isVideo || Track.detectIsVideo(t.title, t.album)),
            ))
          _Item(
            title: a.title,
            sub: a.artist,
            cover: _Cover(a.cover, radius: 0),
            onTap: () => _openAlbum(context, a.title, a.artist, a.cover),
          ),
      for (final art in s.followedArtists)
        _Item(
          title: art.name,
          sub: 'Artist',
          cover: _Avatar(art.cover, 160),
          onTap: () => _openArtist(context, art.name),
        ),
    ];
    return items;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        LibraryStore.instance,
        CatalogDataSource.tracksNotifier,
      ]),
      builder: (context, _) {
        final store = LibraryStore.instance;
        if (!store.isLoaded) {
          return ColoredBox(color: Colors.black, child: Stack(children: [
            const Center(child: CupertinoActivityIndicator(radius: 14, color: _rose)),
            Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
              title: 'Library', brandedRoot: true, showBack: false, isDockPage: true,
              height: rootPageUnit(context, 34), topPadding: brandedRootHeaderTop(context),
              horizontalMargin: rootPageUnit(context, 17), showProfile: true,
              onProfileTap: widget.onOpenProfile,
            )),
            Positioned(top: brandedRootHeaderExtent(context), left: 0, right: 0,
              child: const BrandedPageTitle(title: 'Library')),
          ]));
        }
        final items = _recent(store);
        final margin = rootPageUnit(context, 17);
        final gap = rootPageUnit(context, 10.5);
        final w = (MediaQuery.sizeOf(context).width - margin * 2 - gap) / 2;
        final textScaler = MediaQuery.textScalerOf(context);
        final labels = textScaler.scale(rootPageUnit(context, 13)) * 1.30 +
            textScaler.scale(rootPageUnit(context, 12.5)) * 1.30 + rootPageUnit(context, 8);

        return _page(
          title: 'Library',
          root: true,
          onOpenProfile: widget.onOpenProfile,
          slivers: [
            CupertinoSliverRefreshControl(
              onRefresh: () async {
                HapticFeedback.lightImpact();
                await (widget.onRefresh?.call() ??
                    CatalogDataSource.initialize());
              },
            ),
            SliverToBoxAdapter(child: BrandedPageTitle(title: 'Library',
              actions: Row(mainAxisSize: MainAxisSize.min, children: [
                Tooltip(message: 'New playlist', child: DynamicIslandActionButton(
                  icon: Icons.playlist_add_rounded, size: rootPageUnit(context, 34),
                  iconSize: rootPageUnit(context, 19), onTap: () => _createPlaylist(context))),
                SizedBox(width: rootPageUnit(context, 10)),
                Tooltip(message: 'Library options', child: DynamicIslandActionButton(
                  icon: CupertinoIcons.ellipsis_vertical, size: rootPageUnit(context, 34),
                  iconSize: rootPageUnit(context, 18), onTap: () => _rootLibraryMenu(context))),
              ]))),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: rootPageUnit(context, 3)),
                child: Column(
                  children: [
                    for (final c in const [_Cat.playlists, _Cat.artists, _Cat.albums, _Cat.liked, _Cat.downloaded])
                      _CategoryRow(cat: c, onTap: () => _open(c)),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, rootPageUnit(context, 30), margin, rootPageUnit(context, 12)),
                child: Text(
                  'Recently Added',
                  style: _t(rootPageUnit(context, 19), w: FontWeight.w700, ls: -0.3),
                ),
              ),
            ),
            if (items.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: rootPageUnit(context, 18),
                    crossAxisSpacing: gap,
                    mainAxisExtent: w + labels,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => _Tile(item: items[i], index: i, rootGrid: true),
                    childCount: items.length,
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
                  child: Text(
                    'Playlists, albums, and artists you add to your library will appear here.',
                    style: _t(14, c: _sub),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.cat, required this.onTap});
  final _Cat cat;
  final VoidCallback onTap;

  IconData get _symbol => switch (cat) {
    _Cat.playlists => Icons.queue_music_rounded,
    _Cat.artists => Icons.mic_external_on_rounded,
    _Cat.albums => Icons.library_music_outlined,
    _Cat.liked => CupertinoIcons.star_fill,
    _Cat.downloaded => CupertinoIcons.arrow_down_circle,
  };

  @override
  Widget build(BuildContext context) {
    final u = rootPageUnit(context, 1);
    final rowHeight = math.max(35 * u,
      MediaQuery.textScalerOf(context).scale(15 * u) * 1.3 + 12 * u);
    return Semantics(button: true, child: PressableScale(scale: .985, onTap: onTap,
      child: Container(color: Colors.transparent,
        padding: EdgeInsets.symmetric(horizontal: 17 * u),
        child: Row(children: [
          SizedBox(width: 26 * u, child: Icon(_symbol, color: Colors.white, size: 21 * u)),
          SizedBox(width: 12 * u),
          Expanded(child: Container(height: rowHeight, alignment: Alignment.centerLeft,
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _hair, width: .5))),
            child: Text(cat.label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: _t(15 * u, w: FontWeight.w400)))),
        ]))));
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.index, this.rootGrid = false});
  final _Item item;
  final int index;
  final bool rootGrid;

  @override
  Widget build(BuildContext context) {
    final u = rootPageUnit(context, 1);
    final tile = PressableScale(onTap: item.onTap,
      child: GestureDetector(behavior: HitTestBehavior.translucent,
        onLongPress: item.onLong,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min, children: [
            AspectRatio(aspectRatio: 1, child: _Frame(radius: rootGrid ? 6 * u : 6, child: item.cover)),
            SizedBox(height: rootGrid ? 6 * u : 8),
            Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: _t(rootGrid ? 13 * u : 13, w: rootGrid ? FontWeight.w400 : FontWeight.w500)),
            Text(item.sub, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: _t(rootGrid ? 12.5 * u : 12, c: _sub)),
          ])));
    return rootGrid ? tile : _SpringAppear(index: index, child: tile);
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.97,
    onTap: onTap,
    child: Container(
      height: 44,
      decoration: BoxDecoration(
        color: _fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _hair, width: 0.5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 17, color: _rose),
          const SizedBox(width: 8),
          Text(
            label,
            style: _t(14, w: FontWeight.w600, c: accent ? _rose : Colors.white),
          ),
        ],
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  PLAYLISTS
 * ═══════════════════════════════════════════════════════════════════ */
class _PlaylistsPage extends StatelessWidget {
  const _PlaylistsPage();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LibraryStore.instance,
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final lists = s.playlists.toList();
      return _page(
        title: 'Playlists',
        previous: 'Library',
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
              child: Row(
                children: [
                  Expanded(
                    child: _ActionPill(
                      icon: Icons.add_rounded,
                      label: 'New Playlist',
                      accent: true,
                      onTap: () => _createPlaylist(ctx),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionPill(
                      icon: CupertinoIcons.link,
                      label: 'Import Link',
                      onTap: () => _importPlaylist(ctx),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (lists.isEmpty)
            SliverToBoxAdapter(
              child: _Empty(
                icon: Icons.queue_music_rounded,
                title: 'No Playlists Yet',
                message:
                    'Create playlists for workouts, road trips, or favorite vibes.',
                action: PressableScale(
                  scale: 0.95,
                  onTap: () => _createPlaylist(ctx),
                  child: Container(
                    margin: const EdgeInsets.only(top: 6),
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    decoration: BoxDecoration(
                      color: _rose,
                      borderRadius: BorderRadius.circular(21),
                      boxShadow: [
                        BoxShadow(
                          color: _rose.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.add_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Create Playlist',
                          style: _t(14, w: FontWeight.w700, c: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid(
                gridDelegate: _gridDelegate(ctx),
                delegate: SliverChildBuilderDelegate((c, i) {
                  final p = lists[i];
                  return _Tile(
                    index: i,
                    item: _Item(
                      title: p.name,
                      sub: _n(p.trackIds.length, 'song', 'songs'),
                      cover: _Collage(
                        s
                            .playlistTracks(p)
                            .take(4)
                            .map((t) => t.coverUrl)
                            .toList(),
                        radius: 0,
                      ),
                      onTap: () => _push(c, _PlaylistPage(p)),
                      onLong: () => _playlistMenu(c, p),
                    ),
                  );
                }, childCount: lists.length),
              ),
            ),
        ],
      );
    },
  );
}

class _PlaylistPage extends StatelessWidget {
  const _PlaylistPage(this.initial);
  final UserPlaylist initial;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final p = s.playlistById(initial.id);
      if (p == null) return const ColoredBox(color: Colors.black);
      final tracks = s.playlistTracks(p);

      return _page(
        title: p.name,
        previous: 'Playlists',
        trailing: _CircleBtn(
          Icons.more_vert_rounded,
          () => _playlistMenu(ctx, p, inDetail: true),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(
                children: [
                  Center(
                    child: SizedBox(
                      width: 220,
                      height: 220,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 24,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: _Frame(
                          radius: 12,
                          child: _Collage(
                            tracks.take(4).map((t) => t.coverUrl).toList(),
                            radius: 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _n(tracks.length, 'song', 'songs'),
                    style: _t(14, c: _sub),
                  ),
                  const SizedBox(height: 16),
                  if (tracks.isNotEmpty) ...[
                    _PlayShuffle(
                      onPlay: () => _play(ctx, tracks, 0),
                      onShuffle: () => _shuffle(ctx, tracks),
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: PressableScale(
                      scale: 0.98,
                      onTap: () => _push(ctx, _AddSongsPage(p), modal: true),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _fill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _hair),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: _rose.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.search_rounded,
                                color: _rose,
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Search Songs',
                                style: _t(
                                  13,
                                  w: FontWeight.w600,
                                  c: Colors.white,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PressableScale(
                      scale: 0.98,
                      onTap: () => _importPlaylist(ctx, targetPlaylist: p),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _fill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _hair),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: _rose.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.link,
                                color: _rose,
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Add from Link',
                                style: _t(13, w: FontWeight.w600, c: _rose),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (tracks.isEmpty)
            SliverToBoxAdapter(
              child: _Empty(
                icon: Icons.music_note_rounded,
                title: 'Empty Playlist',
                message:
                    'Search songs online or pick from your library to add to this playlist.',
                action: PressableScale(
                  scale: 0.95,
                  onTap: () => _push(ctx, _AddSongsPage(p), modal: true),
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    decoration: BoxDecoration(
                      color: _rose,
                      borderRadius: BorderRadius.circular(21),
                      boxShadow: [
                        BoxShadow(
                          color: _rose.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.search_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Search & Add Songs',
                          style: _t(14, w: FontWeight.w700, c: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((c, i) {
                final t = tracks[i];
                return Dismissible(
                  key: ValueKey('pl-${p.id}-${t.id}'),
                  direction: DismissDirection.horizontal,
                  background: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 20),
                    color: const Color(0xFF007AFF),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.text_badge_plus,
                          color: Colors.white,
                          size: 22,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Play Next',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  secondaryBackground: Container(
                    color: const Color(0xFFFF3B30),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'Remove',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(
                          Icons.remove_circle_outline_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                  confirmDismiss: (direction) async {
                    if (direction == DismissDirection.startToEnd) {
                      final player = Provider.of<PlayerState>(c, listen: false);
                      player.enqueuePlayNextSequential(t);
                      return false;
                    }
                    return true;
                  },
                  onDismissed: (_) {
                    HapticFeedback.mediumImpact();
                    s.removeFromPlaylist(p.id, t);
                  },
                  child: _SongRow(
                    track: t,
                    onTap: () => _play(c, tracks, i),
                    onLong: () => _trackActions(c, t),
                    trailing: _MoreBtn(() => _trackActions(c, t)),
                  ),
                );
              }, childCount: tracks.length),
            ),
        ],
      );
    },
  );
}

class _AddPill extends StatelessWidget {
  const _AddPill({required this.added, required this.onTap});
  final bool added;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Bump(
    trigger: added,
    child: PressableScale(
      scale: 0.9,
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: added ? _rose : _fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: added ? _rose : _hair),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              added ? Icons.check_rounded : Icons.add_rounded,
              size: 16,
              color: Colors.white,
            ),
            const SizedBox(width: 4),
            Text(
              added ? 'Added' : 'Add',
              style: _t(13, w: FontWeight.w600, c: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Multi-add picker (modal) with live YouTube Music online search.
class _AddSongsPage extends StatefulWidget {
  const _AddSongsPage(this.initial);
  final UserPlaylist initial;

  @override
  State<_AddSongsPage> createState() => _AddSongsPageState();
}

class _AddSongsPageState extends State<_AddSongsPage> {
  final _q = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  List<Track> _onlineResults = [];

  @override
  void initState() {
    super.initState();
    LibraryStore.instance.ensureLoaded();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    final query = text.trim();
    if (query.isEmpty) {
      _debounce?.cancel();
      setState(() {
        _searching = false;
        _onlineResults = [];
      });
      return;
    }

    final isLink = _looksLikeLink(query);

    if (isLink) {
      _debounce?.cancel();
      setState(() {
        _searching = false;
        _onlineResults = [];
      });
      return;
    }

    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 320),
      () => _searchOnline(query),
    );
  }

  Future<void> _searchOnline(String query) async {
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
    });

    try {
      final results = await InnerTubeService.instance.search(query);
      if (!mounted || _q.text.trim() != query) return;

      final store = LibraryStore.instance;
      for (final t in results) {
        store.registerTrack(t);
      }

      setState(() {
        _onlineResults = results;
        _searching = false;
      });
    } catch (_) {
      if (mounted && _q.text.trim() == query) {
        setState(() => _searching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final p = s.playlistById(widget.initial.id);
      if (p == null) return const ColoredBox(color: Colors.black);
      final inPlaylist = s.playlistTracks(p).map((t) => t.id).toSet();
      final q = _q.text.trim();
      final isQueryEmpty = q.isEmpty;

      Widget sectionHeader(String title, [Widget? trailing]) =>
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: _t(17, w: FontWeight.w700, ls: -0.2),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          );

      Widget songRow(Track t) {
        final on = inPlaylist.contains(t.id);
        void toggle() {
          HapticFeedback.selectionClick();
          if (on) {
            s.removeFromPlaylist(p.id, t);
          } else {
            s.addToPlaylist(p.id, t);
          }
        }

        return _SongRow(
          track: t,
          onTap: toggle,
          onLong: toggle,
          trailing: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _AddPill(added: on, onTap: toggle),
          ),
        );
      }

      final isLink = _looksLikeLink(q);

      final slivers = <Widget>[
        SliverToBoxAdapter(
          child: _Search(
            controller: _q,
            hint: 'Search songs online (song, artist)…',
            onChanged: _onSearchChanged,
          ),
        ),
        if (isLink)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: PressableScale(
                scale: 0.98,
                onTap: () async {
                  HapticFeedback.mediumImpact();
                  await _importPlaylist(ctx, targetPlaylist: p);
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _rose.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _rose.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: _rose,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          CupertinoIcons.link,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import all songs from link',
                              style: _t(
                                14,
                                w: FontWeight.w700,
                                c: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'YouTube Music, Spotify, Apple Music, or JioSaavn',
                              style: _t(11, c: _sub),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        CupertinoIcons.chevron_right,
                        color: _rose,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ];

      if (isQueryEmpty) {
        final liked = s.likedTracks;

        if (liked.isNotEmpty) {
          slivers.add(sectionHeader('From Favourite Songs'));
          slivers.add(
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => songRow(liked[i]),
                childCount: liked.length,
              ),
            ),
          );
        } else {
          slivers.add(
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 36),
                child: Text(
                  'Search online or through your library to add songs.',
                  style: TextStyle(color: _sub, fontSize: 14),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
      } else {
        final seenIds = <String>{};
        final combined = <Track>[];
        for (final t in _onlineResults) {
          if (seenIds.add(t.id)) combined.add(t);
        }
        final localMatches = _filterTracks(s.allLibraryTracks, q, _Sort.recent);
        for (final t in localMatches) {
          if (seenIds.add(t.id)) combined.add(t);
        }

        if (_searching && combined.isEmpty) {
          slivers.add(
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: CupertinoActivityIndicator(radius: 14, color: _rose),
                ),
              ),
            ),
          );
        } else if (!_searching && combined.isEmpty) {
          slivers.add(
            SliverToBoxAdapter(
              child: _Empty(
                icon: Icons.search_off_rounded,
                title: 'No Songs Found',
                message: 'No songs matched “$q”. Try another search.',
              ),
            ),
          );
        } else {
          slivers.add(
            sectionHeader(
              'Results (${combined.length})',
              _searching
                  ? const CupertinoActivityIndicator(radius: 8, color: _rose)
                  : null,
            ),
          );
          slivers.add(
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => songRow(combined[i]),
                childCount: combined.length,
              ),
            ),
          );
        }
      }

      return _page(
        title: 'Add Songs',
        trailing: _TextBtn('Done', onTap: () => Navigator.of(ctx).pop()),
        slivers: slivers,
      );
    },
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  ARTISTS (follow / unfollow)
 * ═══════════════════════════════════════════════════════════════════ */
class _ArtistsPage extends StatefulWidget {
  const _ArtistsPage();

  @override
  State<_ArtistsPage> createState() => _ArtistsPageState();
}

class _ArtistsPageState extends State<_ArtistsPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final q = _q.text.trim().toLowerCase();
      bool match(String n) => q.isEmpty || n.toLowerCase().contains(q);

      final followed = s.followedArtists.where((a) => match(a.name)).toList();

      return _page(
        title: 'Artists',
        previous: 'Library',
        slivers: [
          SliverToBoxAdapter(
            child: _Search(
              controller: _q,
              hint: 'Find in Artists',
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (followed.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  s.followedArtists.isEmpty
                      ? 'You aren’t following anyone yet. Follow artists and they’ll show up here.'
                      : 'No followed artist matches “${_q.text.trim()}”.',
                  style: _t(14, c: _sub),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => _ArtistRow(
                  name: followed[i].name,
                  cover: followed[i].cover,
                  sub: 'Following',
                ),
                childCount: followed.length,
              ),
            ),
        ],
      );
    },
  );
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({
    required this.name,
    required this.cover,
    required this.sub,
  });
  final String name, cover, sub;

  @override
  Widget build(BuildContext context) => _ListRow(
    leading: _Avatar(cover, 56),
    title: name,
    subtitle: sub,
    thumb: 56,
    trailing: _FollowPill(name: name, cover: cover),
    onTap: () => _openArtist(context, name),
  );
}

class _FollowPill extends StatelessWidget {
  const _FollowPill({required this.name, required this.cover});
  final String name, cover;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LibraryStore.instance,
    builder: (context, _) {
      final on = LibraryStore.instance.isFollowing(name);
      return _Bump(
        trigger: on,
        child: PressableScale(
          scale: 0.92,
          onTap: () {
            HapticFeedback.mediumImpact();
            LibraryStore.instance.toggleFollow(name, cover);
          },
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? _fill : _rose.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  on ? Icons.check_rounded : Icons.add_rounded,
                  size: 16,
                  color: on ? Colors.white : _rose,
                ),
                const SizedBox(width: 4),
                Text(
                  on ? 'Following' : 'Follow',
                  style: _t(
                    13,
                    w: FontWeight.w600,
                    c: on ? Colors.white : _rose,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  ALBUMS (save / remove)
 * ═══════════════════════════════════════════════════════════════════ */
class _AlbumsPage extends StatefulWidget {
  const _AlbumsPage();

  @override
  State<_AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends State<_AlbumsPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final q = _q.text.trim().toLowerCase();
      bool match(String a, String b) =>
          q.isEmpty ||
          a.toLowerCase().contains(q) ||
          b.toLowerCase().contains(q);

      final saved = s.savedAlbums
          .where((a) => match(a.title, a.artist))
          .toList();

      return _page(
        title: 'Albums',
        previous: 'Library',
        slivers: [
          SliverToBoxAdapter(
            child: _Search(
              controller: _q,
              hint: 'Find in Albums',
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (saved.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  s.savedAlbums.isEmpty
                      ? 'No saved albums yet. Save albums to your library to see them here.'
                      : 'No saved album matches “${_q.text.trim()}”.',
                  style: _t(14, c: _sub),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid(
                gridDelegate: _gridDelegate(ctx),
                delegate: SliverChildBuilderDelegate(
                  (c, i) => _AlbumCard(
                    title: saved[i].title,
                    artist: saved[i].artist,
                    cover: saved[i].cover,
                    index: i,
                  ),
                  childCount: saved.length,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.title,
    required this.artist,
    required this.cover,
    this.index = 0,
  });
  final String title, artist, cover;
  final int index;

  @override
  Widget build(BuildContext context) => _SpringAppear(
    index: index,
    child: PressableScale(
      onTap: () => _openAlbum(context, title, artist, cover),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: _Frame(child: _Cover(cover, radius: 0)),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _t(13, w: FontWeight.w500),
          ),
          Text(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _t(12, c: _sub),
          ),
        ],
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  SONGS + LIKED
 * ═══════════════════════════════════════════════════════════════════ */
List<Widget> _songSlivers(
  BuildContext c,
  List<Track> songs, {
  required _Sort sort,
  required VoidCallback onSort,
  required Widget empty,
  void Function(Track track)? onRemoveTrack,
  String removeLabel = 'Remove',
  bool showControls = true,
  bool compact = false,
}) {
  if (songs.isEmpty) return [SliverToBoxAdapter(child: empty)];
  return [
    if (showControls) SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
        child: Column(
          children: [
            _PlayShuffle(
              onPlay: () => _play(c, songs, 0),
              onShuffle: () => _shuffle(c, songs),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: PressableScale(
                onTap: onSort,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        sort.label,
                        style: _t(15, w: FontWeight.w600, c: _rose),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.unfold_more_rounded,
                        size: 18,
                        color: _rose,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    SliverList(
      delegate: SliverChildBuilderDelegate(
        (ctx, i) {
          final t = songs[i];
          final canDelete = onRemoveTrack != null;
          return Dismissible(
            key: ValueKey('song_${t.id}'),
            direction: canDelete
                ? DismissDirection.horizontal
                : DismissDirection.startToEnd,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 20),
              color: const Color(0xFF007AFF),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.text_badge_plus,
                    color: Colors.white,
                    size: 22,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Play Next',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            secondaryBackground: canDelete
                ? Container(
                    color: const Color(0xFFFF3B30),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          removeLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          CupertinoIcons.trash,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ),
                  )
                : null,
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                final player = Provider.of<PlayerState>(ctx, listen: false);
                player.enqueuePlayNextSequential(t);
                return false;
              }
              return true;
            },
            onDismissed: (_) {
              if (onRemoveTrack != null) {
                HapticFeedback.mediumImpact();
                onRemoveTrack(t);
              }
            },
            child: _SongRow(
              track: t,
              compact: compact,
              onTap: () => _play(ctx, songs, i),
              onLong: () => _trackActions(ctx, t),
              trailing: _MoreBtn(() => _trackActions(ctx, t)),
            ),
          );
        },
        childCount: songs.length,
        addAutomaticKeepAlives: false,
      ),
    ),
  ];
}

class _MediaTabSwitch extends StatelessWidget {
  const _MediaTabSwitch({
    required this.selectedIndex,
    required this.onChanged,
    this.songsCount,
    this.videosCount,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final int? songsCount;
  final int? videosCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 10),
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          Expanded(
            child: _TabButton(
              title: songsCount != null ? 'Songs ($songsCount)' : 'Songs',
              selected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabButton(
              title: videosCount != null ? 'Videos ($videosCount)' : 'Videos',
              selected: selectedIndex == 1,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: TextStyle(
            color: selected ? Colors.white : _sub,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ),
    );
  }
}

class _LikedPage extends StatefulWidget {
  const _LikedPage();

  @override
  State<_LikedPage> createState() => _LikedPageState();
}

class _LikedPageState extends State<_LikedPage> {
  final _sc = ScrollController();
  final _q = TextEditingController();
  _Sort _sort = _Sort.recent;
  int _tabIndex = 0;
  bool _searching = false;
  @override
  void dispose() {
    _sc.dispose();
    _q.dispose();
    super.dispose();
  }

  void _share(List<Track> tracks, String title) {
    SharePlus.instance.share(ShareParams(text: [title,
      for (final t in tracks) '${t.title} — ${t.artist}',
    ].join('\n')));
  }
  void _download(List<Track> tracks) {
    if (tracks.isEmpty) return;
    final dl = DownloadService.instance;
    final missing = tracks.where((t) => !dl.isDownloaded(t.id) && !dl.isDownloading(t.id)).toList();
    if (missing.isEmpty) return;
    HapticFeedback.lightImpact();
    dl.downloadBulk(missing).then((count) {
      IslandNotifier.instance.show(IslandNotification(
        id: 'fav_download_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Downloads', body: '$count tracks saved offline'));
    });
  }
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([LibraryStore.instance, CatalogDataSource.tracksNotifier]),
    builder: (ctx, _) {
      final liked = LibraryStore.instance.likedTracks;
      final audio = liked.where((t) => !t.isVideo && !Track.detectIsVideo(t.title, t.album)).toList();
      final videos = liked.where((t) => t.isVideo || Track.detectIsVideo(t.title, t.album))
          .map((t) => t.copyWith(isVideo: true)).toList();
      final tab = videos.isEmpty ? 0 : _tabIndex;
      final current = tab == 0 ? audio : videos;
      final title = tab == 0 ? 'Favourite Songs' : 'Favourite Videos';
      final tracks = _filterTracks(current, _q.text, _sort);
      final name = Provider.of<AuthState?>(ctx)?.user?.effectiveName ?? '';
      final top = MediaQuery.paddingOf(ctx).top;
      final coverSize = releaseUnit(ctx, 244);
      final artTop = math.max(
        top + releaseUnit(ctx, 66),
        releaseUnit(ctx, 106),
      );
      final heroH = artTop + coverSize + releaseUnit(ctx, 22);
      final heroSpace = artTop + coverSize + releaseUnit(ctx, 18);
      const favHalo = Color(0xFFE11D48);
      final duration = current.fold<int>(
        0,
        (sum, t) => sum + math.max(0, t.durationSeconds).toInt(),
      );
      final completeDuration =
          current.isNotEmpty && current.every((t) => t.durationSeconds > 0);
      final dl = DownloadService.instance;
      final summary = [
        _n(
          current.length,
          tab == 0 ? 'song' : 'video',
          tab == 0 ? 'songs' : 'videos',
        ),
        if (completeDuration) '${(duration / 60).round()} minutes',
      ].join(', ');
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: Colors.black),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: heroH,
                child: IgnorePointer(
                  child: ClipRect(
                    child: ReleaseScrollArt(
                      scroll: _sc,
                      distance: heroH,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(top: artTop),
                          child: SizedBox(
                            width: coverSize,
                            height: coverSize,
                            child: ReleaseArtworkHalo(
                              color: favHalo,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  releaseUnit(ctx, 11),
                                ),
                                child: const _LikedCover(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              CustomScrollView(
                controller: _sc,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const ClampingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: releaseUnit(ctx, 17),
                      ),
                      child: Column(
                        children: [
                          SizedBox(height: heroSpace),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: releaseUnit(ctx, 19),
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.35,
                              height: 1.23,
                            ),
                          ),
                          if (name.isNotEmpty) ...[
                            SizedBox(height: releaseUnit(ctx, 3)),
                            Text(
                              name,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontSize: releaseUnit(ctx, 16),
                                height: 1.25,
                                fontWeight: FontWeight.w400,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ],
                          SizedBox(height: releaseUnit(ctx, 3)),
                          Text(
                            summary,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: releaseUnit(ctx, 10.5),
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.6),
                            ),
                          ),
                          SizedBox(height: releaseUnit(ctx, 12)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _FavouriteCircle(
                                icon: CupertinoIcons.shuffle,
                                onTap: tracks.isEmpty
                                    ? null
                                    : () => _shuffle(ctx, tracks),
                              ),
                              SizedBox(width: releaseUnit(ctx, 10.5)),
                              Selector<PlayerState, bool>(
                                selector: (_, p) =>
                                    p.isPlaying &&
                                    tracks.any(
                                      (t) => t.id == p.currentTrack?.id,
                                    ),
                                builder: (_, playing, _) => PressableScale(
                                  onTap: () {
                                    if (tracks.isEmpty) return;
                                    if (playing) {
                                      ctx.read<PlayerState>().pause();
                                    } else {
                                      _play(ctx, tracks, 0);
                                    }
                                  },
                                  child: Opacity(
                                    opacity: tracks.isEmpty ? .4 : 1,
                                    child: AppleGlass(
                                      borderRadius: BorderRadius.circular(
                                        releaseUnit(ctx, 21),
                                      ),
                                      shadow: false,
                                      overrideBaseColor: 'white',
                                      child: Container(
                                        width: releaseUnit(ctx, 136),
                                        height: releaseUnit(ctx, 41),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: .9,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            releaseUnit(ctx, 21),
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              playing
                                                  ? CupertinoIcons.pause_fill
                                                  : CupertinoIcons.play_fill,
                                              size: releaseUnit(ctx, 14),
                                              color: Colors.black,
                                            ),
                                            const SizedBox(width: 7),
                                            Text(
                                              playing ? 'Pause' : 'Play',
                                              style: TextStyle(
                                                color: Colors.black,
                                                fontSize: releaseUnit(ctx, 14),
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(width: releaseUnit(ctx, 10.5)),
                              ListenableBuilder(
                                listenable: dl,
                                builder: (_, _) {
                                  final allDownloaded =
                                      current.isNotEmpty &&
                                      current.every((t) => dl.isDownloaded(t.id));
                                  final downloading = current.any(
                                    (t) => dl.isDownloading(t.id),
                                  );
                                  return _FavouriteCircle(
                                    icon: allDownloaded
                                        ? CupertinoIcons
                                              .checkmark_alt_circle_fill
                                        : CupertinoIcons.arrow_down,
                                    busy: downloading,
                                    onTap:
                                        current.isEmpty ||
                                            allDownloaded ||
                                            downloading
                                        ? null
                                        : () => _download(current),
                                  );
                                },
                              ),
                            ],
                          ),
                          SizedBox(height: releaseUnit(ctx, 14)),
                        ],
                      ),
                    ),
                  ),
                  if (videos.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _MediaTabSwitch(
                        selectedIndex: tab,
                        onChanged: (i) => setState(() {
                          _tabIndex = i;
                          _q.clear();
                        }),
                        songsCount: audio.length,
                        videosCount: videos.length,
                      ),
                    ),
                  if (_searching)
                    SliverToBoxAdapter(
                      child: _Search(
                        controller: _q,
                        hint: 'Find in $title',
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ..._songSlivers(
                    ctx,
                    tracks,
                    sort: _sort,
                    showControls: false,
                    compact: true,
                    onSort: () => _sortSheet(
                      ctx,
                      _sort,
                      (v) => setState(() => _sort = v),
                    ),
                    onRemoveTrack: (t) => LibraryStore.instance.toggleLove(t),
                    removeLabel: 'Unlike',
                    empty: _Empty(
                      icon: CupertinoIcons.star,
                      title: current.isEmpty ? 'No $title Yet' : 'No Results',
                      message: current.isEmpty
                          ? 'Add music to your favourites to find it here.'
                          : 'Try another search.',
                    ),
                  ),
                  if (current.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          releaseUnit(ctx, 20),
                          releaseUnit(ctx, 16),
                          releaseUnit(ctx, 20),
                          8,
                        ),
                        child: Text(
                          summary,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            color: Colors.white60,
                            fontSize: releaseUnit(ctx, 12.5),
                            fontWeight: FontWeight.w400,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 180 + MediaQuery.paddingOf(ctx).bottom,
                    ),
                  ),
                ],
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DynamicIslandHeader(
                  title: title,
                  showBack: true,
                  scrollController: _sc,
                  revealOffset: heroSpace - 44,
                  height: releaseUnit(ctx, 32),
                  horizontalMargin: releaseUnit(ctx, 8.5),
                  topPadding: math.max(top + 4, releaseUnit(ctx, 51)),
                  backIcon: Icons.arrow_back_rounded,
                  backIconSize: releaseUnit(ctx, 17),
                  scrollBackdropTint: Colors.black,
                  showProfile: false,
                  onBack: () => Navigator.maybePop(ctx),
                  trailingWidth: releaseUnit(ctx, 74),
                  trailing: MediaHeaderActions(
                    scroll: _sc,
                    revealOffset: heroSpace - 44,
                    diameter: releaseUnit(ctx, 32),
                    gap: releaseUnit(ctx, 10),
                    glyphSize: releaseUnit(ctx, 17),
                    verticalMenu: true,
                    onShare: () => _share(current, title),
                    onMore: () => ZenDropdown.show<void>(
                      context: ctx,
                      title: title,
                      subtitle: summary,
                      items: [
                        if (current.isNotEmpty)
                          ZenDropdownItem(
                            title: 'Share',
                            icon: CupertinoIcons.share,
                            onTap: () => _share(current, title),
                          ),
                        ZenDropdownItem(
                          title: 'Sort By',
                          icon: Icons.unfold_more_rounded,
                          onTap: () => _sortSheet(
                            ctx,
                            _sort,
                            (v) => setState(() => _sort = v),
                          ),
                        ),
                        ZenDropdownItem(
                          title: _searching ? 'Hide Search' : 'Find in $title',
                          icon: CupertinoIcons.search,
                          onTap: () => setState(() {
                            _searching = !_searching;
                            if (!_searching) _q.clear();
                          }),
                        ),
                        if (current.isNotEmpty &&
                            current.any((t) => !dl.isDownloaded(t.id)))
                          ZenDropdownItem(
                            title: 'Download',
                            icon: CupertinoIcons.arrow_down_circle,
                            enabled: current.any(
                              (t) =>
                                  !dl.isDownloaded(t.id) &&
                                  !dl.isDownloading(t.id),
                            ),
                            onTap: () => _download(current),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _FavouriteCircle extends StatelessWidget {
  const _FavouriteCircle({required this.icon, this.onTap, this.busy = false});
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final d = releaseUnit(context, 41);
    return Opacity(
      opacity: onTap == null && !busy ? .45 : 1,
      child: SizedBox.square(
        dimension: math.max(44.0, d),
        child: Center(
          child: AppleGlass(
            borderRadius: BorderRadius.circular(d / 2),
            shadow: false,
            tint: const Color(0x55FFFFFF),
            interactive: onTap != null,
            onTap: onTap,
            child: SizedBox.square(
              dimension: d,
              child: Center(
                child: busy
                    ? const CupertinoActivityIndicator(radius: 8)
                    : Icon(
                        icon,
                        size: releaseUnit(context, 17),
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadedPage extends StatefulWidget {
  const _DownloadedPage();

  @override
  State<_DownloadedPage> createState() => _DownloadedPageState();
}

class _DownloadedPageState extends State<_DownloadedPage> {
  final _q = TextEditingController();
  _Sort _sort = _Sort.recent;
  int _tabIndex = 0; // 0 = Songs (left), 1 = Videos (right)

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _showDownloadedOptions(BuildContext ctx) {
    HapticFeedback.selectionClick();
    final dl = DownloadService.instance;
    ZenDropdown.show<void>(
      context: ctx,
      title: 'Downloaded Music',
      subtitle: '${dl.downloadedCount} songs · ${dl.formattedTotalSize} total',
      items: [
        if (dl.downloadedCount > 0)
          ZenDropdownItem(
            title: 'Delete All Downloads',
            subtitle: 'Free up ${dl.formattedTotalSize} of storage',
            icon: CupertinoIcons.trash,
            isDestructive: true,
            onTap: () async {
              final ok = await _confirm(
                ctx,
                title: 'Delete All Downloads?',
                message:
                    'This will remove all ${dl.downloadedCount} downloaded songs from offline storage.',
                action: 'Delete All',
              );
              if (ok) {
                await dl.deleteAllDownloads();
                HapticFeedback.mediumImpact();
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'delete_all_dl_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'All Downloads Removed',
                    body: 'Storage freed up',
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: Colors.white70,
                      size: 18,
                    ),
                  ),
                );
              }
            },
          ),
      ],
    );
  }

  List<DownloadedSong> _filterAndSort(
    List<DownloadedSong> items,
    String query,
    _Sort sort,
  ) {
    var list = items;
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where(
            (s) =>
                s.title.toLowerCase().contains(q) ||
                s.artist.toLowerCase().contains(q) ||
                s.album.toLowerCase().contains(q),
          )
          .toList();
    }
    switch (sort) {
      case _Sort.recent:
        list.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
      case _Sort.title:
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case _Sort.artist:
        list.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
        );
    }
    return list;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: DownloadService.instance,
    builder: (ctx, _) {
      final dl = DownloadService.instance;
      final allDl = dl.downloadedSongs;
      final audioDl = allDl
          .where(
            (s) =>
                !s.isVideo &&
                s.videoPath == null &&
                !s.toTrack().isVideo &&
                !Track.detectIsVideo(s.title, s.album),
          )
          .toList();
      final videoDl = allDl
          .where(
            (s) =>
                s.isVideo ||
                s.videoPath != null ||
                s.toTrack().isVideo ||
                Track.detectIsVideo(s.title, s.album),
          )
          .toList();

      final currentDl = _tabIndex == 0 ? audioDl : videoDl;
      final empty = currentDl.isEmpty;
      final downloadedSongs = _filterAndSort(currentDl, _q.text, _sort);
      final tracks = downloadedSongs
          .map(
            (s) => s.toTrack().copyWith(isVideo: _tabIndex == 1 ? true : null),
          )
          .toList();

      return _page(
        title: 'Downloaded',
        previous: 'Library',
        trailing: _CircleBtn(
          Icons.more_vert_rounded,
          () => _showDownloadedOptions(ctx),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: _MediaTabSwitch(
              selectedIndex: _tabIndex,
              onChanged: (idx) => setState(() => _tabIndex = idx),
              songsCount: audioDl.length,
              videosCount: videoDl.length,
            ),
          ),
          if (!empty)
            SliverToBoxAdapter(
              child: _Search(
                controller: _q,
                hint: _tabIndex == 0
                    ? 'Find in Downloads'
                    : 'Find in Downloaded Videos',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ..._downloadedSongSlivers(
            ctx,
            downloadedSongs,
            tracks,
            sort: _sort,
            onSort: () =>
                _sortSheet(ctx, _sort, (v) => setState(() => _sort = v)),
            empty: _Empty(
              icon: empty
                  ? (_tabIndex == 0
                        ? CupertinoIcons.arrow_down_circle
                        : CupertinoIcons.play_rectangle)
                  : Icons.search_off_rounded,
              title: empty
                  ? (_tabIndex == 0
                        ? 'No Downloaded Songs'
                        : 'No Downloaded Videos')
                  : 'No Results',
              message: empty
                  ? (_tabIndex == 0
                        ? 'Tap the three dots on any song, album, or playlist and choose “Download” for 100% offline playback.'
                        : 'Download official music videos for offline playback.')
                  : 'Nothing in Downloaded ${_tabIndex == 0 ? "Songs" : "Videos"} matches “${_q.text.trim()}”.',
            ),
          ),
        ],
      );
    },
  );
}

List<Widget> _downloadedSongSlivers(
  BuildContext c,
  List<DownloadedSong> downloadedSongs,
  List<Track> songs, {
  required _Sort sort,
  required VoidCallback onSort,
  required Widget empty,
}) {
  if (downloadedSongs.isEmpty) return [SliverToBoxAdapter(child: empty)];
  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
        child: Column(
          children: [
            _PlayShuffle(
              onPlay: () => _play(c, songs, 0),
              onShuffle: () => _shuffle(c, songs),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: PressableScale(
                onTap: onSort,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        sort.label,
                        style: _t(15, w: FontWeight.w600, c: _rose),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.unfold_more_rounded,
                        size: 18,
                        color: _rose,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    SliverList(
      delegate: SliverChildBuilderDelegate(
        (ctx, i) {
          final s = downloadedSongs[i];
          final t = songs[i];
          return Dismissible(
            key: ValueKey('dl_${s.id}'),
            direction: DismissDirection.horizontal,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 20),
              color: const Color(0xFF007AFF),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.text_badge_plus,
                    color: Colors.white,
                    size: 22,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Play Next',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            secondaryBackground: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              color: const Color(0xFFFF3B30),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'Delete',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(CupertinoIcons.trash, color: Colors.white, size: 20),
                ],
              ),
            ),
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                final player = Provider.of<PlayerState>(ctx, listen: false);
                player.enqueuePlayNextSequential(t);
                return false; // Keep in downloaded list
              }
              return true;
            },
            onDismissed: (direction) async {
              if (direction == DismissDirection.endToStart) {
                HapticFeedback.mediumImpact();
                await DownloadService.instance.deleteDownload(s.id);
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'dismiss_dl_${s.id}',
                    title: 'Removed from Downloads',
                    body: t.title,
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: Colors.white70,
                      size: 18,
                    ),
                  ),
                );
              }
            },
            child: _DownloadedSongRow(
              downloadedSong: s,
              track: t,
              onTap: () => _play(ctx, songs, i),
              onLong: () => _trackActions(ctx, t),
              trailing: _MoreBtn(() => _trackActions(ctx, t)),
            ),
          );
        },
        childCount: downloadedSongs.length,
        addAutomaticKeepAlives: false,
      ),
    ),
  ];
}

class _DownloadedSongRow extends StatelessWidget {
  const _DownloadedSongRow({
    required this.downloadedSong,
    required this.track,
    required this.onTap,
    required this.onLong,
    required this.trailing,
  });

  final DownloadedSong downloadedSong;
  final Track track;
  final VoidCallback onTap, onLong;
  final Widget trailing;

  @override
  Widget build(
    BuildContext context,
  ) => Selector<PlayerState, ({Object? id, bool playing})>(
    selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
    builder: (context, s, child) {
      final active = s.id == track.id;
      final isVid =
          track.isVideo || Track.detectIsVideo(track.title, track.album);
      final artW = isVid ? 74.0 : 48.0;
      return RepaintBoundary(
        child: PressableScale(
          scale: 0.985,
          onTap: onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPress: onLong,
            child: Padding(
              padding: const EdgeInsets.only(left: 20, right: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: artW,
                    height: 48,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Frame(
                          radius: 6,
                          child: _Cover(track.coverUrl, radius: 0),
                        ),
                        if (active)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              color: Colors.black.withValues(alpha: 0.50),
                              alignment: Alignment.center,
                              child: _EqBars(
                                playing: s.playing,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      height: 62,
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: _hair, width: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  MediaNormalizer.cleanCompactTitle(
                                    track.title,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _t(
                                    15,
                                    c: active ? _rose : Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    const Icon(
                                      CupertinoIcons.arrow_down_circle_fill,
                                      color: _rose,
                                      size: 12,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        '${track.artist} • ${downloadedSong.formattedSize}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(12.5, c: _sub),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          trailing,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  Rows & small widgets
 * ═══════════════════════════════════════════════════════════════════ */
class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.thumb = 52,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final double thumb;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.985,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.only(left: 20, right: 14),
      child: Row(
        children: [
          SizedBox(width: thumb, height: thumb, child: leading),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              constraints: BoxConstraints(minHeight: thumb + 16),
              alignment: Alignment.centerLeft,
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _hair, width: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(15, c: Colors.white),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(12.5, c: _sub),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.track,
    required this.onTap,
    required this.onLong,
    required this.trailing,
    this.compact = false,
  });
  final Track track;
  final VoidCallback onTap, onLong;
  final Widget trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) =>
      Selector<PlayerState, ({Object? id, bool playing})>(
        selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
        builder: (context, s, child) {
          final active = s.id == track.id;
          final isVid =
              track.isVideo || Track.detectIsVideo(track.title, track.album);
          final artW = isVid
              ? (compact ? releaseUnit(context, 72) : 74.0)
              : (compact ? releaseUnit(context, 40) : 48.0);
          final artH = compact ? releaseUnit(context, 40) : 48.0;
          final rowH = compact
              ? math.max(
                  releaseUnit(context, 52),
                  releaseTextRoom(context, 14, 1) +
                      releaseTextRoom(context, 11.5, 1) +
                      8,
                )
              : 62.0;
          return RepaintBoundary(
            child: PressableScale(
              scale: 0.985,
              onTap: onTap,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPress: onLong,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: compact ? releaseUnit(context, 17) : 20,
                    right: compact ? releaseUnit(context, 8) : 8,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: artW,
                        height: artH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _Frame(
                              radius: compact ? releaseUnit(context, 4) : 6,
                              child: _Cover(track.coverUrl, radius: 0),
                            ),
                            if (active)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  compact ? releaseUnit(context, 4) : 6,
                                ),
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.50),
                                  alignment: Alignment.center,
                                  child: _EqBars(
                                    playing: s.playing,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(width: compact ? releaseUnit(context, 10.5) : 12),
                      Expanded(
                        child: Container(
                          height: rowH,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: compact
                                    ? Colors.white.withValues(alpha: .13)
                                    : _hair,
                                width: 0.5,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      MediaNormalizer.cleanCompactTitle(
                                        track.title,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _t(
                                        compact ? releaseUnit(context, 14) : 15,
                                        w: FontWeight.w400,
                                        c: active ? _rose : Colors.white,
                                      ),
                                    ),
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        MediaNavigationSheet.show(
                                          context: context,
                                          track: track,
                                        );
                                      },
                                      child: Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(
                                          compact
                                              ? releaseUnit(context, 11.5)
                                              : 12.5,
                                          c: compact ? Colors.white70 : _sub,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              trailing,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _MoreBtn extends StatelessWidget {
  const _MoreBtn(this.onTap);
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.85,
    onTap: onTap,
    child: const SizedBox(
      width: 44,
      height: 44,
      child: Icon(Icons.more_vert_rounded, color: _sub, size: 22),
    ),
  );
}

class _CircleBtn extends StatelessWidget {
  const _CircleBtn(this.icon, this.onTap);
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.88,
    onTap: () {
      HapticFeedback.lightImpact();
      onTap();
    },
    child: AppleGlass(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 32,
        height: 32,
        child: Center(child: Icon(icon, size: 18, color: Colors.white)),
      ),
    ),
  );
}

class _TextBtn extends StatelessWidget {
  const _TextBtn(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.92,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Text(
        label,
        style: _t(16, w: FontWeight.w600, c: _rose),
      ),
    ),
  );
}

class _PlayShuffle extends StatelessWidget {
  const _PlayShuffle({required this.onPlay, required this.onShuffle});
  final VoidCallback onPlay, onShuffle;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ZenPlayButton(height: 48, onTap: onPlay, label: 'Play'),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: ZenShuffleButton(height: 48, onTap: onShuffle, label: 'Shuffle'),
      ),
    ],
  );
}

class _Search extends StatelessWidget {
  const _Search({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
    child: CupertinoSearchTextField(
      controller: controller,
      placeholder: hint,
      onChanged: onChanged,
      style: _t(17),
      placeholderStyle: _t(17, c: _sub),
      backgroundColor: _fill,
      itemColor: _sub,
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => _SpringAppear(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(40, 48, 40, 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0x0FFFFFFF),
            ),
            child: Icon(icon, size: 28, color: _rose),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: _t(17, w: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: _t(13, c: _sub),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  Images
 * ═══════════════════════════════════════════════════════════════════ */
class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.radius = 6.0});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: _hair, width: 0.5),
    ),
    child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
  );
}

class _LikedCover extends StatelessWidget {
  const _LikedCover();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) => Container(
      color: _tile,
      alignment: Alignment.center,
      child: Icon(
        CupertinoIcons.star_fill,
        color: _rose,
        size: c.maxWidth * 0.54,
      ),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.url, {this.radius = 6.0});
  final String url;
  final double radius;

  Widget get _ph => Container(
    color: Colors.white.withValues(alpha: 0.06),
    child: const Icon(Icons.music_note_rounded, color: Colors.white24),
  );

  @override
  Widget build(BuildContext context) {
    Widget content;
    final isLocal = url.startsWith('file://') || url.startsWith('/');
    if (url.isEmpty) {
      content = _ph;
    } else if (isLocal) {
      final f = File(url.replaceFirst('file://', ''));
      content = f.existsSync()
          ? Image.file(
              f,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => _ph,
            )
          : _ph;
    } else {
      content = ZenCachedArtwork(
        url: url,
        targetSize: 400,
        memCacheWidth: 400,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        fadeInDuration: const Duration(milliseconds: 160),
        errorWidget: _ph,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: content,
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.url, this.size);
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Colors.white.withValues(alpha: 0.08),
      child: ZenCachedArtwork(
        url: url,
        targetSize: (size * 2).toInt(),
        memCacheWidth: (size * 2).toInt(),
        isArtistAvatar: true,
        fit: BoxFit.cover,
        errorWidget: Icon(
          Icons.person_rounded,
          size: size * 0.5,
          color: Colors.white38,
        ),
      ),
    ),
  );
}

/// 2×2 collage for playlists with 4+ songs, a single cover for fewer.
class _Collage extends StatelessWidget {
  const _Collage(this.urls, {this.radius = 12});
  final List<String> urls;
  final double radius;

  Widget _img(String u) => SizedBox.expand(
    child: ZenCachedArtwork(
      url: u,
      targetSize: 300,
      memCacheWidth: 300,
      fit: BoxFit.cover,
      errorWidget: Container(color: Colors.white.withValues(alpha: 0.06)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (urls.isEmpty) {
      child = const Center(
        child: Icon(Icons.queue_music_rounded, size: 34, color: _rose),
      );
    } else if (urls.length < 4) {
      child = _img(urls.first);
    } else {
      child = Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: _img(urls[0])),
                Expanded(child: _img(urls[1])),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(child: _img(urls[2])),
                Expanded(child: _img(urls[3])),
              ],
            ),
          ),
        ],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: Colors.white.withValues(alpha: 0.06),
        child: child,
      ),
    );
  }
}

/* ═══════════════════════════════════════════════════════════════════
 *  Now-playing equalizer
 * ═══════════════════════════════════════════════════════════════════ */
typedef _EqBars = EqualizerBars;
```

## 3. `mobile/lib/design_system/widgets/dynamic_island_header.dart`

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/auth_state.dart';
import '../../utils/media_normalizer.dart';
import '../../views/profile/profile_screen.dart';
import 'apple_glass.dart';
import 'monogram_avatar.dart';
import 'pressable_scale.dart';

/// Notification shown in the second-row island pill.
/// [title] = the action ("Added to Liked"), [body] = name of the item
/// (song name, album name, playlist name, or artist name for artist actions),
/// [leading] = optional artwork (use [trackThumb], omit for bulk actions).
class IslandNotification {
  IslandNotification({
    required this.id,
    required this.title,
    this.body,
    this.leading,
    this.onTap,
  });

  final String id;
  final String title;
  final String? body;
  final Widget? leading;
  final VoidCallback? onTap;

  /// Returns cleaned item title (song, album, or playlist name) with optional fallback.
  static String itemTitle(String? title, {String? fallback}) {
    final raw = (title ?? '').trim();
    if (raw.isNotEmpty) {
      final cleaned = MediaNormalizer.cleanTitle(raw).trim();
      if (cleaned.isNotEmpty && cleaned != 'Unknown Title') return cleaned;
    }
    return (fallback ?? '').trim();
  }

  /// Picks cleaned title when known (song/album/playlist), falling back to artist only if empty.
  static String artistOrTitle({String? artist, String? title}) =>
      itemTitle(title, fallback: MediaNormalizer.formatArtists(artist ?? ''));

  /// Consistent 26x26 artwork thumbnail / icon badge.
  static Widget trackThumb(
    String? coverUrl, {
    IconData fallbackIcon = CupertinoIcons.music_note,
    Color iconColor = const Color(0xFFE11D48),
  }) {
    Widget fallback() => Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(child: Icon(fallbackIcon, color: iconColor, size: 15)),
    );

    if (coverUrl != null && coverUrl.startsWith('http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedNetworkImage(
          imageUrl: coverUrl,
          width: 26,
          height: 26,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => fallback(),
        ),
      );
    }
    return fallback();
  }
}

/// Global queue for the notification pill.
///
/// Lifecycle of one notification (~3s total):
///   spring open (~0.3s) -> hold (2.4s) -> spring close (~0.4s) -> next.
/// Touching the pill pauses the hold timer; swipe-up dismisses instantly.
class IslandNotifier extends ChangeNotifier {
  static final IslandNotifier instance = IslandNotifier._();
  IslandNotifier._();
  factory IslandNotifier() => instance;

  static const Duration _openAndHold = Duration(milliseconds: 2700);
  static const Duration _resumeHold = Duration(milliseconds: 1400);
  static const Duration _closeAnim = Duration(milliseconds: 400);
  static const Duration _gap = Duration(milliseconds: 100);

  final _queue = <IslandNotification>[];
  IslandNotification? _current;
  bool _isClosing = false;
  Timer? _holdTimer;
  Timer? _closeTimer;
  Timer? _nextTimer;

  IslandNotification? get current => _current;
  bool get isClosing => _isClosing;

  static void showNotification(IslandNotification n) => instance.show(n);

  void show(IslandNotification n) {
    _queue.add(n);
    if (_current == null && !_isClosing) _next();
  }

  void _next() {
    if (_queue.isEmpty) return;
    _isClosing = false;
    _current = _queue.removeAt(0);
    _armHold(_openAndHold);
    notifyListeners();
  }

  void _armHold(Duration d) {
    _holdTimer?.cancel();
    final id = _current?.id;
    _holdTimer = Timer(d, () => dismiss(id: id));
  }

  /// Finger is on the pill: keep it open.
  void pause() => _holdTimer?.cancel();

  /// Finger lifted without dismissing: let it linger a little more.
  void resume() {
    if (_current != null && !_isClosing) _armHold(_resumeHold);
  }

  /// Springs the pill closed, then brings in the next queued item.
  void dismiss({String? id}) {
    if (_current == null || _isClosing || (id != null && id != _current!.id)) {
      return;
    }
    _holdTimer?.cancel();
    _isClosing = true;
    notifyListeners();

    _closeTimer?.cancel();
    _nextTimer?.cancel();
    _closeTimer = Timer(_closeAnim, () {
      _isClosing = false;
      _current = null;
      notifyListeners();
      _nextTimer = Timer(_gap, () {
        if (_current == null && !_isClosing) _next();
      });
    });
  }
}

/// The second-row notification pill: [artwork]  Action  Name
///
/// [progress] is a spring value (0 = tucked under the main pill, 1 = open,
/// may overshoot slightly for the Apple-Music style bounce).
class _NotifPill extends StatelessWidget {
  const _NotifPill({
    super.key,
    required this.notif,
    required this.progress,
    required this.height,
    required this.maxWidth,
  });

  final IslandNotification notif;
  final double progress;
  final double height;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final pc = p.clamp(0.0, 1.0);

    // Pill grows out of the main island: slides down from behind it while
    // scaling from a small dot-like capsule to full size.
    final dy = -(1.0 - p) * (height + 14);
    final sx = 0.38 + 0.62 * p;
    final sy = 0.62 + 0.38 * p;
    final shellOpacity = Curves.easeOut.transform((pc / 0.45).clamp(0.0, 1.0));
    final contentOpacity = Curves.easeOut.transform(
      ((pc - 0.4) / 0.5).clamp(0.0, 1.0),
    );

    final hasBody = notif.body != null && notif.body!.trim().isNotEmpty;
    final notifier = IslandNotifier.instance;

    return Opacity(
      opacity: shellOpacity,
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Transform(
          alignment: Alignment.topCenter,
          transform: Matrix4.diagonal3Values(sx, sy, 1.0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => notifier.pause(),
            onTapCancel: notifier.resume,
            onTap: () {
              HapticFeedback.lightImpact();
              notif.onTap?.call();
              notifier.dismiss(id: notif.id);
            },
            onVerticalDragStart: (_) => notifier.pause(),
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < -120) {
                notifier.dismiss(id: notif.id);
              } else {
                notifier.resume();
              }
            },
            child: AppleGlass(
              borderRadius: BorderRadius.circular(height / 2),
              child: Container(
                height: height,
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: const EdgeInsets.fromLTRB(7, 0, 18, 0),
                child: Opacity(
                  opacity: contentOpacity,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (notif.leading != null) ...[
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: notif.leading,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ] else
                        const SizedBox(width: 11),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: notif.title,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro Display',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              if (hasBody)
                                TextSpan(
                                  text: '  ${notif.body!.trim()}',
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontWeight: FontWeight.w500,
                                    fontSize: 13,
                                    color: Colors.white70,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders ONLY the drop-down [IslandNotifier] pill (no top Dynamic Island chrome).
/// Used over full-screen surfaces like [PlayerShell] so in-app notifications appear
/// cleanly on top while reusing the exact same spring and dismiss gestures.
class IslandNotificationOverlay extends StatelessWidget {
  const IslandNotificationOverlay({
    super.key,
    this.topOffset,
    this.horizontalMargin = 16.0,
  });

  final double? topOffset;
  final double horizontalMargin;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final top =
        topOffset ??
        (isLandscape
            ? math.max(12.0, mq.padding.top + 8.0)
            : math.max(54.0, mq.padding.top + 4.0) + 46.0 + 8.0);
    final maxWidth = math.max(120.0, mq.size.width - horizontalMargin * 2 - 8);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          horizontalMargin,
          top,
          horizontalMargin,
          0,
        ),
        child: _IslandNotifRunner(maxWidth: maxWidth),
      ),
    );
  }
}

class _IslandNotifRunner extends StatefulWidget {
  const _IslandNotifRunner({required this.maxWidth});

  final double maxWidth;

  @override
  State<_IslandNotifRunner> createState() => _IslandNotifRunnerState();
}

class _IslandNotifRunnerState extends State<_IslandNotifRunner>
    with SingleTickerProviderStateMixin {
  static const _openSpring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 23,
  );
  static const _closeSpring = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 34,
  );
  static const double _notifHeight = 40.0;

  late final AnimationController _n = AnimationController.unbounded(
    vsync: this,
    value: IslandNotifier.instance.current == null ? 0.0 : 1.0,
  );

  @override
  void initState() {
    super.initState();
    IslandNotifier.instance.addListener(_onNotifChanged);
  }

  @override
  void dispose() {
    IslandNotifier.instance.removeListener(_onNotifChanged);
    _n.dispose();
    super.dispose();
  }

  void _onNotifChanged() {
    if (!mounted) return;
    final notifier = IslandNotifier.instance;
    final open = notifier.current != null && !notifier.isClosing;
    final to = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _n.value = to;
    } else {
      _n.animateWith(
        SpringSimulation(
          open ? _openSpring : _closeSpring,
          _n.value,
          to,
          _n.velocity,
        ),
      );
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _n,
      builder: (context, _) {
        final cur = IslandNotifier.instance.current;
        final p = _n.value;
        if (cur == null || p < 0.002) return const SizedBox.shrink();
        return SizedBox(
          height: _notifHeight,
          child: Align(
            alignment: Alignment.topCenter,
            child: _NotifPill(
              key: ValueKey(cur.id),
              notif: cur,
              progress: p,
              height: _notifHeight,
              maxWidth: widget.maxWidth,
            ),
          ),
        );
      },
    );
  }
}

/// Apple Dynamic Island-style floating header.
///
/// Row 1 (main pill): left dock (back / logo) · centre title · right dock.
///   At rest the docks are two separate glass circles. When the title is
///   revealed they spring toward each other and merge into one capsule.
/// Row 2 (notification pill): independent glass pill below row 1 that springs
///   open, shows artwork + action + name for ~3s, then springs closed.
///   The main pill is never touched by notifications.
///
/// NOTE: this widget now reserves vertical room for row 2
/// (top + height + 8 + 40). Use it as an overlay (Stack/Positioned) as before.
/// Reference proportions for Home and Library only. Avoid resizing tablet UI
/// indefinitely and let accessibility text scaling remain independent.
double rootPageUnit(BuildContext context, double value) => value *
    (MediaQuery.sizeOf(context).width / 360).clamp(.85, 1.25).toDouble();

double brandedRootHeaderTop(BuildContext context) =>
    MediaQuery.paddingOf(context).top + rootPageUnit(context, 4);

double brandedRootHeaderExtent(BuildContext context) =>
    brandedRootHeaderTop(context) + rootPageUnit(context, 38);

/// The large title scrolls naturally underneath the fixed brand row.
class BrandedPageTitle extends StatelessWidget {
  const BrandedPageTitle({super.key, required this.title, this.actions});
  final String title;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(rootPageUnit(context, 17),
      rootPageUnit(context, 5), rootPageUnit(context, 17),
      rootPageUnit(context, 6)),
    child: Row(children: [
      Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: 'SF Pro Display', color: Colors.white,
          fontSize: rootPageUnit(context, 30), fontWeight: FontWeight.w700,
          height: 1.12, letterSpacing: -.65))),
      if (actions != null) ...[SizedBox(width: rootPageUnit(context, 8)), actions!],
    ]),
  );
}

class DynamicIslandHeader extends StatefulWidget {
  const DynamicIslandHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack,
    this.onBack,
    this.showProfile = true,
    this.showCenter = true,
    this.onProfileTap,
    this.leading,
    this.centerWidget,
    this.trailing,
    this.onMore,
    this.height = 46.0,
    this.topPadding,
    this.horizontalMargin = 16.0,
    this.scrollController,
    this.revealOffset = 120,
    this.isDockPage,
    this.onCenterTap,
    this.alwaysShowTitle = false,
    this.scrollBackdropTint,
    this.trailingWidth,
    this.backIcon = CupertinoIcons.chevron_back,
    this.backIconSize = 20,
    this.brandedRoot = false,
  });

  final String title;
  final String? subtitle;
  final bool? showBack;
  final VoidCallback? onBack;
  final bool showProfile;
  final bool showCenter;
  final VoidCallback? onProfileTap;
  final Widget? leading;
  final Widget? centerWidget;
  final Widget? trailing;
  final VoidCallback? onMore;
  final double height;
  final double? topPadding;
  final double horizontalMargin;

  /// Page scroll controller that drives the centre title (optional).
  final ScrollController? scrollController;

  /// Scroll offset at which the centre title spawns.
  final double revealOffset;
  final Color? scrollBackdropTint;
  final double? trailingWidth;
  final IconData backIcon;
  final double backIconSize;
  final bool brandedRoot;

  /// Root page in the persistent navbar dock (shows the Zenify logo on left).
  final bool? isDockPage;

  /// Optional tap handler for the centre title.
  final VoidCallback? onCenterTap;

  /// Permanently display and center title in the island capsule (no scroll required).
  final bool alwaysShowTitle;

  @override
  State<DynamicIslandHeader> createState() => _DynamicIslandHeaderState();
}

class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
  static const double _notifGap = 8.0;
  static const double _notifHeight = 40.0;

  ScrollController? _activeSc;
  double _scrollOffset = 0.0;

  void _syncScrollOffset() {
    final sc = _findController();
    if (sc != null && sc.hasClients) {
      final off = sc.offset;
      if ((off - _scrollOffset).abs() > 0.5 && mounted) {
        setState(() => _scrollOffset = off);
      }
    }
  }

  void _listener() {
    _syncScrollOffset();
  }

  ScrollController? _findController() {
    if (widget.scrollController != null) return widget.scrollController;
    if (mounted) return PrimaryScrollController.maybeOf(context);
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.scrollController?.addListener(_listener);
    _activeSc = widget.scrollController;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScrollOffset();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final newSc = _findController();
    if (newSc != _activeSc) {
      _activeSc?.removeListener(_listener);
      _activeSc = newSc;
      _activeSc?.addListener(_listener);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncScrollOffset();
      });
    }
  }

  @override
  void didUpdateWidget(covariant DynamicIslandHeader old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController) {
      _activeSc?.removeListener(_listener);
      _activeSc =
          widget.scrollController ?? PrimaryScrollController.maybeOf(context);
      _activeSc?.addListener(_listener);
      _syncScrollOffset();
    }
  }

  @override
  void dispose() {
    _activeSc?.removeListener(_listener);
    widget.scrollController?.removeListener(_listener);
    super.dispose();
  }

  void _scrollToTop(int ms) {
    final sc = widget.scrollController;
    if (sc != null && sc.hasClients && sc.offset > 0) {
      HapticFeedback.lightImpact();
      sc.animateTo(
        0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mqTop = MediaQuery.paddingOf(context).top;
    final top = widget.topPadding ?? math.max(54.0, mqTop + 4.0);
    final canPop = widget.showBack ?? Navigator.canPop(context);
    final isDock = widget.isDockPage ?? (!canPop && widget.showBack != true);

    final h = widget.height;
    final scrollProgress = (_scrollOffset / 50.0).clamp(0.0, 1.0).toDouble();
    final screenW = MediaQuery.sizeOf(context).width;

    return SizedBox(
      height: top + h + _notifGap + _notifHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Only the branded root screens use the flat, softly blurred header.
          // The existing notification runner and other pages are unchanged.
          if (widget.brandedRoot && scrollProgress > .001)
            Positioned(top: 0, left: 0, right: 0, height: top + h,
              child: IgnorePointer(child: ClipRect(child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12 * scrollProgress,
                  sigmaY: 12 * scrollProgress),
                child: ColoredBox(color: Colors.black.withValues(
                  alpha: .60 * scrollProgress)),
              )))),
          // Top-edge black vignette so status bar + island stay legible.
          if (!widget.brandedRoot)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + h + 24,
            child: IgnorePointer(
              child: Opacity(
                opacity: scrollProgress,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        widget.scrollBackdropTint?.withValues(alpha: .48) ??
                            Colors.black,
                        widget.scrollBackdropTint?.withValues(alpha: .26) ??
                            const Color(0xD9000000),
                        widget.scrollBackdropTint?.withValues(alpha: .08) ??
                            const Color(0x66000000),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.42, 0.78, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ───────── Row 1: separate left & right glass buttons ─────────
          Positioned(
            top: top,
            left: widget.horizontalMargin,
            right: widget.horizontalMargin,
            height: h,
            child: ListenableBuilder(
              listenable: LiquidGlassController.instance,
              builder: (context, _) => _buildMainPill(
                context,
                math.max(0.0, screenW - widget.horizontalMargin * 2),
                canPop,
                isDock,
              ),
            ),
          ),

          // ───────── Row 2: notification pill ─────────
          Positioned(
            top: top + h + _notifGap,
            left: widget.horizontalMargin,
            right: widget.horizontalMargin,
            height: _notifHeight,
            child: _IslandNotifRunner(
              maxWidth: screenW - widget.horizontalMargin * 2 - 8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainPill(
    BuildContext context,
    double totalWidth,
    bool canPop,
    bool isDock,
  ) {
    final h = widget.height;
    if (widget.brandedRoot) {
      final logoWidth = rootPageUnit(context, 86);
      final titleProgress = ((_scrollOffset - rootPageUnit(context, 20)) /
          rootPageUnit(context, 32)).clamp(0.0, 1.0).toDouble();
      final reveal = Curves.easeInOut.transform(titleProgress);
      return Row(children: [
        // Actual existing brand asset, with its original scroll-to-top action.
        _buildLeft(context, false, true, logoWidth),
        Expanded(child: IgnorePointer(child: Opacity(opacity: reveal,
          child: Text(widget.title, textAlign: TextAlign.center,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white,
              fontFamily: 'SF Pro Display',
              fontSize: rootPageUnit(context, 15), fontWeight: FontWeight.w600))))),
        SizedBox(width: logoWidth, child: Align(alignment: Alignment.centerRight,
          child: SizedBox.square(dimension: h, child: AppleGlass(
            borderRadius: BorderRadius.circular(h / 2), shadow: false,
            child: _buildRight(context),
          )))),
      ]);
    }
    final half = totalWidth / 2;
    final lw = (isDock && widget.leading == null) ? 98.0 : h;
    final rw = (widget.trailingWidth ?? h)
        .clamp(h, math.max(h, half))
        .toDouble();

    final rightVisible =
        widget.trailing != null || widget.onMore != null || widget.showProfile;
    final leftGlassOpacity = widget.leading != null ? 0.0 : 1.0;
    final rightGlassOpacity = widget.trailing != null
        ? 0.0
        : (rightVisible ? 1.0 : 0.0);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (leftGlassOpacity > 0)
          Positioned(
            left: 0,
            top: 0,
            width: lw,
            height: h,
            child: IgnorePointer(
              child: AppleGlass(
                borderRadius: BorderRadius.circular(h / 2),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        if (rightGlassOpacity > 0)
          Positioned(
            right: 0,
            top: 0,
            width: rw,
            height: h,
            child: IgnorePointer(
              child: AppleGlass(
                borderRadius: BorderRadius.circular(h / 2),
                child: const SizedBox.expand(),
              ),
            ),
          ),

        // Dock content (fixed separate positions)
        Positioned(
          left: 0,
          top: 0,
          width: lw,
          height: h,
          child: Center(child: _buildLeft(context, canPop, isDock, lw)),
        ),
        Positioned(
          right: 0,
          top: 0,
          width: rw,
          height: h,
          child: Center(child: _buildRight(context)),
        ),
      ],
    );
  }

  Widget _buildLeft(BuildContext context, bool canPop, bool isDock, double lw) {
    if (widget.leading != null) return widget.leading!;
    final h = widget.height;

    if (isDock) {
      return PressableScale(
        scale: 0.94,
        onTap: () {
          HapticFeedback.lightImpact();
          _scrollToTop(400);
        },
        child: SizedBox(
          width: lw,
          height: h,
          child: Center(
            child: Image.asset(
              'assets/images/zenify_logo.png',
              height: widget.brandedRoot ? rootPageUnit(context, 21) : 28,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              errorBuilder: (_, _, _) => Image.asset(
                'assets/images/z_logo.png',
                height: widget.brandedRoot ? rootPageUnit(context, 20) : 24,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Text('zenify',
                  style: TextStyle(color: Color(0xFFFA2D48), fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      );
    }

    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        if (widget.onBack != null) {
          widget.onBack!();
        } else if (canPop) {
          Navigator.maybePop(context);
        }
      },
      child: SizedBox(
        width: lw,
        height: h,
        child: Center(
          child: Icon(
            widget.backIcon,
            color: LiquidGlassController.instance.c.foreground,
            size: widget.backIconSize,
          ),
        ),
      ),
    );
  }

  Widget _buildRight(BuildContext context) {
    if (widget.trailing != null) return widget.trailing!;
    final h = widget.height;

    if (widget.onMore != null) {
      return PressableScale(
        scale: 0.88,
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onMore!();
        },
        child: SizedBox(
          width: h,
          height: h,
          child: Center(
            child: Icon(
              CupertinoIcons.ellipsis_vertical,
              color: LiquidGlassController.instance.c.foreground,
              size: 20,
            ),
          ),
        ),
      );
    }

    if (!widget.showProfile) return SizedBox(width: h);

    final av = widget.brandedRoot ? rootPageUnit(context, 26) : 28.0;
    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        if (widget.onProfileTap != null) {
          widget.onProfileTap!();
        } else {
          Navigator.of(context, rootNavigator: true).push(
            CupertinoPageRoute<void>(builder: (_) => const ProfileScreen()),
          );
        }
      },
      child: SizedBox(
        width: h,
        height: h,
        child: Center(
          child: SizedBox(
            width: av,
            height: av,
            child: Consumer<AuthState>(
              builder: (context, auth, _) {
                final avatar = auth.user?.avatarUrl;
                if (avatar != null && avatar.startsWith('http')) {
                  return ClipOval(
                    child: CachedNetworkImage(
                      imageUrl: avatar,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => MonogramAvatar(
                        name: auth.user?.name ?? 'Z',
                        size: av,
                      ),
                      errorWidget: (_, _, _) => MonogramAvatar(
                        name: auth.user?.name ?? 'Z',
                        size: av,
                      ),
                    ),
                  );
                }
                return MonogramAvatar(
                  name: auth.user?.name ?? 'Zenify',
                  size: av,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Standalone Apple-Glass circular action button.
class DynamicIslandActionButton extends StatelessWidget {
  const DynamicIslandActionButton({
    super.key,
    this.icon = CupertinoIcons.ellipsis_vertical,
    required this.onTap,
    this.size = 46.0,
    this.iconSize = 20.0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: AppleGlass(
        borderRadius: BorderRadius.circular(size / 2),
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: Icon(
              icon,
              color: LiquidGlassController.instance.c.foreground,
              size: iconSize,
            ),
          ),
        ),
      ),
    );
  }
}

/// Wrap the big in-page title (hero name) with this. As you scroll, it is
/// "vacuumed" up and toward the centre while scaling down into the island.
class IslandTitleFade extends StatelessWidget {
  const IslandTitleFade({
    super.key,
    required this.controller,
    required this.revealOffset,
    required this.child,
    this.span = 140,
  });

  final ScrollController controller;
  final double revealOffset;
  final double span;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    child: child,
    builder: (context, child) {
      final o = controller.hasClients ? controller.offset : 0.0;
      final start = revealOffset - span;
      final t = ((o - start) / span).clamp(0.0, 1.0).toDouble();
      if (t <= 0) return child!;

      final curved = Curves.easeInOutCubic.transform(t);
      final screenWidth = MediaQuery.sizeOf(context).width;
      final double targetX = (screenWidth / 2) - 40;

      final dx = targetX * curved;
      final dy = -curved * 64.0;
      final scale = 1.0 - (0.58 * curved);
      final opacity = t > 0.82 ? (((1.0 - t) / 0.18)).clamp(0.0, 1.0) : 1.0;

      return IgnorePointer(
        ignoring: t >= 0.9,
        child: Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(dx, dy),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.centerLeft,
              child: child,
            ),
          ),
        ),
      );
    },
  );
}
```

