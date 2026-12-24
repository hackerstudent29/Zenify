/// Badge plate silhouettes on a 100x100 grid, in the Zen shape DSL
/// (see ZenIcon). Absolute coordinates; 'O cx cy r' is a circle.
abstract final class BadgeGeometry {
  // ---- Rank shield (outer rim + inner face)
  static const shieldOuter =
      'fM50 3L90 15L90 53C90 74 73 88 50 98C27 88 10 74 10 53L10 15Z';
  static const shieldInner =
      'fM50 11L82 21L82 53C82 69 69 80 50 89C31 80 18 69 18 53L18 21Z';

  // ---- Medal (circle + ribbon tails)
  static const medalRibbonL = 'fM24 4L45 4L58 50L38 56Z';
  static const medalRibbonR = 'fM76 4L55 4L42 50L62 56Z';
  static const medalOuter = 'fO 50 62 35';
  static const medalInner = 'fO 50 62 27';

  // ---- Cup (trophy): bowl, stem, base, plinth; handles are strokes
  static const cupBowl =
      'fM24 10H76V40C76 59 64 70 50 70C36 70 24 59 24 40Z';
  static const cupBowlInner =
      'fM30 16H70V40C70 55 61 64 50 64C39 64 30 55 30 40Z';
  static const cupStem = 'fM43 70H57L59 82H41Z';
  static const cupBase = 'fM30 82H70L75 92H25Z';
  static const cupPlinth = 'fM22 92H78V98H22Z';
  static const cupHandleL = 'M24 18H12C12 38 18 46 29 50';
  static const cupHandleR = 'M76 18H88C88 38 82 46 71 50';

  // ---- Hex gem plate
  static const hexOuter = 'fM50 3L91 26L91 74L50 97L9 74L9 26Z';
  static const hexInner = 'fM50 12L83 31L83 69L50 88L17 69L17 31Z';
  static const hexFacetA = 'fM50 12L83 31L50 50Z';
  static const hexFacetB = 'fM17 31L50 50L17 69Z';

  // ---- Crown plate: round plate with crown topper
  static const crownPlateOuter = 'fO 50 60 33';
  static const crownPlateInner = 'fO 50 60 26';
  static const crownTopper = 'fM22 36L28 10L40 24L50 4L60 24L72 10L78 36Z';

  // ---- Wing plate: round plate (wings drawn separately)
  static const wingPlateOuter = 'fO 50 54 34';
  static const wingPlateInner = 'fO 50 54 27';

  // ---- Star plate
  static const starOuter = 'fM50 3L62 35L96 37L69 58L79 92L50 72L21 92L31 58L4 37L38 35Z';
  static const starInner = 'fM50 14L59 40L86 42L64 58L72 84L50 68L28 84L36 58L14 42L41 40Z';

  // ---- Left wing (mirrored for the right side by the painter). Extends to
  // x = -18 so the painter scales the whole badge down when wings are shown.
  static const wingLeft =
      'fM30 46C21.4 36 7.6 30 -18.2 8C-4.4 10 7.6 14 18 22C7.6 20 -4.4 22 -16.4 28C-2.7 28 9.4 32 19.7 38C9.4 38 -1 42 -11.3 50C0.8 48 12.8 48 23.1 50C12.8 52 4.2 58 -2.7 68C9.4 62 21.4 58 31 58Z';

  // ---- Tier toppers / ornaments
  static const smallCrown = 'fM36 14L40 3L46 10L50 0L54 10L60 3L64 14Z';
  static const gem = 'fM50 0L58 8L50 18L42 8Z';
}
