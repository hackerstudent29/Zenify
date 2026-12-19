part of '../lyrics_sheet.dart';

// Keep rows hit-testable during a follow. The stock driven activity blocks
// taps for the whole glide, including the slow final part of the motion.
class _LyricGlide extends DrivenScrollActivity {
  _LyricGlide(super.delegate, {
    required super.from, required super.to, required super.duration,
    required super.curve, required super.vsync,
  });

  @override
  bool get shouldIgnorePointer => false;
}

class _LyricScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics,
      ScrollContext context, ScrollPosition? oldPosition) =>
      _LyricPosition(physics: physics, context: context, oldPosition: oldPosition);
}

class _LyricPosition extends ScrollPositionWithSingleContext {
  _LyricPosition({required super.physics, required super.context, super.oldPosition});

  @override
  Future<void> animateTo(double to, {required Duration duration, required Curve curve}) {
    if (curve is! _TravelCurve || (pixels - to).abs() < physics.toleranceFor(this).distance) {
      return super.animateTo(to, duration: duration, curve: curve);
    }
    final glide = _LyricGlide(this, from: pixels, to: to,
        duration: duration, curve: curve, vsync: context.vsync);
    beginActivity(glide);
    return glide.done;
  }

  @override
  ScrollHoldController hold(VoidCallback holdCancelCallback) {
    // A pointer down alone must not discard the current velocity and row
    // offsets. A winning drag still replaces the glide through super.drag.
    if (activity is _LyricGlide) return _LyricTouch(holdCancelCallback);
    return super.hold(holdCancelCallback);
  }
}

class _LyricTouch implements ScrollHoldController {
  const _LyricTouch(this.onRelease);
  final VoidCallback onRelease;

  @override
  void cancel() => onRelease();
}

// Row opacity multiplies the painter ink. Inactive rows stay legible at
// the focus position and gradually recede, independently of controls.
const _upcomingDepth = [1.0, .96, .82, .69, .57, .49, .43, .38];
const _completedDepth = [1.0, .86, .66, .52, .42];

double _rowDepth(int distance, bool past) {
  final levels = past ? _completedDepth : _upcomingDepth;
  return levels[math.min(distance.abs(), levels.length - 1)];
}

/// Damped curve used for UI reveal and existing dot transitions.
class _SpringCurve extends Curve {
  _SpringCurve({
    double stiffness = 170,
    double ratio = 0.82,
    double settle = 0.85,
  }) : _settle = settle,
       _sim = SpringSimulation(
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

/// A time-parametric cubic. Solve X for each frame so the steeper travel
/// near the first third and the long deceleration are independent of refresh rate.
/// Control points were fitted to several moving lyric blocks in the recordings.
class _TravelCurve extends Curve {
  const _TravelCurve([this.initialSlope = 0.0]);
  final double initialSlope;
  static const double _x1 = .459;
  static const double _x2 = .020;
  static const double _y2 = 1.0;
  double get _y1 => initialSlope * _x1;

  static double _axis(double t, double a, double b) {
    final u = 1.0 - t;
    return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
  }

  static double _rate(double t, double a, double b) {
    final u = 1.0 - t;
    return 3 * (u * u * a + 2 * u * t * (b - a) + t * t * (1 - b));
  }

  static double _solve(double value, double a, double b) {
    if (value <= 0) return 0;
    if (value >= 1) return 1;
    double lo = 0, hi = 1;
    var u = value;
    for (var i = 0; i < 12; i++) {
      final error = _axis(u, a, b) - value;
      if (error.abs() < .0000001) break;
      if (error > 0) {
        hi = u;
      } else {
        lo = u;
      }
      final derivative = _rate(u, a, b);
      final next = derivative > 1e-7 ? u - error / derivative : lo;
      u = next > lo && next < hi ? next : (lo + hi) * .5;
    }
    return u;
  }

  @override
  double transformInternal(double t) =>
      _axis(_solve(t, _x1, _x2), _y1, _y2);

  double timeAt(double progress) =>
      _axis(_solve(progress, _y1, _y2), _x1, _x2);

  double slopeAt(double t) {
    final u = _solve(t, _x1, _x2);
    return _rate(u, _y1, _y2) / _rate(u, _x1, _x2);
  }

  // Phase delays belong to lyric groups. Wrapped rows and backing vocals
  // move as a single object. Blend the remaining delay out on the slow tail.
  double phase(double time, int rank, double durationMs) {
    if (rank <= 0 || time >= 1) return time;
    const delays = [0.0, 32.0, 54.0, 72.0, 88.0, 101.0, 111.0, 119.0, 125.0];
    final delay = delays[math.min(rank, delays.length - 1)] / durationMs;
    final release = 1.0 - _smoothUnit((time - .76) / .24);
    return _unitClamp(time - delay * release);
  }
}

@visibleForTesting
double lyricsScrollTravelCurveAt(double t, {double initialSlope = 0.0,
    int rank = 0, double durationMs = 772.0}) {
  final curve = _TravelCurve(initialSlope.clamp(0.0, 2.1).toDouble());
  return curve.transform(curve.phase(_unitClamp(t), rank, durationMs));
}

final Curve _revealSpring = _SpringCurve(
  stiffness: 150,
  ratio: 0.74,
  settle: 0.7,
);
final Curve _popSpring = _SpringCurve(stiffness: 240, ratio: 0.58, settle: 0.5);


/// Backing vocals / dots opening: a small, lively overshoot.
final Curve _openSpring = _SpringCurve(
  stiffness: 210,
  ratio: 0.78,
  settle: 0.6,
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

