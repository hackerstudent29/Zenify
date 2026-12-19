import 'dart:async';
import 'dart:io';
import 'package:device_preview/device_preview.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'services/artwork_color_service.dart';
import 'services/artwork_memory.dart';
import 'data/datasources/catalog_datasource.dart';
import 'design_system/zen.dart';
import 'design_system/widgets/adaptive_menu_backdrop.dart';
import 'design_system/widgets/zen_menu_route.dart';
import 'services/download_service.dart';
import 'services/player_state.dart';
import 'services/performance_probe.dart';
import 'services/queue_state.dart';
import 'services/smart_queue_engine.dart';
import 'services/together_service.dart';
import 'services/studio_fx_state.dart';
import 'services/auth_state.dart';
import 'services/country_service.dart';
import 'services/user_preferences_service.dart';
import 'services/listening_history_service.dart';
import 'services/listening_tracker_service.dart';
import 'services/suggest_less_service.dart';
import 'services/artist_service.dart';
import 'services/room_deep_links.dart';
import 'services/settings_service.dart';
import 'services/cache_migration.dart';
import 'services/library_store.dart';
import 'services/zenify_audio_handler.dart';
import 'services/system_notification_service.dart';
import 'atlas/atlas.dart';
import 'services/zenify_atlas_source.dart';
import 'features/story_sharing/story_service.dart';
import 'views/auth/welcome_screen.dart';
import 'views/shell_screen.dart';
import 'views/splash/zenify_splash_screen.dart';

Future<void> _pruneStaleTempFiles() async {
  try {
    final tempDir = await getTemporaryDirectory();
    if (!await tempDir.exists()) return;
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    await for (final entity in tempDir.list(followLinks: false)) {
      if (entity is File) {
        final name = entity.uri.pathSegments.last.toLowerCase();
        if (name.endsWith('.png') ||
            name.endsWith('.jpg') ||
            name.endsWith('.mp4')) {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
          }
        }
      }
    }
  } catch (_) {}
}

void main() async {
  final launch = PerformanceProbe.enabled ? (Stopwatch()..start()) : null;
  WidgetsFlutterBinding.ensureInitialized();
  if (launch != null) PerformanceProbe.start(launch);

  ArtworkMemory.instance.install();
  unawaited(ArtworkColorService.instance.init());

  await runCacheMigration();
  await CountryService.instance.init();
  await UserPreferencesService.instance.init();
  await Future.wait<void>([
    ListeningHistoryService.instance.init(),
    ArtistService.instance.init(),
  ]);
  await SettingsState.instance.initialize();
  await ListeningTrackerService.instance.initialize();
  final authState = AuthState();
  await authState.ensureLoaded();
  await SuggestLessService.instance.init(
    userId: authState.user?.id,
    syncRemote: true,
  );
  CatalogDataSource.initialize(); // non-blocking background initialization

  final playerState = PlayerState();
  final studioFxState = StudioFxState();
  await studioFxState.load();
  playerState.attachStudioFx(studioFxState);

  final queueState = QueueState();
  SuggestLessService.instance.registerOnSuppressedHook((track) {
    queueState.removeSuppressedAutoplayTrack(track);
  });
  queueState.autoplayProvider = (seed, excludeIds, excludeSignatures) =>
      SmartQueueEngine.fetchAndRank(
        seed: seed,
        existingIds: excludeIds,
        existingSignatures: excludeSignatures,
        count: SmartQueueWeights.targetQueueSize,
        randomize: true,
        contextHint: queueState.context?.title,
      );
  playerState.attachQueue(queueState);
  await LibraryStore.instance.ensureLoaded();
  unawaited(DownloadService.instance.init());
  AtlasMusicSource.instance = ZenifyAtlasSource(playerState);
  unawaited(SystemNotificationService.instance.initialize());

  // Initialize background media notifications and lock screen controls
  try {
    await initZenifyAudioService(playerState);
  } catch (e) {
    if (kDebugMode) {
      debugPrint('AudioService initialization error: $e');
    }
  }

  // Edge-to-edge, transparent system bars with light icons (Apple dark look).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);

  final bool enableDevicePreview =
      kIsWeb && !Uri.base.queryParameters.containsKey('raw');

  WidgetsBinding.instance.addPostFrameCallback((_) {
    playerState.prewarm();
    unawaited(_pruneStaleTempFiles());
    unawaited(StoryImageRenderer.cleanupOldTempStoryFiles());
  });

  runApp(
    DevicePreview(
      enabled: enableDevicePreview,
      builder: (context) => ZenifyMobileApp(
        playerState: playerState,
        studioFxState: studioFxState,
        queueState: queueState,
        authState: authState,
      ),
    ),
  );
}

class ZenifyMobileApp extends StatelessWidget {
  const ZenifyMobileApp({
    super.key,
    this.playerState,
    this.studioFxState,
    this.queueState,
    this.authState,
  });

  final PlayerState? playerState;
  final StudioFxState? studioFxState;
  final QueueState? queueState;
  final AuthState? authState;

  static final ThemeData _theme = zenDarkTheme();

  @override
  Widget build(BuildContext context) {
    final fx = studioFxState ?? StudioFxState();
    final player = playerState ?? (PlayerState()..attachStudioFx(fx));
    final queue = queueState ?? QueueState();
    final auth = authState ?? AuthState();
    queue.autoplayProvider ??= (seed, excludeIds, excludeSignatures) =>
        SmartQueueEngine.fetchAndRank(
          seed: seed,
          existingIds: excludeIds,
          existingSignatures: excludeSignatures,
          count: SmartQueueWeights.targetQueueSize,
          randomize: true,
          contextHint: queue.context?.title,
        );
    if (queueState == null) {
      SuggestLessService.instance.registerOnSuppressedHook(
        queue.removeSuppressedAutoplayTrack,
      );
    }
    player.attachQueue(queue);
    final together = TogetherService.instance..attachPlayer(player);
    RoomDeepLinks.instance.start();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<StudioFxState>.value(value: fx),
        ChangeNotifierProvider<PlayerState>.value(value: player),
        ChangeNotifierProvider<QueueState>.value(value: queue),
        ChangeNotifierProvider<TogetherService>.value(value: together),
        ChangeNotifierProvider<AuthState>.value(value: auth),
        ChangeNotifierProvider<SettingsState>.value(
          value: SettingsState.instance,
        ),
        ChangeNotifierProvider<IslandNotifier>.value(
          value: IslandNotifier.instance,
        ),
      ],
      child: MaterialApp(
        title: 'Zenify',
        debugShowCheckedModeBanner: false,
        locale: DevicePreview.locale(context),
        theme: _theme,
        darkTheme: _theme,
        themeMode: ThemeMode.dark,
        builder: (context, child) {
          final app = DevicePreview.appBuilder(context, child);
          // Rubber-band scrolling + mouse/trackpad drag everywhere.
          return ScrollConfiguration(
            behavior: const ZenScrollBehavior(),
            child: RepaintBoundary(
              key: AdaptiveMenuBackdrop.sceneKey,
              child: ZenMenuRoute.trackTaps(app),
            ),
          );
        },
        home: const _AppEntrance(child: ShellScreen()),
      ),
    );
  }
}

/// Orchestrated luxury launch entrance: Zenify 6-letter luxury entrance animation
/// runs first, then shows the Sign-In / Guest gate on launch (or every 3 days for
/// guests, never for signed-in accounts), and fluidly enters the main app shell.
class _AppEntrance extends StatefulWidget {
  const _AppEntrance({required this.child});
  final Widget child;

  @override
  State<_AppEntrance> createState() => _AppEntranceState();
}

class _AppEntranceState extends State<_AppEntrance> {
  bool _splashDone = false;
  bool _showWelcomeGate = false;

  Future<void> _onSplashFinished() async {
    final auth = context.read<AuthState>();
    await auth.ensureLoaded();
    if (!mounted) return;
    setState(() {
      _splashDone = true;
      _showWelcomeGate = auth.shouldShowSignInPromptOnLaunch;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_splashDone) {
      return ZenifySplashScreen(onFinished: _onSplashFinished);
    }

    if (_showWelcomeGate) {
      return TweenAnimationBuilder<double>(
        key: const ValueKey('welcome_gate'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) =>
            Opacity(opacity: t.clamp(0.0, 1.0), child: child),
        child: WelcomeScreen(
          onFinished: () {
            if (mounted) setState(() => _showWelcomeGate = false);
          },
        ),
      );
    }

    return TweenAnimationBuilder<double>(
      key: const ValueKey('app_shell'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      child: widget.child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.98 + 0.02 * t, child: child),
      ),
    );
  }
}
