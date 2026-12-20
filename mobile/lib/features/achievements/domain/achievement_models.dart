import '../../../design/zen/rarity.dart';
import 'metrics.dart';
import 'rank_tier.dart';

/// Plate families for badges. Each family has its own silhouette; combined with
/// rank tier, emblem glyph and rarity effect this yields 100+ distinct looks.
enum BadgeFamily { shield, medal, cup, hex, vinyl, crown, wings, star }

enum AchCategory {
  volume('Plays'),
  time('Time'),
  streak('Streaks'),
  discovery('Discovery'),
  taste('Taste'),
  habits('Habits'),
  social('Social'),
  special('Special');

  const AchCategory(this.label);
  final String label;
}

/// A measurable, rank-tiered milestone ("Play 100 songs" -> Gold shield).
class Milestone {
  const Milestone({
    required this.id,
    required this.name,
    required this.desc,
    required this.category,
    required this.metric,
    required this.threshold,
    required this.tier,
    required this.family,
    required this.glyph,
    this.hidden = false,
  });

  final String id;
  final String name;
  final String desc;
  final AchCategory category;
  final Metric metric;
  final double threshold;
  final RankTier tier;
  final BadgeFamily family;

  /// Name of a ZenIcon (kept as a string so this layer stays Flutter-free).
  final String glyph;

  /// Hidden until unlocked (surprise specials).
  final bool hidden;

  Rarity get rarity => tier.rarity;
}

/// One requirement of a title. Either a [metric] threshold or a language share.
class TitleCond {
  const TitleCond(this.metric, this.min, {this.max}) : language = null;
  const TitleCond.lang(String this.language, this.min, {this.max}) : metric = null;

  final Metric? metric;
  final String? language;
  final double min;
  final double? max;
}

/// A player title: identity label earned from listening style.
class TitleDef {
  const TitleDef({
    required this.id,
    required this.name,
    required this.desc,
    required this.rarity,
    required this.glyph,
    required this.category,
    required this.conds,
  });

  final String id;
  final String name;
  final String desc;
  final Rarity rarity;
  final String glyph;
  final AchCategory category;
  final List<TitleCond> conds;
}
