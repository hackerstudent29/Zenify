import 'package:flutter/widgets.dart';

import '../domain/achievement_ledger.dart';
import '../domain/milestone_catalog.dart';
import '../domain/title_catalog.dart';
import 'unlock_celebration.dart';
import 'zen_badge.dart';

/// Turns ledger keys ("m:plays-100", "t:night-1") into celebration items.
List<UnlockItem> unlockItemsForKeys(Iterable<String> keys) {
  final out = <UnlockItem>[];
  for (final k in keys) {
    if (k.startsWith('m:')) {
      final m = kMilestoneById[k.substring(2)];
      if (m == null) continue;
      out.add(UnlockItem(
        name: m.name,
        desc: m.desc,
        rarity: m.rarity,
        kindLabel: m.tier.label,
        visual: ZenBadge.milestone(m, size: 210),
      ));
    } else if (k.startsWith('t:')) {
      final t = kTitleById[k.substring(2)];
      if (t == null) continue;
      out.add(UnlockItem(
        name: t.name,
        desc: t.desc,
        rarity: t.rarity,
        kindLabel: 'New title',
        visual: Padding(padding: const EdgeInsets.symmetric(horizontal: 28), child: ZenTitlePlate.title(t)),
      ));
    }
  }
  // biggest moments last, so the best reveal is the finale
  out.sort((a, b) => a.rarity.index.compareTo(b.rarity.index));
  return out;
}

/// Shows celebrations for [keys] then reports them as seen via [onSeen].
Future<void> celebrateUnlocks(BuildContext context, Iterable<String> keys, Future<void> Function(Iterable<String>) onSeen) async {
  final list = keys.toList();
  if (list.isEmpty) return;
  await showUnlockCelebrations(context, unlockItemsForKeys(list));
  await onSeen(list);
}

/// Key helpers re-exported for pages.
String milestoneKey(String id) => mKey(id);
String titleKey(String id) => tKey(id);
