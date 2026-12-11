import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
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
import '../../design_system/widgets/adaptive_menu_backdrop.dart';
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

  /// Opens the isolated offline-only playlist picker (shows only device playlists).
  static Future<void> showOfflineAddToPlaylistSheet(BuildContext context, Track t) async {
    final svc = DeviceMediaService.instance;
    final playlists = svc.playlists.toList();
    final choice = await ZenDropdown.showPicker<int>(context: context, options: [
      (value: -1, title: 'New Offline Playlist…', subtitle: null, coverUrl: null, icon: CupertinoIcons.add),
      for (var i = 0; i < playlists.length; i++)
        (value: i, title: playlists[i].name, subtitle: '${playlists[i].trackIds.length} songs',
          coverUrl: null, icon: playlists[i].trackIds.contains(t.id) ? CupertinoIcons.checkmark_alt : CupertinoIcons.music_note_list),
    ]);
    if (!context.mounted || choice == null) return;
    if (choice == -1) {
      await showCreateOfflinePlaylistSheet(context, initialTrackIds: [t.id]);
    } else if (choice >= 0 && choice < playlists.length) {
      svc.addTrackToPlaylist(playlists[choice].id, t.id);
    }
  }

  /// Creates an offline playlist strictly from available device tracks.
  static Future<void> showCreateOfflinePlaylistSheet(
    BuildContext context, {
    List<String>? initialTrackIds,
  }) async {
    final sample = await AdaptiveMenuBackdrop.capture();
    if (!context.mounted) return;
    final nameCtrl = TextEditingController();
    final svc = DeviceMediaService.instance;
    final available = [...svc.songs, ...svc.videos];
    final selected = <String>{...?initialTrackIds};
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final screenH = MediaQuery.sizeOf(ctx).height;
          final topPad = MediaQuery.paddingOf(ctx).top;
          final maxH = math.max(220.0, screenH - bottomInset - topPad - 48);
          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: AdaptiveMenuBackdrop(sample: sample, child: MediaActionSurface(child: Builder(builder: (surfaceContext) {
            final fg = MediaActionSurface.foregroundOf(surfaceContext);
            return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(screenH * 0.72, math.min(520.0, maxH)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'New Offline Playlist',
                    style: AppTypography.headline.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: .09),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: TextField(
                      controller: nameCtrl,
                      style: AppTypography.headline.copyWith(
                        fontSize: 15,
                        color: fg,
                      ),
                      cursorColor: AppColors.crimson,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Playlist name',
                        hintStyle: AppTypography.headline.copyWith(
                          fontSize: 15,
                          color: fg.withValues(alpha: .65),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Select from device tracks (${selected.length} selected)',
                    style: AppTypography.headline.copyWith(
                      fontSize: 13,
                      color: fg.withValues(alpha: .65),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: available.length,
                      itemBuilder: (_, i) {
                        final item = available[i];
                        final checked = selected.contains(item.track.id);
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          onTap: () => setSheetState(() {
                            if (checked) {
                              selected.remove(item.track.id);
                            } else {
                              selected.add(item.track.id);
                            }
                          }),
                          leading: Icon(
                            checked
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.circle,
                            color: checked
                                ? AppColors.crimson
                                : fg.withValues(alpha: .65),
                            size: 22,
                          ),
                          title: Text(
                            item.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            item.track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg.withValues(alpha: .65),
                              fontSize: 12,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.crimson,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: () async {
                      await svc.createPlaylist(
                        nameCtrl.text,
                        selected.toList(),
                      );
                      if (ctx.mounted) {
                        Navigator.of(ctx, rootNavigator: true).pop();
                      }
                    },
                    child: const Text('Create Playlist'),
                  ),
                ],
              ),
            ),
          );
          }))));
        },
      ),
    );
    nameCtrl.dispose();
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
      subtitle: metaParts.join(' · '),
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
              ? 'Remove from Offline Favorites'
              : 'Add to Offline Favorites',
          icon: isFav ? CupertinoIcons.star_fill : CupertinoIcons.star,
          onTap: () => svc.toggleFavorite(track.id),
        ),
        ZenDropdownItem(
          title: 'Add to Offline Playlist',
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
  static Future<void> showLocalNavigation(BuildContext context, Track track, {bool showAlbum = true, bool fromPlayer = false, VoidCallback? beforeOpen}) async {
    final svc = DeviceMediaService.instance;
    final artists = svc.artistsFor(track);
    final album = showAlbum ? svc.albumFor(track) : null;
    final groups = [...artists, ?album];
    if (groups.isEmpty) return;
    final chosen = await ZenDropdown.showPicker<int>(context: context, options: [
      for (var i = 0; i < groups.length; i++) (value: i, title: groups[i].name,
        subtitle: groups[i].key.startsWith('artist:') ? '${groups[i].songCount} songs · ${groups[i].videoCount} videos' : 'Album · ${groups[i].songCount} songs',
        coverUrl: groups[i].key.startsWith('artist:') ? null : groups[i].artworkItem?.track.coverUrl,
        icon: groups[i].key.startsWith('artist:') ? CupertinoIcons.person_crop_circle : CupertinoIcons.music_albums),
    ]);
    if (!context.mounted || chosen == null || chosen < 0 || chosen >= groups.length) return;
    beforeOpen?.call();
    openLocalCollection(context, groups[chosen], fromPlayer: fromPlayer);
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
            title: 'Start Offline Smart Queue',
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
                                            Icons.unfold_more_rounded,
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
                            icon: SFIcons.sf_ellipsis,
                            size: rootPageUnit(context, 32),
                            iconSize: rootPageUnit(context, 17),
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
                            Builder(builder: (menuContext) => IconButton(
                              onPressed: () => onMenuTap(ZenDropdown.anchorOf(menuContext)),
                              icon: const Icon(
                                Icons.more_horiz_rounded,
                                color: Color(0x99EBEBF5),
                                size: 20,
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
