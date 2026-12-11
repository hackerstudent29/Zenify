import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../design_system/apple/apple_kit.dart';
import '../../../design_system/apple/apple_tokens.dart';
import '../../../design_system/widgets/zen_dropdown.dart';
import '../../../models/room_models.dart';
import '../../../models/room_phase2_models.dart';
import '../../../services/together_service.dart';

Future<void> showDjSettingsSheet(BuildContext context) => AppleSheet.show<void>(context, initial: 0.85, builder: (ctx, sc) => _Body(scroll: sc));

class _Body extends StatefulWidget {
  const _Body({required this.scroll});
  final ScrollController scroll;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  late final DjSettings _s = DjSettings.fromJson(context.read<TogetherService>().djSettings.toJson());
  final _announce = TextEditingController();
  bool _saving = false;
  bool _announcing = false;
  Map<String, dynamic>? _aux;
  Map<String, dynamic>? _battle;
  bool _djLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDjState());
  }

  Future<void> _loadDjState() async {
    final t = context.read<TogetherService>();
    if (!t.inRoom) return;
    final res = await t.apiCall('GET', '/v2/rooms/${t.roomCode}/dj-state');
    if (!mounted || res == null) return;
    setState(() {
      _aux = res['aux'] is Map ? Map<String, dynamic>.from(res['aux'] as Map) : null;
      _battle = res['battle'] is Map ? Map<String, dynamic>.from(res['battle'] as Map) : null;
    });
  }

  Future<void> _passAux(TogetherService t) async {
    final candidates = t.members.where((m) => m.userId != t.myUserId).toList();
    if (candidates.isEmpty) {
      appleToast(context, 'No other participants in the room');
      return;
    }
    String? targetId;
    await ZenDropdown.show<void>(
      context: context,
      title: 'Pass the AUX to',
      items: [
        for (final m in candidates)
          ZenDropdownItem(
            title: m.username,
            icon: CupertinoIcons.person,
            onTap: () => targetId = m.userId,
          ),
      ],
    );
    if (targetId == null || !mounted) return;
    String? scope;
    await ZenDropdown.show<void>(
      context: context,
      title: 'AUX duration',
      items: [
        ZenDropdownItem(title: '1 song', icon: CupertinoIcons.music_note, onTap: () => scope = '1_song'),
        ZenDropdownItem(title: '3 songs', icon: CupertinoIcons.music_note_list, onTap: () => scope = '3_songs'),
        ZenDropdownItem(title: '10 minutes', icon: CupertinoIcons.clock, onTap: () => scope = '10m'),
        ZenDropdownItem(title: 'Until revoked', icon: CupertinoIcons.infinite, onTap: () => scope = 'manual'),
      ],
    );
    if (scope == null || !mounted) return;
    setState(() => _djLoading = true);
    final res = await t.apiCall('POST', '/v2/rooms/${t.roomCode}/aux', {
      'targetUserId': targetId,
      'scope': scope,
    });
    if (!mounted) return;
    setState(() {
      _djLoading = false;
      if (res != null) {
        _aux = res['aux'] is Map ? Map<String, dynamic>.from(res['aux'] as Map) : null;
      }
    });
    if (res == null) appleToast(context, 'Could not pass AUX');
  }

  Future<void> _endAux(TogetherService t) async {
    setState(() => _djLoading = true);
    await t.apiCall('POST', '/v2/rooms/${t.roomCode}/aux/end');
    if (!mounted) return;
    setState(() {
      _djLoading = false;
      _aux = null;
    });
  }

  Future<void> _startBattle(TogetherService t) async {
    final candidates = t.members.where((m) => m.userId != t.myUserId).toList();
    if (candidates.isEmpty) {
      appleToast(context, 'Need another participant for DJ Battle');
      return;
    }
    String? opponentId;
    await ZenDropdown.show<void>(
      context: context,
      title: 'Challenge DJ',
      items: [
        for (final m in candidates)
          ZenDropdownItem(
            title: m.username,
            icon: CupertinoIcons.flame,
            onTap: () => opponentId = m.userId,
          ),
      ],
    );
    if (opponentId == null || !mounted) return;
    int? rounds;
    await ZenDropdown.show<void>(
      context: context,
      title: 'Battle rounds',
      items: [
        for (final r in [1, 3, 5])
          ZenDropdownItem(
            title: '$r ${r == 1 ? 'round' : 'rounds'}',
            icon: CupertinoIcons.flame_fill,
            onTap: () => rounds = r,
          ),
      ],
    );
    if (rounds == null || !mounted) return;
    setState(() => _djLoading = true);
    final res = await t.apiCall('POST', '/v2/rooms/${t.roomCode}/battles', {
      'opponentUserId': opponentId,
      'rounds': rounds,
    });
    if (!mounted) return;
    setState(() {
      _djLoading = false;
      if (res != null) {
        _battle = res['battle'] is Map ? Map<String, dynamic>.from(res['battle'] as Map) : null;
      }
    });
    if (res == null) appleToast(context, 'Could not start DJ Battle');
  }

  Future<void> _cancelBattle(TogetherService t) async {
    setState(() => _djLoading = true);
    await t.apiCall('POST', '/v2/rooms/${t.roomCode}/battles/cancel');
    if (!mounted) return;
    setState(() {
      _djLoading = false;
      _battle = null;
    });
  }

  @override
  void dispose() {
    _announce.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await context.read<TogetherService>().updateDjSettings(_s);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.pop(context);
    } else {
      appleToast(context, 'Could not save settings.');
    }
  }

  Future<void> _sendAnnouncement() async {
    final text = _announce.text.trim();
    if (text.isEmpty || _announcing) return;
    setState(() => _announcing = true);
    final ok = await context.read<TogetherService>().announce(text);
    if (!mounted) return;
    setState(() => _announcing = false);
    if (ok) {
      _announce.clear();
      appleToast(context, 'Announcement sent', icon: CupertinoIcons.speaker_2_fill);
    } else {
      appleToast(context, 'Could not send announcement.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();
    final canEdit = t.isHost;
    final xfade = t.crossfadeSupported;
    return Column(children: [
      SheetHeader(title: 'DJ Controls', onClose: () => Navigator.pop(context)),
      Expanded(
        child: ListView(controller: widget.scroll, padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24), children: [
          if (canEdit || t.can(RoomPermission.playback))
            GroupedSection(
              title: 'Live DJ session',
              children: [
                if (_aux != null)
                  AppleRow(
                    leading: const IconTile(CupertinoIcons.mic_circle_fill, size: 28, color: AT.green),
                    title: 'AUX held by ${_aux!['holderName'] ?? 'Member'}',
                    subtitle: 'Temporary playback · returns to ${_aux!['ownerName'] ?? 'DJ'}',
                    trailing: PillButton(
                      label: 'End AUX',
                      compact: true,
                      onTap: _djLoading ? null : () => _endAux(t),
                    ),
                  )
                else
                  AppleRow(
                    leading: const IconTile(CupertinoIcons.arrow_right_arrow_left_circle, size: 28, color: AT.accent),
                    title: 'Pass the AUX',
                    subtitle: 'Grant temporary playback control',
                    chevron: true,
                    onTap: (_djLoading || _battle != null) ? null : () => _passAux(t),
                  ),
                if (_battle != null)
                  AppleRow(
                    leading: const IconTile(CupertinoIcons.flame_fill, size: 28, color: AT.amber),
                    title: 'DJ Battle · Round ${_battle!['currentRound']}/${_battle!['rounds']}',
                    subtitle: '${_battle!['djAName']} vs ${_battle!['djBName']}',
                    trailing: canEdit
                        ? PillButton(
                            label: 'End',
                            compact: true,
                            onTap: _djLoading ? null : () => _cancelBattle(t),
                          )
                        : null,
                  )
                else
                  AppleRow(
                    leading: const IconTile(CupertinoIcons.flame, size: 28, color: AT.amber),
                    title: 'DJ Battle',
                    subtitle: 'Head-to-head 1, 3, or 5 round battle',
                    chevron: true,
                    onTap: (_djLoading || _aux != null) ? null : () => _startBattle(t),
                  ),
              ],
            ),
          GroupedSection(
            title: 'Song requests',
            footer: switch (_s.requestMode) {
              RequestMode.anyone => 'Anyone allowed to add songs adds them straight to the queue.',
              RequestMode.approval => 'Songs wait in Requests until an authorised member approves.',
              RequestMode.auto => 'Requests are added automatically and logged.',
              RequestMode.limited => 'Each member can have ${_s.requestLimit} songs queued at a time.',
            },
            children: [
              AppleRow(
                title: 'Mode',
                trailing: Text(_s.requestMode.label, style: AT.subhead),
                chevron: canEdit,
                onTap: !canEdit
                    ? null
                    : () async {
                        RequestMode? r;
                        await ZenDropdown.show<void>(
                          context: context,
                          title: 'Song requests',
                          items: [
                            for (final m in RequestMode.values)
                              ZenDropdownItem(
                                title: m.label,
                                icon: CupertinoIcons.music_note_list,
                                isSelected: m == _s.requestMode,
                                onTap: () => r = m,
                              ),
                          ],
                        );
                        if (r != null) setState(() => _s.requestMode = r!);
                      },
              ),
              if (_s.requestMode == RequestMode.limited)
                AppleRow(
                  title: 'Per member',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    CircleIconButton(icon: CupertinoIcons.minus, size: 30, iconSize: 13, onTap: canEdit && _s.requestLimit > 1 ? () => setState(() => _s.requestLimit--) : null),
                    SizedBox(width: 32, child: Center(child: Text('${_s.requestLimit}', style: AT.headline))),
                    CircleIconButton(icon: CupertinoIcons.plus, size: 30, iconSize: 13, onTap: canEdit && _s.requestLimit < 20 ? () => setState(() => _s.requestLimit++) : null),
                  ]),
                ),
              AppleSwitchRow(title: 'Lock queue', subtitle: 'Only staff can change it', value: _s.queueLocked, onChanged: canEdit ? (v) => setState(() => _s.queueLocked = v) : null),
            ],
          ),
          GroupedSection(
            title: 'Transitions',
            footer: xfade ? null : 'Crossfade needs overlapping audio sources. Your player build does not report support, so it is off. Gapless and preloading still apply.',
            children: [
              AppleSwitchRow(title: 'Gapless playback', value: _s.gapless, onChanged: canEdit ? (v) => setState(() => _s.gapless = v) : null),
              AppleSwitchRow(title: 'Preload next song', value: _s.preloadNext, onChanged: canEdit ? (v) => setState(() => _s.preloadNext = v) : null),
              AppleSwitchRow(title: 'Crossfade', value: _s.crossfade && xfade, onChanged: canEdit && xfade ? (v) => setState(() => _s.crossfade = v) : null),
              if (_s.crossfade && xfade)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(children: [
                    Text('${_s.transitionSeconds}s', style: AT.headline),
                    Expanded(child: CupertinoSlider(value: _s.transitionSeconds.toDouble(), min: 1, max: 12, divisions: 11, activeColor: AT.accent, onChanged: canEdit ? (v) => setState(() => _s.transitionSeconds = v.round()) : null)),
                  ]),
                ),
            ],
          ),
          if (canEdit)
            GroupedSection(title: 'Announcement', children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(child: CupertinoTextField(controller: _announce, placeholder: 'Message to everyone', maxLength: 160, style: AT.callout, placeholderStyle: AT.callout.copyWith(color: AT.label3), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(AT.rPill)))),
                  const SizedBox(width: 8),
                  CircleIconButton(icon: CupertinoIcons.speaker_2_fill, filled: true, size: 38, onTap: _announcing ? null : _sendAnnouncement),
                ]),
              ),
            ]),
          if (canEdit)
            GroupedSection(title: 'Hand over DJ control', footer: 'They become host. You become co-host. Playback continues without a gap.', children: [
              for (final m in t.members.where((m) => m.userId != t.myUserId))
                AppleRow(
                  leading: Avatar(name: m.username, size: 34),
                  title: m.username,
                  subtitle: RoomRole.parse(m.role).label,
                  chevron: true,
                  onTap: () async {
                    final yes = await showCupertinoDialog<bool>(
                      context: context,
                      useRootNavigator: true,
                      builder: (ctx) => CupertinoAlertDialog(
                        title: Text('Hand over to ${m.username}?'),
                        actions: [
                          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Hand over')),
                        ],
                      ),
                    );
                    if (yes != true || !context.mounted) return;
                    final ok = await t.transferOwnership(m.userId);
                    if (!context.mounted) return;
                    if (ok) {
                      Navigator.pop(context);
                    } else {
                      appleToast(context, 'Could not hand over.');
                    }
                  },
                ),
            ]),
          if (canEdit) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 0), child: PillButton(label: 'Save', expand: true, loading: _saving, onTap: _save)),
          if (!canEdit) const Padding(padding: EdgeInsets.symmetric(horizontal: 32), child: Text('Only the host can change DJ controls.', style: AT.caption)),
        ]),
      ),
    ]);
  }
}
