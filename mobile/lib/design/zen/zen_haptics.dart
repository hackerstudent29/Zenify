import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Central haptic map so feedback is consistent (and can be switched off).
abstract final class ZenHaptics {
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  static void _run(Future<void> Function() f) {
    if (!enabled.value) return;
    f().catchError((_) {});
  }

  /// Taps on buttons and cards.
  static void tap() => _run(HapticFeedback.lightImpact);

  /// Scrubbing, segmented changes, ticks.
  static void tick() => _run(HapticFeedback.selectionClick);

  /// A spring settling or a toggle committing.
  static void settle() => _run(HapticFeedback.mediumImpact);

  /// Reward: playlist created, milestone unlocked.
  static void success() => _run(() async {
        await HapticFeedback.mediumImpact();
        await Future<void>.delayed(const Duration(milliseconds: 90));
        await HapticFeedback.lightImpact();
      });

  /// Big unlocks (epic and above).
  static void unlock() => _run(() async {
        await HapticFeedback.heavyImpact();
        await Future<void>.delayed(const Duration(milliseconds: 110));
        await HapticFeedback.mediumImpact();
        await Future<void>.delayed(const Duration(milliseconds: 90));
        await HapticFeedback.lightImpact();
      });

  static void error() => _run(HapticFeedback.vibrate);
}
