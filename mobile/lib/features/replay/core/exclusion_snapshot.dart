import '../domain/listen_event.dart';

/// Represents a closed UTC interval for a user-marked "Private Listening Session".
class TimeRange {
  const TimeRange({required this.startUtc, required this.endUtc});

  final DateTime startUtc;
  final DateTime endUtc;

  bool contains(DateTime utc) =>
      !utc.isBefore(startUtc) && !utc.isAfter(endUtc);

  Map<String, dynamic> toJson() => {
        'startUtc': startUtc.toIso8601String(),
        'endUtc': endUtc.toIso8601String(),
      };

  factory TimeRange.fromJson(Map<String, dynamic> json) => TimeRange(
        startUtc: DateTime.tryParse(json['startUtc']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        endUtc: DateTime.tryParse(json['endUtc']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimeRange &&
          runtimeType == other.runtimeType &&
          startUtc == other.startUtc &&
          endUtc == other.endUtc;

  @override
  int get hashCode => Object.hash(startUtc, endUtc);
}

/// Anything that can decide whether a listen is excluded from Replay.
abstract interface class ExclusionChecker {
  bool isExcluded(ListenEvent e);
}

/// Immutable, platform-free snapshot of the exclusion rules. Safe to send to a
/// background isolate (only primitives, sets and value objects).
class ExclusionSnapshot implements ExclusionChecker {
  const ExclusionSnapshot({
    this.trackIds = const {},
    this.playlistIds = const {},
    this.sessionRanges = const [],
  });

  final Set<String> trackIds;
  final Set<String> playlistIds;
  final List<TimeRange> sessionRanges;

  static const ExclusionSnapshot none = ExclusionSnapshot();

  @override
  bool isExcluded(ListenEvent e) {
    if (trackIds.contains(e.trackId)) return true;
    if (e.contextType == ContextType.playlist &&
        e.contextId != null &&
        playlistIds.contains(e.contextId)) {
      return true;
    }
    for (final r in sessionRanges) {
      if (r.contains(e.startedAtUtc)) return true;
    }
    return false;
  }
}
