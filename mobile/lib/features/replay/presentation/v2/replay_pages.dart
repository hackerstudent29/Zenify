import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import '../../../../design_system/widgets/zen_dropdown.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../design/zen/zen_adaptive_glass.dart';
import '../../../../design/zen/zen_artwork.dart';
import '../../../../design/zen/zen_components.dart';
import '../../../../design/zen/zen_glass.dart';
import '../../../../design/zen/zen_haptics.dart';
import '../../../../design/zen/zen_icons.dart';
import '../../../../design/zen/zen_inputs.dart';
import '../../../../design/zen/zen_motion.dart';
import '../../../../design/zen/zen_tokens.dart';
import '../../../achievements/domain/achievement_engine.dart';
import '../../../achievements/domain/achievement_models.dart';
import '../../../achievements/domain/title_catalog.dart';
import '../../../achievements/presentation/achievement_ui.dart';
import '../../../achievements/presentation/zen_badge.dart';
import '../../../playlists/domain/playlist_models.dart';
import '../../../profile/presentation/profile_page.dart';
import '../../domain/all_time_index.dart';
import '../../domain/replay_aggregate.dart';
import '../../domain/replay_period.dart';
import 'replay_apple_kit.dart';
import 'package:flutter/cupertino.dart'
    show
        CupertinoIcons,
        CupertinoPageRoute;
import 'replay_controller.dart';
import 'replay_host.dart';
import 'replay_widgets.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Experience Shell
// ─────────────────────────────────────────────────────────────────────────────

/// The Replay & Insights UI entry widget.
class ReplayExperience extends StatefulWidget {
  const ReplayExperience({
    super.key,
    required this.host,
    this.prepare,
    this.glass = GlassStrength.medium,
  });
  final ReplayHost host;

  /// Optional async setup (open stores, migrate legacy data) run before loading.
  final Future<void> Function()? prepare;

  /// Starting glass strength. It lowers itself automatically if frames drop.
  final GlassStrength glass;

  @override
  State<ReplayExperience> createState() => _ReplayExperienceState();
}

class _ReplayExperienceState extends State<ReplayExperience> {
  late final ReplayController _c = ReplayController(widget.host);

  @override
  void initState() {
    super.initState();
    () async {
      try {
        await widget.prepare?.call();
      } catch (_) {}
      if (mounted) await _c.init();
    }();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: ZenAdaptiveGlass(
      initial: widget.glass,
      child: DefaultTextStyle(
        style: AMType.body,
        child: ZenMaterial(child: ReplayHubPage(c: _c)),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Replay Hub
// ─────────────────────────────────────────────────────────────────────────────

/// Replay home: hero, title, Replay Mix, and a tile for every page.
class ReplayHubPage extends StatefulWidget {
  const ReplayHubPage({super.key, required this.c});
  final ReplayController c;
  @override
  State<ReplayHubPage> createState() => _ReplayHubPageState();
}

class _ReplayHubPageState extends State<ReplayHubPage> {
  bool _celebrating = false;
  bool _syncDismissed = false;

  @override
  void initState() {
    super.initState();
    widget.c.addListener(_maybeCelebrate);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeCelebrate());
  }

  @override
  void dispose() {
    widget.c.removeListener(_maybeCelebrate);
    super.dispose();
  }

  Future<void> _maybeCelebrate() async {
    if (_celebrating ||
        !mounted ||
        widget.c.pendingUnlocks.isEmpty ||
        widget.c.status != ReplayStatus.ready) {
      return;
    }
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _celebrating = true;
    try {
      await celebrateUnlocks(
        context,
        List<String>.of(widget.c.pendingUnlocks),
        widget.c.celebrated,
      );
    } finally {
      _celebrating = false;
    }
  }

  void _go(Widget page) => Navigator.of(
    context,
  ).push(CupertinoPageRoute<void>(builder: (_) => page));

  Future<void> _menu(ReplayController c) async {
    final value = await ZenDropdown.showCompact<String>(context: context, options: const [
      (value: 'history', label: 'History'), (value: 'archive', label: 'Archive'), (value: 'privacy', label: 'Private Listening'),
    ]);
    if (!mounted) return;
    switch (value) {
      case 'history': _go(HistoryPage(c: c)); break;
      case 'archive': showArchiveSheet(context, c); break;
      case 'privacy': showPrivacySheet(context, c); break;
      default: break;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.c,
    builder: (context, _) {
      final c = widget.c;
      switch (c.status) {
        case ReplayStatus.loading:
          return const _Loading();
        case ReplayStatus.error:
          return _Message(
            icon: ZenIcon.info,
            text: 'Could not load Replay',
            action: 'Retry',
            onTap: c.reload,
          );
        case ReplayStatus.empty:
          return const _Message(
            icon: ZenIcon.vinyl,
            text: 'Play some music to start your Replay',
            action: null,
            onTap: null,
          );
        case ReplayStatus.ready:
          break;
      }
      final a = c.aggregate!;
      final snap = c.snapshot;
      final eq = c.ledger.equippedTitleId;
      final title = snap == null
          ? null
          : ((eq != null ? kTitleById[eq] : null) ??
                AchievementEngine.suggestTitle(snap));

      return ZenPage(
        title: 'Replay',
        eyebrow: a.period.label,
        backLabel: 'Back',
        ambient: true,
        seed: a.topArtists.isEmpty ? 'replay' : a.topArtists.first.artistName,
        onBack: () => Navigator.of(context).maybePop(),
        actions: [
          IconPressRipple(
            child: AMNavIcon(
              CupertinoIcons.ellipsis_circle,
              label: 'More',
              onTap: () => _menu(c),
            ),
          ),
        ],
        slivers: [
          zenBox(
            AMEntrance(
              index: 0,
              child: _GlassTabs(
                labels: const ['Week', 'Month', 'Year', 'All Time'],
                index: PeriodKind.values.indexOf(c.kind),
                onChanged: (i) => c.setKind(PeriodKind.values[i]),
              ),
            ),
            top: 4,
            bottom: c.viewingArchive ? 10 : 16,
          ),
          if (c.viewingArchive)
            zenBox(
              Align(
                alignment: Alignment.centerLeft,
                child: AMPressable(
                  onTap: () => c.setArchiveMonth(null),
                  child: AMPill(
                    label: '${a.period.label} · Back to now',
                    color: AM.rose,
                    filled: true,
                    icon: ZenIcon.chevronLeft,
                  ),
                ),
              ),
              bottom: 16,
            ),
          if (!c.host.isSignedIn && !_syncDismissed)
            zenBox(
              _SyncCard(
                onSignIn: () => c.signIn(context),
                onDismiss: () => setState(() => _syncDismissed = true),
              ),
              bottom: 16,
            ),
          zenBox(
            AMEntrance(
              child: _Hero(
                a: a,
                prev: c.previous,
                onStory: () => _go(StoryPage(c: c)),
              ),
            ),
            bottom: 16,
          ),
          zenBox(
            _AtAGlanceStrip(a: a, streakNow: c.lifetime?.streakNow ?? 0),
            inset: true,
            bottom: 16,
          ),
          if (title != null)
            zenBox(
              AMPressable(
                onTap: () => _go(TrophyRoomPage(c: c, startOnTitles: true)),
                child: ZenTitlePlate.title(title),
              ),
              bottom: 16,
            ),
          zenBox(ZenPersonalityCard(c: c), bottom: 16),
          zenBox(
            Row(
              children: [
                Expanded(
                  child: AMButton(
                    label: 'Replay Mix',
                    icon: ZenIcon.playlist,
                    style: AMButtonStyle.gray,
                    expand: true,
                    onPressed: () =>
                        showPlaylistSheet(context, c, c.draftOverall),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AMButton(
                    label: 'Story',
                    icon: ZenIcon.play,
                    style: AMButtonStyle.gray,
                    expand: true,
                    onPressed: () => _go(StoryPage(c: c)),
                  ),
                ),
              ],
            ),
            bottom: 28,
          ),
          if (a.topArtists.isNotEmpty) ...[
            zenBox(
              AMSectionHeader(
                title: 'Top Artists',
                eyebrow: a.period.label,
                onSeeAll: () => _go(TopArtistsPage(c: c)),
              ),
              bottom: 8,
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 28),
                child: _ArtistCarousel(
                  artists: a.topArtists.take(10).toList(),
                  onTap: (ar, i) =>
                      showArtistSheet(context, c, ar, rank: i + 1),
                ),
              ),
            ),
          ],
          if (a.topSongs.isNotEmpty) ...[
            zenBox(
              AMSectionHeader(
                title: 'Top Songs',
                eyebrow: 'On repeat',
                onSeeAll: () => _go(TopSongsPage(c: c)),
              ),
              bottom: 10,
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 214,
                child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: math.min(8, a.topSongs.length),
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final s = a.topSongs[i];
                    return AMPressable(
                      onTap: () => c.host.playTracks(
                        [for (final x in a.topSongs) trackOf(x)],
                        startIndex: i,
                        title: 'Top songs',
                      ),
                      child: SizedBox(
                        width: 160,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Stack(
                              children: [
                                AMArtwork(
                                  seed: s.trackId,
                                  url: ZenImages.forTrack(
                                    s.trackId,
                                    s.coverUrl,
                                  ),
                                  width: 160,
                                  glow: i == 0,
                                ),
                                Positioned(
                                  left: 10,
                                  bottom: 4,
                                  child: Text(
                                    '${i + 1}',
                                    style: AMType.number.copyWith(
                                      fontSize: 56,
                                      shadows: const [
                                        Shadow(
                                          blurRadius: 14,
                                          color: Color(0xAA000000),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 8,
                                  top: 8,
                                  child: _Glass(
                                    radius: 12,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '${s.qualifiedPlays}×',
                                      style: AMType.caption.copyWith(
                                        color: AM.text,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.body.copyWith(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              s.artistRaw,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.caption,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
          if (a.topVideos.isNotEmpty) ...[
            zenBox(
              AMSectionHeader(
                title: 'Video Songs',
                eyebrow: 'Watched',
                onSeeAll: () => _go(VideosPage(c: c)),
              ),
              bottom: 10,
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 194,
                child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: math.min(8, a.topVideos.length),
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, i) {
                    final s = a.topVideos[i];
                    return AMPressable(
                      onTap: () => c.host.playTracks(
                        [for (final x in a.topVideos) trackOf(x)],
                        startIndex: i,
                        title: 'Video Songs',
                      ),
                      semanticLabel: s.title,
                      child: SizedBox(
                        width: 240,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: AspectRatio(
                                aspectRatio: 16 / 9,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    ZenArtwork(
                                      seed: s.trackId,
                                      url: ZenImages.forTrack(
                                        s.trackId,
                                        s.coverUrl,
                                      ),
                                      shape: ArtworkShape.wide,
                                      width: 240,
                                      glow: false,
                                    ),
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: const BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Color(0x88000000),
                                      ),
                                      child: const Center(
                                        child: AMIcon(
                                          ZenIcon.play,
                                          size: 18,
                                          color: AM.text,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.body.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              s.artistRaw,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.caption,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
          zenBox(
            const AMSectionHeader(title: 'Explore', eyebrow: 'Swipe'),
            bottom: 4,
          ),
          SliverToBoxAdapter(
            child: _ExploreDeck(
              cards: [
                _ExploreCard(
                  'Artists',
                  '${a.topArtists.length}',
                  'voices',
                  ZenIcon.users,
                  const Color(0xFFFA243C),
                  () => _go(TopArtistsPage(c: c)),
                ),
                _ExploreCard(
                  'Songs',
                  '${a.topSongs.length}',
                  'on repeat',
                  ZenIcon.playlist,
                  const Color(0xFFFF9F0A),
                  () => _go(TopSongsPage(c: c)),
                ),
                _ExploreCard(
                  'Videos',
                  '${a.topVideos.length}',
                  'video songs',
                  ZenIcon.play,
                  const Color(0xFFFF375F),
                  () => _go(VideosPage(c: c)),
                ),
                _ExploreCard(
                  'Albums',
                  '${a.topAlbums.length}',
                  'full spins',
                  ZenIcon.vinyl,
                  const Color(0xFF5E5CE6),
                  () => _go(AlbumsVideosPage(c: c)),
                ),
                _ExploreCard(
                  'Time',
                  _hourLabel(a.daypart.peakHour),
                  'peak hour',
                  ZenIcon.clock,
                  const Color(0xFF30D158),
                  () => _go(TimePage(c: c)),
                ),
                _ExploreCard(
                  'Taste',
                  a.genres.isEmpty ? '—' : a.genres.first.genre,
                  'top genre',
                  ZenIcon.sparkle,
                  const Color(0xFF0A84FF),
                  () => _go(TastePage(c: c)),
                ),
                _ExploreCard(
                  'Moments',
                  '${(a.completionRate * 100).round()}%',
                  'finished',
                  ZenIcon.calendar,
                  const Color(0xFFBF5AF2),
                  () => _go(MomentsPage(c: c)),
                ),
              ],
            ),
          ),
          zenBox(
            AMEntrance(
              index: 5,
              child: Row(
                children: [
                  _DockButton(
                    ZenIcon.trophy,
                    snap == null
                        ? 'Trophies'
                        : '${snap.unlockedCount} Trophies',
                    () => _go(TrophyRoomPage(c: c)),
                  ),
                  _DockButton(
                    ZenIcon.play,
                    'Play',
                    () => _go(PlayHubPage(c: c)),
                  ),
                  _DockButton(
                    ZenIcon.users,
                    'Profile',
                    () => _go(ProfilePage(c: c)),
                  ),
                ],
              ),
            ),
            top: 14,
            bottom: 28,
          ),
          if (c.userPlaylists.isNotEmpty) ...[
            zenBox(
              AMSectionHeader(
                title: 'Your Mixes',
                eyebrow: '${c.userPlaylists.length} playlists',
              ),
              bottom: 12,
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 224,
                child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: c.userPlaylists.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, i) => _CreatedMixCard(
                    pl: c.userPlaylists[i],
                    onTap: () => c.host.playUserPlaylist(c.userPlaylists[i].id),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _SyncCard extends StatelessWidget {
  const _SyncCard({required this.onSignIn, required this.onDismiss});
  final VoidCallback onSignIn;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => AMGroup(
    children: [
      AMRow(
        minHeight: 64,
        leading: const AMIconSquare(ZenIcon.sparkle, AM.rose, size: 36),
        title: 'Sync your Replay',
        subtitle: 'Sign in to back up plays & badges',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AMButton(
              label: 'Sign in',
              style: AMButtonStyle.plain,
              onPressed: onSignIn,
            ),
            AMPressable(
              onTap: onDismiss,
              semanticLabel: 'Dismiss',
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: AMIcon(ZenIcon.close, size: 14, color: AM.textFaint),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _AtAGlanceStrip extends StatelessWidget {
  const _AtAGlanceStrip({required this.a, required this.streakNow});
  final ReplayAggregate a;
  final int streakNow;

  Widget _tile(String v, String l, {Color? c, double? h, Widget? extra}) =>
      Expanded(
        child: AMCard(
          padding: const EdgeInsets.all(14),
          radius: 24,
          child: SizedBox(
            height: h,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                extra ?? const SizedBox(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v,
                      style: AMType.numberSmall.copyWith(
                        fontSize: 28,
                        color: c,
                      ),
                    ),
                    Text(l, style: AMType.caption),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final skips = a.skips.fold<int>(0, (s, x) => s + x.skipCount);
    final skipPct = a.totalStarts > 0
        ? (skips * 100 / a.totalStarts).round().clamp(0, 100)
        : 0;
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _tile(
                '${a.totalQualifiedPlays}',
                'Plays',
                h: 120,
                extra: const AMIcon(ZenIcon.play, size: 20, color: AM.rose),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AMCard(
                  radius: 24,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      AMRing(
                        progress: (streakNow / 30).clamp(0.0, 1.0),
                        size: 64,
                        stroke: 7,
                        color: AM.rose,
                        child: Text(
                          '$streakNow',
                          style: AMType.numberSmall.copyWith(fontSize: 18),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text('Day streak', style: AMType.caption),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _tile('${a.topSongs.length}', 'Songs'),
            const SizedBox(width: 12),
            _tile('${a.topArtists.length}', 'Artists'),
            const SizedBox(width: 12),
            _tile('$skipPct%', 'Skipped', c: AM.rose),
          ],
        ),
      ],
    );
  }
}

class _CreatedMixCard extends StatelessWidget {
  const _CreatedMixCard({required this.pl, required this.onTap});
  final ReplayUserPlaylist pl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    child: SizedBox(
      width: 168,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              AMArtwork(seed: pl.id, width: 168, glow: true),
              Positioned(
                left: 8,
                bottom: 8,
                child: _Glass(
                  radius: 14,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AMIcon(ZenIcon.play, size: 12, color: AM.text),
                      const SizedBox(width: 4),
                      Text(
                        '${pl.trackCount}',
                        style: AMType.caption.copyWith(
                          color: AM.text,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            pl.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AMType.body.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Hero extends StatefulWidget {
  const _Hero({required this.a, required this.prev, required this.onStory});
  final ReplayAggregate a;
  final ReplayAggregate? prev;
  final VoidCallback onStory;
  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with TickerProviderStateMixin {
  AnimationController? _c;
  Offset _tilt = Offset.zero;
  int _unit = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ZenMotion.reduce(context)) {
      final c = _c;
      _c = null;
      c?.dispose();
    } else {
      _c ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 5),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  void _onPan(Offset p, Size s) => setState(
    () =>
        _tilt = Offset((p.dx / s.width - 0.5) * 2, (p.dy / s.height - 0.5) * 2),
  );

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final p = widget.prev;
    final mins = (a.totalListenedMs / 60000).round();
    final units = [
      (mins, 'minutes listened'),
      (mins ~/ 60, 'hours listened'),
      (a.totalQualifiedPlays, 'plays'),
    ];
    final u = units[_unit];
    final delta = (p != null && p.totalListenedMs > 0)
        ? ((a.totalListenedMs - p.totalListenedMs) * 100 / p.totalListenedMs)
              .round()
        : null;
    final top = a.topArtists.isEmpty ? null : a.topArtists.first;
    final song = a.topSongs.isEmpty ? null : a.topSongs.first;
    final pal = AM.palette(top?.artistName ?? 'replay');
    final h = math.min(MediaQuery.sizeOf(context).width - 32, 440.0) * 1.12;

    return LayoutBuilder(
      builder: (context, cons) {
        final size = Size(cons.maxWidth, h);
        return GestureDetector(
          onPanUpdate: (d) => _onPan(d.localPosition, size),
          onPanEnd: (_) => setState(() => _tilt = Offset.zero),
          child: Container(
            height: h,
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(
              shape: amShape(36),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [pal.first, pal.last],
              ),
            ),
            child: Stack(
              children: [
                if (top != null)
                  Positioned.fill(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      transform: Matrix4.translationValues(
                        _tilt.dx * -14,
                        _tilt.dy * -14,
                        0,
                      )..scaleByDouble(1.35, 1.35, 1.35, 1.0),
                      transformAlignment: Alignment.center,
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: 28,
                          sigmaY: 28,
                        ),
                        child: FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox(
                            width: 400,
                            height: 400,
                            child: AMArtwork(
                              seed: top.artistName,
                              url: top.imageUrl,
                              width: 400,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x22000000), Color(0xCC000000)],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _EqPainter(_c)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _Glass(
                            child: Text(
                              a.period.label.toUpperCase(),
                              style: AMType.caption.copyWith(
                                color: AM.text,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (delta != null)
                            _Glass(
                              child: Text(
                                '${delta >= 0 ? '▲' : '▼'} ${delta.abs()}%',
                                style: AMType.caption.copyWith(
                                  color: AM.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const Spacer(),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          ZenHaptics.tick();
                          setState(() => _unit = (_unit + 1) % units.length);
                        },
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: Column(
                            key: ValueKey(_unit),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: ZenCountUp(
                                  value: u.$1,
                                  style: AMType.number.copyWith(
                                    fontSize: 96,
                                    height: 0.95,
                                  ),
                                  duration: const Duration(milliseconds: 1400),
                                ),
                              ),
                              Text(
                                u.$2,
                                style: AMType.headline.copyWith(
                                  color: const Color(0xCCFFFFFF),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _Glass(
                              radius: 20,
                              child: Row(
                                children: [
                                  if (top != null)
                                    AMArtwork(
                                      seed: top.artistName,
                                      url: top.imageUrl,
                                      shape: ArtworkShape.circle,
                                      width: 36,
                                    ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Top artist',
                                          style: AMType.caption.copyWith(
                                            fontSize: 11,
                                          ),
                                        ),
                                        Text(
                                          top?.artistName ?? '—',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AMType.body.copyWith(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                        if (song != null)
                                          Text(
                                            song.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AMType.caption.copyWith(
                                              fontSize: 11,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          AMPressable(
                            onTap: widget.onStory,
                            semanticLabel: 'Play story',
                            child: Container(
                              width: 60,
                              height: 60,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AM.text,
                              ),
                              child: const Center(
                                child: AMIcon(
                                  ZenIcon.play,
                                  size: 26,
                                  color: AM.rose,
                                ),
                              ),
                            ),
                          ),
                        ],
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
}

class _EqPainter extends CustomPainter {
  _EqPainter(this.anim) : super(repaint: anim);
  final Animation<double>? anim;
  @override
  void paint(Canvas canvas, Size size) {
    final t = anim?.value ?? 0.25;
    const n = 30;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final base = 0.25 + 0.35 * math.sin(i * 0.55) * math.sin(i * 0.21 + 1);
      final h =
          size.height *
          0.5 *
          (0.35 +
              0.65 *
                  (0.5 + 0.5 * math.sin(t * math.pi * 2 + i * 0.6)) *
                  base.abs().clamp(0.2, 1.0));
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * w + 2, size.height - h, w - 4, h),
        Radius.circular((w - 4) / 2),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFFFFFFF).withValues(alpha: 0.18),
              const Color(0xFFFFFFFF).withValues(alpha: 0.01),
            ],
          ).createShader(r.outerRect),
      );
    }
  }

  @override
  bool shouldRepaint(_EqPainter o) => o.anim != anim;
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => ZenPage(
    title: 'Replay',
    slivers: [
      zenBox(const AMSkeleton(height: 32, radius: 9), top: 4, bottom: 16),
      zenBox(
        const AspectRatio(
          aspectRatio: 1,
          child: AMSkeleton(radius: AMRadius.xl),
        ),
        bottom: 16,
      ),
      zenBox(
        AMGroup(
          inset: 57,
          children: [
            for (var i = 0; i < 4; i++)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    AMSkeleton(width: 29, height: 29, radius: 7),
                    SizedBox(width: 12),
                    Expanded(child: AMSkeleton(height: 18, radius: 6)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    required this.action,
    required this.onTap,
  });
  final ZenIcon icon;
  final String text;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ZenPage(
    title: 'Replay',
    slivers: [
      SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AMIcon(icon, size: 44, color: AM.textFaint, stroke: 1.5),
                const SizedBox(height: 18),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: AMType.title.copyWith(fontSize: 20),
                ),
                if (action != null) ...[
                  const SizedBox(height: 22),
                  AMButton(
                    label: action,
                    style: AMButtonStyle.gray,
                    onPressed: onTap,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Top Artists, Top Songs & Albums/Videos Pages
// ─────────────────────────────────────────────────────────────────────────────

class TopArtistsPage extends StatelessWidget {
  const TopArtistsPage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final a = c.aggregate!;
    final artists = a.topArtists;
    final champ = artists.isEmpty ? null : artists.first;
    final rest = artists.skip(3).take(15).toList();
    final maxMs = artists.isEmpty
        ? 1
        : artists.first.listenedMs.clamp(1, 1 << 40);

    return ZenPage(
      title: 'Artists',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: champ?.artistName ?? 'artists',
      slivers: [
        if (artists.isNotEmpty)
          zenBox(
            AMEntrance(
              index: 0,
              child: Column(
                children: [
                  _Podium(
                    top: artists.take(3).toList(),
                    onTap: (ar, i) =>
                        showArtistSheet(context, c, ar, rank: i + 1),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: AMButton(
                          label: 'Play',
                          icon: ZenIcon.play,
                          style: AMButtonStyle.gray,
                          expand: true,
                          onPressed: () => c.host.playTracks([
                            for (final s in champ!.tracks) trackOf(s),
                          ], title: champ.artistName),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AMButton(
                          label: 'Playlist',
                          icon: ZenIcon.playlist,
                          style: AMButtonStyle.gray,
                          expand: true,
                          onPressed: () => showPlaylistSheet(
                            context,
                            c,
                            () => c.draftForArtist(champ!.artistName),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            top: 8,
            bottom: 24,
          ),
        if (rest.isNotEmpty)
          zenBox(
            AMEntrance(
              index: 1,
              child: AMGroup(
                inset: 96,
                children: [
                  for (final (i, x) in rest.indexed)
                    AMRow(
                      rank: i + 4,
                      minHeight: 72,
                      leading: AMArtwork(
                        seed: x.artistName,
                        url: x.imageUrl,
                        shape: ArtworkShape.circle,
                        width: 56,
                      ),
                      title: x.artistName,
                      subtitle: formatDuration(x.listenedMs),
                      trailing: SizedBox(
                        width: 52,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: x.listenedMs / maxMs),
                          duration: Duration(milliseconds: 700 + i * 60),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, _) => _Bar(v),
                        ),
                      ),
                      chevron: true,
                      onTap: () => showArtistSheet(context, c, x, rank: i + 4),
                    ),
                ],
              ),
            ),
            bottom: 24,
          ),
        if (a.discovery.newFoundGems.isNotEmpty) ...[
          zenBox(
            const AMSectionHeader(title: 'Fresh Finds', eyebrow: 'Discovered'),
            bottom: 12,
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 124,
              child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: a.discovery.newFoundGems.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final x = a.discovery.newFoundGems[i];
                  return ArtistOrb(
                    name: x.artistName,
                    imageUrl: x.imageUrl,
                    size: 88,
                    onTap: () => showArtistSheet(context, c, x),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class TopSongsPage extends StatelessWidget {
  const TopSongsPage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final songs = c.aggregate!.topSongs;
    final first = songs.isEmpty ? null : songs.first;
    final maxPlays = songs.isEmpty
        ? 1
        : songs.first.qualifiedPlays.clamp(1, 1 << 30);
    final art = (MediaQuery.sizeOf(context).width * 0.62).clamp(200.0, 260.0);

    return ZenPage(
      title: 'Songs',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: first?.trackId ?? 'songs',
      slivers: [
        if (first != null)
          zenBox(
            AMEntrance(
              child: Column(
                children: [
                  AMArtwork(
                    seed: first.trackId,
                    url: ZenImages.forTrack(first.trackId, first.coverUrl),
                    width: art,
                    glow: true,
                  ),
                  const SizedBox(height: 16),
                  Text('Top Songs', style: AMType.title),
                  Text(
                    'Replay · ${c.period.label}',
                    style: AMType.caption.copyWith(fontSize: 15),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: AMButton(
                          label: 'Play',
                          icon: ZenIcon.play,
                          style: AMButtonStyle.gray,
                          expand: true,
                          onPressed: () => c.host.playTracks([
                            for (final x in songs) trackOf(x),
                          ], title: 'Top songs'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AMButton(
                          label: 'Playlist',
                          icon: ZenIcon.playlist,
                          style: AMButtonStyle.gray,
                          expand: true,
                          onPressed: () =>
                              showPlaylistSheet(context, c, c.draftTopSongs),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            top: 8,
            bottom: 20,
          ),
        if (songs.isNotEmpty)
          zenBox(
            Column(
              children: [
                for (final (i, s) in songs.take(20).toList().indexed)
                  AMEntrance(
                    index: i % 10,
                    dy: 14,
                    child: _ChartRow(
                      rank: i + 1,
                      title: s.title,
                      artist: s.artistRaw,
                      trackId: s.trackId,
                      coverUrl: s.coverUrl,
                      plays: s.qualifiedPlays,
                      frac: s.qualifiedPlays / maxPlays,
                      onTap: () => c.host.playTracks(
                        [for (final x in songs) trackOf(x)],
                        startIndex: i,
                        title: 'Top songs',
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class AlbumsVideosPage extends StatelessWidget {
  const AlbumsVideosPage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final a = c.aggregate!;
    final albums = a.topAlbums.take(10).toList();
    final loops = a.loops.take(10).toList();
    final videos = a.topVideos.take(8).toList();
    final heavy = a.heavyRotation.take(10).toList();

    return ZenPage(
      title: 'Albums',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: albums.isEmpty ? 'albums' : albums.first.title,
      slivers: [
        if (albums.isNotEmpty)
          SliverToBoxAdapter(
            child: _AlbumFlow(
              albums: albums,
              onPlay: (al) => c.host.playTracks([
                for (final s in al.tracks) trackOf(s),
              ], title: al.title),
            ),
          ),
        if (loops.isNotEmpty) ...[
          zenBox(
            AMEntrance(
              index: 0,
              child: const AMSectionHeader(
                title: 'Loop Obsessions',
                eyebrow: '3+ consecutive plays',
              ),
            ),
            top: 24,
            bottom: 12,
          ),
          zenBox(
            AMEntrance(
              index: 1,
              child: AMGroup(
                inset: 76,
                children: [
                  for (final (i, l) in loops.indexed)
                    Builder(
                      builder: (_) {
                        final match = a.topSongs.cast<dynamic>().firstWhere(
                          (s) => s.trackId == l.trackId,
                          orElse: () => null,
                        );
                        return AMEntrance(
                          index: i % 8,
                          dy: 10,
                          child: AMSongRow(
                            title: l.title,
                            artist: l.artistRaw,
                            trackId: l.trackId,
                            coverUrl: match?.coverUrl,
                            trailing: AMPill(
                              label: '${l.consecutiveRuns}× loop',
                              color: AM.rose,
                              filled: true,
                            ),
                            onTap: () {
                              if (match != null) {
                                c.host.playTracks([
                                  trackOf(match),
                                ], title: l.title);
                              }
                            },
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
        if (videos.isNotEmpty) ...[
          zenBox(
            const AMSectionHeader(title: 'Videos', eyebrow: 'Watch again'),
            top: 28,
            bottom: 12,
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 194,
              child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: videos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final s = videos[i];
                  return AMPressable(
                    onTap: () => c.host.playTracks(
                      [for (final x in videos) trackOf(x)],
                      startIndex: i,
                      title: 'Videos',
                    ),
                    semanticLabel: s.title,
                    child: SizedBox(
                      width: 240,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  ZenArtwork(
                                    seed: s.trackId,
                                    url: ZenImages.forTrack(
                                      s.trackId,
                                      s.coverUrl,
                                    ),
                                    shape: ArtworkShape.wide,
                                    width: 240,
                                    glow: false,
                                  ),
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0x88000000),
                                    ),
                                    child: const Center(
                                      child: AMIcon(
                                        ZenIcon.play,
                                        size: 18,
                                        color: AM.text,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AMType.body.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            s.artistRaw,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AMType.caption,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        if (heavy.isNotEmpty) ...[
          zenBox(
            const AMSectionHeader(
              title: 'On repeat',
              eyebrow: 'Heavy rotation',
            ),
            top: 28,
            bottom: 12,
          ),
          zenBox(
            AMGroup(
              inset: 76,
              children: [
                for (final s in heavy)
                  AMSongRow(
                    title: s.title,
                    artist: s.artistRaw,
                    trackId: s.trackId,
                    coverUrl: s.coverUrl,
                    onTap: () =>
                        c.host.playTracks([trackOf(s)], title: s.title),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Time & Rhythm Insights Page
// ─────────────────────────────────────────────────────────────────────────────

class TimePage extends StatelessWidget {
  const TimePage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final a = c.aggregate!;
    return ZenPage(
      title: 'Time',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: 'time-${a.daypart.peakHour}',
      slivers: [
        zenBox(
          AMEntrance(
            index: 0,
            child: AMChartCard(
              title: 'Listening by hour',
              subtitle: 'Peak at ${_hourLabel(a.daypart.peakHour)}',
              child: Column(
                children: [
                  _HourArc(stat: a.daypart),
                  const SizedBox(height: 14),
                  _DaypartChips(stat: a.daypart),
                ],
              ),
            ),
          ),
          top: 4,
          bottom: 14,
        ),
        zenBox(
          AMEntrance(
            index: 1,
            child: AMChartCard(
              title: 'This week',
              subtitle: 'Minutes by day',
              child: _WeekBars(minutes: a.dayOfWeekMinutes),
            ),
          ),
          bottom: 14,
        ),
        zenBox(
          AMEntrance(index: 2, child: _PeakRhythmCard(agg: a)),
          bottom: 14,
        ),
        zenBox(
          AMEntrance(
            index: 3,
            child: AMChartCard(
              title: 'Heatmap',
              subtitle: 'Daily activity',
              child: _Heatmap(c: c, agg: a),
            ),
          ),
          bottom: 14,
        ),
        if (a.marathon != null)
          zenBox(
            AMEntrance(
              index: 4,
              child: AMChartCard(
                title: 'Marathon',
                subtitle: 'Longest session',
                child: _Marathon(m: a.marathon!),
              ),
            ),
            bottom: 14,
          ),
      ],
    );
  }
}

String _hourLabel(int h) {
  final ap = h >= 12 ? 'PM' : 'AM';
  final hh = h % 12 == 0 ? 12 : h % 12;
  return '$hh $ap';
}

class _HourArc extends StatefulWidget {
  const _HourArc({required this.stat});
  final DaypartStat stat;
  @override
  State<_HourArc> createState() => _HourArcState();
}

class _HourArcState extends State<_HourArc>
    with SingleTickerProviderStateMixin {
  late int _hour = widget.stat.peakHour.clamp(0, 23);
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ZenMotion.reduce(context) ? _grow.value = 1 : _grow.forward();
    });
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  void _pick(Offset p, Size size) {
    final center = Offset(size.width / 2, size.height - 6);
    final ang = math.atan2(center.dy - p.dy, p.dx - center.dx);
    final f = (1 - (ang / math.pi)).clamp(0.0, 0.9999);
    final h = (f * 24).floor();
    if (h != _hour) {
      ZenHaptics.tick();
      setState(() => _hour = h);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ms = widget.stat.hourlyMs.length == 24
        ? widget.stat.hourlyMs
        : List<int>.filled(24, 0);
    final minutes = (ms[_hour] / 60000).round();
    return LayoutBuilder(
      builder: (context, cons) {
        final size = Size(cons.maxWidth, cons.maxWidth * 0.62);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _skyTop(_hour).withValues(alpha: 0.55),
                const Color(0x00000000),
              ],
            ),
          ),
          child: SizedBox(
            height: size.height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) => _pick(d.localPosition, size),
                    onPanUpdate: (d) => _pick(d.localPosition, size),
                    onTapDown: (d) => _pick(d.localPosition, size),
                    child: AnimatedBuilder(
                      animation: _grow,
                      builder: (_, _) => CustomPaint(
                        painter: _ArcPainter(
                          ms,
                          _hour,
                          widget.stat.peakHour,
                          Curves.easeOutCubic.transform(_grow.value),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 4,
                  child: IgnorePointer(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AMIcon(
                          _hour >= 6 && _hour < 18 ? ZenIcon.sun : ZenIcon.moon,
                          size: 22,
                          color: AM.rose,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _hourLabel(_hour),
                          style: AMType.headline.copyWith(color: AM.textDim),
                        ),
                        ZenCountUp(
                          value: minutes,
                          suffix: ' min',
                          style: AMType.number.copyWith(fontSize: 38),
                          duration: const Duration(milliseconds: 300),
                        ),
                      ],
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
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.ms, this.selected, this.peak, this.t);
  final List<int> ms;
  final int selected;
  final int peak;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 6);
    final r = math.min(size.width / 2 - 6, size.height - 12);
    final maxV = ms.fold<int>(1, math.max);
    for (var i = 0; i < 24; i++) {
      final theta = math.pi * (1 - (i + 0.5) / 24);
      final norm = ms[i] / maxV;
      final len = r * (0.06 + 0.34 * norm * t);
      final from =
          center + Offset(math.cos(theta), -math.sin(theta)) * (r * 0.58);
      final to =
          center + Offset(math.cos(theta), -math.sin(theta)) * (r * 0.58 + len);
      final sel = i == selected;
      final stepAlpha = norm >= 0.75
          ? 1.0
          : (norm >= 0.45 ? 0.6 : (norm >= 0.15 ? 0.35 : 0.15));
      final color = sel
          ? AM.rose
          : (i == peak ? AM.rose : AM.rose.withValues(alpha: stepAlpha));
      canvas.drawLine(
        from,
        to,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 8
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ArcPainter o) =>
      o.selected != selected || o.t != t || o.ms != ms;
}

class _DaypartChips extends StatelessWidget {
  const _DaypartChips({required this.stat});
  final DaypartStat stat;
  @override
  Widget build(BuildContext context) {
    final parts = [
      (ZenIcon.sun, 'Morning', stat.morningMs),
      (ZenIcon.sun, 'Noon', stat.afternoonMs),
      (ZenIcon.moon, 'Evening', stat.eveningMs),
      (ZenIcon.moon, 'Night', stat.nightMs),
    ];
    final total = parts.fold<int>(0, (s, p) => s + p.$3);
    return Row(
      children: [
        for (final p in parts)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                decoration: ShapeDecoration(
                  color: AM.surfaceHi,
                  shape: amShape(AMRadius.m),
                ),
                child: Column(
                  children: [
                    AMIcon(p.$1, size: 16, color: AM.rose),
                    const SizedBox(height: 4),
                    ZenCountUp(
                      value: total == 0 ? 0 : (p.$3 * 100 / total).round(),
                      suffix: '%',
                      style: AMType.numberSmall.copyWith(fontSize: 15),
                      duration: const Duration(milliseconds: 800),
                    ),
                    const SizedBox(height: 2),
                    Text(p.$2, style: AMType.caption.copyWith(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WeekBars extends StatefulWidget {
  const _WeekBars({required this.minutes});
  final Map<int, int> minutes;
  @override
  State<_WeekBars> createState() => _WeekBarsState();
}

class _WeekBarsState extends State<_WeekBars> {
  int? _sel;
  static const _d = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final vals = [for (var d = 1; d <= 7; d++) widget.minutes[d] ?? 0];
    final maxV = vals.fold<int>(1, math.max);
    final top = vals.indexOf(maxV);
    return SizedBox(
      height: 190,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  ZenHaptics.tick();
                  setState(() => _sel = _sel == i ? null : i);
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AnimatedOpacity(
                      duration: AMDurations.fast,
                      opacity: _sel == i ? 1 : 0,
                      child: Text(
                        '${vals[i]}m',
                        style: AMType.caption.copyWith(
                          fontSize: 11,
                          color: AM.rose,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: vals[i] / maxV),
                      duration: Duration(milliseconds: 700 + i * 70),
                      curve: Curves.easeOutBack,
                      builder: (_, v, _) => Container(
                        width: 30,
                        height: 14 + 124 * v.clamp(0.0, 1.1),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: i == top || _sel == i
                                ? [AM.roseHi, AM.rose]
                                : [
                                    AM.rose.withValues(alpha: 0.45),
                                    AM.rose.withValues(alpha: 0.15),
                                  ],
                          ),
                          boxShadow: _sel == i
                              ? [
                                  BoxShadow(
                                    color: AM.rose.withValues(alpha: 0.6),
                                    blurRadius: 16,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _d[i],
                      style: AMType.caption.copyWith(
                        fontSize: 11,
                        color: i == top ? AM.rose : AM.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _Heatmap extends StatefulWidget {
  const _Heatmap({required this.c, required this.agg});
  final ReplayController c;
  final ReplayAggregate agg;
  @override
  State<_Heatmap> createState() => _HeatmapState();
}

class _HeatmapState extends State<_Heatmap> {
  late final List<DateTime> _days = _buildDays();
  int? _sel;

  List<DateTime> _buildDays() {
    final p = widget.agg.period;
    final out = <DateTime>[];
    var d = DateTime.utc(p.startWall.year, p.startWall.month, p.startWall.day);
    final end = p.endWall;
    while (d.isBefore(end) && out.length < 400) {
      out.add(d);
      d = d.add(const Duration(days: 1));
    }
    return out;
  }

  void _pick(Offset p, double cell, double gap, int lead) {
    final col = (p.dx / (cell + gap)).floor();
    final row = (p.dy / (cell + gap)).floor();
    if (row < 0 || row > 6 || col < 0) return;
    final idx = col * 7 + row - lead;
    if (idx < 0 || idx >= _days.length) return;
    if (idx != _sel) {
      ZenHaptics.tick();
      setState(() => _sel = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lead = (_days.first.weekday - 1);
    final cols = ((lead + _days.length) / 7).ceil();
    return LayoutBuilder(
      builder: (context, cons) {
        const gap = 5.0;
        final cell = math.min(30.0, (cons.maxWidth - gap * (cols - 1)) / cols);
        final width = cols * cell + (cols - 1) * gap;
        final height = 7 * cell + 6 * gap;
        final maxM = widget.agg.heatmapDays.values.fold<int>(1, math.max);
        final sel = _sel == null ? null : _days[_sel!];
        final selKey = sel == null ? null : _key(sel);
        final song = selKey == null ? null : widget.agg.dayTopSongs[selKey];
        final mins = selKey == null ? 0 : (widget.agg.heatmapDays[selKey] ?? 0);
        return Column(
          children: [
            Center(
              child: GestureDetector(
                onPanStart: (d) => _pick(d.localPosition, cell, gap, lead),
                onPanUpdate: (d) => _pick(d.localPosition, cell, gap, lead),
                onTapDown: (d) => _pick(d.localPosition, cell, gap, lead),
                child: CustomPaint(
                  size: Size(width, height),
                  painter: _HeatPainter(
                    _days,
                    widget.agg.heatmapDays,
                    maxM,
                    lead,
                    cell,
                    gap,
                    _sel,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: AMDurations.fast,
              child: sel == null
                  ? const SizedBox(
                      key: ValueKey('none'),
                      height: 58,
                      child: Center(
                        child: Text(
                          'Slide over the days',
                          style: AMType.caption,
                        ),
                      ),
                    )
                  : AMCard(
                      key: ValueKey(selKey),
                      radius: AMRadius.m,
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          if (song != null) ...[
                            AMArtwork(
                              seed: song.trackId,
                              url: ZenImages.forTrack(
                                song.trackId,
                                song.coverUrl,
                              ),
                              width: 38,
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Text(
                              song?.title ?? 'Quiet day',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.headline.copyWith(fontSize: 15),
                            ),
                          ),
                          Text(
                            '${sel.day}/${sel.month}',
                            style: AMType.caption,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '$mins min',
                            style: AMType.numberSmall.copyWith(
                              fontSize: 15,
                              color: AM.roseHi,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _HeatPainter extends CustomPainter {
  _HeatPainter(
    this.days,
    this.minutes,
    this.maxM,
    this.lead,
    this.cell,
    this.gap,
    this.sel,
  );
  final List<DateTime> days;
  final Map<String, int> minutes;
  final int maxM;
  final int lead;
  final double cell;
  final double gap;
  final int? sel;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < days.length; i++) {
      final pos = i + lead;
      final col = pos ~/ 7, row = pos % 7;
      final rect = Rect.fromLTWH(
        col * (cell + gap),
        row * (cell + gap),
        cell,
        cell,
      );
      final m = minutes[_key(days[i])] ?? 0;
      final v = m <= 0 ? 0.0 : (m / maxM).clamp(0.0, 1.0);
      final color = m <= 0
          ? AM.surfaceHi
          : AM.rose.withValues(
              alpha: v >= 0.75
                  ? 1.0
                  : (v >= 0.45 ? 0.6 : (v >= 0.18 ? 0.35 : 0.15)),
            );
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(8));
      canvas.drawRRect(rr, Paint()..color = color);
      if (sel == i) {
        canvas.drawRRect(
          rr.inflate(1.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = AM.text,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeatPainter o) =>
      o.sel != sel || o.days != days || o.minutes != minutes;
}

class _Marathon extends StatelessWidget {
  const _Marathon({required this.m});
  final MarathonSession m;
  @override
  Widget build(BuildContext context) {
    final h = m.durationMinutes ~/ 60, mm = m.durationMinutes % 60;
    return Row(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.92, end: 1.08),
          duration: const Duration(milliseconds: 1200),
          curve: Curves.easeInOut,
          onEnd: () {},
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: const AMIconSquare(ZenIcon.headphones, AM.rose, size: 44),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                h > 0 ? '${h}h ${mm}m' : '${mm}m',
                style: AMType.number.copyWith(fontSize: 32),
              ),
              const SizedBox(height: 2),
              Text(
                '${m.songCount} songs${m.topSongTitle != null ? ' · ${m.topSongTitle}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AMType.caption,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PeakRhythmCard extends StatelessWidget {
  const _PeakRhythmCard({required this.agg});
  final ReplayAggregate agg;

  @override
  Widget build(BuildContext context) {
    const names = [
      '',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    var bestDow = 1;
    var bestDowMin = -1;
    agg.dayOfWeekMinutes.forEach((d, mins) {
      if (mins > bestDowMin) {
        bestDowMin = mins;
        bestDow = d;
      }
    });
    final peakDayMin = agg.heatmapDays.values.fold<int>(0, math.max);
    final h = agg.daypart.peakHour;
    return AMCard(
      radius: AMRadius.l,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          AMIcon(
            h >= 6 && h < 18 ? ZenIcon.sun : ZenIcon.moon,
            size: 18,
            color: AM.rose,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Most active on ${names[bestDow.clamp(1, 7)]} around ${_hourLabel(h)} · ${peakDayMin}m single-day peak',
              style: AMType.caption.copyWith(color: AM.textDim),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Taste Profile Page
// ─────────────────────────────────────────────────────────────────────────────

class TastePage extends StatelessWidget {
  const TastePage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final a = c.aggregate!;
    return ZenPage(
      title: 'Taste',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: a.languages.isEmpty ? 'taste' : a.languages.first.language,
      slivers: [
        if (a.languages.isNotEmpty)
          zenBox(
            AMEntrance(
              index: 0,
              child: AMChartCard(
                title: 'Languages',
                subtitle: 'You speak',
                child: _LanguageStack(langs: a.languages),
              ),
            ),
            top: 4,
            bottom: 14,
          ),
        if (a.genres.isNotEmpty)
          zenBox(
            AMEntrance(
              index: 1,
              child: AMChartCard(
                title: 'Genres',
                subtitle: 'Your sound',
                child: _GenreBubbles(genres: a.genres),
              ),
            ),
            bottom: 14,
          ),
        if (_decadeTotal(a.decades) > 0)
          zenBox(
            AMEntrance(
              index: 2,
              child: AMChartCard(
                title: 'Eras',
                subtitle: 'Decades',
                child: _Decades(d: a.decades),
              ),
            ),
            bottom: 14,
          ),
        if (a.geography.isNotEmpty) ...[
          zenBox(
            AMEntrance(
              index: 3,
              child: const AMSectionHeader(
                title: 'Around the world',
                eyebrow: 'Countries',
              ),
            ),
            top: 8,
            bottom: 10,
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 136,
              child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: math.min(8, a.geography.length),
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final g = a.geography[i];
                  return AMEntrance(
                    index: i,
                    child: Container(
                      width: 112,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        color: AM.surface,
                        border: Border.all(color: const Color(0x22FFFFFF)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            g.flagEmoji ?? '🌍',
                            style: const TextStyle(fontSize: 34),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                g.countryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AMType.headline.copyWith(fontSize: 14),
                              ),
                              Text(
                                '${g.uniqueTrackCount} songs',
                                style: AMType.caption,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
        if (a.topComposers.isNotEmpty) ...[
          zenBox(
            const AMSectionHeader(
              title: 'Composers',
              eyebrow: 'Behind the music',
            ),
            bottom: 14,
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 128,
              child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: a.topComposers.take(10).length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final x = a.topComposers[i];
                  return ArtistOrb(
                    name: x.composerName,
                    imageUrl: x.imageUrl,
                    size: 84,
                    rank: i + 1,
                    onTap: () => showSongsSheet(
                      context,
                      c,
                      x.composerName,
                      x.topTracks,
                      subtitle: formatDuration(x.listenedMs),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        if (a.topSingers.isNotEmpty) ...[
          zenBox(
            const AMSectionHeader(title: 'Voices', eyebrow: 'Singers'),
            top: 28,
            bottom: 14,
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 128,
              child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: a.topSingers.take(10).length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final x = a.topSingers[i];
                  return ArtistOrb(
                    name: x.singerName,
                    imageUrl: x.imageUrl,
                    size: 84,
                    rank: i + 1,
                    onTap: () => showSongsSheet(
                      context,
                      c,
                      x.singerName,
                      x.topTracks,
                      subtitle: formatDuration(x.listenedMs),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        if (a.topMovie != null)
          zenBox(_MovieCard(c: c, m: a.topMovie!), top: 28),
      ],
    );
  }

  static int _decadeTotal(DecadesStat d) =>
      d.classicsMs + d.thousandsMs + d.tensMs + d.twentiesMs;
}

class _LanguageStack extends StatefulWidget {
  const _LanguageStack({required this.langs});
  final List<LanguageStat> langs;
  @override
  State<_LanguageStack> createState() => _LanguageStackState();
}

class _LanguageStackState extends State<_LanguageStack> {
  int _sel = 0;
  static const _cols = [
    AM.rose,
    Color(0xFF5E5CE6),
    Color(0xFF0A84FF),
    Color(0xFF30D158),
    Color(0xFFFF9F0A),
    Color(0xFFBF5AF2),
  ];

  @override
  Widget build(BuildContext context) {
    final l = widget.langs.take(6).toList();
    return Column(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1000),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              child: SizedBox(
                height: 54,
                child: Row(
                  children: [
                    for (final (i, x) in l.indexed)
                      Expanded(
                        flex: math.max(1, (x.percentage * 10 * v).round()),
                        child: GestureDetector(
                          onTap: () {
                            ZenHaptics.tick();
                            setState(() => _sel = i);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            margin: const EdgeInsets.only(right: 2),
                            color: _cols[i % _cols.length].withValues(
                              alpha: _sel == i ? 1 : 0.45,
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
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Row(
            key: ValueKey(_sel),
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _cols[_sel % _cols.length],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${l[_sel].language} · ${l[_sel].percentage.round()}%',
                style: AMType.headline,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Decades extends StatefulWidget {
  const _Decades({required this.d});
  final DecadesStat d;
  @override
  State<_Decades> createState() => _DecadesState();
}

class _DecadesState extends State<_Decades> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final items = [
      ('90s-', d.classicsMs),
      ('2000s', d.thousandsMs),
      ('2010s', d.tensMs),
      ('2020s', d.twentiesMs),
    ];
    final total = items.fold<int>(0, (s, e) => s + e.$2);
    final maxV = items.fold<int>(1, (s, e) => math.max(s, e.$2));
    return SizedBox(
      height: 130,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(height: 2, color: AM.stroke),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final (i, e) in items.indexed)
                GestureDetector(
                  onTap: () {
                    ZenHaptics.tick();
                    setState(() => _sel = _sel == i ? null : i);
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedOpacity(
                        duration: AMDurations.fast,
                        opacity: _sel == i || e.$2 == maxV ? 1 : 0,
                        child: Text(
                          '${total == 0 ? 0 : (e.$2 * 100 / total).round()}%',
                          style: AMType.numberSmall.copyWith(fontSize: 14),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: e.$2 / maxV),
                        duration: Duration(milliseconds: 600 + i * 120),
                        curve: Curves.easeOutBack,
                        builder: (_, v, _) {
                          final s = 24 + 40 * v.clamp(0.0, 1.1);
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: s,
                            height: s,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [
                                  e.$2 == maxV || _sel == i
                                      ? AM.roseHi
                                      : AM.rose.withValues(alpha: 0.5),
                                  AM.rose.withValues(alpha: 0.2),
                                ],
                              ),
                              boxShadow: _sel == i
                                  ? [
                                      BoxShadow(
                                        color: AM.rose.withValues(alpha: 0.6),
                                        blurRadius: 16,
                                      ),
                                    ]
                                  : null,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(e.$1, style: AMType.caption.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MovieCard extends StatelessWidget {
  const _MovieCard({required this.c, required this.m});
  final ReplayController c;
  final MovieStat m;
  @override
  Widget build(BuildContext context) {
    final first = m.tracks.isEmpty ? null : m.tracks.first;
    return AMCard(
      radius: AMRadius.l,
      onTap: () => showSongsSheet(
        context,
        c,
        m.movieName,
        m.tracks,
        subtitle: '${m.distinctTrackCount} songs',
      ),
      child: Row(
        children: [
          AMArtwork(
            seed: m.movieName,
            url: first == null
                ? null
                : ZenImages.forTrack(first.trackId, first.coverUrl),
            width: 74,
            shape: ArtworkShape.portrait,
            glow: true,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Top movie', style: AMType.caption),
                const SizedBox(height: 4),
                Text(
                  m.movieName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AMType.title.copyWith(fontSize: 22),
                ),
                const SizedBox(height: 6),
                Text(
                  '${m.distinctTrackCount} songs · ${m.qualifiedPlays} plays',
                  style: AMType.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GenreBubbles extends StatefulWidget {
  const _GenreBubbles({required this.genres});
  final List<GenreStat> genres;
  @override
  State<_GenreBubbles> createState() => _GenreBubblesState();
}

class _GenreBubblesState extends State<_GenreBubbles> {
  int _sel = 0;

  @override
  Widget build(BuildContext context) {
    final g = widget.genres.take(9).toList();
    final maxP = g.fold<double>(1, (m, x) => math.max(m, x.percentage));
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, x) in g.indexed)
              GestureDetector(
                onTap: () {
                  ZenHaptics.tick();
                  setState(() => _sel = i);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutBack,
                  width: 56 + 52 * (x.percentage / maxP),
                  height: 56 + 52 * (x.percentage / maxP),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _sel == i
                          ? [AM.roseHi, AM.rose]
                          : [
                              AM.rose.withValues(alpha: 0.5),
                              AM.rose.withValues(alpha: 0.15),
                            ],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(
                      x.genre,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: AMType.caption.copyWith(
                        color: AM.text,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: AMDurations.fast,
          child: Text(
            '${g[_sel].genre} · ${g[_sel].percentage.round()}% · ${g[_sel].songCount} songs',
            key: ValueKey(_sel),
            style: AMType.headline,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Moments & Deep Behavior Page
// ─────────────────────────────────────────────────────────────────────────────

String _bytes(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(0)} MB';
  return '${(b / 1024).toStringAsFixed(0)} KB';
}

String _shortDate(DateTime dt) {
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${m[dt.month - 1]} ${dt.day}, ${dt.year}';
}

class MomentsPage extends StatelessWidget {
  const MomentsPage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final a = c.aggregate!;
    final first = a.firstSongOfPeriod;
    final liked = [
      for (final s in a.topSongs)
        if (c.host.isLiked(s.trackId)) s,
    ].take(8).toList();
    final skips = a.skips.take(6).toList();
    final loyalty = a.loyalty;

    return ZenPage(
      title: 'Moments',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: first?.trackId ?? 'moments',
      slivers: [
        zenBox(
          AMEntrance(index: 0, child: ZenPersonalityCard(c: c)),
          top: 6,
          bottom: 16,
        ),
        zenBox(
          AMEntrance(
            index: 1,
            child: _Pager(
              height: 190,
              children: [
                if (first != null)
                  AMCard(
                    padding: const EdgeInsets.all(16),
                    radius: 30,
                    child: Row(
                      children: [
                        SongTile(
                          title: first.title,
                          artist: first.artistRaw,
                          trackId: first.trackId,
                          coverUrl: first.coverUrl,
                          size: 120,
                          showText: false,
                          glow: true,
                          onTap: () => c.host.playTracks([
                            trackOf(first),
                          ], title: first.title),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'First play of period',
                                style: AMType.caption,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                first.title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: AMType.title.copyWith(fontSize: 22),
                              ),
                              Text(
                                first.artistRaw,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AMType.body,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                _RingStat(
                  label: 'Finished',
                  value: (a.completionRate * 100).round(),
                  suffix: '%',
                  progress: a.completionRate,
                  color: AM.success,
                ),
                _OfflineCard(bytes: a.offlineDataSavedBytes),
              ],
            ),
          ),
          bottom: 18,
        ),
        zenBox(AMEntrance(index: 2, child: _FocusCard(a: a)), bottom: 14),
        if (loyalty != null)
          zenBox(
            AMEntrance(index: 3, child: _LoyaltyCard(loyalty: loyalty)),
            bottom: 14,
          ),
        if (a.discovery.totalArtistsCount > 0) ...[
          zenBox(
            AMEntrance(
              index: 4,
              child: const AMSectionHeader(
                title: 'Discovery',
                eyebrow: 'New vs familiar',
              ),
            ),
            top: 8,
            bottom: 12,
          ),
          zenBox(
            AMEntrance(
              index: 5,
              child: _DiscoveryCard(c: c, d: a.discovery),
            ),
            bottom: 22,
          ),
        ],
        if (liked.isNotEmpty) ...[
          zenBox(
            AMEntrance(
              index: 6,
              child: const AMSectionHeader(
                title: 'Loved',
                eyebrow: 'Liked & played',
              ),
            ),
            bottom: 14,
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 160,
              child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: liked.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => SongTile(
                  title: liked[i].title,
                  artist: liked[i].artistRaw,
                  trackId: liked[i].trackId,
                  coverUrl: liked[i].coverUrl,
                  size: 108,
                  onTap: () => c.host.playTracks([
                    trackOf(liked[i]),
                  ], title: liked[i].title),
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
        if (skips.isNotEmpty) ...[
          zenBox(
            AMEntrance(
              index: 7,
              child: const AMSectionHeader(
                title: 'Skip hall of fame',
                eyebrow: 'Skipped most',
              ),
            ),
            bottom: 12,
          ),
          zenBox(
            AMEntrance(
              index: 8,
              child: AMGroup(
                inset: 16,
                children: [
                  for (final sk in skips)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sk.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AMType.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${(sk.skipRate * 100).round()}%',
                                style: AMType.numberSmall.copyWith(
                                  color: AM.rose,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${sk.artistRaw} · ${sk.skipCount}/${sk.totalStarts}',
                            style: AMType.caption,
                          ),
                          const SizedBox(height: 6),
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: sk.skipRate),
                            duration: const Duration(milliseconds: 800),
                            curve: Curves.easeOutCubic,
                            builder: (_, v, _) => _Bar(v, h: 4),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FocusCard extends StatelessWidget {
  const _FocusCard({required this.a});
  final ReplayAggregate a;

  @override
  Widget build(BuildContext context) {
    final completionPct = (a.completionRate * 100).round().clamp(0, 100);
    final totalSkips = a.skips.fold<int>(0, (s, x) => s + x.skipCount);
    final skipPct = a.totalStarts > 0
        ? ((totalSkips / a.totalStarts) * 100).round().clamp(0, 100)
        : 0;
    final (String badge, Color color, String desc) = completionPct >= 85
        ? (
            'Deep immersion',
            AM.success,
            'You let songs play cleanly through to their final second.',
          )
        : (completionPct >= 65
              ? (
                  'Focused flow',
                  AM.rose,
                  'Steady and engaged across most of your queue.',
                )
              : (
                  'Fast explorer',
                  AM.accentSoft,
                  'Quickly sampling tracks and searching for new vibes.',
                ));

    return AMChartCard(
      title: 'Listening focus',
      trailing: AMPill(label: badge, color: color, filled: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(desc, style: AMType.body),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AMPill(label: '$completionPct% completed', color: AM.success),
              AMPill(
                label: '$skipPct% skipped · ${a.totalStarts} starts',
                color: AM.textDim,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LoyaltyCard extends StatelessWidget {
  const _LoyaltyCard({required this.loyalty});
  final LoyaltyStat loyalty;

  @override
  Widget build(BuildContext context) => AMChartCard(
    title: 'Artist loyalty',
    trailing: AMPill(
      label: '${loyalty.daysLoyal} days',
      color: AM.accentSoft,
      filled: true,
    ),
    child: Row(
      children: [
        AMRing(
          progress: (loyalty.daysLoyal / 365).clamp(0.0, 1.0),
          size: 74,
          stroke: 7,
          color: AM.rose,
          child: ZenCountUp(
            value: loyalty.daysLoyal,
            suffix: 'd',
            style: AMType.numberSmall.copyWith(fontSize: 18),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loyalty.artistName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AMType.title.copyWith(fontSize: 20),
              ),
              const SizedBox(height: 3),
              Text(
                'Listening since ${_shortDate(loyalty.firstPlayDate)} and still your #1.',
                style: AMType.caption,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _DiscoveryCard extends StatelessWidget {
  const _DiscoveryCard({required this.c, required this.d});
  final ReplayController c;
  final DiscoveryStat d;

  @override
  Widget build(BuildContext context) {
    final newPct = (d.newRatio * 100).round().clamp(0, 100);
    final gems = d.newFoundGems.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AMChartCard(
          title: '${d.newArtistsCount} new artists · $newPct%',
          subtitle: 'Out of ${d.totalArtistsCount} total artists this period',
          trailing: d.topNewArtist != null
              ? AMPill(
                  label: '#1 New: ${d.topNewArtist!.artistName}',
                  color: AM.rose,
                  filled: true,
                )
              : null,
          child: AMBarRow(
            label: 'New discovery ratio',
            value: '$newPct%',
            fraction: newPct / 100,
          ),
        ),
        if (gems.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Single-play gems', style: AMType.caption),
          const SizedBox(height: 10),
          SizedBox(
            height: 120,
            child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
              scrollDirection: Axis.horizontal,
              itemCount: gems.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => ArtistOrb(
                name: gems[i].artistName,
                imageUrl: gems[i].imageUrl,
                size: 76,
                onTap: () => showArtistSheet(context, c, gems[i]),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RingStat extends StatelessWidget {
  const _RingStat({
    required this.label,
    required this.value,
    required this.suffix,
    required this.progress,
    required this.color,
  });
  final String label;
  final int value;
  final String suffix;
  final double progress;
  final Color color;
  @override
  Widget build(BuildContext context) => AMCard(
    radius: AMRadius.l,
    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AMRing(
          progress: progress,
          size: 96,
          stroke: 8,
          color: color,
          child: ZenCountUp(
            value: value,
            suffix: suffix,
            style: AMType.numberSmall.copyWith(fontSize: 20),
            duration: const Duration(milliseconds: 900),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AMType.caption.copyWith(fontSize: 13, color: AM.textDim),
        ),
      ],
    ),
  );
}

class _OfflineCard extends StatelessWidget {
  const _OfflineCard({required this.bytes});
  final int bytes;
  @override
  Widget build(BuildContext context) => AMCard(
    radius: AMRadius.l,
    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 20),
        const AMIcon(ZenIcon.download, size: 30, color: AM.roseHi),
        const SizedBox(height: 14),
        Text(_bytes(bytes), style: AMType.numberSmall.copyWith(fontSize: 22)),
        const SizedBox(height: 22),
        Text(
          'Data saved',
          style: AMType.caption.copyWith(fontSize: 13, color: AM.textDim),
        ),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Listening History Page
// ─────────────────────────────────────────────────────────────────────────────

/// Searchable, date-grouped listening history page in the Zen v2 system.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.c});
  final ReplayController c;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  List<ReplayHistoryEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load([String? query]) async {
    setState(() => _loading = true);
    final items = await widget.c.host.fetchHistory(
      query: query ?? _search.text,
    );
    if (!mounted) return;
    setState(() {
      _entries = items;
      _loading = false;
    });
  }

  void _onSearchChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () => _load(q));
  }

  Future<void> _delete(ReplayHistoryEntry entry) async {
    ZenHaptics.tick();
    setState(() {
      _entries = _entries.where((e) => e.eventId != entry.eventId).toList();
    });
    await widget.c.host.deleteHistoryEntry(entry.eventId);
    if (!mounted) return;
    AMToast.show(context, 'Removed from history', icon: ZenIcon.trash);
  }

  PlaylistTrack _toPlaylistTrack(ReplayHistoryEntry e) => PlaylistTrack(
    trackId: e.trackId,
    title: e.title,
    artist: e.artist,
    album: e.album,
    coverUrl: e.coverUrl.isEmpty ? null : e.coverUrl,
    durationSec: e.durationMs ~/ 1000,
  );

  String _dateLabel(String dateKey) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final parsed = DateTime.tryParse(dateKey);
    if (parsed == null) return dateKey;
    final day = DateTime(parsed.year, parsed.month, parsed.day);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
  }

  String _timeLabel(DateTime dt) {
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ap';
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<ReplayHistoryEntry>>{};
    for (final e in _entries) {
      grouped.putIfAbsent(e.dateKey, () => <ReplayHistoryEntry>[]).add(e);
    }

    return ZenPage(
      title: 'History',
      eyebrow: '${_entries.length} plays',
      backLabel: 'Replay',
      ambient: true,
      seed: 'history',
      actions: [
        AMNavIcon(
          CupertinoIcons.arrow_2_circlepath,
          label: 'Refresh',
          onTap: () => _load(),
        ),
      ],
      slivers: [
        zenBox(
          AMSearchField(
            controller: _search,
            onChanged: _onSearchChanged,
            placeholder: 'Songs, artists or albums',
          ),
          top: 4,
          bottom: 16,
        ),
        if (_loading)
          zenBox(
            AMGroup(
              inset: 76,
              children: [
                for (var i = 0; i < 6; i++)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        AMSkeleton(width: 48, height: 48, radius: 8),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AMSkeleton(height: 16, radius: 6),
                              SizedBox(height: 6),
                              AMSkeleton(width: 120, height: 12, radius: 6),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          )
        else if (_entries.isEmpty)
          zenBox(
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 48,
                  horizontal: 20,
                ),
                child: Column(
                  children: [
                    const AMIcon(
                      ZenIcon.history,
                      size: 46,
                      color: AM.textFaint,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _search.text.trim().isEmpty
                          ? 'No recent listening history yet'
                          : 'No plays matching "${_search.text.trim()}"',
                      textAlign: TextAlign.center,
                      style: AMType.body,
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          for (final entry in grouped.entries) ...[
            SliverPersistentHeader(
              pinned: true,
              delegate: _DateHeader(
                _dateLabel(entry.key),
                formatDuration(
                  entry.value.fold<int>(0, (s, x) => s + x.listenedMs),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            zenBox(
              AMGroup(
                inset: 76,
                children: [
                  for (final (idx, e) in entry.value.indexed)
                    AMEntrance(
                      index: idx % 8,
                      dy: 12,
                      child: Dismissible(
                        key: ValueKey(e.eventId),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) => _delete(e),
                        background: Container(
                          color: const Color(0xFFFF453A),
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          child: const AMIcon(
                            ZenIcon.trash,
                            size: 20,
                            color: AM.text,
                          ),
                        ),
                        child: AMRow(
                          minHeight: 64,
                          leading: AMArtwork(
                            seed: e.trackId,
                            url: ZenImages.forTrack(
                              e.trackId,
                              e.coverUrl.isEmpty ? null : e.coverUrl,
                            ),
                            width: 48,
                          ),
                          title: e.title,
                          subtitle: e.artist,
                          value: _timeLabel(e.startedAt),
                          onTap: () {
                            final queue = [
                              for (final x in _entries) _toPlaylistTrack(x),
                            ];
                            final idx = _entries.indexOf(e);
                            widget.c.host.playTracks(
                              queue,
                              startIndex: idx < 0 ? 0 : idx,
                              title: 'Listening History',
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
              bottom: 22,
            ),
          ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Trophy Room & Achievements Page
// ─────────────────────────────────────────────────────────────────────────────

class TrophyRoomPage extends StatefulWidget {
  const TrophyRoomPage({
    super.key,
    required this.c,
    this.startOnTitles = false,
  });
  final ReplayController c;
  final bool startOnTitles;
  @override
  State<TrophyRoomPage> createState() => _TrophyRoomPageState();
}

class _TrophyRoomPageState extends State<TrophyRoomPage> {
  late int _tab = widget.startOnTitles ? 1 : 0;
  int _momentMode = 0; // 0 = Unique Songs, 1 = Total Plays
  AchCategory? _cat;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.c,
    builder: (context, _) {
      final snap = widget.c.snapshot;
      if (snap == null) {
        return const ZenPage(title: 'Trophies', ambient: true, slivers: []);
      }
      final total = snap.milestones.length;
      final unlocked = snap.unlockedCount;
      final w = MediaQuery.sizeOf(context).width;
      final cell = (w - 40 - 2 * 10) / 3;

      var list = [...snap.milestones];
      if (_cat != null) {
        list = [
          for (final m in list)
            if (m.def.category == _cat) m,
        ];
      }
      list.sort((a, b) {
        if (a.unlocked != b.unlocked) return a.unlocked ? -1 : 1;
        if (a.unlocked) return b.def.tier.index.compareTo(a.def.tier.index);
        return b.progress.compareTo(a.progress);
      });
      final titles = [...snap.titles]
        ..sort((a, b) {
          if (a.earned != b.earned) return a.earned ? -1 : 1;
          if (a.earned) return b.def.rarity.index.compareTo(a.def.rarity.index);
          return b.progress.compareTo(a.progress);
        });
      final next = AchievementEngine.nextUp(snap);

      return ZenPage(
        title: 'Trophies',
        eyebrow: '$unlocked of $total',
        backLabel: 'Replay',
        ambient: true,
        seed: 'trophies-${AchievementEngine.rarityOfBest(snap).name}',
        slivers: [
          zenBox(
            AMEntrance(
              index: 0,
              child: _Summary(unlocked: unlocked, total: total, snap: snap),
            ),
            top: 4,
            bottom: 18,
          ),
          if (next.isNotEmpty) ...[
            zenBox(
              AMEntrance(
                index: 1,
                child: const AMSectionHeader(
                  title: 'Almost there',
                  eyebrow: 'Next up',
                ),
              ),
              bottom: 12,
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 132,
                child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: next.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, i) => AMEntrance(
                    index: i,
                    dy: 0,
                    child: _NextUp(
                      s: next[i],
                      onTap: () =>
                          showMilestoneSheet(context, widget.c, next[i]),
                    ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 22)),
          ],
          zenBox(
            AMEntrance(
              index: 2,
              child: _GlassTabs(
                labels: const ['Badges', 'Titles', 'Moments'],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
            ),
            bottom: 16,
          ),
          if (_tab == 0) ...[
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: AMChoiceChip(
                        label: 'All',
                        selected: _cat == null,
                        onTap: () => setState(() => _cat = null),
                      ),
                    ),
                    for (final cat in AchCategory.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: AMChoiceChip(
                          label: cat.label,
                          selected: _cat == cat,
                          onTap: () => setState(() => _cat = cat),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 14)),
            zenSliverPad(
              SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: cell + 30,
                ),
                delegate: SliverChildBuilderDelegate((_, i) {
                  final s = list[i];
                  return AMEntrance(
                    index: i % 9,
                    dy: 18,
                    child: _Cell(
                      s: s,
                      size: cell,
                      onTap: () => showMilestoneSheet(context, widget.c, s),
                    ),
                  );
                }, childCount: list.length),
              ),
            ),
          ] else if (_tab == 1)
            zenSliverPad(
              SliverList(
                delegate: SliverChildBuilderDelegate((_, i) {
                  final t = titles[i];
                  final equipped = widget.c.ledger.equippedTitleId == t.def.id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AMEntrance(
                      index: i % 10,
                      child: AMPressable(
                        onTap: () => showTitleSheet(context, widget.c, t),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Opacity(
                              opacity: t.earned ? 1 : 0.7,
                              child: ZenTitlePlate.title(
                                t.def,
                                locked: !t.earned,
                              ),
                            ),
                            if (equipped)
                              const Positioned(
                                right: 10,
                                top: -8,
                                child: AMPill(
                                  label: 'Equipped',
                                  color: AM.rose,
                                  filled: true,
                                ),
                              ),
                            if (!t.earned)
                              Positioned(
                                left: 18,
                                right: 18,
                                bottom: 0,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: SizedBox(
                                    height: 3,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: t.progress,
                                        child: ColoredBox(
                                          color: t.def.rarity.color,
                                        ),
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
                }, childCount: titles.length),
              ),
            )
          else ...[
            zenBox(
              Row(
                children: [
                  AMChoiceChip(
                    label: 'Unique Songs',
                    selected: _momentMode == 0,
                    onTap: () => setState(() => _momentMode = 0),
                  ),
                  const SizedBox(width: 8),
                  AMChoiceChip(
                    label: 'Total Plays',
                    selected: _momentMode == 1,
                    onTap: () => setState(() => _momentMode = 1),
                  ),
                ],
              ),
              bottom: 14,
            ),
            zenSliverPad(
              _MilestoneMomentsList(c: widget.c, uniqueMode: _momentMode == 0),
            ),
          ],
        ],
      );
    },
  );
}

// FROZEN
class _Summary extends StatelessWidget {
  const _Summary({
    required this.unlocked,
    required this.total,
    required this.snap,
  });
  final int unlocked;
  final int total;
  final AchievementSnapshot snap;
  @override
  Widget build(BuildContext context) {
    final counts = {
      for (final r in Rarity.values)
        r: snap.unlockedMilestones.where((m) => m.def.rarity == r).length,
    };
    return AMCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          AMRing(
            progress: total == 0 ? 0 : unlocked / total,
            size: 92,
            stroke: 8,
            color: AM.rose,
            child: ZenCountUp(
              value: unlocked,
              style: AMType.numberSmall.copyWith(fontSize: 24),
              duration: const Duration(milliseconds: 900),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${snap.earnedTitles.length} titles',
                  style: AMType.headline,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final r in Rarity.values)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: r.color,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${counts[r]}',
                            style: AMType.caption.copyWith(color: AM.textDim),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// FROZEN
class _Cell extends StatelessWidget {
  const _Cell({required this.s, required this.size, required this.onTap});
  final MilestoneStatus s;
  final double size;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final locked = !s.unlocked;
    final hidden = s.def.hidden && locked;
    return AMPressable(
      onTap: () {
        ZenHaptics.tap();
        onTap();
      },
      semanticLabel: hidden ? 'Secret milestone' : s.def.name,
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              ZenBadge.milestone(s.def, size: size - 6, locked: locked),
              if (locked && !hidden && s.progress > 0)
                Positioned(
                  bottom: 0,
                  child: SizedBox(
                    width: size * 0.5,
                    height: 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: ColoredBox(
                        color: AM.stroke,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: s.progress,
                            child: ColoredBox(color: s.def.rarity.color),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            hidden ? '???' : s.def.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AMType.caption.copyWith(
              fontSize: 11,
              color: locked ? AM.textFaint : AM.textDim,
            ),
          ),
        ],
      ),
    );
  }
}

// FROZEN
class _NextUp extends StatelessWidget {
  const _NextUp({required this.s, required this.onTap});
  final MilestoneStatus s;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    child: SizedBox(
      width: 108,
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              AMRing(
                progress: s.progress,
                size: 92,
                stroke: 4,
                color: s.def.rarity.color,
              ),
              ZenBadge.milestone(s.def, size: 68, locked: true),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${(s.progress * 100).round()}%',
            style: AMType.caption.copyWith(color: s.def.rarity.color),
          ),
        ],
      ),
    ),
  );
}

// FROZEN
class _MilestoneMomentsList extends StatelessWidget {
  const _MilestoneMomentsList({required this.c, required this.uniqueMode});
  final ReplayController c;
  final bool uniqueMode;

  static const _uniqueTargets = [1, 10, 50, 100, 500, 1000, 5000, 10000];
  static const _totalTargets = [1, 100, 500, 1000, 2500, 5000, 10000];

  @override
  Widget build(BuildContext context) {
    final idx = c.host.allTimeIndex() ?? AllTimeIndex();
    final marks = uniqueMode ? idx.uniqueSongMarks : idx.totalPlayMarks;
    final map = {for (final m in marks) m.n: m};
    final targets = uniqueMode ? _uniqueTargets : _totalTargets;
    final currentCount = uniqueMode
        ? idx.firstQualifiedPlayByTrack.length
        : idx.totalQualifiedPlays;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return SliverList(
      delegate: SliverChildBuilderDelegate((_, i) {
        final target = targets[i];
        final m = map[target];
        final reached = m != null;
        final progress = target == 0
            ? 0.0
            : (currentCount / target).clamp(0.0, 1.0);
        final label = '${uniqueMode ? 'Song' : 'Play'} #$target';
        final when = m == null
            ? ''
            : '${months[m.localWall.month - 1]} ${m.localWall.day}, ${m.localWall.year}';

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AMCard(
            padding: const EdgeInsets.all(14),
            radius: AMRadius.m,
            onTap: m == null
                ? null
                : () => c.host.playTracks([
                    PlaylistTrack(
                      trackId: m.trackId,
                      title: m.trackTitle,
                      artist: m.artistRaw,
                    ),
                  ], title: label),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: reached ? AM.roseGradient : null,
                    color: reached ? null : AM.surfaceTop,
                  ),
                  child: Center(
                    child: Text(
                      target >= 1000 ? '${target ~/ 1000}k' : '$target',
                      style: AMType.numberSmall.copyWith(
                        fontSize: 13,
                        color: reached ? AM.text : AM.textFaint,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: reached
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$label · ${m.trackTitle}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.headline.copyWith(fontSize: 15),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${m.artistRaw} · $when',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AMType.caption,
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    label,
                                    style: AMType.headline.copyWith(
                                      fontSize: 15,
                                      color: AM.textDim,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${(progress * 100).round()}%',
                                  style: AMType.caption,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: SizedBox(
                                height: 4,
                                child: ColoredBox(
                                  color: AM.stroke,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: progress,
                                      child: const ColoredBox(color: AM.rose),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      }, childCount: targets.length),
    );
  }
}

/// Dedicated Video Songs Replay page (shows only watched music videos, never normal audio songs).
class VideosPage extends StatelessWidget {
  const VideosPage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final videos = c.aggregate!.topVideos;
    final first = videos.isEmpty ? null : videos.first;

    return ZenPage(
      title: 'Video Songs',
      eyebrow: c.period.label,
      backLabel: 'Replay',
      ambient: true,
      seed: first?.trackId ?? 'videos',
      slivers: [
        if (videos.isEmpty)
          zenBox(
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 24),
                child: Column(
                  children: [
                    const AMIcon(ZenIcon.play, size: 46, color: AM.textFaint),
                    const SizedBox(height: 14),
                    Text(
                      'No video songs watched in this period',
                      textAlign: TextAlign.center,
                      style: AMType.body.copyWith(color: AM.textDim),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          zenBox(
            Column(
              children: [
                for (final (i, s) in videos.take(20).toList().indexed)
                  AMEntrance(
                    index: i % 8,
                    dy: 14,
                    child: AMPressable(
                      onTap: () => c.host.playTracks(
                        [for (final x in videos) trackOf(x)],
                        startIndex: i,
                        title: 'Video Songs',
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          color: AM.surface,
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox(
                                width: 120,
                                child: AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      ZenArtwork(
                                        seed: s.trackId,
                                        url: ZenImages.forTrack(
                                          s.trackId,
                                          s.coverUrl,
                                        ),
                                        shape: ArtworkShape.wide,
                                        width: 120,
                                        glow: false,
                                      ),
                                      Container(
                                        width: 30,
                                        height: 30,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Color(0x88000000),
                                        ),
                                        child: const Center(
                                          child: AMIcon(
                                            ZenIcon.play,
                                            size: 14,
                                            color: AM.text,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AMType.body.copyWith(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    s.artistRaw,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AMType.caption,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${s.qualifiedPlays}×',
                              style: AMType.numberSmall.copyWith(fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Glass extends StatelessWidget {
  const _Glass({
    required this.child,
    this.radius = 22,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });
  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: const Color(0x40FFFFFF), width: 0.7),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x33FFFFFF), Color(0x0AFFFFFF)],
          ),
        ),
        child: child,
      ),
    ),
  );
}

class _ArtistCarousel extends StatefulWidget {
  const _ArtistCarousel({required this.artists, required this.onTap});
  final List<dynamic> artists;
  final void Function(dynamic artist, int index) onTap;
  @override
  State<_ArtistCarousel> createState() => _ArtistCarouselState();
}

class _ArtistCarouselState extends State<_ArtistCarousel> {
  final _pc = PageController(viewportFraction: 0.56);
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => setState(() => _page = _pc.page ?? 0));
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 270,
    child: PageView.builder(
      controller: _pc,
      clipBehavior: Clip.none,
      itemCount: widget.artists.length,
      onPageChanged: (_) => ZenHaptics.tick(),
      itemBuilder: (_, i) {
        final ar = widget.artists[i];
        final d = (_page - i).abs().clamp(0.0, 1.0);
        return Transform.scale(
          scale: 1 - 0.18 * d,
          child: Opacity(
            opacity: 1 - 0.45 * d,
            child: AMPressable(
              onTap: () => widget.onTap(ar, i),
              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      AMArtwork(
                        seed: ar.artistName,
                        url: ar.imageUrl,
                        shape: ArtworkShape.circle,
                        width: 190,
                        glow: d < 0.2,
                      ),
                      Transform.translate(
                        offset: const Offset(0, 12),
                        child: _Glass(
                          radius: 14,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: Text(
                            '#${i + 1}',
                            style: AMType.numberSmall.copyWith(fontSize: 15),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    ar.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AMType.headline,
                  ),
                  Text(
                    '${(ar.listenedMs / 60000).round()} min',
                    style: AMType.caption,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _GlassTabs extends StatelessWidget {
  const _GlassTabs({
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => _Glass(
    radius: 26,
    padding: const EdgeInsets.all(4),
    child: LayoutBuilder(
      builder: (_, cons) {
        final w = cons.maxWidth / labels.length;
        return SizedBox(
          height: 38,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutBack,
                left: w * index,
                width: w,
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: AM.roseGradient,
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, l) in labels.indexed)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (i == index) return;
                          ZenHaptics.tick();
                          onChanged(i);
                        },
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: AMType.caption.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: i == index ? AM.text : AM.textDim,
                            ),
                            child: Text(l),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _Pager extends StatefulWidget {
  const _Pager({required this.children, required this.height});
  final List<Widget> children;
  final double height;
  @override
  State<_Pager> createState() => _PagerState();
}

class _PagerState extends State<_Pager> {
  final _pc = PageController(viewportFraction: 0.9);
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => setState(() => _page = _pc.page ?? 0));
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        height: widget.height,
        child: PageView.builder(
          controller: _pc,
          clipBehavior: Clip.none,
          itemCount: widget.children.length,
          onPageChanged: (_) => ZenHaptics.tick(),
          itemBuilder: (_, i) {
            final d = (_page - i).abs().clamp(0.0, 1.0);
            return Transform.scale(
              scale: 1 - 0.06 * d,
              child: Opacity(
                opacity: 1 - 0.4 * d,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: widget.children[i],
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: (_page.round() == i) ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: (_page.round() == i) ? AM.rose : AM.textFaint,
              ),
            ),
        ],
      ),
    ],
  );
}

class _ExploreCard {
  const _ExploreCard(
    this.title,
    this.value,
    this.label,
    this.icon,
    this.color,
    this.onTap,
  );
  final String title, value, label;
  final ZenIcon icon;
  final Color color;
  final VoidCallback onTap;
}

class _ExploreDeck extends StatefulWidget {
  const _ExploreDeck({required this.cards});
  final List<_ExploreCard> cards;
  @override
  State<_ExploreDeck> createState() => _ExploreDeckState();
}

class _ExploreDeckState extends State<_ExploreDeck> {
  final _pc = PageController(viewportFraction: 0.52);
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => setState(() => _page = _pc.page ?? 0));
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 250,
    child: PageView.builder(
      controller: _pc,
      clipBehavior: Clip.none,
      itemCount: widget.cards.length,
      onPageChanged: (_) => ZenHaptics.tick(),
      itemBuilder: (_, i) {
        final x = widget.cards[i];
        final d = i - _page;
        final sc = 1 - 0.1 * d.abs().clamp(0.0, 1.0);
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(d * -0.32)
            ..scaleByDouble(sc, sc, sc, 1.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: AMPressable(
              onTap: () {
                ZenHaptics.tap();
                x.onTap();
              },
              child: Container(
                clipBehavior: Clip.antiAlias,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: const Color(0x33FFFFFF),
                    width: 0.8,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [x.color, x.color.withValues(alpha: 0.35)],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -30,
                      top: 6,
                      child: Transform.translate(
                        offset: Offset(d * -40, 0),
                        child: Opacity(
                          opacity: 0.22,
                          child: AMIcon(x.icon, size: 130, color: AM.text),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              x.value,
                              style: AMType.number.copyWith(fontSize: 44),
                            ),
                          ),
                          Text(
                            x.label,
                            style: AMType.caption.copyWith(
                              color: const Color(0xCCFFFFFF),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            x.title,
                            style: AMType.headline.copyWith(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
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
      },
    ),
  );
}

class _DockButton extends StatelessWidget {
  const _DockButton(this.icon, this.label, this.onTap);
  final ZenIcon icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: AMPressable(
        onTap: () {
          ZenHaptics.tap();
          onTap();
        },
        child: _Glass(
          radius: 24,
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                AMIcon(icon, size: 22, color: AM.rose),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AMType.caption.copyWith(color: AM.text),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.v, {this.h = 4});
  final double v, h;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(h / 2),
    child: SizedBox(
      height: h,
      child: ColoredBox(
        color: AM.stroke,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: v.clamp(0.0, 1.0),
            child: const ColoredBox(color: AM.rose),
          ),
        ),
      ),
    ),
  );
}

class _Podium extends StatelessWidget {
  const _Podium({required this.top, required this.onTap});
  final List<dynamic> top;
  final void Function(dynamic artist, int index) onTap;

  @override
  Widget build(BuildContext context) {
    final order = [1, 0, 2].where((i) => i < top.length).toList();
    const art = {0: 130.0, 1: 96.0, 2: 88.0};
    const ped = {0: 96.0, 1: 66.0, 2: 46.0};
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final i in order)
          Expanded(
            child: AMPressable(
              onTap: () => onTap(top[i], i),
              child: Column(
                children: [
                  AMArtwork(
                    seed: top[i].artistName,
                    url: top[i].imageUrl,
                    shape: ArtworkShape.circle,
                    width: art[i]!,
                    glow: i == 0,
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      top[i].artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: AMType.headline.copyWith(fontSize: 15),
                    ),
                  ),
                  Text(
                    '${(top[i].listenedMs / 60000).round()} min',
                    style: AMType.caption,
                  ),
                  const SizedBox(height: 8),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: ped[i]!),
                    duration: Duration(milliseconds: 700 + i * 150),
                    curve: Curves.easeOutBack,
                    builder: (_, h, _) => Container(
                      height: h.clamp(0.0, 200.0),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      alignment: Alignment.topCenter,
                      padding: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(18),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AM.rose.withValues(alpha: i == 0 ? 0.9 : 0.5),
                            AM.rose.withValues(alpha: 0.05),
                          ],
                        ),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: AMType.number.copyWith(fontSize: 26),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ChartRow extends StatelessWidget {
  const _ChartRow({
    required this.rank,
    required this.title,
    required this.artist,
    required this.trackId,
    required this.coverUrl,
    required this.plays,
    required this.frac,
    required this.onTap,
  });
  final int rank, plays;
  final String title, artist, trackId;
  final String? coverUrl;
  final double frac;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(6, 8, 14, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: AM.surface,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: AMType.number.copyWith(
                fontSize: rank < 10 ? 34 : 26,
                color: rank <= 3 ? AM.rose : AM.textFaint,
              ),
            ),
          ),
          AMArtwork(
            seed: trackId,
            url: ZenImages.forTrack(trackId, coverUrl),
            width: 54,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AMType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AMType.caption,
                ),
                const SizedBox(height: 6),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: frac),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => _Bar(v, h: 3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text('$plays×', style: AMType.numberSmall.copyWith(fontSize: 14)),
        ],
      ),
    ),
  );
}

class _AlbumFlow extends StatefulWidget {
  const _AlbumFlow({required this.albums, required this.onPlay});
  final List<dynamic> albums;
  final void Function(dynamic album) onPlay;
  @override
  State<_AlbumFlow> createState() => _AlbumFlowState();
}

class _AlbumFlowState extends State<_AlbumFlow> {
  final _pc = PageController(viewportFraction: 0.58);
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => setState(() => _page = _pc.page ?? 0));
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cur = _page.round().clamp(0, widget.albums.length - 1);
    return Column(
      children: [
        SizedBox(
          height: 250,
          child: PageView.builder(
            controller: _pc,
            clipBehavior: Clip.none,
            itemCount: widget.albums.length,
            onPageChanged: (_) => ZenHaptics.tick(),
            itemBuilder: (_, i) {
              final al = widget.albums[i];
              final d = (i - _page).clamp(-1.5, 1.5);
              final sc = 1 - 0.12 * d.abs().clamp(0.0, 1.0);
              final art =
                  al.coverUrl ??
                  (al.tracks.isNotEmpty
                      ? ZenImages.forTrack(
                          al.tracks.first.trackId,
                          al.tracks.first.coverUrl,
                        )
                      : null);
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0015)
                  ..rotateY(d * -0.7)
                  ..scaleByDouble(sc, sc, sc, 1.0),
                child: Center(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: 0.88,
                      child: AlbumCard(
                        title: '',
                        seed: al.albumId,
                        coverUrl: art,
                        size: 176,
                        onTap: () => widget.onPlay(al),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Text(
            widget.albums[cur].title,
            key: ValueKey(cur),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AMType.title.copyWith(fontSize: 20),
          ),
        ),
      ],
    );
  }
}

Color _skyTop(int h) => h < 5
    ? const Color(0xFF0B1026)
    : h < 9
    ? const Color(0xFFFF9F6B)
    : h < 17
    ? const Color(0xFF4FA3FF)
    : h < 20
    ? const Color(0xFFFF5E8A)
    : const Color(0xFF0B1026);

class _DateHeader extends SliverPersistentHeaderDelegate {
  _DateHeader(this.label, this.total);
  final String label, total;
  @override
  double get minExtent => 46;
  @override
  double get maxExtent => 46;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) => ClipRect(
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        color: overlaps ? const Color(0x99000000) : const Color(0x00000000),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: AMType.title.copyWith(fontSize: 20)),
            ),
            Text(total, style: AMType.caption),
          ],
        ),
      ),
    ),
  );

  @override
  bool shouldRebuild(_DateHeader o) => o.label != label || o.total != total;
}
