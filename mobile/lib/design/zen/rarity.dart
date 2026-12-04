/// Six rarity levels (pure Dart, shared by the achievement domain and the UI).
///
/// Effects escalate with rarity: basic ones are calm and static, rare+ shimmer,
/// epic+ pulse, legendary+ sparkle, mythic is prismatic.
enum Rarity {
  common('Common'),
  uncommon('Uncommon'),
  rare('Rare'),
  epic('Epic'),
  legendary('Legendary'),
  mythic('Mythic');

  const Rarity(this.label);
  final String label;

  /// 0 = no animated effect at all (common/uncommon stay clean and static).
  int get effectLevel => const [0, 0, 1, 2, 3, 4][index];
}
