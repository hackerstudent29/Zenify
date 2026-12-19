import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design/zen/zen_inputs.dart' show ZenSwitch;
import '../../design_system/apple/apple_music_kit.dart' show AM;
import '../../design_system/widgets/glass_kit.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/zen_menu_route.dart';

import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';
import '../../services/studio_fx_state.dart';

// ============================================================
// DESIGN TOKENS
// ============================================================

const _rose = AM.rose;
const _white = Color(0xFFF5F5F7);
const _muted = Color(0xFF98989F);

const _surface = Color(0x10FFFFFF);
const _selectedSurface = Color(0x20FFFFFF);
const _separator = Color(0x14FFFFFF);

TextStyle _textStyle({
  double size = 14,
  Color color = _white,
  FontWeight weight = FontWeight.w400,
}) {
  return TextStyle(
    fontFamily: AM.font,
    fontSize: size,
    color: color,
    fontWeight: weight,
    letterSpacing: -0.15,
  );
}

Duration _duration(BuildContext context, int ms) {
  return SettingsState.instance.reduceMotion ||
          MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : Duration(milliseconds: ms);
}

// ============================================================
// SHEET PRESENTATION
// ============================================================

Future<void> showStudioFxSheet(
  BuildContext context, {
  Offset? anchor,
  bool configuredMenu = false,
}) async {
  HapticFeedback.lightImpact();

  if (configuredMenu) {
    await ZenMenuRoute.show<void>(
      context: context,
      anchor: anchor,
      autoFloating: false,
      allowAdaptive: false,
      width: 390,
      builder: (_) => const StudioFxSheet(inMenu: true),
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
      builder: (_) => const StudioFxSheet(),
    ),
  );
}

// ============================================================
// MAIN STUDIO FX SHEET
// ============================================================

class StudioFxSheet extends StatefulWidget {
  const StudioFxSheet({
    super.key,
    this.inMenu = false,
  });

  final bool inMenu;

  @override
  State<StudioFxSheet> createState() =>
      _StudioFxSheetState();
}

class _StudioFxSheetState extends State<StudioFxSheet> {
  static const Map<int, String> _tabs = {
    0: 'Presets',
    1: 'EQ',
    2: 'Space',
    3: 'Voice',
    4: 'Tempo',
    5: 'Chain',
  };

  int _tab = 0;
  int _direction = 1;

  void _selectTab(int index) {
    if (index == _tab) return;

    setState(() {
      _direction = index > _tab ? 1 : -1;
      _tab = index;
    });
  }

  Widget _tabContent(StudioFxState fx) {
    return switch (_tab) {
      0 => _PresetsTab(
          key: const ValueKey('presets'),
          fx: fx,
        ),
      1 => _EqualizerTab(
          key: const ValueKey('eq'),
          fx: fx,
        ),
      2 => _SpaceTab(
          key: const ValueKey('space'),
          fx: fx,
        ),
      3 => _VoiceTab(
          key: const ValueKey('voice'),
          fx: fx,
        ),
      4 => _TempoTab(
          key: const ValueKey('tempo'),
          fx: fx,
        ),
      _ => _ChainTab(
          key: const ValueKey('chain'),
          fx: fx,
        ),
    };
  }

  Widget _header(StudioFxState fx) {
    final bypass = fx.settings.bypass;
    final available = fx.engine?.isAvailable == true;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        children: [
          if (!widget.inMenu)
            Container(
              width: 34,
              height: 4,
              margin: const EdgeInsets.only(bottom: 7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(4),
              ),
            ),

          // Centered native-style navigation header

          Row(
            children: [
              SizedBox(
                width: 72,
                child: _TextAction(
                  label: 'Reset All',
                  color: _muted,
                  onTap: fx.resetAll,
                ),
              ),

              Expanded(
                child: Text(
                  'Studio FX',
                  textAlign: TextAlign.center,
                  style: _textStyle(
                    size: 17,
                    weight: FontWeight.w600,
                  ),
                ),
              ),

              SizedBox(
                width: 72,
                child: _GlassPill(
                  label: 'Done',
                  selected: true,
                  onTap: () {
                    Navigator.of(context).maybePop();
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 9),

          // Compact engine status and live spectrum.

          Row(
            children: [
              Expanded(
                child: Text(
                  !available
                      ? 'Engine unavailable'
                      : bypass
                          ? 'Engine bypassed'
                          : 'Engine enabled',
                  style: _textStyle(
                    size: 11.5,
                    color: _muted,
                  ),
                ),
              ),

              Expanded(
                flex: 2,
                child: _LiveSpectrum(
                  engine: fx.engine,
                  dim: bypass,
                ),
              ),

              const SizedBox(width: 12),

              ZenSwitch(
                value: !bypass,
                activeColor: _rose,
                onChanged: (value) {
                  fx.setBypass(!value);
                },
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Existing spring-based segmented component.
          // No icons or bottom navigation dock.

          GlassSegmented<int>(
            value: _tab,
            options: _tabs,
            onChanged: _selectTab,
            fontSize: 11.5,
          ),
        ],
      ),
    );
  }

  Widget _buildSheet(StudioFxState fx) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(fx),

        Flexible(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              12,
              2,
              12,
              14,
            ),
            child: AnimatedOpacity(
              opacity: fx.settings.bypass ? 0.58 : 1,
              duration: _duration(context, 220),
              child: AnimatedSize(
                duration: _duration(context, 280),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: _duration(context, 280),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final position = Tween<Offset>(
                      begin: Offset(_direction * 0.055, 0),
                      end: Offset.zero,
                    ).animate(animation);

                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: position,
                        child: child,
                      ),
                    );
                  },
                  child: _tabContent(fx),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fx = context.watch<StudioFxState>();

    // Configured menu already provides the shared glass surface.

    if (widget.inMenu) {
      return _buildSheet(fx);
    }

    // EXACT SAME shared glass system used by the Sleep Timer.
    // Respects Zenify's dropdown glass configuration.

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: MediaActionSurface(
        allowAdaptive: false,
        radius: BorderRadius.circular(29),
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        child: _buildSheet(fx),
      ),
    );
  }
}

// ============================================================
// REUSABLE COMPACT COMPONENTS
// ============================================================

class _GlassPill extends StatelessWidget {
  const _GlassPill({
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: PressableScale(
        scale: 0.95,
        onTap: onTap,
        child: AnimatedContainer(
          duration: _duration(context, 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.center,
          constraints: const BoxConstraints(
            minHeight: 36,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: Colors.white.withValues(alpha: selected ? 0.12 : 0.08),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: _textStyle(
              size: 13,
              color: selected ? _rose : _white,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.onTap,
    this.color = _rose,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onTap;
  final Color color;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: PressableScale(
        scale: 0.96,
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: 10,
            horizontal: 4,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: _textStyle(
              size: 12,
              color: color,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.action,
  });

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: _textStyle(
                size: 12,
                color: _muted,
                weight: FontWeight.w500,
              ),
            ),
          ),

          if (action != null) action!,
        ],
      ),
    );
  }
}

class _GlassGroup extends StatelessWidget {
  const _GlassGroup({
    required this.children,
  });

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.045),
          width: 0.6,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i != 0)
              const Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 13,
                endIndent: 13,
                color: _separator,
              ),

            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 10,
              ),
              child: children[i],
            ),
          ],
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: _textStyle(
                  size: 14,
                  weight: FontWeight.w500,
                ),
              ),

              if (subtitle != null) ...[
                const SizedBox(height: 3),

                Text(
                  subtitle!,
                  style: _textStyle(
                    size: 11.5,
                    color: _muted,
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(width: 10),

        ZenSwitch(
          value: value,
          activeColor: _rose,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

// ============================================================
// PRESETS — NATIVE WHEEL PICKER
// ============================================================

class _PresetsTab extends StatefulWidget {
  const _PresetsTab({
    super.key,
    required this.fx,
  });

  final StudioFxState fx;

  @override
  State<_PresetsTab> createState() => _PresetsTabState();
}

class _PresetsTabState extends State<_PresetsTab> {
  int _category = 0;
  bool _saving = false;

  final TextEditingController _nameController =
      TextEditingController();

  StudioFxState get fx => widget.fx;

  List<String> get _soundPresets => StudioFxState.builtIn
      .where((preset) => !preset.name.contains('(AutoEq)'))
      .map((preset) => preset.name)
      .toList();

  List<String> get _headphonePresets =>
      StudioFxState.builtIn
          .where((preset) => preset.name.contains('(AutoEq)'))
          .map((preset) => preset.name)
          .toList();

  List<String> get _items {
    return switch (_category) {
      0 => _soundPresets,
      1 => _headphonePresets,
      _ => fx.customPresetNames,
    };
  }

  @override
  void initState() {
    super.initState();

    final active = fx.activePreset;

    if (_headphonePresets.contains(active)) {
      _category = 1;
    } else if (fx.customPresetNames.contains(active)) {
      _category = 2;
    }
  }

  String _description(String name) {
    for (final preset in StudioFxState.builtIn) {
      if (preset.name == name) {
        return preset.blurb;
      }
    }

    return fx.settings.bypass
        ? 'Effects are bypassed'
        : 'Custom sound configuration';
  }

  void _save() {
    final input = _nameController.text.trim();

    final name = input.isEmpty
        ? 'My Preset ${fx.customPresetNames.length + 1}'
        : input;

    if (!fx.saveCustomPreset(name)) return;

    HapticFeedback.lightImpact();

    setState(() {
      _saving = false;
      _category = 2;
      _nameController.clear();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final active = fx.activePreset;
    final bypass = fx.settings.bypass;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassSegmented<int>(
          value: _category,
          options: const {
            0: 'Sound',
            1: 'Headphones',
            2: 'My presets',
          },
          onChanged: (value) {
            setState(() => _category = value);
          },
        ),

        const SizedBox(height: 9),

        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  13,
                  12,
                  13,
                  9,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            bypass ? 'Engine off' : active,
                            style: _textStyle(
                              size: 14,
                              weight: FontWeight.w600,
                            ),
                          ),

                          const SizedBox(height: 3),

                          Text(
                            _description(active),
                            style: _textStyle(
                              size: 11.5,
                              color: _muted,
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (!bypass && active != 'Custom')
                      Text(
                        'Selected',
                        style: _textStyle(
                          size: 12,
                          color: _rose,
                          weight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),

              // Real Cupertino wheel physics and selection overlay.

              if (items.isNotEmpty)
                _PresetWheel(
                  key: ValueKey(
                    '$_category:${items.join("|")}',
                  ),
                  items: items,
                  activePreset: active,
                  bypass: bypass,
                  onSelected: (name) {
                    if (!fx.isPresetActive(name)) {
                      fx.applyPreset(name);
                    }
                  },
                )
              else
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No saved presets',
                    style: _textStyle(
                      color: _muted,
                    ),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        _GlassGroup(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'My presets',
                    style: _textStyle(
                      size: 13,
                      color: _muted,
                    ),
                  ),
                ),

                _GlassPill(
                  label: _saving ? 'Cancel' : 'Save current',
                  selected: true,
                  onTap: () {
                    setState(() => _saving = !_saving);
                  },
                ),
              ],
            ),

            if (_saving)
              Row(
                children: [
                  Expanded(
                    child: CupertinoTextField(
                      controller: _nameController,
                      maxLength: 24,
                      placeholder: 'Preset name',
                      cursorColor: _rose,
                      style: _textStyle(),
                      placeholderStyle: _textStyle(
                        color: _muted,
                      ),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _selectedSurface,
                        borderRadius:
                            BorderRadius.circular(10),
                      ),
                      onSubmitted: (_) => _save(),
                    ),
                  ),

                  const SizedBox(width: 8),

                  _GlassPill(
                    label: 'Save',
                    selected: true,
                    onTap: _save,
                  ),
                ],
              ),

            if (_category == 2)
              for (final name in fx.customPresetNames)
                Row(
                  children: [
                    Expanded(
                      child: PressableScale(
                        onTap: () => fx.applyPreset(name),
                        child: Padding(
                          padding:
                              const EdgeInsets.symmetric(
                            vertical: 6,
                          ),
                          child: Text(
                            name,
                            style: _textStyle(
                              color: fx.isPresetActive(name)
                                  ? _rose
                                  : _white,
                            ),
                          ),
                        ),
                      ),
                    ),

                    _TextAction(
                      label: 'Remove',
                      onTap: () {
                        fx.deleteCustomPreset(name);
                      },
                    ),
                  ],
                ),
          ],
        ),
      ],
    );
  }
}

class _PresetWheel extends StatefulWidget {
  const _PresetWheel({
    super.key,
    required this.items,
    required this.activePreset,
    required this.bypass,
    required this.onSelected,
  });

  final List<String> items;
  final String activePreset;
  final bool bypass;
  final ValueChanged<String> onSelected;

  @override
  State<_PresetWheel> createState() => _PresetWheelState();
}

class _PresetWheelState extends State<_PresetWheel> {
  late final FixedExtentScrollController _controller;

  bool _ready = false;

  @override
  void initState() {
    super.initState();

    final index = widget.items.indexOf(widget.activePreset);

    _controller = FixedExtentScrollController(
      initialItem: index < 0 ? 0 : index,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ready = true;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (!_ready ||
        index < 0 ||
        index >= widget.items.length) {
      return;
    }

    HapticFeedback.selectionClick();
    widget.onSelected(widget.items[index]);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 192,
      child: CupertinoTheme(
        data: const CupertinoThemeData(
          brightness: Brightness.dark,
          primaryColor: _rose,
        ),
        child: CupertinoPicker(
          scrollController: _controller,
          itemExtent: 40,
          diameterRatio: 1.45,
          squeeze: 1.15,
          magnification: 1.08,
          useMagnifier: true,
          selectionOverlay: Container(
            margin: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: _selectedSurface,
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          onSelectedItemChanged: _select,
          children: [
            for (int i = 0; i < widget.items.length; i++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_controller.hasClients) {
                    _controller.animateToItem(
                      i,
                      duration: const Duration(
                        milliseconds: 230,
                      ),
                      curve: Curves.easeOutCubic,
                    );
                  }

                  _select(i);
                },
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                    ),
                    child: Text(
                      widget.items[i].replaceAll(
                        ' (AutoEq)',
                        '',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _textStyle(
                        size: 17,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// VALUE FORMATTERS
// ============================================================

String _percentage(double value) {
  return value <= 0.005
      ? 'Off'
      : '${(value * 100).round()}%';
}

String _frequency(double value) {
  if (value >= 1000) {
    return '${(value / 1000).toStringAsFixed(1)} kHz';
  }

  return '${value.round()} Hz';
}

String _filterValue(double value) {
  if (value.abs() < 0.03) return 'Off';

  return value < 0
      ? 'Low-pass ${_frequency(
          20000 * math.pow(0.0125, -value).toDouble(),
        )}'
      : 'High-pass ${_frequency(
          20 * math.pow(300, value).toDouble(),
        )}';
}

String _widthValue(double value) {
  if (value < 0.05) return 'Mono';
  if ((value - 1).abs() < 0.03) return 'Original';

  return '${(value * 100).round()}%';
}

// ============================================================
// EQ — NATIVE-STYLE VERTICAL SLIDERS
// ============================================================

class _EqualizerTab extends StatelessWidget {
  const _EqualizerTab({
    super.key,
    required this.fx,
  });

  final StudioFxState fx;

  void _band(int index, double value, bool commit) {
    final eq = fx.settings.eq;

    eq[index] = value;

    if (commit) {
      fx.commit({'eq': eq});
    } else {
      fx.live({'eq': eq});
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = fx.settings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'Equalizer',
          action: _TextAction(
            label: 'Reset',
            enabled: settings.eq.any((v) => v != 0),
            onTap: fx.resetEq,
          ),
        ),

        _GlassGroup(
          children: [
            SizedBox(
              height: 165,
              child: Row(
                children: [
                  for (
                    int i = 0;
                    i < StudioFxState.bandCount;
                    i++
                  )
                    Expanded(
                      child: GlassSlider(
                        axis: Axis.vertical,
                        title: StudioFxState.eqLabels[i],
                        hint: StudioFxState.eqSubLabels[i],
                        value: settings.eq[i],
                        min: -12,
                        max: 12,
                        step: 1,
                        center: 0,
                        snap: 0.5,
                        bipolar: true,
                        format: (value) =>
                            '${value > 0 ? "+" : ""}'
                            '${value.toStringAsFixed(1)} dB',
                        onChanged: (value) {
                          _band(i, value, false);
                        },
                        onChangeEnd: (value) {
                          _band(i, value, true);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        const _SectionHeader(
          title: 'Tone and dynamics',
        ),

        _GlassGroup(
          children: [
            GlassSlider(
              title: 'Filter',
              value: settings.filter,
              min: -1,
              max: 1,
              center: 0,
              snap: 0.05,
              bipolar: true,
              format: _filterValue,
              onChanged: (value) {
                fx.live({'filter': value});
              },
              onChangeEnd: (value) {
                fx.commit({'filter': value});
              },
            ),

            GlassSlider(
              title: 'Warmth',
              value: settings.drive,
              format: _percentage,
              onChanged: (value) {
                fx.live({'drive': value});
              },
              onChangeEnd: (value) {
                fx.commit({'drive': value});
              },
            ),

            _ToggleRow(
              title: 'Night mode',
              subtitle: 'Evens out loud and quiet parts',
              value: settings.night,
              onChanged: (value) {
                fx.commit({'night': value});
              },
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================
// SPACE — REVERB, ECHO, CHORUS, WIDTH, 8D
// ============================================================

class _SpaceTab extends StatelessWidget {
  const _SpaceTab({
    super.key,
    required this.fx,
  });

  final StudioFxState fx;

  @override
  Widget build(BuildContext context) {
    final settings = fx.settings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(title: 'Room and stereo'),

        _GlassGroup(
          children: [
            Column(
              crossAxisAlignment:
                  CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reverb',
                  style: _textStyle(),
                ),

                const SizedBox(height: 8),

                GlassSegmented<String>(
                  value: settings.reverb,
                  options: const {
                    'none': 'None',
                    'warehouse': 'Small Hall',
                    'cathedral': 'Church',
                  },
                  onChanged: (value) {
                    fx.commit({'reverb': value});
                  },
                ),

                GlassCollapse(
                  open: settings.reverb != 'none',
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: GlassSlider(
                      title: 'Amount',
                      value: settings.reverbAmount,
                      format: _percentage,
                      onChanged: (value) {
                        fx.live({'reverbAmount': value});
                      },
                      onChangeEnd: (value) {
                        fx.commit({'reverbAmount': value});
                      },
                    ),
                  ),
                ),
              ],
            ),

            Column(
              children: [
                GlassSlider(
                  title: 'Echo',
                  value: settings.echo,
                  format: _percentage,
                  onChanged: (value) {
                    fx.live({'echo': value});
                  },
                  onChangeEnd: (value) {
                    fx.commit({'echo': value});
                  },
                ),

                GlassCollapse(
                  open: settings.echo > 0.005,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: GlassSlider(
                      title: 'Delay',
                      value: settings.echoTime,
                      min: 0.08,
                      max: 0.8,
                      format: (value) =>
                          '${(value * 1000).round()} ms',
                      onChanged: (value) {
                        fx.live({'echoTime': value});
                      },
                      onChangeEnd: (value) {
                        fx.commit({'echoTime': value});
                      },
                    ),
                  ),
                ),
              ],
            ),

            GlassSlider(
              title: 'Chorus',
              value: settings.chorus,
              format: _percentage,
              onChanged: (value) {
                fx.live({'chorus': value});
              },
              onChangeEnd: (value) {
                fx.commit({'chorus': value});
              },
            ),

            GlassSlider(
              title: 'Stereo width',
              value: settings.width,
              min: 0,
              max: 2,
              center: 1,
              snap: 0.05,
              format: _widthValue,
              onChanged: (value) {
                fx.live({'width': value});
              },
              onChangeEnd: (value) {
                fx.commit({'width': value});
              },
            ),
          ],
        ),

        const SizedBox(height: 12),

        const _SectionHeader(title: 'Spatial audio'),

        _GlassGroup(
          children: [
            _ToggleRow(
              title: '8D Audio',
              subtitle: 'Sound orbits around your head',
              value: settings.is8D,
              onChanged: (value) {
                fx.commit({'is8D': value});
              },
            ),

            GlassCollapse(
              open: settings.is8D,
              child: Column(
                children: [
                  GlassSegmented<String>(
                    value: settings.direction8D,
                    options: const {
                      'clockwise': 'Clockwise',
                      'counter-clockwise': 'Counter',
                    },
                    onChanged: (value) {
                      fx.commit({'direction8D': value});
                    },
                  ),

                  const SizedBox(height: 10),

                  GlassSlider(
                    title: 'Orbit speed',
                    value: settings.speed8D,
                    min: 0.05,
                    max: 0.5,
                    format: (value) =>
                        '${(1 / value).toStringAsFixed(1)}'
                        ' s per turn',
                    onChanged: (value) {
                      fx.live({'speed8D': value});
                    },
                    onChangeEnd: (value) {
                      fx.commit({'speed8D': value});
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================
// VOICE — VOCALS ONLY / KARAOKE
// ============================================================

class _VoiceTab extends StatelessWidget {
  const _VoiceTab({
    super.key,
    required this.fx,
  });

  final StudioFxState fx;

  @override
  Widget build(BuildContext context) {
    final settings = fx.settings;
    final off = settings.vocalMode == 'off';
    final available = fx.engine?.isAvailable == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(
          title: 'Vocal processing',
        ),

        _GlassGroup(
          children: [
            GlassSegmented<String>(
              value: settings.vocalMode,
              options: const {
                'off': 'Off',
                'vocals': 'Vocals only',
                'karaoke': 'Karaoke',
              },
              onChanged: (value) {
                fx.commit({
                  'vocalMode': value,
                  'bypass': false,
                });
              },
            ),

            GlassCollapse(
              open: !off,
              child: Column(
                children: [
                  GlassSlider(
                    title: 'Strength',
                    value: settings.vocalAmount,
                    format: _percentage,
                    onChanged: (value) {
                      fx.live({'vocalAmount': value});
                    },
                    onChangeEnd: (value) {
                      fx.commit({'vocalAmount': value});
                    },
                  ),

                  const SizedBox(height: 8),

                  GlassSlider(
                    title: 'Focus',
                    value: settings.vocalFocus,
                    format: (value) {
                      if (value < 0.34) return 'Wide';
                      if (value < 0.67) return 'Balanced';

                      return 'Tight';
                    },
                    onChanged: (value) {
                      fx.live({'vocalFocus': value});
                    },
                    onChangeEnd: (value) {
                      fx.commit({'vocalFocus': value});
                    },
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 9),

        if (!off)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 4,
            ),
            child: Text(
              !available
                  ? 'Engine unavailable'
                  : settings.bypass
                      ? 'Engine bypassed'
                      : 'Processing active',
              style: _textStyle(
                size: 12,
                color: available && !settings.bypass
                    ? _rose
                    : _muted,
              ),
            ),
          ),

        Padding(
          padding: const EdgeInsets.fromLTRB(4, 5, 4, 0),
          child: Text(
            off
                ? 'Choose a mode to separate centered vocals '
                    'from the music.'
                : settings.vocalMode == 'vocals'
                    ? 'Keeps centered vocals and reduces '
                        'accompanying audio.'
                    : 'Reduces centered vocals while '
                        'preserving instrumental audio.',
            style: _textStyle(
              size: 11.5,
              color: _muted,
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// TEMPO — SPEED AND PITCH
// ============================================================

class _TempoTab extends StatelessWidget {
  const _TempoTab({
    super.key,
    required this.fx,
  });

  final StudioFxState fx;

  bool _near(double a, double b) =>
      (a - b).abs() < 0.005;

  @override
  Widget build(BuildContext context) {
    final settings = fx.settings;

    final daycore =
        _near(settings.speed, 0.75) && settings.tape;

    final nightcore =
        _near(settings.speed, 1.5) && settings.tape;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(title: 'Playback speed'),

        _GlassGroup(
          children: [
            Column(
              children: [
                Text(
                  '${settings.speed.toStringAsFixed(2)}×',
                  style: const TextStyle(
                    fontFamily: AM.fontDisplay,
                    color: _white,
                    fontSize: 30,
                    letterSpacing: -0.7,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),

                const SizedBox(height: 8),

                GlassSlider(
                  value: settings.speed,
                  min: 0.5,
                  max: 2,
                  center: 1,
                  snap: 0.03,
                  format: (value) =>
                      '${value.toStringAsFixed(2)}×',
                  onChanged: (value) {
                    fx.live({'speed': value});
                  },
                  onChangeEnd: (value) {
                    fx.commit({'speed': value});
                  },
                ),

                const SizedBox(height: 6),

                Row(
                  children: [
                    for (final speed
                        in StudioFxState.speedPresets)
                      Expanded(
                        child: Padding(
                          padding:
                              const EdgeInsets.symmetric(
                            horizontal: 3,
                          ),
                          child: _GlassPill(
                            label: '$speed×',
                            selected:
                                _near(settings.speed, speed) &&
                                !daycore &&
                                !nightcore,
                            onTap: () {
                              fx.commit({'speed': speed});
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),

            _ToggleRow(
              title: 'Keep original pitch',
              subtitle: 'Off gives the classic tape speed-up',
              value: !settings.tape,
              onChanged: (value) {
                fx.commit({'tape': !value});
              },
            ),
          ],
        ),

        const SizedBox(height: 12),

        const _SectionHeader(title: 'Tempo presets'),

        Row(
          children: [
            Expanded(
              child: _GlassPill(
                label: 'Daycore',
                selected: daycore,
                onTap: () {
                  fx.commit(
                    daycore
                        ? {'speed': 1.0, 'tape': false}
                        : {'speed': 0.75, 'tape': true},
                  );
                },
              ),
            ),

            const SizedBox(width: 8),

            Expanded(
              child: _GlassPill(
                label: 'Nightcore',
                selected: nightcore,
                onTap: () {
                  fx.commit(
                    nightcore
                        ? {'speed': 1.0, 'tape': false}
                        : {'speed': 1.5, 'tape': true},
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================
// CHAIN — REORDERABLE SIGNAL FLOW
// ============================================================

class _ChainTab extends StatelessWidget {
  const _ChainTab({
    super.key,
    required this.fx,
  });

  final StudioFxState fx;

  static const _names = {
    'eq': 'Equalizer',
    'filter': 'Filter',
    'drive': 'Warmth',
    'chorus': 'Chorus',
    'echo': 'Echo',
    'reverb': 'Reverb',
  };

  bool _active(String id, FxSettings settings) {
    return switch (id) {
      'eq' => settings.eq.any((v) => v != 0),
      'filter' => settings.filter.abs() >= 0.03,
      'drive' => settings.drive > 0.005,
      'chorus' => settings.chorus > 0.005,
      'echo' => settings.echo > 0.005,
      'reverb' => settings.reverb != 'none',
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final settings = fx.settings;
    final chain = settings.chain;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'Signal flow',
          action: _TextAction(
            label: 'Reset order',
            enabled: chain.join(',') != kFxChain.join(','),
            onTap: () {
              fx.commit({'chain': kFxChain});
            },
          ),
        ),

        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(15),
          ),
          child: ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: chain.length,
            onReorder: (oldIndex, newIndex) {
              if (newIndex > oldIndex) newIndex--;

              final next = List<String>.of(chain);

              next.insert(
                newIndex,
                next.removeAt(oldIndex),
              );

              HapticFeedback.selectionClick();

              fx.commit({'chain': next});
            },
            proxyDecorator: (child, index, animation) {
              return AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (_, content) {
                  return Transform.scale(
                    scale: 1 + 0.025 * animation.value,
                    child: Material(
                      color: const Color(0xFF363638),
                      borderRadius:
                          BorderRadius.circular(13),
                      child: content,
                    ),
                  );
                },
              );
            },
            itemBuilder: (_, index) {
              final id = chain[index];
              final active = _active(id, settings);

              return Container(
                key: ValueKey(id),
                height: 44,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                ),
                decoration: BoxDecoration(
                  border: index == 0
                      ? null
                      : const Border(
                          top: BorderSide(
                            color: _separator,
                            width: 0.5,
                          ),
                        ),
                ),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: const Icon(
                          CupertinoIcons.line_horizontal_3,
                          size: 18,
                          color: _muted,
                        ),
                      ),
                    ),

                    const SizedBox(width: 8),

                    Expanded(
                      child: Text(
                        _names[id] ?? id,
                        style: _textStyle(size: 14),
                      ),
                    ),

                    Text(
                      active ? 'Active' : 'Off',
                      style: _textStyle(
                        size: 12,
                        color: active ? _rose : _muted,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 8),

        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 4,
          ),
          child: Text(
            'Sound flows from top to bottom. Drag to '
            'reorder the effects.',
            style: _textStyle(
              size: 11.5,
              color: _muted,
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// LIVE NATIVE 36-BAND SPECTRUM
// ============================================================

class _LiveSpectrum extends StatefulWidget {
  const _LiveSpectrum({
    required this.engine,
    required this.dim,
  });

  final FxEngine? engine;
  final bool dim;

  @override
  State<_LiveSpectrum> createState() =>
      _LiveSpectrumState();
}

class _LiveSpectrumState extends State<_LiveSpectrum>
    with SingleTickerProviderStateMixin {
  static const int _bandCount = 36;

  final List<double> _levels =
      List<double>.filled(_bandCount, 0);

  List<double> _targets =
      List<double>.filled(_bandCount, 0);

  final ValueNotifier<int> _repaint =
      ValueNotifier<int>(0);

  StreamSubscription<List<double>>? _subscription;

  late final Ticker _ticker;

  DateTime _lastUpdate =
      DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();

    _bind();

    _ticker = createTicker((_) {
      final stale = DateTime.now()
              .difference(_lastUpdate)
              .inMilliseconds >
          400;

      bool changed = false;

      for (int i = 0; i < _bandCount; i++) {
        final target = stale ? 0.0 : _targets[i];
        final factor =
            target > _levels[i] ? 0.45 : 0.10;

        final next =
            _levels[i] + (target - _levels[i]) * factor;

        if ((next - _levels[i]).abs() > 0.0001) {
          changed = true;
        }

        _levels[i] = next;
      }

      if (changed) {
        _repaint.value++;
      }
    });

    _ticker.start();
  }

  void _bind() {
    _subscription?.cancel();

    _subscription =
        widget.engine?.spectrum.listen(
      (levels) {
        if (levels.length != _bandCount) return;

        _targets = List<double>.of(levels);
        _lastUpdate = DateTime.now();
      },
      onError: (_) {},
    );
  }

  @override
  void didUpdateWidget(covariant _LiveSpectrum oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.engine != widget.engine) {
      _bind();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _ticker.dispose();
    _repaint.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: widget.dim ? 0.25 : 1,
      duration: _duration(context, 240),
      child: SizedBox(
        height: 26,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            return const LinearGradient(
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0, 0.08, 0.92, 1],
            ).createShader(rect);
          },
          child: CustomPaint(
            painter: _SpectrumPainter(
              levels: _levels,
              repaint: _repaint,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.levels,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final List<double> levels;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty || size.width <= 0) return;

    final gap = math.min(2.0, size.width / 72);

    final width = math.max(
      0.5,
      (size.width - gap * (levels.length - 1)) /
          levels.length,
    );

    for (int i = 0; i < levels.length; i++) {
      final level = levels[i].clamp(0.0, 1.0);

      final height = math.max(
        2.0,
        level * size.height,
      );

      final x = i * (width + gap);
      final y = (size.height - height) / 2;

      final rect = Rect.fromLTWH(
        x,
        y,
        width,
        height,
      );

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          Radius.circular(width / 2),
        ),
        Paint()
          ..color = _rose.withValues(
            alpha: 0.45 + level * 0.55,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(
    covariant _SpectrumPainter oldDelegate,
  ) {
    return oldDelegate.levels != levels;
  }
}
