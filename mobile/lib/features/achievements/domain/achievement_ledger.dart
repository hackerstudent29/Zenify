import 'dart:convert';
import 'dart:io';

import 'achievement_engine.dart';

String mKey(String id) => 'm:$id';
String tKey(String id) => 't:$id';

/// Persistent record of what the user unlocked and chose to display.
class AchievementLedger {
  AchievementLedger({
    Map<String, int>? unlockedAtMs,
    Set<String>? celebrated,
    this.equippedTitleId,
    List<String>? showcase,
  })  : unlockedAtMs = unlockedAtMs ?? {},
        celebrated = celebrated ?? {},
        showcase = showcase ?? [];

  final Map<String, int> unlockedAtMs;

  /// Unlocks the user has already seen the celebration for.
  final Set<String> celebrated;
  String? equippedTitleId;

  /// Up to [maxShowcase] milestone ids pinned on the profile.
  final List<String> showcase;
  static const int maxShowcase = 3;

  /// Keys unlocked now that are not yet in the ledger.
  List<String> newlyUnlocked(AchievementSnapshot s) => [
        for (final m in s.unlockedMilestones)
          if (!unlockedAtMs.containsKey(mKey(m.def.id))) mKey(m.def.id),
        for (final t in s.earnedTitles)
          if (!unlockedAtMs.containsKey(tKey(t.def.id))) tKey(t.def.id),
      ];

  void record(Iterable<String> keys, DateTime now) {
    for (final k in keys) {
      unlockedAtMs.putIfAbsent(k, () => now.millisecondsSinceEpoch);
    }
  }

  bool unlocked(String key) => unlockedAtMs.containsKey(key);
  List<String> get uncelebrated => [for (final k in unlockedAtMs.keys) if (!celebrated.contains(k)) k];
  void markCelebrated(Iterable<String> keys) => celebrated.addAll(keys);

  /// Pin/unpin a milestone on the profile (keeps order, max 3).
  bool toggleShowcase(String milestoneId) {
    if (showcase.remove(milestoneId)) return true;
    if (!unlocked(mKey(milestoneId)) || showcase.length >= maxShowcase) return false;
    showcase.add(milestoneId);
    return true;
  }

  /// Equip a title (must be earned) or clear it with null.
  bool equipTitle(String? titleId) {
    if (titleId != null && !unlocked(tKey(titleId))) return false;
    equippedTitleId = titleId;
    return true;
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'unlockedAtMs': unlockedAtMs,
        'celebrated': celebrated.toList(),
        'equippedTitleId': equippedTitleId,
        'showcase': showcase,
      };

  factory AchievementLedger.fromJson(Map<String, dynamic> j) {
    final u = <String, int>{};
    final raw = j['unlockedAtMs'];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (k is String && v is num) u[k] = v.toInt();
      });
    }
    return AchievementLedger(
      unlockedAtMs: u,
      celebrated: {for (final c in (j['celebrated'] as List? ?? const [])) c.toString()},
      equippedTitleId: j['equippedTitleId']?.toString(),
      showcase: [for (final c in (j['showcase'] as List? ?? const [])) c.toString()].take(maxShowcase).toList(),
    );
  }
}

/// Atomic JSON persistence (write temp, then rename) that survives crashes and
/// corrupt files (a bad file is moved aside, never crashes the app).
class AchievementLedgerStore {
  const AchievementLedgerStore(this.file);
  final File file;

  Future<AchievementLedger> load() async {
    try {
      if (!await file.exists()) return AchievementLedger();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) return AchievementLedger.fromJson(decoded);
    } catch (_) {
      try {
        await file.rename('${file.path}.corrupt');
      } catch (_) {}
    }
    return AchievementLedger();
  }

  Future<void> save(AchievementLedger l) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(l.toJson()), flush: true);
    await tmp.rename(file.path);
  }
}
