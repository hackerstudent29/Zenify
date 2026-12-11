import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/room_models.dart';
import '../../models/track.dart';
import '../../services/auth_state.dart';
import '../../services/dock_visibility.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../search/search_data_service.dart';
import '../search/search_models.dart';
import '../../services/together_service.dart';
import '../../services/user_preferences_service.dart';
import '../../services/room_deep_links.dart';
import 'insights/room_insights_screen.dart';
import 'achievements/achievements_screen.dart';
import 'recommendations/recommendations_sheet.dart';
import 'dj/dj_settings_sheet.dart';
import 'lyrics/lyrics.dart';
import 'lyrics/lyrics_view.dart';
import 'recap/room_recap_screen.dart';
import 'theme/room_theme_ui.dart';
import 'room_config_sheet.dart';
import 'invite/invitation_sheet.dart';
import 'requests/requests_sheet.dart';
import 'v2_destinations.dart';
import 'v2_scanner.dart';
import 'v2_voice.dart';
import 'room_sheets.dart';
import 'widgets/floating_reactions.dart';

class RoomTogetherScreen extends StatefulWidget {
  const RoomTogetherScreen({super.key});
  @override
  State<RoomTogetherScreen> createState() => _RoomTogetherScreenState();
}

class _RoomTogetherScreenState extends State<RoomTogetherScreen> with HideDocksMixin, SingleTickerProviderStateMixin {
  @override
  bool get hideMiniPlayerWhileActive => true;

  // Lobby
  final String _mode = 'dj';
  final _joinCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final bool _nameEdited = false;
  bool _busy = false;

  // Live
  int _tab = 0; // 0 Queue · 1 Lyrics · 2 Chat
  final _chatCtrl = TextEditingController();
  final _scroll = ScrollController();
  final _fx = GlobalKey<FloatingReactionsState>();

  TogetherService? _together;
  Map<String, int> _lastReactions = {};
  int _lastChat = 0;
  String _queueSig = '';
  final _voice=TogetherVoice();
  Timer? _votePoll;
  bool _voteLoading=false;
  String _voteRoom='';
  Map<String,Map<String,dynamic>> _votes={};
  Map<String,dynamic>? _auxBanner;
  Map<String,dynamic>? _battleBanner;
  Future<void> _loadVotes()async{
    final t=_together;if(t==null||!t.inRoom||_voteLoading)return;
    final code=t.roomCode;_voteLoading=true;
    final results = await Future.wait([
      t.apiCall('GET','/v2/rooms/$code/votes'),
      t.apiCall('GET','/v2/rooms/$code/dj-state'),
    ]);
    final data = results[0];
    final dj = results[1];
    _voteLoading=false;
    if(!mounted||t.roomCode!=code)return;
    setState((){
      if (data != null) {
        _votes={for(final v in (data['votes'] as List? ?? []).whereType<Map>())v['itemId'].toString():Map<String,dynamic>.from(v)};
      }
      if (dj != null) {
        _auxBanner = dj['aux'] is Map ? Map<String, dynamic>.from(dj['aux'] as Map) : null;
        _battleBanner = dj['battle'] is Map ? Map<String, dynamic>.from(dj['battle'] as Map) : null;
      }
    });
  }
  Future<void> _vote(String id)async{
    final t=_together;if(t==null||!t.inRoom||_voteLoading)return;
    final code=t.roomCode;_voteLoading=true;
    final data=await t.apiCall('POST','/v2/rooms/$code/votes/${Uri.encodeComponent(id)}',{'voted':_votes[id]?['voted']!=true});_voteLoading=false;
    if(!mounted||t.roomCode!=code)return;
    if(data==null){appleToast(context,'Vote could not be saved');return;}
    setState(()=>_votes={for(final v in (data['votes'] as List? ?? []).whereType<Map>())v['itemId'].toString():Map<String,dynamic>.from(v)});
  }

  List<String>? _pendingOrder; // optimistic reorder until server echo

  // Phase 2
  LyricsSession? _lyrics;
  PlayerState? _player;
  String _lyricsKey = '';
  String? _lastCode;
  String? _replyToId;
  String? _replyToPreview;
  final _deepLinks = RoomDeepLinks.instance;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_together == null) {
      _together = context.read<TogetherService>()..addListener(_onTogether);
      _lastReactions = Map.of(_together!.reactions);
      _lastChat = _together!.chat.length;
      _queueSig = _sig(_together!);
      _votePoll=Timer.periodic(const Duration(seconds:4),(_)=>_loadVotes());
      WidgetsBinding.instance.addPostFrameCallback((_)=>_loadVotes());
      _player = context.read<PlayerState>();
      _lyrics = LyricsSession(
        repo: LyricsRepository(({required String title, required String artist, required int durationSec}) => _together!.fetchLyrics(title: title, artist: artist, durationSec: durationSec)),
        vsync: this,
        position: () => _player!.livePosition.inMilliseconds,
      );
      _deepLinks.addListener(_onDeepLink);
      UserPreferencesService.instance.prefsNotifier.addListener(_syncUsername);
      _syncUsername();
      UserPreferencesService.instance.ensureLoaded().then((_) => _syncUsername());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncUsername();
        _syncLyrics(_together!);
        if (_together!.inRoom && !_voice.connected && !_voice.busy) {
          unawaited(_voice.connect(
            _together!,
            player: _player,
            selfUserId: _together!.myUserId,
          ));
        }
        _onDeepLink();
      });
    }
  }

  String _resolveAccountUsername() {
    if (!mounted) return 'Listener';
    final authUser = context.read<AuthState>().user;
    final resolved = UserPreferencesService.resolveDisplayName(
      accountName: authUser?.name,
      displayName: authUser?.displayName,
      username: authUser?.username,
    );
    if (resolved != 'Listener') return resolved;
    final rawUsername = authUser?.username.trim() ?? '';
    if (rawUsername.isNotEmpty && rawUsername != 'guest') return rawUsername;
    return 'Listener';
  }

  void _syncUsername() {
    if (!mounted || _nameEdited) return;
    final target = _resolveAccountUsername();
    if (_nameCtrl.text != target) {
      _nameCtrl.text = target;
    }
  }

  void _syncLyrics(TogetherService t) {
    final cur = t.currentTrack;
    if (!t.inRoom || cur == null) return;
    final k = LyricsRepository.key(cur.title, cur.artist);
    if (k == _lyricsKey) return;
    _lyricsKey = k;
    final next = t.queue.isEmpty ? null : t.queue.first.track;
    _lyrics?.setTrack(title: cur.title, artist: cur.artist, durationSec: cur.durationSeconds, nextTitle: next?.title, nextArtist: next?.artist, nextDurationSec: next?.durationSeconds);
  }

  void _onDeepLink() {
    final t = _together;
    if (t == null || t.inRoom || !mounted) return;
    final link = _deepLinks.consume();
    if (link == null) return;
    _joinCtrl.text = link.code;
    _join(t, inviteToken: link.token);
  }

  @override
  void dispose() {
    _votePoll?.cancel();
    _voice.dispose();
    _together?.removeListener(_onTogether);
    _deepLinks.removeListener(_onDeepLink);
    UserPreferencesService.instance.prefsNotifier.removeListener(_syncUsername);
    _lyrics?.dispose();
    _joinCtrl.dispose();
    _nameCtrl.dispose();
    _chatCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _sig(TogetherService t) => t.queue.map((e) => e.id).join(',');

  // Side effects live here, never in build().
  void _onTogether() {
    final t = _together!;
    if (t.inRoom) _lastCode = t.roomCode;
    if(_voice.code.isNotEmpty&&(!t.inRoom||t.roomCode!=_voice.code))unawaited(_voice.disconnect());
    if(_voteRoom!=t.roomCode){_voteRoom=t.roomCode;_votes={};_loadVotes();}
    _syncLyrics(t);
    if (!t.inRoom) {
      _lyricsKey = '';
      // Recap: server says it is ready after a room ends.
      if (t.recapReady && _lastCode != null && mounted) {
        final code = _lastCode!;
        _lastCode = null;
        t.recapReady = false;
        t.clearPhase2State();
        Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => RoomRecapScreen(roomRef: code)));
      }
    }
    // Peer reactions → floating burst
    for (final e in t.reactions.entries) {
      final prev = _lastReactions[e.key] ?? 0;
      if (!t.quietReactions && e.value > prev) _fx.currentState?.burst(e.key, count: math.min(3, e.value - prev));
    }
    _lastReactions = Map.of(t.reactions);

    // Server echo clears optimistic order
    final sig = _sig(t);
    if (sig != _queueSig) {
      _queueSig = sig;
      if (_pendingOrder != null && mounted) setState(() => _pendingOrder = null);
    }

    if (t.inRoom) {
      if (_voice.code != t.roomCode && !_voice.busy) {
        unawaited(_voice.connect(t, player: _player, selfUserId: t.myUserId));
      }
    } else if (_voice.room != null || _voice.code.isNotEmpty) {
      unawaited(_voice.disconnect());
    }

    // Chat: stick to bottom only if user is already near it
    if (t.chat.length > _lastChat) {
      _lastChat = t.chat.length;
      if (_tab == 2) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_scroll.hasClients) return;
          final nearBottom = _scroll.position.maxScrollExtent - _scroll.offset < 260;
          if (nearBottom) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
        });
      }
    }
  }

  // ───────────────────────── Actions ─────────────────────────

  String? get _guestName {
    final n = _nameCtrl.text.trim();
    if (n.isNotEmpty) return n;
    final resolved = _resolveAccountUsername();
    return resolved.isNotEmpty ? resolved : null;
  }

  Future<void> _create(TogetherService t) async {
    final hostName = _nameCtrl.text.trim().isEmpty ? _resolveAccountUsername() : _nameCtrl.text.trim();
    final cfg = await showRoomConfigPage(context, mode: _mode, hostName: hostName);
    if (cfg == null || !mounted || t.inRoom || _busy) return;
    setState(() => _busy = true);
    final ok = await t.createRoom(mode: cfg.mode, guestName: _guestName, config: cfg);
    if (ok && cfg.coverPath != null) {
      // Best-effort; room already exists. Failure is surfaced, not silent.
      final up = await t.uploadRoomCover(t.roomCode, cfg.coverPath!);
      if (!up && mounted) appleToast(context, 'Room created, but the cover could not upload.');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      HapticFeedback.heavyImpact();
      appleToast(context, _errorText(t.lastRoomError, 'Could not create the room.'), icon: CupertinoIcons.exclamationmark_circle);
    }
  }

  Future<void> _join(TogetherService t, {String? password, String? inviteToken}) async {
    final code = _joinCtrl.text.trim();
    if (!RegExp(r'^[0-9A-HJKMNP-TV-Z]{6}$').hasMatch(code)) {
      HapticFeedback.heavyImpact();
      appleToast(context, 'Room codes have 6 characters.');
      return;
    }
    setState(() => _busy = true);
    final ok = await t.joinRoom(code, guestName: _guestName, password: password, inviteToken: inviteToken);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) return;
    HapticFeedback.heavyImpact();
    final err = t.lastRoomError;
    if (err == 'PASSWORD_REQUIRED' || err == 'PASSWORD_INVALID') {
      final pw = await _askPassword(wrong: err == 'PASSWORD_INVALID');
      if (pw != null && mounted) await _join(t, password: pw, inviteToken: inviteToken);
    } else if (err == 'INVITE_INVALID') {
      appleToast(context, 'This invitation expired or was revoked.', icon: CupertinoIcons.link);
    } else if (err == 'WAITING_APPROVAL') {
      appleToast(context, 'Waiting for the host to let you in…', icon: CupertinoIcons.hourglass);
    } else {
      appleToast(context, _errorText(err, 'Could not join "$code".'), icon: CupertinoIcons.exclamationmark_circle);
    }
  }

  String _errorText(String? code, String fallback) => switch (code) {
        'ROOM_FULL' => 'This room is full.',
        'BLOCKED' => 'You cannot join this room.',
        'ROOM_NOT_FOUND' => 'No room with that code.',
        'ROOM_ENDED' => 'That room has ended.',
        'RATE_LIMITED' => 'Too many attempts. Wait a moment.',
        'NETWORK' => 'No connection. Check your network.',
        _ => fallback,
      };

  Future<String?> _askPassword({bool wrong = false}) {
    final c = TextEditingController();
    return showCupertinoDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Room password'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(children: [
            if (wrong) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Wrong password. Try again.', style: TextStyle(color: CupertinoColors.systemRed, fontSize: 13))),
            CupertinoTextField(controller: c, obscureText: true, autofocus: true, placeholder: 'Password'),
          ]),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Join')),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  Future<void> _send(TogetherService t) async {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty || t.syncHealth == SyncHealth.disconnected) return;
    HapticFeedback.selectionClick();
    final reply = _replyToId;
    _chatCtrl.clear();
    setState(() {
      _replyToId = null;
      _replyToPreview = null;
    });
    if (reply != null) {
      final ok = await t.sendChatReply(text, reply);
      if (!ok && mounted) {
        _chatCtrl.text = text;
        appleToast(context, 'Message not sent.');
      }
    } else {
      t.sendChat(text);
    }
  }

  String? _chatId(TogetherChatMessage m) => m.id.isEmpty ? null : m.id;

  Future<void> _chatActions(TogetherService t, TogetherChatMessage m) async {
    final id = _chatId(m);
    final mine = m.userId == t.myUserId;
    final canMod = t.can(RoomPermission.moderateChat);
    String? choice;
    await ZenDropdown.show<void>(
      context: context,
      title: m.username,
      subtitle: m.text,
      items: [
        if (id != null)
          ZenDropdownItem(
            title: 'Reply',
            icon: CupertinoIcons.reply,
            onTap: () => choice = 'reply',
          ),
        ZenDropdownItem(
          title: 'Copy',
          icon: CupertinoIcons.doc_on_doc,
          onTap: () => choice = 'copy',
        ),
        if (id != null && mine)
          ZenDropdownItem(
            title: 'Edit',
            icon: CupertinoIcons.pencil,
            onTap: () => choice = 'edit',
          ),
        if (id != null && (mine || canMod))
          ZenDropdownItem(
            title: 'Delete',
            icon: CupertinoIcons.trash,
            isDestructive: true,
            onTap: () => choice = 'delete',
          ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'reply':
        setState(() {
          _replyToId = id;
          _replyToPreview = '${m.username}: ${m.text}';
        });
      case 'copy':
        Clipboard.setData(ClipboardData(text: m.text));
        appleToast(context, 'Copied');
      case 'edit':
        final c = TextEditingController(text: m.text);
        final txt = await showCupertinoDialog<String>(
          context: context,
          useRootNavigator: true,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Text('Edit message'),
            content: Padding(padding: const EdgeInsets.only(top: 12), child: CupertinoTextField(controller: c, maxLength: 500, autofocus: true)),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
            ],
          ),
        );
        c.dispose();
        if (txt != null && txt.isNotEmpty && txt != m.text && id != null) {
          final ok = await t.editChat(id, txt);
          if (!ok && mounted) appleToast(context, 'Could not edit.');
        }
      case 'delete':
        if (id != null) {
          final ok = await t.deleteChat(id);
          if (!ok && mounted) appleToast(context, 'Could not delete.');
        }
    }
  }

  void _openAdd(TogetherService t) {
    if (!t.inRoom || t.syncHealth == SyncHealth.disconnected || !t.can(RoomPermission.queueEdit)) return;
    final mine = t.queue.where((i) => i.addedByUserId == t.myUserId).length;
    if (mine >= 3 && !t.can(RoomPermission.queueManage)) {
      HapticFeedback.heavyImpact();
      appleToast(context, 'You have 3 songs queued. Let others take a turn.', icon: CupertinoIcons.person_2);
      return;
    }
    AppleSheet.show<void>(context, initial: 0.85, builder: (ctx, sc) => _AddTrackBody(scroll: sc, together: t));
  }

  // ───────────────────────── Build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();

    return Scaffold(
      backgroundColor: const Color(0xFF0C0C0E),
      resizeToAvoidBottomInset: true,
      body: RoomThemeScope(
        theme: t.roomTheme,
        child: Stack(children: [
          SafeArea(bottom: false, child: t.inRoom ? _live(t) : _lobby(t)),
          Positioned.fill(child: FloatingReactions(key: _fx)),
          if (t.inRoom) const AchievementUnlockOverlay(),
        ]),
      ),
    );
  }

  // ───────────────────────── Lobby ─────────────────────────

  Future<void> _joinSheet(TogetherService t,{String? scanned}) async {
    final input = TextEditingController();
    final raw = scanned ?? await AppleSheet.show<String>(context, initial: 0.48, builder: (ctx, scroll) => Column(children: [
      SheetHeader(title: 'Join Room', onClose: () => Navigator.pop(ctx)),
      Expanded(child: ListView(controller: scroll, padding: const EdgeInsets.all(20), children: [
        const Text('Enter a room code or invitation link.', style: AT.subhead),
        const SizedBox(height: 14),
        CupertinoTextField(controller: input, placeholder: 'Room code or link', padding: const EdgeInsets.all(14), style: AT.body, decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(12))),
        const SizedBox(height: 16),
        PillButton(label: 'Find Room', expand: true, onTap: () => Navigator.pop(ctx, input.text.trim())),
      ])),
    ]));
    input.dispose();
    if (!mounted || raw == null || raw.isEmpty || t.inRoom || _busy) return;
    final uri = Uri.tryParse(raw);
    final link = uri == null ? null : parseRoomLink(uri);
    _joinCtrl.text = link?.code ?? raw.toUpperCase();
    if (!RegExp(r'^[0-9A-HJKMNP-TV-Z]{6}$').hasMatch(_joinCtrl.text)) { appleToast(context, 'Enter a valid room code or invitation link.'); return; }
    if (await showTogetherJoinPreview(context, t, _joinCtrl.text) && mounted && !t.inRoom) {
      await _join(t, inviteToken: link?.token);
    }
  }

  void _openDestination(String title) {
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => TogetherDestination(title: title, onJoin: (code) async { if (_busy || !mounted) return false; final t = context.read<TogetherService>(); if (t.inRoom) return false; _joinCtrl.text = code; await _join(t); return t.inRoom; })));
  }

  Widget _lobby(TogetherService t) {
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Row(children: [
        CircleIconButton(icon: CupertinoIcons.chevron_left, onTap: () => Navigator.of(context).pop()),
        const Spacer(),
        CircleIconButton(icon: CupertinoIcons.bell, tooltip: 'Invitations', onTap: () => _openDestination('Invitations')),
        const SizedBox(width: 8),
        CircleIconButton(icon: CupertinoIcons.clock, tooltip: 'History & Insights', onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const RoomInsightsScreen()))),
      ])),
      Expanded(child: ListView(physics: const BouncingScrollPhysics(), padding: EdgeInsets.only(top: 12, bottom: MediaQuery.paddingOf(context).bottom + 24), children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Room Together', style: AT.largeTitle),
          SizedBox(height: 4),
          Text('Good music. Better together.', style: AT.subhead),
          SizedBox(height: 18),
        ])),
        GroupedSection(children: [
          AppleRow(leading: const IconTile(CupertinoIcons.plus, color: AT.accent), title: 'Create Room', subtitle: 'Start a listening session', chevron: true, onTap: _busy ? null : () => _create(t)),
          AppleRow(leading: const IconTile(CupertinoIcons.person_2, color: AT.accent), title: 'Join Room', subtitle: 'Enter a code or invitation', chevron: true, onTap: _busy ? null : () => _joinSheet(t)),
          AppleRow(leading: const IconTile(CupertinoIcons.qrcode, color: AT.accent), title: 'Scan QR Code', subtitle: 'Scan an invitation code', chevron: true, onTap: _busy ? null : () async {final raw=await scanTogetherCode(context);if(mounted&&raw!=null)await _joinSheet(t,scanned:raw.isEmpty?null:raw);}),
        ]),
        TogetherHubShelves(
          service: t,
          open: _openDestination,
          onJoin: (code) => t.joinRoom(code, guestName: _guestName),
        ),
        GroupedSection(title: 'Recent rooms', children: [
          AppleRow(leading: const IconTile(CupertinoIcons.clock), title: 'History & Insights', chevron: true, onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const RoomInsightsScreen()))),
        ]),
      ])),
    ]);
  }

  // ───────────────────────── Live room ─────────────────────────

  Widget _live(TogetherService t) {
    final player = context.watch<PlayerState>();
    final cfg = t.roomConfig;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Column(children: [
      _topBar(t, cfg),
      Expanded(
        child: CustomScrollView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: _presence(t))),
            SliverToBoxAdapter(child: _nowPlaying(t, player)),
            SliverToBoxAdapter(child:TogetherVoiceRow(voice:_voice,service:t,player:player)),
            if (_auxBanner != null || _battleBanner != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AT.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AT.hairline),
                    ),
                    child: _battleBanner != null
                        ? Row(
                            children: [
                              const Icon(CupertinoIcons.flame_fill, size: 16, color: AT.amber),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'DJ Battle R${_battleBanner!['currentRound']}/${_battleBanner!['rounds']} · ${_battleBanner!['djAName']} (${_battleBanner!['votesA']}) vs ${_battleBanner!['djBName']} (${_battleBanner!['votesB']})',
                                  style: AT.caption.copyWith(color: AT.label),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (t.myUserId != _battleBanner!['djAId'] && t.myUserId != _battleBanner!['djBId']) ...[
                                PillButton(
                                  label: 'A',
                                  compact: true,
                                  onTap: () async {
                                    await t.apiCall('POST', '/v2/rooms/${t.roomCode}/battles/vote', {'side': 'A'});
                                    unawaited(_loadVotes());
                                  },
                                ),
                                const SizedBox(width: 4),
                                PillButton(
                                  label: 'B',
                                  compact: true,
                                  onTap: () async {
                                    await t.apiCall('POST', '/v2/rooms/${t.roomCode}/battles/vote', {'side': 'B'});
                                    unawaited(_loadVotes());
                                  },
                                ),
                              ],
                            ],
                          )
                        : Row(
                            children: [
                              const Icon(CupertinoIcons.mic_circle_fill, size: 16, color: AT.green),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'AUX active: ${_auxBanner!['holderName'] ?? 'Member'} (returns to ${_auxBanner!['ownerName'] ?? 'DJ'})',
                                  style: AT.caption.copyWith(color: AT.label),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Row(children: [Expanded(child: PillTabs(
                  labels: const ['Queue', 'Lyrics', 'Chat'],
                  index: _tab,
                  onChanged: (i) {
                    setState(() => _tab = i);
                    if (i == 2) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
                      });
                    }
                  },
                )), const SizedBox(width: 8), CircleIconButton(
                  icon: _tab == 0
                      ? CupertinoIcons.plus
                      : _tab == 1
                          ? CupertinoIcons.arrow_up_left_arrow_down_right
                          : CupertinoIcons.ellipsis,
                  tooltip: _tab == 0
                      ? 'Add music'
                      : _tab == 1
                          ? 'Fullscreen lyrics'
                          : 'Room menu',
                  onTap: _tab == 0
                      ? (t.can(RoomPermission.queueEdit) && t.syncHealth != SyncHealth.disconnected ? () => _openAdd(t) : null)
                      : _tab == 1
                          ? (_lyrics != null && t.currentTrack != null
                              ? () => openFullscreenLyrics(
                                    context,
                                    session: _lyrics!,
                                    title: t.currentTrack!.title,
                                    artist: t.currentTrack!.artist,
                                    coverUrl: t.currentTrack!.coverUrl,
                                    onSeek: null,
                                  )
                              : null)
                          : () => showRoomMenu(context),
                )]),
              ),
            ),
            ..._tabSlivers(t),
            SliverToBoxAdapter(child: SizedBox(height: _tab == 2 ? 12 : bottom + 40)),
          ],
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: _tab == 2 ? _composer(t, bottom) : const SizedBox(width: double.infinity),
      ),
    ]);
  }

  Widget _topBar(TogetherService t, RoomConfig? cfg) {
    final title = (cfg?.name.isNotEmpty ?? false) ? cfg!.name : 'Room Together';
    return Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        CircleIconButton(icon: CupertinoIcons.chevron_down, onTap: () => Navigator.of(context).pop(), tooltip: 'Minimise'),
        const Spacer(),
        CircleIconButton(icon: CupertinoIcons.person_badge_plus, onTap: t.can(RoomPermission.invite) ? () => showInvitationSheet(context) : null, tooltip: 'Invite'),
        const SizedBox(width: 8),
        CircleIconButton(icon: CupertinoIcons.ellipsis, onTap: () => showRoomMenu(context), tooltip: 'Room menu'),
      ]),
      const SizedBox(height: 12),
      Text(title, style: AT.largeTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 4),
      Row(children: [_SyncDot(health: t.syncHealth), const SizedBox(width: 6), Text('${t.syncHealth == SyncHealth.disconnected ? 'Reconnecting' : 'Live'} · ${t.mode == 'collab' ? 'Jam' : 'DJ'} · ${cfg?.isPublic == true ? 'Public' : 'Private'}', style: AT.footnote)]),
    ]));
  }

  Widget _nowPlaying(TogetherService t, PlayerState player) {
    final cur = t.currentTrack;
    final canPlay = t.can(RoomPermission.playback) && t.syncHealth != SyncHealth.disconnected;
    return Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _Artwork(url: cur?.coverUrl ?? '', size: 108),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Now playing', style: AT.caption.copyWith(color: AT.accent)),
          const SizedBox(height: 4),
          Text(cur?.title ?? 'Nothing playing', style: AT.title3, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(cur?.artist ?? 'Waiting for a song', style: AT.subhead, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (cur != null) Row(children: [
            IconButton(icon: Icon(player.isLoved(cur) ? CupertinoIcons.heart_fill : CupertinoIcons.heart, color: AT.accent, size: 20), tooltip: 'Favourite', onPressed: () => player.toggleFavorite(cur)),
            IconButton(icon: const Icon(CupertinoIcons.ellipsis, size: 20, color: AT.label), tooltip: 'Track actions', onPressed: () => _trackActions(t, cur)),
          ]),
        ])),
      ]),
      const SizedBox(height: 10),
      _ProgressBar(
        durationSeconds: cur?.durationSeconds ?? 0,
        onSeek: canPlay && cur != null
            ? (sec) async => t.hostSeek(sec.toDouble())
            : null,
      ),
      _controls(t, cur, canPlay),
      const Divider(height: 1, color: AT.hairline),

    ]));
  }

  void _trackActions(TogetherService t, Track track, {TogetherQueueItem? occurrence}) {
    final player = context.read<PlayerState>();
    final canRemove = occurrence != null && t.syncHealth != SyncHealth.disconnected && (t.can(RoomPermission.queueManage) || occurrence.addedByUserId == t.myUserId);
    ZenDropdown.show<void>(context: context, title: track.title, subtitle: track.artist, items: [
      ZenDropdownItem(title: player.isLoved(track) ? 'Remove favourite' : 'Favourite', icon: CupertinoIcons.heart, onTap: () => player.toggleFavorite(track)),
      if (canRemove) ZenDropdownItem(title: 'Remove from queue', icon: CupertinoIcons.trash, isDestructive: true, onTap: () => t.removeFromQueue(occurrence.id)),
    ]);
  }

  void _queueManagement(TogetherService t) {
    final canManage = t.can(RoomPermission.queueManage) && t.syncHealth != SyncHealth.disconnected;
    AppleSheet.show<void>(context, initial: 0.64, builder: (ctx, scroll) => Column(children: [
      SheetHeader(title: 'Queue Management', onClose: () => Navigator.pop(ctx)),
      Expanded(child: ListView(controller: scroll, children: [
        GroupedSection(children: [
          AppleRow(
            leading: const IconTile(CupertinoIcons.music_note_list, size: 28, color: AT.blue),
            title: 'Song requests',
            subtitle: '${t.pendingRequestCount} pending',
            chevron: true,
            onTap: () { Navigator.pop(ctx); showRequestsSheet(context); },
          ),
          AppleRow(
            leading: const IconTile(CupertinoIcons.clock, size: 28, color: AT.surfaceHi),
            title: 'Song history',
            subtitle: 'Recently played in this room',
            chevron: true,
            onTap: () { Navigator.pop(ctx); _showSongHistory(t); },
          ),
          AppleRow(
            leading: const IconTile(CupertinoIcons.sparkles, size: 28, color: AT.accent),
            title: 'Group Blend',
            subtitle: 'Generate shared picks for the room',
            chevron: true,
            onTap: () { Navigator.pop(ctx); _openGroupBlend(t); },
          ),
          AppleRow(
            leading: const IconTile(CupertinoIcons.compass, size: 28, color: AT.accent),
            title: 'Discover music together',
            chevron: true,
            onTap: () { Navigator.pop(ctx); showRecommendationsSheet(context); },
          ),
          AppleRow(
            leading: const IconTile(CupertinoIcons.square_stack_3d_up, size: 28, color: AT.green),
            title: 'Export shared playlist',
            subtitle: 'Save played tracks as a private playlist',
            chevron: true,
            onTap: () {
              Navigator.pop(ctx);
              _exportSharedPlaylist(t);
            },
          ),
          if (t.can(RoomPermission.queueManage))
            AppleRow(
              leading: const IconTile(CupertinoIcons.slider_horizontal_3, size: 28, color: AT.amber),
              title: 'Queue rules',
              chevron: true,
              onTap: () { Navigator.pop(ctx); showDjSettingsSheet(context); },
            ),
          if (canManage)
            const AppleRow(
              title: 'Reorder queue',
              subtitle: 'Use the drag handle beside each upcoming track',
            ),
        ]),
        if (canManage && t.queue.isNotEmpty)
          GroupedSection(children: [
            AppleRow(
              title: 'Clear upcoming songs',
              destructive: true,
              onTap: () async {
                final ok = await showCupertinoDialog<bool>(
                  context: ctx,
                  builder: (dCtx) => CupertinoAlertDialog(
                    title: const Text('Clear upcoming songs?'),
                    content: const Text('Currently playing track, history, and pending requests stay intact.'),
                    actions: [
                      CupertinoDialogAction(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                      CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(dCtx, true), child: const Text('Clear')),
                    ],
                  ),
                );
                if (ok == true) {
                  for (final item in List<TogetherQueueItem>.from(t.queue)) {
                    t.removeFromQueue(item.id);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
            ),
          ]),
      ])),
    ]));
  }

  void _openGroupBlend(TogetherService t) {
    AppleSheet.show<void>(
      context,
      initial: 0.78,
      builder: (ctx, sc) => _GroupBlendSheet(scroll: sc, together: t),
    );
  }

  void _showSongHistory(TogetherService t) {
    final played = <Track>[
      if (t.currentTrack != null) t.currentTrack!,
      ...t.queue.map((e) => e.track),
    ];
    AppleSheet.show<void>(
      context,
      initial: 0.62,
      builder: (ctx, sc) => ListView(
        controller: sc,
        children: [
          SheetHeader(title: 'Song History', onClose: () => Navigator.pop(ctx)),
          if (played.isEmpty)
            const _Empty(
              icon: CupertinoIcons.clock,
              title: 'No songs played yet',
              subtitle: 'Tracks played in this session appear here.',
            )
          else
            GroupedSection(
              children: [
                for (final tr in played)
                  AppleRow(
                    leading: _Artwork(url: tr.coverUrl, size: 42),
                    title: tr.title,
                    subtitle: tr.artist,
                    trailing: IconButton(
                      icon: const Icon(CupertinoIcons.ellipsis, size: 18, color: AT.label2),
                      onPressed: () => _trackActions(t, tr),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  void _exportSharedPlaylist(TogetherService t) {
    final tracks = <Track>[
      if (t.currentTrack != null) t.currentTrack!,
      ...t.queue.map((e) => e.track),
    ];
    if (tracks.isEmpty) {
      appleToast(context, 'No tracks in this session yet');
      return;
    }
    final name = '${t.roomConfig?.name.isNotEmpty == true ? t.roomConfig!.name : 'Room Together'} Mix';
    LibraryStore.instance.importPlaylist(name, tracks);
    appleToast(context, 'Saved "$name" to Playlists', icon: CupertinoIcons.checkmark_circle_fill);
  }

  Widget _controls(TogetherService t, Track? cur, bool canPlay) {
    final connected = t.syncHealth != SyncHealth.disconnected;
    return Row(children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: CircleIconButton(
            icon: CupertinoIcons.slider_horizontal_3,
            tooltip: 'Audio Mixer',
            onTap: () => showVoiceMixer(
              context,
              _voice,
              t,
              context.read<PlayerState>(),
            ),
          ),
        ),
      ),
      if (canPlay) ...[
        _PlayPause(playing: t.isPlaying, enabled: cur != null, onTap: () {
          final pos = context.read<PlayerState>().livePosition.inMilliseconds / 1000.0;
          if (t.isPlaying) { t.hostPause(pos); } else if (cur != null) { t.hostPlay(cur, pos); }
        }, onDenied: () {}),
        IconButton(icon: const Icon(CupertinoIcons.forward_end_fill, color: AT.label), onPressed: t.hostSkipNext, tooltip: 'Next'),
      ] else PillButton(label: 'Vote to skip ${t.skipVotes.length}/${t.skipVotesNeeded}', compact: true, style: PillStyle.tinted, onTap: connected ? t.voteSkip : null),
      const Spacer(),
    ]);
  }

  Widget _presence(TogetherService t) {
    final shown = t.members.take(4).toList();
    final extra = t.members.length - shown.length;
    final dj = t.members.where((m) => m.isHost || m.role.toUpperCase() == 'DJ').firstOrNull;
    return Row(children: [
      Expanded(
        child: SpringPressable(
          onTap: () => AppleSheet.show<void>(context, initial: 0.72, builder: (ctx, sc) => Column(children: [SheetHeader(title: 'People', onClose: () => Navigator.pop(ctx)), Expanded(child: ListView(controller: sc, children: [_people(t)]))])),
          child: Row(children: [
            SizedBox(
              height: 28,
              width: 28.0 + (shown.length - 1).clamp(0, 5) * 19 + (extra > 0 ? 19 : 0),
              child: Stack(children: [
                for (var i = 0; i < shown.length; i++)
                  AnimatedPositioned(
                    key: ValueKey(shown[i].userId),
                    duration: const Duration(milliseconds: 380),
                    curve: SpringCurve(),
                    left: i * 19.0,
                    child: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AT.bg, width: 2)),
                      child: Avatar(name: shown[i].username, size: 28),
                    ),
                  ),
                if (extra > 0)
                  Positioned(
                    left: shown.length * 19.0,
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: AT.surfaceHi, shape: BoxShape.circle, border: Border.all(color: AT.bg, width: 2)),
                      child: Text('+$extra', style: AT.micro.copyWith(color: AT.label)),
                    ),
                  ),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                dj != null
                    ? '${t.memberCount} listening · DJ ${dj.username}'
                    : '${t.memberCount} listening',
                style: AT.footnote,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
        ),
      ),
      const Icon(CupertinoIcons.chevron_right, size: 14, color: AT.label3),
    ]);
  }

  // ───────────────────────── Tabs ─────────────────────────

  List<Widget> _tabSlivers(TogetherService t) {
    switch (_tab) {
      case 0:
        return _queue(t);
      case 1:
        final cur = t.currentTrack;
        return [SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(20), child: _lyrics == null || cur == null ? const Text('Nothing playing', style: AT.footnote) : LyricsPreview(session: _lyrics!, onOpen: () => openFullscreenLyrics(context, session: _lyrics!, title: cur.title, artist: cur.artist, coverUrl: cur.coverUrl, onSeek: null))))];
      default:
        return _chat(t);
    }
  }

  List<_QItem> _orderedQueue(TogetherService t) {
    final items = t.queue.map((e) => _QItem(e)).toList();
    final order = _pendingOrder;
    if (order == null) return items;
    items.sort((a, b) {
      final ia = order.indexOf(a.item.id);
      final ib = order.indexOf(b.item.id);
      return (ia < 0 ? 1 << 20 : ia).compareTo(ib < 0 ? 1 << 20 : ib);
    });
    return items;
  }

  List<Widget> _queue(TogetherService t) {
    final items = _orderedQueue(t);
    final canManage = t.can(RoomPermission.queueManage) && t.syncHealth != SyncHealth.disconnected;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(children: [
            Expanded(child: Text('${items.length} upcoming songs', style: AT.headline)),
            Stack(
              clipBehavior: Clip.none,
              children: [
                PillButton(label: 'Manage', compact: true, style: PillStyle.tinted, onTap: () => _queueManagement(t)),
                if (t.pendingRequestCount > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: AT.accent, shape: BoxShape.circle),
                    ),
                  ),
              ],
            ),
          ]),
        ),
      ),
      if (items.isEmpty)
        const SliverToBoxAdapter(child: _Empty(icon: CupertinoIcons.music_note_list, title: 'Queue is empty', subtitle: 'Add songs for everyone to hear.'))
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverReorderableList(
            itemCount: items.length,
            onReorderStart: (_) => HapticFeedback.mediumImpact(),
            proxyDecorator: (child, i, anim) => AnimatedBuilder(
              animation: anim,
              builder: (_, c) => Transform.scale(scale: 1 + 0.03 * Curves.easeOut.transform(anim.value), child: Material(color: Colors.transparent, elevation: 8 * anim.value, shadowColor: Colors.black54, borderRadius: BorderRadius.circular(AT.rMd), child: c)),
              child: child,
            ),
            onReorderItem: (from, dest) {
              if (!canManage || dest == from) return;
              final ids = items.map((e) => e.item.id).toList();
              final moved = ids.removeAt(from);
              ids.insert(dest, moved);
              setState(() => _pendingOrder = ids);
              t.reorderQueue(moved, dest, t.queueRevision).then((ok) {
                if (!ok && mounted) {
                  setState(() => _pendingOrder = null);
                  appleToast(context, 'Queue changed. Reorder again.');
                }
              });
            },
            itemBuilder: (ctx, i) {
              final it = items[i].item;
              final canRemove = t.syncHealth != SyncHealth.disconnected && (canManage || it.addedByUserId == t.myUserId);
              return Dismissible(
                key: ValueKey('q-${it.id}'),
                direction: canRemove ? DismissDirection.endToStart : DismissDirection.none,
                background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 24), color: AT.red, child: const Icon(CupertinoIcons.delete, color: Colors.white)),
                onDismissed: (_) {
                  HapticFeedback.mediumImpact();
                  t.removeFromQueue(it.id);
                },
                child: _QueueTile(voteCount:_votes[it.id]?['count'] as int?,voted:_votes[it.id]?['voted']==true,onVote:t.syncHealth==SyncHealth.disconnected?null:()=>_vote(it.id),index: i, item: it, reorderable: canManage, mine: it.addedByUserId == t.myUserId, onActions: () => _trackActions(t, it.track, occurrence: it)),
              );
            },
          ),
        ),
    ];
  }

  List<Widget> _chat(TogetherService t) {
    if (t.chat.isEmpty) return [const SliverToBoxAdapter(child: _Empty(icon: CupertinoIcons.chat_bubble_2, title: 'No messages yet', subtitle: 'Say hi to the room.'))];
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: t.chat.length,
          itemBuilder: (ctx, i) {
            final m = t.chat[i];
            final prev = i > 0 ? t.chat[i - 1] : null;
            final first = prev == null || prev.userId != m.userId;
            return _Bubble(msg: m, isMe: m.userId == t.myUserId, showName: first, accent: RoomThemeScope.accentOf(context), onLongPress: () => _chatActions(t, m));
          },
        ),
      ),
    ];
  }

  Widget _people(TogetherService t) {
    final members = [...t.members]..sort((a, b) => RoomRole.parse(b.role).rank.compareTo(RoomRole.parse(a.role).rank));
    return GroupedSection(children: [
      for (final m in members)
        AppleRow(
          leading: Avatar(name: m.username, size: 38, dot: m.lastPing > 0 ? AT.green : AT.label3),
          title: m.userId == t.myUserId ? '${m.username} (You)' : m.username,
          subtitle: m.lastPing > 0 ? '${m.lastPing} ms' : 'Offline',
          trailing: RolePill(RoomRole.parse(m.role)),
          chevron: true,
          onTap: () => showMemberSheet(context, m),
        ),
    ]);
  }

  Widget _composer(TogetherService t, double bottomInset) {
    return AppleBlur(
      borderRadius: BorderRadius.zero,
      tint: const Color(0xCC000000),
      border: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, math.max(10, bottomInset)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_replyToPreview != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                const Icon(CupertinoIcons.reply, size: 14, color: AT.label2),
                const SizedBox(width: 8),
                Expanded(child: Text(_replyToPreview!, style: AT.caption, maxLines: 1, overflow: TextOverflow.ellipsis)),
                SpringPressable(onTap: () => setState(() { _replyToId = null; _replyToPreview = null; }), child: const Padding(padding: EdgeInsets.all(4), child: Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: AT.label3))),
              ]),
            ),
          Row(children: [
          Expanded(
            child: CupertinoTextField(
              controller: _chatCtrl,
              placeholder: 'Message',
              placeholderStyle: AT.callout.copyWith(color: AT.label3),
              style: AT.callout,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(t),
              maxLength: 500,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(AT.rPill)),
            ),
          ),
          const SizedBox(width: 10),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _chatCtrl,
            builder: (_, v, _) => CircleIconButton(icon: CupertinoIcons.arrow_up, filled: true, color: RoomThemeScope.accentOf(context), size: 40, onTap: v.text.trim().isEmpty ? null : () => _send(t)),
          ),
        ]),
        ]),
      ),
    );
  }
}

// ═══════════════════════════ Pieces ═══════════════════════════

class _QItem {
  _QItem(this.item);
  final TogetherQueueItem item;
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.url, required this.size});
  final String url;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AT.surfaceHi, borderRadius: BorderRadius.circular(10)),
        child: url.isEmpty
            ? const Icon(CupertinoIcons.music_note, size: 64, color: AT.label3)
            : Image.network(url, fit: BoxFit.cover, cacheWidth: 720, gaplessPlayback: true, errorBuilder: (_, _, _) => const Icon(CupertinoIcons.music_note, size: 64, color: AT.label3)),
      );
}

class _ProgressBar extends StatefulWidget {
  const _ProgressBar({required this.durationSeconds, this.onSeek});
  final int durationSeconds;
  final Future<void> Function(int ms)? onSeek; // null = read-only (no PLAYBACK permission)
  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  double? _drag; // 0..1 while user drags

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    // Only this widget rebuilds with playback position.
    final pos = context.watch<PlayerState>().livePosition;
    final total = widget.durationSeconds > 0 ? widget.durationSeconds : 1;
    final live = widget.durationSeconds <= 0 ? 0.0 : (pos.inMilliseconds / 1000 / total).clamp(0.0, 1.0);
    final f = _drag ?? live;
    final canSeek = widget.onSeek != null && widget.durationSeconds > 0;
    final shownSec = (f * total).round();

    return LayoutBuilder(builder: (context, c) {
      return Column(children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: canSeek ? (d) => setState(() => _drag = (d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0)) : null,
          onHorizontalDragUpdate: canSeek ? (d) => setState(() => _drag = (d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0)) : null,
          onHorizontalDragEnd: canSeek
              ? (_) {
                  final target = _drag;
                  setState(() => _drag = null);
                  if (target != null) {
                    HapticFeedback.selectionClick();
                    widget.onSeek!((target * total * 1000).round());
                  }
                }
              : null,
          onTapUp: canSeek
              ? (d) {
                  HapticFeedback.selectionClick();
                  widget.onSeek!(((d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0) * total * 1000).round());
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: _drag != null ? 9 : 5,
                child: Stack(children: [
                  Container(color: AT.fillStrong),
                  FractionallySizedBox(widthFactor: f, child: Container(color: AT.label)),
                ]),
              ),
            ),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(_fmt(shownSec), style: AT.caption),
          Text(widget.durationSeconds > 0 ? '-${_fmt(math.max(0, widget.durationSeconds - shownSec))}' : '--:--', style: AT.caption),
        ]),
      ]);
    });
  }
}

class _PlayPause extends StatefulWidget {
  const _PlayPause({required this.playing, required this.enabled, required this.onTap, required this.onDenied});
  final bool playing;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onDenied;
  @override
  State<_PlayPause> createState() => _PlayPauseState();
}

class _PlayPauseState extends State<_PlayPause> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: widget.playing ? 1 : 0);

  @override
  void didUpdateWidget(covariant _PlayPause old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing) widget.playing ? _c.forward() : _c.reverse();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: widget.enabled ? 1 : 0.5,
      child: SpringPressable(
        pressedScale: 0.9,
        onTap: widget.enabled ? widget.onTap : widget.onDenied,
        child: Container(
          width: 68,
          height: 68,
          decoration: const BoxDecoration(color: AT.label, shape: BoxShape.circle),
          child: Center(child: AnimatedIcon(icon: AnimatedIcons.play_pause, progress: _c, size: 34, color: Colors.black)),
        ),
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({this.voteCount,this.voted=false,this.onVote,required this.index, required this.item, required this.reorderable, required this.mine, required this.onActions});
  final int? voteCount;
  final bool voted;
  final VoidCallback? onVote;
  final int index;
  final dynamic item;
  final bool reorderable;
  final bool mine;
  final VoidCallback onActions;
  @override
  Widget build(BuildContext context) {
    final Track tr = item.track;
    return Container(
      color: AT.bg.withValues(alpha: 0.001),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: AT.surfaceHi, borderRadius: BorderRadius.circular(tr.isVideo ? 6 : AT.rSm)),
          child: tr.coverUrl.isNotEmpty ? Image.network(tr.coverUrl, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, _, _) => const Icon(CupertinoIcons.music_note, size: 20, color: AT.label3)) : const Icon(CupertinoIcons.music_note, size: 20, color: AT.label3),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.title, style: AT.body.copyWith(fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 1),
            Text('${tr.artist} · Added by ${mine ? 'you' : item.addedByName}', style: AT.footnote, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        if(voteCount!=null)SpringPressable(onTap:onVote,child:Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),decoration:BoxDecoration(color:voted?AT.accent.withValues(alpha:.18):AT.surface,borderRadius:BorderRadius.circular(20)),child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(CupertinoIcons.chevron_up,size:13,color:voted?AT.accent:AT.label2),const SizedBox(width:4),Text('$voteCount',style:AT.micro)]))),
        IconButton(onPressed: onActions, icon: const Icon(CupertinoIcons.ellipsis, size: 18, color: AT.label2), tooltip: 'Song actions'),
        if (reorderable)
          ReorderableDragStartListener(index: index, child: const Padding(padding: EdgeInsets.all(10), child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: AT.label3))),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg, required this.isMe, required this.showName, required this.accent, this.onLongPress});
  final dynamic msg;
  final bool isMe;
  final bool showName;
  final Color accent;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width * 0.74;
    return Padding(
      padding: EdgeInsets.only(top: showName ? 10 : 2),
      child: Column(crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        if (showName && !isMe) Padding(padding: const EdgeInsets.only(left: 12, bottom: 3), child: Text(msg.username, style: AT.caption)),
        GestureDetector(
          onLongPress: onLongPress,
          child: Container(
            constraints: BoxConstraints(maxWidth: maxW),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(color: isMe ? accent : AT.surfaceHi, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (_replyText(msg) != null) Container(margin: const EdgeInsets.only(bottom: 4), padding: const EdgeInsets.only(left: 8), decoration: const BoxDecoration(border: Border(left: BorderSide(color: Colors.white54, width: 2))), child: Text(_replyText(msg)!, maxLines: 2, overflow: TextOverflow.ellipsis, style: AT.caption.copyWith(color: Colors.white70))),
              Text(msg.text, style: AT.callout.copyWith(fontSize: 16, color: isMe && accent.computeLuminance() > 0.6 ? Colors.black : Colors.white)),
            ]),
          ),
        ),
      ]),
    );
  }
}

String? _replyText(dynamic m) {
  try {
    return m.replyToText as String?;
  } catch (_) {
    return null;
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 32),
        child: Column(children: [
          Icon(icon, size: 38, color: AT.label3),
          const SizedBox(height: 12),
          Text(title, style: AT.headline),
          const SizedBox(height: 4),
          Text(subtitle, style: AT.footnote, textAlign: TextAlign.center),
        ]),
      );
}

class _SyncDot extends StatelessWidget {
  const _SyncDot({required this.health});
  final SyncHealth health;
  @override
  Widget build(BuildContext context) {
    final c = switch (health) {
      SyncHealth.connected => AT.green,
      SyncHealth.syncing => AT.amber,
      SyncHealth.outOfSync => AT.red,
      SyncHealth.disconnected => AT.label3,
    };
    return AnimatedContainer(duration: const Duration(milliseconds: 300), width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle));
  }
}

// ═══════════════════════════ Add track sheet ═══════════════════════════

class _AddTrackBody extends StatefulWidget {
  const _AddTrackBody({required this.scroll, required this.together});
  final ScrollController scroll;
  final TogetherService together;
  @override
  State<_AddTrackBody> createState() => _AddTrackBodyState();
}

class _AddTrackBodyState extends State<_AddTrackBody> {
  final _ctrl = TextEditingController();
  List<Track> _results = [];
  bool _searching = false;
  Timer? _debounce;
  int _req = 0;
  int _filterIdx = 0; // 0 Songs · 1 Videos · 2 All
  final Set<String> _added = {};
  final Map<String, Track> _selected = {};

  String _key(Track t) => '${t.title}|${t.artist}';

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    final my = ++_req;
    if (query.isEmpty) {
      if (mounted) {
        setState(() {
          _results = [];
          _searching = false;
        });
      }
      return;
    }
    setState(() => _searching = true);
    try {
      final filter = _filterIdx == 0
          ? SearchFilter.songs
          : _filterIdx == 1
              ? SearchFilter.videos
              : SearchFilter.all;
      final res = await SearchDataService.instance.search(
        query: query,
        filter: filter,
      );
      if (!mounted || my != _req) return;
      final list = <Track>[
        ...res.songs.map((s) => s.toTrack()),
        if (_filterIdx != 0) ...res.videos.map((v) => v.toTrack()),
      ];
      if (list.isEmpty) {
        final fallback = await InnerTubeService.instance.search(query);
        if (mounted && my == _req) setState(() => _results = fallback);
      } else {
        setState(() => _results = list);
      }
    } catch (_) {
      if (mounted && my == _req) appleToast(context, 'Search failed. Try again.');
    } finally {
      if (mounted && my == _req) setState(() => _searching = false);
    }
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    final query = q.trim();
    if (query.isEmpty) {
      ++_req;
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () => _runSearch(query));
  }

  void _commitSelected() {
    if (_selected.isEmpty) return;
    HapticFeedback.mediumImpact();
    for (final tr in _selected.values) {
      if (_added.add(_key(tr))) {
        widget.together.addToQueue(tr);
      }
    }
    _selected.clear();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final queuedKeys = {
      for (final q in widget.together.queue) _key(q.track),
    };
    final currentKey = widget.together.currentTrack != null
        ? _key(widget.together.currentTrack!)
        : null;
    final canDirect = widget.together.can(RoomPermission.queueEdit);

    return Column(children: [
      SheetHeader(title: canDirect ? 'Add Music' : 'Request Music', onClose: () => Navigator.pop(context)),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: CupertinoSearchTextField(
          controller: _ctrl,
          autofocus: true,
          placeholder: 'Songs, artists, videos',
          style: AT.callout,
          backgroundColor: AT.fill,
          itemColor: AT.label2,
          onChanged: _onChanged,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: PillTabs(
          labels: const ['Songs', 'Videos', 'All'],
          index: _filterIdx,
          onChanged: (i) {
            setState(() => _filterIdx = i);
            final q = _ctrl.text.trim();
            if (q.isNotEmpty) _runSearch(q);
          },
        ),
      ),
      Expanded(
        child: _searching && _results.isEmpty
            ? const Center(child: CupertinoActivityIndicator())
            : _results.isEmpty
                ? Center(child: Text(_ctrl.text.isEmpty ? 'Search for something to play together.' : 'No results', style: AT.subhead))
                : ListView.builder(
                    controller: widget.scroll,
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: _results.length,
                    itemBuilder: (ctx, i) {
                      final tr = _results[i];
                      final k = _key(tr);
                      final isCurrent = currentKey == k;
                      final alreadyQueued = queuedKeys.contains(k) || _added.contains(k);
                      final isSelected = _selected.containsKey(k);
                      return SpringPressable(
                        onTap: (isCurrent || alreadyQueued)
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  if (isSelected) {
                                    _selected.remove(k);
                                  } else {
                                    _selected[k] = tr;
                                  }
                                });
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          child: Row(children: [
                            Container(
                              width: 43,
                              height: 43,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(color: AT.surfaceHi, borderRadius: BorderRadius.circular(AT.rSm)),
                              child: tr.coverUrl.isNotEmpty ? Image.network(tr.coverUrl, fit: BoxFit.cover, cacheWidth: 144, errorBuilder: (_, _, _) => const SizedBox()) : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(tr.title, style: AT.body.copyWith(fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis),
                                Text(tr.artist, style: AT.footnote, maxLines: 1, overflow: TextOverflow.ellipsis),
                              ]),
                            ),
                            if (isCurrent)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(CupertinoIcons.waveform, color: AT.accent, size: 22),
                              )
                            else if (alreadyQueued)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(CupertinoIcons.checkmark_circle_fill, color: AT.green, size: 24),
                              )
                            else if (isSelected)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(CupertinoIcons.checkmark_circle_fill, color: AT.accent, size: 24),
                              )
                            else
                              CircleIconButton(
                                icon: CupertinoIcons.plus,
                                size: 34,
                                iconSize: 16,
                                onTap: () {
                                  if (!_added.add(k)) return;
                                  setState(() {});
                                  HapticFeedback.lightImpact();
                                  widget.together.addToQueue(tr);
                                },
                              ),
                          ]),
                        ),
                      );
                    },
                  ),
      ),
          if (_selected.isNotEmpty)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: PillButton(
              label: '${canDirect ? 'Add' : 'Request'} ${_selected.length} ${_selected.length == 1 ? 'Song' : 'Songs'}',
              expand: true,
              onTap: _commitSelected,
            ),
          ),
        ),
    ]);
  }
}

class _GroupBlendSheet extends StatefulWidget {
  const _GroupBlendSheet({required this.scroll, required this.together});
  final ScrollController scroll;
  final TogetherService together;
  @override
  State<_GroupBlendSheet> createState() => _GroupBlendSheetState();
}

class _GroupBlendSheetState extends State<_GroupBlendSheet> {
  int _prefIdx = 0; // 0 Balanced · 1 Common Ground · 2 Explore
  bool _loading = false;
  List<Map<String, dynamic>> _tracks = [];
  final Set<int> _selected = {};
  String? _error;

  static const _prefs = ['balanced', 'common_ground', 'explore'];

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.together.apiCall(
      'POST',
      '/v2/rooms/${widget.together.roomCode}/group-blend',
      {'mixPreference': _prefs[_prefIdx], 'consent': true},
    );
    if (!mounted) return;
    if (res == null) {
      setState(() {
        _loading = false;
        _error = 'Could not generate Group Blend right now.';
      });
      return;
    }
    final list = (res['tracks'] as List? ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    setState(() {
      _loading = false;
      _tracks = list;
      _selected
        ..clear()
        ..addAll(List.generate(list.length, (i) => i));
    });
  }

  void _addSelected() {
    for (final i in _selected) {
      if (i >= 0 && i < _tracks.length) {
        widget.together.addToQueue(Track.fromJson(_tracks[i]));
      }
    }
    Navigator.pop(context);
    appleToast(context, 'Added ${_selected.length} blend tracks to room');
  }

  @override
  Widget build(BuildContext context) {
    final members = widget.together.members.take(3).toList();
    return Column(
      children: [
        SheetHeader(title: 'Group Blend', onClose: () => Navigator.pop(context)),
        Expanded(
          child: ListView(
            controller: widget.scroll,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 68,
                      height: 44,
                      child: Stack(
                        children: [
                          for (var i = 0; i < members.length; i++)
                            Positioned(
                              left: i * 16.0,
                              child: Avatar(name: members[i].username, size: 40),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${widget.together.memberCount} listeners in this room',
                        style: AT.subhead,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: PillTabs(
                  labels: const ['Balanced', 'Common', 'Explore'],
                  index: _prefIdx,
                  onChanged: (i) => setState(() => _prefIdx = i),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: PillButton(
                  label: _tracks.isEmpty ? 'Generate Blend' : 'Refresh Blend',
                  loading: _loading,
                  expand: true,
                  onTap: _loading ? null : _generate,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, style: AT.footnote.copyWith(color: AT.accent)),
                ),
              if (_tracks.isNotEmpty)
                GroupedSection(
                  title: 'Recommended for the room',
                  children: [
                    for (var i = 0; i < _tracks.length; i++)
                      AppleRow(
                        leading: _Artwork(
                          url: _tracks[i]['coverUrl']?.toString() ?? '',
                          size: 42,
                        ),
                        title: _tracks[i]['title']?.toString() ?? 'Track',
                        subtitle: '${_tracks[i]['artist'] ?? ''} · ${_tracks[i]['reason'] ?? ''}',
                        trailing: Icon(
                          _selected.contains(i)
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.circle,
                          color: _selected.contains(i) ? AT.accent : AT.label3,
                        ),
                        onTap: () => setState(() {
                          if (!_selected.remove(i)) _selected.add(i);
                        }),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (_selected.isNotEmpty)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: PillButton(
                label: 'Add ${_selected.length} Songs',
                expand: true,
                onTap: _addSelected,
              ),
            ),
          ),
      ],
    );
  }
}
