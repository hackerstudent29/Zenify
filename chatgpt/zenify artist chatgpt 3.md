# Zenify — Artist hero and featured release correction

Replace only `mobile/lib/views/details/artist_screen.dart` with the entire file below. Baseline: the previous Artist Menus & Favourites update. No new dependencies or shader changes. All other pages, dock, mini-player and Dynamic Island remain untouched.

Reference: `1000089723.mp4`, Anirudh artist page at 5–12.5 seconds. The lower portrait uses a masked blur even at rest, and the whole portrait blur is delayed. The page stays one artist-derived colour through the hero and first shelves, then darkens uniformly. Featured release: 74 px cover, 20 px corner radius, year if available, two-line title, release type, independent library add/remove action. Exact release day and track count are not in ArtistReleaseItem; no values are fabricated. Year ties use existing provider order. No runtime compilation or device testing performed.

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
import 'package:share_plus/share_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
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
  });
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AppleGlass(
      borderRadius: BorderRadius.circular(20),
      shadow: false,
      child: SizedBox(width: 40, height: 40, child: Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(
          icon,
          key: ValueKey(icon),
          size: 18,
          color: Colors.white,
        ),
      ),
      )),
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
    child: AppleGlass(
      borderRadius: BorderRadius.circular(20),
      shadow: false,
      child: SizedBox(width: 40, height: 40, child: Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(
          scale: a,
          child: FadeTransition(opacity: a, child: c),
        ),
        child: Icon(
          following ? CupertinoIcons.star_fill : CupertinoIcons.star,
          key: ValueKey(following),
          size: 19,
          color: Colors.white,
        ),
      ),
      )),
    ),
  );
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({
    required this.isPlaying,
    required this.onTap,
    this.enabled = true,
    this.iconColor = Colors.black,
  });
  final bool isPlaying, enabled;
  final Color iconColor;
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
          width: 61,
          height: 61,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              key: ValueKey(isPlaying),
              color: iconColor,
              size: 29,
            ),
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
    if (displayYear.isEmpty &&
        fallbackYear != null &&
        fallbackYear!.isNotEmpty) {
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
              decoration: ShapeDecoration(shape: _sq(8.0), shadows: shadow),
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
      if (track.album.trim().isNotEmpty &&
          !MediaNormalizer.isMetadataNoise(track.album))
        track.album,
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
              child: Container(
                height: 0.5,
                color: Colors.white.withValues(alpha: .12),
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
          current: curId == songs[i].id,
          playing: curId == songs[i].id && isPlaying,
          leftPad: 18,
          rightPad: 12,
          onTap: () => onPlay(i),
        ),
    ],
  );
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
    padding: const EdgeInsets.fromLTRB(17, 4, 17, 0),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .065),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: .14), width: .75),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: _Press(
                scale: .98,
                onTap: onTap,
                child: Row(
                  children: [
                    SizedBox.square(dimension: 74,
                      child: _Img(release.cover, radius: 7, targetSize: 256)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (release.year.trim().isNotEmpty)
                            Text(release.year, maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, height: 1.2,
                                color: Colors.white.withValues(alpha: .78))),
                          Text(release.title, maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white,
                              fontSize: 13.5, height: 1.24,
                              fontWeight: FontWeight.w600, letterSpacing: -.15)),
                          Text(release.type, maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, height: 1.25,
                              color: Colors.white.withValues(alpha: .78))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            Semantics(
              button: true,
              label: saved ? 'Remove release from library' : 'Add release to library',
              child: _Press(
                scale: .91,
                onTap: onToggleSaved,
                child: SizedBox.square(dimension: 44,
                  child: Center(
                    child: Container(
                      width: 28, height: 28,
                      decoration: BoxDecoration(shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: .10)),
                      child: Center(child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero : const Duration(milliseconds: 180),
                        child: Icon(saved ? CupertinoIcons.check_mark : CupertinoIcons.add,
                          key: ValueKey(saved), color: Colors.white, size: 20),
                      )),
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
        (cachedProfile.topSongs.isNotEmpty ||
            cachedProfile.albums.isNotEmpty ||
            cachedProfile.singles.isNotEmpty ||
            cachedProfile.musicVideos.isNotEmpty ||
            cachedProfile.featuredPlaylists.isNotEmpty ||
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
    final vis = _offset < _heroH * .82;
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
    // Still portraits remain still; scrolling is the sole motion driver.
    _live.stop();
    _stopTilt();
    _tilt.value = Offset.zero;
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
        final col = (i ~/ 4) % 16;
        final lowerWeight = row >= 10 ? 2.4 : (row >= 6 ? 1.1 : .35);
        final sideWeight = col < 4 || col >= 12 ? 1.35 : 1.0;
        // Reject near-white clothing/highlights and near-black shadow pixels.
        // Keep neutral artwork neutral rather than forcing saturation.
        final light = (mx + mn) / 510.0;
        final usable = light > .84 || light < .12 ? .18 : 1.0;
        final weight = (.35 + sat * 1.5) * lowerWeight * sideWeight * usable;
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
          .withSaturation(hsl.saturation.clamp(0.0, 0.66).toDouble())
          .withLightness(hsl.lightness.clamp(0.25, 0.42).toDouble())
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
          if ((s.artist.toLowerCase() == lower ||
                  s.resolvedArtists.any(
                    (a) => a.name.toLowerCase() == lower,
                  )) &&
              seen.add(s.id))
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

  String get _releaseLibraryArtist => MediaNormalizer.stripIdNoise(widget.artistName);
  String _releaseLibraryTitle(_Release r) =>
      r.type.toLowerCase() == 'single' || AlbumResolver.isSingleReleaseTitle(r.title)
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

  void _share(String name) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: 'https://zenify.app/artist/${Uri.encodeComponent(name)}'));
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

  /// Full navigation destinations, not modal sheets: the existing AppShell
  /// mini-player, dock and notification island stay alive.
  void _showAllSongs(List<Track> list, String name) {
    if (list.isEmpty) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ArtistSectionPage(
      title: 'Top Songs',
      slivers: [
        SliverList.builder(itemCount: list.length, itemBuilder: (ctx, i) =>
          Selector<PlayerState, ({String? id, bool playing})>(
            selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
            builder: (_, p, __) => _SongRow(track: list[i],
              current: p.id == list[i].id, playing: p.id == list[i].id && p.playing,
              onTap: () => _play(list, i)),
          ),
        ),
      ],
    )));
  }

  void _showAllSection({required String title, required String subtitle,
    required List<_ArtistSheetEntry> entries}) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    final people = entries.every((e) => e.circular);
    final videos = entries.every((e) => e.isVideo);
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ArtistSectionPage(
      title: title,
      slivers: [
        if (people)
          SliverList.builder(itemCount: entries.length, itemBuilder: (_, i) {
            final e = entries[i];
            return _Press(scale: .98, onTap: e.onTap, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                SizedBox(width: 43, height: 43, child: _Img(e.coverUrl, radius: 22, circular: true)),
                const SizedBox(width: 12),
                Expanded(child: Container(height: 56,
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white12, width: .5))),
                  child: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, color: Colors.white)))),
              ]),
            ));
          })
        else
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 14,
                childAspectRatio: videos ? 1.12 : .76),
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                return _Press(scale: .98, onTap: e.onTap, child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AspectRatio(aspectRatio: e.isVideo ? 16/9 : 1,
                      child: _Img(e.coverUrl, radius: 6)),
                    const SizedBox(height: 7),
                    Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white)),
                    if (e.subtitle.isNotEmpty)
                      Text(e.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ],
                ));
              },
            ),
          ),
      ],
    )));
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
          title: following ? 'Remove from Favourites' : 'Favourite',
          icon: following
              ? CupertinoIcons.star_fill
              : CupertinoIcons.star,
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
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ArtistInfoPage(
      name: name, image: image, bio: bio,
      tint: _tint,
      statValue: _statValue, statLabel: _statLabel,
    )));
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
    if (len <= 12) return 34;
    if (len <= 20) return 28;
    if (len <= 32) return 28;
    return 24;
  }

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
        : (_artistProfile?.name.isNotEmpty == true
              ? _artistProfile!.name
              : 'Artist');
    final namePainter = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          fontSize: _nameSize(name),
          height: 1.06,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
        ),
      ),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: math.max(120.0, width - 40));
    // Stable geometry: artwork resolution must not move the controls under a finger.
    const playAreaH = 14.0 + 61.0 + 14.0;
    final footerH = namePainter.height + playAreaH;
    namePainter.dispose();
    final heroSpace = math.max(
      MediaQuery.paddingOf(context).top + 110,
      math.min(width * .885, screenH * .44),
    );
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

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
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
                  return Stack(
                    children: [
                      _backdrop(base, heroH),
                      _heroArt(base, heroH, heroImgH, bannerImg, img, footerH),
                    ],
                  );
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
                          padding: const EdgeInsets.symmetric(horizontal: 20),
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
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.7,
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
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (bio.text.isNotEmpty || _statValue.isNotEmpty)
                                _ActionCircle(
                                  icon: CupertinoIcons.info_circle,
                                  onTap: () => _showArtistInfo(
                                    name,
                                    bannerImg.isNotEmpty ? bannerImg : img,
                                    bio,
                                  ),
                                )
                              else if (songs.isNotEmpty)
                                _ActionCircle(
                                  icon: CupertinoIcons.shuffle,
                                  onTap: () => _play(songs, 0, shuffle: true),
                                )
                              else
                                const SizedBox(width: 40),
                              const SizedBox(width: 20),
                              _PlayPill(
                                enabled: songs.isNotEmpty || curIsArtist,
                                iconColor: Color.lerp(_tint, Colors.black, .34)!,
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
                              const SizedBox(width: 20),
                              _FollowCircle(
                                following: following,
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  LibraryStore.instance.toggleFollow(name, img);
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
                      if (songs.isEmpty &&
                          featuredRelease == null &&
                          musicVideos.isEmpty &&
                          featuredPlaylists.isEmpty &&
                          related.isEmpty &&
                          bio.text.isEmpty &&
                          _statValue.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(
                            child: Text(
                              'No artist content available.',
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        ),
                      if (featuredRelease != null) ...[
                        _LatestRelease(
                          release: featuredRelease,
                          saved: LibraryStore.instance.isAlbumSaved(
                            _releaseLibraryTitle(featuredRelease), _releaseLibraryArtist),
                          onTap: () => _openAlbum(featuredRelease),
                          onToggleSaved: () {
                            HapticFeedback.selectionClick();
                            LibraryStore.instance.toggleAlbum(
                              _releaseLibraryTitle(featuredRelease),
                              _releaseLibraryArtist, featuredRelease.cover);
                          },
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
                                  title: MediaNormalizer.cleanCompactTitle(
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
                                        title: MediaNormalizer.cleanVideoTitle(
                                          videoTracks[idx].title,
                                          knownArtists: videoTracks[idx].artist,
                                        ),
                                        subtitle: resolveVideoYear(
                                          videoTracks[idx],
                                        ),
                                        coverUrl: videoTracks[idx].coverUrl,
                                        isVideo: true,
                                        onTap: () => _play(videoTracks, idx),
                                      ),
                                  ],
                                )
                              : null,
                        ),
                        _VideoShelf(
                          key: const PageStorageKey('artist-videos'),
                          count: videoTracks.length,
                          builder: (i) => _VideoCard(
                            track: videoTracks[i],
                            fallbackYear: resolveVideoYear(videoTracks[i]),
                            onTap: () => _play(videoTracks, i),
                          ),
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
                                featuredPlaylists[i].subtitle ?? 'Playlist',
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

                      if (related.isNotEmpty) ...[
                        _SecHeader(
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

                      if (bio.text.isNotEmpty || _statValue.isNotEmpty) ...[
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
              height: 36,
              scrollBackdropTint: _tint,
              showProfile: false,
              onBack: () => Navigator.pop(context),
              trailingWidth: 79,
              trailing: MediaHeaderActions(scroll: _sc, revealOffset: heroSpace - 40,
                onShare: () => SharePlus.instance.share(ShareParams(text: '$name on Zenify\nhttps://zenify.app/artist/${Uri.encodeComponent(name)}')),
                onMore: () => _menu(name, songs, img)),
            ),
          ),
        ],
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  // Hold the exact same surface colour through the portrait, controls and
  // first shelves. Darken the whole surface together only after collapse.
  Widget _backdrop(Color base, double heroH) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sc,
      builder: (_, _) {
        final deep = ((_offset - heroH * .82) / (heroH * .65))
            .clamp(0.0, 1.0).toDouble();
        return ColoredBox(color: Color.lerp(base, Colors.black,
          Curves.easeInOut.transform(deep) * .48)!);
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

    // Two copies of the same cached image use identical geometry. The soft
    // copy is revealed ONLY across the lower portrait, so the face remains
    // sharp while the shirt/shoulders diffuse behind the title and controls.
    // This is a spatial blur mask, not a black opacity gradient.
    final diffuseStart = ((heroH - footerH - heroH * .16) / heroH)
        .clamp(.35, .72).toDouble();
    final diffuseEnd = ((heroH - footerH + 24) / heroH)
        .clamp(diffuseStart + .08, .90).toDouble();
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: imageWidget),
          if (banner.isNotEmpty || quickPreviewUrl.isNotEmpty)
            Positioned.fill(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: const [Colors.transparent, Colors.transparent,
                    Colors.white, Colors.white],
                  stops: [0, diffuseStart, diffuseEnd, 1],
                ).createShader(bounds),
                child: RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18,
                      tileMode: TileMode.clamp),
                    child: imageWidget,
                  ),
                ),
              ),
            ),
          // Start the pigment transition around the name, not on the face.
          // The endpoint must be EXACTLY the same colour as _backdrop.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [base.withValues(alpha: 0), base.withValues(alpha: 0),
                  base.withValues(alpha: .32), base.withValues(alpha: .80), base],
                stops: [0, diffuseStart, diffuseEnd, .94, 1],
              )),
            ),
          ),
          Positioned(top: 0, left: 0, right: 0, height: 58,
            child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [base.withValues(alpha: .38), Colors.transparent],
            )))),
        ],
      ),
    );
  }

  /// The reference holds the portrait sharp at first. The image drifts
  /// slowly, then dissolves in the final part of the hero's collapse.
  Widget _heroArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    return Positioned(
      top: 0, left: 0, right: 0, height: heroH,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _sc,
          child: RepaintBoundary(
            child: _fullArt(base, heroH, heroImgH, banner, avatar, footerH),
          ),
          builder: (_, child) {
            final o = _offset;
            final p = (o / heroH).clamp(0.0, 1.0).toDouble();
            if (p >= .82) return const SizedBox.shrink();
            // Delay the whole-portrait blur until the title is approaching
            // the floating header. Do NOT use easeOutCubic(p) from zero.
            final blurT = ((p - .31) / .43).clamp(0.0, 1.0).toDouble();
            final fadeT = ((p - .45) / .37).clamp(0.0, 1.0).toDouble();
            final sigma = _reduceMotion ? 0.0
                : Curves.easeInOut.transform(blurT) * 28;
            final opacity = 1 - Curves.easeInOut.transform(fadeT);
            final drift = _reduceMotion ? 0.0 : math.max(0.0, o) * .24;
            final over = math.max(0.0, -o);
            final scale = 1 + (_reduceMotion ? 0.0
                : (over / (heroH * 2)).clamp(0.0, .18).toDouble());
            Widget art = child!;
            if (sigma > .5) {
              art = ImageFiltered(imageFilter: ui.ImageFilter.blur(
                sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp), child: art);
            }
            if (scale != 1) {
              art = Transform.scale(scale: scale, alignment: Alignment.topCenter, child: art);
            }
            art = Transform.translate(offset: Offset(0, -drift), child: art);
            return opacity >= .999 ? art : Opacity(opacity: opacity, child: art);
          },
        ),
      ),
    );
  }

}

/// Nested pages keep the original AppShell and Dynamic Island.
class _ArtistSectionPage extends StatefulWidget {
  const _ArtistSectionPage({required this.title, required this.slivers});
  final String title;
  final List<Widget> slivers;
  @override
  State<_ArtistSectionPage> createState() => _ArtistSectionPageState();
}
class _ArtistSectionPageState extends State<_ArtistSectionPage> {
  final _scroll = ScrollController();
  @override
  void dispose() { _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.black,
    body: Stack(children: [
      CustomScrollView(controller: _scroll,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top + 56)),
          ...widget.slivers,
          SliverToBoxAdapter(child: SizedBox(height: 180 + MediaQuery.paddingOf(context).bottom)),
        ]),
      Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
        title: widget.title, showBack: true, showProfile: false, height: 36,
        alwaysShowTitle: true, scrollController: _scroll, onBack: () => Navigator.maybePop(context))),
    ]),
  );
}

class _ArtistInfoPage extends StatefulWidget {
  const _ArtistInfoPage({required this.name, required this.image, required this.bio,
    required this.tint, required this.statValue, required this.statLabel});
  final String name, image, statValue, statLabel;
  final _ParsedBio bio;
  final Color tint;
  @override
  State<_ArtistInfoPage> createState() => _ArtistInfoPageState();
}
class _ArtistInfoPageState extends State<_ArtistInfoPage> {
  final _scroll = ScrollController();
  @override
  void dispose() { _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final hero = math.min(w * .94, MediaQuery.sizeOf(context).height * .5);
    return Scaffold(backgroundColor: widget.tint, body: Stack(children: [
      if (widget.image.isNotEmpty)
        Positioned(top: 0, left: 0, right: 0, height: hero + 24,
          child: AnimatedBuilder(animation: _scroll,
            child: Stack(fit: StackFit.expand, children: [
              CachedNetworkImage(imageUrl: widget.image, fit: BoxFit.cover, alignment: Alignment.topCenter,
                errorWidget: (_, __, ___) => ColoredBox(color: widget.tint)),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
                end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.transparent, widget.tint], stops: const [0, .48, 1]))),
            ]),
            builder: (_, child) {
              final offset = _scroll.hasClients ? _scroll.offset : 0.0;
              final p = (offset / hero).clamp(0.0, 1.0).toDouble();
              if (p >= .999) return const SizedBox.shrink();
              final blur = MediaQuery.disableAnimationsOf(context) ? 0.0 : Curves.easeOutCubic.transform(p) * 20;
              return ClipRect(child: Opacity(opacity: 1 - p,
                child: Transform.translate(offset: Offset(0, -offset.clamp(0.0, hero).toDouble() * .48),
                  child: blur < .5 ? child! : ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: child))));
            },
          )),
      CustomScrollView(controller: _scroll,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: widget.image.isEmpty ? MediaQuery.paddingOf(context).top + 64 : hero - 14)),
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20), sliver: SliverList.list(children: [
            Text(widget.name, style: const TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w700, letterSpacing: -.7)),
            if (widget.statValue.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(widget.statLabel, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 3),
              Text(widget.statValue, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
            ],
            if (widget.bio.text.isNotEmpty) ...[
              const SizedBox(height: 28),
              const Text('About', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SelectableText(widget.bio.text, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.42)),
            ],
            if (widget.bio.links.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final link in widget.bio.links) _LinkChip(link: link)]),
            ],
            SizedBox(height: 180 + MediaQuery.paddingOf(context).bottom),
          ])),
        ]),
      Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
        title: widget.name, showBack: true, showProfile: false, height: 36,
        scrollController: _scroll, revealOffset: hero - 40, scrollBackdropTint: widget.tint,
        onBack: () => Navigator.maybePop(context))),
    ]));
  }
}

```
