import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Opt in on a profile build with --dart-define=ZENIFY_PROFILE=true.
/// No listener, timer, network call or telemetry in ordinary builds.
class PerformanceProbe {
  static const enabled = kProfileMode && bool.fromEnvironment('ZENIFY_PROFILE');
  final _build = <int>[];
  final _raster = <int>[];
  final _total = <int>[];
  int _missed = 0;
  final int budgetUs;
  PerformanceProbe(this.budgetUs);

  static void start(Stopwatch launch) {
    final binding = SchedulerBinding.instance;
    final hz =
        binding.platformDispatcher.views.firstOrNull?.display.refreshRate ?? 60;
    final probe = PerformanceProbe((1000000 / (hz > 0 ? hz : 60)).round());
    binding.addTimingsCallback(probe.collect);
    binding.addPostFrameCallback((_) {
      debugPrint('[ZenPerf] dart_first_frame_ms=${launch.elapsedMilliseconds}');
    });
  }

  void collect(List<FrameTiming> frames) {
    for (final frame in frames) {
      final line = add(
        frame.buildDuration.inMicroseconds,
        frame.rasterDuration.inMicroseconds,
        frame.totalSpan.inMicroseconds,
      );
      if (line != null) debugPrint(line);
    }
  }

  @visibleForTesting
  String? add(int ui, int gpu, int span) {
    _build.add(ui);
    _raster.add(gpu);
    _total.add(span);
    if (ui > budgetUs || gpu > budgetUs) _missed++;
    if (_build.length < 240) return null;
    String tails(List<int> a) {
      a.sort();
      return [
        50,
        95,
        99,
      ].map((percent) => a[(a.length * percent / 100).ceil() - 1]).join('/');
    }

    final line =
        '[ZenPerf] n=240 budget_us=$budgetUs over_stage_budget=$_missed p50/p95/p99_us build=${tails(_build)} raster=${tails(_raster)} total=${tails(_total)}';
    _build.clear();
    _raster.clear();
    _total.clear();
    _missed = 0;
    return line;
  }
}
