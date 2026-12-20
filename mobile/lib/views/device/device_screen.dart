import '../../services/media_router.dart';
import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/tokens/app_typography.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/sleep_timer_sheet.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_search_field.dart';
import '../../design_system/zen.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/device_media_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../design_system/widgets/monogram_avatar.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../details/release_page_motion.dart';
import '../shell_screen.dart' show ShellNavigationScope;

part 'offline_editorial.dart';

const _rose = AppColors.crimson;
const _sub = Color(0x99EBEBF5);
const _hair = Color(0x1EFFFFFF);

enum _DeviceSort {
  recent('Recently Added'),
  title('Title'),
  artist('Artist'),
  duration('Duration'),
  size('File Size');

  const _DeviceSort(this.label);
  final String label;
}

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});

  /// Starts a 100% offline mix strictly from available device songs/videos.
  static void startOfflineSmartQueue(BuildContext context, Track seed) {
    HapticFeedback.lightImpact();
    if (!seed.isLocal) return;
    final queue = DeviceMediaService.instance.buildSmartQueue(
      seed,
      isVideo: seed.isVideo,
    );
    final ctx = PlaybackContext(
      type: PlaybackContextType.library,
      id: 'device_smart_${seed.id}',
      tracks: queue,
      startTrack: queue.first,
    );
    context.read<PlayerState>().setQueue(
      queue,
      startIndex: 0,
      shuffle: false,
      collectionLocked: true,
      context: ctx,
    );
  }

  static Duration _sheetDur(BuildContext context, int ms) =>
      SettingsState.instance.reduceMotion ||
              MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Duration(milliseconds: ms);

  static Future<T?> _showOfflineSheet<T>(
    BuildContext context,
    Widget child,
  ) {
    if (SettingsState.instance.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
    return DockVisibility.runModal<T?>(
      () => showModalBottomSheet<T>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        enableDrag: true,
        sheetAnimationStyle: AnimationStyle(
          duration: _sheetDur(context, 260),
          reverseDuration: _sheetDur(context, 200),
        ),
        builder: (_) => child,
      ),
    );
  }

  /// Opens the isolated offline-only playlist picker (shows only device playlists).
  static Future<void> showOfflineAddToPlaylistSheet(BuildContext context, Track t) async {
    final result = await _showOfflineSheet<({String? id, bool createNew})>(
      context,
      _OfflineAddToPlaylistSheet(track: t),
    );
    if (!context.mounted || result == null) return;
    if (result.createNew) {
      await showCreateOfflinePlaylistSheet(context, initialTrackIds: [t.id]);
    } else if (result.id != null) {
      DeviceMediaService.instance.addTrackToPlaylist(result.id!, t.id);
    }
  }

  /// Creates an offline playlist strictly from available device tracks.
  static Future<void> showCreateOfflinePlaylistSheet(
    BuildContext context, {
    List<String>? initialTrackIds,
  }) async {
    await _showOfflineSheet<void>(
      context,
      _CreateOfflinePlaylistSheet(initialTrackIds: initialTrackIds),
    );
  }

  /// 100% isolated offline three-dot sheet: zero internet, zero online-only
  /// actions. Artist and album navigation stays inside the local index.
  static Future<void> showOfflineTrackMenu(
    BuildContext context,
    Track track, {
    DeviceMediaItem? item,
    String? playbackQuality,
    VoidCallback? onRemoveFromPlaylist,
    Offset? anchor,
    bool showHeader = true,
  }) {
    HapticFeedback.selectionClick();
    final player = context.read<PlayerState>();
    final svc = DeviceMediaService.instance;
    final resolvedItem = item ?? svc.findItemById(track.id);
    final isFav = svc.isFavorite(track.id);

    final durMin = track.durationSeconds ~/ 60;
    final durSec = (track.durationSeconds % 60).toString().padLeft(2, '0');
    final metaParts = <String>[
      if (playbackQuality != null) 'Playback quality · $playbackQuality',
      track.artist,
      '$durMin:$durSec',
      if (resolvedItem != null)
        '${(resolvedItem.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
      if (resolvedItem != null && resolvedItem.folder.trim().isNotEmpty)
        resolvedItem.folder.trim(),
    ];

    return ZenDropdown.show<void>(
      context: context,
      title: track.title,
      anchor: anchor,
      showHeader: showHeader || playbackQuality != null,
      coverUrl: track.coverUrl,
      isVideoCover: track.isVideo,
      subtitle: track.artist,
      previewDetail:[if(track.album.isNotEmpty)track.album,?track.year,?playbackQuality, ...metaParts.skip(playbackQuality==null?1:2)].join(' · '),
      onPreviewTap:()=>MediaRouter.openForTrack(context,track),
      items: [
        ZenDropdownItem(
          title: 'Play Now',
          icon: CupertinoIcons.play_fill,
          onTap: () =>
              player.setQueue([track], startIndex: 0, shuffle: false, collectionLocked: true),
        ),
        if (player.currentTrack?.isLocal == true) ZenDropdownItem(
          title: 'Play Next',
          icon: CupertinoIcons.text_badge_plus,
          onTap: () => player.playNext(track),
        ),
        if (player.currentTrack?.isLocal == true) ZenDropdownItem(
          title: 'Add to Queue',
          icon: CupertinoIcons.list_bullet_below_rectangle,
          onTap: () => player.playLast(track),
        ),
        ZenDropdownItem(
          title: isFav
              ? 'Unfavourite'
              : 'Favourite',
          icon: isFav ? CupertinoIcons.star_fill : CupertinoIcons.star,
          onTap: () => svc.toggleFavorite(track.id),
        ),
        ZenDropdownItem(
          title: 'Add to Playlist',
          icon: CupertinoIcons.music_note_list,
          onTap: () => showOfflineAddToPlaylistSheet(context, track),
        ),
        if (svc.artistsFor(track).isNotEmpty) ZenDropdownItem(title: 'Go to Artist', icon: CupertinoIcons.person_crop_circle, onTap: () => showLocalNavigation(context, track, showAlbum: false)),
        if (svc.albumFor(track) != null) ZenDropdownItem(title: 'Go to Album', icon: CupertinoIcons.music_albums, onTap: () => openLocalCollection(context, svc.albumFor(track)!)),
        ZenDropdownItem(
          title: 'Start Offline Mix',
          icon: CupertinoIcons.sparkles,
          onTap: () => startOfflineSmartQueue(context, track),
        ),
        ZenDropdownItem(
          title: 'Sleep Timer',
          icon: CupertinoIcons.moon_zzz,
          onTap: () => SleepTimerSheet.show(context),
        ),
        if (onRemoveFromPlaylist != null)
          ZenDropdownItem(
            title: 'Remove from Playlist',
            icon: CupertinoIcons.trash,
            isDestructive: true,
            onTap: onRemoveFromPlaylist,
          ),
      ],
    );
  }

  static void openLocalCollection(BuildContext context, DeviceCollection group, {bool fromPlayer = false}) {
    final page = _OfflineCollectionPage(group: group);
    if (fromPlayer && ShellNavigationScope.openPage(context, page)) return;
    Navigator.of(context).push(ZenPageRoute<void>(builder: (_) => page));
  }
  static Future<void> showLocalNavigation(
    BuildContext context,
    Track track, {
    bool showAlbum = true,
    bool fromPlayer = false,
    VoidCallback? beforeOpen,
  }) async {
    final svc = DeviceMediaService.instance;
    final artists = svc.artistsFor(track);
    final album = showAlbum ? svc.albumFor(track) : null;
    final groups = [...artists, ?album];
    if (groups.isEmpty) return;

    if (groups.length == 1 && !showAlbum) {
      beforeOpen?.call();
      openLocalCollection(context, groups.first, fromPlayer: fromPlayer);
      return;
    }

    final chosen = await _showOfflineSheet<int>(
      context,
      _OfflineSheetFrame(
        title: showAlbum ? 'Go to' : 'Artists',
        body: (c, fg, maxBodyHeight) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(140.0, maxBodyHeight - 64),
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: _offlineSheetGroup(fg, [
                    for (var i = 0; i < groups.length; i++)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(c).pop(i);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: fg.withValues(alpha: .08),
                                  borderRadius: BorderRadius.circular(
                                    groups[i].key.startsWith('artist:')
                                        ? 21
                                        : 8,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  groups[i].key.startsWith('artist:')
                                      ? CupertinoIcons.person_crop_circle
                                      : CupertinoIcons.music_albums,
                                  color: _rose,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      groups[i].name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _offlineSheetText(
                                        fg,
                                        14.5,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      groups[i].key.startsWith('artist:')
                                          ? '${groups[i].songCount} songs · ${groups[i].videoCount} videos'
                                          : 'Album · ${groups[i].songCount} songs',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _offlineSheetText(
                                        fg.withValues(alpha: .60),
                                        12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 13,
                                color: fg.withValues(alpha: .55),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 14),
            _offlineSheetPill(
              c,
              fg,
              'Cancel',
              () => Navigator.of(c).pop(),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted ||
        chosen == null ||
        chosen < 0 ||
        chosen >= groups.length) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      beforeOpen?.call();
      openLocalCollection(context, groups[chosen], fromPlayer: fromPlayer);
    });
  }

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  final ScrollController _sc = ScrollController();
  final TextEditingController _query = TextEditingController();
  int _tabIndex = -1; // For You, songs, videos, playlists, artists, albums, folders
  _DeviceSort _sort = _DeviceSort.recent;
  String? _selectedFolder;
  DevicePlaylist? _openPlaylist;
  bool _openFavorites = false;
  bool _tabInitDone = false;
  bool _searchOpen = false;
  List<DeviceMediaItem>? _lastRaw;
  List<DeviceMediaItem> _lastFiltered = const [];
  String _lastFilterKey = '';
  void _selectTab(int index) {
    if (_tabIndex == index && !_openFavorites && _openPlaylist == null && !_searchOpen) return;
    FocusScope.of(context).unfocus();
    setState(() { _tabIndex = index; _selectedFolder = null; _openFavorites = false; _openPlaylist = null; _searchOpen = false; _query.clear(); });
    if (_sc.hasClients) _sc.jumpTo(0);
  }
  void _openPlaylistFromHome(DevicePlaylist playlist) {
    _selectTab(2);
    setState(() => _openPlaylist = playlist);
  }
  void _showSearch() {
    if (_searchOpen) FocusScope.of(context).unfocus();
    setState(() { _searchOpen = !_searchOpen; _query.clear(); });
    if (_sc.hasClients) _sc.jumpTo(0);
  }



  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = DockActiveTabScope.isActiveOf(context);
    if (active && !_tabInitDone) {
      _tabInitDone = true;
      _initScan();
    }
  }

  Future<void> _initScan() async {
    final svc = DeviceMediaService.instance;
    final hasPerm = await svc.checkPermission();
    if (hasPerm) {
      await svc.scan();
    } else {
      await svc.requestPermissionAndScan();
    }
  }

  @override
  void dispose() {
    _sc.dispose();
    _query.dispose();
    super.dispose();
  }

  List<DeviceMediaItem> _filterAndSort(List<DeviceMediaItem> items) {
    final minSec = DeviceMediaService.instance.minDurationSec;
    final q = _query.text.trim().toLowerCase();
    final key = '$minSec|$_selectedFolder|$q|$_sort';
    if (identical(items, _lastRaw) && key == _lastFilterKey) return _lastFiltered;
    var list = items.where((i) {
      if (minSec > 0 && i.track.durationSeconds < minSec) return false;
      if (_selectedFolder != null &&
          _selectedFolder!.isNotEmpty &&
          i.folder != _selectedFolder) {
        return false;
      }
      if (q.isEmpty) return true;
      return DeviceMediaService.instance.matches(i, q);
    }).toList();

    switch (_sort) {
      case _DeviceSort.recent:
        list.sort((a, b) => b.dateAddedSec.compareTo(a.dateAddedSec));
      case _DeviceSort.title:
        list.sort(
          (a, b) => a.track.title.toLowerCase().compareTo(
            b.track.title.toLowerCase(),
          ),
        );
      case _DeviceSort.artist:
        list.sort(
          (a, b) => a.track.artist.toLowerCase().compareTo(
            b.track.artist.toLowerCase(),
          ),
        );
      case _DeviceSort.duration:
        list.sort(
          (a, b) => b.track.durationSeconds.compareTo(a.track.durationSeconds),
        );
      case _DeviceSort.size:
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
    }
    _lastRaw = items; _lastFilterKey = key; _lastFiltered = list;
    return list;
  }

  void _startSmartQueue(Track seed) =>
      DeviceScreen.startOfflineSmartQueue(context, seed);

  void _playList(List<Track> tracks, int index) {
    if (tracks.isEmpty) return;
    HapticFeedback.lightImpact();
    final startIdx = index.clamp(0, tracks.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.library,
      id: 'device',
      tracks: tracks,
      startTrack: tracks[startIdx],
    );
    context.read<PlayerState>().setQueue(
      tracks,
      startIndex: startIdx,
      collectionLocked: true,
      shuffle: false,
      context: ctx,
    );
  }

  void _shuffleList(List<Track> tracks) {
    if (tracks.isEmpty) return;
    HapticFeedback.lightImpact();
    final ctx = PlaybackContext(
      type: PlaybackContextType.library,
      id: 'device',
      tracks: tracks,
      startTrack: tracks.first,
    );
    context.read<PlayerState>().setQueue(
      tracks,
      startIndex: 0,
      shuffle: true,
      collectionLocked: true,
      context: ctx,
    );
  }

  void _openSortSheet({Offset? anchor}) {
    ZenDropdown.showSortMenu<_DeviceSort>(context: context, title: 'Sort By',
      anchor: anchor, options: [for (final s in _DeviceSort.values) (value: s, label: s.label, icon: CupertinoIcons.sort_down)],
      selected: _sort, onSelected: (value) => setState(() => _sort = value));
  }

  void _openOptionsSheet(List<DeviceMediaItem> rawItems) {
    HapticFeedback.selectionClick();
    final svc = DeviceMediaService.instance;
    final folders =
        rawItems
            .map((e) => e.folder.trim())
            .where((f) => f.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    ZenDropdown.show<void>(
      context: context,
      title: 'Offline Options',
      showHeader: false,
      autoFloating: true,
      subtitle: 'Strictly isolated to your device media',
      items: [
        ZenDropdownItem(
          title: svc.minDurationSec == 0
              ? 'Exclude Short Tracks: Off'
              : 'Exclude Under ${svc.minDurationSec}s',
          icon: CupertinoIcons.timer,
          onTap: _openDurationFilterSheet,
        ),
        ZenDropdownItem(
          title: _selectedFolder == null
              ? 'Folder Filter: All Folders'
              : 'Folder: $_selectedFolder',
          icon: CupertinoIcons.folder,
          onTap: () => _openFolderFilterSheet(folders),
        ),
        if (rawItems.isNotEmpty)
          ZenDropdownItem(
            title: 'Start Smart Queue',
            icon: CupertinoIcons.sparkles,
            onTap: () => _startSmartQueue(rawItems.first.track),
          ),
      ],
    );
  }

  void _openDurationFilterSheet() {
    final svc = DeviceMediaService.instance;
    ZenDropdown.show<void>(
      context: context,
      title: 'Exclude Short Tracks',
      compact: true,
      subtitle: 'Hide ringtones, clips, and short audio',
      items: [
        for (final opt in const [
          (0, 'Show All Tracks'),
          (10, 'Exclude under 10 sec'),
          (30, 'Exclude under 30 sec'),
          (60, 'Exclude under 60 sec'),
        ])
          ZenDropdownItem(
            title: opt.$2,
            isSelected: svc.minDurationSec == opt.$1,
            icon: svc.minDurationSec == opt.$1
                ? CupertinoIcons.checkmark_alt
                : CupertinoIcons.timer,
            onTap: () => svc.setMinDurationSec(opt.$1),
          ),
      ],
    );
  }

  void _openFolderFilterSheet(List<String> folders) {
    ZenDropdown.show<void>(
      context: context,
      title: 'Filter by Folder',
      compact: true,
      items: [
        ZenDropdownItem(
          title: 'All Folders',
          isSelected: _selectedFolder == null,
          icon: _selectedFolder == null
              ? CupertinoIcons.checkmark_alt
              : CupertinoIcons.folder,
          onTap: () => setState(() => _selectedFolder = null),
        ),
        for (final f in folders.take(25))
          ZenDropdownItem(
            title: f,
            isSelected: _selectedFolder == f,
            icon: _selectedFolder == f
                ? CupertinoIcons.checkmark_alt
                : CupertinoIcons.folder,
            onTap: () => setState(() => _selectedFolder = f),
          ),
      ],
    );
  }

  Future<void> _showCreatePlaylistDialog({List<String>? initialTrackIds}) =>
      DeviceScreen.showCreateOfflinePlaylistSheet(
        context,
        initialTrackIds: initialTrackIds,
      );

  void _openTrackMenu(DeviceMediaItem item, {Offset? anchor}) =>
      DeviceScreen.showOfflineTrackMenu(context, item.track, item: item, anchor: anchor);

  String _formatDuration(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomPad = mq.padding.bottom + 148;

    return ListenableBuilder(
      listenable: DeviceMediaService.instance,
      builder: (ctx, _) {
        final svc = DeviceMediaService.instance;
        final rawCurrent = _tabIndex == 0 ? svc.songs : svc.videos;
        final filtered = _tabIndex >= 0 && _tabIndex < 2
            ? _filterAndSort(rawCurrent)
            : const <DeviceMediaItem>[];
        final tracks = filtered.map((e) => e.track).toList();
        final tabPermOk = _tabIndex == 0
            ? svc.hasAudioPermission
            : (_tabIndex == 1 ? svc.hasVideoPermission : svc.hasPermission);
        final showStickySearch =
            _searchOpen ||
            _tabIndex == 3 ||
            _tabIndex == 4 ||
            _tabIndex == 5 ||
            (_tabIndex >= 0 &&
                _tabIndex < 2 &&
                tabPermOk &&
                rawCurrent.isNotEmpty);
        final searchPlaceholder = (_searchOpen || _tabIndex >= 3)
            ? 'Find on this device'
            : (_tabIndex == 0
                ? 'Find in Offline Songs'
                : 'Find in Offline Videos');

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                Positioned.fill(
                  top: brandedRootHeaderExtent(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const BrandedPageTitle(title: 'Radio'),
                      _editorialTabs(),
                      if (showStickySearch)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
                          child: ZenSearchField(
                            controller: _query,
                            autofocus: _searchOpen,
                            placeholder: searchPlaceholder,
                            onChanged: (_) => setState(() {}),
                            onClear: () => setState(() {}),
                          ),
                        ),
                      Expanded(
                        child: CustomScrollView(
                          controller: _sc,
                          // ignore: deprecated_member_use
                          cacheExtent: 0,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          slivers: [
                            CupertinoSliverRefreshControl(
                              onRefresh: () async {
                                HapticFeedback.lightImpact();
                                if (tabPermOk) {
                                  await svc.scan(force: true);
                                } else {
                                  await svc.requestPermissionAndScan(
                                    force: true,
                                  );
                                }
                              },
                            ),
                    if (_searchOpen && _query.text.trim().isNotEmpty) ...[
                      ..._offlineSearch(svc),
                    ] else if (_tabIndex == -1) ...[
                      ..._editorialHome(svc),
                    ] else if (_tabIndex >= 3) ...[
                      ..._collectionIndex(svc),
                    ] else if (_tabIndex == 2) ...[
                      ..._buildPlaylistsSlivers(svc),
                    ] else if (!tabPermOk && svc.permissionChecked)
                      SliverToBoxAdapter(
                        child: _DeviceEmptyState(
                          icon: _tabIndex == 1
                              ? CupertinoIcons.play_rectangle_fill
                              : CupertinoIcons.waveform_circle_fill,
                          title: _tabIndex == 1
                              ? 'Allow Video Access'
                              : 'Access Offline Media',
                          message:
                              svc.error ??
                              (_tabIndex == 1
                                  ? 'Allow Zenify to read local videos stored on your phone.'
                                  : 'Allow Zenify to read local songs and videos stored on your phone so you can play them here.'),
                          actionLabel: 'Allow Access',
                          onAction: () =>
                              svc.requestPermissionAndScan(force: true),
                          secondaryLabel: svc.error != null
                              ? 'Open Settings'
                              : null,
                          onSecondary: svc.error != null
                              ? svc.openAppSettings
                              : null,
                        ),
                      )
                    else if (svc.loading && rawCurrent.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 72),
                          child: Center(
                            child: CupertinoActivityIndicator(radius: 13),
                          ),
                        ),
                      )
                    else if (filtered.isEmpty)
                      SliverToBoxAdapter(
                        child: _DeviceEmptyState(
                          icon: rawCurrent.isEmpty
                              ? (_tabIndex == 0
                                    ? CupertinoIcons.music_note_2
                                    : CupertinoIcons.play_rectangle)
                              : Icons.search_off_rounded,
                          title: rawCurrent.isEmpty
                              ? (_tabIndex == 0
                                    ? 'No Offline Songs'
                                    : 'No Offline Videos')
                              : 'No Results',
                          message: rawCurrent.isEmpty
                              ? (_tabIndex == 0
                                    ? 'Audio files stored on your phone will appear here.'
                                    : 'Video files stored on your phone will appear here.')
                              : 'Nothing in Offline ${_tabIndex == 0 ? "Songs" : "Videos"} matches “${_query.text.trim()}”.',
                        ),
                      )
                    else ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: ZenPlayButton(
                                      height: 48,
                                      onTap: () => _playList(tracks, 0),
                                      label: 'Play',
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: ZenShuffleButton(
                                      height: 48,
                                      onTap: () => _shuffleList(tracks),
                                      label: 'Shuffle',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Builder(builder: (sortContext) => PressableScale(
                                    onTap: () => _openSortSheet(anchor: ZenDropdown.anchorOf(sortContext)),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _sort.label,
                                            style: AppTypography.headline
                                                .copyWith(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: _rose,
                                                ),
                                          ),
                                          const SizedBox(width: 2),
                                          const Icon(
                                            CupertinoIcons.arrow_up_arrow_down,
                                            size: 18,
                                            color: _rose,
                                          ),
                                        ],
                                      ),
                                    ),
                                  )),
                                  const Spacer(),
                                  PressableScale(
                                    onTap: () => _openOptionsSheet(rawCurrent),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                        horizontal: 4,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            CupertinoIcons.slider_horizontal_3,
                                            size: 16,
                                            color: _rose,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            svc.minDurationSec > 0
                                                ? '>${svc.minDurationSec}s'
                                                : 'Filters',
                                            style: AppTypography.headline
                                                .copyWith(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: _rose,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverList(
                        delegate: SliverChildBuilderDelegate((ctx, i) {
                          final item = filtered[i];
                          final t = item.track;
                          return _DeviceTrackRow(
                            track: t,
                            durationLabel: _formatDuration(t.durationSeconds),
                            hairline: _hair,
                            onTap: () => _playList(tracks, i),
                            onLongPress: () => _openTrackMenu(item),
                            onMenuTap: (anchor) => _openTrackMenu(item, anchor: anchor),
                          );
                        }, childCount: filtered.length),
                      ),
                    ],
                    SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                          ],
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
                    title: 'Radio',
                    brandedRoot: true,
                    showBack: false,
                    isDockPage: true,
                    scrollController: _sc,
                    height: rootPageUnit(context, 32),
                    topPadding: brandedRootHeaderTop(context),
                    horizontalMargin: rootPageUnit(context, 17),
                    showProfile: false,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Tooltip(message: 'Search device music', child: DynamicIslandActionButton(
                          icon: _searchOpen ? CupertinoIcons.xmark : CupertinoIcons.search,
                          size: rootPageUnit(context, 32), iconSize: rootPageUnit(context, 17), onTap: _showSearch,
                        )),
                        SizedBox(width: rootPageUnit(context, 10)),
                        Tooltip(
                          message: 'Offline options',
                          child: DynamicIslandActionButton(
                            icon: CupertinoIcons.ellipsis_vertical,
                            size: rootPageUnit(context, 32),
                            iconSize: rootPageUnit(context, 18),
                            onTap: () =>
                                _openOfflineHeaderMenu(context, svc, tabPermOk),
                          ),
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

  Future<void> _openOfflineHeaderMenu(
    BuildContext context,
    DeviceMediaService svc,
    bool tabPermOk,
  ) async {
    await ZenDropdown.show<void>(context: context, compact: true, autoFloating: true, showHeader: false, items: [
      ZenDropdownItem(title: 'Rescan Device', icon: CupertinoIcons.arrow_clockwise, onTap: () => svc.hasPermission ? svc.scan(force: true) : svc.requestPermissionAndScan(force: true)),
      ZenDropdownItem(title: 'Filters', icon: CupertinoIcons.slider_horizontal_3, onTap: () => _openOptionsSheet([...svc.songs, ...svc.videos])),
      ZenDropdownItem(title: 'New Playlist', icon: CupertinoIcons.music_note_list, onTap: () => _showCreatePlaylistDialog()),
      ZenDropdownItem(title: 'Storage Permissions', icon: CupertinoIcons.gear, onTap: svc.openAppSettings),
    ]);
  }

  List<Widget> _buildPlaylistsSlivers(DeviceMediaService svc) {
    if (_openFavorites) {
      final favTracks = svc.favoriteTracks;
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PressableScale(
                  onTap: () => setState(() => _openFavorites = false),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(CupertinoIcons.back, color: _rose, size: 18),
                      const SizedBox(width: 4),
                      Text(
                        'All Playlists',
                        style: AppTypography.headline.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _rose,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Offline Favorites',
                  style: AppTypography.headline.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${favTracks.length} ${favTracks.length == 1 ? "track" : "tracks"} · Device Only',
                  style: AppTypography.headline.copyWith(
                    fontSize: 13,
                    color: _sub,
                  ),
                ),
                const SizedBox(height: 12),
                if (favTracks.isNotEmpty)
                  Row(
                    children: [
                      Expanded(
                        child: ZenPlayButton(
                          height: 46,
                          onTap: () => _playList(favTracks, 0),
                          label: 'Play',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ZenShuffleButton(
                          height: 46,
                          onTap: () => _shuffleList(favTracks),
                          label: 'Shuffle',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (favTracks.isEmpty)
          const SliverToBoxAdapter(
            child: _DeviceEmptyState(
              icon: CupertinoIcons.star,
              title: 'No Offline Favorites',
              message:
                  'Tap ••• on any offline song or video and choose “Add to Offline Favorites”.',
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate((ctx, i) {
              final t = favTracks[i];
              return _DeviceTrackRow(
                track: t,
                durationLabel: _formatDuration(t.durationSeconds),
                hairline: _hair,
                onTap: () => _playList(favTracks, i),
                onLongPress: () => DeviceScreen.showOfflineTrackMenu(ctx, t),
                onMenuTap: (anchor) => DeviceScreen.showOfflineTrackMenu(ctx, t, anchor: anchor),
              );
            }, childCount: favTracks.length),
          ),
      ];
    }

    final open = _openPlaylist == null
        ? null
        : svc.playlists.where((p) => p.id == _openPlaylist!.id).firstOrNull;
    if (open != null) {
      final plTracks = svc.resolvePlaylistTracks(open);
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PressableScale(
                  onTap: () => setState(() => _openPlaylist = null),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(CupertinoIcons.back, color: _rose, size: 18),
                      const SizedBox(width: 4),
                      Text(
                        'All Playlists',
                        style: AppTypography.headline.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _rose,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  open.name,
                  style: AppTypography.headline.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                if (plTracks.isNotEmpty)
                  Row(
                    children: [
                      Expanded(
                        child: ZenPlayButton(
                          height: 46,
                          onTap: () => _playList(plTracks, 0),
                          label: 'Play',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ZenShuffleButton(
                          height: 46,
                          onTap: () => _shuffleList(plTracks),
                          label: 'Shuffle',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (plTracks.isEmpty)
          const SliverToBoxAdapter(
            child: _DeviceEmptyState(
              icon: CupertinoIcons.music_note_list,
              title: 'Empty Playlist',
              message:
                  'Add available device songs from the Songs or Videos tab.',
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate((ctx, i) {
              final t = plTracks[i];
              return _DeviceTrackRow(
                track: t,
                durationLabel: _formatDuration(t.durationSeconds),
                hairline: _hair,
                onTap: () => _playList(plTracks, i),
                onLongPress: () => DeviceScreen.showOfflineTrackMenu(ctx, t, onRemoveFromPlaylist: () => svc.removeTrackFromPlaylist(open.id, t.id)),
                onMenuTap: (anchor) => DeviceScreen.showOfflineTrackMenu(
                  ctx,
                  t,
                  anchor: anchor,
                  onRemoveFromPlaylist: () =>
                      svc.removeTrackFromPlaylist(open.id, t.id),
                ),
              );
            }, childCount: plTracks.length),
          ),
      ];
    }

    final favCount = svc.favoriteCount;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: PressableScale(
            onTap: () => _showCreatePlaylistDialog(),
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _hair),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(CupertinoIcons.plus, color: _rose, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Create Offline Playlist',
                    style: AppTypography.headline.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _rose,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      // Isolated Offline Favorites Card (matching Library Favourite Songs card)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: PressableScale(
            scale: 0.98,
            onTap: () => setState(() => _openFavorites = true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _hair),
              ),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: const Color(0xFF28282B),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      CupertinoIcons.star_fill,
                      color: _rose,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Offline Favorites',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$favCount ${favCount == 1 ? "track" : "tracks"} · Device Only',
                          style: const TextStyle(color: _sub, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    CupertinoIcons.chevron_forward,
                    color: _sub,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (svc.playlists.isEmpty)
        const SliverToBoxAdapter(
          child: _DeviceEmptyState(
            icon: CupertinoIcons.music_note_list,
            title: 'No Offline Playlists',
            message:
                'Create playlists using only the songs available on your phone.',
          ),
        )
      else
        SliverList(
          delegate: SliverChildBuilderDelegate((ctx, i) {
            final pl = svc.playlists[i];
            final plTracks = svc.resolvePlaylistTracks(pl);
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 4,
              ),
              onTap: () => setState(() => _openPlaylist = pl),
              leading: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(CupertinoIcons.music_note_list, color: _rose),
              ),
              title: Text(
                pl.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '${plTracks.length} ${plTracks.length == 1 ? "track" : "tracks"} · Device Only',
                style: const TextStyle(color: _sub, fontSize: 13),
              ),
              trailing: IconButton(
                icon: const Icon(CupertinoIcons.trash, color: _sub, size: 18),
                onPressed: () => svc.deletePlaylist(pl.id),
              ),
            );
          }, childCount: svc.playlists.length),
        ),
    ];
  }
}

class _DeviceTrackRow extends StatelessWidget {
  const _DeviceTrackRow({
    super.key,
    required this.track,
    required this.durationLabel,
    required this.hairline,
    required this.onTap,
    required this.onLongPress,
    required this.onMenuTap,
  });

  final Track track;
  final String durationLabel;
  final Color hairline;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueChanged<Offset?> onMenuTap;

  @override
  Widget build(BuildContext context) {
    return Selector<PlayerState, ({bool active, bool playing})>(
      selector: (_, p) => (active: p.currentTrack?.id == track.id, playing: p.currentTrack?.id == track.id && p.isPlaying),
      builder: (context, s, _) {
        final active = s.active;
        final artW = track.isVideo ? 99.6 : 56.0;
        return RepaintBoundary(
          child: PressableScale(
            scale: 0.985,
            onTap: onTap,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: onLongPress,
              child: Padding(
                padding: const EdgeInsets.only(left: 20, right: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: artW,
                      height: 56,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              color: Colors.white.withValues(alpha: 0.06),
                              child: _LocalArtwork(track: track, width: artW, height: 56),
                            ),
                          ),
                          if (active)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                color: Colors.black.withValues(alpha: 0.50),
                                alignment: Alignment.center,
                                child: EqualizerBars(
                                  isPlaying: s.playing,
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
                        constraints: const BoxConstraints(minHeight: 72),
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: hairline, width: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.rowTitle.copyWith(
                                      color: active
                                          ? AppColors.crimson
                                          : Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${track.artist} · $durationLabel',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.subtitle.copyWith(
                                      color: const Color(0x99EBEBF5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Builder(builder: (menuContext) => IconPressRipple(
                              child: IconButton(
                                style: IconButton.styleFrom(overlayColor: Colors.transparent),
                                onPressed: () => onMenuTap(ZenDropdown.anchorOf(menuContext)),
                                icon: const Icon(
                                  CupertinoIcons.ellipsis_vertical,
                                  color: Color(0x99EBEBF5),
                                  size: 20,
                                ),
                              ),
                            )),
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
}

class _DeviceEmptyState extends StatelessWidget {
  const _DeviceEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(icon, size: 29, color: _rose),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.sectionTitle.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(
              color: const Color(0x99EBEBF5),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            SizedBox(
              width: 190,
              child: ZenPlayButton(
                height: 44,
                label: actionLabel!,
                onTap: onAction!,
              ),
            ),
          ],
          if (secondaryLabel != null && onSecondary != null) ...[
            const SizedBox(height: 10),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              onPressed: onSecondary,
              child: Text(
                secondaryLabel!,
                style: AppTypography.headline.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.crimson,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

TextStyle _offlineSheetText(
  Color color,
  double size, {
  FontWeight weight = FontWeight.w400,
}) => TextStyle(
  fontFamily: 'SF Pro',
  color: color,
  fontSize: size,
  fontWeight: weight,
  letterSpacing: -.2,
);

Widget _offlineSheetGroup(Color fg, List<Widget> children) => Container(
  clipBehavior: Clip.antiAlias,
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(15),
    color: fg.withValues(alpha: .065),
    border: Border.all(color: fg.withValues(alpha: .07), width: .7),
  ),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (int i = 0; i < children.length; i++) ...[
        if (i > 0)
          Divider(
            height: 1,
            thickness: .5,
            indent: 13,
            endIndent: 13,
            color: fg.withValues(alpha: .09),
          ),
        children[i],
      ],
    ],
  ),
);

Widget _offlineSheetPill(
  BuildContext context,
  Color fg,
  String label,
  VoidCallback? onTap, {
  bool primary = false,
}) {
  final enabled = onTap != null;
  return Semantics(
    button: true,
    enabled: enabled,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : .38,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fg.withValues(alpha: primary ? .10 : .075),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: _offlineSheetText(
              primary ? _rose : fg,
              15,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ),
  );
}

class _OfflineSheetFrame extends StatelessWidget {
  const _OfflineSheetFrame({required this.title, required this.body});
  final String title;
  final Widget Function(BuildContext context, Color fg, double maxBodyHeight)
      body;

  @override
  Widget build(BuildContext context) {
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxHeight = math.min(
            constraints.maxHeight,
            screenHeight * .88,
          );
          final maxBodyHeight = math.max(160.0, maxHeight - 96);
          return SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Align(
              heightFactor: 1,
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: RepaintBoundary(
                  child: MediaActionSurface(
                    allowAdaptive: false,
                    maxHeight: maxHeight,
                    radius: BorderRadius.circular(29),
                    child: Builder(
                      builder: (c) {
                        final fg = MediaActionSurface.foregroundOf(c);
                        final content = body(c, fg, maxBodyHeight);
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: Container(
                                  width: 34,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: fg.withValues(alpha: .28),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: _offlineSheetText(
                                        fg,
                                        20,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => Navigator.of(c).pop(),
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: fg.withValues(alpha: .08),
                                      ),
                                      child: Icon(
                                        CupertinoIcons.xmark,
                                        size: 14,
                                        color: fg.withValues(alpha: .75),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Flexible(
                                child: reduce
                                    ? content
                                    : TweenAnimationBuilder<double>(
                                        tween: Tween(begin: 0, end: 1),
                                        duration: const Duration(
                                          milliseconds: 220,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        builder: (_, t, child) => Opacity(
                                          opacity: t,
                                          child: Transform.translate(
                                            offset: Offset(0, (1 - t) * 8),
                                            child: child,
                                          ),
                                        ),
                                        child: content,
                                      ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _OfflineAddToPlaylistSheet extends StatefulWidget {
  const _OfflineAddToPlaylistSheet({required this.track});
  final Track track;

  @override
  State<_OfflineAddToPlaylistSheet> createState() =>
      _OfflineAddToPlaylistSheetState();
}

class _OfflineAddToPlaylistSheetState
    extends State<_OfflineAddToPlaylistSheet> {
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final playlists = DeviceMediaService.instance.playlists;
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final scaleDur = reduce
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return _OfflineSheetFrame(
      title: 'Add to Offline Playlist',
      body: (c, fg, maxBodyHeight) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(
                  CupertinoIcons.music_note,
                  color: fg.withValues(alpha: .65),
                  size: 20,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _offlineSheetText(
                        fg,
                        15,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _offlineSheetText(
                        fg.withValues(alpha: .65),
                        12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: _offlineSheetGroup(fg, [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(c).pop((id: null, createNew: true));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            CupertinoIcons.add,
                            color: _rose,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            'New Offline Playlist…',
                            style: _offlineSheetText(
                              _rose,
                              14,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          CupertinoIcons.chevron_right,
                          size: 13,
                          color: fg.withValues(alpha: .58),
                        ),
                      ],
                    ),
                  ),
                ),
                for (final p in playlists)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedId = p.id);
                    },
                    child: Container(
                      color: _selectedId == p.id
                          ? fg.withValues(alpha: .075)
                          : Colors.transparent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: fg.withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              CupertinoIcons.music_note_list,
                              color: fg.withValues(alpha: .65),
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _offlineSheetText(
                                    _selectedId == p.id ? _rose : fg,
                                    14,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${p.trackIds.length} songs',
                                  style: _offlineSheetText(
                                    fg.withValues(alpha: .60),
                                    12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 21,
                            height: 21,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _selectedId == p.id
                                  ? _rose
                                  : Colors.transparent,
                              border: Border.all(
                                color: _selectedId == p.id
                                    ? _rose
                                    : fg.withValues(alpha: .25),
                                width: 1.2,
                              ),
                            ),
                            child: AnimatedScale(
                              duration: scaleDur,
                              curve: Curves.easeOutBack,
                              scale: _selectedId == p.id ? 1 : 0,
                              child: const Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 13,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _offlineSheetPill(
                  c,
                  fg,
                  'Cancel',
                  () => Navigator.of(c).pop(),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                flex: 2,
                child: _offlineSheetPill(
                  c,
                  fg,
                  'Add',
                  _selectedId == null
                      ? null
                      : () => Navigator.of(
                            c,
                          ).pop((id: _selectedId, createNew: false)),
                  primary: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CreateOfflinePlaylistSheet extends StatefulWidget {
  const _CreateOfflinePlaylistSheet({this.initialTrackIds});
  final List<String>? initialTrackIds;

  @override
  State<_CreateOfflinePlaylistSheet> createState() =>
      _CreateOfflinePlaylistSheetState();
}

class _CreateOfflinePlaylistSheetState
    extends State<_CreateOfflinePlaylistSheet> {
  final _nameCtrl = TextEditingController();
  final _focus = FocusNode();
  late final Set<String> _selected = <String>{...?widget.initialTrackIds};
  late final List<DeviceMediaItem> _available = [
    ...DeviceMediaService.instance.songs,
    ...DeviceMediaService.instance.videos,
  ];
  bool _autoFocused = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoFocused) return;
    _autoFocused = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    } else {
      void onStatus(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          anim.removeStatusListener(onStatus);
          if (mounted) _focus.requestFocus();
        }
      }
      anim.addStatusListener(onStatus);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _saving = true);
    await DeviceMediaService.instance.createPlaylist(
      _nameCtrl.text,
      _selected.toList(),
    );
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final scaleDur = reduce
        ? Duration.zero
        : const Duration(milliseconds: 200);

    return _OfflineSheetFrame(
      title: 'New Offline Playlist',
      body: (c, fg, maxBodyHeight) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 9, bottom: 7),
            child: Text(
              'Playlist name',
              style: _offlineSheetText(fg.withValues(alpha: .60), 12),
            ),
          ),
          _offlineSheetGroup(fg, [
            TextField(
              controller: _nameCtrl,
              focusNode: _focus,
              maxLength: 80,
              cursorColor: _rose,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              style: _offlineSheetText(fg, 15),
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'Playlist name',
                hintStyle: _offlineSheetText(fg.withValues(alpha: .45), 14),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 14,
                ),
                isDense: true,
                border: InputBorder.none,
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _nameCtrl,
                  builder: (_, value, _) => value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: 'Clear name',
                          onPressed: _nameCtrl.clear,
                          icon: Icon(
                            CupertinoIcons.xmark_circle_fill,
                            size: 18,
                            color: fg.withValues(alpha: .53),
                          ),
                        ),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 9, bottom: 7),
            child: Text(
              'Device tracks (${_selected.length} selected)',
              style: _offlineSheetText(fg.withValues(alpha: .60), 12),
            ),
          ),
          if (_available.isNotEmpty)
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(120.0, maxBodyHeight - 190),
                ),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    color: fg.withValues(alpha: .065),
                    border: Border.all(
                      color: fg.withValues(alpha: .07),
                      width: .7,
                    ),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: _available.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      thickness: .5,
                      indent: 13,
                      endIndent: 13,
                      color: fg.withValues(alpha: .09),
                    ),
                    itemBuilder: (_, i) {
                      final item = _available[i];
                      final checked = _selected.contains(item.track.id);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (checked) {
                              _selected.remove(item.track.id);
                            } else {
                              _selected.add(item.track.id);
                            }
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _offlineSheetText(
                                        checked ? _rose : fg,
                                        14,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.track.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _offlineSheetText(
                                        fg.withValues(alpha: .60),
                                        12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                width: 21,
                                height: 21,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: checked ? _rose : Colors.transparent,
                                  border: Border.all(
                                    color: checked
                                        ? _rose
                                        : fg.withValues(alpha: .25),
                                    width: 1.2,
                                  ),
                                ),
                                child: AnimatedScale(
                                  duration: scaleDur,
                                  curve: Curves.easeOutBack,
                                  scale: checked ? 1 : 0,
                                  child: const Icon(
                                    CupertinoIcons.checkmark_alt,
                                    size: 13,
                                    color: Colors.white,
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
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _offlineSheetPill(
                  c,
                  fg,
                  'Cancel',
                  () => Navigator.of(c).pop(),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                flex: 2,
                child: _offlineSheetPill(
                  c,
                  fg,
                  _saving ? 'Creating…' : 'Create',
                  _saving ? null : _submit,
                  primary: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
