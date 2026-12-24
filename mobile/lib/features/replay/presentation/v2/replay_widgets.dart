import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../../design/zen/zen_artwork.dart';
import '../../../../design/zen/zen_components.dart';
import '../../../../design/zen/zen_haptics.dart';
import '../../../../design/zen/zen_icons.dart';
import '../../../../design/zen/zen_inputs.dart';
import '../../../../design/zen/zen_motion.dart';
import '../../../../design/zen/zen_tokens.dart';
import '../../../achievements/domain/achievement_engine.dart';
import '../../../achievements/domain/achievement_ledger.dart';
import '../../../achievements/domain/achievement_models.dart';
import '../../../achievements/domain/title_catalog.dart';
import '../../../achievements/presentation/achievement_ui.dart';
import '../../../achievements/presentation/zen_badge.dart';
import '../../../playlists/domain/playlist_models.dart';
import '../../domain/listener_personality.dart';
import '../../domain/match_code.dart';
import '../../domain/models/match_models.dart';
import '../../domain/quiz_engine.dart';
import '../../domain/replay_aggregate.dart';
import '../../domain/services/gift_service.dart';
import '../../domain/services/replay_match_service.dart';
import 'replay_apple_kit.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoPageRoute;
import 'replay_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Page Scaffold & Chrome
// ─────────────────────────────────────────────────────────────────────────────

/// Round glass icon button (back, close, share...).
class ZenCircleButton extends StatelessWidget {
  const ZenCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 34,
    this.color = AM.text,
    this.semanticLabel,
    this.filled = false,
  });
  final ZenIcon icon;
  final VoidCallback? onTap;
  final double size;
  final Color color;
  final String? semanticLabel;
  final bool filled;

  @override
  Widget build(BuildContext context) => AMCircleButton(
    icon: icon,
    onTap: onTap,
    size: size,
    color: color,
    semanticLabel: semanticLabel,
    filled: filled,
  );
}

/// Page chrome used by every Replay page: ambient tinted background, pinned
/// glass header that collapses a large title, clamped scrolling.
class ZenPage extends StatelessWidget {
  const ZenPage({
    super.key,
    required this.title,
    required this.slivers,
    this.eyebrow,
    this.backLabel = 'Back',
    this.ambient = false,
    this.seed = 'zenify',
    this.actions = const [],
    this.onBack,
    this.controller,
    this.bottom,
  });

  final String title;
  final String? eyebrow;
  final String backLabel;
  final bool ambient;
  final String seed;
  final List<Widget> slivers;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final ScrollController? controller;

  /// Pinned widget floating above the bottom inset (e.g. a primary action).
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final pal = AM.palette(seed);
    final top = MediaQuery.paddingOf(context).top;
    final bot = MediaQuery.paddingOf(context).bottom;
    return ZenMaterial(
      child: ColoredBox(
        color: AM.ink,
        child: Stack(
          children: [
            if (ambient)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 300,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [pal.first.withValues(alpha: 0.45), AM.ink],
                    ),
                  ),
                ),
              ),
            CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
              controller: controller,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _Header(
                    title: title,
                    eyebrow: eyebrow,
                    top: top,
                    actions: actions,
                    backLabel: backLabel,
                    onBack: onBack ?? () => Navigator.of(context).maybePop(),
                  ),
                ),
                ...slivers,
                SliverToBoxAdapter(
                  child: SizedBox(height: bot + (bottom == null ? 32 : 110)),
                ),
              ],
            ),
            if (bottom != null)
              Positioned(left: 16, right: 16, bottom: bot + 16, child: bottom!),
          ],
        ),
      ),
    );
  }
}

class _Header extends SliverPersistentHeaderDelegate {
  _Header({
    required this.title,
    required this.eyebrow,
    required this.top,
    required this.actions,
    required this.onBack,
    required this.backLabel,
  });
  final String title;
  final String? eyebrow;
  final double top;
  final List<Widget> actions;
  final VoidCallback onBack;
  final String backLabel;

  @override
  double get minExtent => top + 44;
  @override
  double get maxExtent => top + 44 + 74;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final k = (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final small = ((k - 0.6) / 0.4).clamp(0.0, 1.0);
    return ClipRect(
      child: SizedBox.expand(
        child: Stack(
          children: [
            Positioned.fill(
              child: Opacity(
                opacity: small,
                child: const AMBlur(
                  tint: Color(0xCC000000),
                  hairlineBottom: true,
                  child: SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: 44,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Center(
                      child: Opacity(
                        opacity: small,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 92),
                          child: Text(
                            title,
                            style: AMType.headline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        AMPressable(
                          onTap: onBack,
                          semanticLabel: 'Back',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const AMIcon(
                                  ZenIcon.chevronLeft,
                                  size: 20,
                                  color: AM.rose,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  backLabel,
                                  style: AMType.body.copyWith(color: AM.rose),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        Row(mainAxisSize: MainAxisSize.min, children: actions),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 6,
              child: Opacity(
                opacity: (1 - k * 2).clamp(0.0, 1.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AMType.display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (eyebrow != null) Text(eyebrow!, style: AMType.caption),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_Header o) =>
      o.title != title ||
      o.eyebrow != eyebrow ||
      o.top != top ||
      o.backLabel != backLabel;
}

class AMNavIcon extends StatelessWidget {
  const AMNavIcon(this.icon, {super.key, required this.onTap, this.label});
  final IconData icon;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    semanticLabel: label,
    child: SizedBox(
      width: 44,
      height: 44,
      child: Icon(icon, size: 24, color: AM.rose),
    ),
  );
}

SliverPadding zenSliverPad(
  Widget sliver, {
  double top = 0,
  double bottom = 0,
}) => SliverPadding(
  padding: EdgeInsets.fromLTRB(16, top, 16, bottom),
  sliver: sliver,
);

SliverToBoxAdapter zenBox(
  Widget child, {
  double top = 0,
  double bottom = 0,
  bool inset = true,
}) => SliverToBoxAdapter(
  child: Padding(
    padding: EdgeInsets.fromLTRB(inset ? 16 : 0, top, inset ? 16 : 0, bottom),
    child: child,
  ),
);

// ─────────────────────────────────────────────────────────────────────────────
// Artwork Cards & Tiles
// ─────────────────────────────────────────────────────────────────────────────

/// Small rank number chip used on artwork corners.
class RankChip extends StatelessWidget {
  const RankChip(this.rank, {super.key, this.gold = false});
  final int rank;
  final bool gold;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 7),
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: gold ? AM.rose : const Color(0x99000000),
      shape: const StadiumBorder(),
    ),
    child: Text('$rank', style: AMType.numberSmall.copyWith(fontSize: 12)),
  );
}

/// Artists: plain Apple circle.
class ArtistOrb extends StatefulWidget {
  const ArtistOrb({
    super.key,
    required this.name,
    this.imageUrl,
    this.rank,
    this.size = 96,
    this.champion = false,
    this.onTap,
    this.corner,
    this.showName = true,
  });
  final String name;
  final String? imageUrl;
  final int? rank;
  final double size;
  final bool champion;
  final VoidCallback? onTap;
  final Widget? corner;
  final bool showName;

  @override
  State<ArtistOrb> createState() => _ArtistOrbState();
}

class _ArtistOrbState extends State<ArtistOrb> {
  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    const ring = 0.0;
    return AMPressable(
      onTap: widget.onTap,
      semanticLabel: widget.name,
      child: SizedBox(
        width: s + ring * 2,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: s + ring * 2,
              height: s + ring * 2,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  AMArtwork(
                    seed: widget.name,
                    url: widget.imageUrl,
                    shape: ArtworkShape.circle,
                    width: s,
                    glow: false,
                  ),
                  if (widget.corner != null)
                    Positioned(right: -4, bottom: -4, child: widget.corner!),
                ],
              ),
            ),
            if (widget.showName) ...[
              const SizedBox(height: 8),
              Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AMType.body.copyWith(fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AMSongRow extends StatelessWidget {
  const AMSongRow({
    super.key,
    required this.title,
    required this.artist,
    required this.trackId,
    this.coverUrl,
    this.rank,
    this.trailing,
    this.onTap,
  });
  final String title;
  final String artist;
  final String trackId;
  final String? coverUrl;
  final int? rank;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AMRow(
    rank: rank,
    minHeight: 64,
    leading: AMArtwork(
      seed: trackId,
      url: ZenImages.forTrack(trackId, coverUrl),
      width: 48,
    ),
    title: title,
    subtitle: artist,
    trailing:
        trailing ??
        const Icon(CupertinoIcons.ellipsis, size: 18, color: AM.textFaint),
    onTap: onTap,
  );
}

/// Songs: square artwork, title and artist beneath (one line each).
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.title,
    required this.artist,
    required this.trackId,
    this.coverUrl,
    this.rank,
    this.size = 150,
    this.onTap,
    this.onLongPress,
    this.glow = false,
    this.showText = true,
  });
  final String title;
  final String artist;
  final String trackId;
  final String? coverUrl;
  final int? rank;
  final double size;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool glow;
  final bool showText;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    onLongPress: onLongPress,
    semanticLabel: '$title by $artist',
    child: SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AMArtwork(
            seed: trackId,
            url: ZenImages.forTrack(trackId, coverUrl),
            shape: ArtworkShape.square,
            width: size,
            glow: glow,
          ),
          if (showText) ...[
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AMType.body.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 2),
            Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AMType.caption.copyWith(fontSize: 13),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Albums: plain square artwork card.
class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.title,
    required this.seed,
    this.coverUrl,
    this.size = 150,
    this.onTap,
    this.rank,
  });
  final String title;
  final String seed;
  final String? coverUrl;
  final double size;
  final VoidCallback? onTap;
  final int? rank;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    semanticLabel: title,
    child: SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AMArtwork(
            seed: seed,
            url: ZenImages.safeUrl(coverUrl),
            width: size,
            glow: true,
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AMType.body.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Videos: wide 16:9 with a glass play button.
class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.title,
    required this.trackId,
    this.coverUrl,
    this.width = 260,
    this.meta,
    this.onTap,
  });
  final String title;
  final String trackId;
  final String? coverUrl;
  final double width;
  final String? meta;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    semanticLabel: title,
    child: SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              AMArtwork(
                seed: trackId,
                url: ZenImages.forTrack(trackId, coverUrl),
                shape: ArtworkShape.wide,
                width: width,
                glow: true,
              ),
              ClipOval(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    width: 46,
                    height: 46,
                    color: const Color(0x66000000),
                    child: const Center(
                      child: AMIcon(ZenIcon.play, size: 20, color: AM.text),
                    ),
                  ),
                ),
              ),
              if (meta != null)
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: AMPill(label: meta!, color: AM.text, filled: true),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AMType.headline.copyWith(fontSize: 14),
          ),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Track, Artist & Songs Drill-Down Sheets
// ─────────────────────────────────────────────────────────────────────────────

PlaylistTrack trackOf(SongStat s) => PlaylistTrack(
  trackId: s.trackId,
  title: s.title,
  artist: s.artistRaw,
  album: s.albumTitle ?? '',
  coverUrl: s.coverUrl,
);

/// Artist detail: their songs you played, play-all and "make playlist".
Future<void> showArtistSheet(
  BuildContext context,
  ReplayController c,
  ArtistStat a, {
  int rank = 0,
}) => showAMSheet<void>(
  context,
  heightFraction: 0.92,
  builder: (_) => _ArtistSheet(c: c, a: a, rank: rank),
);

class _ArtistSheet extends StatelessWidget {
  const _ArtistSheet({required this.c, required this.a, required this.rank});
  final ReplayController c;
  final ArtistStat a;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final songs = [...a.tracks]
      ..sort((x, y) => y.listenedMs.compareTo(x.listenedMs));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          children: [
            ArtistOrb(
              name: a.artistName,
              imageUrl: a.imageUrl,
              size: 92,
              showName: false,
              champion: rank == 1,
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.artistName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AMType.title,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      AMPill(
                        label: formatDuration(a.listenedMs),
                        icon: ZenIcon.clock,
                      ),
                      const SizedBox(width: 8),
                      AMPill(label: '${a.qualifiedPlays}', icon: ZenIcon.play),
                    ],
                  ),
                ],
              ),
            ),
          ],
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
                  for (final s in songs) trackOf(s),
                ], title: a.artistName),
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
                  () => c.draftForArtist(a.artistName),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (songs.isNotEmpty)
          AMGroup(
            inset: 76,
            children: [
              for (final (i, s) in songs.take(10).toList().indexed)
                AMSongRow(
                  rank: i + 1,
                  title: s.title,
                  artist: s.artistRaw,
                  trackId: s.trackId,
                  coverUrl: s.coverUrl,
                  onTap: () => c.host.playTracks(
                    [for (final x in songs) trackOf(x)],
                    startIndex: i,
                    title: a.artistName,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Generic "these songs" sheet (composer, singer, movie, country...).
Future<void> showSongsSheet(
  BuildContext context,
  ReplayController c,
  String title,
  List<SongStat> songs, {
  String? subtitle,
}) => showAMSheet<void>(
  context,
  heightFraction: 0.74,
  builder: (_) => Column(
    children: [
      AMSheetHeader(title: title, subtitle: subtitle),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: AMButton(
          label: 'Play all',
          icon: ZenIcon.play,
          style: AMButtonStyle.gray,
          expand: true,
          onPressed: () => c.host.playTracks([
            for (final s in songs) trackOf(s),
          ], title: title),
        ),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            if (songs.isNotEmpty)
              AMGroup(
                inset: 76,
                children: [
                  for (final (i, s) in songs.indexed)
                    AMSongRow(
                      title: s.title,
                      artist: s.artistRaw,
                      trackId: s.trackId,
                      coverUrl: s.coverUrl,
                      trailing: Text(
                        '${s.qualifiedPlays}',
                        style: AMType.caption,
                      ),
                      onTap: () => c.host.playTracks(
                        [for (final x in songs) trackOf(x)],
                        startIndex: i,
                        title: title,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ],
  ),
);

// ─────────────────────────────────────────────────────────────────────────────
// Playlist Builder Sheet
// ─────────────────────────────────────────────────────────────────────────────

/// Opens the "make this a playlist" sheet. [loader] builds the draft (artist,
/// top songs or overall); the sheet shows skeletons while it loads.
Future<void> showPlaylistSheet(
  BuildContext context,
  ReplayController c,
  Future<PlaylistDraft> Function() loader,
) => showAMSheet<void>(
  context,
  heightFraction: 0.92,
  builder: (_) => _PlaylistSheet(c: c, loader: loader),
);

class _PlaylistSheet extends StatefulWidget {
  const _PlaylistSheet({required this.c, required this.loader});
  final ReplayController c;
  final Future<PlaylistDraft> Function() loader;
  @override
  State<_PlaylistSheet> createState() => _PlaylistSheetState();
}

class _PlaylistSheetState extends State<_PlaylistSheet> {
  PlaylistDraft? _draft;
  List<PlaylistTrack> _tracks = [];
  final TextEditingController _name = TextEditingController();
  ZenButtonPhase _phase = ZenButtonPhase.idle;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget
        .loader()
        .then((d) {
          if (!mounted) return;
          setState(() {
            _draft = d;
            _tracks = [...d.tracks];
            _name.text = d.name;
          });
        })
        .catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final d = _draft;
    if (d == null || _tracks.isEmpty || _phase != ZenButtonPhase.idle) return;
    setState(() => _phase = ZenButtonPhase.loading);
    try {
      await widget.c.createPlaylist(
        d.copyWith(name: _name.text, tracks: _tracks),
      );
      if (!mounted) return;
      ZenHaptics.success();
      setState(() => _phase = ZenButtonPhase.done);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) AMSheet.close(context);
    } catch (_) {
      if (!mounted) return;
      ZenHaptics.error();
      setState(() => _phase = ZenButtonPhase.idle);
      AMToast.show(
        context,
        'Could not create playlist',
        icon: ZenIcon.close,
        color: AM.accent,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _draft;
    if (_failed) {
      return const Center(
        child: Text('Something went wrong', style: AMType.body),
      );
    }
    if (d == null) return const _Skeleton();
    if (_tracks.isEmpty) {
      return Column(
        children: [
          const AMSheetHeader(title: 'Playlist'),
          const Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('No songs to add yet', style: AMType.body),
              ),
            ),
          ),
        ],
      );
    }
    final mins = _tracks.fold<int>(0, (a, t) => a + t.durationSec) ~/ 60;
    return Column(
      children: [
        const AMSheetHeader(title: 'New playlist'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            children: [
              Center(child: _Fan(tracks: _tracks)),
              const SizedBox(height: 14),
              AMTextField(label: 'Name', controller: _name, maxLength: 60),
              const SizedBox(height: 6),
              Text(
                '${_tracks.length} songs · $mins min',
                style: AMType.caption,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            children: [
              AMGroup(
                inset: 76,
                children: [
                  for (final (i, t) in _tracks.indexed)
                    _Row(
                      key: ValueKey(t.trackId),
                      index: i,
                      track: t,
                      onRemove: () {
                        ZenHaptics.tick();
                        setState(() => _tracks.removeAt(i));
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: AMButton(
                  label: 'Play',
                  icon: ZenIcon.play,
                  style: AMButtonStyle.gray,
                  expand: true,
                  onPressed: () =>
                      widget.c.host.playTracks(_tracks, title: _name.text),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AMButton(
                  label: 'Create',
                  style: AMButtonStyle.rose,
                  expand: true,
                  phase: _phase,
                  onPressed: _create,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Small glass play button (avoids importing the page scaffold into the sheet).
class ZenCircleButtonLite extends StatelessWidget {
  const ZenCircleButtonLite({
    super.key,
    required this.icon,
    required this.onTap,
  });
  final ZenIcon icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    semanticLabel: 'Play',
    pressedScale: 0.92,
    child: Container(
      width: 52,
      height: 52,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: AM.rose),
      child: Center(child: AMIcon(icon, size: 22, color: AM.text)),
    ),
  );
}

class _Fan extends StatelessWidget {
  const _Fan({required this.tracks});
  final List<PlaylistTrack> tracks;
  @override
  Widget build(BuildContext context) {
    final n = math.min(3, tracks.length);
    return SizedBox(
      width: 104,
      height: 104,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = n - 1; i >= 0; i--)
            Transform.translate(
              offset: Offset((i - (n - 1) / 2) * 12.0, 0),
              child: Transform.rotate(
                angle: (i - (n - 1) / 2) * 0.16,
                child: AMArtwork(
                  seed: tracks[i].trackId,
                  url: ZenImages.forTrack(
                    tracks[i].trackId,
                    tracks[i].coverUrl,
                  ),
                  width: 78,
                  glow: i == 0,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.index,
    required this.track,
    required this.onRemove,
  });
  final int index;
  final PlaylistTrack track;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
    child: Row(
      children: [
        SizedBox(
          width: 28,
          child: Text(
            '${index + 1}',
            style: AMType.numberSmall.copyWith(color: AM.textDim),
          ),
        ),
        AMArtwork(
          seed: track.trackId,
          url: ZenImages.forTrack(track.trackId, track.coverUrl),
          width: 48,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AMType.headline.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 2),
              Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AMType.caption.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        AMPressable(
          semanticLabel: 'Remove ${track.title}',
          onTap: onRemove,
          child: const Padding(
            padding: EdgeInsets.all(10),
            child: Icon(
              CupertinoIcons.minus_circle_fill,
              size: 22,
              color: AM.rose,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            AMSkeleton(width: 96, height: 96, radius: 18),
            SizedBox(width: 16),
            Expanded(child: AMSkeleton(height: 60, radius: 16)),
          ],
        ),
        const SizedBox(height: 22),
        for (var i = 0; i < 6; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: AMSkeleton(height: 46, radius: 12),
          ),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Listener Personality Card & Sheet
// ─────────────────────────────────────────────────────────────────────────────

/// Opens the 4-factor breakdown sheet explaining the user's Listener Personality.
Future<void> showPersonalitySheet(BuildContext context, ReplayController c) =>
    showAMSheet<void>(
      context,
      heightFraction: 0.72,
      builder: (_) => _PersonalitySheet(c: c),
    );

/// Interactive Zen card displaying the user's archetype, tagline, and share action.
class ZenPersonalityCard extends StatelessWidget {
  const ZenPersonalityCard({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final a = c.aggregate;
    if (a == null) return const SizedBox.shrink();
    final p = ListenerPersonality.compute(a);
    return AMPressable(
      onTap: () => showPersonalitySheet(context, c),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AMRadius.l),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF281620), AM.surface],
          ),
          border: Border.all(
            color: AM.accent.withValues(alpha: 0.35),
            width: 0.9,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AM.accent.withValues(alpha: 0.16),
                    border: Border.all(
                      color: AM.accent.withValues(alpha: 0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Center(
                    child: AMIcon(p.icon, size: 18, color: AM.accentSoft),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Listening persona', style: AMType.caption),
                ),
                AMPill(label: p.badge, color: AM.rose, filled: true),
                const SizedBox(width: 8),
                AMCircleButton(
                  icon: ZenIcon.share,
                  size: 32,
                  semanticLabel: 'Share personality',
                  onTap: () {
                    ZenHaptics.tap();
                    c.host.shareText(
                      'My Zenify Replay persona is "${p.name}": ${p.reason}',
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(p.name, style: AMType.title.copyWith(fontSize: 24)),
            const SizedBox(height: 6),
            Text(p.reason, style: AMType.body),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  'Tap to inspect breakdown',
                  style: AMType.caption.copyWith(color: AM.rose),
                ),
                const SizedBox(width: 4),
                const AMIcon(ZenIcon.chevronRight, size: 12, color: AM.rose),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonalitySheet extends StatelessWidget {
  const _PersonalitySheet({required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    final ReplayAggregate? a = c.aggregate;
    if (a == null) return const SizedBox.shrink();
    final p = ListenerPersonality.compute(a);
    final factors = ListenerPersonality.factors(a);

    return Column(
      children: [
        AMSheetHeader(title: p.name, subtitle: p.reason),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 16, bottom: 8),
                child: Text('How it is built', style: AMType.caption),
              ),
              AMGroup(
                inset: 60,
                children: [
                  for (var i = 0; i < factors.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          AMIconSquare(factors[i].icon, AM.rose, size: 32),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        factors[i].title,
                                        style: AMType.body,
                                      ),
                                    ),
                                    Text(
                                      factors[i].value,
                                      style: AMType.body.copyWith(
                                        color: AM.textDim,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  factors[i].detail,
                                  style: AMType.caption.copyWith(
                                    color: AM.textDim,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Achievement Milestone & Title Sheets
// ─────────────────────────────────────────────────────────────────────────────

String _fmt(double v) => v >= 100 || v == v.roundToDouble()
    ? ZenCountUp.grouped(v)
    : v.toStringAsFixed(1);

String _date(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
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
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// Milestone detail: big animated badge, progress, pin to profile, share.
Future<void> showMilestoneSheet(
  BuildContext context,
  ReplayController c,
  MilestoneStatus s,
) => showAMSheet<void>(
  context,
  heightFraction: 0.78,
  builder: (_) => _MilestoneSheet(c: c, s: s),
);

// FROZEN
class _MilestoneSheet extends StatelessWidget {
  const _MilestoneSheet({required this.c, required this.s});
  final ReplayController c;
  final MilestoneStatus s;

  @override
  Widget build(BuildContext context) {
    final m = s.def;
    final hiddenLocked = m.hidden && !s.unlocked;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final pinned = c.ledger.showcase.contains(m.id);
        final when = c.ledger.unlockedAtMs[mKey(m.id)];
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          children: [
            Center(
              child: ZenBadge.milestone(m, size: 220, locked: !s.unlocked),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                hiddenLocked ? 'Secret milestone' : m.name,
                textAlign: TextAlign.center,
                style: AMType.display.copyWith(fontSize: 30),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AMPill(
                  label: m.rarity.label,
                  color: m.rarity.color,
                  filled: true,
                ),
                const SizedBox(width: 8),
                AMPill(label: m.tier.label, color: AM.textDim),
                const SizedBox(width: 8),
                AMPill(label: m.category.label, color: AM.textDim),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              hiddenLocked ? 'Keep listening to find out' : m.desc,
              textAlign: TextAlign.center,
              style: AMType.body,
            ),
            const SizedBox(height: 22),
            if (!s.unlocked && !hiddenLocked)
              Center(
                child: AMRing(
                  progress: s.progress,
                  size: 92,
                  stroke: 7,
                  color: m.rarity.color,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_fmt(s.value), style: AMType.numberSmall),
                      Text(
                        '/ ${_fmt(m.threshold)}',
                        style: AMType.caption.copyWith(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            if (s.unlocked && when != null)
              Center(
                child: Text('Unlocked ${_date(when)}', style: AMType.caption),
              ),
            const SizedBox(height: 22),
            if (s.unlocked)
              Row(
                children: [
                  Expanded(
                    child: AMButton(
                      label: pinned ? 'Pinned' : 'Pin to profile',
                      icon: ZenIcon.star,
                      style: pinned ? AMButtonStyle.rose : AMButtonStyle.gray,
                      expand: true,
                      onPressed: () async {
                        final ok = await c.togglePin(m.id);
                        if (!ok && context.mounted) {
                          AMToast.show(
                            context,
                            'Up to 3 pinned',
                            icon: ZenIcon.info,
                            color: AM.warning,
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  AMButton(
                    icon: ZenIcon.share,
                    style: AMButtonStyle.gray,
                    onPressed: () => c.host.shareText(
                      'I unlocked "${m.name}" (${m.tier.label}) on Zenify',
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// Title detail: nameplate, requirement, equip.
Future<void> showTitleSheet(
  BuildContext context,
  ReplayController c,
  TitleStatus t,
) => showAMSheet<void>(
  context,
  heightFraction: 0.5,
  builder: (_) => _TitleSheet(c: c, t: t),
);

// FROZEN
class _TitleSheet extends StatelessWidget {
  const _TitleSheet({required this.c, required this.t});
  final ReplayController c;
  final TitleStatus t;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final equipped = c.ledger.equippedTitleId == t.def.id;
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        children: [
          ZenTitlePlate.title(t.def, locked: !t.earned),
          const SizedBox(height: 20),
          Text(t.def.desc, textAlign: TextAlign.center, style: AMType.body),
          const SizedBox(height: 12),
          Center(
            child: AMPill(
              label: '${t.def.rarity.label} · ${t.def.category.label}',
              color: t.def.rarity.color,
              filled: true,
            ),
          ),
          const SizedBox(height: 22),
          if (!t.earned)
            Center(
              child: AMRing(
                progress: t.progress,
                size: 80,
                stroke: 6,
                color: t.def.rarity.color,
                child: Text(
                  '${(t.progress * 100).round()}%',
                  style: AMType.numberSmall.copyWith(fontSize: 16),
                ),
              ),
            )
          else
            AMButton(
              label: equipped ? 'Equipped' : 'Equip title',
              icon: equipped ? ZenIcon.check : ZenIcon.crown,
              style: equipped ? AMButtonStyle.gray : AMButtonStyle.rose,
              expand: true,
              onPressed: () async {
                ZenHaptics.settle();
                await c.equipTitle(equipped ? null : t.def.id);
              },
            ),
        ],
      );
    },
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Privacy & Archive Sheets
// ─────────────────────────────────────────────────────────────────────────────

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Archive: jump to any past month. The journal holds all history, so a month
/// is simply recomputed in the background (no snapshot files to maintain).
Future<void> showArchiveSheet(BuildContext context, ReplayController c) =>
    showAMSheet<void>(
      context,
      heightFraction: 0.7,
      builder: (_) => _Archive(c: c),
    );

class _Archive extends StatelessWidget {
  const _Archive({required this.c});
  final ReplayController c;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final first = c.lifetime?.firstPlayUtc?.toLocal();
    final months = <DateTime>[];
    for (var i = 0; i < 24; i++) {
      final m = DateTime.utc(now.year, now.month - i, 1);
      if (first != null &&
          DateTime.utc(
            m.year,
            m.month + 1,
            1,
          ).isBefore(DateTime.utc(first.year, first.month, 1))) {
        break;
      }
      months.add(m);
    }
    return Column(
      children: [
        const AMSheetHeader(title: 'Archive'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              AMGroup(
                children: [
                  for (final (i, m) in months.indexed)
                    AMRow(
                      title: '${_months[m.month - 1]} ${m.year}',
                      trailing:
                          (c.anchorWall != null &&
                              c.anchorWall!.year == m.year &&
                              c.anchorWall!.month == m.month)
                          ? const AMIcon(
                              ZenIcon.check,
                              size: 17,
                              color: AM.rose,
                            )
                          : (i == 0
                                ? Text('Now', style: AMType.caption)
                                : null),
                      onTap: () {
                        AMSheet.close(context);
                        c.setArchiveMonth(i == 0 ? null : m);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Private listening: hide songs from Replay, or keep a stretch of time off the record.
Future<void> showPrivacySheet(BuildContext context, ReplayController c) =>
    showAMSheet<void>(
      context,
      heightFraction: 0.82,
      builder: (_) => _Privacy(c: c),
    );

class _Privacy extends StatefulWidget {
  const _Privacy({required this.c});
  final ReplayController c;
  @override
  State<_Privacy> createState() => _PrivacyState();
}

class _PrivacyState extends State<_Privacy> {
  Future<void> _apply(Future<void> Function() f) async {
    await f();
    ZenHaptics.settle();
    if (mounted) setState(() {});
    widget.c.reload();
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.c.host.exclusionsController;
    final songs = widget.c.aggregate?.topSongs.take(20).toList() ?? const [];
    final playlists = widget.c.userPlaylists;
    final nowUtc = DateTime.now().toUtc();
    return Column(
      children: [
        const AMSheetHeader(
          title: 'Private listening',
          subtitle: 'Hidden from Replay, trophies and stats',
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 16, bottom: 8),
                child: Text('Off the record', style: AMType.caption),
              ),
              AMGroup(
                children: [
                  AMRow(
                    title: 'Last hour',
                    chevron: true,
                    onTap: () => _apply(
                      () => x.addPrivateSessionRange(
                        nowUtc.subtract(const Duration(hours: 1)),
                        nowUtc,
                      ),
                    ),
                  ),
                  AMRow(
                    title: 'Last 24 h',
                    chevron: true,
                    onTap: () => _apply(
                      () => x.addPrivateSessionRange(
                        nowUtc.subtract(const Duration(hours: 24)),
                        nowUtc,
                      ),
                    ),
                  ),
                  AMRow(
                    title: 'Last 7 days',
                    chevron: true,
                    onTap: () => _apply(
                      () => x.addPrivateSessionRange(
                        nowUtc.subtract(const Duration(days: 7)),
                        nowUtc,
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 8),
                child: Text(
                  '${x.sessionRanges.length} private ranges · ${x.trackIds.length} hidden songs · ${x.playlistIds.length} hidden playlists',
                  style: AMType.caption.copyWith(fontSize: 13),
                ),
              ),
              if (playlists.isNotEmpty) ...[
                const SizedBox(height: 24),
                const Padding(
                  padding: EdgeInsets.only(left: 16, bottom: 8),
                  child: Text('Hide a playlist', style: AMType.caption),
                ),
                AMGroup(
                  inset: 57,
                  children: [
                    for (final pl in playlists)
                      AMRow(
                        leading: const AMIconSquare(ZenIcon.playlist, AM.rose),
                        title: pl.name,
                        subtitle: '${pl.trackCount} songs',
                        trailing: AMSwitch(
                          value: x.playlistIds.contains(pl.id),
                          onChanged: (on) => _apply(
                            () => on
                                ? x.excludePlaylist(pl.id)
                                : x.unexcludePlaylist(pl.id),
                          ),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, top: 8),
                  child: Text(
                    'Plays inside hidden playlists stay out of your totals.',
                    style: AMType.caption.copyWith(fontSize: 13),
                  ),
                ),
              ],
              if (x.trackIds.isNotEmpty) ...[
                const SizedBox(height: 24),
                const Padding(
                  padding: EdgeInsets.only(left: 16, bottom: 8),
                  child: Text('Hidden songs', style: AMType.caption),
                ),
                AMGroup(
                  inset: 76,
                  children: [
                    for (final trackId in x.trackIds)
                      Builder(
                        builder: (context) {
                          final match = songs
                              .where((e) => e.trackId == trackId)
                              .firstOrNull;
                          return Dismissible(
                            key: ValueKey('hidden-$trackId'),
                            direction: DismissDirection.endToStart,
                            onDismissed: (_) =>
                                _apply(() => x.unexcludeTrack(trackId)),
                            background: Container(
                              color: const Color(0xFFFF3B30),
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
                                seed: trackId,
                                url: match == null
                                    ? null
                                    : ZenImages.forTrack(
                                        trackId,
                                        match.coverUrl,
                                      ),
                                width: 48,
                              ),
                              title: match?.title ?? trackId,
                              subtitle: match?.artistRaw,
                            ),
                          );
                        },
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, top: 8),
                  child: Text(
                    'Swipe left on a song to include it in Replay again.',
                    style: AMType.caption.copyWith(fontSize: 13),
                  ),
                ),
              ],
              if (songs.isNotEmpty) ...[
                const SizedBox(height: 24),
                const Padding(
                  padding: EdgeInsets.only(left: 16, bottom: 8),
                  child: Text('Hide a song', style: AMType.caption),
                ),
                AMGroup(
                  inset: 76,
                  children: [
                    for (final s in songs)
                      AMRow(
                        minHeight: 64,
                        leading: AMArtwork(
                          seed: s.trackId,
                          url: ZenImages.forTrack(s.trackId, s.coverUrl),
                          width: 48,
                        ),
                        title: s.title,
                        subtitle: s.artistRaw,
                        trailing: AMSwitch(
                          value: x.trackIds.contains(s.trackId),
                          onChanged: (on) => _apply(
                            () => on
                                ? x.excludeTrack(s.trackId)
                                : x.unexcludeTrack(s.trackId),
                          ),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, top: 8),
                  child: Text(
                    'Toggled songs are hidden from charts and totals.',
                    style: AMType.caption.copyWith(fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              AMButton(
                label: 'Reset all',
                icon: ZenIcon.close,
                style: AMButtonStyle.gray,
                expand: true,
                onPressed: () => _apply(x.clearAll),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Replay Story Slides Page
// ─────────────────────────────────────────────────────────────────────────────

/// Full-screen story: one controller drives every slide and the progress bar,
/// hold to pause, tap edges to move, swipe down to close.
class StoryPage extends StatefulWidget {
  const StoryPage({super.key, required this.c});
  final ReplayController c;
  @override
  State<StoryPage> createState() => _StoryPageState();
}

class _StoryPageState extends State<StoryPage>
    with SingleTickerProviderStateMixin {
  static const _slideMs = 5200;
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _slideMs),
  );
  late final List<_Slide> _slides = _build();
  int _i = 0;
  bool _shared = false;

  List<_Slide> _build() {
    final c = widget.c;
    final a = c.aggregate!;
    final out = <_Slide>[];
    out.add(_Slide('intro', a.period.label, (_) => _Intro(a: a)));
    if (a.topArtists.isNotEmpty) {
      out.add(
        _Slide(
          a.topArtists.first.artistName,
          'Top artist',
          (_) => _TopArtist(s: a.topArtists.first),
        ),
      );
    }
    if (a.topSongs.isNotEmpty) {
      out.add(
        _Slide(
          a.topSongs.first.trackId,
          'Top song',
          (_) => _TopSong(s: a.topSongs.first),
        ),
      );
    }
    if (a.daypart.hourlyMs.length == 24 && a.totalListenedMs > 0) {
      out.add(
        _Slide(
          'peak-${a.daypart.peakHour}',
          'Peak hour',
          (_) => _Peak(d: a.daypart),
        ),
      );
    }
    if (a.languages.isNotEmpty) {
      out.add(
        _Slide(
          a.languages.first.language,
          'Top language',
          (_) => _Language(l: a.languages.first),
        ),
      );
    }
    final snap = c.snapshot;
    if (snap != null) {
      final eq = c.ledger.equippedTitleId;
      final title =
          (eq != null ? kTitleById[eq] : null) ??
          AchievementEngine.suggestTitle(snap);
      if (title != null) {
        out.add(_Slide(title.id, 'Your title', (_) => _TitleSlide(t: title)));
      }
    }
    final persona = ListenerPersonality.compute(a);
    out.add(
      _Slide(persona.id, 'Persona', (_) => _PersonalitySlide(p: persona)),
    );
    out.add(
      _Slide(
        'outro',
        'Share',
        (_) => _Outro(
          onShare: _share,
          onPlayMix: a.topSongs.isEmpty ? null : _playMix,
        ),
      ),
    );
    return out;
  }

  @override
  void initState() {
    super.initState();
    _t.addStatusListener((s) {
      if (s == AnimationStatus.completed) _go(_i + 1);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ZenMotion.reduce(context)) _t.forward();
    });
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  void _go(int n) {
    if (n < 0) {
      _t.forward(from: 0);
      return;
    }
    if (n >= _slides.length) {
      _t.stop();
      _t.value = 1;
      return;
    }
    ZenHaptics.tick();
    setState(() => _i = n);
    _t.forward(from: 0);
  }

  Future<void> _share() async {
    final a = widget.c.aggregate!;
    final mins = (a.totalListenedMs / 60000).round();
    final top = a.topArtists.isEmpty
        ? ''
        : ' · #1 ${a.topArtists.first.artistName}';
    await widget.c.host.shareText(
      'My ${a.period.label} on Zenify: $mins min$top',
    );
    if (!_shared) {
      _shared = true;
      await widget.c.bump(storiesShared: 1);
    }
  }

  Future<void> _playMix() async {
    try {
      final draft = await widget.c.draftOverall();
      if (draft.tracks.isNotEmpty) {
        await widget.c.host.playTracks(draft.tracks, title: draft.name);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final s = _slides[_i];
    final pal = AM.palette(s.seed);
    final top = MediaQuery.paddingOf(context).top;
    return ZenMaterial(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final w = MediaQuery.sizeOf(context).width;
          _go(d.localPosition.dx < w * 0.3 ? _i - 1 : _i + 1);
        },
        onLongPressStart: (_) => _t.stop(),
        onLongPressEnd: (_) => _t.forward(),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 500) Navigator.of(context).maybePop();
        },
        child: Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 700),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [pal.first, pal.last, AM.ink],
                  stops: const [0, 0.55, 1],
                ),
              ),
            ),
            Positioned.fill(
              child: SafeArea(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  switchInCurve: const Cubic(0.2, 0.9, 0.25, 1.0),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.04, 0),
                        end: Offset.zero,
                      ).animate(a),
                      child: c,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_i),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 56),
                      child: s.build(context),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: top + 12,
              left: 16,
              right: 16,
              child: Row(
                children: [
                  Expanded(
                    child: CustomPaint(
                      size: const Size(double.infinity, 3),
                      painter: _ProgressPainter(_t, _i, _slides.length),
                    ),
                  ),
                  const SizedBox(width: 14),
                  AMCircleButton(
                    icon: ZenIcon.close,
                    size: 30,
                    onTap: () => Navigator.of(context).maybePop(),
                    semanticLabel: 'Close',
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

class _Slide {
  _Slide(this.seed, this.label, this.build);
  final String seed;
  final String label;
  final WidgetBuilder build;
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter(this.t, this.index, this.count) : super(repaint: t);
  final Animation<double> t;
  final int index;
  final int count;
  @override
  void paint(Canvas canvas, Size size) {
    const gap = 4.0;
    final w = (size.width - gap * (count - 1)) / count;
    for (var i = 0; i < count; i++) {
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (w + gap), 0, w, size.height),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(r, Paint()..color = const Color(0x40FFFFFF));
      final f = i < index ? 1.0 : (i == index ? t.value : 0.0);
      if (f > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(i * (w + gap), 0, w * f, size.height),
            const Radius.circular(1.5),
          ),
          Paint()..color = const Color(0xFFFFFFFF),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter o) =>
      o.index != index || o.count != count;
}

class _Center extends StatelessWidget {
  const _Center({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}

class _Intro extends StatelessWidget {
  const _Intro({required this.a});
  final ReplayAggregate a;
  @override
  Widget build(BuildContext context) {
    final mins = (a.totalListenedMs / 60000).round();
    return _Center(
      children: [
        Text(
          a.period.label,
          style: AMType.caption.copyWith(color: AM.roseHi, fontSize: 15),
        ),
        const SizedBox(height: 18),
        ZenCountUp(
          value: mins,
          style: AMType.number.copyWith(fontSize: 72),
          duration: const Duration(milliseconds: 1800),
        ),
        const SizedBox(height: 6),
        Text('minutes', style: AMType.title.copyWith(color: AM.textDim)),
      ],
    );
  }
}

class _TopArtist extends StatelessWidget {
  const _TopArtist({required this.s});
  final ArtistStat s;
  @override
  Widget build(BuildContext context) => _Center(
    children: [
      ArtistOrb(
        name: s.artistName,
        imageUrl: s.imageUrl,
        size: 210,
        showName: false,
      ),
      const SizedBox(height: 28),
      Text(
        s.artistName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AMType.display.copyWith(fontSize: 36),
      ),
      const SizedBox(height: 10),
      ZenCountUp(
        value: (s.listenedMs / 60000).round(),
        suffix: ' min',
        style: AMType.title.copyWith(color: AM.roseHi),
      ),
    ],
  );
}

class _TopSong extends StatelessWidget {
  const _TopSong({required this.s});
  final SongStat s;
  @override
  Widget build(BuildContext context) => _Center(
    children: [
      SongTile(
        title: s.title,
        artist: s.artistRaw,
        trackId: s.trackId,
        coverUrl: s.coverUrl,
        size: 250,
        glow: true,
        showText: false,
      ),
      const SizedBox(height: 28),
      Text(
        s.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AMType.display.copyWith(fontSize: 32),
      ),
      const SizedBox(height: 6),
      Text(
        s.artistRaw,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AMType.body,
      ),
      const SizedBox(height: 14),
      ZenCountUp(
        value: s.qualifiedPlays,
        suffix: ' plays',
        style: AMType.title.copyWith(color: AM.roseHi),
      ),
    ],
  );
}

class _Peak extends StatelessWidget {
  const _Peak({required this.d});
  final DaypartStat d;
  @override
  Widget build(BuildContext context) {
    final h = d.peakHour;
    final ap = h >= 12 ? 'PM' : 'AM';
    final hh = h % 12 == 0 ? 12 : h % 12;
    final day = h >= 6 && h < 18;
    final maxV = d.hourlyMs.fold<int>(1, math.max);
    return _Center(
      children: [
        AMIcon(
          day ? ZenIcon.sun : ZenIcon.moon,
          size: 64,
          color: AM.roseHi,
          stroke: 1.6,
        ),
        const SizedBox(height: 22),
        Text('$hh $ap', style: AMType.number.copyWith(fontSize: 72)),
        const SizedBox(height: 26),
        SizedBox(
          height: 70,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 24; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: d.hourlyMs[i] / maxV),
                      duration: Duration(milliseconds: 600 + i * 30),
                      curve: Curves.easeOutBack,
                      builder: (_, v, _) => Container(
                        height: 4 + 64 * v.clamp(0.0, 1.1),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: i == h ? AM.roseHi : const Color(0x55FFFFFF),
                        ),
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

class _Language extends StatelessWidget {
  const _Language({required this.l});
  final LanguageStat l;
  @override
  Widget build(BuildContext context) => _Center(
    children: [
      Text(l.language, style: AMType.display.copyWith(fontSize: 56)),
      const SizedBox(height: 14),
      ZenCountUp(
        value: l.percentage.round(),
        suffix: '%',
        style: AMType.number.copyWith(fontSize: 72, color: AM.roseHi),
      ),
    ],
  );
}

class _TitleSlide extends StatelessWidget {
  const _TitleSlide({required this.t});
  final TitleDef t;
  @override
  Widget build(BuildContext context) => _Center(
    children: [
      Text(
        'Your title',
        style: AMType.caption.copyWith(color: AM.roseHi, fontSize: 15),
      ),
      const SizedBox(height: 22),
      ZenTitlePlate.title(t),
      const SizedBox(height: 22),
      Text(t.desc, style: AMType.body),
    ],
  );
}

class _PersonalitySlide extends StatelessWidget {
  const _PersonalitySlide({required this.p});
  final ListenerPersonality p;
  @override
  Widget build(BuildContext context) => _Center(
    children: [
      AMIcon(p.icon, size: 58, color: AM.roseHi),
      const SizedBox(height: 18),
      Text(
        'Your archetype',
        style: AMType.caption.copyWith(color: AM.roseHi, fontSize: 15),
      ),
      const SizedBox(height: 12),
      Text(p.name, style: AMType.display.copyWith(fontSize: 38)),
      const SizedBox(height: 14),
      Text(p.reason, style: AMType.body),
    ],
  );
}

class _Outro extends StatelessWidget {
  const _Outro({required this.onShare, this.onPlayMix});
  final Future<void> Function() onShare;
  final Future<void> Function()? onPlayMix;
  @override
  Widget build(BuildContext context) => _Center(
    children: [
      const AMIcon(ZenIcon.sparkle, size: 56, color: AM.roseHi),
      const SizedBox(height: 24),
      Text('That was you', style: AMType.display.copyWith(fontSize: 38)),
      const SizedBox(height: 28),
      AMButton(
        label: 'Share',
        icon: ZenIcon.share,
        style: AMButtonStyle.white,
        expand: true,
        onPressed: () => onShare(),
      ),
      if (onPlayMix != null) ...[
        const SizedBox(height: 12),
        AMButton(
          label: 'Play Replay Mix',
          icon: ZenIcon.play,
          style: AMButtonStyle.gray,
          expand: true,
          onPressed: () => onPlayMix!(),
        ),
      ],
    ],
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Interactive Play Hub: Quiz, Match & Gift Pages
// ─────────────────────────────────────────────────────────────────────────────

class PlayHubPage extends StatelessWidget {
  const PlayHubPage({super.key, required this.c});
  final ReplayController c;

  @override
  Widget build(BuildContext context) {
    void go(Widget page) => Navigator.of(
      context,
    ).push(CupertinoPageRoute<void>(builder: (_) => page));
    final k = c.counters;
    return ZenPage(
      title: 'Play',
      eyebrow: 'Interactive',
      backLabel: 'Replay',
      seed: 'play',
      slivers: [
        zenBox(
          AMGroup(
            inset: 60,
            children: [
              AMRow(
                minHeight: 64,
                leading: const AMIconSquare(
                  ZenIcon.sparkle,
                  Color(0xFFFA243C),
                  size: 36,
                ),
                title: 'Quiz',
                subtitle: 'Guess your own top music',
                value: '${k.quizPlayed}',
                chevron: true,
                onTap: () => go(QuizPage(c: c)),
              ),
              AMRow(
                minHeight: 64,
                leading: const AMIconSquare(
                  ZenIcon.users,
                  Color(0xFF5E5CE6),
                  size: 36,
                ),
                title: 'Match',
                subtitle: 'Compare taste with a friend',
                value: '${k.matchesPlayed}',
                chevron: true,
                onTap: () => go(MatchPage(c: c)),
              ),
              AMRow(
                minHeight: 64,
                leading: const AMIconSquare(
                  ZenIcon.gift,
                  Color(0xFFFF9F0A),
                  size: 36,
                ),
                title: 'Gift',
                subtitle: 'Send a song to someone',
                value: '${k.giftsSent}',
                chevron: true,
                onTap: () => go(GiftPage(c: c)),
              ),
            ],
          ),
          top: 8,
        ),
      ],
    );
  }
}

class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.c});
  final ReplayController c;
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> with TickerProviderStateMixin {
  static const _seconds = 12;
  late QuizSession _s;
  late final AnimationController _timer = AnimationController(
    vsync: this,
    duration: const Duration(seconds: _seconds),
  );
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  late final AMSpring _pop = AMSpring(
    vsync: this,
    initial: 1,
    spring: AMSprings.bouncy,
  );
  Timer? _next;
  int? _picked;
  bool _revealed = false;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _newRound(startNow: false);
    _timer.addStatusListener((st) {
      if (st == AnimationStatus.completed && !_revealed) _answer(null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _s.questions.isNotEmpty && !_revealed && !_s.done) {
        _startTimer();
      }
    });
  }

  void _newRound({bool startNow = true}) {
    _s = QuizSession(
      QuizEngine.build(
        widget.c.aggregate!,
        seed: DateTime.now().microsecondsSinceEpoch & 0xffffff,
      ),
    );
    _picked = null;
    _revealed = false;
    _reported = false;
    if (startNow && _s.questions.isNotEmpty) _startTimer();
  }

  void _startTimer() {
    _timer
      ..stop()
      ..value = 0;
    if (!ZenMotion.reduce(context)) _timer.forward();
  }

  @override
  void dispose() {
    _next?.cancel();
    _timer.dispose();
    _shake.dispose();
    _pop.dispose();
    super.dispose();
  }

  void _answer(int? choice) {
    if (_revealed || _s.done) return;
    _timer.stop();
    final ok = _s.answer(choice);
    setState(() {
      _picked = choice;
      _revealed = true;
    });
    if (ok) {
      ZenHaptics.success();
      _pop.value = 0.9;
      _pop.animateTo(1);
    } else {
      ZenHaptics.error();
      _shake.forward(from: 0);
    }
    _next = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() {
        _picked = null;
        _revealed = false;
      });
      if (!_s.done) {
        _startTimer();
      } else {
        _finish();
      }
    });
  }

  Future<void> _finish() async {
    if (_reported) return;
    _reported = true;
    await widget.c.bump(quizPlayed: 1, quizPerfect: _s.perfect ? 1 : 0);
    if (!mounted) return;
    await celebrateUnlocks(
      context,
      widget.c.pendingUnlocks,
      widget.c.celebrated,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_s.questions.isEmpty) {
      return const ZenPage(
        title: 'Quiz',
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: Text(
                  'Listen a little more to unlock your quiz',
                  textAlign: TextAlign.center,
                  style: AMType.body,
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (_s.done) {
      return _Results(
        s: _s,
        onAgain: () => setState(_newRound),
        onDone: () => Navigator.of(context).maybePop(),
      );
    }

    final q = _s.current;
    final top = MediaQuery.paddingOf(context).top;
    final art = q.hasArtwork;
    return ZenMaterial(
      child: ColoredBox(
        color: AM.ink,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            top + 12,
            16,
            MediaQuery.paddingOf(context).bottom + 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AMCircleButton(
                    icon: ZenIcon.close,
                    size: 30,
                    onTap: () => Navigator.of(context).maybePop(),
                    semanticLabel: 'Close',
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _Segments(
                      total: _s.questions.length,
                      done: _s.index,
                      current: _timer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  AnimatedBuilder(
                    animation: _timer,
                    builder: (_, _) => AMRing(
                      progress: 1 - _timer.value,
                      size: 36,
                      stroke: 3.5,
                      color: _timer.value > 0.7 ? AM.accent : AM.rose,
                      child: Text(
                        '${(_seconds * (1 - _timer.value)).ceil()}',
                        style: AMType.caption.copyWith(
                          fontSize: 12,
                          color: AM.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              AMEntrance(
                key: ValueKey('p${_s.index}'),
                child: Text(q.prompt, style: AMType.display),
              ),
              const SizedBox(height: 22),
              Expanded(
                child: SingleChildScrollView(
                  child: AMGroup(
                    inset: art ? 76 : 16,
                    children: [
                      for (var i = 0; i < q.options.length; i++)
                        _option(q, i, art: art),
                    ],
                  ),
                ),
              ),
              AnimatedOpacity(
                duration: AMDurations.base,
                opacity: _revealed ? 1 : 0,
                child: Center(
                  child: Text(
                    _revealed ? q.reveal : ' ',
                    style: AMType.headline.copyWith(color: AM.roseHi),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(QuizQuestion q, int i, {required bool art}) {
    final o = q.options[i];
    final correct = _revealed && i == q.correctIndex;
    final wrong = _revealed && _picked == i && i != q.correctIndex;
    final picked = _picked == i && !_revealed;
    final shape = q.kind == QuizKind.topArtist
        ? ArtworkShape.circle
        : ArtworkShape.square;

    Widget row = AMRow(
      minHeight: art ? 64 : 56,
      title: o.label,
      titleColor: correct ? AM.success : (wrong ? AM.rose : null),
      leading: art
          ? AMArtwork(
              seed: o.seed ?? o.label,
              url: o.imageUrl,
              shape: shape,
              width: 48,
            )
          : null,
      trailing: correct
          ? const Icon(CupertinoIcons.checkmark, size: 17, color: AM.success)
          : (wrong
                ? const Icon(CupertinoIcons.xmark, size: 17, color: AM.rose)
                : (picked
                      ? const AMIcon(ZenIcon.check, size: 17, color: AM.rose)
                      : null)),
      onTap: _revealed ? null : () => _answer(i),
    );

    if (wrong) {
      row = AnimatedBuilder(
        animation: _shake,
        builder: (_, child) => Transform.translate(
          offset: Offset(
            math.sin(_shake.value * math.pi * 6) * (1 - _shake.value) * 12,
            0,
          ),
          child: child,
        ),
        child: row,
      );
    } else if (correct) {
      row = AnimatedBuilder(
        animation: _pop.animation,
        builder: (_, child) => Transform.scale(scale: _pop.value, child: child),
        child: row,
      );
    }
    return row;
  }
}

class _Segments extends StatelessWidget {
  const _Segments({
    required this.total,
    required this.done,
    required this.current,
  });
  final int total;
  final int done;
  final Animation<double> current;
  @override
  Widget build(BuildContext context) {
    final frac = total <= 0 ? 0.0 : ((done + 1) / total).clamp(0.04, 1.0);
    return Stack(
      children: [
        Container(
          height: 4,
          decoration: const ShapeDecoration(
            color: AM.surfaceHi,
            shape: StadiumBorder(),
          ),
        ),
        FractionallySizedBox(
          widthFactor: frac,
          child: Container(
            height: 4,
            decoration: const ShapeDecoration(
              color: AM.rose,
              shape: StadiumBorder(),
            ),
          ),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({
    required this.s,
    required this.onAgain,
    required this.onDone,
  });
  final QuizSession s;
  final VoidCallback onAgain;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    final pct = (s.correctCount * 100 / s.questions.length).round();
    final msg = s.perfect
        ? 'Flawless'
        : (pct >= 60 ? 'Sharp ears' : 'Keep listening');
    return ZenMaterial(
      child: ColoredBox(
        color: AM.ink,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ZenCountUp(
                    value: pct,
                    suffix: '%',
                    style: AMType.number.copyWith(fontSize: 72),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$msg · ${s.correctCount} / ${s.questions.length} · Best streak ${s.bestStreak}',
                    textAlign: TextAlign.center,
                    style: AMType.caption.copyWith(fontSize: 15),
                  ),
                  const SizedBox(height: 32),
                  Row(
                    children: [
                      Expanded(
                        child: AMButton(
                          label: 'Play again',
                          icon: ZenIcon.repeat,
                          style: AMButtonStyle.gray,
                          expand: true,
                          onPressed: onAgain,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AMButton(
                          label: 'Done',
                          style: AMButtonStyle.rose,
                          expand: true,
                          onPressed: onDone,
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

class MatchPage extends StatefulWidget {
  const MatchPage({super.key, required this.c, this.initialCode});
  final ReplayController c;
  final String? initialCode;
  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage>
    with SingleTickerProviderStateMixin {
  late final MatchSnapshot _me = ReplayMatchService.buildSnapshot(
    widget.c.aggregate!,
    userId: 'me',
    displayName: widget.c.profile?.username ?? 'You',
  );
  late final String _code = MatchCode.encode(_me.toJson());
  late final TextEditingController _input = TextEditingController(
    text: widget.initialCode ?? '',
  );
  late final AnimationController _meet = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  MatchResult? _result;
  MatchSnapshot? _friend;
  String? _error;
  ZenButtonPhase _phase = ZenButtonPhase.idle;
  ZenButtonPhase _sharePhase = ZenButtonPhase.idle;

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null && widget.initialCode!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _compare();
      });
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _meet.dispose();
    super.dispose();
  }

  String? _extractServerCode(String raw) {
    final trimmed = raw.trim();
    final directRe = RegExp(r'^[A-HJ-NP-Z2-9]{10}$', caseSensitive: false);
    if (directRe.hasMatch(trimmed)) return trimmed.toUpperCase();
    final urlMatch = RegExp(
      r'/match/([A-HJ-NP-Z2-9]{10})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    return urlMatch?.group(1)?.toUpperCase();
  }

  Future<void> _shareCode() async {
    if (_sharePhase == ZenButtonPhase.loading) return;
    setState(() => _sharePhase = ZenButtonPhase.loading);
    try {
      final invite = await widget.c.host.createMatchInvite(_me);
      final text = invite != null
          ? 'Match your music taste with mine on Zenify 🎵\nCode: ${invite.code}\n${invite.shareUrl}'
          : 'Match my music taste on Zenify: $_code';
      await widget.c.host.shareText(text);
      if (!mounted) return;
      ZenHaptics.success();
      setState(() => _sharePhase = ZenButtonPhase.idle);
    } catch (_) {
      if (!mounted) return;
      await widget.c.host.shareText('Match my music taste on Zenify: $_code');
      if (mounted) setState(() => _sharePhase = ZenButtonPhase.idle);
    }
  }

  Future<void> _compare() async {
    setState(() {
      _error = null;
      _phase = ZenButtonPhase.loading;
    });

    MatchSnapshot? friend;
    final raw = _input.text.trim();
    final serverCode = _extractServerCode(raw);

    if (serverCode != null) {
      friend = await widget.c.host.fetchMatchInvite(serverCode);
    }

    if (friend == null) {
      final map = MatchCode.decode(raw);
      if (map != null) {
        try {
          friend = MatchSnapshot.fromJson(map);
        } catch (_) {}
      }
    }

    if (friend == null) {
      if (!mounted) return;
      ZenHaptics.error();
      setState(() {
        _phase = ZenButtonPhase.idle;
        _error = serverCode != null
            ? 'Invite code not found or expired'
            : 'That code is not valid';
      });
      return;
    }

    final res =
        await widget.c.host.calculateMatchServer(_me, friend) ??
        ReplayMatchService.match(_me, friend);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    setState(() {
      _friend = friend;
      _result = res;
      _phase = ZenButtonPhase.idle;
    });
    ZenMotion.reduce(context) ? _meet.value = 1 : _meet.forward(from: 0);
    Future<void>.delayed(
      const Duration(milliseconds: 1400),
      ZenHaptics.success,
    );
    await widget.c.bump(matchesPlayed: 1, matchesWon: res.iWon ? 1 : 0);
    if (!mounted) return;
    await celebrateUnlocks(
      context,
      widget.c.pendingUnlocks,
      widget.c.celebrated,
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return ZenPage(
      title: 'Match',
      eyebrow: 'Taste',
      backLabel: 'Play',
      seed: 'match',
      bottom: AMButton(
        label: 'Compare',
        icon: ZenIcon.users,
        style: AMButtonStyle.rose,
        expand: true,
        phase: _phase,
        onPressed: _input.text.trim().isEmpty ? null : _compare,
      ),
      slivers: [
        zenBox(
          AMEntrance(
            child: SizedBox(
              height: 270,
              child: AnimatedBuilder(
                animation: _meet,
                builder: (_, _) => CustomPaint(
                  painter: _OrbsPainter(
                    score: r?.compatibilityScore ?? 0,
                    t: Curves.easeOutBack.transform(
                      _meet.value.clamp(0.0, 1.0),
                    ),
                    hasResult: r != null,
                  ),
                  child: Center(
                    child: r == null
                        ? const SizedBox.shrink()
                        : ZenCountUp(
                            value: (r.compatibilityScore * _meet.value).round(),
                            suffix: '%',
                            style: AMType.number.copyWith(fontSize: 54),
                            duration: Duration.zero,
                          ),
                  ),
                ),
              ),
            ),
          ),
          top: 4,
        ),
        if (r != null) ...[
          zenBox(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_me.displayName, style: AMType.headline),
                Text(_friend!.displayName, style: AMType.headline),
              ],
            ),
            top: 8,
            bottom: 22,
          ),
          zenBox(_Bars(r: r), bottom: 22),
          if (r.sharedArtists.isNotEmpty)
            zenBox(
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in r.sharedArtists.take(8))
                    AMPill(label: a, color: AM.roseHi, filled: true),
                ],
              ),
              bottom: 22,
            ),
          zenBox(
            Center(
              child: AMPill(
                label: r.iWon
                    ? 'You take the battle'
                    : (r.friendWon
                          ? '${_friend!.displayName} takes the battle'
                          : 'Dead heat'),
                color: r.iWon ? AM.rose : AM.textDim,
                filled: true,
                icon: ZenIcon.trophy,
              ),
            ),
            bottom: 26,
          ),
        ],
        zenBox(
          const AMSectionHeader(title: 'Your code', eyebrow: 'Share'),
          top: r == null ? 20 : 0,
          bottom: 12,
        ),
        zenBox(
          AMButton(
            label: 'Share my code',
            icon: ZenIcon.share,
            style: AMButtonStyle.gray,
            expand: true,
            phase: _sharePhase,
            onPressed: _shareCode,
          ),
          bottom: 26,
        ),
        zenBox(
          const AMSectionHeader(title: "Friend's code", eyebrow: 'Compare'),
          bottom: 12,
        ),
        zenBox(
          AMTextField(
            label: 'Paste code or link',
            controller: _input,
            maxLines: 3,
            hint: 'ZM1.… or 10-char invite code',
            error: _error,
            onChanged: (_) => setState(() => _error = null),
          ),
          bottom: 14,
        ),
      ],
    );
  }
}

class _OrbsPainter extends CustomPainter {
  _OrbsPainter({required this.score, required this.t, required this.hasResult});
  final int score;
  final double t;
  final bool hasResult;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const r = 82.0;
    final apart = 2 * r + 14;
    final together = 2 * r * (1 - score / 100) - 10;
    final dist = hasResult ? apart + (together - apart) * t : apart;
    final a = c - Offset(dist / 2, 0);
    final b = c + Offset(dist / 2, 0);
    void orb(Offset o, Color col) {
      canvas.drawCircle(
        o,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [col.withValues(alpha: 0.85), col.withValues(alpha: 0.3)],
          ).createShader(Rect.fromCircle(center: o, radius: r)),
      );
      canvas.drawCircle(
        o,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = col.withValues(alpha: 0.9),
      );
    }

    orb(a, AM.accent);
    orb(b, AM.rose);
    if (hasResult && dist < 2 * r) {
      final lens = Path.combine(
        PathOperation.intersect,
        Path()..addOval(Rect.fromCircle(center: a, radius: r)),
        Path()..addOval(Rect.fromCircle(center: b, radius: r)),
      );
      canvas.drawPath(
        lens,
        Paint()
          ..color = const Color(0x55FFFFFF)
          ..blendMode = BlendMode.plus,
      );
    }
    if (!hasResult) {
      final p = Paint()..color = const Color(0x66FFFFFF);
      final tp = TextPainter(
        text: TextSpan(
          text: 'VS',
          style: AMType.eyebrow.copyWith(color: p.color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_OrbsPainter o) =>
      o.t != t || o.score != score || o.hasResult != hasResult;
}

class _Bars extends StatelessWidget {
  const _Bars({required this.r});
  final MatchResult r;
  @override
  Widget build(BuildContext context) {
    final rows = <(String, double)>[
      ('Artists', r.artistOverlap),
      ('Songs', r.trackOverlap),
      ('Time of day', r.daypartOverlap),
      if (r.languageOverlap != null) ('Language', r.languageOverlap!),
      if (r.genreOverlap != null) ('Genre', r.genreOverlap!),
    ];
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    rows[i].$1,
                    style: AMType.caption.copyWith(
                      fontSize: 13,
                      color: AM.textDim,
                    ),
                  ),
                ),
                Expanded(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(
                      begin: 0,
                      end: math.max(0.02, rows[i].$2.clamp(0.0, 1.0)),
                    ),
                    duration: Duration(milliseconds: 700 + i * 150),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: SizedBox(
                        height: 10,
                        child: ColoredBox(
                          color: AM.stroke,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: v,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: AM.roseGradient,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(rows[i].$2 * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: AMType.numberSmall.copyWith(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class GiftPage extends StatefulWidget {
  const GiftPage({super.key, required this.c});
  final ReplayController c;
  @override
  State<GiftPage> createState() => _GiftPageState();
}

class _GiftPageState extends State<GiftPage> {
  int _sel = 0;
  final TextEditingController _note = TextEditingController();
  ZenButtonPhase _phase = ZenButtonPhase.idle;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send(SongStat song) async {
    setState(() => _phase = ZenButtonPhase.loading);
    try {
      final sender = widget.c.profile?.username;
      final gift = GiftService.createGiftCard(
        song: song,
        note: _note.text,
        senderName: sender,
      );
      final url = await widget.c.host.registerGift(gift);
      final who = sender == null ? 'A friend' : '@$sender';
      final text = url != null
          ? '$who gifted you "${song.title}" on Zenify 🎁 $url'
          : '$who gifted you "${song.title}" by ${song.artistRaw} on Zenify 🎁${_note.text.trim().isEmpty ? '' : '\n"${_note.text.trim()}"'}';
      await widget.c.host.shareText(text);
      if (!mounted) return;
      ZenHaptics.success();
      setState(() => _phase = ZenButtonPhase.done);
      await widget.c.bump(giftsSent: 1);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      setState(() => _phase = ZenButtonPhase.idle);
      await celebrateUnlocks(
        context,
        widget.c.pendingUnlocks,
        widget.c.celebrated,
      );
    } catch (_) {
      if (!mounted) return;
      ZenHaptics.error();
      setState(() => _phase = ZenButtonPhase.idle);
      AMToast.show(
        context,
        'Could not send gift',
        icon: ZenIcon.close,
        color: AM.accent,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = widget.c.aggregate!.topSongs.take(10).toList();
    if (songs.isEmpty) return const ZenPage(title: 'Gift', slivers: []);
    final song = songs[_sel.clamp(0, songs.length - 1)];
    final w = MediaQuery.sizeOf(context).width;
    return ZenPage(
      title: 'Gift',
      eyebrow: 'A song for someone',
      backLabel: 'Play',
      seed: song.trackId,
      bottom: AMButton(
        label: 'Send gift',
        icon: ZenIcon.gift,
        style: AMButtonStyle.rose,
        expand: true,
        phase: _phase,
        onPressed: () => _send(song),
      ),
      slivers: [
        zenBox(
          AMEntrance(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 380),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (c, a) => ScaleTransition(
                scale: Tween<double>(begin: 0.92, end: 1).animate(a),
                child: FadeTransition(opacity: a, child: c),
              ),
              child: _GiftCard(
                key: ValueKey(song.trackId),
                song: song,
                note: _note.text,
                sender: widget.c.profile?.username,
                width: w - 32,
              ),
            ),
          ),
          top: 4,
          bottom: 22,
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 112,
            child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: songs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => AnimatedScale(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                scale: i == _sel ? 1.0 : 0.88,
                child: Opacity(
                  opacity: i == _sel ? 1 : 0.55,
                  child: SongTile(
                    title: songs[i].title,
                    artist: songs[i].artistRaw,
                    trackId: songs[i].trackId,
                    coverUrl: songs[i].coverUrl,
                    size: 96,
                    showText: false,
                    onTap: () {
                      ZenHaptics.tick();
                      setState(() => _sel = i);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        zenBox(
          AMTextField(
            label: 'Note',
            hint: 'Say something nice',
            controller: _note,
            maxLength: 140,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
          ),
          top: 18,
          bottom: 18,
        ),
      ],
    );
  }
}

class _GiftCard extends StatelessWidget {
  const _GiftCard({
    super.key,
    required this.song,
    required this.note,
    required this.sender,
    required this.width,
  });
  final SongStat song;
  final String note;
  final String? sender;
  final double width;

  @override
  Widget build(BuildContext context) {
    final art = (width - 80).clamp(160.0, 260.0);
    return Container(
      width: width,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AMRadius.l),
        color: AM.surface,
        border: Border.all(color: AM.hairline, width: 0.8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const AMIcon(ZenIcon.gift, size: 18, color: AM.rose),
              const SizedBox(width: 8),
              Text(
                'A gift for you',
                style: AMType.caption.copyWith(color: AM.rose),
              ),
            ],
          ),
          const SizedBox(height: 18),
          AMArtwork(
            seed: song.trackId,
            url: ZenImages.forTrack(song.trackId, song.coverUrl),
            width: art,
            glow: true,
          ),
          const SizedBox(height: 18),
          Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AMType.title.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 4),
          Text(
            song.artistRaw,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AMType.body,
          ),
          if (note.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              '“${note.trim()}”',
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: AMType.headline.copyWith(fontSize: 16, color: AM.roseHi),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'from ${sender == null ? 'a friend' : '@$sender'}',
            style: AMType.caption,
          ),
        ],
      ),
    );
  }
}
