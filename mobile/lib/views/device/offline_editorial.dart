part of 'device_screen.dart';

// All data in this library comes from DeviceMediaService. No streaming routes.
const _radioTabs = <(int, String)>[(-1, 'For You'), (0, 'Songs'), (3, 'Artists'), (4, 'Albums'), (1, 'Videos'), (2, 'Playlists'), (5, 'Folders')];

Widget _sectionTitle(String title, VoidCallback onTap) => Padding(
  padding: const EdgeInsets.fromLTRB(17, 23, 17, 10),
  child: PressableScale(onTap: onTap, child: Row(children: [
    Flexible(child: Text(title, style: AppTypography.sectionTitle.copyWith(fontSize: 21, fontWeight: FontWeight.w700, color: Colors.white))),
    const SizedBox(width: 4), const Icon(CupertinoIcons.chevron_right, size: 15, color: _sub),
  ])),
);

class _LocalArtwork extends StatefulWidget {
  const _LocalArtwork({required this.track, required this.width, required this.height});
  final Track track;
  final double width, height;
  @override State<_LocalArtwork> createState() => _LocalArtworkState();
}
class _LocalArtworkState extends State<_LocalArtwork> {
  Future<String>? _future;
  void _resolve() {
    final item = DeviceMediaService.instance.findItemById(widget.track.id);
    _future = item == null ? null : DeviceMediaService.instance.thumbnail(item);
  }
  @override void initState() { super.initState(); _resolve(); }
  @override void didUpdateWidget(covariant _LocalArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id || oldWidget.track.coverUrl != widget.track.coverUrl) _resolve();
  }
  @override Widget build(BuildContext context) {
    final fallback = ColoredBox(color: const Color(0xFF242426), child: Center(child: Icon(widget.track.isVideo ? CupertinoIcons.play_rectangle : CupertinoIcons.music_note, color: Colors.white38, size: math.min(30.0, widget.height * .4))));
    return SizedBox(width: widget.width, height: widget.height, child: FutureBuilder<String>(future: _future, initialData: widget.track.coverUrl, builder: (_, snap) {
      final path = snap.data ?? '';
      if (!path.startsWith('file://')) return fallback;
      final file = File.fromUri(Uri.parse(path));
      return Image.file(
        file,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (widget.width * 2).round().clamp(100, 800),
        errorBuilder: (_, _, _) => fallback,
      );
    }));
  }
}

void _playLocal(BuildContext context, List<Track> tracks, {int index = 0, bool shuffle = false}) {
  if (tracks.isEmpty || tracks.any((t) => !t.isLocal)) return;
  HapticFeedback.lightImpact();
  context.read<PlayerState>().setQueue(tracks, startIndex: index, shuffle: shuffle, collectionLocked: true,
    context: PlaybackContext(type: PlaybackContextType.library, id: 'device_collection', tracks: tracks, startTrack: tracks[index]));
}

Widget _localRow(BuildContext context, List<Track> tracks, int i) {
  final t = tracks[i];
  final duration = '${t.durationSeconds ~/ 60}:${(t.durationSeconds % 60).toString().padLeft(2, '0')}';
  return _DeviceTrackRow(key: ValueKey(t.id), track: t, durationLabel: duration, hairline: _hair,
    onTap: () => _playLocal(context, tracks, index: i),
    onLongPress: () => DeviceScreen.showOfflineTrackMenu(context, t),
    onMenuTap: (anchor) => DeviceScreen.showOfflineTrackMenu(context, t, anchor: anchor));
}

Widget _groupArt(DeviceCollection group, double size) {
  if (group.key.startsWith('artist:')) return MonogramAvatar(name: group.name, size: size);
  final item = group.artworkItem;
  return ClipRRect(borderRadius: BorderRadius.circular(5), child: item == null ? MonogramAvatar(name: group.name, size: size, isCircle: false) : _LocalArtwork(track: item.track, width: size, height: size));
}
String _groupMeta(DeviceCollection g) {
  final svc = DeviceMediaService.instance;
  return [if (g.songCount > 0) '${g.songCount} ${g.songCount == 1 ? 'song' : 'songs'}', if (g.key.startsWith('artist:') && svc.albumsFor(g).isNotEmpty) '${svc.albumsFor(g).length} albums', if (g.videoCount > 0) '${g.videoCount} videos'].join(' · ');
}
Widget _groupRow(BuildContext context, DeviceCollection g) => PressableScale(onTap: () => DeviceScreen.openLocalCollection(context, g), child: Padding(
  padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 7), child: Row(children: [
    _groupArt(g, 56), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.rowTitle.copyWith(color: Colors.white)),
      const SizedBox(height: 3), Text([if (g.subtitle.isNotEmpty) g.subtitle, _groupMeta(g)].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.subtitle.copyWith(color: _sub)),
    ])), const Icon(CupertinoIcons.chevron_right, color: _sub, size: 15),
  ]),
));
Widget _groupShelf(BuildContext context, List<DeviceCollection> groups, {required bool artist}) {
  final w = artist ? 100.0 : 152.0;
  return SizedBox(height: w + 58, child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 17), physics: const BouncingScrollPhysics(), itemCount: groups.length, itemExtent: w + 10, itemBuilder: (ctx, i) {
    final g = groups[i];
    return Padding(padding: const EdgeInsets.only(right: 10), child: PressableScale(onTap: () => DeviceScreen.openLocalCollection(context, g), child: Column(crossAxisAlignment: artist ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
      _groupArt(g, w), const SizedBox(height: 6), Text(g.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: artist ? TextAlign.center : TextAlign.left, style: AppTypography.rowTitle.copyWith(fontSize: 14, color: Colors.white)),
      Text(artist ? '${g.songCount} songs' : g.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.subtitle.copyWith(fontSize: 12, color: _sub)),
    ])));
  }));
}
Widget _trackShelf(BuildContext context, List<DeviceMediaItem> items, {bool video = false}) {
  final tracks = items.map((i) => i.track).toList(growable: false);
  final w = video ? 270.0 : 152.0;
  final h = video ? w * 9 / 16 : w;
  return SizedBox(height: h + 52, child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 17), physics: const BouncingScrollPhysics(), itemCount: tracks.length, itemExtent: w + 10, itemBuilder: (ctx, i) {
    final t = tracks[i];
    return Padding(padding: const EdgeInsets.only(right: 10), child: PressableScale(onTap: () => _playLocal(context, tracks, index: i), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GestureDetector(onLongPress: () => DeviceScreen.showOfflineTrackMenu(ctx, t), child: ClipRRect(borderRadius: BorderRadius.circular(5), child: _LocalArtwork(track: t, width: w, height: h))),
      const SizedBox(height: 6), Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.rowTitle.copyWith(fontSize: 15, color: Colors.white)),
      Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.subtitle.copyWith(color: _sub)),
    ])));
  }));
}

class _StationCover extends StatelessWidget {
  const _StationCover({required this.title, required this.color, required this.ink, required this.onTap, this.hero = false, this.onPlay});
  final String title; final Color color, ink; final VoidCallback onTap; final bool hero; final VoidCallback? onPlay;
  @override Widget build(BuildContext context) => PressableScale(onTap: onTap, child: AspectRatio(aspectRatio: hero ? 1.67 : 1, child: ClipRRect(borderRadius: BorderRadius.circular(5), child: Stack(fit: StackFit.expand, children: [
    ColoredBox(color: color), if (title == 'Favourites') const Center(child: Icon(CupertinoIcons.star_fill, color: Color(0xFFFA2D48), size: 78)) else RepaintBoundary(child: CustomPaint(painter: _StationPattern(ink))),
    if (title != 'Favourites') Positioned(top: 13, left: 14, child: Text('ZENIFY RADIO', style: TextStyle(fontFamily: 'SF Pro', fontSize: 10, letterSpacing: 1.5, fontWeight: FontWeight.w700, color: ink))),
    if (title != 'Favourites') Positioned(left: 14, right: hero ? 65 : 10, bottom: 15, child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'SF Pro Display', color: ink, fontWeight: FontWeight.w800, fontSize: hero ? 39 : 25, height: .99, letterSpacing: -1.1))),
    if (hero) Positioned(right: 14, bottom: 14, child: Semantics(button: true, label: 'Play personal station', child: PressableScale(onTap: onPlay ?? onTap, child: Container(width: 44, height: 44, decoration: BoxDecoration(color: ink, shape: BoxShape.circle), child: Icon(CupertinoIcons.play_fill, color: color, size: 19))))),
  ]))));
}
class _StationPattern extends CustomPainter {
  const _StationPattern(this.ink); final Color ink;
  @override void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * .88, size.height * .27);
    final paint = Paint()..color = ink.withValues(alpha: .45)..style = PaintingStyle.stroke..strokeWidth = 1.15;
    for (var i = 1; i <= 13; i++) { canvas.drawCircle(center, i * size.shortestSide * .072, paint); }
    canvas.drawCircle(center, 4, Paint()..color = ink);
  }
  @override bool shouldRepaint(covariant _StationPattern oldDelegate) => oldDelegate.ink != ink;
}

class _RadioFilterBar extends StatefulWidget {
  const _RadioFilterBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<_RadioFilterBar> createState() => _RadioFilterBarState();
}

class _RadioFilterBarState extends State<_RadioFilterBar>
    with SingleTickerProviderStateMixin {
  final _rowKey = GlobalKey();
  late final List<GlobalKey> _pillKeys = List.generate(
    _radioTabs.length,
    (_) => GlobalKey(),
  );
  late final AnimationController _slideCtrl;
  Rect? _fromRect;
  Rect? _toRect;
  Rect? _currentRect;

  int get _activePos {
    final idx = _radioTabs.indexWhere((t) => t.$1 == widget.selectedIndex);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_fromRect == null || _toRect == null) return;
        final t = Curves.easeOutCubic.transform(_slideCtrl.value);
        setState(() {
          _currentRect = Rect.lerp(_fromRect, _toRect, t);
        });
      });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _measureAndAnimate(snap: true),
    );
  }

  @override
  void didUpdateWidget(covariant _RadioFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollSelectedIntoView();
        _measureAndAnimate(snap: false);
      });
    }
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    super.dispose();
  }

  void _scrollSelectedIntoView() {
    final ctx = _pillKeys[_activePos].currentContext;
    if (ctx == null) return;
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.35,
      duration: reduce ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _measureAndAnimate({required bool snap}) {
    if (!mounted) return;
    final rowBox = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final pillBox =
        _pillKeys[_activePos].currentContext?.findRenderObject() as RenderBox?;
    if (rowBox == null ||
        pillBox == null ||
        !rowBox.hasSize ||
        !pillBox.hasSize) {
      return;
    }
    final origin = pillBox.localToGlobal(Offset.zero, ancestor: rowBox);
    final nextRect = origin & pillBox.size;

    if (snap ||
        _currentRect == null ||
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _fromRect = nextRect;
        _toRect = nextRect;
        _currentRect = nextRect;
      });
      return;
    }
    _fromRect = _currentRect;
    _toRect = nextRect;
    _slideCtrl.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final indicator = _currentRect;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 41.5,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Stack(
              key: _rowKey,
              children: [
                Row(
                  children: List.generate(_radioTabs.length, (i) {
                    final entry = _radioTabs[i];
                    final selected = entry.$1 == widget.selectedIndex;
                    final fallbackUnderline = selected && indicator == null;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onSelected(entry.$1);
                      },
                      child: Container(
                        key: _pillKeys[i],
                        height: 41.5,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        decoration: fallbackUnderline
                            ? const BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: _rose, width: 2),
                                ),
                              )
                            : null,
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                            color: selected ? _rose : _sub,
                          ),
                          child: Text(entry.$2.toUpperCase()),
                        ),
                      ),
                    );
                  }),
                ),
                if (indicator != null)
                  Positioned(
                    left: indicator.left,
                    top: indicator.bottom - 2,
                    width: indicator.width,
                    height: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _rose,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Container(height: 0.5, color: Colors.white.withValues(alpha: 0.10)),
      ],
    );
  }
}

extension _EditorialSections on _DeviceScreenState {
  Widget _editorialTabs() => _RadioFilterBar(
    selectedIndex: _tabIndex,
    onSelected: _selectTab,
  );
  void _openMix(String title, String key, List<DeviceMediaItem> items) => DeviceScreen.openLocalCollection(context, DeviceCollection(key, title, items));
  List<Widget> _editorialHome(DeviceMediaService svc) {
    if (!svc.hasPermission && svc.permissionChecked) return [SliverToBoxAdapter(child: _DeviceEmptyState(icon: CupertinoIcons.music_note, title: 'Your music, offline', message: 'Allow access to the audio and video files on this device.', actionLabel: 'Allow Access', onAction: () => svc.requestPermissionAndScan(force: true), secondaryLabel: 'Open Settings', onSecondary: svc.openAppSettings))];
    if (svc.loading && svc.items.isEmpty) return [const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(50), child: Center(child: CupertinoActivityIndicator())))];
    if (svc.items.isEmpty) return [SliverToBoxAdapter(child: _DeviceEmptyState(icon: CupertinoIcons.music_note, title: 'No local media', message: svc.error ?? 'Music and videos stored on this device will appear here.', actionLabel: 'Rescan', onAction: () => svc.requestPermissionAndScan(force: true)))];
    final personal = svc.personalMix;
    final repeat = svc.onRepeat;
    final rediscover = svc.rediscover;
    final favs = svc.favoriteTracks.map((t) => svc.findItemById(t.id)).whereType<DeviceMediaItem>().toList();
    final recent = svc.recentItems;
    final history = svc.recentlyPlayed;
    final historyTracks = history.map((e) => e.track).toList(growable: false);
    final recentAudio = recent.where((i) => !i.track.isVideo).take(12).toList();
    final mixes = <(String, String, List<DeviceMediaItem>, Color, Color)>[
      if (repeat.isNotEmpty) ('On Repeat', 'mix:repeat', repeat, const Color(0xFFC5AD94), const Color(0xFF342F28)),
      if (rediscover.isNotEmpty) ('Rediscover', 'mix:rediscover', rediscover, const Color(0xFFA9B9AC), const Color(0xFF253D36)),
      ('Favourites', 'mix:favorites', favs, const Color(0xFFEDEDF0), const Color(0xFFA5343D)),
    ];
    return [
      if (personal.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(17, 13, 17, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('PERSONAL STATION', style: AppTypography.subtitle.copyWith(color: _sub, fontSize: 11, letterSpacing: .9)), const SizedBox(height: 8),
        _StationCover(title: 'Your\nStation.', color: const Color(0xFFC5BCA8), ink: const Color(0xFF41483D), hero: true, onTap: () => _openMix('Personal Radio', 'mix:personal', personal), onPlay: () => _playLocal(context, personal.map((i) => i.track).toList())),
        const SizedBox(height: 8), Text('Personal Radio', style: AppTypography.rowTitle.copyWith(color: Colors.white)), Text('A mix from your device', style: AppTypography.subtitle.copyWith(color: _sub)),
      ]))),
      SliverToBoxAdapter(child: _sectionTitle('Made for You', () => Navigator.of(context).push(ZenPageRoute<void>(builder: (_) => _OfflineGroupList(title: 'Made for You', groups: [for (final m in mixes) DeviceCollection(m.$2, m.$1, m.$3)]))))),
      SliverToBoxAdapter(child: SizedBox(height: 198, child: ListView.builder(scrollDirection: Axis.horizontal, physics: const BouncingScrollPhysics(), padding: const EdgeInsets.symmetric(horizontal: 17), itemExtent: 162, itemCount: mixes.length, itemBuilder: (_, i) { final m = mixes[i]; return Padding(padding: const EdgeInsets.only(right: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _StationCover(title: m.$1, color: m.$4, ink: m.$5, onTap: () => _openMix(m.$1, m.$2, m.$3)), const SizedBox(height: 6), Text(m.$1, style: AppTypography.rowTitle.copyWith(fontSize: 15, color: Colors.white)), Text('${m.$3.length} tracks', style: AppTypography.subtitle.copyWith(color: _sub)),
      ])); }))),
      if (history.isNotEmpty) ...[SliverToBoxAdapter(child: _sectionTitle('Recently Played', () => _openMix('Recently Played', 'mix:history', history))), SliverList.builder(itemCount: math.min(history.length, 4), itemBuilder: (ctx, i) => _localRow(ctx, historyTracks, i))],
      if (svc.artists.isNotEmpty) ...[SliverToBoxAdapter(child: _sectionTitle('Your Artists', () => _selectTab(3))), SliverToBoxAdapter(child: _groupShelf(context, svc.artists.take(12).toList(), artist: true))],
      if (recent.isNotEmpty) ...[SliverToBoxAdapter(child: _sectionTitle('Recently Added', () => _openMix('Recently Added', 'mix:recent', recent))), SliverToBoxAdapter(child: _trackShelf(context, recentAudio.isNotEmpty ? recentAudio : recent.take(12).toList(), video: recentAudio.isEmpty))],
      if (svc.albums.isNotEmpty) ...[SliverToBoxAdapter(child: _sectionTitle('Your Albums', () => _selectTab(4))), SliverToBoxAdapter(child: _groupShelf(context, svc.albums.take(12).toList(), artist: false))],
      if (svc.videos.isNotEmpty) ...[SliverToBoxAdapter(child: _sectionTitle('Music Videos', () => _selectTab(1))), SliverToBoxAdapter(child: _trackShelf(context, svc.videos.take(12).toList(), video: true))],
      SliverToBoxAdapter(child: _sectionTitle('Your Playlists', () => _selectTab(2))),
      SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 17), child: Wrap(spacing: 12, runSpacing: 8, children: [for (final p in svc.playlists.take(6)) PressableScale(onTap: () => _openPlaylistFromHome(p), child: Chip(label: Text(p.name))), PressableScale(onTap: () => _showCreatePlaylistDialog(), child: const Chip(avatar: Icon(CupertinoIcons.add, size: 16), label: Text('New Playlist')))]))),
    ];
  }
  List<Widget> _collectionIndex(DeviceMediaService svc) {
    final groups = _tabIndex == 3 ? svc.artists : _tabIndex == 4 ? svc.albums : svc.folders;
    final q = DeviceMediaService.keyOf(_query.text);
    final matches = groups.where((g) => DeviceMediaService.keyOf('${g.name} ${g.subtitle}').contains(q)).toList();
    if (matches.isEmpty) return [const SliverToBoxAdapter(child: _DeviceEmptyState(icon: CupertinoIcons.music_note, title: 'Nothing here yet', message: 'Matching local collections will appear here.'))];
    if (_tabIndex != 4) return [SliverList.builder(itemCount: matches.length, itemBuilder: (ctx, i) => _groupRow(ctx, matches[i]))];
    return [SliverPadding(padding: const EdgeInsets.all(17), sliver: SliverGrid.builder(gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: .78), itemCount: matches.length, itemBuilder: (ctx, i) { final g = matches[i]; return LayoutBuilder(builder: (_, constraints) => PressableScale(onTap: () => DeviceScreen.openLocalCollection(context, g), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_groupArt(g, constraints.maxWidth), const SizedBox(height: 6), Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.rowTitle.copyWith(color: Colors.white)), Text(g.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.subtitle.copyWith(color: _sub))]))); }))];
  }
  List<Widget> _offlineSearch(DeviceMediaService svc) {
    final q = DeviceMediaService.keyOf(_query.text);
    final groups = [...svc.artists, ...svc.albums, ...svc.folders].where((g) => DeviceMediaService.keyOf('${g.name} ${g.subtitle}').contains(q)).toList();
    final matches = svc.items.where((i) => svc.matches(i, q)).map((i) => i.track).toList();
    return [if (groups.isEmpty && matches.isEmpty) const SliverToBoxAdapter(child: _DeviceEmptyState(icon: CupertinoIcons.search, title: 'No Results', message: 'Try another song, artist, album or folder name.')),
      SliverList.builder(itemCount: groups.length, itemBuilder: (ctx, i) => _groupRow(ctx, groups[i])),
      SliverList.builder(itemCount: matches.length, itemBuilder: (ctx, i) => _localRow(ctx, matches, i)),
    ];
  }
}

class _OfflineCollectionPage extends StatefulWidget {
  const _OfflineCollectionPage({required this.group}); final DeviceCollection group;
  @override State<_OfflineCollectionPage> createState() => _OfflineCollectionPageState();
}
class _OfflineCollectionPageState extends State<_OfflineCollectionPage> {
  final _scroll = ScrollController();
  final _query = TextEditingController();
  @override void dispose() { _scroll.dispose(); _query.dispose(); super.dispose(); }
  DeviceCollection _current(DeviceMediaService svc) {
    final g = widget.group;
    if (g.key == 'mix:favorites') return DeviceCollection(g.key, g.name, svc.favoriteTracks.map((t) => svc.findItemById(t.id)).whereType<DeviceMediaItem>().toList());
    if (g.key.startsWith('artist:') || g.key.startsWith('album:') || g.key.startsWith('folder:')) return [...svc.artists, ...svc.albums, ...svc.folders].where((a) => a.key == g.key).firstOrNull ?? DeviceCollection(g.key, g.name, const []);
    return DeviceCollection(g.key, g.name, g.items.map((i) => svc.findItemById(i.track.id)).whereType<DeviceMediaItem>().toList(), subtitle: g.subtitle);
  }
  @override Widget build(BuildContext context) => ListenableBuilder(listenable: DeviceMediaService.instance, builder: (ctx, _) {
    final svc = DeviceMediaService.instance; final g = _current(svc); final artist = g.key.startsWith('artist:');
    final q = DeviceMediaService.keyOf(_query.text);
    final allAlbums = artist ? svc.albumsFor(g) : const <DeviceCollection>[];
    final albums = q.isEmpty ? allAlbums : allAlbums.where((a) => DeviceMediaService.keyOf('${a.name} ${a.subtitle}').contains(q)).toList();
    final allSongs = g.tracks.where((t) => !t.isVideo).toList();
    final allVideos = g.tracks.where((t) => t.isVideo).toList();
    bool matchesTrack(Track t) => q.isEmpty || DeviceMediaService.keyOf('${t.title} ${t.artist} ${t.album}').contains(q);
    final songs = q.isEmpty ? allSongs : allSongs.where(matchesTrack).toList();
    final videos = q.isEmpty ? allVideos : allVideos.where(matchesTrack).toList();
    final play = allSongs.isNotEmpty ? allSongs : allVideos;
    final artSize = math.min(210.0, MediaQuery.sizeOf(context).width * .54);
    final isAlbum = g.key.startsWith('album:');
    final mode = artist ? SettingsState.instance.artistBackdropMode : SettingsState.instance.albumBackdropMode;
    final localCover = g.artworkItem?.track.coverUrl ?? '';
    final backdropMode = mode == 'art_mesh' && !localCover.startsWith('file://') ? 'color' : mode;
    final showSearch = g.items.isNotEmpty;
    final headerBottom = brandedRootHeaderExtent(context);
    return Scaffold(backgroundColor: Colors.black, body: Stack(children: [
      if (isAlbum || artist) Positioned.fill(child: RepaintBoundary(child: ReleaseConfiguredBackdrop(mode: backdropMode, scroll: _scroll, color: const Color(0xFF36312C), coverUrl: localCover.startsWith('file://') ? localCover : '', distance: 350, animate: false, maxDarken: .75))),
      Positioned.fill(top: headerBottom, child: CustomScrollView(controller: _scroll, keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(17, 4, 17, 15), child: Column(children: [
          if (g.key.startsWith('mix:')) SizedBox(width: artSize, child: _StationCover(title: g.name, color: const Color(0xFFC5BCA8), ink: const Color(0xFF41483D), onTap: () => _playLocal(context, play))) else _groupArt(g, artSize),
          const SizedBox(height: 13), Text(g.name, textAlign: TextAlign.center, style: AppTypography.largeTitle.copyWith(fontSize: artist ? 27 : 22, color: Colors.white)),
          if (g.subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(g.subtitle, textAlign: TextAlign.center, style: AppTypography.subtitle.copyWith(color: Colors.white))),
          const SizedBox(height: 4), Text(_groupMeta(g), style: AppTypography.subtitle.copyWith(color: _sub)),
          if (play.isNotEmpty) ...[const SizedBox(height: 17), Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            PressableScale(onTap: () => _playLocal(context, play, shuffle: true), child: AppleGlass(borderRadius: BorderRadius.circular(22), child: const SizedBox.square(dimension: 44, child: Icon(CupertinoIcons.shuffle, size: 18, color: Colors.white)))),
            const SizedBox(width: 10), SizedBox(width: 136, child: ZenPlayButton(height: 41, iconSize: 15, onTap: () => _playLocal(context, play), label: 'Play')),
            const SizedBox(width: 10), PressableScale(onTap: () => DeviceScreen.showCreateOfflinePlaylistSheet(context, initialTrackIds: g.tracks.map((t) => t.id).toList()), child: AppleGlass(borderRadius: BorderRadius.circular(22), child: const SizedBox.square(dimension: 44, child: Icon(CupertinoIcons.plus, size: 18, color: Colors.white)))),
          ])],
        ]))),
        if (showSearch) ZenSearchSliver(controller: _query, hint: 'Find in ${g.name}', onChanged: (_) => setState(() {})),
        if (songs.isNotEmpty) ...[if (artist) SliverToBoxAdapter(child: _sectionTitle('Songs', () => DeviceScreen.openLocalCollection(context, DeviceCollection('songs:${g.key}', '${g.name} — Songs', g.items.where((i) => !i.track.isVideo).toList())))) else if (videos.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(17, 14, 17, 7), child: Text('Songs', style: AppTypography.sectionTitle.copyWith(color: Colors.white)))), SliverList.builder(itemCount: artist && q.isEmpty ? math.min(6, songs.length) : songs.length, itemBuilder: (ctx, i) => _localRow(ctx, songs, i))],
        if (albums.isNotEmpty) ...[SliverToBoxAdapter(child: _sectionTitle('Albums', () => Navigator.of(context).push(ZenPageRoute<void>(builder: (_) => _OfflineGroupList(title: 'Albums', groups: allAlbums))))), SliverToBoxAdapter(child: _groupShelf(context, albums, artist: false))],
        if (videos.isNotEmpty) ...[if (artist) SliverToBoxAdapter(child: _sectionTitle('Videos', () => DeviceScreen.openLocalCollection(context, DeviceCollection('videos:${g.key}', '${g.name} — Videos', g.items.where((i) => i.track.isVideo).toList())))) else if (songs.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(17, 14, 17, 7), child: Text('Videos', style: AppTypography.sectionTitle.copyWith(color: Colors.white)))), SliverList.builder(itemCount: artist && q.isEmpty ? math.min(6, videos.length) : videos.length, itemBuilder: (ctx, i) => _localRow(ctx, videos, i))],
        if (g.items.isEmpty) const SliverToBoxAdapter(child: _DeviceEmptyState(icon: CupertinoIcons.music_note, title: 'No tracks yet', message: 'Available device media will appear here.'))
        else if (songs.isEmpty && videos.isEmpty && albums.isEmpty && q.isNotEmpty) SliverToBoxAdapter(child: _DeviceEmptyState(icon: CupertinoIcons.search, title: 'No Matches', message: 'Nothing in ${g.name} matches “${_query.text.trim()}”.')),
        SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 148)),
      ])),
      Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(title: g.name, showBack: true, showProfile: false, scrollController: _scroll, revealOffset: 210, height: 32, topPadding: brandedRootHeaderTop(context), onBack: () => Navigator.maybePop(context))),
    ]));
  });
}
class _OfflineGroupList extends StatefulWidget {
  const _OfflineGroupList({required this.title, required this.groups}); final String title; final List<DeviceCollection> groups;
  @override State<_OfflineGroupList> createState() => _OfflineGroupListState();
}
class _OfflineGroupListState extends State<_OfflineGroupList> {
  final _query = TextEditingController();
  @override void dispose() { _query.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final q = DeviceMediaService.keyOf(_query.text);
    final filtered = q.isEmpty ? widget.groups : widget.groups.where((g) => DeviceMediaService.keyOf('${g.name} ${g.subtitle}').contains(q)).toList();
    return Scaffold(backgroundColor: Colors.black, body: SafeArea(child: Column(children: [
      Row(children: [IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(CupertinoIcons.chevron_back, color: Colors.white)), Expanded(child: Text(widget.title, style: AppTypography.sectionTitle.copyWith(color: Colors.white)))]),
      Padding(padding: const EdgeInsets.fromLTRB(17, 4, 17, 8), child: ZenSearchField(controller: _query, placeholder: 'Find in ${widget.title}', onChanged: (_) => setState(() {}), onClear: () => setState(() {}))),
      Expanded(child: filtered.isEmpty
        ? _DeviceEmptyState(icon: CupertinoIcons.search, title: 'No Matches', message: 'Nothing in ${widget.title} matches “${_query.text.trim()}”.')
        : ListView.builder(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, itemCount: filtered.length, itemBuilder: (ctx, i) => _groupRow(ctx, filtered[i]))),
    ])));
  }
}
