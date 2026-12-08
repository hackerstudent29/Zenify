# Zenify — Artist page redesign + optional Music Glass dock

Complete replacement files derived from `artist_redesign_bundle.zip`. This is a readable source bundle, not a ZIP. Copy each full Dart code block to its exact path. The three existing files must be replaced together; the fourth is a new file. Back up your project or commit your existing changes first.

## Setup

1. Replace `mobile/lib/views/details/artist_screen.dart`, `mobile/lib/views/shell_screen.dart`, and `mobile/lib/views/player/player_shell.dart`.
2. Create `mobile/lib/design_system/widgets/reference_music_dock.dart`.
3. No new dependency is intended: the code uses Flutter, existing provider/CachedNetworkImage dependencies, existing AppleGlass/PressableScale and SharedPreferences (already imported by your settings and artist services).
4. From the `mobile` directory run `flutter pub get`, then `dart format lib/views/details/artist_screen.dart lib/views/shell_screen.dart lib/views/player/player_shell.dart lib/design_system/widgets/reference_music_dock.dart`, then `flutter analyze`, then `flutter run --profile` on a real device. The supplied archive did not include a pubspec, the complete app or a runnable Flutter SDK. Lexical delimiter checks and source-diff review were completed; full compilation, widget tests and frame-rate verification were not possible here.

## Dock choice

Long-press any tab on the existing bottom dock, then choose **Zenify Classic** or **Music Glass**. The setting is saved locally under `zenify_reference_music_dock`. Classic remains the default and keeps the existing scroll-driven compact dock. Music Glass uses a single floating capsule with the existing Home, Offline, Library and Search tabs; no new destinations. It retains the existing expanded mini-player above it (the mini-player widget, buttons and their callbacks were not edited). The optional style does not trigger the classic compact scroll mode. The app's settings screen was not included in the bundle, so the selector lives on the dock itself.

## What changed

- `artist_screen.dart`: stable responsive hero geometry, centered title, circular Play, information or shuffle action based on available content, existing follow action represented by a star, artist-coloured persistent background, soft lower artwork mask, direct scroll-driven parallax, blur and opacity, reduced-motion handling for hero and entrance, featured release card using existing AppleGlass, five vertical top tracks, compact rows, lighter album/video/similar artist shelves, lazy sliver body, stored horizontal shelf positions and narrower playback-state subscription. The existing DynamicIslandHeader invocation is retained; no Dynamic Island code is edited. All existing track, release, artist and library actions are retained. Shuffle remains in the existing artist menu.
- `shell_screen.dart`: coordinate artist navigation with the existing artwork flight: mount artist route behind PlayerShell and allow the route animation to run while player closes; use fade only for this handoff. Reset dock geometry without abruptly snapping during handoff. Add optional dock style persistence, selector and presentation branch. Preserve existing route destinations, back logic and mini-player construction.
- `player_shell.dart`: prevent duplicate close calls, delegate the artist navigation close to AppShell, preserve canonical track artist metadata in the navigation sheet, use a near-critically-damped artist-only close spring and keep the current artwork anchor (including lyrics-header artwork) until the cover lands. The normal close spring, mini-player buttons/layout code, audio/video engine, Studio FX, crossfade and lyrics components remain unchanged.
- `reference_music_dock.dart`: new presentation-only dock using the existing glass material and press physics. Same four tabs and same callbacks. Selected colour follows the blue accent visible in the Apple Music recording.

## Data decisions

`ArtistProfile` exposes artist name, image and cover URLs, bio, subscriber count, optional monthly audience, verification, top songs, albums, singles, featured playlists, related artists and music videos. Display existing release, track, playlist, related-artist and biography sections independently only if populated. Use the most recent known release year to pick a featured card; the service has no exact release date, release-level song count or editorial featured-release field, so the card says Featured Release and does not invent a date/count. Show album/year on song rows only when supplied (no default 210-second duration displayed). Video dates are taken from existing track/video resolver metadata, not guessed by matching other release names. No Apple editorial sections, Essential Albums, concerts, live albums/compilations as separate shelves, interviews, exclusive playlists, artist-specific wordmarks or new API calls were added without corresponding data. Real data and artwork availability can differ from Apple Music. Artist info remains in the About section and the info sheet if available.

## Device verification checklist

- Open an artist from the expanded art view, lyrics header, queue, and song action sheet. Watch for a single continuous artwork flight and no intermediate Home flash. Repeat with the currently playing song paused.
- Open artists with and without cached profiles, no songs but albums, no videos, no biography, missing artwork, and long names. Confirm empty sections are omitted and no release date or counts are invented.
- Scroll down/up slowly and quickly. Check the hero fades into the artist palette, Dynamic Island remains functional, shelves keep their scroll positions, and no black seam appears.
- Confirm play, pause, next, mini-player expansion, navigation tabs, search, and current classic compact dock gestures still work. Test both dock styles, long-press selection, and restart persistence.
- Check large text, landscape, reduce motion, low-end devices, 60/120 Hz frame timings and actual GPU blur cost using Flutter DevTools. Compare against both reference recordings after running. Apple’s proprietary material and exact timing cannot be inferred perfectly from a screen recording.

---

## 1. `mobile/lib/views/details/artist_screen.dart` — REPLACE

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:provider/provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../../utils/media_normalizer.dart';
import 'album_screen.dart';

/* ------------------------------------------------------------------ */
/*  Shared sizes & colours                                              */
/* ------------------------------------------------------------------ */
const double _kGap = 14;
const double _kRowH = 54;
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
const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 21);
const _kReveal = SpringDescription(mass: 1, stiffness: 170, damping: 26);

class _SpringCurve extends Curve {
  const _SpringCurve();
  static final _sim = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 200, damping: 17),
    0,
    1,
    0,
  );
  @override
  double transformInternal(double t) => _sim.x(t * 0.9);
}

const _spring = _SpringCurve();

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
  void _to(double v) =>
      _c.animateWith(SpringSimulation(_kPress, _c.value, v, 0));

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
      placeholder: Container(color: AppColors.surface2),
      errorWidget: Container(
        color: AppColors.surface2,
        child: Icon(
          circular ? CupertinoIcons.person_fill : CupertinoIcons.music_note,
          color: AppColors.textTertiary,
        ),
      ),
    );
    if (circular) return ClipOval(child: img);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: _sq(radius)),
      child: img,
    );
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

class _SecHeader extends StatelessWidget {
  const _SecHeader(this.title, {this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 10),
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(
                      CupertinoIcons.chevron_right,
                      size: 15,
                      color: AppColors.textSecondary,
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

/// Round translucent button used in the action row.
class _ActionCircle extends StatelessWidget {
  const _ActionCircle({
    required this.icon,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      curve: _spring,
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: active ? 0.24 : 0.11),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: .12), width: .5),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(
          icon,
          key: ValueKey(icon),
          size: 20,
          color: active ? _kRose : Colors.white,
        ),
      ),
    ),
  );
}

/// Star presentation for the existing follow/unfollow action.
class _FollowCircle extends StatelessWidget {
  const _FollowCircle({required this.following, required this.onTap});
  final bool following;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 550),
      curve: _spring,
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: following ? 0.24 : 0.11),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: .12), width: .5),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(
          scale: a,
          child: FadeTransition(opacity: a, child: c),
        ),
        child: Icon(
          following
              ? CupertinoIcons.star_fill
              : CupertinoIcons.star,
          key: ValueKey(following),
          size: 21,
          color: Colors.white,
        ),
      ),
    ),
  );
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.isPlaying, required this.onTap, this.enabled = true});
  final bool isPlaying, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: isPlaying ? 'Pause artist' : 'Play artist',
    enabled: enabled,
    child: _Press(
      scale: .95,
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : .35,
        duration: const Duration(milliseconds: 180),
        child: Container(
          width: 64, height: 64,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              key: ValueKey(isPlaying), color: Colors.black, size: 29),
          ),
        ),
      ),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.circular = false,
  });
  final String url, title, subtitle;
  final VoidCallback onTap;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.16),
        blurRadius: 6,
        offset: const Offset(0, 4),
      ),
    ];
    final align = circular ? TextAlign.center : TextAlign.start;
    return _Press(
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
              decoration: circular
                  ? BoxDecoration(shape: BoxShape.circle, boxShadow: shadow)
                  : ShapeDecoration(shape: _sq(6.0), shadows: shadow),
              child: _Img(url, circular: circular, radius: 6.0),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.15,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = ((w - 28) / 2.06).clamp(115.0, 220.0).toDouble();
    final cw = ext - 14;
    final shelfH = cw + 60;
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: _kGap),
          child: builder(i),
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.track,
    required this.onTap,
    this.fallbackYear,
  });
  final Track track;
  final VoidCallback onTap;
  final String? fallbackYear;

  @override
  Widget build(BuildContext context) {
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.18),
        blurRadius: 8,
        offset: const Offset(0, 5),
      ),
    ];
    var displayYear = (track.year != null && track.year!.isNotEmpty)
        ? track.year!
        : '';
    if (displayYear.isEmpty && fallbackYear != null && fallbackYear!.isNotEmpty) {
      displayYear = fallbackYear!;
    }
    final yearMatch = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(displayYear);
    if (yearMatch != null) {
      displayYear = yearMatch.group(0)!;
    } else {
      displayYear = '';
    }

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
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: _sq(8.0),
                shadows: shadow,
              ),
              child: _Img(
                track.coverUrl,
                radius: 8.0,
                fallbackVideoId: track.id,
                targetSize: 400,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            cleanTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.0,
              height: 1.25,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.15,
            ),
          ),
          if (displayYear.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              displayYear,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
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

class _VideoShelf extends StatelessWidget {
  const _VideoShelf({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = (w * 0.82).clamp(220.0, 360.0).toDouble();
    final cw = ext - 14;
    final shelfH = (cw * 9 / 16) + 52;
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: _kGap),
          child: builder(i),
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
    this.leftPad = 20,
    this.rightPad = 8,
  });
  final Track track;
  final bool current, playing;
  final VoidCallback onTap;
  final double leftPad, rightPad;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      if (track.album.trim().isNotEmpty && !MediaNormalizer.isMetadataNoise(track.album)) track.album,
      if (track.year?.trim().isNotEmpty ?? false) track.year!,
    ].join(' · ');
    return _Press(
      scale: 0.98,
      onTap: onTap,
      child: SizedBox(
        height: _kRowH,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(left: leftPad, right: rightPad),
              child: Row(
                children: [
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Img(track.coverUrl, radius: 7),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: current ? 1 : 0,
                          child: Container(
                            decoration: ShapeDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: _sq(7),
                            ),
                            alignment: Alignment.center,
                            child: _Eq(playing: playing),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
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
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                            letterSpacing: -0.2,
                          ),
                          child: Text(
                            MediaNormalizer.cleanCompactTitle(track.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (metadata.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          metadata,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        ],
                      ],
                    ),
                  ),
                  _Press(
                    scale: 0.8,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ZenDropdown.showTrackMenu(context: context, track: track);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        CupertinoIcons.ellipsis,
                        color: Colors.white.withValues(alpha: 0.6),
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: leftPad + 54,
              right: rightPad,
              bottom: 0,
              child: Container(height: 0.5, color: Colors.white.withValues(alpha: .12)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Top five tracks in a vertical list; See All retains the existing full queue.
class _TopSongsStack extends StatelessWidget {
  const _TopSongsStack({required this.songs, required this.curId,
    required this.isPlaying, required this.onPlay});
  final List<Track> songs;
  final String? curId;
  final bool isPlaying;
  final void Function(int) onPlay;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < songs.length; i++)
        _SongRow(track: songs[i], current: curId == songs[i].id,
          playing: curId == songs[i].id && isPlaying,
          leftPad: 18, rightPad: 12, onTap: () => onPlay(i)),
    ],
  );
}

/// Featured release card using the existing glass renderer.
class _LatestRelease extends StatelessWidget {
  const _LatestRelease({
    required this.release,
    required this.subtitle,
    required this.onTap,
  });
  final _Release release;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.98,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
      child: AppleGlass(
        borderRadius: BorderRadius.circular(22),
        shadow: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
        children: [
          SizedBox(
            width: 76,
            height: 76,
            child: _Img(release.cover, radius: 6.0),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Featured Release', style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 4),
                Text(
                  release.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            CupertinoIcons.chevron_right,
            size: 14,
            color: AppColors.textTertiary,
          ),
        ],
          ),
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
    scale: 0.94,
    onTap: () => _openUrl(link.url),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.link, size: 14, color: _kRose),
          const SizedBox(width: 6),
          Text(
            link.label,
            style: const TextStyle(
              color: _kRose,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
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
  List<Track> _tracks = [];
  ArtistProfile? _artistProfile;
  bool _loading = true;
  String? _resolvedImage;
  String? _resolvedBanner;
  String? _resolvedBio;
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

      if (vt.year != null && RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        _resolvedVideoYears[cleanId] ??= RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(vt.year!)!.group(0)!;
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

      if (_resolvingVideoIds.contains(cleanId) || _attemptedVideoIds.contains(cleanId)) {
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
              if (u.year != null && u.year!.isNotEmpty && _resolvedVideoYears[cid] != u.year) {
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
            _resolvingVideoIds.remove(c.id.replaceFirst(RegExp(r'^(yt-|yt:)'), ''));
          }
        });
  }

  // ---- Living cover (same behaviour as the album page) ----
  /// Flip to -1 if the tilt parallax feels inverted on your device.
  static const double _kTiltSign = 1;
  late final AnimationController _live = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);
  StreamSubscription<AccelerometerEvent>? _accel;
  Offset? _neutral;
  Color _tint = const Color(0xFF3A3A3C);
  String? _coverKey;
  bool _animatedCover = false;
  bool _reduceMotion = false;
  bool _routeActive = true;
  bool _appResumed = true;
  bool _scrolling = false;
  bool _heroVisible = true;
  double _heroH = 460;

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
      return '$base=w720-l85-rj';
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
        (cachedProfile.topSongs.isNotEmpty || cachedProfile.albums.isNotEmpty ||
         cachedProfile.singles.isNotEmpty || cachedProfile.musicVideos.isNotEmpty ||
         cachedProfile.featuredPlaylists.isNotEmpty || cachedProfile.relatedArtists.isNotEmpty ||
         cachedProfile.bio.isNotEmpty || cachedProfile.imageUrl.isNotEmpty ||
         cachedProfile.coverUrl.isNotEmpty || cachedProfile.subscriberCount.isNotEmpty ||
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

    final seedUrl =
        _resolvedBanner ?? _resolvedImage ?? widget.imageUrl ?? '';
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

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LibraryStore.instance.removeListener(_onLibrary);
    _sc.removeListener(_onScroll);
    _accel?.cancel();
    _live.dispose();
    _tilt.dispose();
    _sc.dispose();
    super.dispose();
  }

  /* ------------------------- living cover ------------------------ */
  double get _offset => _sc.hasClients ? _sc.offset : 0.0;

  void _onScroll() {
    final vis = _offset < _heroH * 0.8;
    if (vis != _heroVisible) {
      _heroVisible = vis;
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
    final canRun = !_reduceMotion && _routeActive && _heroVisible && _appResumed;
    if (canRun && !_scrolling) {
      if (!_live.isAnimating) _live.repeat(reverse: true);
    } else {
      _live.stop();
    }
    if (canRun && !_scrolling) {
      _startTilt();
    } else {
      _stopTilt();
    }
    if (_reduceMotion) _tilt.value = Offset.zero;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    if (_appResumed != isResumed) {
      _appResumed = isResumed;
      _syncMotion();
    }
  }

  void _startTilt() {
    if (_accel != null) return;
    try {
      _accel =
          accelerometerEventStream(
            samplingPeriod: SensorInterval.gameInterval,
          ).listen((e) {
            final n = _neutral ??= Offset(e.x, e.y);
            _neutral = Offset(
              n.dx + (e.x - n.dx) * 0.004,
              n.dy + (e.y - n.dy) * 0.004,
            );
            final tx = ((e.x - n.dx) / 4.5 * _kTiltSign)
                .clamp(-1.0, 1.0)
                .toDouble();
            final ty = ((e.y - n.dy) / 4.5 * _kTiltSign)
                .clamp(-1.0, 1.0)
                .toDouble();
            final c = _tilt.value;
            _tilt.value = Offset(
              c.dx + (tx - c.dx) * 0.12,
              c.dy + (ty - c.dy) * 0.12,
            );
          }, onError: (_) {});
    } catch (_) {}
  }

  void _stopTilt() {
    _accel?.cancel();
    _accel = null;
  }

  Future<ui.Image?> _loadImage(ImageProvider provider) async {
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      final done = Completer<ui.Image>();
      late ImageStreamListener l;
      l = ImageStreamListener(
        (info, _) {
          if (!done.isCompleted) done.complete(info.image.clone());
          stream.removeListener(l);
        },
        onError: (e, _) {
          if (!done.isCompleted) done.completeError(e);
          stream.removeListener(l);
        },
      );
      stream.addListener(l);
      return await done.future.timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Averages the image into one colour for the hero tint.
  Future<void> _extractTint(String url) async {
    try {
      final img = await _loadImage(
        ResizeImage(CachedNetworkImageProvider(url), width: 16, height: 16),
      );
      if (img == null) return;
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      if (bd == null) return;
      double r = 0, g = 0, b = 0, w = 0;
      for (var i = 0; i + 3 < bd.lengthInBytes; i += 4) {
        final pr = bd.getUint8(i).toDouble(),
            pg = bd.getUint8(i + 1).toDouble(),
            pb = bd.getUint8(i + 2).toDouble();
        final mx = math.max(pr, math.max(pg, pb)),
            mn = math.min(pr, math.min(pg, pb));
        final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
        final row = (i ~/ 4) ~/ 16;
        final lowerWeight = row >= 8 ? 1.8 : .8;
        final weight = (0.3 + sat * 1.2) * lowerWeight;
        r += pr * weight;
        g += pg * weight;
        b += pb * weight;
        w += weight;
      }
      if (w == 0) return;
      final hsl = HSLColor.fromColor(
        Color.fromARGB(255, (r / w).round(), (g / w).round(), (b / w).round()),
      );
      final tuned = hsl
          .withSaturation(hsl.saturation.clamp(0.16, 0.58).toDouble())
          .withLightness(hsl.lightness.clamp(0.27, 0.40).toDouble())
          .toColor();
      if (mounted && _coverKey == url) setState(() => _tint = tuned);
    } catch (_) {}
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
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      animated = codec.frameCount > 1;
      codec.dispose();
    } catch (_) {}
    if (!mounted || _coverKey != url) return;
    if (animated != _animatedCover) setState(() => _animatedCover = animated);
  }

  /* ---------------------------- data ---------------------------- */
  Future<void> _load() async {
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
            if (info.coverUrl.isNotEmpty) _resolvedBanner = info.coverUrl;
            if (info.bio.isNotEmpty) _resolvedBio = info.bio;
            _loading = false;
          });
        }
        _resolveVideosMetadata(info.musicVideos);
        _fillSongs();
        return;
      }

      final r = await InnerTubeService.instance.search(widget.artistName);
      if (mounted) {
        setState(() {
          _tracks = r;
          _loading = false;
        });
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
          if ((s.artist.toLowerCase() == lower || s.resolvedArtists.any((a) => a.name.toLowerCase() == lower)) && seen.add(s.id))
            songs.add(s);
        }
      } catch (_) {}
    }
    if (mounted && songs.length > _tracks.length)
      setState(() => _tracks = songs);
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

  void _openAlbum(_Release r) {
    final lowerType = r.type.toLowerCase();
    final isSingleRelease =
        lowerType == 'single' ||
        AlbumResolver.isSingleReleaseTitle(r.title);
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (_) => AlbumScreen(
          albumTitle: isSingleRelease
              ? MediaNormalizer.cleanTitle(r.title)
              : MediaNormalizer.cleanAlbumTitle(r.title),
          artistName: MediaNormalizer.stripIdNoise(widget.artistName),
          coverUrl: r.cover,
          browseId: AlbumResolver.sanitizeAlbumBrowseId(r.browseId),
          isSingle: isSingleRelease,
        ),
      ),
    );
  }

  void _share(String name) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: name));
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'copy_artist_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Copied',
        body: name,
        leading: const Icon(
          CupertinoIcons.link,
          color: Color(0xFFE11D48),
          size: 18,
        ),
      ),
    );
  }

  /// Bottom sheet with up to 50 songs (the stack's songs come first).
  void _showAllSongs(List<Track> list, String name) {
    HapticFeedback.selectionClick();
    final player = context.read<PlayerState>();
    DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        builder: (sheetCtx) => DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, sc) => BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(30)),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.6,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 36,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: ListenableBuilder(
                listenable: player,
                builder: (context, child) {
                  final cur = player.currentTrack?.id;
                  return CustomScrollView(
                    controller: sc,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            const SizedBox(height: 10),
                            Container(
                              width: 36,
                              height: 4.5,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(2.5),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Top Songs',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.5,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$name · ${list.length} ${list.length == 1 ? 'song' : 'songs'}',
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
                                  _Press(
                                    scale: 0.88,
                                    onTap: () => Navigator.of(sheetCtx).pop(),
                                    child: Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.white.withValues(alpha: 0.14),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.xmark,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 20),
                              height: 0.5,
                              color: AppColors.hairline,
                            ),
                          ],
                        ),
                      ),
                      SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) => _SongRow(
                          track: list[i],
                          current: cur == list[i].id,
                          playing: cur == list[i].id && player.isPlaying,
                          rightPad: 12,
                          onTap: () => _play(list, i),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: MediaQuery.paddingOf(sheetCtx).bottom + 24,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showAllSection({
    required String title,
    required String subtitle,
    required List<_ArtistSheetEntry> entries,
  }) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        builder: (sheetCtx) => DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, sc) => BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(30)),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.6,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 36,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
          child: CustomScrollView(
            controller: sc,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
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
                          _Press(
                            scale: 0.88,
                            onTap: () => Navigator.of(sheetCtx).pop(),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.xmark,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      height: 0.5,
                      color: AppColors.hairline,
                    ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: entries.length,
                itemBuilder: (_, i) {
                  final e = entries[i];
                  return _Press(
                    scale: 0.985,
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      e.onTap();
                    },
                    child: Container(
                      height: 64,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          SizedBox(
                            width: e.isVideo ? 72 : 48,
                            height: 48,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _Img(
                                  e.coverUrl,
                                  radius: e.circular ? 24 : 6,
                                  circular: e.circular,
                                ),
                                if (e.isVideo)
                                  Center(
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.55,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.play_fill,
                                        size: 11,
                                        color: Colors.white,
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
                                  e.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                if (e.subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    e.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const Icon(
                            CupertinoIcons.chevron_right,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(sheetCtx).bottom + 24,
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

  void _menu(String name, List<Track> songs, String img) {
    HapticFeedback.selectionClick();
    final following = LibraryStore.instance.isFollowing(name);
    final audience = _audienceLine;
    ZenDropdown.show<void>(
      context: context,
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
          title: following ? 'Unfollow Artist' : 'Follow Artist',
          icon: following
              ? CupertinoIcons.person_crop_circle_badge_checkmark
              : CupertinoIcons.person_crop_circle_badge_plus,
          onTap: () => LibraryStore.instance.toggleFollow(name, img),
        ),
        ZenDropdownItem(
          title: 'Add to Story',
          icon: CupertinoIcons.paperplane_fill,
          onTap: () {
            Navigator.of(context, rootNavigator: true).push(
              CupertinoPageRoute(
                builder: (_) => StoryPreviewScreen(
                  content: ArtistStoryContent(
                    artistName: name,
                    coverUrl: img,
                    audience: audience.isNotEmpty ? audience : null,
                    topTracks: songs,
                    albumCovers:
                        _artistProfile?.albums
                            .map((a) => a.coverUrl)
                            .where((u) => u.isNotEmpty)
                            .toList() ??
                        const [],
                  ),
                ),
              ),
            );
          },
        ),
        ZenDropdownItem(
          title: 'Copy Artist Link',
          icon: CupertinoIcons.link,
          onTap: () => _share(name),
        ),
      ],
    );
  }

  void _showArtistInfo(String name, String image, _ParsedBio bio) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context, useRootNavigator: true, isScrollControlled: true,
      backgroundColor: const Color(0xFF202024),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: SizedBox(height: MediaQuery.sizeOf(context).height * .74,
          child: Column(children: [
            const SizedBox(height: 12),
            Container(width: 34, height: 4, decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2))),
            Padding(padding: const EdgeInsets.all(18), child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700))),
            Expanded(child: SingleChildScrollView(child: Padding(padding: const EdgeInsets.only(bottom: 24),
              child: _AboutCard(imageUrl: image, statValue: _statValue, statLabel: _statLabel, bio: bio)))),
          ]),
        ),
      ),
    );
  }

  /* -------------------------- derived data ----------------------- */
  static String _stripUnit(String s) => s
      .replaceAll(
        RegExp(r'\s*monthly\s*(listeners|audience)?', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'\s*(listeners|audience)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*subscribers?', caseSensitive: false), '')
      .trim();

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

  double _nameSize(String n) {
    final len = n.length;
    if (len <= 12) return 36;
    if (len <= 20) return 32;
    if (len <= 32) return 28;
    return 24;
  }

  /* ----------------------------- build ---------------------------- */
  @override
  Widget build(BuildContext context) {
    // Playback position updates should not rebuild the artist's shelves.
    context.select<PlayerState, (String?, String?, bool)>((p) =>
        (p.currentTrack?.id, p.currentTrack?.artist, p.isPlaying));
    final player = context.read<PlayerState>();
    final width = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    final textScaler = MediaQuery.textScalerOf(context);

    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = TickerMode.valuesOf(context).enabled;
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
        : (_artistProfile?.name.isNotEmpty == true ? _artistProfile!.name : 'Artist');
    final namePainter = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          fontSize: _nameSize(name),
          height: 1.06,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.0,
        ),
      ),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: math.max(120.0, width - 40));
    // Stable geometry: artwork resolution must not move the controls under a finger.
    const playAreaH = 14.0 + 64.0 + 14.0;
    final footerH = namePainter.height + playAreaH;
    namePainter.dispose();
    final heroSpace = math.max(MediaQuery.paddingOf(context).top + 110,
      math.min(width * .93, screenH * .47));
    final heroH = heroSpace + footerH;
    final heroImgH = heroH;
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
    final own = _tracks.where((t) => t.artist.toLowerCase() == lower ||
        t.resolvedArtists.any((a) => a.name.toLowerCase() == lower)).toList();
    // Provider's artist-specific topSongs are authoritative. Generic search is not.
    final allSongs = _artistProfile != null ? _tracks : own;
    final audioSongs = allSongs
        .where((t) =>
            !t.isVideo &&
            !Track.detectIsVideo(t.title, t.album) &&
            t.album.toLowerCase() != 'music video')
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
        .map(
          (a) => _Release(
            a.title,
            a.coverUrl,
            browseId: a.browseId,
            year: a.year,
            type: 'Album',
          ),
        )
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
    int releaseYear(_Release r) => int.tryParse(
        RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(r.year)?.group(0) ?? '') ?? 0;
    _Release? latest;
    for (final release in releases) {
      if (latest == null || releaseYear(release) > releaseYear(latest)) latest = release;
    }
    final featuredRelease = latest;
    final profileVideos = _artistProfile?.musicVideos ?? const <Track>[];
    final extraVideos = _tracks
        .where((t) =>
            t.isVideo ||
            Track.detectIsVideo(t.title, t.album) ||
            t.album.toLowerCase() == 'music video')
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

    String resolveVideoYear(Track vt) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (_resolvedVideoYears.containsKey(cleanId) && _resolvedVideoYears[cleanId]!.isNotEmpty) {
        return _resolvedVideoYears[cleanId]!;
      }
      if (vt.year != null && RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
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

    final rawImg =
        _resolvedImage ??
        widget.imageUrl ??
        '';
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

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: _tint),
                duration: reduce ? Duration.zero : const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, color, __) {
                  final base = Color.lerp(color ?? _tint, const Color(0xFF101014), .25)!;
                  return Stack(children: [
                    _backdrop(base, heroH),
                    _heroArt(base, heroH, heroImgH, bannerImg, img, footerH),
                  ]);
                },
              ),
            ),
          ),
              NotificationListener<ScrollNotification>(
                onNotification: _onScrollNote,
                child: CustomScrollView(
                  controller: _sc,
                  physics: const BouncingScrollPhysics(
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    name,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: _nameSize(name),
                                      height: 1.06,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.0,
                                      shadows: [
                                        Shadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.48,
                                          ),
                                          blurRadius: 12,
                                        ),
                                      ],
                                    ),
                                  ),

                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          // Shuffle · Play · Follow
                          _Reveal(
                            delay: const Duration(milliseconds: 220),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (bio.text.isNotEmpty || _statValue.isNotEmpty)
                                    _ActionCircle(
                                      icon: CupertinoIcons.info_circle,
                                      onTap: () => _showArtistInfo(name, bannerImg.isNotEmpty ? bannerImg : img, bio),
                                    )
                                  else if (songs.isNotEmpty)
                                    _ActionCircle(
                                      icon: CupertinoIcons.shuffle,
                                      onTap: () => _play(songs, 0, shuffle: true),
                                    )
                                  else
                                    const SizedBox(width: 44),
                                  const SizedBox(width: 24),
                                  _PlayPill(
                                      enabled: songs.isNotEmpty || curIsArtist,
                                      isPlaying: isArtistPlaying,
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
                                  const SizedBox(width: 24),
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
                          const SizedBox(height: 14),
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
                            if (songs.isEmpty && featuredRelease == null && musicVideos.isEmpty &&
                                featuredPlaylists.isEmpty && related.isEmpty && bio.text.isEmpty && _statValue.isEmpty)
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
                                  subtitle: featuredRelease.year.isNotEmpty
                                      ? '${featuredRelease.type} · ${featuredRelease.year}'
                                      : featuredRelease.type,
                                  onTap: () => _openAlbum(featuredRelease),
                                ),
                              ],

                              if (stackSongs.isNotEmpty) ...[
                              _SecHeader(
                                'Top Songs',
                                onSeeAll: () => _showAllSongs(songs, name),
                              ),
                              _TopSongsStack(
                                songs: stackSongs,
                                curId: curTrack?.id,
                                isPlaying: player.isPlaying,
                                onPlay: (i) => _play(songs, i),
                              ),
                              ],

                              if (albums.isNotEmpty) ...[
                                _SecHeader(
                                  'Albums',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Albums',
                                    subtitle:
                                        '$name · ${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                                    entries: [
                                      for (final a in albums)
                                        _ArtistSheetEntry(
                                          title:
                                              MediaNormalizer.cleanAlbumTitle(
                                                a.title,
                                              ),
                                          subtitle: a.year.isNotEmpty
                                              ? a.year
                                              : 'Album',
                                          coverUrl: a.cover,
                                          onTap: () => _openAlbum(a),
                                        ),
                                    ],
                                  ),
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
                                _SecHeader(
                                  'Singles & EPs',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Singles & EPs',
                                    subtitle:
                                        '$name · ${singles.length} ${singles.length == 1 ? 'release' : 'releases'}',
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
                                  ),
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
                                _SecHeader(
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
                                _VideoShelf(
                                  key: const PageStorageKey('artist-videos'),
                                  count: videoTracks.length,
                                  builder: (i) => _VideoCard(track: videoTracks[i], fallbackYear: resolveVideoYear(videoTracks[i]), onTap: () => _play(videoTracks, i)),
                                ),
                              ],

                              if (featuredPlaylists.isNotEmpty) ...[
                                _SecHeader(
                                  'Featured On',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Featured On',
                                    subtitle: 'Playlists featuring $name',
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
                                  ),
                                ),
                                _Shelf(
                                  key: const PageStorageKey('artist-featuredPlaylists'),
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
                                          albumTitle:
                                              featuredPlaylists[i].title,
                                          artistName: name,
                                          coverUrl:
                                              featuredPlaylists[i].coverUrl,
                                          browseId:
                                              featuredPlaylists[i].browseId,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (related.isNotEmpty) ...[
                                _SecHeader(
                                  'Fans Might Also Like',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Fans Might Also Like',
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
                                  builder: (i) => _Cover(
                                    url: related[i].imageUrl,
                                    title: related[i].name,
                                    subtitle: 'Artist',
                                    circular: true,
                                    onTap: () => Navigator.push(
                                      context,
                                      ZenPageRoute(
                                        builder: (_) => ArtistScreen(
                                          artistName: related[i].name,
                                          browseId:
                                              (related[i].browseId != null &&
                                                  related[i]
                                                      .browseId!
                                                      .isNotEmpty)
                                              ? related[i].browseId
                                              : null,
                                          imageUrl:
                                              related[i].imageUrl.isNotEmpty
                                              ? related[i].imageUrl
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (bio.text.isNotEmpty ||
                                  _statValue.isNotEmpty) ...[
                                const _SecHeader('About'),
                                _AboutCard(
                                  imageUrl: bannerImg.isNotEmpty
                                      ? bannerImg
                                      : (img.isNotEmpty ? img : ''),
                                  statValue: _statValue,
                                  statLabel: _statLabel,
                                  bio: bio,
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
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DynamicIslandHeader(
                  title: name,
                  showBack: true,
                  scrollController: _sc,
                  revealOffset: heroSpace - 40,
                  onBack: () => Navigator.pop(context),
                  onMore: () => _menu(name, songs, img),
                ),
              ),
        ],
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  /// Fixed artist-derived surface: darkens with scroll without a black seam.
  Widget _backdrop(Color base, double heroH) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sc,
      builder: (_, __) {
        final progress = (_offset / math.max(1.0, heroH)).clamp(0.0, 1.0).toDouble();
        final top = Color.lerp(base, const Color(0xFF101014), progress * .35)!;
        final bottom = Color.lerp(base, const Color(0xFF101014), .55 + progress * .18)!;
        return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [top, Color.lerp(top, bottom, .42)!, bottom],
          stops: const [0, .53, 1],
        )));
      },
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
    final quickPreviewUrl = (widget.imageUrl != null &&
            widget.imageUrl!.isNotEmpty &&
            widget.imageUrl != banner)
        ? widget.imageUrl!
        : ((avatar.isNotEmpty && avatar != banner) ? avatar : '');

    final Widget imageWidget;
    if (banner.isEmpty) {
      imageWidget = quickPreviewUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: quickPreviewUrl,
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

    final media = RepaintBoundary(
      child: Transform.scale(
        scaleX: 1.0, // strictly 1.0: zero horizontal zoom or side-crop
        scaleY: 1.0, // strictly 1.0: zero top/bottom cut
        alignment: Alignment.center,
        child: imageWidget,
      ),
    );

    return SizedBox(
      height: heroH,
      width: double.infinity,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0, .73, 1],
        ).createShader(bounds),
        child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -5,
            left: -5,
            right: -5,
            height: heroImgH + 10,
            child: AnimatedBuilder(
              animation: Listenable.merge([_live, _tilt]),
              child: media,
              builder: (_, child) {
                final a = _live.value * math.pi;
                final t = _tilt.value;
                final d = !_animatedCover;
                final dx = _reduceMotion ? 0.0 : (d ? math.cos(a) * 3 : 0.0) - t.dx * 4;
                final dy = _reduceMotion ? 0.0 : (d ? math.cos(2 * a) * 1.5 : 0.0) + t.dy * 2;
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: child,
                );
              },
            ),
          ),
          // status-bar scrim
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 80,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),
          // Tint the lower portrait; the mask dissolves it into the page surface.
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: footerH + 44.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    base.withValues(alpha: 0.30),
                    base.withValues(alpha: 0.62),
                    base.withValues(alpha: 0.90),
                    base,
                  ],
                  stops: const [0.0, 0.26, 0.54, 0.80, 1.0],
                ),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  /// Scrolling gradually blurs the image, pushes it back (parallax + soft
  /// zoom) and dissolves it into the backdrop. Pulling down stretches it.
  Widget _heroArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: heroH,
      child: ClipRect(
        child: AnimatedBuilder(
            animation: _sc,
            child: RepaintBoundary(
              child: _fullArt(base, heroH, heroImgH, banner, avatar, footerH),
            ),
            builder: (_, child) {
              final o = _offset;
              final p = (o / (heroImgH * 0.7)).clamp(0.0, 1.0).toDouble();
              if (p >= 1) return const SizedBox.shrink();
              final e = Curves.easeInOut.transform(p);
              final sigma = _reduceMotion ? 0.0 : e * 18;
              final over = o < 0 ? -o : 0.0;
              final scale = 1.0 + (_reduceMotion ? 0.0 : (over / (heroImgH * 1.8)).clamp(0.0, .22).toDouble());

              Widget w = child!;
              if (sigma > 0.4) {
                w = ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: sigma,
                    sigmaY: sigma,
                    tileMode: TileMode.clamp,
                  ),
                  child: w,
                );
              }
              w = Transform.scale(
                scale: scale,
                alignment: Alignment.topCenter,
                child: w,
              );
              w = Transform.translate(
                offset: Offset(0, o > 0 ? -o * 0.45 : 0),
                child: w,
              );

              // Dissolve toward the artist colour instead of a black panel.
              final blackCover = ((o - (heroImgH * 0.4)) / (heroImgH * 0.5))
                  .clamp(0.0, 1.0)
                  .toDouble();
              if (blackCover > 0.0) {
                w = Stack(
                  fit: StackFit.expand,
                  children: [
                    w,
                    ColoredBox(
                      color: base.withValues(alpha: blackCover),
                    ),
                  ],
                );
              }
              return Opacity(opacity: 1 - Curves.easeInOut.transform(p), child: w);
            },
          ),
      ),
    );
  }
}

```

---

## 2. `mobile/lib/views/shell_screen.dart` — REPLACE

```dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show TickerCanceled;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../design_system/widgets/reference_music_dock.dart';
import '../models/artist_ref.dart';
import '../design_system/widgets/apple_glass.dart';
import '../design_system/zen.dart';
import '../models/track.dart';
import '../services/album_resolver.dart';
import '../services/dock_visibility.dart';
import '../services/player_state.dart';
import '../services/room_deep_links.dart';
import '../services/search_nav.dart';
import '../services/update_service.dart';
import '../services/system_notification_service.dart';
import 'insights/insights_screen.dart';
import '../features/playlists/domain/playlist_models.dart';
import '../features/replay/presentation/v2/replay_host_adapter.dart';
import '../features/replay/data/replay_journal_reader.dart';
import '../utils/media_normalizer.dart';
import 'details/album_screen.dart';
import 'details/artist_screen.dart';
import '../atlas/atlas.dart';
import 'device/device_screen.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'player/player_shell.dart';
import 'search/search_screen.dart';
import 'room_together/room_together_screen.dart';

/// AppShell: 4 tabs, an Apple Music style liquid-glass dock (slide-to-switch lens +
/// round search button) and the persistent morphing PlayerShell whose mini player
/// floats as a glass pill right above the dock.
/// Scope allowing descendant sheets and modals to open pages inside the active tab navigator
/// without covering or hiding the bottom dock and mini player.
class ShellNavigationScope extends InheritedWidget {
  const ShellNavigationScope({
    super.key,
    required this.openInActiveTab,
    required this.closePlayerSheet,
    required super.child,
  });

  final void Function(Widget page) openInActiveTab;
  final VoidCallback closePlayerSheet;

  static void Function(Widget page)? _activeOpenInTab;

  static ShellNavigationScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellNavigationScope>();

  /// Opens [page] inside the currently active tab navigator, even when called
  /// from a root-navigator modal/sheet or overlay above [ShellScreen].
  static bool openPage(BuildContext context, Widget page) {
    final scope = of(context);
    if (scope != null) {
      scope.openInActiveTab(page);
      return true;
    }
    final active = _activeOpenInTab;
    if (active != null) {
      active(page);
      return true;
    }
    return false;
  }

  @override
  bool updateShouldNotify(ShellNavigationScope oldWidget) => false;
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _TabRouteObserver extends NavigatorObserver {
  _TabRouteObserver(this.onDepthChanged);
  final ValueChanged<int> onDepthChanged;
  int _depth = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null) {
      _depth++;
      onDepthChanged(_depth);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute != null) {
      _depth = math.max(0, _depth - 1);
      if (previousRoute.isFirst) {
        _depth = 0;
      }
      onDepthChanged(_depth);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _depth = math.max(0, _depth - 1);
    if (previousRoute?.isFirst == true) {
      _depth = 0;
    }
    onDepthChanged(_depth);
  }
}

class _ShellScreenState extends State<ShellScreen>
    with SingleTickerProviderStateMixin {
  // Floating dock geometry (Apple Music: 54pt glass pill + round search).
  static const double _navHeight = 54;
  static const double _navMargin = 8; // minimal bottom gap above gesture pill
  static const double _miniGap = 6; // distance between mini player and dock

  // Local appearance preference; classic is the default for existing users.
  static const _dockStyleKey = 'zenify_reference_music_dock';
  bool _referenceDock = false;
  bool _dockStyleTouched = false;
  bool _artistHandoff = false;

  Future<void> _loadDockStyle() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _dockStyleTouched) return;
      setState(() => _referenceDock = prefs.getBool(_dockStyleKey) ?? false);
    } catch (_) { /* Keep the original dock when preferences are unavailable. */ }
  }

  Future<void> _chooseDockStyle() async {
    HapticFeedback.selectionClick();
    final choice = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      backgroundColor: const Color(0xFF202024),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 34, height: 4, decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 18),
          const Text('Navigation appearance', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('Choose your bottom dock. Your player and destinations stay the same.', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          for (final style in [false, true])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(style ? CupertinoIcons.music_note_list : Icons.grid_view_rounded, color: Colors.white),
              title: Text(style ? 'Music Glass' : 'Zenify Classic', style: const TextStyle(color: Colors.white)),
              subtitle: Text(style ? 'Floating unified tab bar' : 'Original morphing dock', style: const TextStyle(color: Colors.white70)),
              trailing: style == _referenceDock ? const Icon(Icons.check_circle, color: Color(0xFF0A84FF)) : null,
              onTap: () => Navigator.of(sheetContext).pop(style),
            ),
        ]),
      )),
    );
    if (!mounted || choice == null) return;
    _dockStyleTouched = true;
    if (choice != _referenceDock) {
      // Animate the existing geometry back before selecting the non-collapsing style.
      if (choice && _dockController.value < 1) {
        try {
          await _dockController.animateTo(1, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic).orCancel;
        } on TickerCanceled {
          if (!mounted) return;
        }
        if (!mounted) return;
      }
      setState(() => _referenceDock = choice);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_dockStyleKey, choice);
    } catch (_) { /* The in-session selection remains usable. */ }
  }

  void _onPlayerVisibilityChanged() {
    if (!PlayerShell.isPlayerOpenNotifier.value && _artistHandoff && mounted) {
      setState(() => _artistHandoff = false);
    }
  }

  int _currentIndex = 0;
  int _prevIndex = 0; // tab to return to when "back" is tapped
  late final AnimationController _dockController;
  final List<int> _tabDepths = [0, 0, 0, 0];
  final List<int> _tabHistory = [];
  DateTime? _lastBackPress;
  final GlobalKey<PlayerShellState> _playerShellKey =
      GlobalKey<PlayerShellState>();
  StreamSubscription<String>? _notifSub;

  final List<GlobalKey<NavigatorState>> _navKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  late final List<Widget> _tabNavigators = [
    _buildTabNav(0, const HomeScreen()),
    _buildTabNav(1, const DeviceScreen()),
    _buildTabNav(2, const LibraryScreen()),
    _buildTabNav(3, SearchScreen(onBack: _onSearchBack)),
  ];

  void _onDockSelect(int i) {
    if (i == 3) {
      if (_currentIndex != 3) {
        _prevIndex = _currentIndex;
        // Coming to search from another page: reset search stack to default page
        if (_navKeys[3].currentState?.canPop() ?? false) {
          _navKeys[3].currentState?.popUntil((r) => r.isFirst);
        }
        SearchNav.phase.value = SearchPhase.off;
        _select(3);
      } else {
        // User is ALREADY on the Search tab:
        // 1. If deep in a pushed subpage (artist, album, etc.), pop back to default landing page
        if (_navKeys[3].currentState?.canPop() ?? false) {
          _navKeys[3].currentState?.popUntil((r) => r.isFirst);
          SearchNav.phase.value = SearchPhase.off;
          ZenHaptics.light();
          return;
        }
        // 2. Toggle between typing search mode and default landing page
        if (SearchNav.phase.value == SearchPhase.typing) {
          SearchNav.phase.value = SearchPhase.off;
        } else {
          SearchNav.phase.value = SearchPhase.typing;
        }
        ZenHaptics.light();
      }
    } else {
      // Switching to other tabs: reset search stack so returning later shows default page
      if (_currentIndex == 3 || (_navKeys[3].currentState?.canPop() ?? false)) {
        _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
      _select(i);
    }
  }

  void _onSearchBack() {
    if (_navKeys[3].currentState?.canPop() ?? false) {
      _navKeys[3].currentState?.popUntil((r) => r.isFirst);
    }
    SearchNav.phase.value = SearchPhase.off;
    _select(_prevIndex);
  }

  @override
  void initState() {
    super.initState();
    ShellNavigationScope._activeOpenInTab = _openInActiveTab;
    PlayerShell.isPlayerOpenNotifier.addListener(_onPlayerVisibilityChanged);
    unawaited(_loadDockStyle());
    _dockController = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 320),
    );
    RoomDeepLinks.instance.addListener(_onRoomDeepLink);
    RoomDeepLinks.instance.start().then((_) {
      if (mounted) _onRoomDeepLink();
    });

    _notifSub = SystemNotificationService.instance.onDeepLinkOpened
        .listen(_handleNotificationDeepLink);

    // Automatic background update verification & smart engagement checks
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final info = await UpdateService.instance.checkForUpdate(silent: true);
      if (!mounted) return;
      if (info != null &&
          info.hasUpdate &&
          !UpdateService.instance.hasDismissedPrompt) {
        UpdateService.instance.showUpdateSheet(context, info);
      }

      _runPeriodicEngagementChecks();
    });
  }

  void _handleNotificationDeepLink(String uri) {
    if (!mounted) return;
    final u = uri.trim();
    if (u == 'zenify://atlas') {
      _openInActiveTab(const AtlasScreen());
      SystemNotificationService.instance.recordAtlasVisit();
    } else if (u == 'zenify://replay' || u.startsWith('zenify://match/')) {
      _openInActiveTab(const InsightsScreen());
      SystemNotificationService.instance.recordReplayVisit();
    } else if (u.startsWith('zenify://gift/')) {
      final token = u.substring('zenify://gift/'.length).split('?').first.trim();
      if (token.isNotEmpty) {
        final host = AppReplayHost(playerState: context.read<PlayerState>());
        host.fetchGift(token).then((gift) {
          if (!mounted || gift == null) return;
          host.playTracks(
            [
              PlaylistTrack(
                trackId: gift.trackId,
                title: gift.title,
                artist: gift.artist,
                album: '',
                coverUrl: gift.coverUrl,
                durationSec: 210,
              ),
            ],
            title: 'Gift from ${gift.senderName}',
          );
          IslandNotifier.instance.show(
            IslandNotification(
              id: 'gift_$token',
              title: 'Gift from ${gift.senderName}',
              body: gift.note.isNotEmpty ? '${gift.title} — "${gift.note}"' : gift.title,
              leading: const Icon(CupertinoIcons.gift_fill, color: Color(0xFFE9C46A), size: 18),
            ),
          );
        });
      }
    } else if (u == 'zenify://update') {
      UpdateService.instance.checkForUpdate(silent: false).then((info) {
        if (mounted && info != null && info.hasUpdate) {
          UpdateService.instance.showUpdateSheet(context, info);
        }
      });
    } else if (u == 'zenify://downloads') {
      _select(2); // Library tab
    } else if (u.startsWith('zenify://room/')) {
      _openInActiveTab(const RoomTogetherScreen());
    }
  }

  Future<void> _runPeriodicEngagementChecks() async {
    await Future.delayed(const Duration(seconds: 4));
    if (!mounted) return;

    // 1. App Update system notification check
    final info = UpdateService.instance.availableUpdate;
    if (info != null && info.hasUpdate) {
      await SystemNotificationService.instance.notifyAppUpdate(
        latestVersion: info.latestVersion,
        releaseNotes: info.releaseNotes,
      );
    }

    if (!mounted) return;

    // 2. Unexplored Music Atlas discovery check
    await SystemNotificationService.instance.notifyAtlasDiscovery();

    if (!mounted) return;

    // 3. Replay Insights & Sunday Digest check
    try {
      final events = await ReplayJournalReader.readAll();
      final totalMins = events.fold<int>(
        0,
        (sum, e) => sum + (e.listenedMs ~/ 60000),
      );
      await SystemNotificationService.instance.notifyReplayInsights(
        totalMinutes: totalMins,
      );
      await SystemNotificationService.instance.notifySundayDigest(
        hours: totalMins / 60.0,
      );
    } catch (_) {}
  }

  void _onRoomDeepLink() {
    if (RoomDeepLinks.instance.pending == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || RoomDeepLinks.instance.pending == null) return;
      _openInActiveTab(const RoomTogetherScreen());
    });
  }

  @override
  void dispose() {
    if (identical(ShellNavigationScope._activeOpenInTab, _openInActiveTab)) {
      ShellNavigationScope._activeOpenInTab = null;
    }
    PlayerShell.isPlayerOpenNotifier.removeListener(_onPlayerVisibilityChanged);
    _notifSub?.cancel();
    RoomDeepLinks.instance.removeListener(_onRoomDeepLink);
    _dockController.dispose();
    super.dispose();
  }

  void _onTabDepthChanged(int tabIndex, int depth) {
    _tabDepths[tabIndex] = depth;
    // Keep bottom navigation dock persistent across all pages and tabs.
    if (depth == 0) {
      DockVisibility.reset();
      _dockController.stop();
      _dockController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      if (mounted) setState(() {});
    } else {
      if (!_artistHandoff && _dockController.value != 1.0) {
        _dockController.value = 1.0;
      }
    }
  }

  Widget _buildTabNav(int index, Widget root) {
    return Navigator(
      key: _navKeys[index],
      observers: [_TabRouteObserver((d) => _onTabDepthChanged(index, d))],
      onGenerateRoute: (settings) =>
          ZenPageRoute(builder: (_) => root, settings: settings),
    );
  }

  void _openInActiveTab(Widget page) {
    // Pop any root modals/dialogs stacked above ShellScreen so the active tab is visible.
    final rootRoute = ModalRoute.of(context);
    final rootNav = Navigator.of(context, rootNavigator: true);
    if (rootRoute != null && !rootRoute.isCurrent) {
      rootNav.popUntil((r) => r == rootRoute || r.isFirst);
    }
    DockVisibility.reset();
    final player = _playerShellKey.currentState;
    final artistHandoff = page is ArtistScreen && (player?.isOpen ?? false);
    if (artistHandoff && PlayerShell.isPlayerOpenNotifier.value && !_artistHandoff && mounted) {
      setState(() => _artistHandoff = true);
    }
    // Mount the destination behind the player; its route can animate during the cover flight.
    if (_dockController.value != 1.0) {
      _dockController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    _navKeys[_currentIndex].currentState?.push(
      ZenPageRoute(builder: (_) => page,
        pageType: artistHandoff ? ZenPageType.fade : null),
    );
    if (player != null && player.isOpen) player.closeSheet(artistHandoff: artistHandoff);
  }

  void _select(int index) {
    if (index == _currentIndex) {
      ZenHaptics.light();
      if (_navKeys[index].currentState?.canPop() ?? false) {
        _navKeys[index].currentState?.popUntil((r) => r.isFirst);
      }
      if (index == 3) {
        SearchNav.phase.value = SearchPhase.off;
      }
      DockVisibility.reset();
      if (_dockController.value != 1.0) {
        _dockController.value = 1.0;
      }
      return;
    }
    // If leaving search tab to another tab, reset search navigator to default
    if (_currentIndex == 3 && (_navKeys[3].currentState?.canPop() ?? false)) {
      _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      SearchNav.phase.value = SearchPhase.off;
    }
    // If switching to search tab, ensure it is at default root page
    if (index == 3) {
      if (_navKeys[3].currentState?.canPop() ?? false) {
        _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _tabHistory.remove(_currentIndex);
    _tabHistory.add(_currentIndex);
    setState(() => _currentIndex = index);
    if (index == 1) {
      SystemNotificationService.instance.recordAtlasVisit();
    }
    DockVisibility.reset();
    if (_dockController.value != 1.0) {
      _dockController.value = 1.0;
    }
  }

  Future<void> _handleBack() async {
    // 0. Full player sheet (or a sub-panel like lyrics/queue) closes first.
    final player = _playerShellKey.currentState;
    if (player != null && player.isOpen) {
      if (player.isPanelOpen) {
        player.closePanel();
      } else {
        player.closeSheet();
      }
      return;
    }

    // 1. Pop nested subpages in the active tab.
    final currentNav = _navKeys[_currentIndex].currentState;
    if (currentNav != null && currentNav.canPop()) {
      currentNav.maybePop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (currentNav.canPop() == false)) {
          DockVisibility.reset();
          _dockController.stop();
          _dockController.animateTo(
            1.0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
          setState(() {});
        }
      });
      return;
    }

    // If on search tab and typing search is active, dismiss it back to default page.
    if (_currentIndex == 3 && SearchNav.phase.value == SearchPhase.typing) {
      SearchNav.phase.value = SearchPhase.off;
      return;
    }

    // 2. When end of inner navigation stack is reached, navigate back to the Home page.
    // The app should ONLY consider exiting when the user is already on the Home page.
    if (_currentIndex != 0) {
      _tabHistory.clear();
      _select(0);
      return;
    }

    // 3. User is already on the Home page at root: double-back-to-exit guard.
    final now = DateTime.now();
    if (_lastBackPress == null ||
        now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      ZenHaptics.light();

      final scaffoldMessenger = ScaffoldMessenger.of(context);
      scaffoldMessenger.hideCurrentSnackBar();

      final safeBottom = MediaQuery.paddingOf(context).bottom;
      final hasTrack = context.read<PlayerState>().currentTrack != null;
      // Position snackbar cleanly above the MiniPlayer + bottom dock clearance without overlapping
      final bottomMargin = hasTrack
          ? (safeBottom + _navHeight + _navMargin + _miniGap + 60.0 + 14.0)
          : (safeBottom + _navHeight + _navMargin + 16.0);

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: const Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.arrow_uturn_left,
                size: 14,
                color: Color(0xFFE11D48),
              ),
              SizedBox(width: 8),
              Text(
                'Press back again to exit the app.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xE618181B),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.8,
            ),
          ),
          margin: EdgeInsets.fromLTRB(28, 0, 28, bottomMargin),
        ),
      );
      return;
    }

    // 4. Confirmed double-back exit: stop playback immediately, clear background service & exit.
    try {
      final playerState = context.read<PlayerState>();
      await playerState.stopAndCleanForExit();
    } catch (_) {}
    try {
      await SystemNavigator.pop();
    } catch (_) {}
    exit(0);
  }

  void _goToArtist(dynamic trackOrArtist) {
    final Track? t = trackOrArtist is Track ? trackOrArtist : null;
    final ArtistRef? ref = trackOrArtist is ArtistRef ? trackOrArtist :
        (t != null && t.artists.isNotEmpty ? t.artists.first :
          (t != null && t.resolvedArtists.isNotEmpty ? t.resolvedArtists.first : null));
    final String raw = ref?.name ?? (t != null
        ? (t.artistNames.isNotEmpty ? t.artistNames.first : t.artist)
        : (trackOrArtist is String ? trackOrArtist : trackOrArtist?.artist?.toString() ?? ''));
    final clean = MediaNormalizer.cleanArtistName(raw);
    final split = MediaNormalizer.splitArtistNames(clean);
    final artist = split.isNotEmpty ? split.first : clean;
    final String? browseId = ref != null && ref.id.startsWith('UC') ? ref.id : null;
    if (artist.isNotEmpty && artist != 'Unknown Artist') {
      _openInActiveTab(
        ArtistScreen(
          artistName: artist,
          browseId: browseId,
          imageUrl: ref?.imageUrl,
        ),
      );
    }
  }

  void _goToAlbum(dynamic track) {
    final Track? t = track is Track ? track : null;
    final bool isVideoTrack = (t != null && (t.isVideo || Track.detectIsVideo(t.title, t.album) || t.album.toLowerCase() == 'music video')) ||
        (track != null && Track.detectIsVideo(track.title?.toString() ?? '', track.album?.toString() ?? ''));

    final String rawTitle;
    final dynamic rawArtist;
    final String? cover;
    if (t != null) {
      rawTitle = isVideoTrack
          ? t.title
          : ((t.album.isNotEmpty && t.album != 'Single') ? t.album : t.title);
      rawArtist = t.artist;
      cover = t.coverUrl;
    } else {
      final a = track?.album?.toString();
      final trTitle = track?.title?.toString() ?? 'Album';
      rawTitle = isVideoTrack
          ? trTitle
          : ((a != null && a.isNotEmpty && a != 'Single') ? a : trTitle);
      rawArtist = track?.artist;
      cover = track?.coverUrl?.toString();
    }
    final title = isVideoTrack ? MediaNormalizer.cleanTitle(rawTitle) : MediaNormalizer.cleanAlbumTitle(rawTitle);
    final artist = MediaNormalizer.formatArtists(rawArtist);

    // Video songs NEVER redirect to albums — always open the Video Singles page.
    if (isVideoTrack) {
      final vidTrack = (t ??
              Track(
                id: track?.id?.toString() ?? '',
                title: title,
                artist: artist,
                coverUrl: cover ?? '',
                album: 'Music Video',
                isVideo: true,
              ))
          .copyWith(isVideo: true);
      _openInActiveTab(
        AlbumScreen(
          albumTitle: vidTrack.title,
          artistName: vidTrack.artist,
          coverUrl: vidTrack.coverUrl,
          browseId: null,
          initialTracks: [vidTrack],
          isVideo: true,
          isSingle: true,
        ),
      );
      return;
    }

    // A song's album browseId MUST be a real album ID, NEVER a playlist/radio ID.
    final albumBrowseId = AlbumResolver.sanitizeAlbumBrowseId(t?.albumBrowseId);
    final isSingle =
        albumBrowseId == null && AlbumResolver.isSingleReleaseTitle(rawTitle);

    _openInActiveTab(
      AlbumScreen(
        albumTitle: title,
        artistName: artist,
        coverUrl: cover,
        browseId: albumBrowseId,
        initialTracks: t != null ? [t] : null,
        isSingle: isSingle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final hasTrack = context.select<PlayerState, bool>(
      (p) => p.currentTrack != null,
    );

    return ShellNavigationScope(
      openInActiveTab: _openInActiveTab,
      closePlayerSheet: () {
        final player = _playerShellKey.currentState;
        if (player != null && player.isOpen) {
          player.closeSheet();
        }
      },
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _handleBack();
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          extendBody: true,
          backgroundColor: Zen.bg,
          body: ValueListenableBuilder<bool>(
            valueListenable: DockVisibility.hideNavDockNotifier,
            builder: (context, hideDocks, _) {
              return AnimatedBuilder(
                animation: _dockController,
                builder: (context, _) {
                  final dockProgress = hasTrack && !_referenceDock ? _dockController.value : 1.0;
                  // Interpolate mini player bottom:
                  // At dockProgress == 1.0 (resting): _navHeight + _navMargin + _miniGap
                  // At dockProgress == 0.0 (three-dock): _navMargin (flush with left and right docks)
                  final miniBottom = ui.lerpDouble(
                    _navMargin,
                    _navHeight + _navMargin + _miniGap,
                    dockProgress,
                  )!;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. Tab views with intelligent scroll awareness & persistent nested Navigators.
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            // Ignore horizontal lists (albums, artists, pills, shelves, filter tabs)
                            if (notification.metrics.axis != Axis.vertical) {
                              return false;
                            }

                            if (_referenceDock || _artistHandoff) return false;
                            final player = _playerShellKey.currentState;
                            if (player != null && player.isOpen) return false;

                            // Always restore dock near the top of the page
                            if (notification.metrics.pixels <= 15) {
                              if (_dockController.value < 1.0 &&
                                  !_dockController.isAnimating) {
                                _dockController.animateTo(
                                  1.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                );
                              }
                              return false;
                            }

                            if (notification is ScrollUpdateNotification) {
                              final delta = notification.scrollDelta ?? 0.0;
                              if (delta > 1.5 &&
                                  notification.metrics.pixels > 20) {
                                // User is scrolling down: immediately morph into three-dock island layout
                                if (_dockController.value > 0.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              } else if (delta < -3.0) {
                                // User scrolls up: restore to resting dock + floating mini player
                                if (_dockController.value < 1.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    1.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              }
                            } else if (notification is UserScrollNotification) {
                              if (notification.direction ==
                                      ScrollDirection.reverse &&
                                  notification.metrics.pixels > 20) {
                                if (_dockController.value > 0.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              } else if (notification.direction ==
                                  ScrollDirection.forward) {
                                if (_dockController.value < 1.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    1.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              }
                            }
                            return false;
                          },
                          child: ValueListenableBuilder<bool>(
                            valueListenable: PlayerShell.isPlayerOpenNotifier,
                            builder: (_, isPlayerOpen, child) => IgnorePointer(
                              ignoring: isPlayerOpen,
                              child: TickerMode(
                                enabled: !isPlayerOpen || _artistHandoff,
                                child: child!,
                              ),
                            ),
                            child: _AnimatedTabStack(
                              index: _currentIndex,
                              children: _tabNavigators,
                            ),
                          ),
                        ),
                      ),

                      // 2. Apple Music style glass dock (morphs between full tabs and squircle explore + search buttons).
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: safeBottom + _navMargin,
                        child: AnimatedSlide(
                          offset: hideDocks
                              ? const Offset(0, 3.0)
                              : Offset.zero,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeInOutCubic,
                          child: AnimatedOpacity(
                            opacity: hideDocks ? 0.0 : 1.0,
                            duration: const Duration(milliseconds: 200),
                            child: RepaintBoundary(
                              child: ValueListenableBuilder<double>(
                                valueListenable: PlayerShell.sheetProgress,
                                child: ValueListenableBuilder<SearchPhase>(
                                  valueListenable: SearchNav.phase,
                                  builder: (_, phase, _) => GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onLongPress: _chooseDockStyle,
                                    child: _referenceDock
                                      ? ReferenceMusicDock(height: _navHeight, index: _currentIndex, onSelect: _onDockSelect)
                                      : AppleDock(
                                    height: _navHeight,
                                    index: _currentIndex,
                                    searchExpanded: false,
                                    dockProgress: dockProgress,
                                    onSelect: _onDockSelect,
                                    onBack: _onSearchBack,
                                    onSearchTap: () {
                                      if (SearchNav.phase.value ==
                                          SearchPhase.typing) {
                                        SearchNav.phase.value = SearchPhase.off;
                                      } else {
                                        SearchNav.phase.value =
                                            SearchPhase.typing;
                                      }
                                    },
                                    onRestoreDockTap: () {
                                      _dockController.animateTo(
                                        1.0,
                                        duration: const Duration(
                                          milliseconds: 280,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      );
                                    },
                                  ),
                                  ),
                                ),
                                builder: (_, p, child) {
                                  final k = Curves.easeOut.transform(
                                    (p / 0.2).clamp(0.0, 1.0),
                                  );
                                  return IgnorePointer(
                                    ignoring: hideDocks || k > 0.5,
                                    child: Opacity(
                                      opacity: 1 - k,
                                      child: Transform.translate(
                                        offset: Offset(0, 90 * k),
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 3. Morphing PlayerShell (mini player pill morphs into center island).
                      Positioned.fill(
                        child: ValueListenableBuilder<bool>(
                          valueListenable:
                              DockVisibility.hideMiniPlayerNotifier,
                          builder: (_, hideMini, _) => PlayerShell(
                            key: _playerShellKey,
                            hideMini: hideMini,
                            dockProgress: dockProgress,
                            miniBottomOffset: miniBottom,
                            onGoToArtist: _goToArtist,
                            onGoToAlbum: _goToAlbum,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Keeps state and scroll position of all tabs while smoothly animating
/// tab switches with an Apple-style subtle direction-aware fluid spring and fade.
class _AnimatedTabStack extends StatefulWidget {
  const _AnimatedTabStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_AnimatedTabStack> createState() => _AnimatedTabStackState();
}

class _AnimatedTabStackState extends State<_AnimatedTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _prevIndex = 0;

  @override
  void initState() {
    super.initState();
    _prevIndex = widget.index;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(_AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _prevIndex = oldWidget.index;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isForward = widget.index >= _prevIndex;
    final double slideSign = isForward ? 1.0 : -1.0;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        final double slideOffset = (1.0 - t) * 0.025 * slideSign;

        final double opacity = t.clamp(0.0, 1.0);
        final Widget childWidget = FractionalTranslation(
          translation: Offset(slideOffset, 0),
          child: Transform.scale(
            scale: 0.992 + 0.008 * t,
            alignment: Alignment.center,
            child: child,
          ),
        );
        if (opacity >= 0.999) return childWidget;
        return Opacity(
          opacity: opacity,
          child: childWidget,
        );
      },
      child: IndexedStack(
        index: widget.index,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            DockActiveTabScope(
              isActive: i == widget.index,
              child: TickerMode(
                enabled: i == widget.index,
                child: widget.children[i],
              ),
            ),
        ],
      ),
    );
  }
}

```

---

## 3. `mobile/lib/views/player/player_shell.dart` — REPLACE

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/zen.dart' hide SpringCurve;
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/scrubber_slider.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/player_state.dart';
import '../../services/queue_state.dart';
import '../../services/settings_service.dart';
import '../lyrics/lyrics_sheet.dart';
import 'bleed_artwork.dart';
import 'player_kit.dart';
import 'queue_panel.dart';
import 'studio_fx_sheet.dart';
import 'xfade_layer.dart';
import '../../services/crossfade_controller.dart';
import '../details/artist_screen.dart';
import '../../design_system/widgets/interactive_artists_text.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/library_store.dart';
import '../../services/lyrics_sync_service.dart';
import '../../services/media_router.dart';
import '../../utils/media_normalizer.dart';
import '../shell_screen.dart' show ShellNavigationScope;

const double _kPaused = 0.86; // artwork shrink while paused
// Mini player geometry. [full] = normal pill, [compact] = narrow pill that
// sits beside the dock. Art inset is always (height - art) / 2 = 8, so the
// cover is evenly spaced from the left, top and bottom of the pill.
const double _kMiniH = 54;
const double _kMiniArt = 38;
const double _kMiniSide = 16;
const double _kMiniHCompact = 50;
const double _kMiniArtCompact = 34;
const double _kMiniSideCompact = 76;
const double _kMiniGap = 12; // between cover and text
const double _kMiniBtn = 44; // play / next hit area

/// Single source of truth for the mini pill. The pill AND the flying cover
/// read these numbers, so the cover always lands exactly in the pill's art slot.
class _MiniGeo {
  _MiniGeo(this.dp, this.bottom)
    : side = lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!,
      h = lerpDouble(_kMiniHCompact, _kMiniH, dp)!,
      art = lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!;
  final double dp;
  final double bottom; // distance from screen bottom to the pill bottom
  final double side; // left / right margin of the pill
  final double h;
  final double art;
  double get insetTop => (h - art) / 2;
  double get insetLeft => lerpDouble(10.0, 14.0, dp)!;
  double get inset => insetTop;

  // landscape: wide thumb (capped); portrait / square: square slot, content is cropped
  double artW(double ar) => ar > 1.08 ? math.min(art * ar, art * 1.8) : art;
  Rect artRect(Size size, [double ar = 1.0]) => Rect.fromLTWH(
    side + insetLeft,
    size.height - bottom - h + insetTop,
    artW(ar),
    art,
  );
}

class _WindowClipper extends CustomClipper<RRect> {
  _WindowClipper(this.window, this.radius);
  final Size window; // in the cover's LOCAL (pre-scale) coordinates
  final double radius;
  @override
  RRect getClip(Size box) {
    final w = math.min(box.width, window.width);
    final h = math.min(box.height, window.height);
    final maxR = math.min(w, h) / 2;
    return RRect.fromRectAndRadius(
      Rect.fromCenter(center: box.center(Offset.zero), width: w, height: h),
      Radius.circular(math.min(radius, maxR)),
    );
  }

  @override
  bool shouldReclip(_WindowClipper o) =>
      o.window != window || o.radius != radius;
}

double _clampAr(double ar) => ar.clamp(9 / 22, 22 / 9).toDouble();

/// Rotation morph start: same offset from the screen centre, size unchanged.
Rect _mapRect(Rect r, Size from, Size to) {
  if (from.isEmpty || to.isEmpty) return r;
  return Rect.fromCenter(
    center: to.center(Offset.zero) + (r.center - from.center(Offset.zero)),
    width: r.width,
    height: r.height,
  );
}

enum _Slot { meta, seek, transport, volume, tools, body }

class _SlotPose {
  const _SlotPose(this.u0, this.u1, this.s0);
  final Offset u0; // old centre, relative to the OLD screen centre
  final Offset u1; // new centre, relative to the NEW screen centre
  final double s0; // old size / new size
}

/// Approximate slot rects of the audio layouts (same numbers as
/// `_sheetColumn` / `_landscapeContent`). Only the START pose uses these,
/// so a few px of error never show: the morph always ends on the real layout.
Map<_Slot, Rect> _slotRects(
  Size size,
  EdgeInsets safe,
  bool land, {
  bool fullBleed = false,
}) {
  if (!land && fullBleed) {
    final bi = _blockBottomInset(safe);
    const dh = _kSeekH + _kRowGap + _kTransportH;
    final seekTop = size.height - bi - dh;
    final seekW = math.min(size.width - 48, 420.0);
    final trW = math.min(size.width - 48, 340.0);
    final toolW = math.min(size.width - 48, 260.0);
    return {
      _Slot.meta: Rect.fromLTWH(
        24,
        seekTop - _kMetaGap - _kMetaH,
        size.width - 48,
        _kMetaH,
      ),
      _Slot.seek: Rect.fromLTWH(
        (size.width - seekW) / 2,
        seekTop,
        seekW,
        _kSeekH,
      ),
      _Slot.transport: Rect.fromLTWH(
        (size.width - trW) / 2,
        seekTop + _kSeekH + _kRowGap,
        trW,
        _kTransportH,
      ),
      _Slot.tools: Rect.fromLTWH(
        (size.width - toolW) / 2,
        size.height - safe.bottom - 16 - 44,
        toolW,
        44,
      ),
      _Slot.body: Rect.fromLTRB(0, safe.top + 97, size.width, size.height),
    };
  }
  if (!land) {
    final g = _PortraitAudioGeo(size, safe);
    return {
      _Slot.meta: Rect.fromLTWH(g.controlInset, g.metaTop, g.controlWidth, g.metaH),
      _Slot.seek: Rect.fromLTWH(g.controlInset, g.seekTop, g.controlWidth, g.seekH),
      _Slot.transport: Rect.fromLTWH(
        (size.width - g.transportW) / 2, g.transportTop, g.transportW, g.transportH,
      ),
      _Slot.tools: Rect.fromLTWH(
        (size.width - g.toolsW) / 2, size.height - g.toolsBottom - 44, g.toolsW, 44,
      ),
      _Slot.body: Rect.fromLTRB(0, safe.top + 97, size.width, size.height),
    };
  }
  final art = _landscapeArtRect(size, safe);
  final pad = _landscapePad(size);
  final paneLeft = art.right + 40;
  final paneRight = math.max(safe.right + pad, size.width - paneLeft - 560);
  final paneW = size.width - paneLeft - paneRight;
  final top = art.top + 4;
  final ctrlH = math.max(0.0, art.bottom - top - 54);
  const metaH = 50.0;
  const volH = 28.0;
  final trH = (ctrlH * 0.30).clamp(68.0, 92.0).toDouble();
  final gap = math.max(0.0, (ctrlH - (metaH + _kSeekH + trH + volH)) / 3);
  final seekTop = top + metaH + gap;
  final trTop = seekTop + _kSeekH + gap;
  return {
    _Slot.meta: Rect.fromLTWH(paneLeft, top, paneW, metaH),
    _Slot.seek: Rect.fromLTWH(paneLeft, seekTop, paneW, _kSeekH),
    _Slot.transport: Rect.fromLTWH(paneLeft, trTop, paneW, trH),
    _Slot.volume: Rect.fromLTWH(paneLeft, trTop + trH + gap, paneW, volH),
    _Slot.tools: Rect.fromLTWH(
      paneLeft + (paneW - 196) / 2,
      art.bottom - 46,
      196,
      46,
    ),
    _Slot.body: Rect.fromLTRB(
      paneLeft,
      top,
      size.width - paneRight,
      art.bottom,
    ),
  };
}

/// Big card for a video (portrait). Fits inside the art region, centered.
Rect _videoBigRect(Size size, EdgeInsets safe, double ar) {
  final region = Rect.fromLTRB(
    16,
    safe.top + 63, // same top as _bigOrFallback
    size.width - 16,
    _bleedRect(size, safe).bottom, // same bottom as the full-bleed slot
  );
  double w = region.width;
  double h = w / ar;
  if (h > region.height) {
    h = region.height;
    w = h * ar;
  }
  return Rect.fromCenter(center: region.center, width: w, height: h);
}

/// Landscape video: the cover flies out to fill the whole screen (contain).
Rect _videoFullRect(Size size, double ar) {
  double w = size.width;
  double h = w / ar;
  if (h > size.height) {
    h = size.height;
    w = h * ar;
  }
  return Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
}

/// Shared side margin in landscape (art's left edge == right pane's right edge).
double _landscapePad(Size size) => math.max(28.0, size.width * 0.06);

/// Landscape: big square artwork on the left, centred vertically (Apple Music).
Rect _landscapeArtRect(Size size, EdgeInsets safe) {
  final vPad = math.max(
    math.max(safe.top, safe.bottom),
    math.max(16.0, size.height * 0.075),
  );
  final side = math
      .min(size.height - vPad * 2, size.width * 0.46)
      .clamp(120.0, 640.0)
      .toDouble();
  final symSafe = math.max(safe.left, safe.right);
  final left = symSafe + _landscapePad(size);
  final top = (size.height - side) / 2;
  return Rect.fromLTWH(left, top, side, side);
}

/// Artwork corner radii (visual points, independent of the morph scale).
const double _kRadiusMini = 6;
const double _kRadiusBig = 12;
const double _kRadiusDocked = 7;

/// Auto-hide bottom controls after 3 seconds of inactivity in lyrics mode.
/// The countdown only starts once the lyrics are fully visible.
const Duration _kIdleHide = Duration(seconds: 3);

/// After the lyrics / queue appear, scroll notifications are ignored for this
/// long so the initial auto-scroll can never hide the controls.
const Duration _kPanelScrollGrace = Duration(milliseconds: 900);

/// Rotation morph: slightly under-damped (ζ≈0.73) so the cover overshoots a
/// hair and settles like a real object.
const SpringDescription _kRotSpring = SpringDescription(
  mass: 1,
  stiffness: 170,
  damping: 19,
);

/// `_dock` during a rotation: critically damped, no bounce.
const SpringDescription _kRotDockSpring = SpringDescription(
  mass: 1,
  stiffness: 190,
  damping: 27.6,
);

/// Landscape video fit <-> fill zoom.
const SpringDescription _kFillSpring = SpringDescription(
  mass: 1,
  stiffness: 260,
  damping: 26,
);

/// ±10s buttons / double-tap flash: lively kick with a bouncy return.
const SpringDescription _kSkipSpring = SpringDescription(
  mass: 0.7,
  stiffness: 300,
  damping: 13,
);

/// Cover docking spring (art <-> header). Critically damped: no bounce.
const SpringDescription _kDockSpring = SpringDescription(
  mass: 1,
  stiffness: 360,
  damping: 38, // ζ≈1
);

/// Sheet close spring. CRITICALLY damped (damping = 2·√stiffness). Softer than
/// before so the glide to the mini player is clearly visible (~0.35s) even
/// from a light flick, and it never undershoots below 0.
const SpringDescription _kCloseSpring = SpringDescription(
  mass: 1.0,
  stiffness: 220,
  damping: 29.7, // ζ≈1
);

/// Sheet open spring. Tiny settle, like iOS.
const SpringDescription _kOpenSpring = SpringDescription(
  mass: 1.0,
  stiffness: 380,
  damping: 37,
);

/// Button press: fast, no overshoot. Release: lively bounce back.
const SpringDescription _kPressSpring = SpringDescription(
  mass: 1,
  stiffness: 700,
  damping: 40,
);
const SpringDescription _kReleaseSpring = SpringDescription(
  mass: 1,
  stiffness: 420,
  damping: 15,
);

/// LANDSCAPE: controls <-> lyrics / queue swap. Critically damped (ζ≈1,
/// damping = 2·√stiffness): a soft, fast ease with zero overshoot.
const SpringDescription _kPanelSpring = SpringDescription(
  mass: 1,
  stiffness: 300,
  damping: 34.6,
);

/// LANDSCAPE video: controls show / hide. A hair under critical = a tiny
/// natural settle on the scale, none on the opacity (it is clamped).
const SpringDescription _kVideoUiSpring = SpringDescription(
  mass: 1,
  stiffness: 360,
  damping: 30,
);

/// The mini player pill is fully gone once the sheet is this far open.
const double _kMiniFadeSpan = 0.14;

/// Page dim behind the sheet (0..1 black) when fully open.
const double _kScrimMax = 0.6;

/// Where the sheet starts (fraction of screen height from top).
/// 0.70 means the sheet starts from 30% height of the screen from bottom.
const double _kSheetStartY = 0.70;

/// Sheet opacity: exactly 0% until the sheet has travelled _kSheetFadeStart,
/// then an ease-in (quadratic) ramp, reaching 100% only at _kSheetFadeEnd.
const double _kSheetFadeStart = 0.20;
const double _kSheetFadeEnd = 0.95;

/// Tap vs scroll threshold for the controls show / hide logic.
const double _kTapSlop = 18.0;

/// The parent (tab bar / dock) rebuilds on [PlayerShell.sheetProgress]. Every
/// publish = one parent rebuild in the middle of the animation, so only
/// publish in coarse steps (+ the end points).
const double _kPublishStep = 0.2;

/// Sheet progress below which the dock / tab bar is allowed to come back
/// DURING a close. 0.0 = only after the cover has fully landed in the mini
/// player (the dock's blurred glass then can't steal frames from the glide).
/// Raise it (e.g. 0.08) if you want the dock to return slightly earlier.
const double _kDockReturnAt = 0.0;

/// Lyrics / queue body: fades in only AFTER the cover has docked, and fades
/// out quickly. While the cover glides the body is not painted at all, so the
/// glide is just one image moving = buttery smooth.
const Duration _kBodyFadeIn = Duration(milliseconds: 240);
const Duration _kBodyFadeOut = Duration(milliseconds: 110);

double _smooth(double x) {
  final v = x.clamp(0.0, 1.0).toDouble();
  return v * v * (3 - 2 * v);
}

double _sheetAlpha(double t) {
  final x = ((t - _kSheetFadeStart) / (_kSheetFadeEnd - _kSheetFadeStart))
      .clamp(0.0, 1.0)
      .toDouble();
  return x * x;
}

/// The heavy body (lyrics / queue) is gone by the time the sheet is 70% open,
/// so a closing swipe never has to paint it while the cover flies down.
double _bodyAlpha(double t) => _smooth((t - 0.7) / 0.3);

/// Tap open/close have no finger momentum, so they use softer springs and
/// the cover flight stays visible. Drag releases keep the stiff ones.
const SpringDescription _kOpenTapSpring = SpringDescription(
  mass: 1.0,
  stiffness: 340,
  damping: 35,
);

/// Vertical gap used TWICE in the open sheet, so the rhythm is even.
const double _kRowGap = 56.0;

// Fixed heights of the open-sheet blocks.
const double _kSeekH = 52.0;
const double _kTransportH = 90.0; // height of the play / pause button box
const double _kMetaH = 50.0; // title + artist row (incl. its bottom padding)
const double _kMetaGap = 3.0; // gap between the title row and the seekbar

/// Distance from the screen bottom to the bottom of the seekbar / transport
/// block (= top of the last row + _kRowGap).
double _blockBottomInset(EdgeInsets safe) => 44.0 + 16 + safe.bottom + _kRowGap;

/// Classic portrait audio layout, calibrated against the reference player.
/// All positions are logical pixels; safe areas and compact heights are respected.
/// The same rects drive both the steady layout and rotation start poses.
class _PortraitAudioGeo {
  _PortraitAudioGeo(this.size, this.safe);
  final Size size;
  final EdgeInsets safe;

  double get scale => math.min(size.width / 424.0, size.height / 932.0)
      .clamp(0.72, 1.25).toDouble();
  double get controlInset => math.max(
    math.max(size.width * 0.076, (size.width - 420.0) / 2),
    math.max(safe.left, safe.right) + 8.0,
  );
  double get controlWidth => math.max(0.0, size.width - 2 * controlInset);
  double get toolsBottom => safe.bottom + 21.0 * scale;
  double get toolsCenter => size.height - toolsBottom - 22.0;
  double get transportH => 90.0 * scale;
  double get transportCenter => toolsCenter - 112.0 * scale;
  double get transportTop => transportCenter - transportH / 2;
  double get blockBottom => size.height - transportCenter - transportH / 2;
  double get transportW => math.min(size.width * 0.75, 340.0);
  // Reference scrubber: 38dp gesture area, 22dp time/badge row.
  double get seekH => 60.0;
  double get seekTop => transportCenter - 123.0 * scale - 25.0;
  double get rowGap => math.max(0.0, transportTop - seekTop - seekH);
  double get metaH => math.max(50.0, 50.0 * scale);
  double get metaCenter => math.min(
    transportCenter - 175.0 * scale,
    seekTop - metaH / 2 - 2.0,
  );
  double get metaTop => metaCenter - metaH / 2;
  double get metaBottom => size.height - metaCenter - metaH / 2;
  double get toolsW => math.min(size.width * 0.486 + 44.0, 260.0);

  Rect get artwork {
    final top = math.max(safe.top + 24.0 * scale, size.height * 0.1165);
    final available = math.max(0.0, metaTop - top - 40.0 * scale);
    final side = math.max(1.0, math.min(
      math.min(size.width * 0.888, 480.0),
      math.min(available, size.width - 2 * math.max(safe.left, safe.right)),
    ));
    return Rect.fromLTWH((size.width - side) / 2, top, side, side);
  }
}

/// Where the full-bleed cover sits.
Rect _bleedRect(Size size, EdgeInsets safe) {
  final dockedBlockH = _kSeekH + _kRowGap + _kTransportH;
  final titleTop =
      size.height -
      _blockBottomInset(safe) -
      dockedBlockH -
      _kMetaGap -
      _kMetaH;
  final bottom = titleTop - 16.0;
  final topLimit = math.max(safe.top, 24.0) + 8.0;
  final maxH = math.max(180.0, bottom - topLimit);
  final side = math.min(size.width, maxH).clamp(180.0, size.width).toDouble();
  final top = bottom - side;
  return Rect.fromLTWH((size.width - side) / 2, top, side, side);
}

enum _Axis { none, x, y }

/// What fills the middle of the open sheet.
enum _Panel { art, lyrics, queue }

/// Drop this ONCE above your tab bar content:
///
///   Stack(children: [ pages, const Positioned.fill(child: PlayerShell()) ])
///
/// Motion model (all springs):
///  • `_sheet`  0 = docked mini, 1 = fully open. Drives the cover flight.
///  • `_dock`   0 = big artwork, 1 = artwork docked top-left in the header.
///    (PORTRAIT only: in landscape the cover never docks, it stays on the left.)
///  • `_bodyIn` 0 = lyrics / queue hidden, 1 = visible. Portrait: rises only
///    AFTER the cover has docked. Landscape: a spring cross-fade with the
///    controls on the right pane.
///  • `_chrome` 0 = bottom controls shown, 1 = hidden (lyrics idle / scroll).
///  • `_videoUiC` landscape video: 1 = controls shown, 0 = hidden.
///
/// PERFORMANCE RULES used everywhere below:
///  1. The widget tree NEVER changes shape while something animates.
///  2. Heavy bodies are mounted BEFORE the glide starts, invisible and
///     NOT PAINTED (Opacity 0 skips painting entirely).
///  3. While the cover glides / the sheet moves, lyrics tickers are muted and
///     nothing heavy is painted: the GPU only moves one cached image.
class PlayerShell extends StatefulWidget {
  static final ValueNotifier<bool> isPlayerOpenNotifier = ValueNotifier<bool>(
    false,
  );
  static final ValueNotifier<int> openRequestNotifier = ValueNotifier<int>(0);

  /// 0 = mini, 1 = fully open. Drive the dock with it.
  static final ValueNotifier<double> sheetProgress = ValueNotifier<double>(0);

  /// Requests any mounted [PlayerShell] to expand smoothly to the full-screen
  /// Now Playing sheet (e.g., when the user taps a YouTube video card).
  static void requestOpen() {
    openRequestNotifier.value++;
  }

  const PlayerShell({
    super.key,
    this.hideMini = false,
    this.miniBottomOffset = 76,
    this.dockProgress = 1.0,
    this.lyricsBuilder,
    this.onGoToArtist,
    this.onGoToAlbum,
    this.isExplicitTrack,
    this.audioQualityLabel,
  });

  final bool hideMini;
  final double dockProgress;

  /// Distance from screen bottom (excluding safe area) to the mini player.
  final double miniBottomOffset;

  /// Inline lyrics body. Defaults to your existing [LyricsSheet].
  final WidgetBuilder? lyricsBuilder;

  /// Called from the track menus. Receives the track (or artist name).
  final void Function(dynamic track)? onGoToArtist;
  final void Function(dynamic track)? onGoToAlbum;

  /// Optional metadata adapters. The model/service remains the source of truth.
  /// No explicit badge or lossless claim is inferred from a title or cover.
  final bool Function(Track track)? isExplicitTrack;
  final String? Function(Track track)? audioQualityLabel;

  @override
  State<PlayerShell> createState() => PlayerShellState();
}

class PlayerShellState extends State<PlayerShell>
    with TickerProviderStateMixin {
  bool get isOpen => _open || _sheet.value > 0.05;
  bool get isPanelOpen => _panel != _Panel.art;
  void closePanel() => _setPanel(_Panel.art);
  void closeSheet({bool artistHandoff = false}) {
    if (!_closing) _close(artistHandoff: artistHandoff);
  }
  void openSheet({double velocity = 0}) => _openSheet(velocity: velocity);

  late final AnimationController _sheet;
  late final AnimationController _pause;
  late final AnimationController _dock;
  late final AnimationController _bodyIn;
  late final AnimationController _chrome;
  late final AnimationController _artX;
  late final AnimationController _vidX;
  late final AnimationController _miniX;
  late final AnimationController _press;
  late final AnimationController _videoUiC; // landscape video controls
  late final AnimationController _rot; // rotation morph 0 -> 1
  late final AnimationController _fillC; // landscape video: 0 fit, 1 fill
  Rect? _rotFrom;
  Rect _curRect = Rect.zero; // where the cover REALLY is (after dock / morph)
  bool _rotPending =
      false; // rotation just happened: frame 1 keeps the old rect
  Size _lastSize = Size.zero;
  EdgeInsets _lastSafe = EdgeInsets.zero;
  bool _rotToLand = false; // direction of the running morph
  double _rotA0 = 0; // start angle of the morph (±90°)
  Map<_Slot, _SlotPose> _slotPose = {};
  Set<_Slot> _rotAppear = {}; // hidden before the turn: fade in while rotating
  bool _rotFromVideoLand = false; // leaving the black landscape video page

  /// Unclamped: lets the cover overshoot for a natural settle.
  double get _rotRaw => _rotPending ? 0.0 : _rot.value;

  /// Clamped + snapped to exactly 1.0 when settled (no permanent saveLayer).
  double get _rotV {
    if (_rotPending) return 0.0;
    final v = _rot.value;
    return v >= 0.998 ? 1.0 : v.clamp(0.0, 1.0).toDouble();
  }

  bool _rotInit = false, _landSeen = false;

  _Panel _bodyPanel = _Panel.art; // what is actually mounted in the middle
  Timer? _mountTimer;
  Timer? _closeSafetyTimer;

  // bumped on every skip so the prev / next icons can nudge with a spring
  final ValueNotifier<int> _prevPulse = ValueNotifier<int>(0);
  final ValueNotifier<int> _nextPulse = ValueNotifier<int>(0);

  // landscape video: ±10s buttons, double-tap skip, fit/fill, swipe-down exit
  final ValueNotifier<int> _skipBackPulse = ValueNotifier<int>(0);
  final ValueNotifier<int> _skipFwdPulse = ValueNotifier<int>(0);
  final ValueNotifier<_SkipFlash?> _skipFlash = ValueNotifier<_SkipFlash?>(
    null,
  );
  DateTime _flashAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _vidLastTap = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _vidChainUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _vidTapTimer;
  bool _videoFill = false;
  double _vidScale = 1.0;
  double _vidDrag = 0.0;
  double _vidDragX = 0.0;

  /// true while ANYTHING is moving (sheet, dock glide, body fade, drag,
  /// close). Used to mute the lyrics / queue tickers so the whole frame
  /// budget belongs to the motion.
  final ValueNotifier<bool> _dockGliding = ValueNotifier<bool>(false);

  static _Panel _preferredMode = _Panel.art;
  bool _open = false;
  _Panel _panel = _Panel.art;
  bool _dragging = false;
  bool _startedClosed = true;
  bool? _wasPlaying;
  int _dir = 1;
  double _travel = 700;
  bool _warm = false;
  Timer? _warmTimer;

  bool _landscape = false;
  bool _videoUiShown = true;
  bool _videoLyrics = false;
  int _videoLyricsOffsetMs = 0;
  String? _currentVideoTrackId;
  Timer? _videoUiTimer;

  bool _chromeHidden = false;
  bool _reordering = false;
  double _scrollAcc = 0;
  final ValueNotifier<bool> _lyricsImmersive = ValueNotifier<bool>(false);

  Timer? _idleTimer;
  int _activePointers = 0;
  bool _userScrolling = false; // finger is dragging (or flinging) a list
  Offset? _downPos;
  bool _pointerMoved = false;
  int _closeToken = 0;
  int _panelToken = 0;
  int _bodyToken = 0;
  bool _closing = false;
  bool _bodyShowing = false; // lyrics / queue body is (becoming) visible
  double _lastPublished = 0;
  bool _scrollGraceActive = false;
  Timer? _scrollGraceTimer;

  /// true when the body swap must be instant (art <-> panel). lyrics <-> queue
  /// keeps a short cross-fade.
  bool _instantSwap = true;

  // where (as a fraction of the lyrics region) the lyrics finish fading out
  // above the seekbar / transport block
  double _lyricsFadeEnd = 0.78;

  bool get _docked => _panel != _Panel.art;

  String? _trackKey;
  String? _shownCover;

  // ── full bleed state ──
  BleedArtwork? _bleedArt;
  String _bleedUrl = '';
  String? _bakingUrl;
  bool _bakeFailed = false;
  int _bakeAttempts = 0;
  DateTime? _nextBakeRetryAt;
  Timer? _bakeRetryTimer;
  int _artworkGeneration = 0;

  List<Color> _palette = const [Color(0xFF34343A), Color(0xFF202024)];

  Color get _seekTint =>
      Color.lerp(
        Colors.white,
        _palette.isNotEmpty ? _palette.first : Colors.white,
        0.35,
      ) ??
      Colors.white;

  bool _playing = false;
  bool _isVideo = false;
  bool _lastIsVideo = false;
  dynamic _duration;

  // gesture state
  _Axis _miniAxis = _Axis.none;
  Offset _miniAcc = Offset.zero;
  _Axis _artAxis = _Axis.none;
  Offset _artAcc = Offset.zero;
  bool _artDragging = false;

  @override
  void initState() {
    super.initState();
    _sheet = AnimationController.unbounded(vsync: this, value: 0);
    _pause = AnimationController.unbounded(vsync: this, value: 1);
    LyricsSyncService.instance.addListener(_onLyricsSyncUpdated);
    _dock = AnimationController.unbounded(vsync: this, value: 0);
    _bodyIn = AnimationController.unbounded(vsync: this, value: 0);
    _chrome = AnimationController.unbounded(vsync: this, value: 0);
    _artX = AnimationController.unbounded(vsync: this, value: 0);
    _vidX = AnimationController.unbounded(vsync: this, value: 0);
    _miniX = AnimationController.unbounded(vsync: this, value: 0);
    _press = AnimationController.unbounded(vsync: this, value: 1);
    _videoUiC = AnimationController.unbounded(vsync: this, value: 1);
    _rot = AnimationController.unbounded(vsync: this, value: 1);
    _fillC = AnimationController.unbounded(vsync: this, value: 0);
    _rot.addStatusListener(_onAnyStatus); // mutes lyrics tickers while morphing
    PlayerShell.openRequestNotifier.addListener(_onOpenRequested);
    _sheet.addListener(_publishProgress);
    _sheet.addListener(_syncDockVisibility);
    _sheet.addListener(_syncGlide);
    _sheet.addStatusListener(_onAnyStatus);
    _dock.addListener(_onDockTick);
    _dock.addStatusListener(_onAnyStatus);
    _bodyIn.addStatusListener(_onAnyStatus);
  }

  void _onAnyStatus(AnimationStatus _) => _syncGlide();

  /// Mutes lyrics / queue tickers while anything moves. NOTE: it must also
  /// listen to the STATUS of the controllers: the last tick of a spring
  /// still reports isAnimating == true, so without the status listener this
  /// would get stuck on "gliding".
  void _syncGlide() {
    final g =
        _dock.isAnimating ||
        _bodyIn.isAnimating ||
        _sheet.isAnimating ||
        _rot.isAnimating ||
        _closing ||
        _dragging;
    if (_dockGliding.value != g) _dockGliding.value = g;
  }

  /// The cover has (almost) docked: only NOW the lyrics / queue fade in.
  /// (Portrait only: in landscape the cover never docks.)
  void _onDockTick() {
    _syncGlide();
    if (_panel != _Panel.art && !_bodyShowing && _open && _dock.value > 0.9) {
      _showBody();
    }
  }

  /// Fades the lyrics / queue body in and starts the idle countdown only when
  /// it is fully visible (a laggy glide can no longer eat the 3 seconds).
  /// Landscape uses a critically damped SPRING (interruptible, carries
  /// velocity); portrait keeps the short timed fade.
  void _startScrollGrace() {
    _scrollGraceTimer?.cancel();
    _scrollGraceActive = true;
    _scrollGraceTimer = Timer(_kPanelScrollGrace, () {
      _scrollGraceActive = false;
    });
  }

  void _showBody() {
    if (_bodyShowing) return;
    _bodyShowing = true;
    _startScrollGrace();
    final token = ++_bodyToken;
    final Future<void> fut = _landscape
        ? _bodyIn.springTo(
            1.0,
            spring: _kPanelSpring,
            velocity: _bodyIn.velocity,
          )
        : _bodyIn.animateTo(1.0, duration: _kBodyFadeIn, curve: Curves.easeOut);
    fut.whenComplete(() {
      if (!mounted || token != _bodyToken || _panel == _Panel.art) return;
      if (_panel == _Panel.lyrics) _scheduleIdle();
    });
  }

  void _syncDockVisibility() {
    if (_closing &&
        _sheet.value < _kDockReturnAt &&
        PlayerShell.isPlayerOpenNotifier.value) {
      PlayerShell.isPlayerOpenNotifier.value = false;
    }
  }

  /// Parent rebuilds on this: only publish coarse steps + the end points.
  void _publishProgress() {
    final v = _sheet.value.clamp(0.0, 1.0).toDouble();
    if ((v - _lastPublished).abs() < _kPublishStep && v != 0.0 && v != 1.0) {
      return;
    }
    _lastPublished = v;
    PlayerShell.sheetProgress.value = v;
  }

  void _onOpenRequested() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !isOpen) {
        _openSheet();
      }
    });
  }

  @override
  void dispose() {
    PlayerShell.openRequestNotifier.removeListener(_onOpenRequested);
    LyricsSyncService.instance.removeListener(_onLyricsSyncUpdated);
    _sheet.removeListener(_publishProgress);
    _sheet.removeListener(_syncDockVisibility);
    _sheet.removeListener(_syncGlide);
    _sheet.removeStatusListener(_onAnyStatus);
    _dock.removeListener(_onDockTick);
    _dock.removeStatusListener(_onAnyStatus);
    _bodyIn.removeStatusListener(_onAnyStatus);
    _rot.removeStatusListener(_onAnyStatus);
    _vidTapTimer?.cancel();
    _skipFlash.dispose();
    _skipBackPulse.dispose();
    _skipFwdPulse.dispose();
    _warmTimer?.cancel();
    _bakeRetryTimer?.cancel();
    _mountTimer?.cancel();
    _idleTimer?.cancel();
    _scrollGraceTimer?.cancel();
    _closeSafetyTimer?.cancel();
    _videoUiTimer?.cancel();
    _lyricsImmersive.dispose();
    _dockGliding.dispose();
    _prevPulse.dispose();
    _nextPulse.dispose();
    for (final c in [
      _sheet,
      _pause,
      _dock,
      _bodyIn,
      _chrome,
      _artX,
      _vidX,
      _miniX,
      _press,
      _videoUiC,
      _rot,
      _fillC,
    ]) {
      c.dispose();
    }
    _preferredMode = _Panel.art;
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  bool _immersiveBarsActive = false;

  void _syncSystemUiForOrientation(bool immersive) {
    if (_immersiveBarsActive == immersive) return;
    _immersiveBarsActive = immersive;
    if (immersive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final l = s.width > s.height;
    if (_rotInit && l != _landSeen && _open && _curRect != Rect.zero) {
      _planRotation(_lastSize, _lastSafe, _landSeen, s, pad, l);
      _rotFrom = _mapRect(_curRect, _lastSize, s);
      _rotToLand = l;
      _rotFromVideoLand = _isVideo && !l;
      _rotPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _rotPending = false;
        _resetVideoForRotation(l);
        if (_reduceMotion) {
          _rotFrom = null;
          _rot.value = 1;
          return;
        }
        _rot.value = 0;
        _rot.springTo(1, spring: _kRotSpring).whenComplete(() {
          if (!mounted || _rot.isAnimating) return;
          _rotFrom = null;
          _rot.value = 1;
        });
      });
    }
    _landSeen = l;
    _lastSize = s;
    _lastSafe = pad;
    _rotInit = true;
  }

  /// Works out where every component sat in the OLD layout once the whole
  /// screen is turned 90° into the new window.
  void _planRotation(
    Size oldS,
    EdgeInsets oldSafe,
    bool oldLand,
    Size newS,
    EdgeInsets newSafe,
    bool newLand,
  ) {
    final oldC = oldS.center(Offset.zero);
    final newC = newS.center(Offset.zero);
    // Which way the phone was turned: the notch / cutout side is the hint.
    // If the spin looks backwards on your device, flip `leftTurn`.
    final leftTurn = newLand
        ? newSafe.left >= newSafe.right
        : oldSafe.left >= oldSafe.right;
    _rotA0 = (newLand ? 1.0 : -1.0) * (leftTurn ? 1.0 : -1.0) * math.pi / 2;

    _slotPose = {};
    if (!_isVideo) {
      final fullBleed = SettingsState.instance.fullBleedArtworkPlayer;
      final o = _slotRects(oldS, oldSafe, oldLand, fullBleed: fullBleed);
      final n = _slotRects(newS, newSafe, newLand, fullBleed: fullBleed);
      n.forEach((k, b) {
        final a = o[k];
        if (a == null || a.isEmpty || b.isEmpty) return;
        _slotPose[k] = _SlotPose(
          a.center - oldC,
          b.center - newC,
          math
              .sqrt((a.width * a.height) / (b.width * b.height))
              .clamp(0.6, 1.6)
              .toDouble(),
        );
      });
    }
    final inPanel = _panel != _Panel.art;
    _rotAppear = {
      if (!newLand && inPanel) ...[_Slot.seek, _Slot.transport],
      if (newLand && inPanel) _Slot.meta,
    };
  }

  _Slot? _slotOf(double b) {
    if (b == 0.58) return _Slot.meta;
    if (b == 0.64) return _Slot.seek;
    if (b == 0.70) return _Slot.transport;
    if (b == 0.74) return _Slot.volume;
    if (b == 0.76) return _Slot.tools;
    return null;
  }

  /// Turns [child] from its place in the OLD layout (screen rotated 90°)
  /// into its real place. The path is an arc around the screen centre, the
  /// angle follows the (slightly under-damped) spring. Constant tree shape.
  Widget _applyMorph(_Slot? slot, Widget child) {
    final pose = slot == null ? null : _slotPose[slot];
    final t = _rotFrom == null
        ? 0.0
        : 1.0 - _rotRaw; // 1 -> 0 (< 0 = overshoot)
    var m = Matrix4.identity();
    var op = 1.0;
    if (t != 0.0) {
      if (pose != null) {
        final ang = _rotA0 * t;
        final v = pose.u1 + (pose.u0 - pose.u1) * t;
        final cs = math.cos(ang), sn = math.sin(ang);
        final rv = Offset(v.dx * cs - v.dy * sn, v.dx * sn + v.dy * cs);
        final d = rv - pose.u1;
        final sc = 1 + (pose.s0 - 1) * t;
        m =
            Matrix4.translationValues(d.dx, d.dy, 0) *
            Matrix4.rotationZ(ang) *
            Matrix4.diagonal3Values(sc, sc, 1);
      }
      if (pose == null || (slot != null && _rotAppear.contains(slot))) {
        op = _smooth((_rotV - 0.15) / 0.6);
      }
    }
    return Opacity(
      opacity: op,
      child: Transform(
        alignment: Alignment.center,
        transform: m,
        child: RepaintBoundary(child: child),
      ),
    );
  }

  void _resetVideoForRotation(bool toLand) {
    _videoFill = false;
    _fillC.value = 0;
    _vidTapTimer?.cancel();
    _videoUiTimer?.cancel();
    if (toLand && _isVideo) {
      _videoUiShown = false; // controls spring in once the video has landed
      _videoUiC.value = 0;
      _pokeVideoUi();
    }
  }

  /// 0..1 progress of the rotation morph for a block that starts at [begin].
  double _rotStage(double begin) {
    final r = _rotV;
    if (r >= 1.0) return 1.0;
    return Curves.easeOutCubic.transform(
      ((r - begin) / (1 - begin)).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Controls arrive from the right going to landscape, from below going
  /// to portrait.
  Offset _rotSlide(double stage) =>
      _rotToLand ? Offset(40 * (1 - stage), 0) : Offset(0, 32 * (1 - stage));

  /// Constant tree shape: always Opacity + Transform (state is never lost).
  Widget _rotReveal({
    required double begin,
    bool slide = true,
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: _rot,
      child: child,
      builder: (_, c) {
        final s = _rotStage(begin);
        return Opacity(
          opacity: s,
          child: Transform.translate(
            offset: slide ? _rotSlide(s) : Offset.zero,
            child: c,
          ),
        );
      },
    );
  }

  /* ───────────────────────── sync with player ───────────────────────── */

  // One identity for the displayed cover, foreground bake, mesh and prewarm.
  // Do not replace a valid album image with a video thumbnail.
  String _artworkUrl(String cover, String? trackId) {
    final raw = cover.trim();
    return raw.isNotEmpty
        ? raw
        : MediaNormalizer.upgradeArtworkUrl(raw, videoId: trackId);
  }

  void _applyBleed(BleedArtwork art) {
    _bleedArt = art;
    if (art.colors.isNotEmpty) _palette = art.colors;
    _bakeFailed = false;
    _bakeAttempts = 0;
    _nextBakeRetryAt = null;
    _bakeRetryTimer?.cancel();
    _bakeRetryTimer = null;
  }

  /// Cached results are synchronous; asynchronous results are generation guarded.
  void _ensureBleed() {
    final url = _bleedUrl;
    if (url.isEmpty || _bleedArt?.key == url || _bakingUrl == url) return;
    if (_bakeFailed &&
        (_bakeAttempts >= 3 ||
            _nextBakeRetryAt == null ||
            DateTime.now().isBefore(_nextBakeRetryAt!)))
      return;
    final service = BleedArtworkService.instance;
    final cached = service.peek(url);
    if (cached != null) {
      _applyBleed(cached);
      return;
    }
    final provider = BleedArtworkService.providerForUrl(url);
    if (provider == null) {
      _bakeFailed = true;
      _bakeAttempts = 3;
      return;
    }
    final generation = _artworkGeneration;
    bool valid() =>
        mounted && generation == _artworkGeneration && _bleedUrl == url;
    _bakingUrl = url;
    _nextBakeRetryAt = null;
    _bakeFailed = false;
    _bakeAttempts++;
    _bakeRetryTimer?.cancel();
    unawaited(() async {
      BleedArtwork? art;
      try {
        art = await service.load(
          url,
          provider,
          onColorsReady: (colors) {
            if (!valid() || colors.isEmpty) return;
            // The mesh is already cached now; one rebuild updates the background
            // and the UI tint. No independent palette extractor competes with it.
            setState(() => _palette = colors);
          },
        );
      } catch (error) {
        debugPrint('PlayerShell artwork: $error');
      }
      if (!valid()) return;
      _bakingUrl = null;
      setState(() {
        if (art != null) {
          _applyBleed(art);
        } else {
          _bakeFailed = true;
          if (_bakeAttempts < 3) {
            final delay = Duration(seconds: 2 * _bakeAttempts);
            _nextBakeRetryAt = DateTime.now().add(delay);
            _bakeRetryTimer = Timer(delay, () {
              if (valid()) _ensureBleed();
            });
          } else {
            _nextBakeRetryAt = null;
          }
        }
      });
    }());
  }

  void _syncTrack(dynamic track) {
    final key = '${track.id}|${track.title}|${track.artist}|${track.coverUrl}';
    if (key == _trackKey) return;
    _trackKey = key;
    final trackId = track.id?.toString();
    _currentVideoTrackId = trackId;
    final isLocalTrack =
        (track.source?.toString() == 'local') ||
        (trackId != null && trackId.startsWith('device_'));
    _videoLyricsOffsetMs = isLocalTrack
        ? 0
        : LyricsSyncService.instance.getOffsetMs(trackId);
    if (!isLocalTrack && trackId != null && trackId.isNotEmpty) {
      unawaited(LyricsSyncService.instance.fetchOffsetForTrack(trackId));
    }
    final url = (track.coverUrl as String?) ?? '';
    final nextArtwork = _artworkUrl(url, trackId);
    // Metadata-only changes do not invalidate a valid artwork request.
    if (_bleedUrl != nextArtwork) {
      _artworkGeneration++;
      _bleedUrl = nextArtwork;
      _shownCover = nextArtwork;
      _bakeFailed = false;
      _bakeAttempts = 0;
      _nextBakeRetryAt = null;
      _bakeRetryTimer?.cancel();
      _bakeRetryTimer = null;
      _bakingUrl = null;
      final service = BleedArtworkService.instance;
      _bleedArt = service.peek(_bleedUrl);
      final early = service.peekMesh(_bleedUrl);
      _palette =
          _bleedArt?.colors ??
          early?.colors ??
          const [Color(0xFF34343A), Color(0xFF202024)];
    }

    final nextIsVideo = track is Track ? track.isVideo : _isVideo;
    if (nextIsVideo != _lastIsVideo) {
      _dir = 0; // Smooth cross-dissolve when morphing Song <-> Video
      _lastIsVideo = nextIsVideo;
      if (nextIsVideo &&
          (_panel == _Panel.lyrics || _bodyPanel == _Panel.lyrics)) {
        _panel = _Panel.art;
        _bodyPanel = _Panel.art;
        _bodyShowing = false;
        _dock.value = 0.0;
        _bodyIn.value = 0.0;
        _setChromeHidden(false);
      }
    }

    _ensureBleed();

    // Follow the user's active player mode (e.g. lyrics mode) for the next song too
    // (only for non-video songs; video songs only display lyrics in landscape mode).
    if (!nextIsVideo &&
        _open &&
        _preferredMode == _Panel.lyrics &&
        _panel != _Panel.lyrics) {
      _panel = _Panel.lyrics;
      _bodyPanel = _Panel.lyrics;
      _bodyShowing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _dock.value = _landscape ? 0.0 : 1.0; // landscape never docks
        _bodyIn.value = 1.0;
      });
    }

    if (_panel == _Panel.lyrics) _scheduleIdle();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _trackKey != key) return;

      if (context.read<PlayerState>().isSwitchingMediaModeNotifier.value)
        return;
      final queue = context.read<QueueState>();
      queue.syncCurrent(track);

      // Prewarm using the same exact identity as the visible cover and mesh.
      if (queue.hasNext) {
        final nextTrack = queue.upNext.first.track;
        final nextArtwork = _artworkUrl(nextTrack.coverUrl, nextTrack.id);
        if (nextArtwork.isNotEmpty) {
          unawaited(BleedArtworkService.instance.prewarm(nextArtwork));
        }
      }
      final currentProvider = BleedArtworkService.providerForUrl(_bleedUrl);
      if (currentProvider != null && _trackKey == key) {
        unawaited(precacheImage(currentProvider, context));
      }
    });
  }

  void _syncPlaying(bool playing) {
    if (_wasPlaying == playing) return;
    final first = _wasPlaying == null;
    _wasPlaying = playing;
    final target = playing ? 1.0 : _kPaused;
    if (first) {
      _pause.value = target;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pause.springTo(target, spring: kPauseSpring);
      });
    }
  }

  /* ───────────────────────── navigation helpers ───────────────────────── */

  void _openArtist(String artistName) {
    final t = context.read<PlayerState>().currentTrack;
    if (t != null && (t.source == 'local' || t.id.startsWith('device_'))) {
      return;
    }
    if (widget.onGoToArtist != null) {
      // AppShell owns the close: mount the artist first and start one artwork flight.
      widget.onGoToArtist!(t ?? artistName);
    } else {
      closeSheet();
      final browseId =
          (t != null && t.artists.isNotEmpty && t.artists.first.id.isNotEmpty)
          ? t.artists.first.id
          : null;
      final page = ArtistScreen(artistName: artistName, browseId: browseId);
      if (!ShellNavigationScope.openPage(context, page)) {
        Navigator.push(context, ZenPageRoute(builder: (_) => page));
      }
    }
  }

  void _openAlbum(dynamic track) {
    final tid = track?.id?.toString() ?? '';
    final tsrc = track is Track ? track.source : null;
    if (tsrc == 'local' || tid.startsWith('device_')) return;
    _close();
    if (widget.onGoToAlbum != null) {
      widget.onGoToAlbum!(track);
    } else if (track is Track) {
      MediaRouter.openForTrack(context, track, useShellTab: true);
    } else if (track != null) {
      final isVid = AlbumResolver.isVideoContext(
        isVideo: false,
        title: track?.title?.toString(),
        album: track?.album?.toString(),
        coverUrl: track?.coverUrl?.toString(),
      );
      MediaRouter.openRelease(
        context,
        albumTitle: isVid
            ? (track?.title?.toString() ?? 'Music Video')
            : ((track?.album as String?)?.isNotEmpty == true
                  ? track!.album!.toString()
                  : (track?.title?.toString() ?? 'Single')),
        artistName: track?.artist?.toString() ?? 'Artist',
        coverUrl: track?.coverUrl?.toString(),
        isVideo: isVid,
        isSingle: isVid,
        useShellTab: true,
      );
    }
  }

  void _showMediaNavigationSheet(dynamic track) {
    final effectiveTrack = track is Track
        ? track
        : (context.read<PlayerState>().currentTrack ??
              Track(
                id: track?.id?.toString() ?? '',
                title: track?.title?.toString() ?? '',
                artist: track?.artist?.toString() ?? '',
                album: track?.album?.toString() ?? '',
                coverUrl: track?.coverUrl?.toString() ?? '',
              ));
    final isVid = AlbumResolver.isVideoTrack(effectiveTrack);

    MediaNavigationSheet.show(
      context: context,
      track: effectiveTrack,
      artists: effectiveTrack.artists.isNotEmpty ? effectiveTrack.artists : effectiveTrack.resolvedArtists,
      showAlbum: !isVid,
      isVideo: isVid,
      landscape: _landscape,
    );
  }

  dynamic _artistsOf(dynamic track) => track is Track
      ? track.resolvedArtists
      : (track?.artist?.toString() ?? '');

  /* ───────────────────────── transport (queue aware) ───────────────────────── */

  void _next() {
    _dir = 1;
    _nextPulse.value++;
    context.read<PlayerState>().next(source: 'manual');
  }

  void _prev() {
    _dir = -1;
    _prevPulse.value++;
    context.read<PlayerState>().previous();
  }

  void _jumpTo(QueueEntry e) {
    _dir = 1;
    context.read<PlayerState>().jumpTo(e);
  }

  void _playHistory(QueueEntry e) {
    _dir = -1;
    context.read<PlayerState>().playFromHistory(e);
  }

  /// Landscape video: seek ±[seconds] (clamped to the track).
  void _skip(int seconds, {bool gesture = false}) {
    final p = context.read<PlayerState>();
    final Duration cur = p.positionNotifier.value;
    final Duration total = (p.duration as Duration?) ?? Duration.zero;
    var t = cur + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (total > Duration.zero && t > total) t = total;
    (seconds < 0 ? _skipBackPulse : _skipFwdPulse).value++;
    HapticFeedback.selectionClick();
    p.seek(t);
    if (gesture) {
      _flashSkip(seconds);
    } else {
      _pokeVideoUi();
    }
  }

  /// "10 seconds" burst on the tapped half; chained taps accumulate.
  void _flashSkip(int seconds) {
    final side = seconds < 0 ? -1 : 1;
    final now = DateTime.now();
    final prev = _skipFlash.value;
    final chain =
        prev != null &&
        prev.side == side &&
        now.difference(_flashAt) < const Duration(milliseconds: 900);
    _flashAt = now;
    _skipFlash.value = _SkipFlash(
      side,
      chain ? prev.secs + seconds.abs() : seconds.abs(),
      (prev?.tick ?? 0) + 1,
    );
  }

  /// Tap = show / hide controls. Double-tap (or keep tapping) on the left /
  /// right third = ∓10s. The hide is delayed ~290ms so a double-tap never
  /// flickers the controls.
  void _onVideoTapUp(Offset pos, Size size) {
    final now = DateTime.now();
    final third = size.width / 3;
    final side = pos.dx < third ? -1 : (pos.dx > size.width - third ? 1 : 0);
    final dbl = now.difference(_vidLastTap) < const Duration(milliseconds: 280);
    final chain = now.isBefore(_vidChainUntil);
    _vidLastTap = now;
    if (side != 0 && (dbl || chain)) {
      _vidTapTimer?.cancel();
      _vidChainUntil = now.add(const Duration(milliseconds: 650));
      _skip(side * 10, gesture: true);
      return;
    }
    if (_videoUiShown) {
      _vidTapTimer?.cancel();
      _vidTapTimer = Timer(const Duration(milliseconds: 290), () {
        if (mounted) _setVideoUi(false);
      });
    } else {
      _pokeVideoUi();
    }
  }

  void _toggleFill() {
    _videoFill = !_videoFill;
    HapticFeedback.selectionClick();
    _fillC.springTo(
      _videoFill ? 1.0 : 0.0,
      spring: _kFillSpring,
      velocity: _fillC.velocity,
    );
    if (_videoUiShown) _pokeVideoUi();
  }

  /* ───────────── landscape video controls (spring show / hide) ───────────── */

  void _setVideoUi(bool show) {
    _videoUiShown = show;
    _videoUiTimer?.cancel();
    _videoUiC.springTo(
      show ? 1.0 : 0.0,
      spring: _kVideoUiSpring,
      velocity: _videoUiC.velocity,
    );
  }

  /// Shows the controls and (re)starts the 3s auto-hide. [toggle] = a tap on
  /// the video: hides them when they are already visible.
  void _pokeVideoUi({bool toggle = false}) {
    if (toggle && _videoUiShown) {
      _setVideoUi(false);
      return;
    }
    if (!_videoUiShown) _setVideoUi(true);
    _videoUiTimer?.cancel();
    _videoUiTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final isScrubbing = context.read<PlayerState>().scrubbingNotifier.value;
      if (isScrubbing) {
        _pokeVideoUi();
        return;
      }
      if (_playing) _setVideoUi(false);
    });
  }

  void _onLyricsSyncUpdated() {
    final next = LyricsSyncService.instance.getOffsetMs(_currentVideoTrackId);
    if (mounted && next != _videoLyricsOffsetMs) {
      setState(() => _videoLyricsOffsetMs = next);
    }
  }

  void _stepVideoLyricsOffset(int deltaMs) {
    HapticFeedback.selectionClick();
    setState(() {
      _videoLyricsOffsetMs = (_videoLyricsOffsetMs + deltaMs)
          .clamp(-kLyricsSyncMaxOffsetMs, kLyricsSyncMaxOffsetMs)
          .toInt();
    });
    if (_currentVideoTrackId != null && _currentVideoTrackId!.isNotEmpty) {
      unawaited(
        LyricsSyncService.instance.setOffsetMs(
          _currentVideoTrackId,
          _videoLyricsOffsetMs,
        ),
      );
    }
    _pokeVideoUi();
  }

  void _resetVideoLyricsOffset() {
    if (_videoLyricsOffsetMs != 0) {
      HapticFeedback.lightImpact();
      setState(() => _videoLyricsOffsetMs = 0);
      if (_currentVideoTrackId != null && _currentVideoTrackId!.isNotEmpty) {
        unawaited(
          LyricsSyncService.instance.setOffsetMs(_currentVideoTrackId, 0),
        );
      }
    } else {
      HapticFeedback.selectionClick();
    }
    _pokeVideoUi();
  }

  void _expandVideoToLandscape() {
    HapticFeedback.lightImpact();
    _syncSystemUiForOrientation(true);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  void _exitLandscapeToPortrait() {
    HapticFeedback.lightImpact();
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _open && !_landscape) {
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    });
  }

  /* ───────────────────────── sheet motion ───────────────────────── */

  void _openSheet({double velocity = 0}) {
    HapticFeedback.lightImpact();
    try {
      context.read<PlayerState>().syncPositionNow();
    } catch (_) {}
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _closeToken++; // cancels any pending close finalizer
    _closeSafetyTimer?.cancel();
    _closing = false;
    if (_bleedArt == null && _bakingUrl == null && _bleedUrl.isNotEmpty) {
      _bakeFailed = false;
      _bakeAttempts = 0;
      _nextBakeRetryAt = null;
      _ensureBleed();
    }
    PlayerShell.isPlayerOpenNotifier.value = true;
    final restoreLyrics = _preferredMode == _Panel.lyrics;
    if (!_open) {
      setState(() {
        _open = true;
        if (restoreLyrics) {
          _panel = _Panel.lyrics;
          _bodyPanel = _Panel.art;
          _dock.value = _landscape ? 0.0 : 1.0; // landscape never docks
        }
      });
    }
    if (_isVideo && _landscape) {
      _videoUiShown = false; // force a fresh reveal
      _videoUiC.value = 0;
      _pokeVideoUi();
    }
    if (_reduceMotion) {
      _sheet.value = 1;
      if (mounted && _panel == _Panel.lyrics) {
        if (_bodyPanel != _Panel.lyrics) {
          setState(() {
            _instantSwap = true;
            _bodyPanel = _Panel.lyrics;
          });
        }
        _showBody();
      }
      return;
    }

    // interruptible: tapping mid-flight carries the current velocity
    final v = velocity != 0 ? velocity : _sheet.velocity;
    _sheet
        .springTo(
          1,
          spring: v.abs() > 0.08 ? _kOpenSpring : _kOpenTapSpring,
          velocity: v,
        )
        .then((_) {
          if (!mounted || _panel != _Panel.lyrics) return;
          if (_bodyPanel != _Panel.lyrics) {
            setState(() {
              _instantSwap = true;
              _bodyPanel = _Panel.lyrics;
            });
          }
          // sheet has landed: now the lyrics fade in (idle timer starts after)
          _showBody();
        });
  }

  void _close({double velocity = 0, bool artistHandoff = false}) {
    if (!_open && _sheet.value <= 0.001) {
      PlayerShell.isPlayerOpenNotifier.value = false;
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      return;
    }
    _closing = true;
    _mountTimer?.cancel();
    _idleTimer?.cancel();
    _scrollGraceTimer?.cancel();
    _closeSafetyTimer?.cancel();
    _videoUiTimer?.cancel();
    _panelToken++; // cancels a pending panel warm-up
    _activePointers = 0;
    _userScrolling = false;
    _scrollAcc = 0;

    _chromeHidden = false;
    _lyricsImmersive.value = false;
    if (_chrome.value != 0) _chrome.springTo(0, spring: kSnappySpring);
    // For artist navigation, keep the current artwork anchor while the sheet
    // closes. A lyrics-header cover should fly straight to the mini artwork,
    // not grow back into the expanded artwork first.
    if (artistHandoff) {
      _dock.stop();
    } else if (_dock.value != 0) {
      _dock.springTo(0, spring: _kCloseSpring);
    }
    _syncGlide();

    final token = ++_closeToken;
    if (_reduceMotion) {
      _sheet.value = 0;
      _finishClose(token);
      return;
    }
    final rawV = velocity != 0 ? velocity : _sheet.velocity;
    // Always carry some downward momentum (so a light flick never creeps),
    // but clamp it so the critically damped spring can't overshoot past 0.
    final v = math.min(rawV, -0.9).clamp(-14.0, -0.9).toDouble();

    late void Function() settleListener;
    settleListener = () {
      if (!_closing || token != _closeToken) {
        _sheet.removeListener(settleListener);
        return;
      }
      // Instant cutoff near bottom: prevents creeping/stalling at the asymptote
      if (_sheet.value <= (artistHandoff ? .004 : .02)) {
        _sheet.removeListener(settleListener);
        _sheet.stop();
        _sheet.value = 0;
        _finishClose(token);
      }
    };
    _sheet.addListener(settleListener);

    _sheet
        .springTo(
          0,
          spring: artistHandoff
              ? const SpringDescription(mass: 1, stiffness: 180, damping: 27)
              : const SpringDescription(mass: 0.9, stiffness: 340, damping: 32),
          velocity: v,
        )
        .then((_) {
          _sheet.removeListener(settleListener);
          _finishClose(token);
        });

    // Safety net: force close after 650ms max so it can NEVER get stuck
    Timer(const Duration(milliseconds: 650), () {
      if (!mounted || token != _closeToken) return;
      if (_open || _sheet.value.abs() > 0.0005) {
        _sheet.removeListener(settleListener);
        _sheet.stop();
        _sheet.value = 0;
        _finishClose(token);
      }
    });
  }

  void _finishClose(int token) {
    if (!mounted || token != _closeToken || !_closing) return;
    _closeSafetyTimer?.cancel();
    _closing = false;
    _bodyToken++;
    _bodyShowing = false;
    _bodyIn.value = 0;
    _dock.value = 0;
    _chrome.value = 0;
    _chromeHidden = false;
    _lyricsImmersive.value = false;
    _artX.value = 0;
    setState(() {
      _open = false;
      _panel = _Panel.art;
      _bodyPanel = _Panel.art;
      _instantSwap = true;
    });
    _syncGlide();
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    // Give the dock / tab bar back one frame AFTER the cover has landed, so
    // its glass animation never competes with the close glide.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _closeToken) return;
      PlayerShell.isPlayerOpenNotifier.value = false;
    });
  }

  void _dragStart() {
    _sheet.stop();
    _closeToken++; // a drag takes over from any running close
    _closeSafetyTimer?.cancel();
    _closing = false;
    _dragging = true;
    _startedClosed = !_open;
    if (_startedClosed) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _syncGlide();
    // dock hides the instant a drag-open begins
    if (_startedClosed) PlayerShell.isPlayerOpenNotifier.value = true;
  }

  void _dragUpdate(double dy) {
    _sheet.value = (_sheet.value - dy / _travel).clamp(0.0, 1.0);
    if (_sheet.value > 0.08 && !PlayerShell.isPlayerOpenNotifier.value) {
      PlayerShell.isPlayerOpenNotifier.value = true;
    }
  }

  void _dragEnd(double vy) {
    _dragging = false;
    final vt = -vy / _travel; // t / second, + = opening
    final t = _sheet.value;
    final bool target;
    if (_startedClosed) {
      target = vy < -40 || vt > 0.06 || t > 0.15 || _miniAcc.dy < -18;
    } else {
      // close only on a real downward pull (>28% travelled) or a fast downward flick
      target = vy < -120 || vt > 0.12 || (t > 0.72 && vy < 900);
    }
    target ? _openSheet(velocity: vt) : _close(velocity: vt);
  }

  /* ───────────────────────── panels (art / lyrics / queue) ───────────────────────── */

  void _setPanel(_Panel p) {
    if (_isVideo && p == _Panel.lyrics)
      return; // Completely blocked for video songs
    if (p == _Panel.lyrics || p == _Panel.art) {
      _preferredMode = p;
    }
    if (_panel == p) return;
    HapticFeedback.selectionClick();
    _mountTimer?.cancel();
    final token = ++_panelToken;
    final wasDocked = _docked;
    _scrollGraceTimer?.cancel();
    _scrollGraceActive = p != _Panel.art;

    // Mount the new body NOW. It is invisible AND not painted (_bodyIn == 0),
    // so the expensive build / layout happens BEFORE any motion starts.
    setState(() {
      _panel = p;
      _instantSwap = p == _Panel.art || !wasDocked;
      if (p != _Panel.art) _bodyPanel = p;
    });

    _scrollAcc = 0;
    _userScrolling = false;
    _activePointers = 0;
    _idleTimer?.cancel();
    _showChrome(); // every panel switch starts with the controls visible

    // ── LANDSCAPE: the cover stays on the left, only the right pane swaps.
    // One spring on `_bodyIn` drives the whole cross-fade (controls scale /
    // fade out, body lifts / fades in). Interruptible, velocity-carrying.
    if (_landscape) {
      if (p == _Panel.lyrics) {
        try {
          context.read<PlayerState>().requestLyricsNow();
        } catch (_) {}
      }
      if (p == _Panel.art) {
        _bodyShowing = false;
        _bodyToken++;
        _bodyIn.springTo(
          0.0,
          spring: _kPanelSpring,
          velocity: _bodyIn.velocity,
        );
        // unmount the old body only after it has fully faded out
        _mountTimer = Timer(const Duration(milliseconds: 600), () {
          if (mounted && _panel == _Panel.art && _bodyPanel != _Panel.art) {
            setState(() => _bodyPanel = _Panel.art);
          }
        });
      } else if (_bodyShowing) {
        // lyrics <-> queue: short cross-fade handled by the AnimatedSwitcher
        _startScrollGrace();
        if (p == _Panel.lyrics) _scheduleIdle();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || token != _panelToken || _panel == _Panel.art) return;
          _showBody();
        });
      }
      return;
    }

    if (p == _Panel.art) {
      // Fade the heavy lyrics/queue body out FIRST so it is completely skipped
      // from painting before the cover springs back to center (prevents
      // frame-drops on dense lyrics from swallowing the dock spring).
      _bodyShowing = false;
      _bodyToken++;
      final wasVisible = _bodyIn.value > 0.05;
      final fadeFut = _bodyIn.animateTo(
        0.0,
        duration: _kBodyFadeOut,
        curve: Curves.easeIn,
      );
      // unmount the old body only after it has fully faded out
      _mountTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted && _panel == _Panel.art && _bodyPanel != _Panel.art) {
          setState(() => _bodyPanel = _Panel.art);
        }
      });
      if (!wasVisible) {
        _dock.springTo(0, spring: _kDockSpring, velocity: _dock.velocity);
      } else {
        fadeFut.whenComplete(() {
          if (!mounted || token != _panelToken || _panel != _Panel.art) return;
          _dock.springTo(0, spring: _kDockSpring, velocity: _dock.velocity);
        });
      }
      return;
    }

    if (wasDocked) {
      // lyrics <-> queue: the cover is already docked, just cross-fade.
      if (!_bodyShowing) {
        _showBody();
      } else {
        _startScrollGrace();
      }
      _dock.springTo(1, spring: _kDockSpring, velocity: _dock.velocity);
      if (p == _Panel.lyrics) _scheduleIdle();
      return;
    }

    // art -> lyrics / queue: let the heavy body build + layout first, then
    // glide. The body itself fades in only after the cover has docked.
    _warmThenGlide(token);
  }

  Future<void> _warmThenGlide(int token) async {
    for (var i = 0; i < 2; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || token != _panelToken) return;
    }
    _dock.springTo(1, spring: _kDockSpring, velocity: _dock.velocity);
  }

  void _togglePanel(_Panel p) {
    if (_isVideo && p == _Panel.lyrics)
      return; // Completely blocked for video songs
    _setPanel(_panel == p ? _Panel.art : p);
  }

  /* ───────────── controls show / hide: ONE intent model ─────────────
   *
   * 1. A finger touching / moving NEVER shows the controls. Only a real tap
   *    (no movement) while they are hidden reveals them.
   * 2. Scroll direction decides (lyrics AND queue), but ONLY for scrolls
   *    that were started by a finger. Auto-scroll is ignored entirely.
   * 3. The 3s idle timer is lyrics-only. It starts only once the lyrics are
   *    fully visible, and only runs while no finger is down and no user
   *    scroll / fling is in progress.
   */

  bool get _chromeCapable => _panel == _Panel.lyrics || _panel == _Panel.queue;

  void _showChrome() {
    if (!_chromeHidden && _chrome.value <= 0.01) return;
    _chromeHidden = false;
    _lyricsImmersive.value = false;
    _chrome.springTo(0, spring: kSnappySpring, velocity: _chrome.velocity);
  }

  void _setChromeHidden(bool hide) {
    if (!_chromeCapable) return;
    if (!hide) {
      _showChrome();
      return;
    }
    if (_chromeHidden) return;
    _chromeHidden = true;
    _idleTimer?.cancel();
    _lyricsImmersive.value = _panel == _Panel.lyrics;
    _chrome.springTo(1, spring: kSoftSpring, velocity: _chrome.velocity);
  }

  /// (Re)starts the 3s idle countdown. Lyrics only, only while shown, and
  /// only once the lyrics body is actually visible.
  void _scheduleIdle() {
    _idleTimer?.cancel();
    if (_panel != _Panel.lyrics || _chromeHidden || !_bodyShowing) return;
    _idleTimer = Timer(_kIdleHide, _hideChrome);
  }

  void _hideChrome() {
    if (!mounted || _panel != _Panel.lyrics || _chromeHidden || !_playing) return;
    if (_dragging ||
        _activePointers > 0 ||
        _userScrolling ||
        _dock.isAnimating ||
        _bodyIn.isAnimating ||
        _sheet.isAnimating) {
      _idleTimer = Timer(const Duration(seconds: 1), _hideChrome);
      return;
    }
    _setChromeHidden(true);
  }

  void _onPointerDown(PointerDownEvent e) {
    _activePointers++;
    if (_activePointers == 1) {
      _downPos = e.position;
      _pointerMoved = false;
    } else {
      _pointerMoved = true; // multi-touch is never a tap
    }
    _idleTimer?.cancel(); // touching = intent to interact, never hide now
  }

  void _onPointerMove(PointerMoveEvent e) {
    final p = _downPos;
    if (!_pointerMoved && p != null && (e.position - p).distance > _kTapSlop) {
      _pointerMoved = true;
    }
  }

  void _onPointerEnd(PointerEvent e, {required bool up}) {
    final wasTap =
        up && !_pointerMoved && _activePointers == 1 && !_userScrolling;
    _activePointers = math.max(0, _activePointers - 1);
    if (wasTap && _chromeHidden) _showChrome(); // tap reveals
    if (_activePointers == 0) {
      _downPos = null;
      _scheduleIdle(); // finger gone: start counting (no-op if hidden / queue)
    }
  }

  /// Shared by lyrics and queue. Only FINGER scrolls count: the lyrics'
  /// automatic follow-scroll (and the initial jump to the current line) has
  /// no dragDetails and can therefore never hide the controls.
  bool _onPanelScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || _reordering || _dragging) {
      return false;
    }
    // while the body is not fully there (glide / fade) or right after it
    // appeared, the list positions itself: ignore all of it
    if (!_bodyShowing ||
        _bodyIn.isAnimating ||
        _dock.isAnimating ||
        _scrollGraceActive) {
      return false;
    }

    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) {
        _userScrolling = true;
        _scrollAcc = 0;
        _idleTimer?.cancel();
      }
    } else if (n is ScrollUpdateNotification) {
      // Only real user finger dragging should hide/show bottom controls;
      // ignore programmatic auto-scrolls (e.g. lyrics jump on load).
      if (n.dragDetails == null) return false;
      if (!_userScrolling) return false; // programmatic scroll
      final dy = n.scrollDelta ?? 0;
      if (dy != 0) {
        if (_scrollAcc.sign != dy.sign) _scrollAcc = 0;
        _scrollAcc += dy;
        // content moving up (user scrolls down): hide bottom controls
        if (_scrollAcc > 12 && n.metrics.pixels > 5) {
          _setChromeHidden(true);
        } else if (_scrollAcc < -10) {
          // content moving down: reveal bottom controls
          _setChromeHidden(false);
        }
      }
    } else if (n is ScrollEndNotification) {
      if (_userScrolling) {
        _userScrolling = false;
        _scrollAcc = 0;
        _scheduleIdle();
      }
    } else if (n is OverscrollNotification &&
        n.overscroll < 0 &&
        _userScrolling) {
      _setChromeHidden(false);
    }
    return false;
  }

  /// Where the big artwork rests in normal mode (classic Apple Music centered card).
  Rect _bigOrFallback(Size size, EdgeInsets safe) {
    return _PortraitAudioGeo(size, safe).artwork;
  }

  /* ───────────────────────── mini gestures ───────────────────────── */

  void _miniStart(DragStartDetails _) {
    _miniAxis = _Axis.none;
    _miniAcc = Offset.zero;
    _miniX.stop();
  }

  void _miniUpdate(DragUpdateDetails d) {
    _miniAcc += d.delta;
    if (_miniAxis == _Axis.none) {
      if (_miniAcc.distance < 4) return;
      _miniAxis = _miniAcc.dx.abs() > _miniAcc.dy.abs() ? _Axis.x : _Axis.y;
      if (_miniAxis == _Axis.y) {
        _dragStart();
        if (!_open) setState(() => _open = true);
        _dragUpdate(_miniAcc.dy);
        return;
      }
    }
    if (_miniAxis == _Axis.x) {
      _miniX.value += d.delta.dx * 0.8;
    } else if (_miniAxis == _Axis.y) {
      if (!_dragging) {
        _dragStart();
        if (!_open) setState(() => _open = true);
      }
      _dragUpdate(d.delta.dy);
    }
  }

  void _miniEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (_miniAxis == _Axis.x) {
      if (_miniAcc.dx < -56 || v.dx < -500) {
        _next();
      } else if (_miniAcc.dx > 56 || v.dx > 500) {
        _prev();
      }
      _miniX.springTo(0, spring: kSoftSpring, velocity: v.dx * 0.8);
    } else if (_dragging || _miniAxis == _Axis.y) {
      _dragEnd(v.dy);
    }
    _miniAxis = _Axis.none;
  }

  /* ───────────────────────── artwork gestures (open sheet) ───────────────────────── */

  void _artStart(DragStartDetails _) {
    _artAxis = _Axis.none;
    _artAcc = Offset.zero;
    _artDragging = false;
    _artX.stop();
  }

  void _artUpdate(DragUpdateDetails d) {
    _artAcc += d.delta;
    if (_artAxis == _Axis.none) {
      if (_artAcc.distance < 6) return;
      _artAxis = _artAcc.dx.abs() > _artAcc.dy.abs() ? _Axis.x : _Axis.y;
      if (_artAxis == _Axis.y && _artAcc.dy > 0) {
        _dragStart();
        _artDragging = true;
        _dragUpdate(_artAcc.dy);
      }
      return;
    }
    if (_artAxis == _Axis.x) {
      _artX.value += d.delta.dx * 0.7;
    } else if (_artDragging) {
      _dragUpdate(d.delta.dy);
    }
  }

  void _artEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (_artAxis == _Axis.x) {
      if (_artAcc.dx < -60 || v.dx < -400) {
        _next();
      } else if (_artAcc.dx > 60 || v.dx > 400) {
        _prev();
      }
      _artX.springTo(0, spring: kSoftSpring, velocity: v.dx * 0.7);
    } else if (_artAxis == _Axis.y) {
      if (_artDragging) {
        _artDragging = false;
        _dragEnd(v.dy);
      } else if (_artAcc.dy < -35 || v.dy < -250) {
        _setPanel(_Panel.lyrics);
      }
    }
    _artAxis = _Axis.none;
  }

  /* ───────────────────────── actions ───────────────────────── */

  void _showTrackMenu(dynamic track) {
    if (track == null && _trackKey == null) return;
    final Track t = _toTrack(track);
    final isLocal = t.source == 'local' || t.id.startsWith('device_');
    ZenDropdown.showTrackMenu(
      context: context,
      track: t,
      landscape: _landscape,
      onGoToArtist: (isLocal || t.resolvedArtists.length > 1)
          ? null
          : () => _openArtist(t.artist),
      onGoToAlbum: isLocal ? null : () => _openAlbum(t),
    );
  }

  Track _toTrack(dynamic track) {
    if (track is Track) return track;
    final id = track?.id?.toString() ?? _trackKey ?? '';
    final fromStore = LibraryStore.instance.getTrackById(id);
    if (fromStore != null) return fromStore;
    return Track(
      id: id,
      title: track?.title?.toString() ?? '',
      artist: track?.artist?.toString() ?? '',
      album: track?.album?.toString() ?? '',
      coverUrl: _shownCover ?? (track?.coverUrl as String?) ?? '',
      durationSeconds: (track?.durationSeconds as num?)?.toInt() ?? 0,
    );
  }

  void _toggleLike(dynamic track) {
    final t = _toTrack(track);
    if (t.id.isEmpty) return;
    HapticFeedback.lightImpact();
    LibraryStore.instance.toggleLike(t);
  }

  /* ───────────────────────── build ───────────────────────── */

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerState, dynamic>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();
    final wasPlaying = _playing;
    _playing = context.select<PlayerState, bool>((p) => p.isPlaying);
    if (wasPlaying && !_playing && _panel == _Panel.lyrics) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_playing && _panel == _Panel.lyrics) {
          _showChrome();
        }
      });
    } else if (!wasPlaying && _playing && _panel == _Panel.lyrics && !_chromeHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _playing && _panel == _Panel.lyrics && !_chromeHidden) {
          _scheduleIdle();
        }
      });
    }
    _isVideo = context.select<PlayerState, bool>((p) => p.isCurrentVideo);
    _duration = context.select<PlayerState, dynamic>((p) => p.duration);
    bool isFullBleed = false;
    try {
      isFullBleed = context.select<SettingsState, bool>(
        (s) => s.fullBleedArtworkPlayer,
      );
    } catch (_) {
      isFullBleed = SettingsState.instance.fullBleedArtworkPlayer;
    }
    final player = context.read<PlayerState>();

    final mq = MediaQuery.of(context);
    final size = mq.size;
    final safe = mq.padding;

    // Orientation: set BEFORE _syncTrack / the builders read it. On rotation
    // with a panel open, re-sync dock / body state (portrait docks the cover,
    // landscape never does).
    final land = size.width > size.height;
    if (land != _landscape) {
      _landscape = land;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncSystemUiForOrientation(land && (_open || _sheet.value > 0.05));
        final inPanel = _panel != _Panel.art;
        final dockTarget = (!land && inPanel) ? 1.0 : 0.0;
        // spring the dock instead of jumping: pause-scale, radius and halo
        // all follow it, so nothing pops during the rotation
        if (_open && !_reduceMotion && _dock.value != dockTarget) {
          _dock.springTo(dockTarget, spring: _kRotDockSpring, velocity: 0);
        } else {
          _dock.value = dockTarget;
        }
        if (_open && !_reduceMotion && land && inPanel) {
          _bodyIn.value = 0;
          _bodyIn.springTo(1.0, spring: _kRotDockSpring, velocity: 0);
        } else {
          _bodyIn.value = inPanel ? 1.0 : 0.0;
        }
        _bodyShowing = inPanel && _open;
        if (inPanel) setState(() => _bodyPanel = _panel);
      });
    }

    _syncTrack(track);
    _ensureBleed();
    _syncPlaying(_playing);

    if (_panel == _Panel.lyrics &&
        !player.isLoadingLyrics &&
        !player.hasLyrics) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_panel == _Panel.lyrics &&
            !player.isLoadingLyrics &&
            !player.hasLyrics) {
          _setPanel(_Panel.art);
        }
      });
    }

    // pre-mount the sheet once, so opening never builds it mid-animation
    _warmTimer ??= Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _warm = true);
    });

    _travel = size.height * _kSheetStartY; // sheet follows the finger 1:1

    final isExpanded = _open || _sheet.value > 0.05 || _docked;

    return PopScope(
      canPop: !isExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_landscape && _isVideo) {
          _exitLandscapeToPortrait();
          return;
        }
        if (_docked) {
          _setPanel(_Panel.art);
        } else if (_open || _sheet.value > 0.05) {
          _close();
        }
      },
      child: SizedBox.expand(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _buildScrim(),
            _buildMini(player, track, safe),
            _buildSheet(player, track, size, safe, isFullBleed),
            _buildArtOverlay(player, track, size, safe, isFullBleed),
            _buildNotifOverlay(size, safe),
          ],
        ),
      ),
    );
  }

  Widget _buildNotifOverlay(Size size, EdgeInsets safe) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sheet,
      builder: (_, child) =>
          (_open || _sheet.value > 0.15) ? child! : const SizedBox.shrink(),
      child: IslandNotificationOverlay(
        topOffset: size.width > size.height
            ? math.max(12.0, safe.top + 8.0)
            : math.max(54.0, safe.top + 4.0) + 46.0 + 8.0,
      ),
    ),
  );

  Widget _buildScrim() => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: _sheet,
        builder: (_, _) {
          final t = _sheet.value.clamp(0.0, 1.0);
          if (t <= 0.001) return const SizedBox.shrink();
          return ColoredBox(
            // ease-in: no early dark ramp
            color: Colors.black.withValues(
              alpha: _kScrimMax * Curves.easeIn.transform(t),
            ),
          );
        },
      ),
    ),
  );

  /* ───────────────────────── MINI PLAYER (Apple Music glass pill) ───────────────────────── */

  double _miniOpacity(double t) {
    final x = (t / _kMiniFadeSpan).clamp(0.0, 1.0);
    return 1 - x * x * (3 - 2 * x);
  }

  _MiniGeo _miniGeo(EdgeInsets safe) => _MiniGeo(
    widget.dockProgress.clamp(0.0, 1.0),
    widget.miniBottomOffset + safe.bottom,
  );

  Widget _buildMini(PlayerState player, dynamic track, EdgeInsets safe) {
    final g = _miniGeo(safe);
    final dp = g.dp;
    final glyph = lerpDouble(22.0, 24.0, dp)!;

    final pill = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openSheet(),
      onPanStart: _miniStart,
      onPanUpdate: _miniUpdate,
      onPanEnd: _miniEnd,
      onPanCancel: () => _miniEnd(DragEndDetails()),
      child: AppleGlass(
        borderRadius: BorderRadius.circular(g.h / 2),
        child: ListenableBuilder(
          listenable: LiquidGlassController.instance,
          builder: (context, _) {
            final fg = LiquidGlassController.instance.c.foreground;
            return Padding(
              // Balanced left inset for the capsule curve, perfectly aligned with artRect
              padding: EdgeInsets.only(left: g.insetLeft, right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: AnimatedBuilder(
                      animation: _miniX,
                      builder: (_, _) => Transform.translate(
                        offset: Offset(_miniX.value, 0),
                        child: Row(
                          children: [
                            // The overlay draws the (single) cover while the
                            // sheet is open / opening, so this one hides then.
                            // It keeps its size, so the text never shifts.
                            AnimatedBuilder(
                              animation: _sheet,
                              builder: (_, child) => Opacity(
                                opacity: (_open || _sheet.value > 0.001)
                                    ? 0.0
                                    : 1.0,
                                child: child,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    _kRadiusMini,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.24,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    _kRadiusMini,
                                  ),
                                  child: ValueListenableBuilder<double?>(
                                    valueListenable: player.videoAspectNotifier,
                                    builder: (_, aspect, _) {
                                      final ar = _isVideo
                                          ? _clampAr(aspect ?? (16 / 9))
                                          : 1.0;
                                      final w = g.artW(ar);
                                      return SizedBox(
                                        width: w,
                                        height: g.art,
                                        child: XfadeLayer(
                                          incoming:
                                              (_open || _sheet.value > 0.001)
                                              ? CoverImage(
                                                  (track.coverUrl as String?) ??
                                                      '',
                                                )
                                              : _TrackMediaView(
                                                  player: player,
                                                  coverUrl:
                                                      (track.coverUrl
                                                          as String?) ??
                                                      '',
                                                  isVideo: _isVideo,
                                                  videoFit: BoxFit.cover,
                                                  isMini: true,
                                                ),
                                          outgoing: (s) =>
                                              CoverImage(s.from.coverUrl),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: _kMiniGap),
                            Expanded(
                              child: RightEdgeFade(
                                child: _miniText(track, dp, fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  PressableScale(
                    onTap: player.togglePlay,
                    scale: 0.88,
                    child: SizedBox(
                      width: _kMiniBtn,
                      height: _kMiniBtn,
                      child: _PlayGlyph(
                        playing: _playing,
                        size: glyph,
                        color: fg,
                      ),
                    ),
                  ),
                  // next button: collapses to zero width in compact mode
                  ClipRect(
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: dp,
                      child: Opacity(
                        opacity: dp,
                        child: PressableScale(
                          onTap: _next,
                          scale: 0.88,
                          child: SizedBox(
                            width: _kMiniBtn,
                            height: _kMiniBtn,
                            child: Center(
                              child: SpringPop(
                                pulse: _nextPulse,
                                dx: 8,
                                scale: 0.14,
                                child: Icon(
                                  CupertinoIcons.forward_fill,
                                  color: fg,
                                  size: glyph,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    return Positioned(
      left: g.side,
      right: g.side,
      bottom: g.bottom,
      height: g.h,
      child: AnimatedSlide(
        offset: widget.hideMini ? const Offset(0, 3.5) : Offset.zero,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: widget.hideMini ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 200),
          child: AnimatedBuilder(
            animation: _sheet,
            child: pill,
            builder: (_, child) {
              final t = _sheet.value.clamp(0.0, 1.0);
              final o = _miniOpacity(t);
              return IgnorePointer(
                ignoring: widget.hideMini || (!_dragging && t > 0.3),
                child: Opacity(
                  opacity: widget.hideMini ? 0.0 : o,
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - o)),
                    child: Transform.scale(
                      scale: 1 - 0.04 * (1 - o),
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _miniText(dynamic track, double dp, [Color color = Colors.white]) {
    final titleSize = lerpDouble(13.0, 14.5, dp)!;
    final artistSize = lerpDouble(11.5, 12.5, dp)!;

    final artistString = track is Track
        ? track.artist
        : MediaNormalizer.formatArtists(track?.artist?.toString());

    final titleText = track is Track
        ? track.compactTitle
        : MediaNormalizer.cleanCompactTitle(track?.title?.toString());
    final titleStyle = TextStyle(
      fontFamily: 'SF Pro',
      color: color,
      fontSize: titleSize,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    );
    final artistStyle = TextStyle(
      fontFamily: 'SF Pro',
      color: color.withValues(alpha: 0.65),
      fontSize: artistSize,
      height: 1.2,
      fontWeight: FontWeight.w500,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CrossfadeTypewriterText(
          text: titleText,
          outgoingText: (s) => s.from.compactTitle,
          style: titleStyle,
          idleChild: SwapText(
            titleText,
            dir: _dir,
            style: titleStyle,
          ),
        ),
        CrossfadeTypewriterText(
          text: artistString,
          outgoingText: (s) => s.from.artist,
          style: artistStyle,
          idleChild: SwapText(
            artistString,
            dir: _dir,
            style: artistStyle,
          ),
        ),
      ],
    );
  }

  /* ───────────────────────── ARTWORK OVERLAY (the ONE morphing cover) ───────────────────────── */

  ({double w, double h}) _dockSize(double targetAr) {
    if (!_isVideo) return (w: 56.0, h: 56.0);
    if (targetAr >= 1.0) {
      return (w: 56.0, h: (56.0 / targetAr).clamp(28.0, 56.0));
    }
    return (w: (56.0 * targetAr).clamp(28.0, 56.0), h: 56.0);
  }

  Widget _buildArtOverlay(
    PlayerState player,
    dynamic track,
    Size size,
    EdgeInsets safe,
    bool isFullBleed,
  ) {
    return ValueListenableBuilder<double?>(
      valueListenable: player.videoAspectNotifier,
      builder: (context, aspect, _) {
        final targetAr = _isVideo ? _clampAr(aspect ?? (16 / 9)) : 1.0;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetAr),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (context, ar, _) {
            final url =
                ((_shownCover?.isNotEmpty == true
                    ? _shownCover
                    : (track?.coverUrl as String?))) ??
                '';
            final currentKey = ValueKey<String>(
              'cover-$url-${_isVideo ? 'v' : 'a'}',
            );

            final land = size.width > size.height;
            final landVideo = land && _isVideo;
            final bleed = isFullBleed && !_isVideo;
            final mini = _miniGeo(safe).artRect(size, ar);
            // Landscape: video flies out to FULL SCREEN, normal songs to the
            // square slot on the left. Portrait is unchanged.
            final rawTargetBig = _isVideo
                ? (land
                      ? _videoFullRect(size, ar)
                      : _videoBigRect(size, safe, ar))
                : land
                ? _landscapeArtRect(size, safe)
                : (bleed ? _bleedRect(size, safe) : _bigOrFallback(size, safe));
            return TweenAnimationBuilder<Rect?>(
              tween: RectTween(end: rawTargetBig),
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeOutCubic,
              builder: (context, animRect, _) {
                final targetBig = animRect ?? rawTargetBig;
                final dockSz = _dockSize(targetAr);
                final dockH = dockSz.h;
                final dockW = dockSz.w;
                final headerInset = (!land && !_isVideo && !isFullBleed)
                    ? _PortraitAudioGeo(size, safe).controlInset
                    : 24.0;
                final dockTop = safe.top + 29 + (56.0 - dockH) / 2;
                final docked = Rect.fromLTWH(headerInset, dockTop, dockW, dockH);
                final big = targetBig.size;

                final media = _TrackMediaView(
                  player: player,
                  coverUrl: url,
                  isVideo: _isVideo,
                  videoFit: BoxFit.contain,
                );

                final cover = RepaintBoundary(
                  child: SizedBox(
                    width: big.width,
                    height: big.height,
                    child: XfadeLayer(
                      motion: true,
                      incoming: AnimatedSwitcher(
                        duration:
                            CrossfadeController.instance.session.value != null
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, anim) {
                          final incoming = child.key == currentKey;
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset(
                                  (incoming ? 0.08 : -0.08) * _dir,
                                  0,
                                ),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          );
                        },
                        child: SizedBox.expand(
                          key: currentKey,
                          child: bleed
                              ? BleedArtworkImage(
                                  art: _isVideo ? null : _bleedArt,
                                  plain: media,
                                  dock: _dock,
                                  sheet: _sheet,
                                )
                              : media,
                        ),
                      ),
                      outgoing: (s) {
                        final a = bleed
                            ? BleedArtworkService.instance.peek(
                                _artworkUrl(s.from.coverUrl, s.from.id),
                              )
                            : null;
                        return a != null &&
                                _dock.value < 0.05 &&
                                _sheet.value > 0.92
                            ? RawImage(
                                image: a.image,
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.medium,
                              )
                            : CoverImage(s.from.coverUrl);
                      },
                    ),
                  ),
                );

                final bool fluidMesh = SettingsState.instance.fluidMeshBg;
                final glowColor = fluidMesh
                    ? (_bleedArt?.average ??
                          (_palette.isNotEmpty
                              ? _palette.first
                              : const Color(0xFFB4123A)))
                    : Colors.transparent;
                final glow = RepaintBoundary(
                  child: Center(
                    child: Container(
                      width: big.width * 0.88,
                      height: big.height * 0.88,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(big.width * 0.44),
                        boxShadow: [
                          BoxShadow(
                            color: glowColor.withValues(alpha: 0.5),
                            blurRadius: 60,
                            spreadRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
                final shadow = RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(big.width * 0.032),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 36,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                  ),
                );

                return Positioned.fill(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _sheet,
                      _dock,
                      _pause,
                      _artX,
                      _press,
                      _rot,
                    ]),
                    child: cover,
                    builder: (context, child) {
                      final t = _sheet.value.clamp(0.0, 1.0);
                      final d = _dock.value.clamp(0.0, 1.0).toDouble();

                      final dest = Rect.lerp(targetBig, docked, d)!;
                      final tgt = Rect.lerp(_rotFrom ?? dest, dest, _rotRaw)!;
                      _curRect = tgt;
                      final px = Curves.easeOutQuad.transform(t);
                      final sp = (t + px) / 2;
                      var cx = lerpDouble(mini.center.dx, tgt.center.dx, px)!;
                      var cy = lerpDouble(mini.center.dy, tgt.center.dy, t)!;
                      final rotT = _rotFrom == null ? 0.0 : 1.0 - _rotRaw;
                      final rotAng = _rotA0 * rotT;
                      if (rotT != 0.0) {
                        final nc = size.center(Offset.zero);
                        final vx = cx - nc.dx, vy = cy - nc.dy;
                        final cs = math.cos(rotAng), sn = math.sin(rotAng);
                        cx = nc.dx + vx * cs - vy * sn;
                        cy = nc.dy + vx * sn + vy * cs;
                      }

                      // landscape video lands edge to edge: radius melts to 0
                      final radius = lerpDouble(
                        _kRadiusMini,
                        landVideo
                            ? 0.0
                            : lerpDouble(
                                _kRadiusBig,
                                _isVideo ? 10.0 : _kRadiusDocked,
                                d,
                              )!,
                        t,
                      )!;

                      final pauseValue = bleed ? 1.0 : _pause.value;
                      final pressValue = bleed ? 1.0 : _press.value;
                      final pauseScale = (landVideo || bleed)
                          ? 1.0
                          : ((1 - (1 - pauseValue) * (1 - d) * t) * pressValue);
                      final dx = _artX.value * t * (1 - d);

                      final ww = lerpDouble(mini.width, tgt.width, sp)!;
                      final hh = lerpDouble(mini.height, tgt.height, sp)!;
                      final geomScale = math.max(
                        ww / big.width,
                        hh / big.height,
                      );
                      final s = geomScale * pauseScale;
                      final m =
                          Matrix4.translationValues(cx + dx, cy, 0) *
                          Matrix4.rotationZ(rotAng) *
                          Matrix4.diagonal3Values(s, s, 1) *
                          Matrix4.translationValues(
                            -big.width / 2,
                            -big.height / 2,
                            0,
                          );

                      final pauseHalo = bleed
                          ? 1.0
                          : _smooth((pauseValue - _kPaused) / (1 - _kPaused));
                      final haloO = landVideo
                          ? 0.0
                          : (_smooth((t - 0.9) / 0.1) *
                                    (1 - _smooth(d / 0.12)) *
                                    pauseHalo *
                                    _smooth((_rotV - 0.55) / 0.45))
                                .clamp(0.0, 1.0)
                                .toDouble();

                      final skipClip = bleed && d < 0.05 && t > 0.9;
                      // Landscape video: the cover flies to the full-screen rect
                      // (opening OR rotating) and dissolves into the sheet's own
                      // video at the very end.
                      final coverFade = landVideo
                          ? math.max(
                              1.0 - _smooth((t - 0.75) / 0.23),
                              1.0 - _smooth((_rotV - 0.8) / 0.18),
                            )
                          : 1.0;
                      final hidden =
                          (!_open && t <= 0.001) ||
                          (landVideo && coverFade <= 0.002);

                      return Offstage(
                        offstage: hidden,
                        child: Opacity(
                          opacity: coverFade,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                key: const ValueKey('halo'),
                                left: targetBig.left,
                                top: targetBig.top,
                                width: big.width,
                                height: big.height,
                                child: Transform.translate(
                                  offset: Offset(
                                    cx + dx - targetBig.center.dx,
                                    cy - targetBig.center.dy,
                                  ),
                                  child: IgnorePointer(
                                    child: Opacity(
                                      opacity: haloO,
                                      child: bleed ? glow : shadow,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                key: const ValueKey('cover'),
                                left: 0,
                                top: 0,
                                width: big.width,
                                height: big.height,
                                child: Transform(
                                  transform: m,
                                  child: IgnorePointer(
                                    ignoring: t < 0.95 || landVideo,
                                    child: Semantics(
                                      button: true,
                                      label: _docked
                                          ? 'Show album art'
                                          : 'Show lyrics',
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapDown: (_) {
                                          if ((!bleed || _docked) &&
                                              !_isVideo) {
                                            _press.springTo(
                                              0.94,
                                              spring: _kPressSpring,
                                            );
                                          }
                                        },
                                        onTapUp: (_) => _press.springTo(
                                          1,
                                          spring: _kReleaseSpring,
                                        ),
                                        onTapCancel: () => _press.springTo(
                                          1,
                                          spring: _kReleaseSpring,
                                        ),
                                        onTap: () {
                                          if (_docked) {
                                            _setPanel(_Panel.art);
                                            return;
                                          }
                                          if (_isVideo)
                                            return; // In art mode, video doesn't flip on tap
                                          _setPanel(_Panel.lyrics);
                                        },
                                        // landscape: the cover never docks, so swipe-to-skip stays on
                                        onPanStart: (_docked && !land)
                                            ? null
                                            : _artStart,
                                        onPanUpdate: (_docked && !land)
                                            ? null
                                            : _artUpdate,
                                        onPanEnd: (_docked && !land)
                                            ? null
                                            : _artEnd,
                                        onPanCancel: (_docked && !land)
                                            ? null
                                            : () => _artEnd(DragEndDetails()),
                                        child: ClipRRect(
                                          clipper: _WindowClipper(
                                            Size(
                                              ww / geomScale,
                                              hh / geomScale,
                                            ),
                                            radius / s,
                                          ),
                                          clipBehavior: skipClip
                                              ? Clip.none
                                              : Clip.antiAlias,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              child!,
                                              if (_isVideo && !land && t > 0.85)
                                                Positioned(
                                                  left: 12,
                                                  top: 12,
                                                  child: Opacity(
                                                    opacity:
                                                        ((((t - 0.85) / 0.15) *
                                                                    (1 -
                                                                        d *
                                                                            2.5)) *
                                                                _smooth(
                                                                  (_rotV -
                                                                          0.7) /
                                                                      0.3,
                                                                ))
                                                            .clamp(0.0, 1.0),
                                                    child: _SpringButton(
                                                      size: 42,
                                                      label:
                                                          'Expand video to landscape',
                                                      onTap:
                                                          _expandVideoToLandscape,
                                                      child: _vidDisc(
                                                        38,
                                                        const _BracketIcon(
                                                          size: 18,
                                                          color: Colors.white,
                                                          collapse: false,
                                                        ),
                                                      ),
                                                    ),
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
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /* ───────────────────────── FULL SHEET ───────────────────────── */

  Widget _buildSheet(
    PlayerState player,
    dynamic track,
    Size size,
    EdgeInsets safe,
    bool isFullBleed,
  ) {
    final bool fluidMesh = SettingsState.instance.fluidMeshBg;
    // Built ONCE per setState; the builders below reuse these instances.
    final backdrop = IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            // One opaque, artwork-derived field behind every player panel.
            if (fluidMesh)
              ClipRect(
                child: BleedBackdrop(
                  coverUrl: _bleedUrl,
                  trackId: track.id.toString(),
                  art: _bakeFailed ? null : _bleedArt,
                  pending:
                      _bleedArt == null &&
                      _bleedUrl.isNotEmpty &&
                      (!_bakeFailed || _nextBakeRetryAt != null),
                  // No alternate palette or panel-specific rendering mode.
                  // The service cache supplies the artwork-derived field.
                  fallbackColors: const [],
                  flowEnabled: !_reduceMotion,
                  managedArtwork: true,
                ),
              ),
          ],
        ),
      ),
    );
    final column = RepaintBoundary(
      child: _sheetColumn(player, track, safe, size, isFullBleed),
    );

    // Leaving the black landscape video: fade the black out instead of
    // snapping to the portrait backdrop.
    final veil = IgnorePointer(
      child: AnimatedBuilder(
        animation: _rot,
        builder: (_, _) {
          final a = _rotFromVideoLand ? 1.0 - _smooth(_rotV / 0.55) : 0.0;
          return Opacity(
            opacity: a,
            child: const ColoredBox(color: Colors.black),
          );
        },
      ),
    );

    // CONSTANT tree shape: the Opacity is ALWAYS present.
    final backdropLayer = AnimatedBuilder(
      animation: _sheet,
      child: backdrop,
      builder: (_, c) => Opacity(
        opacity: _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()),
        child: c,
      ),
    );

    // ClipRect: the sheet is exactly ONE rectangle, nothing can peek out of
    // its edges while it moves.
    final sheetBody = ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [backdropLayer, veil, column],
      ),
    );

    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _sheet,
        builder: (context, _) {
          final t = _sheet.value.clamp(0.0, 1.0).toDouble();
          final visible = _open || t > 0.001;
          if (!visible && !_warm) return const SizedBox.shrink();

          final y =
              (1 - t) * _travel; // starts 30% from bottom, 1:1 with the finger

          return TickerMode(
            enabled: visible,
            child: Offstage(
              offstage: !visible,
              child: IgnorePointer(
                ignoring: t < 0.02,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {}, // absorb taps: no click-through
                  child: Transform.translate(
                    offset: Offset(0, y),
                    child: sheetBody,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Top stop is tiny so the first row is never faded out. The child sits in
  /// its own RepaintBoundary so the mask never forces the list to re-raster.
  Widget _edgeFade(
    Widget child, {
    double topStop = 0.012,
    double bottomStop = 0.93,
  }) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [0, topStop, bottomStop, 1],
      ).createShader(r),
      child: RepaintBoundary(child: child),
    );
  }

  /// Scroll-to-dismiss for LYRICS only: pulling down past the top with a
  /// FINGER drags the sheet. (The queue does not dismiss any more.)
  Widget _dismissOnOverscroll(Widget child) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (_reordering || _landscape) return false;
        if (n is OverscrollNotification &&
            n.overscroll < 0 &&
            n.dragDetails != null) {
          if (!_dragging) _dragStart();
          _dragUpdate(-n.overscroll);
          return true;
        }
        if (n is ScrollEndNotification && _dragging) {
          _dragEnd(n.dragDetails?.velocity.pixelsPerSecond.dy ?? 0);
        }
        return false;
      },
      child: child,
    );
  }

  /// Lyrics fade completely out right above the seekbar. When the controls
  /// hide, the fade opens up to the bottom edge again. The lyrics sit in a
  /// RepaintBoundary, so animating the mask never re-rasters the lyrics.
  Widget _lyricsFade(Widget child) {
    return AnimatedBuilder(
      animation: _chrome,
      child: RepaintBoundary(child: child),
      builder: (_, c) {
        final h = _chrome.value.clamp(0.0, 1.0).toDouble();
        final end = lerpDouble(_lyricsFadeEnd, 1.0, h)!;
        final mid = lerpDouble(_lyricsFadeEnd - 0.09, 0.84, h)!;
        final start = lerpDouble(_lyricsFadeEnd - 0.24, 0.56, h)!;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Color(0x73000000),
              Colors.transparent,
            ],
            stops: [0, 0.008, start, mid, end],
          ).createShader(r),
          child: c,
        );
      },
    );
  }

  Widget _panelBody(dynamic track) {
    switch (_bodyPanel) {
      case _Panel.art:
        // empty: the artwork itself is drawn (and animated) by the overlay
        return const SizedBox.expand(key: ValueKey('art'));
      case _Panel.lyrics:
        final lyricsOwnerKey = context.select<PlayerState, String?>(
          (p) => p.lyricsTrackId,
        );
        final resolvedLyricsKey = lyricsOwnerKey ?? _trackKey;
        return RepaintBoundary(
          key: const ValueKey('lyrics-body'),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 460),
            transitionBuilder: (child, anim) {
              final isIncoming = child.key == ValueKey('lyrics-$resolvedLyricsKey');
              if (!isIncoming) {
                final outFade = CurvedAnimation(
                  parent: anim,
                  curve: const Interval(0.55, 1.0, curve: Curves.easeOut),
                );
                return FadeTransition(opacity: outFade, child: child);
              }
              final inFade = CurvedAnimation(
                parent: anim,
                curve: const Interval(0.45, 1.0, curve: Curves.easeOutCubic),
              );
              final inSlide = Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(inFade);
              return FadeTransition(
                opacity: inFade,
                child: SlideTransition(position: inSlide, child: child),
              );
            },
            layoutBuilder: (cur, prev) =>
                Stack(fit: StackFit.expand, children: [...prev, ?cur]),
            child: KeyedSubtree(
              key: ValueKey('lyrics-$resolvedLyricsKey'),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onPanelScroll,
                child: _dismissOnOverscroll(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
                    child: _lyricsFade(
                      // tickers run ONLY while nothing moves: the glide / drag /
                      // close own the whole frame budget
                      ValueListenableBuilder<bool>(
                        valueListenable: _dockGliding,
                        child:
                            widget.lyricsBuilder?.call(context) ??
                            LyricsSheet(
                              immersiveListenable: _lyricsImmersive,
                              lockTrackId: lyricsOwnerKey,
                            ),
                        builder: (_, gliding, lyrics) => TickerMode(
                          enabled: !gliding && _bodyShowing && _open,
                          child: lyrics!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      case _Panel.queue:
        // NO _dismissOnOverscroll here: pulling the queue down must never
        // close the player.
        return RepaintBoundary(
          key: const ValueKey('queue-body'),
          child: KeyedSubtree(
            key: const ValueKey('queue'),
            child: NotificationListener<ScrollNotification>(
              onNotification: _onPanelScroll,
              child: _edgeFade(
                QueuePanel(
                  onJumpTo: _jumpTo,
                  onPlayHistory: _playHistory,
                  onGoToArtist: widget.onGoToArtist,
                  onReorderingChanged: (v) => _reordering = v,
                ),
              ),
            ),
          ),
        );
    }
  }

  /// Fades [child] with the `_dock` spring. Opacity only: no layout happens
  /// during the glide. CONSTANT TREE SHAPE: the child is ALWAYS mounted
  /// (Opacity 0.0 skips painting but keeps the subtree alive).
  Widget _dockFade({
    bool inverse = false,
    double from = 0.0,
    bool withSheet = false, // also multiply by the sheet's own fade-in
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: withSheet ? Listenable.merge([_dock, _sheet]) : _dock,
      child: child,
      builder: (_, c) {
        final d = _dock.value.clamp(0.0, 1.0).toDouble();
        var f = inverse ? 1 - d : ((d - from) / (1 - from)).clamp(0.0, 1.0);
        if (withSheet) {
          f *= _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble());
        }
        f = f.clamp(0.0, 1.0).toDouble();
        return IgnorePointer(
          ignoring: f < 0.6,
          child: Opacity(opacity: f, child: c),
        );
      },
    );
  }

  /// Fades the heavy lyrics / queue body with `_bodyIn` (rises only after the
  /// cover has docked) and with its own steep sheet curve (gone by 70% open,
  /// so a closing swipe never paints it). Opacity 0 = NOT painted at all.
  Widget _bodyFade({required Widget child}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_bodyIn, _sheet, _rot]),
      child: child,
      builder: (_, c) {
        // the heavy body rotates too, but only fades in once it is mostly there
        final rs = _smooth((_rotV - 0.25) / 0.5);
        final f =
            _bodyIn.value.clamp(0.0, 1.0).toDouble() *
            _bodyAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()) *
            rs;
        return _applyMorph(
          _Slot.body,
          IgnorePointer(
            ignoring: f < 0.6,
            child: Opacity(opacity: f, child: c),
          ),
        );
      },
    );
  }

  /// Glides the bottom controls away (and back) with the `_chrome` spring.
  /// Constant tree shape: controls stay mounted.
  Widget _chromeCollapse({required Widget child}) {
    return AnimatedBuilder(
      animation: _chrome,
      child: child,
      builder: (_, c) {
        final h = _chrome.value.clamp(0.0, 1.0).toDouble();
        return IgnorePointer(
          ignoring: h > 0.35,
          child: RepaintBoundary(
            child: Opacity(
              opacity: (1 - h).clamp(0.0, 1.0),
              child: Transform.translate(offset: Offset(0, h * 240), child: c),
            ),
          ),
        );
      },
    );
  }

  /// Fades a (small) widget with the sheet's own fade-in. Constant tree shape.
  Widget _sheetFade({required Widget child}) {
    return AnimatedBuilder(
      animation: _sheet,
      child: child,
      builder: (_, c) => Opacity(
        opacity: _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()),
        child: c,
      ),
    );
  }

  /// Plain fade following `_chrome`.
  Widget _chromeFade({required Widget child}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_chrome, _rot]),
      child: child,
      builder: (_, c) => Opacity(
        opacity: ((1 - _chrome.value) * _rotStage(0.25))
            .clamp(0.0, 1.0)
            .toDouble(),
        child: c,
      ),
    );
  }

  /// Staggered rise-in of the controls as the sheet opens (and the reverse on
  /// close). [begin] is the sheet progress at which this element starts.
  Widget _rise({required double begin, required Widget child}) {
    final slot = _slotOf(begin);
    return AnimatedBuilder(
      animation: Listenable.merge([_sheet, _rot]),
      child: child,
      builder: (_, c) {
        final t = _sheet.value.clamp(0.0, 1.0);
        final v = ((t - begin) / (1 - begin)).clamp(0.0, 1.0);
        final e = Curves.easeOutCubic.transform(v);
        return _applyMorph(
          slot,
          Opacity(
            opacity: e,
            child: Transform.translate(
              offset: Offset(0, (1 - e) * 22),
              child: c,
            ),
          ),
        );
      },
    );
  }

  /// Blocks taps on empty gaps around visible bottom controls from falling
  /// through to underlying lyrics lines.
  Widget _bottomControlsHitShield({
    required Listenable animation,
    required bool Function() isActive,
  }) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, child) => IgnorePointer(ignoring: !isActive(), child: child),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        onDoubleTap: () {},
        onLongPress: () {},
      ),
    );
  }

  /// Soft shade behind the bottom controls (lyrics mode only).
  Widget _bottomBlur(double height, bool on) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          child: _chromeFade(
            child: const RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x00000000),
                      Color(0x12000000),
                      Color(0x30000000),
                    ],
                    stops: [0.0, 0.6, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheetColumn(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
    bool isFullBleed,
  ) {
    // ── LANDSCAPE: left artwork (drawn by the overlay) + right pane, or a
    // full-screen video. Same pointer Listener so the controls logic is shared.
    if (_landscape) {
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: (e) => _onPointerEnd(e, up: true),
        onPointerCancel: (e) => _onPointerEnd(e, up: false),
        child: _landscapeContent(player, track, safe, size),
      );
    }

    final isLyrics = _panel == _Panel.lyrics;
    final isQueue = _panel == _Panel.queue;
    // layout follows the MOUNTED body, so a fading-out queue never jumps
    // over the controls while it disappears
    final isQueueBody = _bodyPanel == _Panel.queue;

    final blurH = 300.0 + safe.bottom;

    // Vertical rhythm (bottom → top), anchored above the last row:
    //
    //   [ last row: Studio FX · Lyrics · Queue ]
    //        ↕ _kRowGap
    //   [ Previous · Play/Pause · Next ]
    //        ↕ _kRowGap
    //   [ seekbar + times ]
    //        ↕ gMeta
    //   [ title / artist row ]   (art mode only)
    final geo = _PortraitAudioGeo(size, safe);
    // Keep the existing video geometry; audio controls use the reference layout.
    final referenceAudio = !_isVideo && !isFullBleed;
    final transportH = referenceAudio ? geo.transportH : _kTransportH;
    final blockBottomInset = referenceAudio ? geo.blockBottom : _blockBottomInset(safe);
    final rowGap = referenceAudio ? geo.rowGap : _kRowGap;
    final seekH = referenceAudio ? geo.seekH : _kSeekH;
    final dockedBlockH = seekH + rowGap + transportH;
    final queueReserve = blockBottomInset + dockedBlockH + 8;
    final controlInset = referenceAudio ? geo.controlInset : 24.0;

    // lyrics finish fading just above the seekbar
    final regionTop = safe.top + 97;
    final regionH = math.max(1.0, size.height - regionTop);
    final dockedControlsTop = size.height - blockBottomInset - dockedBlockH;
    _lyricsFadeEnd = ((dockedControlsTop - 4 - regionTop) / regionH)
        .clamp(0.5, 0.98)
        .toDouble();

    final middleRegion = Expanded(
      child: AnimatedBuilder(
        animation: _chrome,
        builder: (_, child) {
          final h = _chrome.value.clamp(0.0, 1.0).toDouble();
          return Padding(
            padding: EdgeInsets.only(
              top: isQueueBody ? 4 : 0,
              // controls shown: the list stops above them. Controls hidden:
              // the list grows to the bottom edge. Never content under them.
              bottom: isQueueBody ? lerpDouble(queueReserve, 0, h)! : 0,
            ),
            child: child,
          );
        },
        child: SizedBox.expand(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: isQueueBody ? null : (_) => _dragStart(),
            onVerticalDragUpdate: isQueueBody
                ? null
                : (d) => _dragUpdate(d.delta.dy),
            onVerticalDragEnd: isQueueBody
                ? null
                : (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
            onVerticalDragCancel: isQueueBody ? null : () => _dragEnd(0),
            child: RepaintBoundary(
              // Body appears only AFTER the cover has docked (see _showBody),
              // so the glide itself never paints lyrics / queue.
              child: _bodyFade(
                child: AnimatedSwitcher(
                  // art <-> panel swaps are instant; only lyrics <-> queue
                  // cross-fades.
                  duration: Duration(milliseconds: _instantSwap ? 0 : 200),
                  transitionBuilder: (c, a) =>
                      FadeTransition(opacity: a, child: c),
                  layoutBuilder: (cur, prev) =>
                      Stack(fit: StackFit.expand, children: [...prev, ?cur]),
                  child: _panelBody(track),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final grabber = _sheetFade(
      child: Center(
        child: SizedBox(
          width: 140,
          child: Semantics(
            button: true,
            label: 'Close player',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              onPanStart: (_) => _dragStart(),
              onPanUpdate: (d) => _dragUpdate(d.delta.dy),
              onPanEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
              child: Padding(
                padding: EdgeInsets.only(top: safe.top + 12, bottom: 12),
                child: const SizedBox(width: 36, height: 5),
              ),
            ),
          ),
        ),
      ),
    );

    // Fixed height ALWAYS (it is never unmounted), so the lyrics region below
    // never gets resized while the cover glides.
    final compactHeader = _dockFade(
      withSheet: true,
      child: _compactHeader(player, track),
    );

    // Title row: fixed spot above the seekbar, fades out when the cover docks
    final meta = Positioned(
      left: 0,
      right: 0,
      bottom: referenceAudio
          ? geo.metaBottom
          : blockBottomInset + dockedBlockH + _kMetaGap,
      child: _chromeCollapse(
        child: _dockFade(
          inverse: true,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: controlInset),
            child: _rise(
              begin: 0.58,
              child: referenceAudio
                  ? SizedBox(
                      height: geo.metaH,
                      child: Center(child: _metaRow(track, referencePortrait: true)),
                    )
                  : _metaRow(track),
            ),
          ),
        ),
      ),
    );

    // Seekbar + transport: one fixed spot, identical in every mode.
    final controls = Positioned(
      left: 0,
      right: 0,
      bottom: blockBottomInset,
      child: _chromeCollapse(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: controlInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _rise(
                begin: 0.64,
                child: SizedBox(
                  height: referenceAudio ? seekH : null,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Padding(
                        padding: referenceAudio
                            ? EdgeInsets.zero
                            : const EdgeInsets.only(top: 2, bottom: 2),
                        child: XfadeLayer(
                          crossDissolve: true,
                          incoming: ScrubberSlider(
                            key: ValueKey(_trackKey),
                            positionNotifier: player.positionNotifier,
                            duration: _duration,
                            referenceStyle: referenceAudio,
                            onSeek: (pos) => player.seek(pos),
                            activeColor: _seekTint.withValues(alpha: 0.62),
                            trackColor: _seekTint.withValues(alpha: referenceAudio ? 0.30 : 0.22),
                            timeColor: Colors.white.withValues(alpha: referenceAudio ? 0.43 : 0.55),
                            middleWidget: (!isLyrics && !isQueue)
                                ? Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: referenceAudio ? 3 : 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: referenceAudio ? 0.12 : 0.16),
                                      borderRadius: BorderRadius.circular(referenceAudio ? 6 : 10),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.waveform,
                                          size: 11,
                                          color: Colors.white.withValues(
                                            alpha: referenceAudio ? 0.65 : 0.85,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _qualityLabel(track),
                                          style: TextStyle(
                                            fontFamily: 'SF Pro',
                                            fontSize: referenceAudio ? 10.5 : 10,
                                            fontWeight: referenceAudio ? FontWeight.w500 : FontWeight.w600,
                                            color: Colors.white.withValues(alpha: referenceAudio ? 0.75 : 1.0),
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : null,
                          ),
                          outgoing: (s) => ScrubberSlider(
                            positionNotifier:
                                CrossfadeController.instance.outPosition,
                            duration: s.fromDuration,
                            referenceStyle: referenceAudio,
                            enabled: false,
                            onSeek: (_) {},
                            activeColor: _seekTint.withValues(alpha: 0.62),
                            trackColor: _seekTint.withValues(alpha: referenceAudio ? 0.30 : 0.22),
                            timeColor: Colors.white.withValues(alpha: referenceAudio ? 0.43 : 0.55),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: rowGap),
              _rise(
                begin: 0.70,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: SizedBox(
                      height: transportH,
                      child: _transport(
                        player,
                        referenceWidth: referenceAudio ? geo.transportW : null,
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

    // Last row: preserve button designs and pin the reference spacing to safe area.
    final tools = Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: _chromeCollapse(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, referenceAudio ? geo.toolsBottom : safe.bottom + 16),
              child: _rise(
                begin: 0.76,
                child: _tools(
                  isLyrics,
                  hasLyrics: player.hasLyrics || player.isLoadingLyrics,
                  maxWidth: referenceAudio ? geo.toolsW : 260.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final content = Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            _rotReveal(begin: 0.04, slide: false, child: grabber),
            _rotReveal(begin: 0.08, child: compactHeader),
            middleRegion,
          ],
        ),
        _bottomBlur(blurH, isLyrics),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: queueReserve,
          child: _bottomControlsHitShield(
            animation: _chrome,
            isActive: () =>
                (isLyrics || _bodyPanel == _Panel.lyrics) &&
                _chrome.value.clamp(0.0, 1.0) <= 0.35,
          ),
        ),
        meta,
        controls,
        tools,
        Positioned(
          top: safe.top + 8,
          left: 0,
          right: 0,
          child: Center(
            child: _rotReveal(
              begin: 0.04,
              slide: false,
              child: _sheetFade(
                child: _chromeFade(
                  child: (isLyrics || isQueue)
                      ? const SizedBox.shrink()
                      : _buildMediaModeSwitchTopIcon(player),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerEnd(e, up: true),
      onPointerCancel: (e) => _onPointerEnd(e, up: false),
      child: content,
    );
  }

  /* ───────────────────────── LANDSCAPE ───────────────────────── */

  Widget _landscapeContent(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
  ) {
    if (_isVideo) return _landscapeVideo(player, track, safe, size);

    final art = _landscapeArtRect(size, safe);
    final hasLyrics = player.hasLyrics || player.isLoadingLyrics;
    _lyricsFadeEnd = 0.99;

    final pad = _landscapePad(size);
    final symSafe = math.max(safe.left, safe.right);
    final paneLeft = art.right + 40;
    final paneRight = math.max(symSafe + pad, size.width - paneLeft - 560);
    final fullRight = math.max(12.0, symSafe + 12.0);

    Widget buildControlsColumn(double w, double h, bool spaceBetween) {
      final transportH = (h * 0.30).clamp(68.0, 92.0).toDouble();
      return SizedBox(
        width: w,
        height: spaceBetween ? h : null,
        child: Column(
          mainAxisSize: spaceBetween ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: spaceBetween
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _rise(begin: 0.58, child: _metaRow(track, compact: true)),
            _rise(
              begin: 0.64,
              child: XfadeLayer(
                crossDissolve: true,
                incoming: ScrubberSlider(
                  positionNotifier: player.positionNotifier,
                  duration: _duration,
                  onSeek: (pos) => player.seek(pos),
                  activeColor: _seekTint.withValues(alpha: 0.65),
                  trackColor: _seekTint.withValues(alpha: 0.22),
                  timeColor: Colors.white.withValues(alpha: 0.55),
                  middleWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.waveform,
                        size: 11,
                        color: Colors.white.withValues(alpha: 0.58),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Lossless',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.58),
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ),
                ),
                outgoing: (s) => ScrubberSlider(
                  positionNotifier: CrossfadeController.instance.outPosition,
                  duration: s.fromDuration,
                  onSeek: (_) {},
                  activeColor: _seekTint.withValues(alpha: 0.65),
                  trackColor: _seekTint.withValues(alpha: 0.22),
                  timeColor: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
            _rise(
              begin: 0.70,
              child: SizedBox(
                height: transportH,
                child: _transportLandscape(player, w, transportH),
              ),
            ),
            _rise(
              begin: 0.74,
              child: _LandscapeVolumeSlider(
                player: player,
                activeColor: _seekTint.withValues(alpha: 0.68),
                trackColor: _seekTint.withValues(alpha: 0.22),
              ),
            ),
          ],
        ),
      );
    }

    final controls = AnimatedBuilder(
      animation: _bodyIn,
      builder: (_, c) {
        final b = _smooth(_bodyIn.value);
        return IgnorePointer(
          ignoring: b > 0.1,
          child: Opacity(
            opacity: (1 - b).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 12 * b),
              child: Transform.scale(scale: 1 - 0.05 * b, child: c),
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (_, box) {
            final w = box.maxWidth; // == header width == tools width
            final h = box.maxHeight;
            final spaceBetween = h >= 210;
            if (spaceBetween) {
              return buildControlsColumn(w, h, true);
            }
            return Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: buildControlsColumn(w, h, false),
              ),
            );
          },
        ),
      ),
    );

    final body = AnimatedBuilder(
      animation: _bodyIn,
      builder: (_, c) {
        final b = _smooth(_bodyIn.value);
        return IgnorePointer(
          ignoring: b < 0.5,
          child: Opacity(
            opacity: b,
            child: Transform.translate(
              offset: Offset(0, 22 * (1 - b)),
              child: c,
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: _bodyFade(
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: _instantSwap ? 0 : 200),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
            layoutBuilder: (cur, prev) =>
                Stack(fit: StackFit.expand, children: [...prev, ?cur]),
            child: _panelBody(track),
          ),
        ),
      ),
    );

    // Default: Lyrics + Queue centered at bottom. When one is open, the other
    // collapses and the active button glides to the full right side so content
    // uses the entire bottom area cleanly for both Lyrics and Queue.
    final tools = Positioned(
      left: paneLeft,
      right: 0,
      bottom: size.height - art.bottom,
      child: AnimatedBuilder(
        animation: Listenable.merge([_bodyIn, _rot]),
        builder: (_, _) {
          final b = _smooth(_bodyIn.value);
          final hf = (1 - b).clamp(0.0, 1.0);
          final inLyrics = _panel == _Panel.lyrics;
          final inQueue = _panel == _Panel.queue;
          final hideLyrics = _bodyPanel == _Panel.queue;
          final hideQueue = _bodyPanel == _Panel.lyrics;
          final anyPanel = _bodyPanel != _Panel.art;
          final rightEdge = lerpDouble(paneRight, fullRight, b)!;

          Widget slot(bool hide, Widget child) => ClipRect(
            child: Align(
              widthFactor: hide ? hf : 1.0,
              child: Opacity(
                opacity: hide ? hf : 1.0,
                child: IgnorePointer(ignoring: hide && b > 0.3, child: child),
              ),
            ),
          );

          final inner = Padding(
            padding: EdgeInsets.only(right: rightEdge),
            child: Align(
              alignment: Alignment(lerpDouble(0.0, 1.0, b)!, 0.0),
              child: ValueListenableBuilder<Track?>(
                valueListenable: player.counterpartTrackNotifier,
                builder: (_, counterpart, _) {
                  final hasCounterpart = counterpart != null;
                  final gap = hasCounterpart
                      ? (anyPanel ? 40.0 * hf : 40.0)
                      : (anyPanel ? 104.0 * hf : 104.0);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      slot(
                        hideLyrics,
                        PlateButton(
                          size: 46,
                          active: inLyrics,
                          onTap: hasLyrics
                              ? () => _togglePanel(_Panel.lyrics)
                              : null,
                          child: Opacity(
                            opacity: hasLyrics ? 1.0 : 0.28,
                            child: SpringPop(
                              trigger: inLyrics,
                              scale: 0.3,
                              child: Icon(
                                inLyrics
                                    ? CupertinoIcons.quote_bubble_fill
                                    : CupertinoIcons.quote_bubble,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: gap),
                      if (hasCounterpart) ...[
                        slot(
                          anyPanel,
                          ValueListenableBuilder<bool>(
                            valueListenable:
                                player.isSwitchingMediaModeNotifier,
                            builder: (_, switching, _) => PlateButton(
                              size: 46,
                              onTap: switching
                                  ? null
                                  : () {
                                      HapticFeedback.lightImpact();
                                      player.toggleSongVideoMode();
                                    },
                              child: switching
                                  ? const CupertinoActivityIndicator(
                                      color: Colors.white,
                                      radius: 9,
                                    )
                                  : const Icon(
                                      CupertinoIcons.videocam_fill,
                                      size: 22,
                                    ),
                            ),
                          ),
                        ),
                        SizedBox(width: gap),
                      ],
                      slot(
                        hideQueue,
                        PlateButton(
                          size: 46,
                          active: inQueue,
                          onTap: () => _togglePanel(_Panel.queue),
                          child: SpringPop(
                            trigger: inQueue,
                            scale: 0.3,
                            child: const Icon(
                              CupertinoIcons.list_bullet,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          return _applyMorph(_Slot.tools, inner);
        },
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: paneLeft,
          right: paneRight,
          top: art.top + 4,
          bottom: size.height - art.bottom,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              body,
              Positioned.fill(top: 0, bottom: 54, child: controls),
            ],
          ),
        ),
        Positioned(
          left: paneLeft,
          right: 0,
          bottom: size.height - art.bottom,
          height: 54,
          child: _bottomControlsHitShield(
            animation: Listenable.merge([_chrome, _bodyIn]),
            isActive: () =>
                (_panel == _Panel.lyrics || _bodyPanel == _Panel.lyrics) &&
                _bodyIn.value > 0.1 &&
                _chrome.value.clamp(0.0, 1.0) <= 0.35,
          ),
        ),
        tools,
      ],
    );
  }

  /// Round dark disc behind the video buttons.
  Widget _vidDisc(double size, Widget icon) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Color(0x66000000),
    ),
    child: icon,
  );

  /// Full-screen landscape video.
  ///  • video layer fades in at the END of the rotation morph (the flying
  ///    cover dissolves into it), controls spring in after that
  ///  • tap = controls, double-tap L/R = ∓10s, pinch = fit/fill,
  ///    swipe down = exit, prev / next track in the transport row
  Widget _landscapeVideo(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
  ) {
    final title = track is Track
        ? track.title
        : MediaNormalizer.cleanTitle(track?.title?.toString());
    final artist = track is Track
        ? track.artist
        : MediaNormalizer.formatArtists(track?.artist?.toString());
    // Symmetric horizontal margin clearing camera cutouts evenly on both sides
    final edgeX = math.max(24.0, math.max(safe.left, safe.right) + 12.0);

    double fillOf(double? aspect) {
      final fit = _videoFullRect(size, _clampAr(aspect ?? (16 / 9)));
      return math.max(size.width / fit.width, size.height / fit.height);
    }

    final black = AnimatedBuilder(
      animation: _rot,
      builder: (_, _) => Opacity(
        opacity: _smooth(_rotV / 0.5),
        child: const ColoredBox(color: Colors.black),
      ),
    );

    final videoLayer = RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: player.videoAspectNotifier,
        builder: (_, aspect, _) {
          final fs = fillOf(aspect);
          return AnimatedBuilder(
            animation: Listenable.merge([_fillC, _rot]),
            child: _TrackMediaView(
              player: player,
              coverUrl: _shownCover ?? '',
              isVideo: true,
              videoFit: BoxFit.contain,
            ),
            builder: (_, c) => Opacity(
              opacity: _smooth((_rotV - 0.6) / 0.3),
              child: Transform.scale(
                scale: lerpDouble(1.0, fs, _fillC.value)!,
                child: c,
              ),
            ),
          );
        },
      ),
    );

    final ui = RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: player.videoAspectNotifier,
        builder: (_, aspect, _) {
          final canFill = fillOf(aspect) > 1.02;
          return AnimatedBuilder(
            animation: Listenable.merge([_videoUiC, _rot, _fillC]),
            builder: (_, _) {
              final v = _videoUiC.value;
              final o =
                  v.clamp(0.0, 1.0).toDouble() * _smooth((_rotV - 0.7) / 0.3);
              final pop = 0.92 + 0.08 * v.clamp(0.0, 1.06);
              return IgnorePointer(
                ignoring: o < 0.5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: o,
                      child: const ColoredBox(color: Color(0x66000000)),
                    ),
                    // exit (top left)
                    Positioned(
                      top: safe.top + 16,
                      left: edgeX,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, -14 * (1 - o)),
                          child: Transform.scale(
                            scale: pop,
                            child: _SpringButton(
                              size: 52,
                              label: 'Exit full screen',
                              onTap: _exitLandscapeToPortrait,
                              child: _vidDisc(
                                46,
                                const Icon(
                                  CupertinoIcons.xmark,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // lyrics syncer (top center, when lyrics are turned on)
                    Positioned(
                      top: safe.top + 16,
                      left: edgeX + 184,
                      right: edgeX + 184,
                      child:
                          Selector<PlayerState, ({bool synced, bool hasLines})>(
                            selector: (_, p) => (
                              synced: p.lyricsSynced,
                              hasLines: p.lyricsLines.isNotEmpty,
                            ),
                            builder: (_, data, _) {
                              final showSyncer =
                                  _videoLyrics && data.synced && data.hasLines;
                              return Align(
                                alignment: Alignment.topCenter,
                                child: IgnorePointer(
                                  ignoring: !showSyncer,
                                  child: AnimatedOpacity(
                                    opacity: showSyncer ? o : 0.0,
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    child: Transform.translate(
                                      offset: Offset(0, -14 * (1 - o)),
                                      child: Transform.scale(
                                        scale: pop * (showSyncer ? 1.0 : 0.94),
                                        child: SizedBox(
                                          height: 52,
                                          child: Center(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: VideoLyricsSyncBar(
                                                offsetMs: _videoLyricsOffsetMs,
                                                onStep: _stepVideoLyricsOffset,
                                                onReset:
                                                    _resetVideoLyricsOffset,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                    ),
                    // lyrics + switch to song + fit/fill (top right)
                    Positioned(
                      top: safe.top + 16,
                      right: edgeX,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, -14 * (1 - o)),
                          child: Transform.scale(
                            scale: pop,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ValueListenableBuilder<Track?>(
                                  valueListenable:
                                      player.counterpartTrackNotifier,
                                  builder: (_, counterpart, _) {
                                    final hasNextBtn =
                                        counterpart != null || canFill;
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        right: hasNextBtn ? 10 : 0,
                                      ),
                                      child: _SpringButton(
                                        size: 52,
                                        label: _videoLyrics
                                            ? 'Hide lyrics'
                                            : 'Show lyrics',
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          setState(
                                            () => _videoLyrics = !_videoLyrics,
                                          );
                                          if (_videoLyrics) {
                                            player.requestLyricsNow();
                                          }
                                          _pokeVideoUi();
                                        },
                                        child: Container(
                                          width: 46,
                                          height: 46,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: _videoLyrics
                                                ? Colors.white.withValues(
                                                    alpha: 0.28,
                                                  )
                                                : const Color(0x66000000),
                                            border: _videoLyrics
                                                ? Border.all(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.55,
                                                        ),
                                                    width: 1.0,
                                                  )
                                                : null,
                                          ),
                                          child: Icon(
                                            _videoLyrics
                                                ? CupertinoIcons
                                                      .quote_bubble_fill
                                                : CupertinoIcons.quote_bubble,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                ValueListenableBuilder<Track?>(
                                  valueListenable:
                                      player.counterpartTrackNotifier,
                                  builder: (_, counterpart, _) {
                                    if (counterpart == null) {
                                      return const SizedBox.shrink();
                                    }
                                    return ValueListenableBuilder<bool>(
                                      valueListenable:
                                          player.isSwitchingMediaModeNotifier,
                                      builder: (_, switching, _) => Padding(
                                        padding: EdgeInsets.only(
                                          right: canFill ? 10 : 0,
                                        ),
                                        child: _SpringButton(
                                          size: 52,
                                          label: 'Switch to Song',
                                          onTap: switching
                                              ? () {}
                                              : () {
                                                  HapticFeedback.lightImpact();
                                                  player.toggleSongVideoMode();
                                                  _pokeVideoUi();
                                                },
                                          child: _vidDisc(
                                            46,
                                            switching
                                                ? const CupertinoActivityIndicator(
                                                    color: Colors.white,
                                                    radius: 9,
                                                  )
                                                : const Icon(
                                                    CupertinoIcons.music_note_2,
                                                    color: Colors.white,
                                                    size: 20,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                if (canFill)
                                  _SpringButton(
                                    size: 52,
                                    label: _videoFill
                                        ? 'Fit to screen'
                                        : 'Fill screen',
                                    onTap: _toggleFill,
                                    child: _vidDisc(
                                      46,
                                      Icon(
                                        _videoFill
                                            ? CupertinoIcons
                                                  .arrow_down_right_arrow_up_left
                                            : CupertinoIcons
                                                  .arrow_up_left_arrow_down_right,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // -10 · play / pause · +10
                    Center(
                      child: Opacity(
                        opacity: o,
                        child: Transform.scale(
                          scale: pop,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SkipSpinButton(
                                size: 72,
                                forward: false,
                                pulse: _skipBackPulse,
                                label: 'Back 10 seconds',
                                onTap: () => _skip(-10),
                                child: _vidDisc(
                                  66,
                                  const Icon(
                                    CupertinoIcons.gobackward_10,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 30),
                              _SpringButton(
                                size: 96,
                                label: _playing ? 'Pause' : 'Play',
                                pressedScale: 0.9,
                                onTap: () {
                                  player.togglePlay();
                                  _pokeVideoUi();
                                },
                                child: _vidDisc(
                                  90,
                                  _PlayGlyph(playing: _playing, size: 44),
                                ),
                              ),
                              const SizedBox(width: 30),
                              _SkipSpinButton(
                                size: 72,
                                forward: true,
                                pulse: _skipFwdPulse,
                                label: 'Forward 10 seconds',
                                onTap: () => _skip(10),
                                child: _vidDisc(
                                  66,
                                  const Icon(
                                    CupertinoIcons.goforward_10,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // artist · title · seekbar (bottom)
                    Positioned(
                      left: edgeX,
                      right: edgeX,
                      bottom: safe.bottom + 14,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, 22 * (1 - o)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MarqueeScroll(
                                resetKey: _trackKey,
                                animate: _playing,
                                child: Text(
                                  artist,
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro',
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              MarqueeScroll(
                                resetKey: _trackKey,
                                animate: _playing,
                                child: Text(
                                  title,
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro Display',
                                    color: Colors.white,
                                    fontSize: 26,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              XfadeLayer(
                                crossDissolve: true,
                                incoming: ScrubberSlider(
                                  positionNotifier: player.positionNotifier,
                                  duration: _duration,
                                  onSeek: (pos) {
                                    player.seek(pos);
                                    _pokeVideoUi();
                                  },
                                  activeColor: Colors.white,
                                  trackColor: Colors.white.withValues(
                                    alpha: 0.3,
                                  ),
                                  timeColor: Colors.white.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                                outgoing: (s) => ScrubberSlider(
                                  positionNotifier:
                                      CrossfadeController.instance.outPosition,
                                  duration: s.fromDuration,
                                  onSeek: (_) {},
                                  activeColor: Colors.white,
                                  trackColor: Colors.white.withValues(
                                    alpha: 0.3,
                                  ),
                                  timeColor: Colors.white.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _onVideoTapUp(d.localPosition, size),
      onScaleStart: (_) {
        _vidX.stop();
        _vidScale = 1.0;
        _vidDrag = 0.0;
        _vidDragX = 0.0;
      },
      onScaleUpdate: (d) {
        if (d.pointerCount >= 2) {
          _vidScale = d.scale;
        } else {
          _vidDrag += d.focalPointDelta.dy;
          _vidDragX += d.focalPointDelta.dx;
          if (_vidDragX.abs() > _vidDrag.abs()) {
            _vidX.value += d.focalPointDelta.dx * 0.78;
          }
        }
      },
      onScaleEnd: (d) {
        final vx = d.velocity.pixelsPerSecond.dx;
        final vy = d.velocity.pixelsPerSecond.dy;
        if (_vidScale > 1.12 && !_videoFill) {
          _toggleFill();
        } else if (_vidScale < 0.88 && _videoFill) {
          _toggleFill();
        } else if (_vidScale == 1.0 &&
            _vidDragX.abs() > _vidDrag.abs() * 1.2 &&
            (_vidDragX.abs() > 60 ||
                (_vidDragX.abs() > 25 && vx.abs() > 450))) {
          if (_vidDragX < 0) {
            _next();
          } else {
            _prev();
          }
        } else if (_vidScale == 1.0 &&
            (_vidDrag > 90 || (_vidDrag > 30 && vy > 900))) {
          _exitLandscapeToPortrait(); // swipe down
        }
        _vidX.springTo(0, spring: kSoftSpring, velocity: vx * 0.65);
        _vidScale = 1.0;
        _vidDrag = 0.0;
        _vidDragX = 0.0;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          black,
          AnimatedBuilder(
            animation: _vidX,
            child: videoLayer,
            builder: (_, c) {
              final x = _vidX.value;
              if (x == 0.0) return c!;
              final op = (1.0 - (x.abs() / (size.width * 0.75)))
                  .clamp(0.45, 1.0)
                  .toDouble();
              return Opacity(
                opacity: op,
                child: Transform.translate(offset: Offset(x, 0), child: c),
              );
            },
          ),
          Positioned.fill(
            child: IgnorePointer(child: _SkipFlashLayer(flash: _skipFlash)),
          ),
          if (_videoLyrics)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_videoUiC, _rot]),
                  builder: (_, _) {
                    final uiO = _videoUiC.value.clamp(0.0, 1.0).toDouble();
                    final rotO = _smooth((_rotV - 0.65) / 0.35);
                    return Opacity(
                      opacity: rotO,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: edgeX,
                          right: edgeX,
                          bottom: safe.bottom + 18 + 98 * uiO,
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child:
                              Selector<
                                PlayerState,
                                ({
                                  List<Map<String, dynamic>> lines,
                                  bool synced,
                                })
                              >(
                                selector: (_, p) => (
                                  lines: p.lyricsLines,
                                  synced: p.lyricsSynced,
                                ),
                                builder: (_, data, _) =>
                                    VideoLyricsGlassCaption(
                                      rawLines: data.lines,
                                      isSynced: data.synced,
                                      position: player.positionNotifier,
                                      isPlaying: _playing,
                                      visible: _videoLyrics,
                                      offsetMs: _videoLyricsOffsetMs,
                                    ),
                              ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ui,
        ],
      ),
    );
  }

  String _qualityLabel(dynamic track) {
    if (track is Track) {
      final label = widget.audioQualityLabel?.call(track)?.trim();
      if (label != null && label.isNotEmpty) return label;
    }
    return 'Audio';
  }

  Widget _metaText(dynamic t, {bool compact = false, bool header = false, bool referencePortrait = false}) {
    final titleText = header
        ? (t is Track
              ? t.compactTitle
              : MediaNormalizer.cleanCompactTitle(t?.title?.toString()))
        : (t is Track
              ? t.title
              : MediaNormalizer.cleanTitle(t?.title?.toString()));
    final titleStyle = header
        ? const TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white,
            fontSize: 16.5,
            height: 21 / 16.5,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.25,
          )
        : TextStyle(
            fontFamily: 'SF Pro Display',
            color: Colors.white,
            fontSize: referencePortrait ? 20 : (compact ? 21 : 22),
            height: referencePortrait ? 24 / 20 : (compact ? 26 / 21 : 28 / 22),
            fontWeight: referencePortrait ? FontWeight.w500 : FontWeight.w700,
            letterSpacing: referencePortrait ? -0.35 : -0.45,
          );
    final artistStyle = header
        ? TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 14.5,
            height: 19 / 14.5,
            fontWeight: FontWeight.w400,
          )
        : TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white.withValues(alpha: referencePortrait ? 0.60 : 0.75),
            fontSize: referencePortrait ? 19 : (compact ? 17.5 : 17),
            height: referencePortrait ? 23 / 19 : (compact ? 22 / 17.5 : 22 / 17),
            fontWeight: referencePortrait ? FontWeight.w400 : FontWeight.w500,
          );

    final artistLabel = _artistsOf(t).map((a) => a.name).join(', ');
    final titleIdle = referencePortrait && t is Track &&
            (widget.isExplicitTrack?.call(t) ?? false)
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwapText(titleText, dir: _dir, style: titleStyle),
              const SizedBox(width: 6),
              const _ExplicitTrackBadge(),
            ],
          )
        : SwapText(titleText, dir: _dir, style: titleStyle);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showMediaNavigationSheet(t),
          child: MarqueeScroll(
            resetKey: _trackKey,
            animate: _playing,
            child: CrossfadeTypewriterText(
              text: titleText,
              outgoingText: (s) => header ? s.from.compactTitle : s.from.title,
              style: titleStyle,
              idleChild: titleIdle,
            ),
          ),
        ),
        MarqueeScroll(
          resetKey: _trackKey,
          animate: _playing,
          child: CrossfadeTypewriterText(
            text: artistLabel,
            outgoingText: (s) => s.from.displayArtists,
            style: artistStyle,
            idleChild: InteractiveArtistsText(
              artists: _artistsOf(t),
              style: artistStyle,
              onTapArtist: (_) => _showMediaNavigationSheet(t),
            ),
          ),
        ),
      ],
    );
  }

  Widget _compactHeader(PlayerState player, dynamic track) {
    final mqSize = MediaQuery.sizeOf(context);
    final mqSafe = MediaQuery.paddingOf(context);
    final isPortrait = mqSize.width <= mqSize.height;
    final headerInset =
        (isPortrait &&
            !_isVideo &&
            !SettingsState.instance.fullBleedArtworkPlayer)
        ? _PortraitAudioGeo(mqSize, mqSafe).controlInset
        : 24.0;
    return ValueListenableBuilder<double?>(
      valueListenable: player.videoAspectNotifier,
      builder: (_, aspect, _) {
        final targetAr = _isVideo ? _clampAr(aspect ?? (16 / 9)) : 1.0;
        final dockW = _dockSize(targetAr).w;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _dragStart(),
          onPanUpdate: (d) => _dragUpdate(d.delta.dy),
          onPanEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
          child: Padding(
            padding: EdgeInsets.fromLTRB(headerInset, 0, headerInset, 12),
            child: Row(
              children: [
                // placeholder: the overlay artwork docks exactly here
                SizedBox(width: dockW, height: 56),
                const SizedBox(width: 12),
                Expanded(
                  child: _metaText(track, header: true),
                ),
                const SizedBox(width: 8),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListenableBuilder(
                        listenable: LibraryStore.instance,
                        builder: (context, _) => PopLikeButton(
                          liked: LibraryStore.instance.isLikedId(
                            track?.id?.toString() ?? _trackKey,
                          ),
                          onToggle: () => _toggleLike(track),
                          size: 28,
                          hitSize: 44,
                          iconSize: 16,
                        ),
                      ),
                      PlayerMoreButton(
                        onTap: () => _showTrackMenu(track),
                        icon: CupertinoIcons.ellipsis_vertical,
                        size: 28,
                        hitSize: 44,
                        iconSize: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMediaModeSwitchTopIcon(PlayerState player) {
    return ValueListenableBuilder<Track?>(
      valueListenable: player.counterpartTrackNotifier,
      builder: (_, counterpart, _) {
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: counterpart == null
              ? const SizedBox.shrink(key: ValueKey('no_cp'))
              : ValueListenableBuilder<bool>(
                  key: const ValueKey('has_cp'),
                  valueListenable: player.isSwitchingMediaModeNotifier,
                  builder: (_, switching, _) {
                    final toVideo = !_isVideo;
                    return Semantics(
                      button: true,
                      label: toVideo ? 'Switch to Video' : 'Switch to Song',
                      child: PressableScale(
                        scale: 0.94,
                        onTap: switching
                            ? null
                            : () {
                                HapticFeedback.lightImpact();
                                player.toggleSongVideoMode();
                              },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: switching ? 0.16 : 0.10,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: switching
                                ? const SizedBox(
                                    key: ValueKey('switching'),
                                    width: 14,
                                    height: 14,
                                    child: CupertinoActivityIndicator(
                                      color: Colors.white,
                                      radius: 7,
                                    ),
                                  )
                                : Icon(
                                    toVideo
                                        ? CupertinoIcons.play_rectangle_fill
                                        : CupertinoIcons.music_note,
                                    key: ValueKey(toVideo),
                                    color: Colors.white.withValues(alpha: 0.92),
                                    size: 15,
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }

  Widget _metaRow(dynamic track, {bool compact = false, bool referencePortrait = false}) {
    final text = _metaText(
      track,
      compact: compact,
      referencePortrait: referencePortrait,
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: LibraryStore.instance,
          builder: (context, _) {
            final liked = LibraryStore.instance.isLikedId(
              track?.id?.toString() ?? _trackKey,
            );
            return PopLikeButton(
              liked: liked,
              onToggle: () => _toggleLike(track),
              size: referencePortrait ? 28 : 36,
              hitSize: referencePortrait ? 44 : null,
              iconSize: referencePortrait ? 16 : 18,
            );
          },
        ),
        if (!referencePortrait) const SizedBox(width: 8),
        PlayerMoreButton(
          onTap: () => _showTrackMenu(track),
          icon: CupertinoIcons.ellipsis_vertical,
          size: referencePortrait ? 28 : 36,
          hitSize: referencePortrait ? 44 : null,
          iconSize: referencePortrait ? 16 : 18,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Row(
        children: [
          Expanded(
            child: compact
                ? text
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: (_) => _dragStart(),
                    onVerticalDragUpdate: (d) => _dragUpdate(d.delta.dy),
                    onVerticalDragEnd: (d) =>
                        _dragEnd(d.velocity.pixelsPerSecond.dy),
                    onVerticalDragCancel: () => _dragEnd(0),
                    child: text,
                  ),
          ),
          const SizedBox(width: 12),
          // landscape: refined buttons matching title scale, right edge stays on seekbar end
          compact
              ? Transform.scale(
                  scale: 0.92,
                  alignment: Alignment.centerRight,
                  child: actions,
                )
              : referencePortrait
                  ? Transform.translate(offset: const Offset(8, 0), child: actions)
                  : actions,
        ],
      ),
    );
  }

  /// Landscape transport: bold Apple Music landscape controls.
  Widget _transportLandscape(PlayerState player, double w, double h) {
    final play = math.min(h, w * 0.32).clamp(68.0, 92.0).toDouble();
    final skip = play * 0.88;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _SpringButton(
          size: skip,
          label: 'Previous track',
          onTap: _prev,
          child: SpringPop(
            pulse: _prevPulse,
            dx: -10,
            scale: 0.12,
            child: Icon(
              CupertinoIcons.backward_fill,
              color: Colors.white,
              size: skip * 0.58,
            ),
          ),
        ),
        _SpringButton(
          size: play,
          label: _playing ? 'Pause' : 'Play',
          pressedScale: 0.9,
          onTap: player.togglePlay,
          child: _PlayGlyph(playing: _playing, size: play * 0.68),
        ),
        _SpringButton(
          size: skip,
          label: 'Next track',
          onTap: _next,
          child: SpringPop(
            pulse: _nextPulse,
            dx: 10,
            scale: 0.12,
            child: Icon(
              CupertinoIcons.forward_fill,
              color: Colors.white,
              size: skip * 0.58,
            ),
          ),
        ),
      ],
    );
  }

  /// Previous · Play/Pause · Next.
  Widget _transport(PlayerState player, {double? referenceWidth}) {
    if (referenceWidth != null) {
      Widget slot(Widget child) => Expanded(
        child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: child)),
      );
      return Center(
        child: SizedBox(
          width: referenceWidth,
          child: Row(
            children: [
              slot(_SpringButton(
                size: 78,
                label: 'Previous track',
                onTap: _prev,
                child: SpringPop(
                  pulse: _prevPulse,
                  dx: -10,
                  scale: 0.12,
                  child: const Icon(CupertinoIcons.backward_fill,
                    color: Colors.white, size: 44),
                ),
              )),
              slot(_SpringButton(
                size: 90,
                label: _playing ? 'Pause' : 'Play',
                pressedScale: 0.9,
                onTap: player.togglePlay,
                child: _PlayGlyph(playing: _playing, size: 58),
              )),
              slot(_SpringButton(
                size: 78,
                label: 'Next track',
                onTap: _next,
                child: SpringPop(
                  pulse: _nextPulse,
                  dx: 10,
                  scale: 0.12,
                  child: const Icon(CupertinoIcons.forward_fill,
                    color: Colors.white, size: 44),
                ),
              )),
            ],
          ),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 320,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SpringButton(
              size: 78,
              label: 'Previous track',
              onTap: _prev,
              child: SpringPop(
                pulse: _prevPulse,
                dx: -10,
                scale: 0.12,
                child: const Icon(
                  CupertinoIcons.backward_fill,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
            const SizedBox(width: 30),
            _SpringButton(
              size: 90,
              label: _playing ? 'Pause' : 'Play',
              pressedScale: 0.9,
              onTap: player.togglePlay,
              child: _PlayGlyph(playing: _playing, size: 60),
            ),
            const SizedBox(width: 30),
            _SpringButton(
              size: 78,
              label: 'Next track',
              onTap: _next,
              child: SpringPop(
                pulse: _nextPulse,
                dx: 10,
                scale: 0.12,
                child: const Icon(
                  CupertinoIcons.forward_fill,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Studio FX · Lyrics · Queue (order and position unchanged).
  Widget _tools(bool lyricsOpen, {bool hasLyrics = true, double maxWidth = 260}) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(
          width: double.infinity,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: PlateButton(
                  size: 44,
                  onTap: () => showStudioFxSheet(context),
                  child: const Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 22,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: PlateButton(
                  size: 44,
                  active: _panel == _Panel.queue,
                  onTap: () => _togglePanel(_Panel.queue),
                  child: SpringPop(
                    trigger: _panel == _Panel.queue,
                    scale: 0.3,
                    child: const Icon(CupertinoIcons.list_bullet, size: 24),
                  ),
                ),
              ),
              if (!_isVideo)
                PlateButton(
                  size: 44,
                  active: lyricsOpen,
                  onTap: hasLyrics ? () => _togglePanel(_Panel.lyrics) : null,
                  child: Opacity(
                    opacity: hasLyrics ? 1.0 : 0.28,
                    child: SpringPop(
                      trigger: lyricsOpen,
                      scale: 0.3,
                      child: Icon(
                        lyricsOpen
                            ? CupertinoIcons.quote_bubble_fill
                            : CupertinoIcons.quote_bubble,
                        size: 22,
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

/* ------------------------------------------------------------------ */
/*  Spring button: press-down spring, glass halo, bouncy release       */
/* ------------------------------------------------------------------ */
class _SpringButton extends StatefulWidget {
  const _SpringButton({
    required this.onTap,
    required this.child,
    required this.size,
    required this.label,
    this.pressedScale = 0.84,
  });

  final VoidCallback onTap;
  final Widget child;
  final double size;
  final String label;
  final double pressedScale;

  @override
  State<_SpringButton> createState() => _SpringButtonState();
}

class _SpringButtonState extends State<_SpringButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (_reduceMotion) {
      _c.value = 1;
      return;
    }
    _c.springTo(1, spring: _kPressSpring, velocity: _c.velocity);
  }

  void _release() {
    if (_reduceMotion) {
      _c.value = 0;
      return;
    }
    _c.springTo(0, spring: _kReleaseSpring, velocity: _c.velocity);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _down,
          onTapUp: (_) => _release(),
          onTapCancel: _release,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: AnimatedBuilder(
            animation: _c,
            child: widget.child,
            builder: (_, child) {
              final v = _c.value;
              final s = 1 - (1 - widget.pressedScale) * v;
              final halo = v.clamp(0.0, 1.0) * 0.16;
              return SizedBox(
                width: widget.size,
                height: widget.size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.scale(
                      scale: s,
                      child: Container(
                        width: widget.size * 0.9,
                        height: widget.size * 0.9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: halo),
                        ),
                      ),
                    ),
                    Transform.scale(scale: s, child: child),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Play / pause glyph: cross-morph + spring bounce on every toggle     */
/* ------------------------------------------------------------------ */
class _PlayGlyph extends StatelessWidget {
  const _PlayGlyph({
    required this.playing,
    required this.size,
    this.color = Colors.white,
  });
  final bool playing;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SpringPop(
        trigger: playing,
        scale: 0.16,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (c, a) => ScaleTransition(
            scale: Tween<double>(begin: 0.5, end: 1).animate(a),
            child: FadeTransition(opacity: a, child: c),
          ),
          child: Icon(
            playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
            key: ValueKey(playing),
            color: color,
            size: size,
          ),
        ),
      ),
    );
  }
}

/// Renders either album artwork or, when [isVideo] is true and native ExoPlayer
/// has bound a video [SurfaceTexture], streams the live video frames on top
/// with seamless poster fallback until the first decoded frame arrives.
class _TrackMediaView extends StatelessWidget {
  const _TrackMediaView({
    required this.player,
    required this.coverUrl,
    required this.isVideo,
    this.videoFit = BoxFit.contain,
    this.isMini = false,
  });

  final PlayerState player;
  final String coverUrl;
  final bool isVideo;
  final BoxFit videoFit;
  final bool isMini;

  @override
  Widget build(BuildContext context) {
    if (!isVideo) {
      return CoverImage(coverUrl);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: const Color(0xFF000000),
          child: CoverImage(
            coverUrl,
            fit: isMini ? BoxFit.cover : BoxFit.contain,
          ),
        ),
        ValueListenableBuilder<int?>(
          valueListenable: player.videoTextureIdNotifier,
          builder: (_, textureId, _) {
            if (textureId == null) return const SizedBox.shrink();
            return ValueListenableBuilder<Size>(
              valueListenable: player.videoSizeNotifier,
              builder: (_, vSize, _) {
                if (vSize.width <= 0 || vSize.height <= 0) {
                  return const SizedBox.shrink();
                }
                if (isMini) {
                  return FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vSize.width,
                      height: vSize.height,
                      child: Texture(
                        key: ValueKey('mini_tex_$textureId'),
                        textureId: textureId,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  );
                }
                return ColoredBox(
                  color: const Color(0xFF000000),
                  child: FittedBox(
                    fit: videoFit,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vSize.width,
                      height: vSize.height,
                      child: Texture(
                        key: ValueKey('full_tex_$textureId'),
                        textureId: textureId,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Landscape volume bar: Apple Music style + seekbar-matched motion  */
/* ------------------------------------------------------------------ */
class _LandscapeVolumeSlider extends StatefulWidget {
  const _LandscapeVolumeSlider({
    required this.player,
    required this.activeColor,
    required this.trackColor,
  });

  final PlayerState player;
  final Color activeColor;
  final Color trackColor;

  @override
  State<_LandscapeVolumeSlider> createState() => _LandscapeVolumeSliderState();
}

class _LandscapeVolumeSliderState extends State<_LandscapeVolumeSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expandC = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    reverseDuration: const Duration(milliseconds: 220),
  );
  bool _isDragging = false;
  double _dragVol = 0.6;

  void _setDrag(bool active, {double? initialVol}) {
    if (active) {
      if (initialVol != null) _dragVol = initialVol;
      if (!_isDragging) {
        setState(() => _isDragging = true);
        _expandC.forward();
        try {
          HapticFeedback.selectionClick();
        } catch (_) {}
      }
    } else if (_isDragging) {
      setState(() => _isDragging = false);
      _expandC.reverse();
    }
  }

  void _stepBy(double delta) {
    final next = (widget.player.systemVolumeNotifier.value + delta).clamp(
      0.0,
      1.0,
    );
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
    widget.player.setSystemVolume(next);
  }

  @override
  void dispose() {
    _expandC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: widget.player.systemVolumeNotifier,
      builder: (_, sysVol, _) {
        final targetVol = (_isDragging ? _dragVol : sysVol).clamp(0.0, 1.0);
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetVol),
          duration: _isDragging
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          builder: (_, animVol, _) {
            return AnimatedBuilder(
              animation: _expandC,
              builder: (_, _) {
                final e = Curves.easeOutCubic.transform(_expandC.value);
                final trackH = lerpDouble(7.5, 11.5, e)!;
                final iconScale = 1.0 + 0.14 * e;
                final iconAlpha = lerpDouble(0.62, 0.95, e)!;
                final active =
                    Color.lerp(
                      widget.activeColor,
                      Colors.white.withValues(alpha: 0.94),
                      e,
                    ) ??
                    widget.activeColor;
                final track =
                    Color.lerp(
                      widget.trackColor,
                      Colors.white.withValues(alpha: 0.28),
                      e * 0.6,
                    ) ??
                    widget.trackColor;

                return SizedBox(
                  height: 28,
                  child: Row(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _stepBy(-0.10),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              animVol <= 0.01
                                  ? CupertinoIcons.speaker_slash_fill
                                  : CupertinoIcons.speaker_1_fill,
                              size: 16,
                              color: Colors.white.withValues(alpha: iconAlpha),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, constraints) {
                            final trackW = math.max(1.0, constraints.maxWidth);
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                _dragVol = v;
                                _expandC.forward().then((_) {
                                  if (mounted && !_isDragging) {
                                    _expandC.reverse();
                                  }
                                });
                                try {
                                  HapticFeedback.selectionClick();
                                } catch (_) {}
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragStart: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                _setDrag(true, initialVol: v);
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragUpdate: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                setState(() => _dragVol = v);
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragEnd: (_) {
                                widget.player.setSystemVolume(_dragVol);
                                _setDrag(false);
                              },
                              onHorizontalDragCancel: () => _setDrag(false),
                              child: Container(
                                height: 28,
                                alignment: Alignment.center,
                                child: Stack(
                                  alignment: Alignment.centerLeft,
                                  clipBehavior: Clip.none,
                                  children: [
                                    CustomPaint(
                                      size: Size(trackW, trackH),
                                      painter: _VolumeTrackPainter(
                                        progress: animVol,
                                        trackColor: track,
                                        activeColor: active,
                                      ),
                                    ),
                                    if (e > 0.05)
                                      Positioned(
                                        left: ((trackW - 14) * animVol).clamp(
                                          0.0,
                                          math.max(0.0, trackW - 14),
                                        ),
                                        child: Opacity(
                                          opacity: e,
                                          child: Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(
                                                alpha: 0.96,
                                              ),
                                              shape: BoxShape.circle,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.35),
                                                  blurRadius: 6,
                                                  offset: const Offset(0, 2),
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
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _stepBy(0.10),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              CupertinoIcons.speaker_3_fill,
                              size: 18,
                              color: Colors.white.withValues(alpha: iconAlpha),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _VolumeTrackPainter extends CustomPainter {
  const _VolumeTrackPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final radius = Radius.circular(size.height / 2);
    final trackRRect = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(
      trackRRect,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    if (progress > 0) {
      final activeW = (size.width * progress).clamp(0.0, size.width);
      if (activeW > 0) {
        final effectiveW = math.max(activeW, size.height);
        final activeRRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, effectiveW, size.height),
          radius,
        );
        canvas.save();
        canvas.clipRRect(trackRRect);
        canvas.drawRRect(
          activeRRect,
          Paint()
            ..color = activeColor
            ..style = PaintingStyle.fill
            ..isAntiAlias = true,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_VolumeTrackPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}

/* ------------------------------------------------------------------ */
/*  [ ] fullscreen brackets (expand) / inward brackets (collapse)       */
/* ------------------------------------------------------------------ */
class _BracketIcon extends StatelessWidget {
  const _BracketIcon({
    this.size = 18,
    this.color = Colors.white,
    this.collapse = false,
  });
  final double size;
  final Color color;
  final bool collapse;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _BracketPainter(color, collapse)),
  );
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter(this.color, this.collapse);
  final Color color;
  final bool collapse;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final sw = w * 0.11;
    final p = sw / 2;
    final len = w * 0.34;
    final q = w * 0.30;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final path = Path();
    for (final sx in const [1.0, -1.0]) {
      for (final sy in const [1.0, -1.0]) {
        final ox = sx > 0 ? 0.0 : w;
        final oy = sy > 0 ? 0.0 : s.height;
        double x(double v) => ox + sx * v;
        double y(double v) => oy + sy * v;
        if (!collapse) {
          path
            ..moveTo(x(p), y(p + len))
            ..lineTo(x(p), y(p))
            ..lineTo(x(p + len), y(p));
        } else {
          path
            ..moveTo(x(p), y(q))
            ..lineTo(x(q), y(q))
            ..lineTo(x(q), y(p));
        }
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BracketPainter o) =>
      o.color != color || o.collapse != collapse;
}

/* ------------------------------------------------------------------ */
/*  ±10s button: the arrow kicks round with a spring + a ripple ring    */
/* ------------------------------------------------------------------ */
class _SkipSpinButton extends StatefulWidget {
  const _SkipSpinButton({
    required this.forward,
    required this.pulse,
    required this.onTap,
    required this.label,
    required this.child,
    this.size = 72,
  });
  final bool forward;
  final Listenable pulse;
  final VoidCallback onTap;
  final String label;
  final Widget child; // the dark disc + glyph
  final double size;

  @override
  State<_SkipSpinButton> createState() => _SkipSpinButtonState();
}

class _SkipSpinButtonState extends State<_SkipSpinButton>
    with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  @override
  void initState() {
    super.initState();
    widget.pulse.addListener(_kick);
  }

  @override
  void didUpdateWidget(covariant _SkipSpinButton old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse) {
      old.pulse.removeListener(_kick);
      widget.pulse.addListener(_kick);
    }
  }

  @override
  void dispose() {
    widget.pulse.removeListener(_kick);
    _spin.dispose();
    _ring.dispose();
    super.dispose();
  }

  void _kick() {
    if (!mounted) return;
    _spin.value = 0;
    _spin.animateWith(SpringSimulation(_kSkipSpring, 0, 0, 22));
    _ring.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return _SpringButton(
      size: s,
      label: widget.label,
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _ring]),
        child: widget.child,
        builder: (_, c) {
          final v = _spin.value;
          final ring = Curves.easeOutCubic.transform(_ring.value);
          final ringA = _ring.isAnimating ? (1 - ring) * 0.4 : 0.0;
          final d = s * (0.9 + 0.45 * ring);
          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (ringA > 0.01)
                Container(
                  width: d,
                  height: d,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: ringA),
                      width: 2,
                    ),
                  ),
                ),
              Transform.rotate(
                angle: (widget.forward ? 1 : -1) * 0.9 * v,
                child: Transform.scale(
                  scale: 1 + 0.1 * v.clamp(-0.3, 1.0),
                  child: c,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Double-tap skip flash ("20 seconds" accumulates while tapping)      */
/* ------------------------------------------------------------------ */
class _SkipFlash {
  const _SkipFlash(this.side, this.secs, this.tick);
  final int side; // -1 left, 1 right
  final int secs;
  final int tick;
}

class _SkipFlashLayer extends StatefulWidget {
  const _SkipFlashLayer({required this.flash});
  final ValueListenable<_SkipFlash?> flash;

  @override
  State<_SkipFlashLayer> createState() => _SkipFlashLayerState();
}

class _SkipFlashLayerState extends State<_SkipFlashLayer>
    with TickerProviderStateMixin {
  late final AnimationController _pop = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  Timer? _hold;
  _SkipFlash? _cur;

  @override
  void initState() {
    super.initState();
    widget.flash.addListener(_on);
  }

  @override
  void dispose() {
    widget.flash.removeListener(_on);
    _hold?.cancel();
    _pop.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _on() {
    final f = widget.flash.value;
    if (f == null || !mounted) return;
    _hold?.cancel();
    setState(() => _cur = f);
    _fade.value = 0; // visible
    _pop.value = 0;
    _pop.animateWith(SpringSimulation(_kSkipSpring, 0, 0, 14));
    _hold = Timer(const Duration(milliseconds: 650), () {
      if (mounted) _fade.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _cur;
    if (f == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: Listenable.merge([_pop, _fade]),
      builder: (_, _) {
        final a = (1 - _fade.value).clamp(0.0, 1.0).toDouble();
        if (a < 0.01) return const SizedBox.shrink();
        final k = _pop.value.clamp(-0.3, 1.0).toDouble();
        final disc = Transform.scale(
          scale: 0.9 + 0.22 * k,
          child: Opacity(
            opacity: a,
            child: Container(
              width: 150,
              height: 150,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    f.side < 0
                        ? CupertinoIcons.backward_fill
                        : CupertinoIcons.forward_fill,
                    color: Colors.white,
                    size: 30,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${f.secs} seconds',
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return Row(
          children: [
            Expanded(
              child: Center(child: f.side < 0 ? disc : const SizedBox.shrink()),
            ),
            Expanded(
              child: Center(child: f.side > 0 ? disc : const SizedBox.shrink()),
            ),
          ],
        );
      },
    );
  }
}

class _ExplicitTrackBadge extends StatelessWidget {
  const _ExplicitTrackBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(3),
      ),
      child: const Text(
        'E',
        style: TextStyle(
          fontFamily: 'SF Pro',
          fontSize: 9.5,
          height: 1.0,
          fontWeight: FontWeight.w800,
          color: Colors.black,
        ),
      ),
    );
  }
}

```

---

## 4. `mobile/lib/design_system/widgets/reference_music_dock.dart` — CREATE

```dart
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'apple_glass.dart';
import 'pressable_scale.dart';

/// Full-width floating Music-style glass bar. The existing app owns all routes,
/// search actions and mini-player geometry. This widget is presentation only.
class ReferenceMusicDock extends StatelessWidget {
  const ReferenceMusicDock({super.key, required this.height, required this.index,
    required this.onSelect});
  final double height;
  final int index;
  final ValueChanged<int> onSelect;

  static const _labels = ['Home', 'Offline', 'Library', 'Search'];
  static const _icons = [CupertinoIcons.house_fill,
    CupertinoIcons.waveform_circle_fill, CupertinoIcons.music_albums_fill,
    CupertinoIcons.search];
  static const _active = Color(0xFF0A84FF);

  @override
  Widget build(BuildContext context) => AppleGlass(
    borderRadius: BorderRadius.circular(height / 2),
    shadow: true,
    child: SizedBox(
      height: height,
      child: ListenableBuilder(
        listenable: LiquidGlassController.instance,
        builder: (context, _) {
          final foreground = LiquidGlassController.instance.c.foreground;
          return Row(children: [
            for (var i = 0; i < _labels.length; i++)
              Expanded(child: Semantics(
                button: true, selected: index == i, label: _labels[i],
                child: PressableScale(
                  scale: .94, onTap: () => onSelect(i),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: index == i ? _active : foreground),
                      duration: const Duration(milliseconds: 180),
                      builder: (_, color, __) => Icon(_icons[i], size: 23, color: color),
                    ),
                    const SizedBox(height: 3),
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 180),
                      style: TextStyle(color: index == i ? _active : foreground,
                        fontSize: 10, fontWeight: FontWeight.w600, height: 1.05),
                      child: Text(_labels[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ]),
                ),
              )),
          ]);
        },
      ),
    ),
  );
}

```

---
