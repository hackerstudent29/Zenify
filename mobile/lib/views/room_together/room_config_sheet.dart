import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/tokens/app_typography.dart';
import '../../services/dock_visibility.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/room_models.dart';

/// Full-screen create page, using the same validated room configuration.
Future<RoomConfig?> showRoomConfigPage(BuildContext context, {required String mode, required String hostName}) =>
    Navigator.of(context).push<RoomConfig>(CupertinoPageRoute<RoomConfig>(builder: (_) => _CreatePage(mode: mode, hostName: hostName)));

class _CreatePage extends StatefulWidget {
  const _CreatePage({required this.mode, required this.hostName});
  final String mode, hostName;
  @override
  State<_CreatePage> createState() => _CreatePageState();
}
class _CreatePageState extends State<_CreatePage> {
  final _scroll = ScrollController();
  @override
  void dispose() { _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
    child: Scaffold(
      backgroundColor: AppColors.bg,
      body: _ConfigBody(scroll: _scroll, mode: widget.mode, hostName: widget.hostName, fullPage: true),
    ),
  );
}

/// Shows the creation sheet. Returns a validated config or null if dismissed.
Future<RoomConfig?> showRoomConfigSheet(BuildContext context, {required String mode, required String hostName}) {
  return AppleSheet.show<RoomConfig>(
    context,
    initial: 0.9,
    max: 0.96,
    builder: (ctx, scroll) => _ConfigBody(scroll: scroll, mode: mode, hostName: hostName),
  );
}

class _ConfigBody extends StatefulWidget {
  const _ConfigBody({required this.scroll, required this.mode, required this.hostName, this.fullPage = false});
  final bool fullPage;
  final ScrollController scroll;
  final String mode;
  final String hostName;
  @override
  State<_ConfigBody> createState() => _ConfigBodyState();
}

class _ConfigBodyState extends State<_ConfigBody> {
  late final RoomConfig _c = RoomConfig(mode: widget.mode, durationMinutes: 60, name: "${widget.hostName}'s room");
  late final TextEditingController _name = TextEditingController(text: _c.name);
  final TextEditingController _pw = TextEditingController();
  bool _review = false;
  bool _usePassword = false;
  int _durIdx = 1; // 1 hour default
  double _customHours = 4;
  String? _error;
  int? _artworkPreset;

  @override
  void dispose() {
    _name.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 85);
      if (f != null && mounted) setState(() {
        _c.coverPath = f.path;
        _artworkPreset = null;
      });
    } catch (_) {
      if (mounted) appleToast(context, 'Could not open photos.');
    }
  }

  void _toggleRole(RoomRole r, bool on) {
    setState(() {
      on ? _c.enabledRoles.add(r) : _c.enabledRoles.remove(r);
      _c.normalize();
    });
  }

  void _goReview() {
    _c.name = _name.text;
    _c.password = (!_c.isPublic && _usePassword) ? _pw.text : null;
    final preset = DurationPreset.all[_durIdx];
    _c.durationMinutes = preset.custom ? (_customHours * 60).round() : preset.minutes;
    _c.normalize();
    final err = widget.fullPage && !_c.isPublic && _usePassword && _pw.text.length < 4
        ? 'Password needs 4+ characters.'
        : _c.validate();
    if (err != null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = err);
      return;
    }
    if (widget.fullPage) { FocusScope.of(context).unfocus(); Navigator.of(context).pop(_c); return; }
    setState(() {
      _error = null;
      _review = true;
    });
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.fullPage) return _buildEssentialsPage();
    return Column(children: [
      SheetHeader(
        title: _review ? 'Review' : 'New Room',
        leading: _review ? CircleIconButton(icon: CupertinoIcons.chevron_left, size: 32, iconSize: 15, onTap: () => setState(() => _review = false)) : null,
        onClose: () => Navigator.of(context).pop(),
      ),
      Expanded(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a), child: child)),
          child: _review ? _buildReview() : _buildForm(),
        ),
      ),
    ]);
  }

  // ───────────────────── Full-screen Essentials ─────────────────────
  // The form fills the route, including its system safe areas. Only the
  // independently floating controls and non-interactive edge fades sit above it.

  static const _captionColour = Color(0xFFA2A2A6);
  static const _fieldStyle = TextStyle(
    fontFamily: AppTypography.fontPro,
    fontFamilyFallback: AppTypography.fontFamilyFallback,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: -.12,
    color: AppColors.textPrimary,
  );
  static const _captionStyle = TextStyle(
    fontFamily: AppTypography.fontPro,
    fontFamilyFallback: AppTypography.fontFamilyFallback,
    fontSize: 12,
    color: _captionColour,
    height: 1.3,
  );
  static const _sectionStyle = TextStyle(
    fontFamily: AppTypography.fontDisplay,
    fontFamilyFallback: AppTypography.fontFamilyFallback,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -.35,
    color: AppColors.textPrimary,
  );

  Widget _buildEssentialsPage() {
    final safe = MediaQuery.paddingOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final headerHeight = 48.0 * textScale.clamp(1.0, 1.3).toDouble();
    final bottomInset = safe.bottom + 9;
    final errorSpace = _error == null ? 0.0 : 72.0 * textScale.clamp(1.0, 2.0).toDouble();

    return DefaultTextStyle(
      style: _fieldStyle,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final available = bounds.maxWidth - safe.left - safe.right;
          final horizontal = available >= 620;
          final side = available < 350 ? 14.0 : horizontal ? 24.0 : 20.0;
          final narrow = available < 345;
          final edgeTop = safe.top + 45;
          final edgeBottom = safe.bottom + 52;

          return Stack(
            fit: StackFit.expand,
            children: [
              ListView(
                key: const ValueKey('essentials-form'),
                controller: widget.scroll,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                padding: EdgeInsets.fromLTRB(
                  safe.left + side,
                  safe.top + headerHeight + 10,
                  safe.right + side,
                  bottomInset + 50 + errorSpace + 18,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: horizontal
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [_essentialsIdentity(), _essentialsMode(), _essentialsDuration()],
                                )),
                                const SizedBox(width: 20),
                                Expanded(child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [_essentialsSettings(first: true), _essentialsRoles()],
                                )),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _essentialsIdentity(),
                                _essentialsMode(),
                                _essentialsSettings(),
                                _essentialsDuration(),
                                _essentialsRoles(),
                              ],
                            ),
                    ),
                  ),
                ],
              ),

              // These two gradients affect only the screen edges. No blur,
              // header panel, footer panel, or tap-blocking scrim is used.
              Positioned(
                top: 0, left: 0, right: 0, height: edgeTop,
                child: const IgnorePointer(child: _RoomEdgeFade(top: true)),
              ),
              Positioned(
                bottom: 0, left: 0, right: 0, height: edgeBottom,
                child: const IgnorePointer(child: _RoomEdgeFade(top: false)),
              ),

              // Same line, exact centre: title has no surrounding surface.
              Positioned(
                top: safe.top, left: safe.left + side, right: safe.right + side,
                height: headerHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: narrow ? 46 : 91),
                          child: const Text(
                            'Create Room',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTypography.fontDisplay,
                              fontFamilyFallback: AppTypography.fontFamilyFallback,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -.35,
                              color: AppColors.textPrimary,
                              shadows: [Shadow(color: Colors.black87, blurRadius: 5, offset: Offset(0, 1))],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _essentialsNavButton(
                        icon: CupertinoIcons.chevron_left,
                        semanticLabel: 'Back',
                        onTap: _confirmDiscard,
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _essentialsNavButton(
                        icon: CupertinoIcons.bookmark,
                        label: narrow ? null : 'Presets',
                        semanticLabel: 'Room presets',
                        onTap: _openEssentialsPresets,
                      ),
                    ),
                  ],
                ),
              ),

              // The footer is deliberately transparent. Padding on the scroll
              // content guarantees the final Permissions row clears this pill.
              Positioned(
                left: safe.left + side, right: safe.right + side, bottom: bottomInset,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Semantics(
                              liveRegion: true,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(_error!, style: _captionStyle.copyWith(color: AppColors.accentSoft)),
                              ),
                            ),
                          ),
                        PillButton(
                          label: 'Create Room',
                          icon: CupertinoIcons.plus,
                          color: AppColors.accent,
                          expand: true,
                          onTap: _goReview,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _essentialsNavButton({
    required IconData icon,
    required String semanticLabel,
    String? label,
    Color background = AppColors.surface,
    required VoidCallback onTap,
  }) => Semantics(
    label: semanticLabel,
    button: true,
    child: SpringPressable(
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Center(
          widthFactor: 1,
          child: Container(
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: EdgeInsets.symmetric(horizontal: label == null ? 10 : 12),
            decoration: ShapeDecoration(color: background, shape: const StadiumBorder()),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: label == null ? 18 : 15, color: AppColors.textPrimary),
              if (label != null) ...[
                const SizedBox(width: 5),
                Text(label, style: _fieldStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
      ),
    ),
  );

  Widget _essentialsGroup(List<Widget> children, {Color color = AppColors.surface}) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: ColoredBox(
      color: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1)
              const Padding(
                padding: EdgeInsets.only(left: 12),
                child: Divider(height: .5, thickness: .5, color: AppColors.hairline),
              ),
          ],
        ],
      ),
    ),
  );

  Widget _essentialsSection(String title, Widget content, {bool first = false}) => Padding(
    padding: EdgeInsets.only(top: first ? 0 : 17),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: _sectionStyle),
        const SizedBox(height: 9),
        content,
      ],
    ),
  );

  Widget _essentialsIdentity() => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        Semantics(
          button: true,
          label: 'Change room artwork',
          child: SpringPressable(
            onTap: _openEssentialsArtwork,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 66, height: 66,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft, end: Alignment.bottomRight,
                          colors: [Color(0xFF71536B), Color(0xFFAA6A79), Color(0xFF422D4D)],
                        ),
                      ),
                      child: Center(child: Icon(CupertinoIcons.music_note_2, color: Colors.white, size: 25)),
                    ),
                    if (_c.coverPath != null)
                      Image.file(File(_c.coverPath!), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                    Positioned(
                      right: 4, bottom: 4,
                      child: Container(
                        width: 21, height: 21,
                        decoration: const BoxDecoration(color: Color(0xD9151519), shape: BoxShape.circle),
                        child: const Icon(CupertinoIcons.pencil, size: 12, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Room name', style: _captionStyle),
              CupertinoTextField(
                controller: _name,
                maxLength: 40,
                placeholder: 'Name your room',
                placeholderStyle: _fieldStyle.copyWith(color: AppColors.textTertiary),
                style: _fieldStyle.copyWith(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -.35),
                cursorColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(vertical: 5),
                decoration: null,
                scrollPadding: const EdgeInsets.only(top: 110, bottom: 110),
                onChanged: (_) => setState(() => _error = null),
              ),
              Text('${_name.text.length}/40 characters', style: _captionStyle.copyWith(fontSize: 11.5)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _essentialsMode() => _essentialsSection(
    'Room mode',
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: const ShapeDecoration(color: AppColors.surface, shape: StadiumBorder()),
          child: Row(
            children: [
              for (final option in ['collab', 'dj'])
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: _c.mode == option,
                    child: SpringPressable(
                      onTap: () {
                        if (_c.mode == option) return;
                        setState(() {
                          _c.mode = option;
                          _c.permissions = RoomConfig.defaultPermissions(option);
                          _c.normalize();
                          _error = null;
                        });
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        constraints: const BoxConstraints(minHeight: 38),
                        decoration: ShapeDecoration(
                          color: _c.mode == option ? AppColors.surface2 : Colors.transparent,
                          shape: const StadiumBorder(),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(option == 'collab' ? CupertinoIcons.person_2 : CupertinoIcons.music_note_2,
                            size: 17, color: _c.mode == option ? AppColors.accent : _captionColour),
                          const SizedBox(width: 7),
                          Text(option == 'collab' ? 'Jam' : 'DJ',
                            style: _fieldStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w600,
                              color: _c.mode == option ? AppColors.textPrimary : _captionColour)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(3, 7, 3, 0),
          child: Text(_c.mode == 'collab' ? 'Everyone can contribute.' : 'Music is controlled by DJs.',
            style: _captionStyle.copyWith(fontSize: 11.5)),
        ),
      ],
    ),
  );

  Widget _essentialsRow({
    required String title,
    IconData? icon,
    String? value,
    Widget? trailing,
    VoidCallback? onTap,
    bool chevron = false,
    String? subtitle,
  }) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 33),
        child: Row(
          children: [
            if (icon != null) ...[
              SizedBox(width: 26, height: 26, child: Icon(icon, size: 18, color: AppColors.textPrimary)),
              const SizedBox(width: 9),
            ],
            Expanded(
              flex: value == null ? 1 : 3,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _fieldStyle),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _captionStyle),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 6),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: _captionStyle.copyWith(fontSize: 12.5)),
            ],
            if (trailing != null) ...[const SizedBox(width: 7), trailing],
            if (chevron) ...[
              const SizedBox(width: 7),
              const Icon(CupertinoIcons.chevron_right, size: 13, color: _captionColour),
            ],
          ],
        ),
      ),
    );
    return onTap == null ? child : Semantics(
      button: true,
      child: SpringPressable(pressedScale: .985, onTap: onTap, child: child),
    );
  }

  Widget _essentialsSwitch(String label, bool value, ValueChanged<bool> change, {IconData? icon}) =>
      _essentialsRow(
        title: label,
        icon: icon,
        trailing: Semantics(
          label: label,
          child: Transform.scale(
            scale: .84,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: AppColors.accent,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                change(v);
              },
            ),
          ),
        ),
      );

  Widget _participantStepper() => Container(
    decoration: const ShapeDecoration(color: AppColors.surface2, shape: StadiumBorder()),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _stepControl(CupertinoIcons.minus, 'Remove a participant', _c.maxParticipants > 2 ? -1 : null),
        SizedBox(
          width: 25,
          child: Text('${_c.maxParticipants}', textAlign: TextAlign.center,
            style: _fieldStyle.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
        ),
        _stepControl(CupertinoIcons.plus, 'Add a participant', _c.maxParticipants < 50 ? 1 : null),
      ],
    ),
  );

  Widget _stepControl(IconData icon, String label, int? delta) => Semantics(
    label: label,
    button: true,
    enabled: delta != null,
    child: SpringPressable(
      onTap: delta == null ? null : () => setState(() {
        _c.maxParticipants = (_c.maxParticipants + delta).clamp(2, 50).toInt();
        _error = null;
      }),
      child: SizedBox(
        width: 33, height: 32,
        child: Icon(icon, size: 15, color: delta == null ? AppColors.textTertiary : AppColors.textPrimary),
      ),
    ),
  );

  Widget _essentialsSettings({bool first = false}) => _essentialsSection(
    'Room settings',
    _essentialsGroup([
      _essentialsRow(title: 'Participants', icon: CupertinoIcons.person_2, trailing: _participantStepper()),
      _essentialsSwitch('Public room', _c.isPublic, (v) => setState(() {
        _c.isPublic = v;
        if (v) {
          _usePassword = false;
          _pw.clear();
          _c.password = null;
          _error = null;
        }
      }), icon: CupertinoIcons.globe),
      if (!_c.isPublic) ...[
        _essentialsSwitch('Password', _usePassword, (v) => setState(() {
          _usePassword = v;
          if (!v) _pw.clear();
          _error = null;
        }), icon: CupertinoIcons.lock),
        if (_usePassword)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 3, 12, 10),
          child: CupertinoTextField(
            controller: _pw, obscureText: true,
            placeholder: 'At least 4 characters',
            placeholderStyle: _captionStyle,
            style: _fieldStyle,
            cursorColor: AppColors.accent,
            scrollPadding: const EdgeInsets.only(top: 110, bottom: 110),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(10)),
            onChanged: (_) { if (_error != null) setState(() => _error = null); },
          ),
        ),
      ],
      _essentialsRow(title: 'Joining', icon: CupertinoIcons.person_crop_circle_badge_checkmark,
        value: _c.inviteMode.label, chevron: true, onTap: _openEssentialsJoining),
    ]),
    first: first,
  );

  String get _essentialsDurationLabel => DurationPreset.all[_durIdx].custom
      ? '${_customHours.round()} h max'
      : DurationPreset.all[_durIdx].label;

  Widget _essentialsDuration() => _essentialsSection('Duration', _essentialsGroup([
    _essentialsRow(title: 'Duration', icon: CupertinoIcons.clock, value: _essentialsDurationLabel,
      chevron: true, onTap: _openEssentialsDuration),
  ]));

  Widget _essentialsRoles() => _essentialsSection('Roles & permissions', _essentialsGroup([
    _essentialsRow(title: 'Roles', icon: CupertinoIcons.person_2,
      value: '${_c.enabledRoles.length} enabled', chevron: true, onTap: _openEssentialsRoles),
    _essentialsRow(title: 'Permissions', icon: CupertinoIcons.shield,
      value: 'Customize', chevron: true, onTap: _openEssentialsPermissions),
  ]));

  // ─────────────── Contextual, opaque iOS-style sheets ───────────────
  // These share the full-page configuration state; the existing legacy review
  // sheet and its live PermissionEditor remain untouched.

  Future<void> _showEssentialsSheet(
    String title,
    Widget Function(BuildContext, StateSetter) content, {
    String Function()? currentTitle,
  }) async {
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    await DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 480),
        backgroundColor: AppColors.surface,
        barrierColor: Colors.black54,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        clipBehavior: Clip.antiAlias,
        builder: (ctx) => StatefulBuilder(
          builder: (sheetContext, setSheet) {
            final mq = MediaQuery.of(sheetContext);
            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: mq.size.height * .88),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(17, 8, 17, 18),
                  child: DefaultTextStyle(
                    style: _fieldStyle,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Center(child: Container(
                          width: 34, height: 4,
                          decoration: BoxDecoration(color: const Color(0xFF727277), borderRadius: BorderRadius.circular(4)),
                        )),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: Text(currentTitle?.call() ?? title,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: _sectionStyle.copyWith(fontSize: 21))),
                          _essentialsNavButton(
                            icon: CupertinoIcons.xmark, semanticLabel: 'Close sheet',
                            background: AppColors.surface2,
                            onTap: () => Navigator.of(sheetContext).pop(),
                          ),
                        ]),
                        const SizedBox(height: 10),
                        content(sheetContext, setSheet),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _checkmark(bool selected) => SizedBox(
    width: 20,
    child: selected ? const Icon(CupertinoIcons.checkmark, size: 18, color: AppColors.accent) : null,
  );

  Widget _sheetDone(BuildContext ctx, {String label = 'Done'}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: PillButton(label: label, color: AppColors.accent, expand: true, onTap: () => Navigator.of(ctx).pop()),
  );

  Future<void> _openEssentialsJoining() => _showEssentialsSheet(
    'Joining',
    (ctx, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _essentialsGroup([
          for (final mode in InviteMode.values)
            _essentialsRow(
              title: mode.label,
              trailing: _checkmark(_c.inviteMode == mode),
              onTap: () {
                setState(() => _c.inviteMode = mode);
                Navigator.of(ctx).pop();
              },
            ),
        ], color: AppColors.surface2),
        const SizedBox(height: 10),
        Text(switch (_c.inviteMode) {
          InviteMode.open => 'Anyone with the code can join.',
          InviteMode.approval => 'The host approves new listeners.',
          InviteMode.inviteOnly => 'An invitation link is required.',
        }, style: _captionStyle),
      ],
    ),
  );

  Future<void> _openEssentialsDuration() => _showEssentialsSheet(
    'Duration',
    (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _essentialsGroup([
          for (var i = 0; i < DurationPreset.all.length; i++)
            _essentialsRow(
              title: DurationPreset.all[i].custom ? 'Custom' : DurationPreset.all[i].label,
              trailing: _checkmark(i == _durIdx),
              onTap: () {
                setState(() { _durIdx = i; _error = null; });
                if (DurationPreset.all[i].custom) {
                  setSheet(() {});
                } else {
                  Navigator.of(ctx).pop();
                }
              },
            ),
        ], color: AppColors.surface2),
        if (DurationPreset.all[_durIdx].custom) ...[
          const SizedBox(height: 12),
          CupertinoSlider(
            value: _customHours,
            min: 4, max: 12, divisions: 8,
            activeColor: AppColors.accent,
            onChanged: (v) {
              if (v.round() != _customHours.round()) HapticFeedback.selectionClick();
              setState(() => _customHours = v);
              setSheet(() {});
            },
          ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('4 h', style: _captionStyle),
            Text('${_customHours.round()} h', style: _fieldStyle),
            const Text('12 h', style: _captionStyle),
          ]),
          _sheetDone(ctx),
        ],
      ],
    ),
  );

  Future<void> _openEssentialsRoles() => _showEssentialsSheet(
    'Room roles',
    (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _essentialsGroup([
          _essentialsRow(
            title: 'Host', subtitle: 'Always enabled',
            icon: CupertinoIcons.person_crop_circle,
            trailing: const Icon(CupertinoIcons.lock_fill, size: 15, color: _captionColour),
          ),
          for (final role in [RoomRole.coHost, RoomRole.dj, RoomRole.member, RoomRole.listener])
            _essentialsSwitch(role.label, _c.enabledRoles.contains(role), (v) {
              _toggleRole(role, v);
              setSheet(() {});
            }),
        ], color: AppColors.surface2),
        const SizedBox(height: 10),
        const Text('Keep Member or Listener enabled so people can join.', style: _captionStyle),
        _sheetDone(ctx),
      ],
    ),
  );

  Future<void> _openEssentialsPermissions() async {
    RoomPermission? selected;
    await _showEssentialsSheet(
      'Permissions',
      (ctx, setSheet) {
        final current = selected;
        if (current != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _essentialsGroup([
                for (final role in _c.thresholdOptions(current))
                  _essentialsRow(title: role.label, trailing: _checkmark(_c.permissions[current] == role),
                    onTap: () {
                      setState(() { _c.permissions[current] = role; _c.normalize(); });
                      setSheet(() => selected = null);
                    }),
              ], color: AppColors.surface2),
              const SizedBox(height: 10),
              const Text('This is the minimum role required for this action.', style: _captionStyle),
              const SizedBox(height: 12),
              PillButton(label: 'Back to permissions', color: AppColors.surface2, expand: true,
                onTap: () => setSheet(() => selected = null)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _essentialsGroup([
              for (final permission in RoomPermission.values)
                _essentialsRow(
                  title: permission.label, icon: permission.icon,
                  value: (_c.permissions[permission] ?? RoomRole.host).label,
                  chevron: true, onTap: () => setSheet(() => selected = permission),
                ),
            ], color: AppColors.surface2),
            const SizedBox(height: 12),
            PillButton(label: 'Reset defaults', color: AppColors.surface2, expand: true, onTap: () {
              setState(() { _c.permissions = RoomConfig.defaultPermissions(_c.mode); _c.normalize(); });
              setSheet(() {});
            }),
            _sheetDone(ctx),
          ],
        );
      },
      currentTitle: () => selected?.label ?? 'Permissions',
    );
  }

  // Original abstract artwork placeholders, rendered to a temporary PNG
  // only on explicit selection. Upload uses the existing RoomConfig.coverPath
  // and the existing room creation flow, just like a gallery photo.
  static const _coverPalettes = <List<Color>>[
    [Color(0xFF71536B), Color(0xFFAA6A79), Color(0xFF422D4D)],
    [Color(0xFF722E35), Color(0xFFC05357), Color(0xFF382034)],
    [Color(0xFF826B41), Color(0xFFA1915B), Color(0xFF3C4744)],
    [Color(0xFF526D78), Color(0xFF42475F), Color(0xFF24283D)],
    [Color(0xFF645184), Color(0xFF3B365B), Color(0xFF241B34)],
    [Color(0xFF5A786D), Color(0xFF8A9174), Color(0xFF303C31)],
  ];

  Future<String> _renderCoverPreset(int index) async {
    const side = 768.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final rect = Rect.fromLTWH(0, 0, side, side);
    canvas.drawRect(rect, Paint()..shader = LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: _coverPalettes[index],
    ).createShader(rect));
    final rings = Paint()
      ..color = const Color(0x21FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (var i = 0; i < 12; i++) {
      canvas.drawCircle(const Offset(side * .72, side * .35), 40 + i * 40.0, rings);
    }
    const note = CupertinoIcons.music_note_2;
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(note.codePoint),
        style: TextStyle(
          fontFamily: note.fontFamily,
          package: note.fontPackage,
          fontSize: 210,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset((side - painter.width) / 2, (side - painter.height) / 2));
    painter.dispose();
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(side.toInt(), side.toInt());
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('Artwork rendering failed.');
        final directory = await getTemporaryDirectory();
        final file = File('${directory.path}/zen_room_cover_${DateTime.now().microsecondsSinceEpoch}.png');
        await file.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes), flush: true);
        return file.path;
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  Future<void> _openEssentialsArtwork() async {
    bool busy = false;
    await _showEssentialsSheet('Room artwork', (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth >= 400 ? 6 : 3;
          return GridView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _coverPalettes.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns, crossAxisSpacing: 8, mainAxisSpacing: 8,
            ),
            itemBuilder: (context, index) => Semantics(
              label: 'Artwork option ${index + 1}',
              button: true,
              selected: _artworkPreset == index,
              child: SpringPressable(
                onTap: busy ? null : () async {
                  setSheet(() => busy = true);
                  try {
                    final path = await _renderCoverPreset(index);
                    if (!mounted || !ctx.mounted) {
                      await File(path).delete().catchError((_) => File(path));
                      return;
                    }
                    setState(() { _c.coverPath = path; _artworkPreset = index; });
                    Navigator.of(ctx).pop();
                  } catch (_) {
                    if (ctx.mounted) setSheet(() => busy = false);
                    if (mounted) appleToast(context, 'Could not create artwork.');
                  }
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _coverPalettes[index],
                    ),
                    border: _artworkPreset == index ? Border.all(color: AppColors.accent, width: 2) : null,
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    const Center(child: Icon(CupertinoIcons.music_note_2, size: 24, color: Colors.white)),
                    if (_artworkPreset == index)
                      const Positioned(top: 6, right: 6, child: Icon(CupertinoIcons.checkmark_circle_fill, size: 17, color: Color(0xFFF5F5F7))),
                  ]),
                ),
              ),
            ),
          );
        }),
        if (busy)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        const SizedBox(height: 10),
        _essentialsGroup([
          _essentialsRow(title: 'Choose from photos', icon: CupertinoIcons.photo_on_rectangle, chevron: true,
            onTap: busy ? null : () {
              Navigator.of(ctx).pop();
              _pickCover();
            }),
          _essentialsRow(title: 'Remove artwork', icon: CupertinoIcons.trash, onTap: busy ? null : () {
            setState(() { _c.coverPath = null; _artworkPreset = null; });
            Navigator.of(ctx).pop();
          }),
        ], color: AppColors.surface2),
      ],
    ));
  }

  Future<void> _confirmDiscard() => _showEssentialsSheet(
    'Discard room setup?',
    (ctx, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Your changes won’t be saved.', style: _captionStyle),
        const SizedBox(height: 12),
        PillButton(label: 'Discard', color: AppColors.accent, expand: true, onTap: () {
          Navigator.of(ctx).pop();
          if (mounted) Navigator.of(context).pop();
        }),
        const SizedBox(height: 8),
        PillButton(label: 'Keep editing', color: AppColors.surface2, expand: true,
          onTap: () => Navigator.of(ctx).pop()),
      ],
    ),
  );

  Future<void> _openEssentialsPresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('zen_room_presets_v1');
      final decoded = raw == null ? null : jsonDecode(raw);
      final entries = decoded is List
          ? decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await _showEssentialsSheet(
        'Room presets',
        (ctx, setSheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _essentialsGroup([
              _essentialsRow(
                title: 'Save current configuration', icon: CupertinoIcons.bookmark, chevron: true,
                onTap: () async {
                  final next = <String, dynamic>{
                    'name': _c.mode == 'collab' ? 'Jam (${_c.maxParticipants})' : 'DJ (${_c.maxParticipants})',
                    'mode': _c.mode,
                    'isPublic': _c.isPublic,
                    'maxParticipants': _c.maxParticipants,
                    'durIdx': _durIdx,
                    'customHours': _customHours,
                    'inviteMode': _c.inviteMode.name,
                  };
                  final updated = [next, ...entries].take(8).toList();
                  try {
                    final saved = await prefs.setString('zen_room_presets_v1', jsonEncode(updated));
                    if (!saved) throw StateError('Could not save preset');
                    if (ctx.mounted) {
                      setSheet(() { entries..clear()..addAll(updated); });
                    }
                    if (mounted) appleToast(context, 'Preset saved');
                  } catch (_) {
                    if (mounted) appleToast(context, 'Could not save preset.');
                  }
                },
              ),
              for (final p in entries)
                _essentialsRow(
                  title: p['name']?.toString() ?? 'Preset',
                  subtitle: "${p['mode'] == 'collab' ? 'Jam' : 'DJ'} · ${p['maxParticipants'] ?? 12} people · ${DurationPreset.all[((p['durIdx'] as num?)?.toInt() ?? 1).clamp(0, DurationPreset.all.length - 1).toInt()].label}",
                  icon: CupertinoIcons.bookmark, chevron: true,
                  onTap: () {
                    setState(() {
                      _c.mode = p['mode'] == 'collab' ? 'collab' : 'dj';
                      _c.isPublic = p['isPublic'] == true;
                      _c.maxParticipants = ((p['maxParticipants'] as num?)?.toInt() ?? 12).clamp(2, 50).toInt();
                      _durIdx = ((p['durIdx'] as num?)?.toInt() ?? 1).clamp(0, DurationPreset.all.length - 1).toInt();
                      _customHours = ((p['customHours'] as num?)?.toDouble() ?? 4).clamp(4.0, 12.0).toDouble();
                      _c.inviteMode = InviteMode.values.firstWhere((m) => m.name == p['inviteMode'], orElse: () => InviteMode.open);
                      _c.permissions = RoomConfig.defaultPermissions(_c.mode);
                      _c.normalize();
                      _error = null;
                    });
                    Navigator.of(ctx).pop();
                    if (mounted) appleToast(context, 'Preset applied');
                  },
                ),
            ], color: AppColors.surface2),
            if (entries.isEmpty) ...[
              const SizedBox(height: 10),
              const Text('No saved presets yet.', style: _captionStyle),
            ],
          ],
        ),
      );
    } catch (_) {
      if (mounted) appleToast(context, 'Could not load room presets.');
    }
  }

  // ───────────────────────── Form ─────────────────────────

  Widget _buildForm() {
    return ListView(
      key: const ValueKey('form'),
      controller: widget.scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
      children: [
        // Cover + name
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Row(children: [
            SpringPressable(
              onTap: _pickCover,
              child: Container(
                width: 68,
                height: 68,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(AT.rLg)),
                child: _c.coverPath == null
                    ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(CupertinoIcons.photo_on_rectangle, color: AT.label2, size: 24),
                        SizedBox(height: 4),
                        Text('Cover', style: TextStyle(color: AT.label2, fontSize: 11)),
                      ])
                    : Image.file(File(_c.coverPath!), fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: CupertinoTextField(
                controller: _name,
                maxLength: 40,
                placeholder: 'Room name',
                placeholderStyle: AT.body.copyWith(color: AT.label3),
                style: AT.body,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(AT.rPill)),
              ),
            ),
          ]),
        ),

        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 12),
            child: Text(_error!, style: AT.footnote.copyWith(color: AT.red)),
          ),

        GroupedSection(title: 'Room settings', children: [
          AppleRow(
            title: 'Participants',
            subtitle: 'Up to ${_c.maxParticipants} people',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              CircleIconButton(icon: CupertinoIcons.minus, size: 32, iconSize: 14, onTap: _c.maxParticipants > 2 ? () => setState(() => _c.maxParticipants--) : null),
              SizedBox(width: 36, child: Center(child: Text('${_c.maxParticipants}', style: AT.headline))),
              CircleIconButton(icon: CupertinoIcons.plus, size: 32, iconSize: 14, onTap: _c.maxParticipants < 50 ? () => setState(() => _c.maxParticipants++) : null),
            ]),
          ),
          AppleSwitchRow(
            title: 'Public room',
            subtitle: _c.isPublic ? 'Listed so anyone can find it' : 'Only people with the code or a link',
            value: _c.isPublic,
            onChanged: (v) => setState(() {
              _c.isPublic = v;
              if (v) {
                _usePassword = false;
                _pw.clear();
                _c.password = null;
              }
            }),
          ),
          if (!_c.isPublic)
            AppleSwitchRow(title: 'Password', subtitle: 'Ask for a password to join', value: _usePassword, onChanged: (v) => setState(() {
              _usePassword = v;
              if (!v) _pw.clear();
            })),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: (!_c.isPublic && _usePassword)
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: CupertinoTextField(
                      controller: _pw,
                      obscureText: true,
                      placeholder: 'At least 4 characters',
                      placeholderStyle: AT.callout.copyWith(color: AT.label3),
                      style: AT.callout,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(AT.rPill)),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ]),

        GroupedSection(
          title: 'Joining',
          footer: switch (_c.inviteMode) {
            InviteMode.open => 'Anyone with the code can join straight away.',
            InviteMode.approval => 'People wait in a lobby until an authorised member lets them in.',
            InviteMode.inviteOnly => 'Only people with an invitation link you create can join.',
          },
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: PillTabs(
                labels: InviteMode.values.map((e) => e.label).toList(),
                index: InviteMode.values.indexOf(_c.inviteMode),
                onChanged: (i) => setState(() => _c.inviteMode = InviteMode.values[i]),
              ),
            ),
          ],
        ),

        GroupedSection(title: 'Duration', footer: 'The server ends the room on time, even if your phone is off.', children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < DurationPreset.all.length; i++)
                _Chip(
                  label: DurationPreset.all[i].custom && _durIdx == i ? '${_customHours.round()} h max' : DurationPreset.all[i].label,
                  selected: _durIdx == i,
                  onTap: () => setState(() => _durIdx = i),
                ),
            ]),
          ),
          if (DurationPreset.all[_durIdx].custom)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: CupertinoSlider(
                value: _customHours,
                min: 4,
                max: 12,
                divisions: 8,
                activeColor: AT.accent,
                onChanged: (v) {
                  if (v.round() != _customHours.round()) HapticFeedback.selectionClick();
                  setState(() => _customHours = v);
                },
              ),
            ),
        ]),

        GroupedSection(
          title: 'Roles',
          footer: 'Only enabled roles can be given to people in this room. This cannot change later.',
          children: [
            const AppleRow(title: 'Host', subtitle: 'Always on', trailing: Icon(CupertinoIcons.lock_fill, size: 16, color: AT.label3)),
            for (final r in [RoomRole.coHost, RoomRole.dj, RoomRole.member, RoomRole.listener])
              AppleSwitchRow(title: r.label, value: _c.enabledRoles.contains(r), onChanged: (v) => _toggleRole(r, v)),
          ],
        ),

        PermissionEditor(config: _c, onChanged: () => setState(() {})),

        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: PillButton(label: widget.fullPage ? 'Create Room' : 'Review', expand: true, onTap: _goReview),
        ),
      ],
    );
  }

  // ───────────────────────── Review ─────────────────────────

  Widget _buildReview() {
    final dur = DurationPreset.all[_durIdx].custom ? 'Up to ${_customHours.round()} hours' : DurationPreset.all[_durIdx].label;
    return ListView(
      key: const ValueKey('review'),
      controller: widget.scroll,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
      children: [
        GroupedSection(title: 'Room', children: [
          AppleRow(title: 'Name', trailing: Text(_c.name.trim(), style: AT.subhead)),
          AppleRow(title: 'Mode', trailing: Text(_c.mode == 'collab' ? 'Jam session' : 'DJ session', style: AT.subhead)),
          AppleRow(title: 'Visibility', trailing: Text(_c.isPublic ? 'Public' : 'Private', style: AT.subhead)),
          AppleRow(title: 'Capacity', trailing: Text('${_c.maxParticipants}', style: AT.subhead)),
          AppleRow(title: 'Joining', trailing: Text(_c.inviteMode.label + ((_c.password ?? '').isNotEmpty ? ' + password' : ''), style: AT.subhead)),
          AppleRow(title: 'Duration', trailing: Text(dur, style: AT.subhead)),
        ]),
        GroupedSection(title: 'Roles enabled', children: [
          AppleRow(title: RoomRole.values.reversed.where((r) => _c.enabledRoles.contains(r)).map((r) => r.label).join(' · ')),
        ]),
        GroupedSection(title: 'Who can…', children: [
          for (final p in RoomPermission.values) AppleRow(leading: IconTile(p.icon, size: 28), title: p.label, trailing: Text(_thresholdLabel(_c.permissions[p]!), style: AT.subhead)),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: PillButton(label: 'Create Room', icon: CupertinoIcons.sparkles, expand: true, onTap: () => Navigator.of(context).pop(_c)),
        ),
      ],
    );
  }
}

/// A pure paint-only edge fade. No blur or coloured navigation panel.
class _RoomEdgeFade extends StatelessWidget {
  const _RoomEdgeFade({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: top ? Alignment.topCenter : Alignment.bottomCenter,
        end: top ? Alignment.bottomCenter : Alignment.topCenter,
        colors: const [Color(0xDB000000), Color(0x61000000), Color(0x17000000), Colors.transparent],
        stops: const [0, .34, .75, 1],
      ),
    ),
  );
}

String _thresholdLabel(RoomRole r) => switch (r) {
      RoomRole.host => 'Host only',
      RoomRole.listener => 'Everyone',
      _ => '${r.label} & up',
    };

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SpringPressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: ShapeDecoration(color: selected ? AT.accent : AT.fillStrong, shape: const StadiumBorder()),
          child: Text(label, style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      );
}

/// Permission thresholds. Used by creation sheet and by host's live "Room settings".
/// When [readOnly], rows show current values without pickers.
class PermissionEditor extends StatelessWidget {
  const PermissionEditor({super.key, required this.config, required this.onChanged, this.readOnly = false});
  final RoomConfig config;
  final VoidCallback onChanged;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      GroupedSection(
        title: 'Permissions',
        footer: 'Each permission is granted to the chosen role and everyone above it.',
        children: [
          for (final p in RoomPermission.values)
            AppleRow(
              leading: IconTile(p.icon, size: 28),
              title: p.label,
              subtitle: p.subtitle,
              trailing: Text(_thresholdLabel(config.permissions[p]!), style: AT.subhead),
              chevron: !readOnly,
              onTap: readOnly
                  ? null
                  : () async {
                      RoomRole? r;
                      await ZenDropdown.show<void>(
                        context: context,
                        title: p.label,
                        subtitle: p.subtitle,
                        items: [
                          for (final o in config.thresholdOptions(p))
                            ZenDropdownItem(
                              title: _thresholdLabel(o),
                              icon: CupertinoIcons.shield,
                              isSelected: o == config.permissions[p],
                              onTap: () => r = o,
                            ),
                        ],
                      );
                      if (r != null) {
                        config.permissions[p] = r!;
                        onChanged();
                      }
                    },
            ),
        ],
      ),
    ]);
  }
}
