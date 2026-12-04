import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;

import '../../../achievements/domain/achievement_engine.dart';
import '../../../achievements/domain/achievement_ledger.dart';
import '../../../achievements/domain/lifetime_stats_builder.dart';
import '../../../achievements/domain/metrics.dart';
import '../../../playlists/domain/playlist_builder.dart';
import '../../../playlists/domain/playlist_models.dart';
import '../../../playlists/domain/track_stats.dart';
import '../../../profile/domain/public_profile.dart';
import '../../../profile/domain/user_profile.dart';
import '../../core/replay_compute.dart';
import '../../domain/listener_personality.dart';
import '../../domain/replay_aggregate.dart';
import '../../domain/replay_period.dart';
import 'replay_host.dart';

enum ReplayStatus { loading, ready, empty, error }

/// Single source of truth for the Replay experience. Pages listen to this and
/// never touch files, isolates or app singletons directly.
class ReplayController extends ChangeNotifier {
  ReplayController(this.host, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ReplayHost host;
  final DateTime Function() _clock;

  ReplayStatus status = ReplayStatus.loading;
  PeriodKind kind = PeriodKind.month;

  /// When set, Replay shows this past month instead of "now" (the archive).
  DateTime? anchorWall;
  bool get viewingArchive => anchorWall != null;
  ReplayAggregate? aggregate;
  ReplayAggregate? previous;
  LifetimeStats? lifetime;
  AchievementSnapshot? snapshot;
  AchievementLedger ledger = AchievementLedger();
  AppCounters counters = const AppCounters();
  UserProfile? profile;

  /// Newly unlocked ledger keys that still need a celebration.
  List<String> pendingUnlocks = const [];

  final ReplayResultCache _cache = ReplayResultCache();
  String? _lifetimeKey;
  final Map<String, List<TrackStat>> _trackStats = {};
  int _token = 0;
  late String _dir;
  bool _disposed = false;

  File _f(String name) => File('$_dir/$name');
  AchievementLedgerStore get _ledgerStore => AchievementLedgerStore(_f('achievements_ledger.json'));
  ProfileStore get _profileStore => ProfileStore(_f('profile.json'));

  DateTime get _wallNow {
    final n = _clock();
    return DateTime.utc(n.year, n.month, n.day, n.hour, n.minute);
  }

  ReplayPeriod get period {
    final at = anchorWall ?? _wallNow;
    return switch (kind) {
      PeriodKind.week => ReplayPeriod.week(at),
      PeriodKind.month => ReplayPeriod.month(at),
      PeriodKind.year => ReplayPeriod.year(at),
      PeriodKind.allTime => ReplayPeriod.allTime(),
    };
  }

  /// Jump to a past month (null returns to the live period).
  Future<void> setArchiveMonth(DateTime? monthStartWall) async {
    anchorWall = monthStartWall;
    if (monthStartWall != null) kind = PeriodKind.month;
    await reload();
  }

  // ---------------------------------------------------------------- lifecycle
  Future<void> init() async {
    _dir = await host.dataDir();
    ledger = await _ledgerStore.load();
    profile = await _profileStore.load();
    counters = await _loadCounters();
    await bump(replayOpened: 1, reload: false);
    await reload();
  }

  Future<void> setKind(PeriodKind k) async {
    if (k == kind && !viewingArchive) return;
    kind = k;
    anchorWall = null;
    await reload();
  }

  Future<void> reload() async {
    final token = ++_token;
    if (aggregate == null) {
      status = ReplayStatus.loading;
      notifyListeners();
    }
    try {
      final path = await host.journalPath();
      final req = ReplayComputeRequest(
        journalPath: path,
        period: period,
        exclusions: host.exclusions(),
        meta: host.trackMeta(),
        allTimeIndex: host.allTimeIndex(),
      );
      final key = await ReplayResultCache.keyFor(req, host.exclusionSignature());
      var res = _cache.get(key);
      if (res == null) {
        res = await computeReplayInBackground(req);
        _cache.put(key, res);
      }

      // lifetime stats power milestones & titles; recomputed only when the journal changes
      final lkey = 'L|${key.split('|').skip(1).join('|')}';
      if (lifetime == null || _lifetimeKey != lkey) {
        lifetime = await computeLifetimeStatsInBackground(LifetimeRequest(
          journalPath: path,
          nowWall: _wallNow,
          exclusions: host.exclusions(),
          meta: host.trackMeta(),
        ));
        _lifetimeKey = lkey;
      }
      if (_disposed || token != _token) return;

      aggregate = res.current;
      previous = res.previous;
      _evaluate();
      status = (res.current.totalQualifiedPlays == 0 && (lifetime?.plays ?? 0) == 0) ? ReplayStatus.empty : ReplayStatus.ready;

      // Enrich missing track metadata & artwork in background without delaying UI
      final currentMeta = host.trackMeta();
      final missingIds = [
        for (final s in res.current.topSongs)
          if (!currentMeta.containsKey(s.trackId) ||
              (s.coverUrl == null || s.coverUrl!.isEmpty))
            s.trackId,
      ];
      if (missingIds.isNotEmpty) {
        Future<void>(() async {
          final added = await host.enrichTracks(missingIds);
          if (added > 0 && !_disposed && token == _token) {
            _cache.clear();
            await reload();
          }
        });
      }

      // Enrich missing original artist/composer/singer profile pictures in background
      final missingArtists = <String>[
        for (final ar in res.current.topArtists.take(12))
          if (ar.imageUrl == null || ar.imageUrl!.isEmpty) ar.artistName,
        for (final g in res.current.discovery.newFoundGems.take(6))
          if (g.imageUrl == null || g.imageUrl!.isEmpty) g.artistName,
        for (final cp in res.current.topComposers.take(8))
          if (cp.imageUrl == null || cp.imageUrl!.isEmpty) cp.composerName,
        for (final sg in res.current.topSingers.take(8))
          if (sg.imageUrl == null || sg.imageUrl!.isEmpty) sg.singerName,
      ];
      if (missingArtists.isNotEmpty) {
        Future<void>(() async {
          final imgs = await host.enrichArtistImages(missingArtists);
          if (imgs.isNotEmpty && !_disposed && token == _token) {
            aggregate = aggregate?.withArtistImages(imgs);
            notifyListeners();
          }
        });
      }
    } catch (e) {
      if (_disposed || token != _token) return;
      debugPrint('[Replay] load failed: $e');
      status = ReplayStatus.error;
    }
    notifyListeners();
  }

  /// Merges app-side counters, evaluates achievements, records new unlocks.
  void _evaluate() {
    final life = lifetime;
    if (life == null) return;
    final merged = counters.copyWith(
      likes: host.likedCount(),
      playlistsCreated: host.playlistCount() > counters.playlistsCreated ? host.playlistCount() : counters.playlistsCreated,
      profileComplete: profile?.isComplete ?? false,
    );
    final snap = AchievementEngine.evaluate(life.withCounters(merged));
    snapshot = snap;
    final fresh = ledger.newlyUnlocked(snap);
    if (fresh.isNotEmpty) {
      // First ever evaluation of a veteran (many unlocks at once): record silently so they
      // are not buried in dozens of popups. A genuinely new user still gets every celebration.
      final silent = ledger.unlockedAtMs.isEmpty && fresh.length > 5;
      ledger.record(fresh, _clock());
      if (silent) {
        ledger.markCelebrated(fresh);
        pendingUnlocks = const [];
      } else {
        pendingUnlocks = [...pendingUnlocks, ...fresh];
      }
      _ledgerStore.save(ledger).catchError((_) {});
    }
  }

  /// Marks celebrations as shown and persists.
  Future<void> celebrated(Iterable<String> keys) async {
    ledger.markCelebrated(keys);
    pendingUnlocks = [for (final k in pendingUnlocks) if (!keys.contains(k)) k];
    await _ledgerStore.save(ledger).catchError((_) {});
  }

  // ---------------------------------------------------------------- counters
  Future<AppCounters> _loadCounters() async {
    try {
      final f = _f('app_counters.json');
      if (await f.exists()) {
        final d = jsonDecode(await f.readAsString());
        if (d is Map<String, dynamic>) return AppCounters.fromJson(d);
      }
    } catch (_) {}
    return const AppCounters();
  }

  Future<void> bump({int quizPlayed = 0, int quizPerfect = 0, int giftsSent = 0, int matchesPlayed = 0, int matchesWon = 0, int storiesShared = 0, int replayOpened = 0, int replayPlaylists = 0, bool reload = true}) async {
    counters = counters.copyWith(
      quizPlayed: counters.quizPlayed + quizPlayed,
      quizPerfect: counters.quizPerfect + quizPerfect,
      giftsSent: counters.giftsSent + giftsSent,
      matchesPlayed: counters.matchesPlayed + matchesPlayed,
      matchesWon: counters.matchesWon + matchesWon,
      storiesShared: counters.storiesShared + storiesShared,
      replayOpened: counters.replayOpened + replayOpened,
      replayPlaylists: counters.replayPlaylists + replayPlaylists,
    );
    try {
      final tmp = File('$_dir/app_counters.json.tmp');
      await tmp.writeAsString(jsonEncode(counters.toJson()), flush: true);
      await tmp.rename('$_dir/app_counters.json');
    } catch (_) {}
    if (reload && lifetime != null) {
      _evaluate();
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------- playlists
  NamingHints get hints {
    final a = aggregate;
    final p = period;
    final total = (a?.totalListenedMs ?? 0).toDouble();
    final d = a?.daypart;
    final top = a?.topArtists.isNotEmpty == true ? a!.topArtists.first : null;
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return NamingHints(
      periodLabel: p.label,
      isYear: kind == PeriodKind.year,
      isMonth: kind == PeriodKind.month,
      isAllTime: kind == PeriodKind.allTime,
      monthName: months[p.startWall.month - 1],
      nightShare: d == null || total <= 0 ? 0 : d.nightMs / total,
      morningShare: d == null || total <= 0 ? 0 : d.morningMs / total,
      topLanguage: a?.languages.isNotEmpty == true ? a!.languages.first.language : null,
      topArtist: top?.artistName,
      topArtistShare: top == null || total <= 0 ? 0 : top.listenedMs / total,
      repeatHeavy: (a?.heavyRotation.length ?? 0) >= 3,
    );
  }

  Future<List<TrackStat>> trackStats({bool lifetimeScope = false}) async {
    final key = lifetimeScope ? 'life' : period.key;
    final cached = _trackStats[key];
    if (cached != null) return cached;
    final stats = await computeTrackStatsInBackground(TrackStatsRequest(
      journalPath: await host.journalPath(),
      period: lifetimeScope ? null : period,
      exclusions: host.exclusions(),
    ));
    _trackStats[key] = stats;
    return stats;
  }

  /// Cover lookup from what Replay already knows (aggregate artwork).
  String? coverFor(String trackId) {
    final a = aggregate;
    if (a == null) return null;
    for (final s in a.topSongs) {
      if (s.trackId == trackId) return s.coverUrl;
    }
    for (final al in a.topAlbums) {
      for (final s in al.tracks) {
        if (s.trackId == trackId) return s.coverUrl ?? al.coverUrl;
      }
    }
    return null;
  }

  PlaylistBuilder get _builder => PlaylistBuilder(coverFor: coverFor);

  Future<PlaylistDraft> draftForArtist(String name) async => _builder.forArtist(await trackStats(), name, hints);
  Future<PlaylistDraft> draftTopSongs() async => _builder.topSongs(await trackStats(), hints);

  /// Overall mix: this period, falling back to lifetime when the period is thin.
  Future<PlaylistDraft> draftOverall() async {
    var stats = await trackStats();
    if (stats.length < 15) {
      final all = await trackStats(lifetimeScope: true);
      if (all.length > stats.length) stats = all;
    }
    final liked = {for (final s in stats) if (host.isLiked(s.trackId)) s.trackId};
    return _builder.overall(stats, hints, now: _clock().toUtc(), likedIds: liked);
  }

  Future<String> createPlaylist(PlaylistDraft draft) async {
    final id = await host.playlists.create(draft);
    await bump(replayPlaylists: 1, reload: false);
    counters = counters.copyWith(playlistsCreated: counters.playlistsCreated + 1);
    _evaluate();
    notifyListeners();
    return id;
  }

  // ---------------------------------------------------------------- profile
  UserProfile? get initialProfileDraft => profile ?? host.seedProfileFromPreferences();

  Future<void> saveProfile(UserProfile p) async {
    await _profileStore.save(p);
    profile = p;
    _evaluate();
    final pub = publicView();
    if (pub != null) {
      unawaitedSuccess(host.syncPublicProfile(pub));
    }
    notifyListeners();
  }

  void unawaitedSuccess(Future<Object?> future) {
    future.then((_) {}, onError: (_) {});
  }

  Future<void> saveLedger() => _ledgerStore.save(ledger);

  /// Equip an earned title (null clears). Returns false when not earned.
  Future<bool> equipTitle(String? id) async {
    final ok = ledger.equipTitle(id);
    if (ok) {
      await saveLedger().catchError((_) {});
      final pub = publicView();
      if (pub != null) unawaitedSuccess(host.syncPublicProfile(pub));
      notifyListeners();
    }
    return ok;
  }

  /// Pin/unpin a milestone on the profile showcase (max 3, must be unlocked).
  Future<bool> togglePin(String milestoneId) async {
    final ok = ledger.toggleShowcase(milestoneId);
    if (ok) {
      await saveLedger().catchError((_) {});
      final pub = publicView();
      if (pub != null) unawaitedSuccess(host.syncPublicProfile(pub));
      notifyListeners();
    }
    return ok;
  }

  ListenerPersonality? get personality =>
      aggregate == null ? null : ListenerPersonality.compute(aggregate!);

  List<ReplayUserPlaylist> get userPlaylists => host.userPlaylists();

  Future<bool> signIn(BuildContext context) async {
    final ok = await host.signIn(context);
    if (ok && !_disposed) {
      _cache.clear();
      await reload();
    }
    return ok;
  }

  PublicProfile? publicView() {
    final p = profile;
    final s = snapshot;
    if (p == null || s == null) return null;
    return PublicProfile.from(p, s, ledger, topArtistNames: [for (final a in aggregate?.topArtists ?? const <ArtistStat>[]) a.artistName]);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
