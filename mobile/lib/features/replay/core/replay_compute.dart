import 'dart:io';
import 'dart:isolate';

import '../data/replay_journal_reader.dart';
import '../domain/all_time_index.dart';
import '../domain/listen_event.dart';
import '../domain/replay_aggregate.dart';
import '../domain/replay_engine.dart';
import '../domain/replay_period.dart';
import '../domain/track_meta.dart';
import 'exclusion_snapshot.dart';
import 'track_meta_lookup.dart';

/// Everything the background isolate needs. Only plain, sendable data.
class ReplayComputeRequest {
  const ReplayComputeRequest({
    required this.journalPath,
    required this.period,
    this.exclusions = ExclusionSnapshot.none,
    this.meta = const {},
    this.allTimeIndex,
    this.includePrevious = true,
  });

  final String journalPath;
  final ReplayPeriod period;
  final ExclusionSnapshot exclusions;
  final Map<String, TrackMeta> meta;
  final AllTimeIndex? allTimeIndex;
  final bool includePrevious;
}

class ReplayComputeResult {
  const ReplayComputeResult({
    required this.current,
    required this.previous,
    required this.eventsRead,
    required this.corruptLines,
  });

  final ReplayAggregate current;
  final ReplayAggregate? previous;
  final int eventsRead;
  final int corruptLines;
}

/// Reads the journal as a stream, keeps only events that belong to the current
/// or previous period (so memory is bounded by the period, not the lifetime
/// journal), sorts them chronologically, then aggregates.
Future<ReplayComputeResult> computeReplay(ReplayComputeRequest req) async {
  final cur = req.period;
  final prev = (req.includePrevious && !cur.isAllTime) ? cur.previous : null;

  final curEvents = <ListenEvent>[];
  final prevEvents = <ListenEvent>[];
  var read = 0;
  var corrupt = 0;

  final stream = const ReplayJournalReader().readEvents(
    File(req.journalPath),
    onCorruptLine: (c) => corrupt = c,
  );
  final seenIds = <String>{};
  await for (final e in stream) {
    read++;
    if (req.exclusions.isExcluded(e)) continue;
    // De-duplicate retried writes (same event id appended twice).
    if (e.id.isNotEmpty && !seenIds.add(e.id)) continue;
    if (cur.contains(e)) {
      curEvents.add(e);
    } else if (prev != null && prev.contains(e)) {
      prevEvents.add(e);
    }
  }

  int byTime(ListenEvent a, ListenEvent b) => a.startedAtUtc.compareTo(b.startedAtUtc);
  curEvents.sort(byTime);
  prevEvents.sort(byTime);

  const engine = ReplayEngine();
  final TrackMetaLookup lookup = MapTrackMetaLookup(req.meta);

  ReplayAggregate? prevAgg;
  if (prev != null) {
    prevAgg = await engine.compute(
      period: prev,
      events: Stream.fromIterable(prevEvents),
      metaStore: lookup,
      allTimeIndex: req.allTimeIndex,
    );
  }
  final curAgg = await engine.compute(
    period: cur,
    events: Stream.fromIterable(curEvents),
    metaStore: lookup,
    allTimeIndex: req.allTimeIndex,
    previousPeriod: prevAgg,
  );

  return ReplayComputeResult(
    current: curAgg,
    previous: prevAgg,
    eventsRead: read,
    corruptLines: corrupt,
  );
}

/// Same as [computeReplay] but off the UI isolate.
Future<ReplayComputeResult> computeReplayInBackground(ReplayComputeRequest req) =>
    Isolate.run(() => computeReplay(req));

/// Small in-memory result cache. A key changes whenever the journal grows,
/// exclusions change, or metadata is enriched, so stale data is never served.
class ReplayResultCache {
  ReplayResultCache({this.capacity = 8});

  final int capacity;
  final Map<String, ReplayComputeResult> _map = {};

  static Future<String> keyFor(ReplayComputeRequest r, String exclusionSignature) async {
    final f = File(r.journalPath);
    var len = 0;
    var mod = 0;
    if (await f.exists()) {
      final st = await f.stat();
      len = st.size;
      mod = st.modified.millisecondsSinceEpoch;
    }
    return '${r.period.key}|$len|$mod|$exclusionSignature|${r.meta.length}';
  }

  ReplayComputeResult? get(String key) {
    final v = _map.remove(key);
    if (v != null) _map[key] = v; // LRU touch
    return v;
  }

  void put(String key, ReplayComputeResult v) {
    _map.remove(key);
    _map[key] = v;
    while (_map.length > capacity) {
      _map.remove(_map.keys.first);
    }
  }

  void clear() => _map.clear();
}
