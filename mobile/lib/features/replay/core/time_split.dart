/// A slice of a listen that falls inside exactly one local hour.
class HourSlice {
  const HourSlice(this.start, this.dayKey, this.weekday, this.hour, this.ms);

  /// Local wall-clock instant at which this slice begins.
  final DateTime start;

  /// 'YYYY-MM-DD' of the local wall clock.
  final String dayKey;

  /// DateTime.monday (1) .. DateTime.sunday (7).
  final int weekday;

  /// 0..23 local hour.
  final int hour;

  /// Milliseconds of listening credited to this hour.
  final int ms;
}

String _two(int v) => v < 10 ? '0$v' : '$v';

/// Splits [ms] of listening that began at [startWall] (local wall clock,
/// expressed as a UTC-flagged DateTime) across hour (and therefore day)
/// boundaries. A 10:55 PM start with 20 minutes listened yields
/// 5 min in hour 22 and 15 min in hour 23.
///
/// Sum of returned slices always equals [ms]. Guards against absurd values so
/// a corrupt event can never loop for long.
List<HourSlice> splitMsAcrossHours(DateTime startWall, int ms) {
  if (ms <= 0) return const [];
  // A single play cannot sensibly exceed 12h; clamp to keep the loop bounded.
  var remaining = ms > 43200000 ? 43200000 : ms;
  final out = <HourSlice>[];
  var cursor = startWall;
  while (remaining > 0) {
    final intoHour = cursor.minute * 60000 + cursor.second * 1000 + cursor.millisecond;
    final left = 3600000 - intoHour;
    final take = remaining < left ? remaining : left;
    out.add(HourSlice(
      cursor,
      '${cursor.year.toString().padLeft(4, '0')}-${_two(cursor.month)}-${_two(cursor.day)}',
      cursor.weekday,
      cursor.hour,
      take,
    ));
    remaining -= take;
    cursor = cursor.add(Duration(milliseconds: take));
  }
  return out;
}

/// Daypart for a local hour. Late night = 22:00..04:59.
enum DaypartKind { morning, afternoon, evening, lateNight }

DaypartKind daypartOfHour(int hour) {
  if (hour >= 5 && hour < 12) return DaypartKind.morning;
  if (hour >= 12 && hour < 17) return DaypartKind.afternoon;
  if (hour >= 17 && hour < 22) return DaypartKind.evening;
  return DaypartKind.lateNight;
}
