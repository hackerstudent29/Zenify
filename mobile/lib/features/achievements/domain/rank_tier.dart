import '../../../design/zen/rarity.dart';

/// Rank ladder used by every milestone badge (battle-rank style).
/// Bronze -> Legend, nine steps. Rarity follows tier so harder = rarer.
enum RankTier {
  bronze('Bronze', Rarity.common),
  silver('Silver', Rarity.common),
  gold('Gold', Rarity.uncommon),
  platinum('Platinum', Rarity.rare),
  diamond('Diamond', Rarity.rare),
  crown('Crown', Rarity.epic),
  ace('Ace', Rarity.epic),
  maestro('Maestro', Rarity.legendary),
  legend('Legend', Rarity.mythic);

  const RankTier(this.label, this.rarity);
  final String label;
  final Rarity rarity;

  /// Chevron pips shown on the badge: 1 for the first two tiers, up to 3.
  int get pips => index < 2 ? 1 : (index < 5 ? 2 : 3);
}
