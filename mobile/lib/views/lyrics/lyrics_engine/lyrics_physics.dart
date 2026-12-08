part of '../lyrics_sheet.dart';

class _Depth {
  const _Depth(this.o, this.b, this.s);
  final double o, b, s;

  @override
  bool operator ==(Object other) =>
      other is _Depth && other.o == o && other.b == b && other.s == s;
  @override
  int get hashCode => Object.hash(o, b, s);
}

// Upcoming lyrics become progressively softer.
// Values multiply the paragraph's base opacity.
const _after = [
  _Depth(.94, 0, 1),
  _Depth(.74, 0, 1),
  _Depth(.55, 0, 1),
  _Depth(.39, 0, 1),
  _Depth(.27, 0, 1),
  _Depth(.17, 0, 1),
];

// Completed lyrics retain white glyphs but fade
// as they move towards and beyond the header.
const _before = [
  _Depth(.68, 0, 1),
  _Depth(.36, 0, 1),
  _Depth(.17, 0, 1),
  _Depth(.08, 0, 1),
];

_Depth _depthFor(
  int dist,
  bool current,
  bool manual,
  bool unsynced,
  bool reduce,
) {
  if (current || unsynced) return const _Depth(1, 0, 1);
  if (manual) return const _Depth(1, 0, 1);
  if (dist == 0) return const _Depth(1, 0, 1);
  final d = dist > 0
      ? _after[math.min(dist, _after.length) - 1]
      : _before[math.min(-dist, _before.length) - 1];
  return reduce ? _Depth(d.o, 0, 1) : d;
}

/// Damped curve used for UI reveal and existing dot transitions.
class _SpringCurve extends Curve {
  _SpringCurve({
    double stiffness = 170,
    double ratio = 0.82,
    this._settle = 0.85,
  }) : _sim = SpringSimulation(
         SpringDescription.withDampingRatio(
           mass: 1,
           stiffness: stiffness,
           ratio: ratio,
         ),
         0,
         1,
         0,
       );
  final SpringSimulation _sim;
  final double _settle;
  @override
  double transformInternal(double t) => t >= 1 ? 1 : _sim.x(t * _settle);
}

/// Monotone cubic Hermite scroll curve matched to the measured upward lyric
/// travel (fast middle around 41% at ~180 ms, 82% at ~330 ms, quiet landing).
class _TravelCurve extends Curve {
  const _TravelCurve();

  static const _times = [0.0, .08, .16, .22, .28, .35, .44, .60, .78, 1.0];
  static const _values = [0.0, .025, .15, .39, .62, .76, .85, .94, .983, 1.0];

  static double _slope(int i) {
    if (i == 0 || i == _times.length - 1) return 0.0;
    final left = (_values[i] - _values[i - 1]) / (_times[i] - _times[i - 1]);
    final right = (_values[i + 1] - _values[i]) / (_times[i + 1] - _times[i]);
    if (left + right == 0) return 0.0;
    return 2.0 * left * right / (left + right);
  }

  @override
  double transformInternal(double t) {
    final p = t.clamp(0.0, 1.0).toDouble();
    var i = 0;
    while (i < _times.length - 2 && p > _times[i + 1]) {
      i++;
    }
    final span = _times[i + 1] - _times[i];
    final u = (p - _times[i]) / span;
    final u2 = u * u;
    final u3 = u2 * u;
    return (2 * u3 - 3 * u2 + 1) * _values[i] +
        (u3 - 2 * u2 + u) * span * _slope(i) +
        (3 * u2 - 2 * u3) * _values[i + 1] +
        (u3 - u2) * span * _slope(i + 1);
  }
}

const Curve _glideTravel = _TravelCurve();
final Curve _nativeLyricSpring = _SpringCurve(stiffness: 175, ratio: 1.0, settle: 0.78);

@visibleForTesting
double lyricsScrollTravelCurveAt(double t) =>
    _glideTravel.transform(t.clamp(0.0, 1.0).toDouble());
final Curve _revealSpring = _SpringCurve(
  stiffness: 150,
  ratio: 0.74,
  settle: 0.7,
);
final Curve _popSpring = _SpringCurve(stiffness: 240, ratio: 0.58, settle: 0.5);
final Curve _thumbSpring = _SpringCurve(
  stiffness: 220,
  ratio: 0.7,
  settle: 0.6,
);


/// Backing vocals / dots opening: a small, lively overshoot.
final Curve _openSpring = _SpringCurve(
  stiffness: 210,
  ratio: 0.78,
  settle: 0.6,
);

/// Backing vocals / dots closing: critically damped, no bounce.
final Curve _closeSpring = _SpringCurve(
  stiffness: 170,
  ratio: 1.0,
  settle: 0.55,
);

double _dotBackOut(double x, [double overshoot = 1.25]) {
  final t = _unitClamp(x) - 1.0;
  final s = 1.70158 * overshoot;
  return t * t * ((s + 1) * t + s) + 1;
}

// ---------------------------------------------------------------------------
// Display items (lines + interludes)
// ---------------------------------------------------------------------------

class _Item {
  const _Item.line(
    this.start,
    this.end,
    this.line, {
    this.right = false,
    this.center = false,
    this.backing = false,
    this.grouped = false,
    this.scrollAnchor,
  }) : interlude = false;
  const _Item.gap(this.start, this.end, {this.scrollAnchor})
    : interlude = true,
      line = null,
      right = false,
      center = true,
      backing = false,
      grouped = false;
  final bool interlude;
  final double start; // seconds
  final double end; // seconds
  final LyricLine? line;
  final bool right;
  final bool center;
  final bool backing;

  /// Part of a run of 2+ bracketed lines: shown like normal lyrics (always
  /// visible, no reveal / hide animation).
  final bool grouped;

  /// Scroll focus index of the parent lyric group so backing vocals / grouped
  /// phrases stay anchored without scrolling the lead line off-screen.
  final int? scrollAnchor;

  /// Only a SINGLE bracketed line (or the dots) opens / closes with animation.
  bool get collapsible => interlude || (backing && !grouped);
}

