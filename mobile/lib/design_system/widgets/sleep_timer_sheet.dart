import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/dock_visibility.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import 'pressable_scale.dart';
import 'zen_dropdown.dart';

/// Sleep timer modal sheet (10 minutes to 6 hours, end-of-song, fade-out toggle,
/// live countdown, and quick +10m extend / cancel controls).
class SleepTimerSheet extends StatefulWidget {
  const SleepTimerSheet({super.key, this.isLandscape = false});

  final bool isLandscape;

  static Future<void> show(
    BuildContext context, {
    bool landscape = false,
  }) async {
    HapticFeedback.lightImpact();

    Widget buildSheet(BuildContext _) =>
        SleepTimerSheet(isLandscape: landscape);

    if (landscape) {
      await DockVisibility.runModal(
        () => ZenDropdown.showLandscapePanel<void>(
          context,
          builder: buildSheet,
        ),
      );
      return;
    }

    await DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.55),
        isScrollControlled: true,
        enableDrag: true,
        builder: buildSheet,
      ),
    );
  }

  static String formatMinutes(int minutes) {
    final clamped = minutes.clamp(10, 360);
    final hrs = clamped ~/ 60;
    final mins = clamped % 60;
    if (hrs > 0 && mins > 0) return '${hrs}h ${mins}m';
    if (hrs > 0) return '$hrs hr${hrs > 1 ? 's' : ''}';
    return '$mins min';
  }

  static String formatCountdown(Duration d) {
    final total = d.inSeconds;
    if (total <= 0) return '0:00';
    final hrs = total ~/ 3600;
    final mins = (total % 3600) ~/ 60;
    final secs = total % 60;
    if (hrs > 0) {
      return '$hrs:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  State<SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends State<SleepTimerSheet> {
  static const int _minMinutes = 10;
  static const int _maxMinutes = 360;
  static const List<int> _presets = [10, 15, 30, 45, 60, 120, 240, 360];

  int _selectedMinutes = 30;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    final saved = SettingsState.instance.sleepTimerMinutes;
    if (saved >= _minMinutes && saved <= _maxMinutes) {
      _selectedMinutes = saved;
    }
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    PlayerState? player;
    try {
      player = context.watch<PlayerState>();
    } catch (_) {
      player = null;
    }

    final settings = context.watch<SettingsState>();
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final active = player?.sleepTimerActive ?? false;
    final atEndOfTrack = player?.sleepAtEndOfTrack ?? false;
    final remaining = player?.sleepRemaining;
    final isVideo = player?.isCurrentVideo ?? false;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.isLandscape)
          Center(
            child: Container(
              width: 36,
              height: 4.5,
              margin: const EdgeInsets.only(top: 10, bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D48).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  CupertinoIcons.moon_zzz_fill,
                  color: Color(0xFFE11D48),
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sleep Timer',
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 1),
                    Text(
                      'Stops playback after 10 min – 6 hrs',
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 12,
                        color: Color(0xFF98989F),
                      ),
                    ),
                  ],
                ),
              ),
              PressableScale(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const ShapeDecoration(
                    shape: CircleBorder(),
                    color: Color(0x1FFFFFFF),
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 0.5, thickness: 0.5, color: Color(0xFF38383A)),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, safeBottom + 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (active) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE11D48).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFE11D48).withValues(alpha: 0.32),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.timer,
                        color: Color(0xFFE11D48),
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          atEndOfTrack
                              ? (isVideo
                                  ? 'Stops at end of current video'
                                  : 'Stops at end of current song')
                              : 'Stops in ${SleepTimerSheet.formatCountdown(remaining ?? Duration.zero)}',
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (!atEndOfTrack && player != null)
                        PressableScale(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            player!.extendSleepTimer(
                              const Duration(minutes: 10),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              '+10m',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      if (player != null) ...[
                        const SizedBox(width: 8),
                        PressableScale(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            player!.cancelSleepTimer();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Off',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFFFF6B81),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Custom duration header + stepper
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Custom Duration',
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFAEAEB2),
                    ),
                  ),
                  Text(
                    SleepTimerSheet.formatMinutes(_selectedMinutes),
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFE11D48),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: const Color(0xFFE11D48),
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
                  thumbColor: Colors.white,
                  overlayColor: const Color(0xFFE11D48).withValues(alpha: 0.2),
                ),
                child: Slider(
                  value: _selectedMinutes.toDouble(),
                  min: _minMinutes.toDouble(),
                  max: _maxMinutes.toDouble(),
                  divisions: (_maxMinutes - _minMinutes) ~/ 5,
                  onChanged: (v) {
                    setState(
                      () => _selectedMinutes = v.round().clamp(
                        _minMinutes,
                        _maxMinutes,
                      ),
                    );
                  },
                ),
              ),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '10 min',
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 11,
                      color: Color(0xFF8E8E93),
                    ),
                  ),
                  Text(
                    '6 hrs',
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 11,
                      color: Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Quick presets (10m .. 6h)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mins in _presets)
                    PressableScale(
                      scale: 0.95,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedMinutes = mins);
                        if (player != null) {
                          player.setSleepTimer(Duration(minutes: mins));
                          Navigator.of(context).pop();
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedMinutes == mins
                              ? const Color(0xFFE11D48).withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _selectedMinutes == mins
                                ? const Color(0xFFE11D48)
                                : Colors.white.withValues(alpha: 0.1),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          SleepTimerSheet.formatMinutes(mins),
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _selectedMinutes == mins
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 16),

              // Extra options: End of current song + Fade out audio
              Material(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      onTap: player == null
                          ? null
                          : () {
                              HapticFeedback.lightImpact();
                              player!.sleepAtEndOfCurrentTrack();
                              Navigator.of(context).pop();
                            },
                      leading: const Icon(
                        CupertinoIcons.music_note,
                        color: Colors.white70,
                        size: 19,
                      ),
                      title: Text(
                        isVideo
                            ? 'End of current video'
                            : 'End of current song',
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                      trailing: atEndOfTrack
                          ? const Icon(
                              CupertinoIcons.checkmark_circle_fill,
                              color: Color(0xFFE11D48),
                              size: 19,
                            )
                          : const Icon(
                              CupertinoIcons.chevron_right,
                              color: Colors.white38,
                              size: 15,
                            ),
                    ),
                    const Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 48,
                      color: Color(0xFF38383A),
                    ),
                    SwitchListTile.adaptive(
                      dense: true,
                      activeTrackColor: const Color(0xFFE11D48),
                      secondary: const Icon(
                        CupertinoIcons.waveform_path_ecg,
                        color: Colors.white70,
                        size: 19,
                      ),
                      title: const Text(
                        'Fade out audio',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                      subtitle: const Text(
                        'Gentle 4s fade before stopping',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 11.5,
                          color: Color(0xFF8E8E93),
                        ),
                      ),
                      value: settings.sleepFadeOut,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        settings.setSleepFadeOut(v);
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Primary CTA button
              PressableScale(
                scale: 0.97,
                onTap: player == null
                    ? null
                    : () {
                        HapticFeedback.mediumImpact();
                        player!.setSleepTimer(
                          Duration(minutes: _selectedMinutes),
                        );
                        Navigator.of(context).pop();
                      },
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE11D48),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Text(
                    'Start ${SleepTimerSheet.formatMinutes(_selectedMinutes)} Timer',
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (widget.isLandscape) {
      return SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: body,
        ),
      );
    }

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
          ),
          decoration: BoxDecoration(
            color: const Color(0xF21C1C1E),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.6,
              ),
            ),
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: body,
          ),
        ),
      ),
    );
  }
}
