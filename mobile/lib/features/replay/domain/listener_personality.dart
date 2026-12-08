import '../../../design/zen/zen_icons.dart';
import 'replay_aggregate.dart';

/// Breakdown pillar powering the Listener Personality detail sheet.
class PersonalityFactor {
  const PersonalityFactor({
    required this.icon,
    required this.title,
    required this.value,
    required this.detail,
  });

  final ZenIcon icon;
  final String title;
  final String value;
  final String detail;
}

/// Canonical listener archetype derived from a [ReplayAggregate].
class ListenerPersonality {
  const ListenerPersonality({
    required this.id,
    required this.name,
    required this.reason,
    required this.badge,
    required this.icon,
  });

  final String id;
  final String name;
  final String reason;
  final String badge;
  final ZenIcon icon;

  static ListenerPersonality compute(ReplayAggregate s) {
    final totalMs = s.totalListenedMs;
    final lateNightMs = s.daypart.nightMs;
    if (totalMs > 0 && (lateNightMs / totalMs) >= 0.40) {
      final pct = ((lateNightMs / totalMs) * 100).round();
      return ListenerPersonality(
        id: 'midnight_melodist',
        name: 'Midnight Melodist',
        reason: '$pct% of your listening happens after 10 PM.',
        badge: 'AFTER HOURS',
        icon: ZenIcon.moon,
      );
    }

    final topSong = s.topSongs.isNotEmpty ? s.topSongs.first : null;
    final totalPlays = s.totalQualifiedPlays;
    final loopRuns = s.loops.isNotEmpty ? s.loops.first.consecutiveRuns : 0;
    if ((topSong != null && totalPlays > 0 && (topSong.qualifiedPlays / totalPlays) >= 0.12) ||
        loopRuns >= 5) {
      return const ListenerPersonality(
        id: 'loyal_looper',
        name: 'Loyal Looper',
        reason: 'You keep your deepest favorites on continuous repeat.',
        badge: 'ON REPEAT',
        icon: ZenIcon.repeat,
      );
    }

    final newRatio = s.discovery.newRatio;
    final newArtists = s.discovery.newArtistsCount;
    if (newRatio >= 0.40 || newArtists >= 25) {
      return ListenerPersonality(
        id: 'explorer',
        name: 'Explorer',
        reason: 'You discovered $newArtists new artists in this window.',
        badge: 'TRAILBLAZER',
        icon: ZenIcon.compass,
      );
    }

    final daytimeMs = s.daypart.morningMs + s.daypart.afternoonMs;
    final totalSkips = s.skips.fold<int>(0, (sum, sk) => sum + sk.skipCount);
    final skipRate = (totalPlays + totalSkips) > 0 ? (totalSkips / (totalPlays + totalSkips)) : 0.0;
    final daytimeShare = totalMs > 0 ? (daytimeMs / totalMs) : 0.0;
    if (s.completionRate >= 0.85 && skipRate <= 0.08 && daytimeShare >= 0.50) {
      return const ListenerPersonality(
        id: 'beat_chaser',
        name: 'Beat Chaser',
        reason: 'You let songs play cleanly through to the very last beat.',
        badge: 'DEEP FLOW',
        icon: ZenIcon.bolt,
      );
    }

    return const ListenerPersonality(
      id: 'steady_soul',
      name: 'Steady Soul',
      reason: 'Calm, reliable rhythm with balanced artists and steady focus.',
      badge: 'BALANCED',
      icon: ZenIcon.sparkle,
    );
  }

  /// Four live metrics explaining how this archetype was calculated.
  static List<PersonalityFactor> factors(ReplayAggregate s) {
    final totalMs = s.totalListenedMs;
    final nightPct = totalMs > 0 ? ((s.daypart.nightMs / totalMs) * 100).round() : 0;
    final finishPct = (s.completionRate * 100).round().clamp(0, 100);
    final totalSkips = s.skips.fold<int>(0, (sum, sk) => sum + sk.skipCount);
    final skipPct = s.totalStarts > 0 ? ((totalSkips / s.totalStarts) * 100).round().clamp(0, 100) : 0;
    final newPct = (s.discovery.newRatio * 100).round().clamp(0, 100);
    final topRepeat = s.loops.isNotEmpty
        ? '${s.loops.first.consecutiveRuns}× loop'
        : '${s.heavyRotation.length} heavy';

    return [
      PersonalityFactor(
        icon: s.daypart.peakHour >= 6 && s.daypart.peakHour < 18 ? ZenIcon.sun : ZenIcon.moon,
        title: 'Listening Rhythm',
        value: '$nightPct% night',
        detail: 'Peak hour is ${_fmtHour(s.daypart.peakHour)} across your active sessions.',
      ),
      PersonalityFactor(
        icon: ZenIcon.check,
        title: 'Skip Discipline',
        value: '$finishPct% done · $skipPct% skip',
        detail: 'Compares full natural finishes against early track skips.',
      ),
      PersonalityFactor(
        icon: ZenIcon.compass,
        title: 'Artist & Genre Breadth',
        value: '${s.topArtists.length} artists · $newPct% new',
        detail: '${s.discovery.newArtistsCount} fresh artists explored vs returning favorites.',
      ),
      PersonalityFactor(
        icon: ZenIcon.repeat,
        title: 'Replay Loyalty',
        value: topRepeat,
        detail: '${s.heavyRotation.length} songs in heavy rotation (${s.loops.length} loop streaks).',
      ),
    ];
  }

  static String _fmtHour(int h) {
    final ap = h >= 12 ? 'PM' : 'AM';
    final hh = h % 12 == 0 ? 12 : h % 12;
    return '$hh $ap';
  }
}
