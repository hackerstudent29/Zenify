
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'zen_glass.dart';

/// Pure decision logic, separated so it can be unit-tested.
class GlassGovernor {
  GlassGovernor({this.window = 90, this.jankMs = 20, this.jankShare = 0.25});

  final int window;
  final double jankMs;
  final double jankShare;
  int _frames = 0;
  int _janky = 0;

  /// Feed one frame's total (build + raster) duration. Returns a lower strength
  /// when sustained jank is detected, otherwise [current]. Never steps up.
  GlassStrength record(double frameMs, GlassStrength current) {
    _frames++;
    if (frameMs > jankMs) _janky++;
    if (_frames < window) return current;
    final bad = _janky / _frames >= jankShare;
    _frames = 0;
    _janky = 0;
    if (!bad || current == GlassStrength.off) return current;
    return GlassStrength.values[current.index - 1];
  }
}

/// Provides [ZenGlassScope] and automatically lowers glass strength on devices
/// that cannot keep up (blur is the most expensive thing Replay draws).
class ZenAdaptiveGlass extends StatefulWidget {
  const ZenAdaptiveGlass({super.key, required this.initial, required this.child});
  final GlassStrength initial;
  final Widget child;

  @override
  State<ZenAdaptiveGlass> createState() => _ZenAdaptiveGlassState();
}

class _ZenAdaptiveGlassState extends State<ZenAdaptiveGlass> {
  late GlassStrength _s = widget.initial;
  final GlassGovernor _gov = GlassGovernor();
  late final TimingsCallback _cb = _onTimings;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_cb);
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || _s == GlassStrength.off) return;
    var next = _s;
    for (final t in timings) {
      next = _gov.record(t.totalSpan.inMicroseconds / 1000.0, next);
    }
    if (next != _s) setState(() => _s = next);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_cb);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ZenGlassScope(strength: _s, child: widget.child);
}
