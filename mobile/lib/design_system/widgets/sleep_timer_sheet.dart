import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/dock_visibility.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../design/zen/zen_inputs.dart';

import '../apple/apple_music_kit.dart';
import 'media_action_surface.dart';
import 'pressable_scale.dart';
import 'zen_dropdown.dart';
import 'zen_menu_route.dart';

class SleepTimerSheet extends StatefulWidget {
  const SleepTimerSheet({
    super.key,
    this.isLandscape = false,
  });

  final bool isLandscape;

  // Modal presentation
  static Future<void> show(
    BuildContext context, {
    bool landscape = false,
    bool configuredMenu = false,
    Offset? anchor,
  }) async {
    HapticFeedback.lightImpact();

    if (configuredMenu) {
      await ZenMenuRoute.show<void>(
        context: context,
        anchor: anchor,
        autoFloating: false,
        allowAdaptive: false,
        width: 360,
        builder: (_) => const SleepTimerSheet(
          isLandscape: true,
        ),
      );
      return;
    }

    if (landscape) {
      await DockVisibility.runModal(
        () => ZenDropdown.showLandscapePanel<void>(
          context,
          builder: (_) => const SleepTimerSheet(
            isLandscape: true,
          ),
        ),
      );
      return;
    }

    final reduceMotion =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);

    await DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        isScrollControlled: true,
        enableDrag: true,
        sheetAnimationStyle: AnimationStyle(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 380),
          reverseDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 260),
        ),
        builder: (_) => const SleepTimerSheet(),
      ),
    );
  }

  static String formatMinutes(int minutes) {
    final value = minutes.clamp(10, 360);
    final hours = value ~/ 60;
    final mins = value % 60;

    if (hours == 0) return '$mins min';
    if (mins == 0) return '$hours hr';
    return '${hours}h ${mins}m';
  }

  static String formatCountdown(Duration duration) {
    final total = duration.inSeconds.clamp(0, 21600);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;

    final ss = seconds.toString().padLeft(2, '0');

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
    }

    return '$minutes:$ss';
  }

  @override
  State<SleepTimerSheet> createState() =>
      _SleepTimerSheetState();
}

class _SleepTimerSheetState extends State<SleepTimerSheet> {
  static const _presets = [10, 15, 30, 45, 60];

  static const _rose = AM.rose;

  static const _animationCurve = Curves.easeOutCubic;

  late FixedExtentScrollController _hoursController;
  late FixedExtentScrollController _minutesController;

  Timer? _ticker;

  int _selectedMinutes = 30;

  bool _initialized = false;
  bool _endOfTrack = false;
  bool _customSelected = false;
  bool _customExpanded = true;
  bool _durationChanged = false;
  bool _fadeOut = true;
  bool _syncingWheels = false;

  Color get _foreground =>
      Theme.of(context).colorScheme.onSurface;

  Color get _muted =>
      _foreground.withValues(alpha: 0.60);

  Duration get _animationDuration =>
      SettingsState.instance.reduceMotion ||
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280);

  @override
  void initState() {
    super.initState();

    final settings = SettingsState.instance;
    final saved = settings.sleepTimerMinutes;

    _selectedMinutes = saved > 0
        ? ((saved / 5).round() * 5).clamp(10, 360).toInt()
        : 30;

    _fadeOut = settings.sleepFadeOut;

    _hoursController = FixedExtentScrollController(
      initialItem: _selectedMinutes ~/ 60,
    );

    _minutesController = FixedExtentScrollController(
      initialItem: (_selectedMinutes % 60) ~/ 5,
    );

    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_initialized) return;
    _initialized = true;

    final player = context.read<PlayerState?>();

    _endOfTrack = player?.sleepAtEndOfTrack ?? false;
    _customSelected =
        !_endOfTrack && !_presets.contains(_selectedMinutes);

    _durationChanged = !(player?.sleepTimerActive ?? false);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _hoursController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  // Countdown formatting and wheel synchronization

  void _syncWheels() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_customExpanded) return;

      _syncingWheels = true;

      if (_hoursController.hasClients) {
        _hoursController.jumpToItem(
          _selectedMinutes ~/ 60,
        );
      }

      if (_minutesController.hasClients) {
        _minutesController.jumpToItem(
          (_selectedMinutes % 60) ~/ 5,
        );
      }

      _syncingWheels = false;
    });
  }

  void _selectPreset(int minutes) {
    HapticFeedback.selectionClick();

    setState(() {
      _selectedMinutes = minutes;
      _endOfTrack = false;
      _customSelected = false;
      _durationChanged = true;
    });

    _syncWheels();
  }

  void _selectEndOfTrack() {
    HapticFeedback.selectionClick();

    setState(() {
      _endOfTrack = true;
      _customSelected = false;
      _durationChanged = true;
    });
  }

  void _updateCustomDuration({
    int? hours,
    int? minutes,
  }) {
    if (_syncingWheels) return;

    final h = hours ?? _selectedMinutes ~/ 60;
    final m = minutes ?? _selectedMinutes % 60;

    final raw = h * 60 + m;

    final value = raw.clamp(10, 360).toInt();

    if (value == _selectedMinutes &&
        _customSelected &&
        !_endOfTrack) {
      return;
    }

    HapticFeedback.selectionClick();

    setState(() {
      _selectedMinutes = value;
      _customSelected = true;
      _endOfTrack = false;
      _durationChanged = true;
    });

    if (raw != value) {
      _syncWheels();
    }
  }

  void _toggleCustom() {
    HapticFeedback.selectionClick();

    setState(() {
      _customExpanded = !_customExpanded;
    });

    if (_customExpanded) {
      _syncWheels();
    }
  }

  void _extendTimer(PlayerState player, int minutes) {
    if (!player.sleepTimerActive ||
        player.sleepAtEndOfTrack ||
        _durationChanged) {
      return;
    }

    HapticFeedback.lightImpact();

    player.extendSleepTimer(
      Duration(minutes: minutes),
    );

    final remaining = player.sleepRemaining;

    if (remaining != null) {
      setState(() {
        _selectedMinutes =
            ((remaining.inSeconds / 300).ceil() * 5)
                .clamp(10, 360)
                .toInt();

        _customSelected =
            !_presets.contains(_selectedMinutes);
      });

      _syncWheels();
    }
  }

  void _applyTimer(PlayerState player) {
    HapticFeedback.mediumImpact();

    SettingsState.instance.setSleepFadeOut(_fadeOut);

    if (_durationChanged || !player.sleepTimerActive) {
      if (_endOfTrack) {
        player.sleepAtEndOfCurrentTrack();
      } else {
        player.setSleepTimer(
          Duration(minutes: _selectedMinutes),
        );
      }
    }

    Navigator.of(context).pop();
  }

  void _turnOff(PlayerState player) {
    HapticFeedback.lightImpact();

    player.cancelSleepTimer();

    Navigator.of(context).pop();
  }

  // Shared translucent group

  Widget _glassGroup({
    required Widget child,
    double radius = 15,
  }) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _foreground.withValues(alpha: 0.065),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: _foreground.withValues(alpha: 0.07),
          width: 0.7,
        ),
      ),
      child: child,
    );
  }

  // Glass pill with Zenify's spring press physics

  Widget _glassPill({
    required String label,
    required VoidCallback? onTap,
    Color? textColor,
    bool primary = false,
    double height = 36,
    double fontSize = 13,
  }) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.38,
        child: PressableScale(
          scale: 0.95,
          onTap: onTap,
          child: Container(
            height: height,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: _foreground.withValues(alpha: primary ? 0.10 : 0.08),
            ),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AM.font,
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: primary ? _rose : (textColor ?? _foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _separator() {
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: 13,
      endIndent: 13,
      color: _foreground.withValues(alpha: 0.09),
    );
  }

  // Minimal header

  Widget _header(PlayerState? player) {
    return Row(
      children: [
        SizedBox(
          width: 76,
          child: PressableScale(
            onTap: () => Navigator.of(context).pop(),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 12,
              ),
              child: Text(
                'Cancel',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AM.font,
                  fontSize: 14,
                  color: _muted,
                ),
              ),
            ),
          ),
        ),

        Expanded(
          child: Text(
            'Sleep Timer',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AM.font,
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: _foreground,
            ),
          ),
        ),

        SizedBox(
          width: 76,
          child: _glassPill(
            label: 'Done',
            primary: true,
            height: 36,
            fontSize: 14,
            onTap: player == null
                ? null
                : () => _applyTimer(player),
          ),
        ),
      ],
    );
  }

  // Compact countdown -- no decorative icons

  Widget _timerStatus(PlayerState? player) {
    final active = player?.sleepTimerActive ?? false;
    final trackMode = player?.sleepAtEndOfTrack ?? false;

    final extendingAllowed =
        active && !trackMode && !_durationChanged;

    String label;
    String value;

    if (_durationChanged) {
      label = active ? 'New duration' : 'Duration';

      value = _endOfTrack
          ? 'Track end'
          : SleepTimerSheet.formatMinutes(_selectedMinutes);
    } else if (trackMode) {
      label = 'Stop playback';
      value = 'Track end';
    } else if (active) {
      label = 'Time remaining';
      value = SleepTimerSheet.formatCountdown(
        player?.sleepRemaining ?? Duration.zero,
      );
    } else {
      label = 'Sleep timer';
      value = 'Off';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: AM.font,
                    color: _muted,
                    fontSize: 12,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  value,
                  style: TextStyle(
                    fontFamily: AM.font,
                    color: _foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),

          _glassPill(
            label: 'Add 5m',
            onTap: extendingAllowed && player != null
                ? () => _extendTimer(player, 5)
                : null,
          ),

          const SizedBox(width: 6),

          _glassPill(
            label: 'Add 15m',
            onTap: extendingAllowed && player != null
                ? () => _extendTimer(player, 15)
                : null,
          ),
        ],
      ),
    );
  }

  // Grouped duration rows

  Widget _durationRow({
    required String title,
    required VoidCallback onTap,
    bool selected = false,
    String? trailing,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: PressableScale(
        scale: 0.985,
        onTap: onTap,
        child: AnimatedContainer(
          duration: _animationDuration,
          curve: _animationCurve,
          constraints: const BoxConstraints(
            minHeight: 44,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 10,
          ),
          color: selected
              ? _foreground.withValues(alpha: 0.075)
              : Colors.transparent,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: AM.font,
                    fontSize: 15,
                    fontWeight: selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: _foreground,
                  ),
                ),
              ),

              if (trailing != null || selected)
                Text(
                  trailing ?? 'Selected',
                  style: TextStyle(
                    fontFamily: AM.font,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: selected ? _rose : _muted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Native Cupertino duration wheel

  Widget _wheel({
    required FixedExtentScrollController controller,
    required List<int> values,
    required String unit,
    required ValueChanged<int> onChanged,
  }) {
    return CupertinoTheme(
      data: CupertinoThemeData(
        brightness:
            _foreground.computeLuminance() > 0.5
                ? Brightness.dark
                : Brightness.light,
        primaryColor: _rose,
        textTheme: CupertinoTextThemeData(
          pickerTextStyle: TextStyle(
            fontFamily: AM.font,
            fontSize: 22,
            color: _foreground,
          ),
        ),
      ),
      child: CupertinoPicker(
        scrollController: controller,
        itemExtent: 40,
        diameterRatio: 1.35,
        squeeze: 1.15,
        useMagnifier: true,
        magnification: 1.08,
        selectionOverlay: null,
        onSelectedItemChanged: (index) {
          onChanged(values[index]);
        },
        children: [
          for (final value in values)
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$value',
                    style: const TextStyle(
                      fontFeatures: [
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),

                  const SizedBox(width: 5),

                  Text(
                    unit,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _durationPicker() {
    return SizedBox(
      height: 134,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Single shared selection band
          Positioned(
            left: 8,
            right: 8,
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                color: _foreground.withValues(alpha: 0.105),
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),

          Row(
            children: [
              Expanded(
                child: _wheel(
                  controller: _hoursController,
                  values: List.generate(7, (i) => i),
                  unit: 'hr',
                  onChanged: (value) {
                    _updateCustomDuration(hours: value);
                  },
                ),
              ),

              Expanded(
                child: _wheel(
                  controller: _minutesController,
                  values: List.generate(12, (i) => i * 5),
                  unit: 'min',
                  onChanged: (value) {
                    _updateCustomDuration(minutes: value);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _durationOptions(PlayerState? player) {
    return _glassGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final minutes in _presets) ...[
            _durationRow(
              title: minutes == 60
                  ? '1 Hour'
                  : '$minutes Minutes',
              selected:
                  !_endOfTrack &&
                  !_customSelected &&
                  _selectedMinutes == minutes,
              onTap: () => _selectPreset(minutes),
            ),

            _separator(),
          ],

          _durationRow(
            title: player?.isCurrentVideo == true
                ? 'When current video ends'
                : 'When current track ends',
            selected: _endOfTrack,
            onTap: _selectEndOfTrack,
          ),

          _separator(),

          _durationRow(
            title: 'Custom duration',
            selected: _customSelected && !_endOfTrack,
            trailing:
                '${SleepTimerSheet.formatMinutes(_selectedMinutes)}'
                '  ${_customExpanded ? "Hide" : "Show"}',
            onTap: _toggleCustom,
          ),

          // Smooth expand / collapse animation
          AnimatedSize(
            duration: _animationDuration,
            reverseDuration: _animationDuration,
            curve: _animationCurve,
            alignment: Alignment.topCenter,
            clipBehavior: Clip.hardEdge,
            child: _customExpanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _separator(),
                      _durationPicker(),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  // Existing Zenify animated switch component

  Widget _fadeOutSection() {
    return _glassGroup(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 11,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Fade out audio',
                    style: TextStyle(
                      fontFamily: AM.font,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: _foreground,
                    ),
                  ),

                  const SizedBox(height: 3),

                  Text(
                    'Lower volume before stopping',
                    style: TextStyle(
                      fontFamily: AM.font,
                      color: _muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),

            ZenSwitch(
              value: _fadeOut,
              activeColor: _rose,
              onChanged: (value) {
                setState(() {
                  _fadeOut = value;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  // Sheet content

  Widget _buildContent(PlayerState? player) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.isLandscape)
            Center(
              child: Container(
                width: 34,
                height: 4,
                margin: const EdgeInsets.only(bottom: 5),
                decoration: BoxDecoration(
                  color: _foreground.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),

          _header(player),

          const SizedBox(height: 6),

          _timerStatus(player),

          _separator(),

          const SizedBox(height: 9),

          Padding(
            padding: const EdgeInsets.only(
              left: 5,
              bottom: 7,
            ),
            child: Text(
              'Stop playback',
              style: TextStyle(
                fontFamily: AM.font,
                color: _muted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),

          _durationOptions(player),

          const SizedBox(height: 8),

          _fadeOutSection(),

          const SizedBox(height: 8),

          _glassPill(
            label: 'Turn Off Timer',
            textColor: _rose,
            height: 44,
            fontSize: 15,
            onTap: player?.sleepTimerActive == true
                ? () => _turnOff(player!)
                : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerState?>();

    // Landscape and configured menus already have
    // Zenify's glass surface provided by their route.
    if (widget.isLandscape) {
      return _buildContent(player);
    }

    // Use the SAME glass engine as Zenify dropdowns.
    // No separate private blur implementation.
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: MediaActionSurface(
        allowAdaptive: false,
        radius: BorderRadius.circular(29),
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        child: Builder(
          builder: (glassContext) {
            return _GlassSleepTimerContent(
              builder: () => _buildContent(player),
            );
          },
        ),
      ),
    );
  }
}

class _GlassSleepTimerContent extends StatelessWidget {
  const _GlassSleepTimerContent({
    required this.builder,
  });

  final Widget Function() builder;

  @override
  Widget build(BuildContext context) {
    return builder();
  }
}
