import '../../../design/zen/rarity.dart';
import 'achievement_models.dart';
import 'metrics.dart';
import 'milestone_catalog.dart';
import 'title_catalog.dart';

class MilestoneStatus {
  const MilestoneStatus(this.def, this.value);
  final Milestone def;
  final double value;
  bool get unlocked => value >= def.threshold;
  double get progress => def.threshold <= 0 ? 1 : (value / def.threshold).clamp(0.0, 1.0);
}

class TitleStatus {
  const TitleStatus(this.def, this.earned, this.progress);
  final TitleDef def;
  final bool earned;
  final double progress;
}

class AchievementSnapshot {
  const AchievementSnapshot({required this.milestones, required this.titles, required this.stats});
  final List<MilestoneStatus> milestones;
  final List<TitleStatus> titles;
  final LifetimeStats stats;

  List<MilestoneStatus> get unlockedMilestones => [for (final m in milestones) if (m.unlocked) m];
  List<TitleStatus> get earnedTitles => [for (final t in titles) if (t.earned) t];
  int get unlockedCount => milestones.where((m) => m.unlocked).length;
}

abstract final class AchievementEngine {
  static double _condValue(LifetimeStats s, TitleCond c) =>
      c.language != null ? s.languageShare(c.language!) : s.value(c.metric!);

  static bool _ok(LifetimeStats s, TitleCond c) {
    final v = _condValue(s, c);
    if (v < c.min) return false;
    final mx = c.max;
    return mx == null || v <= mx;
  }

  static double _condProgress(LifetimeStats s, TitleCond c) {
    if (_ok(s, c)) return 1;
    final v = _condValue(s, c);
    final mx = c.max;
    if (mx != null && v > mx) return v <= 0 ? 0 : (mx / v).clamp(0.0, 1.0);
    return c.min <= 0 ? 0 : (v / c.min).clamp(0.0, 1.0);
  }

  /// Two phases: milestones first, so "collect N badges" titles can use the count.
  static AchievementSnapshot evaluate(LifetimeStats stats) {
    final ms = [for (final m in kMilestones) MilestoneStatus(m, stats.value(m.metric))];
    final s2 = stats.withUnlocked(ms.where((m) => m.unlocked).length);
    final ts = <TitleStatus>[];
    for (final t in kTitles) {
      final earned = t.conds.every((c) => _ok(s2, c));
      final prog = t.conds.isEmpty
          ? 1.0
          : t.conds.map((c) => _condProgress(s2, c)).reduce((a, b) => a < b ? a : b);
      ts.add(TitleStatus(t, earned, earned ? 1 : prog));
    }
    return AchievementSnapshot(milestones: ms, titles: ts, stats: s2);
  }

  /// The title to show by default: rarest earned, preferring more specific
  /// (more conditions) ones on ties, then the one whose conditions the user
  /// exceeds most (their strongest identity).
  static TitleDef? suggestTitle(AchievementSnapshot snap) {
    TitleStatus? best;
    var bestScore = -1.0;
    for (final t in snap.earnedTitles) {
      final score = t.def.rarity.index * 100 + t.def.conds.length * 10 + _margin(snap.stats, t.def);
      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    return best?.def;
  }

  static double _margin(LifetimeStats s, TitleDef t) {
    var m = 0.0;
    for (final c in t.conds) {
      if (c.min > 0) m += ((_condValue(s, c) / c.min) - 1).clamp(0.0, 5.0);
    }
    return m / (t.conds.isEmpty ? 1 : t.conds.length);
  }

  /// Next milestones the user is closest to (for "almost there" UI).
  static List<MilestoneStatus> nextUp(AchievementSnapshot s, {int take = 3}) {
    final open = [for (final m in s.milestones) if (!m.unlocked && m.progress > 0 && !m.def.hidden) m]
      ..sort((a, b) => b.progress.compareTo(a.progress));
    return open.take(take).toList();
  }

  static Rarity rarityOfBest(AchievementSnapshot s) {
    var r = Rarity.common;
    for (final m in s.unlockedMilestones) {
      if (m.def.rarity.index > r.index) r = m.def.rarity;
    }
    return r;
  }
}
