import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// One set of springs for the whole app so motion feels coherent.
abstract final class ZenSprings {
  /// Buttons, toggles: fast, no overshoot.
  static const snappy = SpringDescription(mass: 1, stiffness: 560, damping: 36);

  /// Layout and sheet settling: smooth, tiny overshoot.
  static const smooth = SpringDescription(mass: 1, stiffness: 280, damping: 26);

  /// Reward moments (unlocks, count-ups landing): visibly bouncy.
  static const bouncy = SpringDescription(mass: 1, stiffness: 340, damping: 17);

  /// Large objects (trophies, sheets at full height).
  static const heavy = SpringDescription(mass: 1.4, stiffness: 230, damping: 28);
}

abstract final class ZenDurations {
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 520);
  static const stagger = Duration(milliseconds: 45);
}

abstract final class ZenMotion {
  /// True when the OS "remove animations" / Reduce Motion setting is on.
  static bool reduce(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Cascading entrance delay for list item [index], capped so long lists
  /// never feel slow.
  static Duration stagger(int index) => ZenDurations.stagger * (index > 8 ? 8 : index);
}

/// A tiny wrapper around an unbounded [AnimationController] that animates to a
/// target with a real spring simulation and carries finger velocity across,
/// which is what makes drags and releases feel physical.
class ZenSpring {
  ZenSpring({
    required TickerProvider vsync,
    double initial = 0,
    this.spring = ZenSprings.smooth,
  }) : controller = AnimationController.unbounded(vsync: vsync, value: initial);

  final AnimationController controller;
  final SpringDescription spring;

  double get value => controller.value;
  set value(double v) => controller.value = v;
  Animation<double> get animation => controller;
  bool get isAnimating => controller.isAnimating;

  /// Animate to [target]. [velocity] is in value-units per second.
  TickerFuture animateTo(double target, {double velocity = 0, SpringDescription? using}) {
    final sim = SpringSimulation(using ?? spring, controller.value, target, velocity)
      ..tolerance = const Tolerance(distance: 0.001, velocity: 0.01);
    return controller.animateWith(sim);
  }

  void stop() => controller.stop();
  void dispose() => controller.dispose();
}
