import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import '../../design_system/apple/apple_music_kit.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/reference_music_dock.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';

class GlassCustomizerScreen extends StatelessWidget {
  const GlassCustomizerScreen({super.key});
  @override
  Widget build(BuildContext context) => const LiquidGlassStudio();
}

/// Shared appearance selector, also used directly from Settings.
Future<void> showDockAppearance(BuildContext context, {Offset? anchor}) =>
    showAMSheet<void>(
      context,
      (_) => const AMSheetFrame(
        title: 'Navigation Dock',
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 16),
          child: DockAppearanceChoices(),
        ),
      ),
      anchor: anchor,
      allowAdaptive: false,
    );

class DockAppearanceChoices extends StatelessWidget {
  const DockAppearanceChoices({super.key});
  @override
  Widget build(BuildContext context) {
    final controller = LiquidGlassController.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Shared glass preset',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        const _GlassMaterialChoices(),
        const SizedBox(height: 16),
        const _DropdownPresentationChoices(),
        const SizedBox(height: 16),
        const Text(
          'Dropdown glass style',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        const _DropdownMaterialChoices(),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: SettingsState.instance,
          builder: (_, _) {
            final enabled = SettingsState.instance.dockSliderPill;
            return _Group(
              children: [
                AMSwitchRow(
                  title: 'Dock Slider Pill',
                  subtitle: 'Highlight the active tab',
                  value: enabled,
                  onChanged: SettingsState.instance.setDockSliderPill,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        const Text(
          'Selected tab colour',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<MusicDockAccent>(
          valueListenable: controller.musicDockAccent,
          builder: (_, selected, _) => _Group(
            children: [
              for (final accent in MusicDockAccent.values)
                _ChoiceRow(
                  title: accent.label,
                  selected: selected == accent,
                  leading: Icon(CupertinoIcons.circle_fill, color: accent.color, size: 18),
                  onTap: () {
                    lgHaptic(tick: true);
                    controller.setMusicDockAccent(accent);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class LiquidGlassStudio extends StatefulWidget {
  const LiquidGlassStudio({super.key});
  @override
  State<LiquidGlassStudio> createState() => _LiquidGlassStudioState();
}

class _LiquidGlassStudioState extends State<LiquidGlassStudio>
    with HideDocksMixin {
  @override
  bool get hideMiniPlayerWhileActive => true;
  final _ctl = LiquidGlassController.instance;
  final _settings = SettingsState.instance;
  int _scene = 0, _tab = 0, _section = 0;
  bool _advanced = false, _playing = true, _previewExpanded = true;
  bool _compactPreview = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0D0D0F),
    appBar: AppBar(
      backgroundColor: const Color(0xFF0D0D0F),
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      title: const Text('Appearance', style: TextStyle(fontSize: 17)),
      actions: [
        TextButton(
          onPressed: () {
            lgHaptic(tick: true);
            _ctl.reset();
          },
          child: const Text('Reset', style: TextStyle(color: kAppleRed)),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([
        _ctl,
        _settings,
        _ctl.musicDock,
        _ctl.musicDockAccent,
      ]),
      builder: (context, _) {
        final c = _ctl.c;
        final instant =
            _settings.reduceMotion || MediaQuery.disableAnimationsOf(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final sceneHeight = (constraints.maxHeight * .33)
                .clamp(132.0, 214.0)
                .toDouble();
            final canExpand = constraints.maxHeight >= 330;
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                    children: [
                      const Text(
                        'Liquid Glass',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1.2,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Light, colour and depth. Make Zenify yours.',
                        style: TextStyle(color: Colors.white54, fontSize: 14),
                      ),
                      const SizedBox(height: 16),
                      _Group(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(6),
                            child: Row(
                              children: [
                                for (final (idx, label) in const [
                                  (0, 'Glass'),
                                  (1, 'Colours'),
                                  (2, 'Dock'),
                                ])
                                  Expanded(
                                    child: _Segment(
                                      label: label,
                                      active: _section == idx,
                                      onTap: () =>
                                          setState(() => _section = idx),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_section == 0) ...[
                        _heading('Preset'),
                        const _GlassMaterialChoices(),
                        _heading('Panel presentation'),
                        const _DropdownPresentationChoices(),
                        _heading('Dropdown glass style'),
                        const _DropdownMaterialChoices(),
                        if (c.isSolid) ...[
                          _heading('Colour'),
                          _Group(
                            children: [
                              for (final e in GlassSolids.ids.entries)
                                _ChoiceRow(
                                  title: e.value.$1,
                                  selected: c.solidId == e.key,
                                  leading: _dot(e.value.$2),
                                  onTap: () =>
                                      _ctl.edit((v) => v.solidId = e.key),
                                ),
                            ],
                          ),
                        ] else ...[
                          _heading('Finish'),
                          _Group(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    for (final tone in GlassTone.values)
                                      Expanded(
                                        child: _Segment(
                                          label: switch (tone) {
                                            GlassTone.clear => 'Clear',
                                            GlassTone.dark => 'Tinted',
                                            GlassTone.light => 'Light',
                                          },
                                          active: c.tone == tone,
                                          onTap: () =>
                                              _ctl.edit((v) => v.tone = tone),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              _slider('Clarity', c.style, 0, 1, _ctl.setStyle),
                            ],
                          ),
                          _heading('Fine-tune'),
                          _Group(
                            children: [
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                title: const Text(
                                  'Optical adjustments',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                  ),
                                ),
                                trailing: Icon(
                                  _advanced
                                      ? CupertinoIcons.chevron_up
                                      : CupertinoIcons.chevron_down,
                                  color: Colors.white54,
                                ),
                                onTap: () =>
                                    setState(() => _advanced = !_advanced),
                              ),
                              AnimatedSize(
                                duration: instant
                                    ? Duration.zero
                                    : const Duration(milliseconds: 200),
                                curve: Curves.easeOutCubic,
                                alignment: Alignment.topCenter,
                                child: !_advanced
                                    ? const SizedBox(width: double.infinity)
                                    : Column(
                                        children: [
                                          _slider(
                                            'Diffusion',
                                            c.blur,
                                            0,
                                            28,
                                            (x) => _ctl.edit((v) => v.blur = x),
                                            unit: ' px',
                                          ),
                                          _slider(
                                            'Opacity',
                                            c.opacity,
                                            .04,
                                            .55,
                                            (x) =>
                                                _ctl.edit((v) => v.opacity = x),
                                          ),
                                          _slider(
                                            'Lens distortion',
                                            c.refraction,
                                            0,
                                            1,
                                            (x) => _ctl.edit(
                                              (v) => v.refraction = x,
                                            ),
                                          ),
                                          _slider(
                                            'Edge light',
                                            c.rim,
                                            0,
                                            1,
                                            (x) => _ctl.edit((v) => v.rim = x),
                                          ),
                                          _slider(
                                            'Colour richness',
                                            c.saturation,
                                            1,
                                            1.65,
                                            (x) => _ctl.edit(
                                              (v) => v.saturation = x,
                                            ),
                                            unit: '×',
                                          ),
                                          _slider(
                                            'Shadow',
                                            c.depth,
                                            0,
                                            1,
                                            (x) =>
                                                _ctl.edit((v) => v.depth = x),
                                          ),
                                        ],
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ] else if (_section == 1) ...[
                        _heading('Icon & text colour'),
                        _Group(
                          children: [
                            _ForegroundPickerRow(
                              title: 'Dock',
                              selectedId: _ctl.dockForegroundId,
                              onSelect: _ctl.setDockForeground,
                              instant: instant,
                            ),
                            _ForegroundPickerRow(
                              title: 'Mini-player',
                              selectedId: _ctl.miniPlayerForegroundId,
                              onSelect: _ctl.setMiniPlayerForeground,
                              instant: instant,
                            ),
                            _ForegroundPickerRow(
                              title: 'Top header',
                              selectedId: _ctl.headerForegroundId,
                              onSelect: _ctl.setHeaderForeground,
                              instant: instant,
                            ),
                            _ForegroundPickerRow(
                              title: 'Dropdowns',
                              palette: LiquidGlassController.dropdownForegroundChoices,
                              selectedId: _ctl.dropdownForegroundId,
                              onSelect: _ctl.setDropdownForeground,
                              instant: instant,
                            ),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
                          child: Text(
                            'Adaptive switches light/dark glass and text to contrast with the area behind each menu. Manual colours remain available.',
                            style: TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                        ),
                        _heading('Dropdown background'),
                        _Group(
                          children: [
                            _ForegroundPickerRow(
                              title: 'Tint colour',
                              selectedId: _ctl.dropdownTintId,
                              palette: GlassTints.ids,
                              emptyLabel: 'None',
                              onSelect: _ctl.setDropdownTint,
                              instant: instant,
                            ),
                          ],
                        ),
                      ] else ...[
                        _heading('Navigation dock'),
                        const DockAppearanceChoices(),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                          child: Text(
                            'Your playback buttons and navigation destinations stay the same.',
                            style: TextStyle(color: Color(0x73FFFFFF), fontSize: 12),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      const Text(
                        'Preview uses local artwork samples. Changes are saved automatically.',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                _floatingPreview(c, sceneHeight, canExpand, instant),
              ],
            );
          },
        );
      },
    ),
  );

  // This panel is a sibling of the scrolling list, never one of its rows.
  // The list receives the remaining height, so sliders cannot be obscured.
  Widget _floatingPreview(
    LiquidGlassConfig c,
    double height,
    bool canExpand,
    bool instant,
  ) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF19191C),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: Colors.white12, width: .7),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 18,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 8),
                const Text(
                  'Live preview',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.isSolid || !_settings.glassEffects
                        ? 'Solid material'
                        : 'Zenify Blur',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                    ),
                  ),
                ),
                if (!_ctl.musicDock.value)
                  IconButton(
                    tooltip: _compactPreview
                        ? 'Preview expanded dock'
                        : 'Preview compact dock',
                    visualDensity: VisualDensity.compact,
                    onPressed: canExpand && _previewExpanded
                        ? () => setState(() => _compactPreview = !_compactPreview)
                        : null,
                    icon: Icon(
                      _compactPreview ? CupertinoIcons.arrow_up_arrow_down : CupertinoIcons.chevron_compact_down,
                      color: Colors.white70,
                      size: 19,
                    ),
                  ),
                IconButton(
                  tooltip: _previewExpanded
                      ? 'Collapse preview'
                      : 'Expand preview',
                  visualDensity: VisualDensity.compact,
                  onPressed: canExpand
                      ? () =>
                            setState(() => _previewExpanded = !_previewExpanded)
                      : null,
                  icon: Icon(
                    _previewExpanded && canExpand
                        ? CupertinoIcons.chevron_down
                        : CupertinoIcons.chevron_up,
                    color: Colors.white70,
                    size: 20,
                  ),
                ),
              ],
            ),
            if (canExpand)
              AnimatedSize(
                duration: instant
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: !_previewExpanded
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _preview(c, height),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (var i = 0; i < 3; i++)
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: i == 2 ? 0 : 5,
                                    ),
                                    child: _Segment(
                                      label: ['Artwork', 'Light', 'Text'][i],
                                      active: i == _scene,
                                      onTap: () {
                                        lgHaptic(tick: true);
                                        setState(() => _scene = i);
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _preview(
    LiquidGlassConfig c,
    double height,
  ) => TweenAnimationBuilder<double>(
    tween: Tween<double>(
      begin: 1,
      end: _compactPreview && !_ctl.musicDock.value ? 0 : 1,
    ),
    duration: _settings.reduceMotion || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240),
    curve: Curves.easeOutCubic,
    builder: (context, progress, _) => ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: CustomPaint(painter: _SamplePainter(_scene)),
            ),
            if (height >= 160)
              Positioned(
                left: 14,
                right: 14,
                top: 8,
                child: AppleGlass(
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.waveform,
                          size: 20,
                          color: _ctl.headerForeground,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Preview',
                            style: TextStyle(
                              color: _ctl.headerForeground,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          CupertinoIcons.ellipsis,
                          color: _ctl.headerForeground,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 72 - 60 * progress,
              right: 72 - 60 * progress,
              bottom: _ctl.musicDock.value ? 73 : 10 + 62 * progress,
              child: AppleGlass(
                borderRadius: BorderRadius.circular(28),
                child: SizedBox(
                  height: _ctl.musicDock.value ? 44 : 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 27 + 6 * progress,
                          height: 27 + 6 * progress,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(7),
                            gradient: const LinearGradient(
                              colors: [Color(0xFFBD2854), Color(0xFF443CA4)],
                            ),
                          ),
                          child: const Icon(
                            CupertinoIcons.music_note,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Glass preview',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _ctl.miniPlayerForeground,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Sample artwork',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _ctl.miniPlayerForeground.withValues(
                                    alpha: .65,
                                  ),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: _playing ? 'Pause preview' : 'Play preview',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _playing = !_playing),
                          icon: Icon(
                            _playing
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            color: _ctl.miniPlayerForeground,
                            size: 22,
                          ),
                        ),
                        if (progress > .55) ...[
                          Icon(
                            CupertinoIcons.forward_fill,
                            size: 24,
                            color: _ctl.miniPlayerForeground,
                          ),
                          const SizedBox(width: 4),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: ReferenceMusicDock(
                height: 56,
                index: _tab,
                onSelect: (i) => setState(() {
                  _tab = i;
                  _compactPreview = false;
                }),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 23, 4, 8),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white54,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
  Widget _dot(Color color) => Container(
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white24),
    ),
  );
  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change, {
    String unit = '%',
  }) {
    final v = value.clamp(min, max).toDouble();
    final text = unit == '%'
        ? '${(v * 100).round()}%'
        : unit == '×'
        ? '${v.toStringAsFixed(2)}×'
        : '${v.round()}$unit';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 1),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
              Text(
                text,
                style: const TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
              value: v,
              min: min,
              max: max,
              activeColor: Colors.white,
              inactiveColor: Colors.white12,
              onChanged: change,
            ),
          ),
        ],
      ),
    );
  }
}

class _ForegroundPickerRow extends StatelessWidget {
  const _ForegroundPickerRow({
    required this.title,
    required this.selectedId,
    required this.onSelect,
    required this.instant,
    this.palette = ChromeForegrounds.ids,
    this.emptyLabel = 'Auto',
  });

  final String title;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final bool instant;
  final Map<String, (String, Color?)> palette;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final currentLabel = palette[selectedId]?.$1 ?? emptyLabel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                currentLabel,
                style: const TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: palette.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final entry = palette.entries.elementAt(index);
                final id = entry.key;
                final label = entry.value.$1;
                final color = entry.value.$2;
                final selected = id == selectedId;
                final isLight =
                    color != null && color.computeLuminance() > 0.65;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: '$title $label',
                  child: GestureDetector(
                    onTap: () {
                      lgHaptic(tick: true);
                      onSelect(id);
                    },
                    child: AnimatedContainer(
                      duration: instant
                          ? Duration.zero
                          : const Duration(milliseconds: 150),
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color ?? const Color(0xFF363638),
                        border: Border.all(
                          color: selected ? Colors.white : Colors.white24,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: selected
                          ? Icon(
                              CupertinoIcons.checkmark,
                              size: 16,
                              color: isLight ? Colors.black : Colors.white,
                            )
                          : color == null
                          ? Center(
                              child: Text(
                                id == 'adaptive' ? '◐' : 'A',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DropdownMaterialChoices extends StatelessWidget {
  const _DropdownMaterialChoices();

  @override
  Widget build(BuildContext context) {
    final controller = LiquidGlassController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) {
        final current = controller.dropdownMaterialId;
        const choices = [
          ('light_menu', 'Light Glass', 'Frosted menus with dark labels and a separate media preview', CupertinoIcons.rectangle_stack),
          ('follow', 'Follow Glass Style', 'Match the main glass material', CupertinoIcons.sparkles),
          ('music_frost', 'Music Frost', 'Dark charcoal with a soft blur', CupertinoIcons.music_albums),
          ('silk', 'Silk Glass', 'Clear transmission with a subtle edge', CupertinoIcons.circle_grid_3x3),
          ('liquid', 'Liquid Glass', 'Clear glass with refraction', CupertinoIcons.drop),
          ('soft', 'Soft Glass', 'Balanced blur and contrast', CupertinoIcons.circle_lefthalf_fill),
          ('frosted', 'Frosted', 'More blur and less visible detail', CupertinoIcons.snow),
          ('black', 'Solid', 'Flat colour', CupertinoIcons.square_fill),
        ];
        return _Group(
          children: [
            for (final (id, title, subtitle, icon) in choices)
              _ChoiceRow(
                title: title,
                subtitle: subtitle,
                selected: current == id,
                leading: Icon(icon, color: Colors.white70, size: 18),
                onTap: () {
                  lgHaptic(tick: true);
                  if (id == 'light_menu' && controller.adaptiveDropdown) {
                    controller.setDropdownForeground('auto');
                  }
                  controller.setDropdownMaterial(id);
                },
              ),
          ],
        );
      },
    );
  }
}

class _DropdownPresentationChoices extends StatelessWidget {
  const _DropdownPresentationChoices();
  @override
  Widget build(BuildContext context) {
    final controller = LiquidGlassController.instance;
    return ValueListenableBuilder<GlassMenuPresentation>(
      valueListenable: controller.menuPresentation,
      builder: (_, selected, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Group(children: [
            for (final mode in GlassMenuPresentation.values)
              _ChoiceRow(title: mode.label, selected: mode == selected,
                onTap: () { lgHaptic(tick: true); controller.setMenuPresentation(mode); }),
          ]),
          Builder(builder: (anchorContext) => TextButton(
            onPressed: () => ZenDropdown.showCompact<String>(context: anchorContext,
              anchor: ZenDropdown.anchorOf(anchorContext), options: const [
                (value: 'settings', label: 'Settings'), (value: 'account', label: 'Account'),
              ]),
            child: const Text('Preview dropdown', style: TextStyle(fontFamily: 'SF Pro')),
          )),
          const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text('Dropdowns open beside the tapped control. These modes apply to larger panels. Forms stay as sheets.',
              style: TextStyle(color: Colors.white54, fontSize: 12, fontFamily: 'SF Pro'))),
        ],
      ),
    );
  }
}

class _GlassMaterialChoices extends StatelessWidget {
  const _GlassMaterialChoices();

  @override
  Widget build(BuildContext context) {
    final controller = LiquidGlassController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) {
        final c = controller.c;
        final current = c.isSolid
            ? 'solid'
            : c.isMusicFrost
            ? 'music_frost'
            : c.isSilkPreset
            ? 'silk'
            : c.style < .30
            ? 'frosted'
            : c.style < .70
            ? 'soft'
            : 'liquid';
        const choices = [
          ('music_frost', 'Music Frost', 'Dark charcoal with a soft blur', CupertinoIcons.music_albums),
          ('silk', 'Silk Glass', 'Clear transmission with a subtle edge', CupertinoIcons.circle_grid_3x3),
          ('liquid', 'Liquid Glass', 'Clear glass with refraction', CupertinoIcons.drop),
          ('soft', 'Soft Glass', 'Balanced blur and contrast', CupertinoIcons.circle_lefthalf_fill),
          ('frosted', 'Frosted', 'More blur and less visible detail', CupertinoIcons.snow),
          ('solid', 'Solid', 'Flat colour', CupertinoIcons.square_fill),
        ];
        return _Group(
          children: [
            for (final (id, title, description, icon) in choices)
              _ChoiceRow(
                title: title,
                subtitle: description,
                selected: current == id,
                leading: Icon(icon, color: Colors.white70),
                onTap: () {
                  lgHaptic(tick: true);
                  if (id == 'solid') {
                    controller.edit((value) => value.mode = GlassMode.solid);
                  } else {
                    SettingsState.instance.setGlassEffects(true);
                    controller.preset(id);
                  }
                },
              ),
          ],
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: ColoredBox(
      color: const Color(0xFF1C1C1E),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 1,
                thickness: .5,
                indent: 14,
                color: Colors.white12,
              ),
            children[i],
          ],
        ],
      ),
    ),
  );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
    this.leading,
  });
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: leading,
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
      trailing: selected
          ? const Icon(CupertinoIcons.checkmark, color: kAppleRed, size: 21)
          : const SizedBox(width: 21),
      onTap: onTap,
    ),
  );
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.active,
    required this.onTap,
  });
  final String label;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: active,
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration:
            SettingsState.instance.reduceMotion ||
                MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: active ? const Color(0xFF414144) : const Color(0xFF242426),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: active ? Colors.white : Colors.white60,
              fontWeight: FontWeight.w500,
              fontSize: 12,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Local vector sample: no network, no animated texture, no photo decoding.
class _SamplePainter extends CustomPainter {
  const _SamplePainter(this.scene);
  final int scene;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..color = scene == 1
            ? const Color(0xFFF1F0EC)
            : const Color(0xFF161619),
    );
    final colors = [
      const Color(0xFF0AAE8B),
      const Color(0xFFF23581),
      const Color(0xFFDEAA25),
      const Color(0xFF6550C9),
    ];
    for (var i = 0; i < 6; i++) {
      final w = size.width / 2;
      final h = size.height / 3;
      final r = Rect.fromLTWH(
        (i % 2) * w + 5,
        (i ~/ 2) * h + 5,
        w - 10,
        h - 10,
      );
      final color = colors[i % colors.length];
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)));
      canvas.drawRect(
        r,
        Paint()..color = scene == 2 ? const Color(0xFF252529) : color,
      );
      if (scene != 2) {
        canvas.drawCircle(
          r.center + Offset(r.width * .24, -r.height * .15),
          r.width * .36,
          Paint()..color = Colors.white.withValues(alpha: .22),
        );
        canvas.drawCircle(
          r.center + Offset(-r.width * .23, r.height * .35),
          r.width * .25,
          Paint()..color = Colors.black.withValues(alpha: .30),
        );
      }
      final t = TextPainter(
        text: TextSpan(
          text: scene == 2
              ? 'Glass & light'
              : ['Dance', 'Pop', 'Indie', 'Soul', 'New', 'Mix'][i],
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: (r.width - 12).clamp(0.0, double.infinity));
      t.paint(canvas, Offset(r.left + 8, r.bottom - t.height - 5));
      // Strong diagonal lines and small text make refraction testable, not
      // just visible as a colour gradient. These are local demo graphics.
      final stroke = Paint()
        ..color = Colors.white.withValues(alpha: .32)
        ..strokeWidth = 1.4;
      for (var k = 0; k < 4; k++) {
        final x = r.left + r.width * .38 + k * 13;
        canvas.drawLine(Offset(x, r.top), Offset(x + 30, r.bottom), stroke);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SamplePainter old) => old.scene != scene;
}
