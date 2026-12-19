import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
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
import '../services/settings_service.dart';
import '../services/update_service.dart';
import '../services/system_notification_service.dart';
import 'insights/insights_screen.dart';
import '../features/playlists/domain/playlist_models.dart';
import '../features/replay/presentation/v2/replay_host_adapter.dart';
import '../features/replay/data/replay_journal_reader.dart';
import '../utils/media_normalizer.dart';
import 'details/album_screen.dart';
import 'details/artist_screen.dart';
import 'new/new_screen.dart';
import '../atlas/atlas.dart';
import 'device/device_screen.dart';
import '../services/device_media_service.dart';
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

  bool _artistHandoff = false;

  void _onPlayerVisibilityChanged() {
    if (!PlayerShell.isPlayerOpenNotifier.value && _artistHandoff && mounted) {
      setState(() => _artistHandoff = false);
    }
  }

  final ValueNotifier<int> _tabIndex = ValueNotifier<int>(0);
  int get _currentIndex => _tabIndex.value;
  set _currentIndex(int v) => _tabIndex.value = v;
  int _prevIndex = 0; // tab to return to when "back" is tapped
  late final AnimationController _dockController;
  double _dockTarget = 1.0;

  // Single target prevents restarting animations for every scroll event and
  // permits a change of scroll direction to reverse an in-flight morph.
  void _moveDock(double target, {bool immediate = false}) {
    if (_referenceDock && target < 1) return;
    if (immediate ||
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _dockTarget = target;
      if (_dockController.isAnimating || _dockController.value != target) {
        _dockController.value = target;
      }
      return;
    }
    if (_dockTarget == target &&
        (_dockController.isAnimating || _dockController.value == target))
      return;
    _dockTarget = target;
    _dockController.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  final _appearance = LiquidGlassController.instance;
  bool get _referenceDock => _appearance.musicDock.value;

  void _onDockAppearanceChanged() {
    if (!mounted) return;
    // Both styles share the existing PlayerShell. Restore the resting layout
    // before applying the new dock mode; no controls are rebuilt or replaced.
    _moveDock(1.0, immediate: true);
    setState(() {});
  }

  final List<int> _tabDepths = [0, 0, 0, 0, 0];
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
    GlobalKey<NavigatorState>(),
  ];

  late final List<Widget> _tabNavigators = [
    _buildTabNav(0, const HomeScreen()),
    _buildTabNav(1, const NewScreen()),
    _buildTabNav(2, const DeviceScreen()),
    _buildTabNav(3, const LibraryScreen()),
    _buildTabNav(4, SearchScreen(onBack: _onSearchBack)),
  ];

  void _onDockSelect(int i) {
    if (i == 4) {
      if (_currentIndex != 4) {
        _prevIndex = _currentIndex;
        // Coming to search from another page: reset search stack to default page
        if (_navKeys[4].currentState?.canPop() ?? false) {
          _navKeys[4].currentState?.popUntil((r) => r.isFirst);
        }
        SearchNav.phase.value = SearchPhase.off;
        _select(4);
      } else {
        // User is ALREADY on the Search tab:
        // 1. If deep in a pushed subpage (artist, album, etc.), pop back to default landing page
        if (_navKeys[4].currentState?.canPop() ?? false) {
          _navKeys[4].currentState?.popUntil((r) => r.isFirst);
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
      if (_currentIndex == 4 || (_navKeys[4].currentState?.canPop() ?? false)) {
        _navKeys[4].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
      _select(i);
    }
  }

  void _onSearchBack() {
    if (_navKeys[4].currentState?.canPop() ?? false) {
      _navKeys[4].currentState?.popUntil((r) => r.isFirst);
    }
    SearchNav.phase.value = SearchPhase.off;
    _select(_prevIndex);
  }

  @override
  void initState() {
    super.initState();
    ShellNavigationScope._activeOpenInTab = _openInActiveTab;
    PlayerShell.isPlayerOpenNotifier.addListener(_onPlayerVisibilityChanged);
    _dockController = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 320),
    );
    _appearance.musicDock.addListener(_onDockAppearanceChanged);
    RoomDeepLinks.instance.addListener(_onRoomDeepLink);
    RoomDeepLinks.instance.start().then((_) {
      if (mounted) _onRoomDeepLink();
    });

    _notifSub = SystemNotificationService.instance.onDeepLinkOpened.listen(
      _handleNotificationDeepLink,
    );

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
      final token = u
          .substring('zenify://gift/'.length)
          .split('?')
          .first
          .trim();
      if (token.isNotEmpty) {
        final host = AppReplayHost(playerState: context.read<PlayerState>());
        host.fetchGift(token).then((gift) {
          if (!mounted || gift == null) return;
          host.playTracks([
            PlaylistTrack(
              trackId: gift.trackId,
              title: gift.title,
              artist: gift.artist,
              album: '',
              coverUrl: gift.coverUrl,
              durationSec: 210,
            ),
          ], title: 'Gift from ${gift.senderName}');
          IslandNotifier.instance.show(
            IslandNotification(
              id: 'gift_$token',
              title: 'Gift from ${gift.senderName}',
              body: gift.note.isNotEmpty
                  ? '${gift.title} — "${gift.note}"'
                  : gift.title,
              leading: const Icon(
                CupertinoIcons.gift_fill,
                color: Color(0xFFE9C46A),
                size: 18,
              ),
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
    _appearance.musicDock.removeListener(_onDockAppearanceChanged);
    _dockController.dispose();
    _tabIndex.dispose();
    super.dispose();
  }

  void _onTabDepthChanged(int tabIndex, int depth) {
    if (tabIndex < 0 || tabIndex >= _tabDepths.length) return;
    _tabDepths[tabIndex] = depth;
    if (tabIndex != _currentIndex) return;
    // Keep bottom navigation dock persistent across all pages and tabs.
    if (depth == 0) {
      DockVisibility.reset();
      _moveDock(1.0);
      if (mounted) setState(() {});
    } else {
      if (!_artistHandoff) {
        _moveDock(1.0, immediate: true);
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
    // Pop any active root modals/dialogs stacked above ShellScreen on the next
    // frame so we never double-pop a route that is already mid-pop.
    final rootRoute = ModalRoute.of(context);
    final rootNav = Navigator.of(context, rootNavigator: true);
    if (rootRoute != null && !rootRoute.isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !rootRoute.isCurrent) {
          rootNav.popUntil((r) => r == rootRoute || r.isFirst);
        }
      });
    }
    DockVisibility.reset();
    final player = _playerShellKey.currentState;
    final artistHandoff = page is ArtistScreen && (player?.isOpen ?? false);
    if (artistHandoff &&
        PlayerShell.isPlayerOpenNotifier.value &&
        !_artistHandoff &&
        mounted) {
      setState(() => _artistHandoff = true);
    }
    // Mount the destination behind the player; its route can animate during the cover flight.
    _moveDock(1.0);
    _navKeys[_currentIndex].currentState?.push(
      ZenPageRoute(
        builder: (_) => page,
        pageType: artistHandoff ? ZenPageType.fade : null,
      ),
    );
    if (player != null && player.isOpen) {
      player.closeSheet(artistHandoff: artistHandoff);
    } else {
      if (_artistHandoff && mounted) setState(() => _artistHandoff = false);
      PlayerShell.isPlayerOpenNotifier.value = false;
    }
  }

  void _select(int index) {
    if (index == _currentIndex) {
      ZenHaptics.light();
      if (_navKeys[index].currentState?.canPop() ?? false) {
        _navKeys[index].currentState?.popUntil((r) => r.isFirst);
      }
      if (index == 4) {
        SearchNav.phase.value = SearchPhase.off;
      }
      DockVisibility.reset();
      _moveDock(1.0, immediate: true);
      return;
    }
    // If leaving search tab to another tab, reset search navigator to default
    if (_currentIndex == 4 && (_navKeys[4].currentState?.canPop() ?? false)) {
      _navKeys[4].currentState?.popUntil((r) => r.isFirst);
      SearchNav.phase.value = SearchPhase.off;
    }
    // If switching to search tab, ensure it is at default root page
    if (index == 4) {
      if (_navKeys[4].currentState?.canPop() ?? false) {
        _navKeys[4].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
    }
    if (_currentIndex == 4) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _tabHistory.remove(_currentIndex);
    _tabHistory.add(_currentIndex);
    _currentIndex = index;
    if (index == 2) {
      SystemNotificationService.instance.recordAtlasVisit();
    }
    DockVisibility.reset();
    _moveDock(1.0, immediate: true);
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
          _moveDock(1.0);
          setState(() {});
        }
      });
      return;
    }

    // If on search tab and typing search is active, dismiss it back to default page.
    if (_currentIndex == 4 && SearchNav.phase.value == SearchPhase.typing) {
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
      final width = MediaQuery.sizeOf(context).width;
      final dockTop = _referenceDock
          ? MusicChromeMetrics.dockHeight(width) + MusicChromeMetrics.bottomGap
          : _navHeight + _navMargin;
      final miniClearance = _referenceDock
          ? MusicChromeMetrics.stackGap(width) + MusicChromeMetrics.miniHeight(width)
          : _miniGap + 60.0;
      final bottomMargin = safeBottom + dockTop +
          (hasTrack ? miniClearance + 14.0 : 16.0);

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
    if (t != null && t.isLocal) {
      DeviceScreen.showLocalNavigation(context, t, showAlbum: false, fromPlayer: true);
      return;
    }
    final ArtistRef? ref = trackOrArtist is ArtistRef
        ? trackOrArtist
        : (t != null && t.artists.isNotEmpty
              ? t.artists.first
              : (t != null && t.resolvedArtists.isNotEmpty
                    ? t.resolvedArtists.first
                    : null));
    final String raw =
        ref?.name ??
        (t != null
            ? (t.artistNames.isNotEmpty ? t.artistNames.first : t.artist)
            : (trackOrArtist is String
                  ? trackOrArtist
                  : trackOrArtist?.artist?.toString() ?? ''));
    final clean = MediaNormalizer.cleanArtistName(raw);
    final split = MediaNormalizer.splitArtistNames(clean);
    final artist = split.isNotEmpty ? split.first : clean;
    final String? browseId = ref != null && ref.id.startsWith('UC')
        ? ref.id
        : null;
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
    if (t != null && t.isLocal) {
      final album = DeviceMediaService.instance.albumFor(t);
      if (album != null) DeviceScreen.openLocalCollection(context, album, fromPlayer: true);
      return;
    }
    final bool isVideoTrack =
        (t != null &&
            (t.isVideo ||
                Track.detectIsVideo(t.title, t.album) ||
                t.album.toLowerCase() == 'music video')) ||
        (track != null &&
            Track.detectIsVideo(
              track.title?.toString() ?? '',
              track.album?.toString() ?? '',
            ));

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
    final title = isVideoTrack
        ? MediaNormalizer.cleanTitle(rawTitle)
        : MediaNormalizer.cleanAlbumTitle(rawTitle);
    final artist = MediaNormalizer.formatArtists(rawArtist);

    // Video songs NEVER redirect to albums — always open the Video Singles page.
    if (isVideoTrack) {
      final vidTrack =
          (t ??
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
    final width = MediaQuery.sizeOf(context).width;
    final reduceMotion = SettingsState.instance.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final navHeight = _referenceDock ? MusicChromeMetrics.dockHeight(width) : _navHeight;
    final navMargin = _referenceDock ? MusicChromeMetrics.bottomGap : _navMargin;
    final miniGap = _referenceDock ? MusicChromeMetrics.stackGap(width) : _miniGap;
    final dockInset = _referenceDock ? MusicChromeMetrics.side(width) : 16.0;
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
                  final dockProgress = hasTrack ? _dockController.value : 1.0;
                  final miniBottom = ui.lerpDouble(
                    navMargin,
                    navHeight + navMargin + miniGap,
                    dockProgress,
                  )!;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. Tab views with intelligent scroll awareness & persistent nested Navigators.
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (notification.metrics.axis != Axis.vertical ||
                                !hasTrack ||
                                hideDocks ||
                                _artistHandoff ||
                                DockVisibility.hideMiniPlayerNotifier.value)
                              return false;
                            final player = _playerShellKey.currentState;
                            if (player != null && player.isOpen) return false;
                            if (notification.metrics.pixels <= 15) {
                              _moveDock(1.0);
                              return false;
                            }
                            if (notification is ScrollUpdateNotification &&
                                notification.dragDetails != null) {
                              final delta = notification.scrollDelta ?? 0.0;
                              if (delta > 1.5 &&
                                  notification.metrics.pixels > 20) {
                                _moveDock(0.0);
                              } else if (delta < -3.0) {
                                _moveDock(1.0);
                              }
                            } else if (notification is UserScrollNotification) {
                              if (notification.direction ==
                                      ScrollDirection.reverse &&
                                  notification.metrics.pixels > 20) {
                                _moveDock(0.0);
                              } else if (notification.direction ==
                                  ScrollDirection.forward) {
                                _moveDock(1.0);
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
                            child: ValueListenableBuilder<int>(
                              valueListenable: _tabIndex,
                              builder: (_, tabIdx, _) => _AnimatedTabStack(
                                index: tabIdx,
                                children: _tabNavigators,
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 2. Apple Music style glass dock (morphs between full tabs and squircle explore + search buttons).
                      Positioned(
                        left: dockInset,
                        right: dockInset,
                        bottom: safeBottom + navMargin,
                        child: AnimatedSlide(
                          offset: hideDocks
                              ? const Offset(0, 3.0)
                              : Offset.zero,
                          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 230),
                          curve: Curves.easeOutCubic,
                          child: AnimatedOpacity(
                            opacity: hideDocks ? 0.0 : 1.0,
                            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: RepaintBoundary(
                              child: ValueListenableBuilder<double>(
                                valueListenable: PlayerShell.sheetProgress,
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _tabIndex,
                                  builder: (_, tabIdx, _) =>
                                      ReferenceMusicDock(
                                        height: navHeight,
                                        index: tabIdx,
                                        onSelect: _onDockSelect,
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
  final _visited = <int>{};
  late final AnimationController _controller;
  late int _activeIndex;
  int? _outgoingIndex;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _activeIndex = widget.index;
    _visited.add(_activeIndex);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _outgoingIndex != null) {
          setState(() => _outgoingIndex = null);
        }
      });
  }

  @override
  void didUpdateWidget(covariant _AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != _activeIndex) {
      _visited.add(widget.index);
      final reduce = SettingsState.instance.reduceMotion ||
          MediaQuery.disableAnimationsOf(context);
      _direction = widget.index > _activeIndex ? 1 : -1;
      if (reduce) {
        _outgoingIndex = null;
        _activeIndex = widget.index;
        _controller.value = 1.0;
      } else {
        _outgoingIndex = _activeIndex;
        _activeIndex = widget.index;
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildTab(int i) => KeyedSubtree(
    key: ValueKey<int>(i),
    child: _tabBody(i),
  );

  Widget _tabBody(int i) {
    final isActive = i == _activeIndex;
    final isOutgoing = i == _outgoingIndex;
    final visible = isActive || isOutgoing;

    final tab = KeyedSubtree(
      key: ValueKey(i),
      child: RepaintBoundary(
        child: DockActiveTabScope(
          isActive: isActive,
          child: TickerMode(
            enabled: visible,
            child: !_visited.contains(i)
                ? const SizedBox.shrink()
                : widget.children[i],
          ),
        ),
      ),
    );

    if (!visible) {
      return Offstage(offstage: true, child: tab);
    }

    if (_outgoingIndex == null) {
      return tab;
    }

    return AnimatedBuilder(
      animation: _controller,
      child: tab,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        if (isOutgoing) {
          final outFade = 1.0 - Curves.easeOut.transform(
            (_controller.value / 0.72).clamp(0.0, 1.0),
          );
          final dx = -16.0 * _direction * t;
          final scale = 1.0 - 0.016 * t;
          return IgnorePointer(
            ignoring: true,
            child: Opacity(
              opacity: outFade,
              child: Transform.translate(
                offset: Offset(dx, 0),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: child,
                ),
              ),
            ),
          );
        }

        final inFade = Curves.easeOut.transform(
          ((_controller.value - 0.06) / 0.84).clamp(0.0, 1.0),
        );
        final dx = 20.0 * _direction * (1.0 - t);
        final scale = 0.986 + 0.014 * t;
        return Opacity(
          opacity: inFade,
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: child,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.children.length;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < count; i++)
          if (_visited.contains(i) && i != _activeIndex && i != _outgoingIndex) _buildTab(i),
        if (_outgoingIndex != null &&
            _outgoingIndex! >= 0 &&
            _outgoingIndex! < count)
          _buildTab(_outgoingIndex!),
        if (_activeIndex >= 0 && _activeIndex < count) _buildTab(_activeIndex),
      ],
    );
  }
}
