import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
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
  Widget build(BuildContext context) => Scaffold(backgroundColor: AT.bg,
    body: SafeArea(child: _ConfigBody(scroll: _scroll, mode: widget.mode, hostName: widget.hostName, fullPage: true)));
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

  @override
  void dispose() {
    _name.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 85);
      if (f != null && mounted) setState(() => _c.coverPath = f.path);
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
    _c.password = _usePassword ? _pw.text : null;
    final preset = DurationPreset.all[_durIdx];
    _c.durationMinutes = preset.custom ? (_customHours * 60).round() : preset.minutes;
    _c.normalize();
    final err = _c.validate();
    if (err != null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = err);
      return;
    }
    if (widget.fullPage) { Navigator.of(context).pop(_c); return; }
    setState(() {
      _error = null;
      _review = true;
    });
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
  }

  Future<void> _openPresets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('zen_room_presets_v1');
    final list = raw == null
        ? <Map<String, dynamic>>[]
        : (jsonDecode(raw) as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (!mounted) return;
    await AppleSheet.show<void>(
      context,
      initial: .55,
      builder: (ctx, sc) => ListView(
        controller: sc,
        children: [
          SheetHeader(title: 'Room Presets', subtitle: 'Configuration only', onClose: () => Navigator.pop(ctx)),
          GroupedSection(
            children: [
              AppleRow(
                leading: const IconTile(CupertinoIcons.bookmark_fill, color: AT.accent),
                title: 'Save current as preset',
                onTap: () async {
                  final next = {
                    'name': _c.mode == 'collab' ? 'Jam (${_c.maxParticipants})' : 'DJ (${_c.maxParticipants})',
                    'mode': _c.mode,
                    'isPublic': _c.isPublic,
                    'maxParticipants': _c.maxParticipants,
                    'durIdx': _durIdx,
                    'inviteMode': _c.inviteMode.name,
                  };
                  list.insert(0, next);
                  await prefs.setString('zen_room_presets_v1', jsonEncode(list.take(8).toList()));
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) appleToast(context, 'Preset saved');
                },
              ),
            ],
          ),
          if (list.isNotEmpty)
            GroupedSection(
              title: 'Saved presets',
              children: [
                for (final p in list)
                  AppleRow(
                    title: p['name']?.toString() ?? 'Preset',
                    subtitle: '${p['mode'] == 'collab' ? 'Jam' : 'DJ'} · ${p['isPublic'] == true ? 'Public' : 'Private'}',
                    chevron: true,
                    onTap: () {
                      setState(() {
                        _c.mode = p['mode']?.toString() ?? 'dj';
                        _c.isPublic = p['isPublic'] == true;
                        _c.maxParticipants = (p['maxParticipants'] as num?)?.toInt() ?? 12;
                        _durIdx = (p['durIdx'] as num?)?.toInt().clamp(0, DurationPreset.all.length - 1) ?? 1;
                        _c.inviteMode = InviteMode.values.firstWhere(
                          (m) => m.name == p['inviteMode'],
                          orElse: () => InviteMode.open,
                        );
                        _c.permissions = RoomConfig.defaultPermissions(_c.mode);
                        _c.normalize();
                      });
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      if (widget.fullPage) Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleIconButton(icon: CupertinoIcons.chevron_left, onTap: () => Navigator.pop(context)),
          const Spacer(),
          TextButton(onPressed: _openPresets, child: const Text('Presets', style: TextStyle(color: AT.accent, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 12), const Text('Create Room', style: AT.largeTitle), const SizedBox(height: 4), const Text('Your room. Your music.', style: AT.subhead),
      ])) else SheetHeader(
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

        if (widget.fullPage) GroupedSection(title: 'Room mode', children: [
          for (final option in ['collab', 'dj']) AppleRow(
            title: option == 'collab' ? 'Jam' : 'DJ',
            subtitle: option == 'collab' ? 'Everyone can contribute' : 'Music controlled by DJs',
            leading: Icon(option == 'collab' ? CupertinoIcons.person_2 : CupertinoIcons.music_note, color: AT.accent),
            trailing: Icon(_c.mode == option ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: _c.mode == option ? AT.accent : AT.label3),
            onTap: () => setState(() { if (_c.mode != option) { _c.mode = option; _c.permissions = RoomConfig.defaultPermissions(option); _c.normalize(); } }),
          ),
        ]),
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
            onChanged: (v) => setState(() => _c.isPublic = v),
          ),
          AppleSwitchRow(title: 'Password', subtitle: 'Ask for a password to join', value: _usePassword, onChanged: (v) => setState(() => _usePassword = v)),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _usePassword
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
