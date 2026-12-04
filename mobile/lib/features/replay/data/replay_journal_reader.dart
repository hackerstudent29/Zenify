import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../domain/listen_event.dart';
import '../domain/replay_period.dart';
import '../core/exclusion_snapshot.dart';

/// True streaming reader for the append-only JSONL listening journal.
///
/// Never loads the whole file: bytes are decoded and split into lines lazily,
/// so memory stays flat no matter how large the journal grows. Corrupt or
/// truncated lines (e.g. app killed mid-write) are skipped and counted.
class ReplayJournalReader {
  const ReplayJournalReader();

  /// Convenience helper for lightweight background engagement checks.
  static Future<List<ListenEvent>> readAll() async {
    File file;
    try {
      final docDir = await getApplicationDocumentsDirectory()
          .timeout(const Duration(milliseconds: 300));
      file = File('${docDir.path}/listen_journal.jsonl');
    } catch (_) {
      file = File('listen_journal.jsonl');
    }
    return const ReplayJournalReader().readEvents(file).toList();
  }

  Stream<ListenEvent> readEvents(
    File file, {
    void Function(int corruptCount)? onCorruptLine,
  }) async* {
    if (!await file.exists()) return;

    var corrupt = 0;
    try {
      final lines = file
          .openRead()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (final line in lines) {
        final t = line.trim();
        if (t.isEmpty) continue;
        try {
          final decoded = jsonDecode(t);
          if (decoded is Map) {
            yield ListenEvent.fromJson(Map<String, dynamic>.from(decoded));
          } else {
            corrupt++;
          }
        } catch (_) {
          corrupt++;
        }
      }
    } on FileSystemException {
      // File vanished or became unreadable mid-read: return what we have.
    }
    if (corrupt > 0) onCorruptLine?.call(corrupt);
  }
}

/// The single mandated event gateway for Replay aggregations.
///
/// Enforces Rule R12:
/// Every aggregation reads events only through [ReplayEventSource.eligible(...)],
/// which strictly filters out excluded events and events outside the period.
class ReplayEventSource {
  const ReplayEventSource._();

  /// Streams eligible, non-excluded events falling strictly inside [period].
  static Stream<ListenEvent> eligible({
    required File journalFile,
    required ReplayPeriod period,
    required ExclusionChecker exclusions,
    void Function(int count)? onCorruptLine,
  }) async* {
    const reader = ReplayJournalReader();
    final eventStream = reader.readEvents(journalFile, onCorruptLine: onCorruptLine);

    await for (final event in eventStream) {
      if (exclusions.isExcluded(event)) continue;
      if (period.contains(event)) {
        yield event;
      }
    }
  }

  /// Streams all eligible, non-excluded events across all time (for lifetime badges/milestones).
  static Stream<ListenEvent> allEligible({
    required File journalFile,
    required ExclusionChecker exclusions,
    void Function(int count)? onCorruptLine,
  }) async* {
    const reader = ReplayJournalReader();
    final eventStream = reader.readEvents(journalFile, onCorruptLine: onCorruptLine);

    await for (final event in eventStream) {
      if (exclusions.isExcluded(event)) continue;
      yield event;
    }
  }
}
