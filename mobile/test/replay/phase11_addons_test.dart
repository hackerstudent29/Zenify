import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/features/replay/domain/replay_aggregate.dart';
import 'package:mobile/features/replay/domain/replay_period.dart';
import 'package:mobile/features/replay/domain/services/weekly_digest_service.dart';

ReplayAggregate _createMockAggregate({
  int totalListenedMs = 18000000, // 300 min = 5 hours
  int totalQualifiedPlays = 60,
}) {
  return ReplayAggregate(
    period: ReplayPeriod.month(DateTime.utc(2026, 11, 1)),
    totalListenedMs: totalListenedMs,
    totalQualifiedPlays: totalQualifiedPlays,
    totalStarts: totalQualifiedPlays + 5,
    topArtists: const [
      ArtistStat(
        artistName: 'Anirudh Ravichander',
        listenedMs: 9000000,
        qualifiedPlays: 30,
        trackCount: 8,
      ),
    ],
    topSongs: const [],
    topAlbums: const [],
    topComposers: const [],
    topSingers: const [],
    daypart: DaypartStat(
      morningMs: 4000000,
      afternoonMs: 4000000,
      eveningMs: 4000000,
      nightMs: 0,
      peakHour: 20,
      hourlyMs: List.filled(24, 0),
    ),
    dayOfWeekMinutes: const {},
    heatmapDays: const {},
    dayTopSongs: const {},
    loops: const [],
    heavyRotation: const [],
    skips: const [],
    discovery: const DiscoveryStat(
      totalArtistsCount: 12,
      newArtistsCount: 4,
      newRatio: 0.33,
    ),
    geography: const [],
    decades: const DecadesStat(
      twentiesMs: 0,
      tensMs: 0,
      thousandsMs: 0,
      classicsMs: 0,
    ),
    offlineDataSavedBytes: 15000000,
    completionRate: 0.88,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 11: Weekly Replay Digest (F27)', () {
    test('F27: WeeklyDigestService date math, title, body, and storage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // Wednesday Nov 18, 2026 -> Next Sunday is Nov 22, 2026 at 20:00:00
      final wednesday = DateTime(2026, 11, 18, 14, 30);
      final sundayTarget = WeeklyDigestService.getNextSunday8PM(wednesday);

      expect(sundayTarget.weekday, equals(DateTime.sunday));
      expect(sundayTarget.day, equals(22));
      expect(sundayTarget.hour, equals(20));
      expect(sundayTarget.minute, equals(0));

      // Sunday Nov 22 at 18:00 (before 8 PM) -> Today at 20:00
      final sundayBefore8 = DateTime(2026, 11, 22, 18, 0);
      final sameDayTarget = WeeklyDigestService.getNextSunday8PM(sundayBefore8);
      expect(sameDayTarget.day, equals(22));
      expect(sameDayTarget.hour, equals(20));

      // Sunday Nov 22 at 21:00 (after 8 PM) -> Next Sunday Nov 29 at 20:00
      final sundayAfter8 = DateTime(2026, 11, 22, 21, 0);
      final nextWeekTarget = WeeklyDigestService.getNextSunday8PM(sundayAfter8);
      expect(nextWeekTarget.day, equals(29));
      expect(nextWeekTarget.hour, equals(20));

      // Message generation
      final agg = _createMockAggregate();
      final title = WeeklyDigestService.buildDigestTitle();
      expect(title, contains('Ready'));

      final body = WeeklyDigestService.buildDigestBody(agg);
      expect(body, contains('Anirudh Ravichander'));
      expect(body, contains('5.0h this week'));

      // Schedule into prefs
      final scheduled = await WeeklyDigestService.scheduleWeeklyDigest(
        weekAggregate: agg,
        now: wednesday,
        prefs: prefs,
      );
      expect(scheduled, isTrue);
      expect(prefs.getInt(WeeklyDigestService.lastScheduledKey), equals(sundayTarget.millisecondsSinceEpoch));
    });
  });
}
