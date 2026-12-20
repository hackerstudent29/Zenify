// Zenify · Room Together · P01 Essentials Hub + P03 Live Room
// Drop-in replacement:
// mobile/lib/views/room_together/room_together_screen.dart
//
// Hub, join and live-room presentation. Existing services, routes,
// permissions and deep links remain in place.
// Reuses Zenify's installed SF Pro / SF Pro Display / Tamil Sangam MN,
// Cupertino/SF icons, Rose (#FF375F), AppleSheet and SpringPressable.
// No new packages, assets or simulated rooms are required.
//
// Source checked against Zenify_Mobile_v1.11.25(4).zip.
// Flutter SDK is unavailable in the delivery workspace; run flutter analyze
// and test the gestures/sheets on-device before shipping.

import 'dart:async';
import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/tokens/app_typography.dart';
import '../../design_system/widgets/scrubber_slider.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_search_field.dart';
import '../lyrics/lyrics_sheet.dart';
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
import 'lyrics/lyrics.dart';
import 'lyrics/lyrics_view.dart';
import 'theme/room_theme_ui.dart';
import 'room_config_sheet.dart';
import 'invite/invitation_sheet.dart';
import 'requests/requests_sheet.dart';
import 'v2_destinations.dart';
import 'invitations_page.dart' show InvitationInboxSession;
import 'discover_rooms_page.dart' show showDiscoverPasswordSheet, showDiscoverWaitingSheet;
import 'v2_scanner.dart';
import 'v2_voice.dart';
import 'room_sheets.dart';
import 'widgets/floating_reactions.dart';
import 'widgets/room_chrome.dart';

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
  String _historyRoom = '';
  final List<Track> _observedPlayed = [];
  Track? _observedCurrent;
  void _observePlayback(TogetherService t) {
    if (!t.inRoom) return;
    if (_historyRoom != t.roomCode) {
      _historyRoom = t.roomCode;
      _observedPlayed.clear();
      _observedCurrent = null;
    }
    final cur = t.currentTrack;
    if (_observedCurrent != null && !identical(_observedCurrent, cur) &&
        _observedCurrent!.id != cur?.id) {
      _observedPlayed.add(_observedCurrent!);
      if (_observedPlayed.length > 200) _observedPlayed.removeAt(0);
      _observedCurrent = null;
    }
    if (t.isPlaying && cur != null) _observedCurrent = cur;
  }
  List<Track> _observedTracks(TogetherService t) {
    _observePlayback(t);
    return [..._observedPlayed, ?_observedCurrent];
  }
  final _voice=TogetherVoice();
  Timer? _votePoll;
  bool _voteLoading=false;
  String _voteRoom='';
  Map<String,Map<String,dynamic>> _votes={};
  Map<String,dynamic>? _auxBanner;
  Map<String,dynamic>? _battleBanner;
  Future<void> _loadVotes()async{
    final t=_together;
    final state = WidgetsBinding.instance.lifecycleState;
    if(t==null||!t.inRoom||_voteLoading||(state!=null&&state!=AppLifecycleState.resumed))return;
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
  final _invitationInbox = InvitationInboxSession();
  bool _invitationPageOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_together == null) {
      _together = context.read<TogetherService>()..addListener(_onTogether);
      _lastReactions = Map.of(_together!.reactions);
      _lastChat = _together!.chat.length;
      _queueSig = _sig(_together!);
      _observePlayback(_together!);
      _votePoll=Timer.periodic(const Duration(seconds:12),(_)=>_loadVotes());
      WidgetsBinding.instance.addPostFrameCallback((_)=>_loadVotes());
      _player = context.read<PlayerState>();
      _lyrics = LyricsSession(
        repo: LyricsRepository(({required String title, required String artist, required int durationSec}) => _together!.fetchLyrics(title: title, artist: artist, durationSec: durationSec)),
        vsync: this,
        position: () => (_player!.isRoomAudioActive
            ? _player!.roomPositionNotifier.value
            : _player!.livePosition).inMilliseconds,
      );
      _deepLinks.addListener(_onDeepLink);
      UserPreferencesService.instance.prefsNotifier.addListener(_syncUsername);
      _syncUsername();
      UserPreferencesService.instance.ensureLoaded().then((_) => _syncUsername());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncUsername();
        _syncLyrics(_together!);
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
    if (t == null || !mounted) return;
    if (_invitationPageOpen) {
      final link = _deepLinks.consume();
      if (link != null) {
        _invitationInbox.bindAccount(context.read<AuthState>().user?.id ?? 'guest');
        _invitationInbox.remember(link);
      }
      return;
    }
    // Preserve the existing app-link behaviour outside Invitations.
    if (t.inRoom) return;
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
    _invitationInbox.dispose();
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
    _observePlayback(t);
    if (t.inRoom) _lastCode = t.roomCode;
    if(_voice.code.isNotEmpty&&(!t.inRoom||t.roomCode!=_voice.code))unawaited(_voice.disconnect());
    if(_voteRoom!=t.roomCode){_voteRoom=t.roomCode;_votes={};_loadVotes();}
    _syncLyrics(t);
    if (!t.inRoom) {
      _lyricsKey = '';
      if (t.recapReady && _lastCode != null) {
        _lastCode = null;
        t.recapReady = false;
        t.clearPhase2State();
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

    if (!t.inRoom && (_voice.room != null || _voice.code.isNotEmpty)) {
      unawaited(_voice.disconnect());
    }

    // Chat: stick to bottom only if user is already near it
    if (t.chat.length > _lastChat) {
      _lastChat = t.chat.length;
      if (_tab == 2) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients || _tab != 2) return;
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

  Future<void> _join(TogetherService t, {String? password, String? inviteToken, bool discoveryUI = false}) async {
    final code = _joinCtrl.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(code)) {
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
      final pw = discoveryUI
          ? await showDiscoverPasswordSheet(context, wrong: err == 'PASSWORD_INVALID')
          : await _askPassword(wrong: err == 'PASSWORD_INVALID');
      if (pw != null && mounted) await _join(t, password: pw, inviteToken: inviteToken, discoveryUI: discoveryUI);
    } else if (err == 'INVITE_INVALID') {
      appleToast(context, 'This invitation expired or was revoked.', icon: CupertinoIcons.link);
    } else if (err == 'WAITING_APPROVAL') {
      if (discoveryUI) {
        await showDiscoverWaitingSheet(context);
      } else {
        appleToast(context, 'Waiting for the host to let you in…', icon: CupertinoIcons.hourglass);
      }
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
    RoomSheet.show<void>(context, initial: 0.85, builder: (ctx, sc) => _AddTrackBody(scroll: sc, together: t));
  }

  // ───────────────────────── Build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();

    return Scaffold(
      backgroundColor: t.inRoom ? const Color(0xFF0C0C0E) : AppColors.bg,
      resizeToAvoidBottomInset: true,
      body: RoomThemeScope(
        theme: t.roomTheme,
        child: Stack(children: [
          SafeArea(bottom: false, child: t.inRoom ? _live(t) : _lobby(t)),
          Positioned.fill(child: FloatingReactions(key: _fx)),
        ]),
      ),
    );
  }

  // ───────────────────────── Lobby ─────────────────────────

  Future<void> _joinSheet(TogetherService t,{String? scanned}) async {
    final raw = scanned ?? await AppleSheet.show<String>(
      context,
      initial: 0.48,
      builder: (_, scroll) => _HubJoinSheet(scroll: scroll),
    );
    if (!mounted || raw == null || raw.isEmpty || t.inRoom || _busy) return;
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    final link = uri == null ? null : parseRoomLink(uri);
    String extracted = link?.code ?? '';
    String? extractedToken = link?.token;
    if (extracted.isEmpty && uri != null) {
      final qCode = (uri.queryParameters['code'] ?? '').toUpperCase();
      if (RegExp(r'^[A-Z0-9]{6}$').hasMatch(qCode)) {
        extracted = qCode;
      } else {
        for (final s in uri.pathSegments) {
          if (RegExp(r'^[A-Z0-9]{6}$').hasMatch(s.toUpperCase())) {
            extracted = s.toUpperCase();
            break;
          }
        }
      }
      extractedToken ??= uri.queryParameters['t'] ?? uri.queryParameters['invite'];
    }
    _joinCtrl.text = extracted.isNotEmpty ? extracted : trimmed.toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(_joinCtrl.text)) { appleToast(context, 'Enter a valid room code or invitation link.'); return; }
    if (await showTogetherJoinPreview(context, t, _joinCtrl.text) && mounted && !t.inRoom) {
      await _join(t, inviteToken: extractedToken);
    }
  }

  Future<void> _openDestination(String title) async {
    final t = context.read<TogetherService>();
    final isInvitations = title == 'Invitations';
    final discoveryUI = title == 'Discover Rooms' || title == 'Social' ||
        title == 'Scheduled Parties' || isInvitations;
    if (isInvitations) {
      _invitationInbox.bindAccount(context.read<AuthState>().user?.id ?? 'guest');
      _invitationPageOpen = true;
    }
    try {
      await Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => TogetherDestination(
          title: title,
          onJoin: (code) => _joinFromLobby(t, code, discoveryUI: discoveryUI),
          invitationSession: isInvitations ? _invitationInbox : null,
          onJoinInvitation: isInvitations
            ? (code, token) => _joinFromLobby(t, code, inviteToken: token, discoveryUI: true)
            : null,
        ),
      ));
    } finally {
      if (isInvitations) {
        _invitationPageOpen = false;
        if (mounted) setState(() {});
      }
    }
  }

  Future<bool> _joinFromLobby(TogetherService t, String code,
      {bool discoveryUI = false, String? inviteToken}) async {
    if (!mounted || _busy || t.inRoom) return false;
    _joinCtrl.text = code.trim().toUpperCase();
    await _join(t, discoveryUI: discoveryUI, inviteToken: inviteToken);
    return t.inRoom && (!discoveryUI || t.roomCode == code.trim().toUpperCase());
  }

  Future<void> _openRoomHistory() async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => const RoomInsightsScreen(),
    ));
  }

  Widget _lobby(TogetherService t) {
    return _RoomTogetherHub(
      service: t,
      busy: _busy,
      hasRoomInvitations: _invitationInbox.hasPendingRooms(context.read<AuthState>().user?.id ?? 'guest'),
      onBack: () => Navigator.of(context).pop(),
      onCreate: () => _create(t),
      onJoin: () => _joinSheet(t),
      onScan: () async {
        final raw = await scanTogetherCode(context);
        if (mounted && raw != null) {
          await _joinSheet(t, scanned: raw.isEmpty ? null : raw);
        }
      },
      onJoinCode: (code) => _joinFromLobby(t, code),
      openDestination: _openDestination,
      openHistory: _openRoomHistory,
    );
  }

  // ───────────────────────── Live room ─────────────────────────

  Widget _live(TogetherService t) {
    final player = context.read<PlayerState>();
    final cfg = t.roomConfig;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Column(children: [
      _topBar(t, cfg),
      Expanded(
        child: CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
          controller: _scroll,
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 4), child: _presence(t))),
            SliverToBoxAdapter(child: _nowPlaying(t, player)),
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
                                RoomPillButton(
                                  label: 'A',
                                  compact: true,
                                  onTap: () async {
                                    await t.apiCall('POST', '/v2/rooms/${t.roomCode}/battles/vote', {'side': 'A'});
                                    unawaited(_loadVotes());
                                  },
                                ),
                                const SizedBox(width: 4),
                                RoomPillButton(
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Row(children: [
                  Expanded(child: RoomTabs(
                    labels: const ['Queue', 'Lyrics', 'Chat'],
                    index: _tab,
                    onChanged: (i) {
                      if (_tab == i) return;
                      if (i != 2) FocusScope.of(context).unfocus();
                      setState(() => _tab = i);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted || !_scroll.hasClients || _tab != i) return;
                        final target = i == 2 ? _scroll.position.maxScrollExtent : 0.0;
                        if (MediaQuery.disableAnimationsOf(context)) {
                          _scroll.jumpTo(target);
                        } else {
                          _scroll.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
                        }
                      });
                    },
                  )),
                  if (_tab == 1) ...[
                    const SizedBox(width: 6),
                    RoomRoundButton(
                      icon: CupertinoIcons.arrow_up_left_arrow_down_right,
                      tooltip: 'Fullscreen lyrics',
                      onTap: t.currentTrack != null
                          ? () => _openRoomExpandedLyrics(t)
                          : null,
                    ),
                  ],
                ]),
              ),
            ),
            _RoomTabEntrance(key: ValueKey(_tab), slivers: _tabSlivers(t)),
            SliverToBoxAdapter(child: SizedBox(height: _tab == 2 ? 12 : bottom + 40)),
          ],
        ),
      ),
      AnimatedSize(
        duration: roomMotion(context, 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: _tab == 2 ? _composer(t, bottom) : const SizedBox(width: double.infinity),
      ),
    ]);
  }

  Widget _topBar(TogetherService t, RoomConfig? cfg) {
    final title = (cfg?.name.isNotEmpty ?? false) ? cfg!.name : 'WePlay';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        RoomRoundButton(icon: CupertinoIcons.chevron_down, hitSize: 44,
          onTap: () => Navigator.of(context).pop(), tooltip: 'Minimise'),
        const SizedBox(width: 8),
        Expanded(child: Row(children: [
          Semantics(label: t.syncHealth == SyncHealth.disconnected ? 'Reconnecting' : 'Room sync: ${t.syncHealth.name}',
            child: _SyncDot(health: t.syncHealth)),
          const SizedBox(width: 7),
          Expanded(child: RoomMarquee(title, style: roomText(19, weight: FontWeight.w700),
            velocity: 28, gap: 32, fadeEdge: 9)),
        ])),
        const SizedBox(width: 5),
        RoomRoundButton(icon: CupertinoIcons.person_badge_plus, hitSize: 44,
          onTap: t.can(RoomPermission.invite) ? () => showInvitationSheet(context) : null, tooltip: 'Invite'),
        IconPressRipple(
          child: RoomRoundButton(icon: CupertinoIcons.ellipsis_vertical, hitSize: 44,
            onTap: () => showRoomMenu(context), tooltip: 'Room menu'),
        ),
      ]),
    );
  }

  Widget _nowPlaying(TogetherService t, PlayerState player) {
    final cur = t.currentTrack;
    final canPlay = t.can(RoomPermission.playback) && t.syncHealth != SyncHealth.disconnected;
    final typing = _tab == 2 && MediaQuery.viewInsetsOf(context).bottom > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF302B38), Color(0xFF1B1B21)]),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .07)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: AnimatedSize(duration: roomMotion(context, 250), curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter, child: Column(children: [
              Row(children: [
                AnimatedSwitcher(duration: roomMotion(context, 200),
                  child: _Artwork(key: ValueKey(cur?.coverUrl ?? ''), url: cur?.coverUrl ?? '', size: typing ? 52 : 72)),
                const SizedBox(width: 11),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  RoomMarquee(cur?.title ?? 'Nothing playing', style: roomText(17, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(cur?.artist ?? 'Waiting for a song', style: roomText(13, color: AT.label2),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
                if (cur != null) ...[
                  const SizedBox(width: 4),
                  Selector<PlayerState, bool>(
                    selector: (_, p) => p.isLoved(cur),
                    builder: (_, loved, _) => Semantics(
                      button: true,
                      selected: loved,
                      label: loved ? 'Remove favourite' : 'Favourite',
                      child: Tooltip(
                        message: loved ? 'Remove favourite' : 'Favourite',
                        child: IconPressRipple(
                          child: SpringPressable(
                            pressedScale: .88,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              player.toggleFavorite(cur);
                            },
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Center(
                                child: Icon(
                                  loved ? SFIcons.sf_star_fill : SFIcons.sf_star,
                                  size: 19,
                                  color: loved
                                      ? AppColors.accent
                                      : Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
              if (!typing) ...[
                const SizedBox(height: 2),
                RepaintBoundary(
                  child: ScrubberSlider(
                    key: ValueKey(cur?.id ?? ''),
                    positionNotifier: player.roomPositionNotifier,
                    duration: Duration(seconds: cur?.durationSeconds ?? 0),
                    referenceStyle: true,
                    compact: true,
                    enabled: canPlay && cur != null,
                    activeColor: Colors.white.withValues(alpha: 0.68),
                    trackColor: Colors.white.withValues(alpha: 0.22),
                    timeColor: Colors.white.withValues(alpha: 0.50),
                    onSeek: (pos) => t.hostSeek(pos.inMilliseconds / 1000.0),
                  ),
                ),
              ],
              _controls(t, cur, canPlay),
            ]),
          ),
        ),
      ),
    );
  }

  void _trackActions(TogetherService t, Track track, {TogetherQueueItem? occurrence}) {
    final player = context.read<PlayerState>();
    final canRemove = occurrence != null && t.syncHealth != SyncHealth.disconnected && (t.can(RoomPermission.queueManage) || occurrence.addedByUserId == t.myUserId);
    ZenDropdown.show<void>(context: context, title: track.title, subtitle: track.artist, items: [
      ZenDropdownItem(title: player.isLoved(track) ? 'Remove favourite' : 'Favourite', icon: player.isLoved(track) ? SFIcons.sf_star_fill : SFIcons.sf_star, onTap: () => player.toggleFavorite(track)),
      if (canRemove) ZenDropdownItem(title: 'Remove from queue', icon: CupertinoIcons.trash, isDestructive: true, onTap: () => t.removeFromQueue(occurrence.id)),
    ]);
  }

  void _queueManagement(TogetherService t) {
    final canManage = t.can(RoomPermission.queueManage) && t.syncHealth != SyncHealth.disconnected;
    ZenDropdown.show<void>(context: context, title: 'Manage Queue', items: [
      ZenDropdownItem(title: 'Song Requests', icon: CupertinoIcons.music_note_list,
        subtitle: '${t.pendingRequestCount} pending', onTap: () => showRequestsSheet(context)),
      ZenDropdownItem(title: 'Song History', icon: CupertinoIcons.clock, onTap: () => _showSongHistory(t)),
      ZenDropdownItem(title: 'Group Blend', icon: CupertinoIcons.sparkles, onTap: () => _openGroupBlend(t)),
      ZenDropdownItem(title: 'Export Playlist', icon: CupertinoIcons.square_stack_3d_up,
        subtitle: 'Save observed played tracks privately', onTap: () => _exportSharedPlaylist(t)),
      if (canManage)
        const ZenDropdownItem(title: 'Reorder Queue', subtitle: 'Hold a track to reorder', icon: CupertinoIcons.line_horizontal_3),
      if (canManage && t.queue.isNotEmpty)
        ZenDropdownItem(title: 'Clear Upcoming', icon: CupertinoIcons.trash, isDestructive: true,
          onTap: () async {
            final ids = t.queue.map((item) => item.id).toList();
            final ok = await ZenDropdown.showConfirmSheet(context: context,
              title: 'Clear Upcoming?', confirmLabel: 'Clear',
              message: 'The current track, history and pending requests stay intact.');
            if (ok && mounted && t.can(RoomPermission.queueManage) && t.syncHealth != SyncHealth.disconnected) {
              for (final id in ids) {
                t.removeFromQueue(id);
              }
            }
          }),
    ]);
  }

  void _openGroupBlend(TogetherService t) {
    RoomSheet.show<void>(
      context,
      initial: 0.78,
      builder: (ctx, sc) => _GroupBlendSheet(scroll: sc, together: t),
    );
  }

  void _showSongHistory(TogetherService t) {
    final played = _observedTracks(t).reversed.toList();
    RoomSheet.show<void>(
      context,
      initial: 0.62,
      builder: (ctx, sc) => ListView(
        controller: sc,
        children: [
          RoomSheetHeader(title: 'Song History', subtitle: 'Since you opened this room', onClose: () => Navigator.pop(ctx)),
          if (played.isEmpty)
            const _Empty(
              icon: CupertinoIcons.clock,
              title: 'No songs played yet',
              subtitle: 'Songs observed playing while this room is open appear here.',
            )
          else
            GroupedSection(
              children: [
                for (final tr in played)
                  AppleRow(
                    leading: _Artwork(url: tr.coverUrl, size: 42),
                    title: tr.title,
                    subtitle: tr.artist,
                    trailing: IconPressRipple(
                      child: IconButton(
                        style: IconButton.styleFrom(overlayColor: Colors.transparent),
                        icon: const Icon(CupertinoIcons.ellipsis_vertical, size: 18, color: AT.label2),
                        onPressed: () => _trackActions(t, tr),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  void _exportSharedPlaylist(TogetherService t) {
    final tracks = _observedTracks(t);
    if (tracks.isEmpty) {
      appleToast(context, 'No tracks in this session yet');
      return;
    }
    final name = '${t.roomConfig?.name.isNotEmpty == true ? t.roomConfig!.name : 'WePlay'} Mix';
    LibraryStore.instance.importPlaylist(name, tracks);
    appleToast(context, 'Saved "$name" to Playlists', icon: CupertinoIcons.checkmark_circle_fill);
  }

  Widget _controls(TogetherService t, Track? cur, bool canPlay) {
    final connected = t.syncHealth != SyncHealth.disconnected;
    return Row(children: [
      RoomRoundButton(icon: CupertinoIcons.slider_horizontal_3, tooltip: 'Audio Mixer', hitSize: 44,
        onTap: () => showVoiceMixer(context, _voice, t, context.read<PlayerState>())),
      Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (canPlay) ...[
          Semantics(
            button: true,
            enabled: cur != null,
            label: 'Restart song',
            child: Tooltip(
              message: 'Restart song',
              child: SpringPressable(
                pressedScale: .88,
                onTap: cur == null ? null : () => t.hostSeek(0),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      CupertinoIcons.backward_fill,
                      size: 26,
                      color: Colors.white.withValues(alpha: cur == null ? .38 : 1),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          _PlayPause(playing: t.isPlaying, enabled: cur != null, onTap: () {
            final pos = context.read<PlayerState>().livePosition.inMilliseconds / 1000.0;
            if (t.isPlaying) { t.hostPause(pos); } else if (cur != null) { t.hostPlay(cur, pos); }
          }, onDenied: () {}),
          const SizedBox(width: 12),
          Semantics(
            button: true,
            label: 'Next',
            child: Tooltip(
              message: 'Next',
              child: SpringPressable(
                pressedScale: .88,
                onTap: t.hostSkipNext,
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      CupertinoIcons.forward_fill,
                      size: 26,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ] else Flexible(child: RoomPillButton(
          label: 'Vote to skip ${t.skipVotes.length}/${t.skipVotesNeeded}', compact: true,
          style: PillStyle.tinted, onTap: connected ? t.voteSkip : null)),
      ])),
      ListenableBuilder(listenable: _voice, builder: (_, _) => RoomRoundButton(
        icon: _voice.mic ? CupertinoIcons.mic_fill : CupertinoIcons.mic_slash,
        hitSize: 44, filled: _voice.mic, color: _voice.mic ? AppColors.accent : AT.label,
        tooltip: _voice.busy ? 'Connecting voice' : !_voice.connected ? 'Connect voice'
          : !_voice.canSpeak ? 'Microphone unavailable' : _voice.mic ? 'Mute microphone' : 'Unmute microphone',
        onTap: _voice.busy ? null : _voice.connected
          ? (_voice.canSpeak ? _voice.toggleMic : null)
          : () async {
            await _voice.connect(t, player: _player, selfUserId: t.myUserId, enableMic: true);
            if (mounted && _voice.error.isNotEmpty) appleToast(context, _voice.error);
          },
      )),
    ]);
  }

  List<TogetherMember> _speakerOrder(TogetherService t) {
    final active = _voice.speakers.toSet();
    final peers = _voice.peers.map((p) => p.identity).toSet();
    int rank(TogetherMember m) => active.contains(m.userId) ? 0 :
      (peers.contains(m.userId) || (_voice.connected && m.userId == t.myUserId)) ? 1 :
      m.online ? 2 : 3;
    return [
      for (var r = 0; r < 4; r++) ...t.members.where((m) => rank(m) == r),
    ];
  }

  Widget _memberAvatar(TogetherService t, TogetherMember m, {double size = 46}) =>
    RoomProfile(name: m.username, url: m.avatar, size: size,
      speaking: _voice.speakers.contains(m.userId),
      micOff: (m.userId == t.myUserId && _voice.connected && !_voice.mic)
        || _voice.muted.contains(m.userId));

  Widget _presence(TogetherService t) => ListenableBuilder(listenable: _voice, builder: (_, _) =>
    LayoutBuilder(builder: (_, constraints) {
      final limit = constraints.maxWidth >= 340 ? 5 : 4;
      final shown = _speakerOrder(t).take(limit).toList();
      if (shown.isEmpty) return const SizedBox.shrink();
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final m in shown)
          Expanded(child: Semantics(button: true, label: '${m.username}${_voice.speakers.contains(m.userId) ? ", speaking" : ""}',
            child: SpringPressable(pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .94,
              onTap: () => showMemberSheet(context, m), child: Column(mainAxisSize: MainAxisSize.min, children: [
                _memberAvatar(t, m, size: constraints.maxWidth < 300 ? 39 : 46),
                const SizedBox(height: 5),
                Text(m.userId == t.myUserId ? 'You' : m.username,
                  style: roomText(11, color: AT.label2), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          )),
        Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
          RoomRoundButton(icon: CupertinoIcons.person_2, size: constraints.maxWidth < 300 ? 39 : 46,
            iconSize: 20, onTap: () => _showPeople(t), tooltip: 'View all members'),
          const SizedBox(height: 5),
          Text('All ${t.memberCount}', style: roomText(11, color: AT.label2), maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
      ]);
    }));

  void _showPeople(TogetherService t) {
    RoomSheet.show<void>(context, initial: .72, builder: (ctx, scroll) =>
      ListenableBuilder(listenable: t, builder: (_, _) =>
        ListenableBuilder(listenable: _voice, builder: (_, _) {
          final members = _speakerOrder(t);
          final speakers = members.where((m) => _voice.speakers.contains(m.userId)).toList();
          final others = members.where((m) => !_voice.speakers.contains(m.userId)).toList();
          Widget row(TogetherMember m) => AppleRow(
            leading: _memberAvatar(t, m, size: 42),
            title: m.userId == t.myUserId ? '${m.username} (You)' : m.username,
            subtitle: _voice.speakers.contains(m.userId) ? 'Speaking'
              : _voice.muted.contains(m.userId) ? 'Muted for you'
              : !m.online ? 'Offline' : _voice.peers.any((p) => p.identity == m.userId)
                || (m.userId == t.myUserId && _voice.connected) ? 'In voice' : 'In room',
            trailing: RolePill(RoomRole.parse(m.role)), chevron: true,
            onTap: () => showMemberSheet(ctx, m));
          return Column(children: [
            RoomSheetHeader(title: 'People · ${t.memberCount}', onClose: () => Navigator.pop(ctx)),
            Expanded(child: ListView(controller: scroll, children: [
              if (speakers.isNotEmpty) GroupedSection(title: 'Speaking now', children: speakers.map(row).toList()),
              if (others.isNotEmpty) GroupedSection(title: speakers.isEmpty ? null : 'In room', children: others.map(row).toList()),
              if (t.can(RoomPermission.invite)) Padding(padding: const EdgeInsets.all(16),
                child: RoomPillButton(label: 'Invite', icon: CupertinoIcons.person_badge_plus,
                  expand: true, onTap: () => showInvitationSheet(ctx))),
            ])),
          ]);
        })));
  }

  // ───────────────────────── Tabs ─────────────────────────

  void _openRoomExpandedLyrics(TogetherService t) {
    final canPlay =
        t.can(RoomPermission.playback) && t.syncHealth != SyncHealth.disconnected;
    Navigator.of(context, rootNavigator: true).push(
      CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fill(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 52),
                    child: LyricsSheet(
                      roomMode: true,
                      open: true,
                      bottomControlsInset:
                          MediaQuery.paddingOf(ctx).bottom + 16,
                      onRoomSeek: canPlay && t.currentTrack != null
                          ? (pos) => t.hostSeek(pos.inMilliseconds / 1000.0)
                          : null,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: MediaQuery.paddingOf(ctx).top + 8,
                right: 16,
                child: RoomRoundButton(
                  icon: CupertinoIcons.arrow_down_right_arrow_up_left,
                  tooltip: 'Collapse lyrics',
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _tabSlivers(TogetherService t) {
    switch (_tab) {
      case 0:
        return _queue(t);
      case 1:
        final cur = t.currentTrack;
        if (cur == null) {
          return const [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('Nothing playing', style: AT.footnote),
              ),
            ),
          ];
        }
        final canPlay = t.can(RoomPermission.playback) &&
            t.syncHealth != SyncHealth.disconnected;
        return [
          SliverFillRemaining(
            hasScrollBody: true,
            child: LyricsSheet(
              roomMode: true,
              open: true,
              bottomControlsInset: MediaQuery.paddingOf(context).bottom + 16,
              onRoomSeek: canPlay
                  ? (pos) => t.hostSeek(pos.inMilliseconds / 1000.0)
                  : null,
            ),
          ),
        ];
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
          padding: const EdgeInsets.fromLTRB(18, 4, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        'Up Next',
                        style: roomText(22, weight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${items.length}',
                      style: roomText(14, color: AT.label2, weight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              if (t.can(RoomPermission.queueEdit)) ...[
                RoomPillButton(
                  label: 'Add',
                  icon: CupertinoIcons.plus,
                  compact: true,
                  style: PillStyle.filled,
                  onTap: t.syncHealth == SyncHealth.disconnected
                      ? null
                      : () => _openAdd(t),
                ),
                const SizedBox(width: 8),
              ],
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconPressRipple(
                    child: RoomRoundButton(
                      icon: CupertinoIcons.ellipsis_vertical,
                      size: 38,
                      iconSize: 20,
                      tooltip: 'Manage queue',
                      onTap: () => _queueManagement(t),
                    ),
                  ),
                  if (t.pendingRequestCount > 0)
                    Positioned(
                      right: 1,
                      top: 1,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppColors.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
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
                // The service removes on server echo. Never leave a dismissed
                // Dismissible mounted while the acknowledgement is pending.
                confirmDismiss: (_) async {
                  if (!t.inRoom || t.syncHealth == SyncHealth.disconnected ||
                      !(t.can(RoomPermission.queueManage) || it.addedByUserId == t.myUserId)) return false;
                  HapticFeedback.mediumImpact();
                  t.removeFromQueue(it.id);
                  return false;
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

  void _showReactions(TogetherService t) {
    RoomSheet.show<void>(context, initial: .30, builder: (ctx, scroll) => ListView(
      controller: scroll, children: [
        RoomSheetHeader(title: 'React', onClose: () => Navigator.pop(ctx)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(alignment: WrapAlignment.spaceEvenly, spacing: 12, runSpacing: 10,
            children: [for (final emoji in t.reactions.keys)
              SpringPressable(onTap: () { if (t.inRoom && t.syncHealth != SyncHealth.disconnected) t.sendReaction(emoji); Navigator.pop(ctx); },
                child: Container(width: 54, height: 54, alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AT.fillStrong, shape: BoxShape.circle),
                  child: Text(emoji, style: const TextStyle(fontSize: 27))))])),
      ],
    ));
  }

  Widget _composer(TogetherService t, double bottomInset) {
    return AppleBlur(
      borderRadius: BorderRadius.zero,
      tint: const Color(0xCC000000),
      border: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 6, 12, math.max(8, bottomInset)),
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
          RoomRoundButton(icon: CupertinoIcons.smiley, tooltip: 'React', hitSize: 44,
            onTap: t.syncHealth == SyncHealth.disconnected ? null : () => _showReactions(t)),
          const SizedBox(width: 5),
          Expanded(
            child: CupertinoTextField(
              controller: _chatCtrl,
              placeholder: 'Message',
              placeholderStyle: AT.callout.copyWith(color: AT.label3),
              style: AT.callout,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(t),
              maxLength: 500,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(AT.rPill)),
            ),
          ),
          const SizedBox(width: 10),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _chatCtrl,
            builder: (_, v, _) => RoomRoundButton(icon: CupertinoIcons.arrow_up, filled: true, color: RoomThemeScope.accentOf(context), size: 40, onTap: v.text.trim().isEmpty ? null : () => _send(t)),
          ),
        ]),
        ]),
      ),
    );
  }
}

// ═══════════════════════════ Pieces ═══════════════════════════

// ─────────────────────── Room Together Hub (P01 · Essentials) ───────────────────────
//
// Keep the real TogetherService and existing routes/sheets. This is deliberately
// local to the lobby: the live player, queue, chat, lyrics and voice UI below are
// not part of this redesign. No sample rooms, fake invitations or demo states.
typedef _HubJson = Map<String, dynamic>;

TextStyle _hubText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.textPrimary,
  bool display = false,
  double spacing = -0.15,
}) => TextStyle(
  fontFamily: display ? AppTypography.fontDisplay : AppTypography.fontPro,
  fontFamilyFallback: const [
    'Tamil Sangam MN',
    'Catamaran',
    ...AppTypography.fontFamilyFallback,
  ],
  fontSize: size,
  fontWeight: weight,
  letterSpacing: spacing,
  color: color,
  height: 1.22,
);

String _hubString(_HubJson? row, String key, [String fallback = '']) {
  final value = row?[key]?.toString().trim();
  return value == null || value.isEmpty ? fallback : value;
}

List<_HubJson> _hubRows(dynamic value) => value is List
    ? value.whereType<Map>().map((r) => Map<String, dynamic>.from(r)).toList()
    : <_HubJson>[];

String _hubPerson(_HubJson person) => _hubString(
  person, 'displayName', _hubString(person, 'name', _hubString(person, 'username', 'Listener')),
);

String _hubRoomMode(_HubJson room) =>
    _hubString(room, 'mode').toLowerCase() == 'dj' ? 'DJ' : 'Jam';

String _hubRoomCode(_HubJson room) => _hubString(room, 'code').toUpperCase();

String _hubFriendsLine(_HubJson room) {
  final friends = _hubRows(room['friends']);
  final host = _hubString(room, 'hostName');
  final names = friends.isNotEmpty
      ? friends.take(2).map(_hubPerson).join(' & ')
      : host;
  return [if (names.isNotEmpty) names, _hubRoomMode(room)].join(' · ');
}

String _hubRoomSubtitle(_HubJson room) {
  final count = _hubString(room, 'count');
  return [_hubRoomMode(room), if (count.isNotEmpty) '$count listening'].join(' · ');
}

List<_HubJson> _hubUniqueRooms(Iterable<_HubJson> rooms) {
  final seen = <String>{};
  return [
    for (final room in rooms)
      if (_hubRoomCode(room).isNotEmpty && seen.add(_hubRoomCode(room))) room,
  ];
}

class _RoomTogetherHub extends StatefulWidget {
  const _RoomTogetherHub({
    required this.service,
    required this.busy,
    required this.hasRoomInvitations,
    required this.onBack,
    required this.onCreate,
    required this.onJoin,
    required this.onScan,
    required this.onJoinCode,
    required this.openDestination,
    required this.openHistory,
  });

  final TogetherService service;
  final bool busy, hasRoomInvitations;
  final VoidCallback onBack;
  final Future<void> Function() onCreate, onJoin, onScan;
  final Future<bool> Function(String) onJoinCode;
  final Future<void> Function(String) openDestination;
  final Future<void> Function() openHistory;

  @override
  State<_RoomTogetherHub> createState() => _RoomTogetherHubState();
}

class _RoomTogetherHubState extends State<_RoomTogetherHub> {
  late Future<List<_HubJson?>> _data;
  List<_HubJson?>? _cached;
  bool _loading = true;
  bool _openingRoom = false;
  bool _openingDestination = false;
  String? _action;

  bool get _disabled =>
      widget.busy || _openingRoom || _openingDestination || _action != null;
  bool get _hasInvitations {
    if (widget.hasRoomInvitations) return true;
    final data = _cached;
    if (data == null) return false;
    return _hubRows(data[3]?['requests']).isNotEmpty ||
        _hubRows(data[2]?['parties']).any((p) => p['rsvp'] == 'PENDING');
  }

  @override
  void initState() {
    super.initState();
    _data = _fetch();
    unawaited(_remember(_data));
  }

  @override
  void didUpdateWidget(covariant _RoomTogetherHub oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _cached = null;
      _loading = true;
      _data = _fetch();
      unawaited(_remember(_data));
    }
  }

  // Independent requests: a failed shelf must not hide the healthy shelves.
  Future<_HubJson?> _fetchShelf(String path) async {
    try {
      return await widget.service.apiCall('GET', path);
    } catch (_) {
      return null;
    }
  }

  Future<List<_HubJson?>> _fetch() => Future.wait<_HubJson?>([
    _fetchShelf('/v2/discover?scope=friends'),
    _fetchShelf('/v2/discover?scope=all'),
    _fetchShelf('/v2/parties'),
    _fetchShelf('/v2/social'),
  ]);

  Future<void> _remember(Future<List<_HubJson?>> request) async {
    List<_HubJson?> result;
    try {
      result = await request;
    } catch (_) {
      result = const <_HubJson?>[null, null, null, null];
    }
    if (!mounted || !identical(request, _data)) return;
    final refreshFailed = result.every((row) => row == null) &&
        (_cached?.any((row) => row != null) ?? false);
    setState(() {
      // Keep a healthy shelf on transient refresh failure instead of flashing
      // back to an empty state. A first failure still shows the retry state.
      final previous = _cached;
      _cached = List<_HubJson?>.generate(
        result.length,
        (i) => result[i] ?? (previous == null ? null : previous[i]),
        growable: false,
      );
      _loading = false;
    });
    if (refreshFailed) {
      appleToast(context, 'Could not refresh rooms. Showing cached results.');
    }
  }

  Future<void> _refresh() async {
    if (_loading || !mounted) return;
    setState(() {
      _loading = true;
      _data = _fetch();
    });
    await _remember(_data);
  }

  Future<void> _open(String title) async {
    if (_disabled) return;
    setState(() => _openingDestination = true);
    try {
      await widget.openDestination(title);
    } catch (_) {
      if (mounted) appleToast(context, 'Could not open $title. Try again.');
    } finally {
      if (mounted) {
        setState(() => _openingDestination = false);
        if (!widget.service.inRoom) unawaited(_refresh());
      }
    }
  }

  Future<void> _history() async {
    if (_disabled) return;
    setState(() => _openingDestination = true);
    try {
      await widget.openHistory();
    } catch (_) {
      if (mounted) appleToast(context, 'Could not open listening history.');
    } finally {
      if (mounted) setState(() => _openingDestination = false);
    }
  }

  Future<void> _runAction(String name, Future<void> Function() action) async {
    if (_disabled) return;
    setState(() => _action = name);
    try {
      await action();
    } catch (_) {
      if (mounted) appleToast(context, 'Could not complete that action. Try again.');
    } finally {
      if (mounted) setState(() => _action = null);
    }
  }

  Future<void> _previewAndJoin(_HubJson room) async {
    final code = _hubRoomCode(room);
    if (_disabled || code.isEmpty) return;
    setState(() => _openingRoom = true);
    try {
      final accepted = await showTogetherJoinPreview(context, widget.service, code);
      if (accepted && mounted) await widget.onJoinCode(code);
    } catch (_) {
      if (mounted) appleToast(context, 'Could not join this room. Try again.');
    } finally {
      if (mounted) setState(() => _openingRoom = false);
    }
  }

  VoidCallback? _destination(String title) =>
      _disabled ? null : () => unawaited(_open(title));

  @override
  Widget build(BuildContext context) {
    final busy = _disabled;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final contentState = _cached == null
        ? 'loading'
        : _cached!.every((row) => row == null)
            ? 'error'
            : 'ready';

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  RoomRoundButton(
                    icon: CupertinoIcons.chevron_left,
                    tooltip: 'Back',
                    hitSize: 44,
                    onTap: widget.onBack,
                  ),
                  const Spacer(),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      RoomRoundButton(
                        icon: CupertinoIcons.bell,
                        tooltip: 'Invitations',
                        hitSize: 44,
                        onTap: _destination('Invitations'),
                      ),
                      if (_hasInvitations)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  RoomRoundButton(
                    icon: CupertinoIcons.clock,
                    tooltip: 'History & Insights',
                    hitSize: 44,
                    onTap: busy ? null : () => unawaited(_history()),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'WePlay',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _hubText(
                  30,
                  weight: FontWeight.w700,
                  display: true,
                  spacing: -1.0,
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      CupertinoSliverRefreshControl(onRefresh: _refresh),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          20, 4, 20, MediaQuery.paddingOf(context).bottom + 36,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            // Glass pill actions matching Live Room & Zenify's AppleGlass style.
                            Row(children: [
                              Expanded(
                                child: RoomPillButton(
                                  label: 'Create Room',
                                  icon: CupertinoIcons.plus,
                                  style: PillStyle.filled,
                                  loading: widget.busy && _action == 'create',
                                  onTap: busy
                                      ? null
                                      : () => unawaited(_runAction('create', widget.onCreate)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: RoomPillButton(
                                  label: 'Join Room',
                                  icon: CupertinoIcons.person_2,
                                  style: PillStyle.filled,
                                  loading: widget.busy && _action == 'join',
                                  onTap: busy
                                      ? null
                                      : () => unawaited(_runAction('join', widget.onJoin)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              RoomRoundButton(
                                icon: CupertinoIcons.qrcode,
                                tooltip: 'Scan QR Code',
                                size: 44,
                                iconSize: 20,
                                onTap: busy
                                    ? null
                                    : () => unawaited(_runAction('scan', widget.onScan)),
                              ),
                            ]),
                            // Only transition when the initial state changes.
                            // Refreshes retain the same subtree, scroll position,
                            // and decoded artwork.
                            AnimatedSwitcher(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 320),
                          reverseDuration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 150),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.topCenter,
                            children: [
                              for (final child in previous)
                                IgnorePointer(child: child),
                              ?current,
                            ],
                          ),
                          transitionBuilder: (child, animation) {
                            final offset = Tween<Offset>(
                              begin: const Offset(0, 0.012),
                              end: Offset.zero,
                            ).animate(animation);
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(position: offset, child: child),
                            );
                          },
                          child: Column(
                            key: ValueKey(contentState),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _buildContent(context),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ],
              ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 36,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Colors.black, Colors.transparent],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context) {
    final data = _cached;
    if (_loading && data == null) {
      return [
        const SizedBox(height: 18),
        _hubSkeleton(130, 22),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _hubSkeleton(double.infinity, 105)),
          const SizedBox(width: 8),
          Expanded(child: _hubSkeleton(double.infinity, 105)),
        ]),
        const SizedBox(height: 18),
        _hubSkeleton(135, 22),
        const SizedBox(height: 10),
        _hubSkeleton(double.infinity, 180),
      ];
    }
    if (data == null || data.every((r) => r == null)) {
      return [
        const SizedBox(height: 32),
        _HubEmpty(
          icon: CupertinoIcons.wifi_slash,
          title: 'Couldn’t load rooms',
          subtitle: 'Check your connection and try again.',
          action: 'Retry',
          onTap: _loading ? null : () => unawaited(_refresh()),
        ),
      ];
    }

    final friendRooms = _hubUniqueRooms([
      ..._hubRows(data[0]?['friendRooms']),
      ..._hubRows(data[0]?['rooms']),
      ..._hubRows(data[1]?['friendRooms']),
      ..._hubRows(data[3]?['rooms']),
    ]).take(2).toList();
    final friendCodes = friendRooms.map(_hubRoomCode).toSet();
    final publicRooms = _hubUniqueRooms(_hubRows(data[1]?['rooms']));
    final otherRooms = publicRooms.where((r) => !friendCodes.contains(_hubRoomCode(r))).toList();
    final discoverRooms = otherRooms.take(3).toList();
    final parties = _hubRows(data[2]?['parties'])
        .where((p) => _hubString(p, 'status').toUpperCase() == 'UPCOMING' &&
            _hubString(p, 'rsvp').toUpperCase() != 'PENDING')
        .toList()
      ..sort((a, b) => _hubString(a, 'startsAt').compareTo(_hubString(b, 'startsAt')));
    final canOpenRoom = !_disabled;
    return [
      _HubSectionTitle(title: 'Friends are listening', onSeeAll: _destination('Social')),
      if (friendRooms.isEmpty)
        _HubNotice(
          label: data[0] == null && data[1] == null && data[3] == null
              ? 'Friends are unavailable'
              : 'No friends in live rooms',
        )
      else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _HubFriendCard(
              room: friendRooms.first,
              onTap: canOpenRoom ? () => unawaited(_previewAndJoin(friendRooms.first)) : null,
            )),
            if (friendRooms.length > 1) ...[
              const SizedBox(width: 8),
              Expanded(child: _HubFriendCard(
                room: friendRooms[1],
                onTap: canOpenRoom ? () => unawaited(_previewAndJoin(friendRooms[1])) : null,
              )),
            ],
          ],
        ),
      _HubSectionTitle(title: 'Discover rooms', onSeeAll: _destination('Discover Rooms')),
      if (discoverRooms.isEmpty)
        _HubNotice(
          label: data[1] == null
              ? 'Rooms are unavailable'
              : publicRooms.isEmpty
                  ? 'No active rooms yet'
                  : 'No other active rooms',
        )
      else
        _HubGroup(children: [
          for (final room in discoverRooms)
            _HubRoomRow(
              room: room,
              onTap: canOpenRoom ? () => unawaited(_previewAndJoin(room)) : null,
            ),
        ]),
      _HubSectionTitle(title: 'Upcoming party', onSeeAll: _destination('Scheduled Parties')),
      if (parties.isEmpty)
        _HubShortcut(
          leading: const _IosCalendarIcon(),
          title: 'Scheduled Parties',
          subtitle: 'Plan or view upcoming listening sessions',
          onTap: _destination('Scheduled Parties'),
        )
      else
        _HubPartyTile(party: parties.first, onTap: _destination('Scheduled Parties')),
      if (_loading)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Center(child: CupertinoActivityIndicator(radius: 8)),
        ),
    ];
  }

  Widget _hubSkeleton(double width, double height) => Container(
    width: width, height: height,
    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(12)),
  );
}

// The native-feeling join input uses the shared draggable AppleSheet.
// Validation of the actual room code, invitation token, preview and joining
// happens in the existing _joinSheet flow; only the UI is changed here.
class _HubJoinSheet extends StatefulWidget {
  const _HubJoinSheet({required this.scroll});
  final ScrollController scroll;

  @override
  State<_HubJoinSheet> createState() => _HubJoinSheetState();
}

class _HubJoinSheetState extends State<_HubJoinSheet> {
  final _input = TextEditingController();
  bool _submitted = false;

  void _submit() {
    final value = _input.text.trim();
    if (_submitted || value.isEmpty) return;
    _submitted = true;
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(value);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SheetHeader(
        title: 'Join Room',
        onClose: () => Navigator.of(context).pop(),
      ),
      Expanded(
        child: ListView(
          controller: widget.scroll,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.paddingOf(context).bottom + 20,
          ),
          children: [
            Text(
              'Enter a room code or invitation link.',
              style: _hubText(14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            CupertinoTextField(
              controller: _input,
              placeholder: 'Room code or link',
              placeholderStyle: _hubText(15, color: AppColors.textTertiary),
              style: _hubText(16, weight: FontWeight.w500),
              cursorColor: AppColors.accent,
              clearButtonMode: OverlayVisibilityMode.editing,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _submit(),
              prefix: const Padding(
                padding: EdgeInsets.only(left: 13),
                child: Icon(CupertinoIcons.link, size: 18, color: AppColors.textSecondary),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 15),
              decoration: BoxDecoration(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.hairline, width: 0.5),
              ),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _input,
              builder: (_, value, child) => RoomPillButton(
                label: 'Find Room',
                style: PillStyle.filled,
                expand: true,
                onTap: value.text.trim().isEmpty ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _HubSectionTitle extends StatelessWidget {
  const _HubSectionTitle({required this.title, required this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 9),
    child: Row(
      children: [
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: _hubText(20, weight: FontWeight.w700, display: true, spacing: -0.45))),
        const SizedBox(width: 8),
        SpringPressable(
          onTap: onSeeAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('See all', style: _hubText(12, weight: FontWeight.w600, color: AppColors.accent)),
              const SizedBox(width: 3),
              const Icon(CupertinoIcons.chevron_right, size: 12, color: AppColors.accent),
            ]),
          ),
        ),
      ],
    ),
  );
}

class _HubLabels extends StatelessWidget {
  const _HubLabels({required this.title, this.subtitle = '', this.titleSize = 14, this.subSize = 11.5});
  final String title, subtitle;
  final double titleSize, subSize;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: _hubText(titleSize, weight: FontWeight.w600)),
      if (subtitle.isNotEmpty) ...[
        const SizedBox(height: 3),
        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: _hubText(subSize, color: AppColors.textSecondary)),
      ],
    ],
  );
}

class _HubGroup extends StatelessWidget {
  const _HubGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: ColoredBox(
      color: AppColors.surface,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.only(left: 55),
              child: Divider(height: 1, thickness: 0.5, color: AppColors.hairline),
            ),
          children[i],
        ],
      ]),
    ),
  );
}

class _HubArtwork extends StatelessWidget {
  const _HubArtwork({required this.room, this.hero = false});
  final _HubJson room;
  final bool hero;

  static const _palettes = <List<Color>>[
    [Color(0xFF71536B), Color(0xFFAA6A79), Color(0xFF422D4D)],
    [Color(0xFF722E35), Color(0xFFC05357), Color(0xFF382034)],
    [Color(0xFF826B41), Color(0xFFA1915B), Color(0xFF3C4744)],
    [Color(0xFF526D78), Color(0xFF42475F), Color(0xFF24283D)],
    [Color(0xFF645184), Color(0xFF3B365B), Color(0xFF241B34)],
  ];

  @override
  Widget build(BuildContext context) {
    final name = _hubString(room, 'name', 'Room');
    final hash = name.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
    final palette = _palettes[hash % _palettes.length];
    final url = _hubString(room, 'coverUrl');
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: palette),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const CustomPaint(painter: _HubCoverTexture()),
          if (hero)
            Positioned(
              left: 9, right: 40, bottom: 8,
              child: Text(name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: _hubText(13, weight: FontWeight.w700, display: true, color: Colors.white)),
            )
          else
            const Center(child: Icon(CupertinoIcons.music_note, size: 20, color: Colors.white70)),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        if (url.startsWith('https://'))
          Image.network(
            url,
            fit: BoxFit.cover,
            cacheWidth: hero ? 512 : 132,
            filterQuality: FilterQuality.low,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        if (hero)
          DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black.withValues(alpha: 0.45)],
            )),
          ),
      ],
    );
  }
}

class _HubCoverTexture extends CustomPainter {
  const _HubCoverTexture();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final center = Offset(size.width * 0.76, size.height * 0.47);
    for (double radius = 11; radius < size.width + size.height; radius += 10) {
      canvas.drawOval(Rect.fromCenter(center: center, width: radius * 2.3, height: radius * 1.6), paint);
    }
  }
  @override
  bool shouldRepaint(covariant _HubCoverTexture oldDelegate) => false;
}

class _HubFriendCard extends StatelessWidget {
  const _HubFriendCard({required this.room, required this.onTap});
  final _HubJson room;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = _hubString(room, 'name', 'Room');
    final count = _hubString(room, 'count');
    return Semantics(
      button: true, enabled: onTap != null, label: 'Join $name',
      child: SpringPressable(
        onTap: onTap, pressedScale: 0.97,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: ColoredBox(
            color: AppColors.surface,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                height: 63,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _HubArtwork(room: room, hero: true),
                    if (count.isNotEmpty)
                      Positioned(
                        right: 6, top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: ShapeDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            shape: const StadiumBorder(),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const SizedBox.square(dimension: 6, child: DecoratedBox(
                              decoration: BoxDecoration(shape: BoxShape.circle, color: AT.green),
                            )),
                            const SizedBox(width: 4),
                            Text(count, style: _hubText(10, color: Colors.white, weight: FontWeight.w600)),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
                child: _HubLabels(title: name, subtitle: _hubFriendsLine(room), titleSize: 13, subSize: 11),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _HubRoomRow extends StatelessWidget {
  const _HubRoomRow({required this.room, required this.onTap});
  final _HubJson room;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = _hubString(room, 'name', 'Room');
    return Semantics(
      button: true, enabled: onTap != null, label: 'Join $name',
      child: SpringPressable(
        onTap: onTap, pressedScale: 0.985,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox.square(dimension: 43, child: _HubArtwork(room: room)),
            ),
            const SizedBox(width: 10),
            Expanded(child: _HubLabels(title: name, subtitle: _hubRoomSubtitle(room))),
            const SizedBox(width: 8),
            Container(
              height: 29, alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: ShapeDecoration(
                color: AppColors.accent.withValues(alpha: 0.09),
                shape: const StadiumBorder(),
              ),
              child: Text('Join', style: _hubText(12, color: AppColors.accent, weight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _HubPartyTile extends StatelessWidget {
  const _HubPartyTile({required this.party, required this.onTap});
  final _HubJson party;
  final VoidCallback? onTap;
  static const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.tryParse(_hubString(party, 'startsAt'))?.toLocal();
    final going = _hubRows(party['attendees']).length;
    final rsvp = _hubString(party, 'rsvp').toUpperCase();
    final date = dt == null
        ? 'Upcoming'
        : '${_days[dt.weekday - 1]}, ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(dt), alwaysUse24HourFormat: false)}';
    return _HubGroup(children: [
      SpringPressable(
        onTap: onTap, pressedScale: 0.985,
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(children: [
            Container(
              width: 48, height: 52, alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(10)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(dt == null ? '—' : _months[dt.month - 1],
                  style: _hubText(10, color: AppColors.accent, weight: FontWeight.w600, spacing: 0)),
                Text(dt?.day.toString() ?? '—',
                  style: _hubText(20, weight: FontWeight.w700, spacing: -0.6)),
              ]),
            ),
            const SizedBox(width: 11),
            Expanded(child: _HubLabels(
              title: _hubString(party, 'name', 'Party'),
              subtitle: [date, if (rsvp == 'ACCEPTED') 'Going' else if (going > 0) '$going going'].join(' · '),
              subSize: 11.5,
            )),
            const SizedBox(width: 5),
            const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textTertiary),
          ]),
        ),
      ),
    ]);
  }
}

class _IosCalendarIcon extends StatelessWidget {
  const _IosCalendarIcon();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
    return Container(
      width: 30,
      height: 30,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF242428),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 0.6,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            months[now.month - 1],
            style: const TextStyle(
              fontFamily: 'SF Pro',
              fontSize: 7.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFFFA2D48),
              height: 1.0,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '${now.day}',
            style: const TextStyle(
              fontFamily: 'SF Pro',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

class _HubShortcut extends StatelessWidget {
  const _HubShortcut({
    required this.leading,
    required this.title,
    this.subtitle = '',
    required this.onTap,
  });
  final Widget leading;
  final String title, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SpringPressable(
    onTap: onTap, pressedScale: 0.985,
    child: Container(
      constraints: const BoxConstraints(minHeight: 49),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: [
        leading,
        const SizedBox(width: 11),
        Expanded(child: _HubLabels(title: title, subtitle: subtitle, titleSize: 14.5)),
        const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textTertiary),
      ]),
    ),
  );
}

class _HubNotice extends StatelessWidget {
  const _HubNotice({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.centerLeft,
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
    child: Text(label, style: _hubText(13, color: AppColors.textSecondary)),
  );
}

class _HubEmpty extends StatelessWidget {
  const _HubEmpty({
    required this.icon, required this.title, required this.subtitle,
    required this.action, required this.onTap,
  });
  final IconData icon;
  final String title, subtitle, action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 30),
    child: Column(children: [
      Container(
        width: 51, height: 51, alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
        child: Icon(icon, size: 26, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 12),
      Text(title, textAlign: TextAlign.center, style: _hubText(19, weight: FontWeight.w700, display: true)),
      const SizedBox(height: 5),
      Text(subtitle, textAlign: TextAlign.center, style: _hubText(13, color: AppColors.textSecondary)),
      const SizedBox(height: 16),
      SizedBox(width: 144, child: RoomPillButton(label: action, onTap: onTap, style: PillStyle.filled)),
    ]),
  );
}

class _RoomTabEntrance extends StatefulWidget {
  const _RoomTabEntrance({super.key, required this.slivers});
  final List<Widget> slivers;
  @override
  State<_RoomTabEntrance> createState() => _RoomTabEntranceState();
}
class _RoomTabEntranceState extends State<_RoomTabEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 210));
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => SliverFadeTransition(
    opacity: _c.drive(CurveTween(curve: Curves.easeOutCubic)),
    sliver: SliverMainAxisGroup(slivers: widget.slivers),
  );
}

class _QItem {
  _QItem(this.item);
  final TogetherQueueItem item;
}

class _Artwork extends StatelessWidget {
  const _Artwork({super.key, required this.url, required this.size});
  final String url;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AT.surfaceHi, borderRadius: BorderRadius.circular(10)),
        child: url.isEmpty
            ? Icon(CupertinoIcons.music_note, size: size * .42, color: AT.label3)
            : Image.network(url, fit: BoxFit.cover, cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(), gaplessPlayback: true, errorBuilder: (_, _, _) => Icon(CupertinoIcons.music_note, size: size * .42, color: AT.label3)),
      );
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
    if (old.playing != widget.playing) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _c.value = widget.playing ? 1 : 0;
      } else {
        widget.playing ? _c.forward() : _c.reverse();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: SpringPressable(
        pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .88,
        onTap: widget.enabled ? widget.onTap : widget.onDenied,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: AnimatedSwitcher(
              duration: roomMotion(context, 160),
              child: Icon(
                widget.playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                key: ValueKey(widget.playing),
                size: 32,
                color: Colors.white,
              ),
            ),
          ),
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
    final details = Row(children: [
      Container(
        width: 44, height: 44, clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AT.surfaceHi, borderRadius: BorderRadius.circular(tr.isVideo ? 6 : AT.rSm)),
        child: tr.coverUrl.isNotEmpty ? Image.network(tr.coverUrl, fit: BoxFit.cover,
          cacheWidth: (44 * MediaQuery.devicePixelRatioOf(context)).round(), gaplessPlayback: true,
          errorBuilder: (_, _, _) => const Icon(CupertinoIcons.music_note, size: 20, color: AT.label3))
          : const Icon(CupertinoIcons.music_note, size: 20, color: AT.label3),
      ),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.title, style: roomText(15, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text('${tr.artist} · ${mine ? 'You' : item.addedByName}',
          style: roomText(12, color: AT.label2), maxLines: 1, overflow: TextOverflow.ellipsis),
      ])),
    ]);
    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(children: [
        Expanded(child: reorderable
          ? Semantics(hint: 'Hold to reorder', child: ReorderableDelayedDragStartListener(index: index, child: details))
          : details),
        const SizedBox(width: 8),
        Semantics(button: true, selected: voted, label: voted ? 'Remove vote' : 'Vote for song',
          child: SpringPressable(onTap: onVote,
            pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .94,
            child: AnimatedContainer(duration: roomMotion(context, 180),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(color: voted ? AppColors.accent.withValues(alpha: .16) : AT.fill,
                borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(CupertinoIcons.chevron_up, size: 12, color: voted ? AppColors.accent : AT.label2),
                if (voteCount != null) ...[const SizedBox(width: 4),
                  Text('$voteCount', style: roomText(12, color: voted ? AppColors.accent : AT.label2))],
              ]),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconPressRipple(
          child: RoomRoundButton(icon: CupertinoIcons.ellipsis_vertical, size: 32, iconSize: 16,
            onTap: onActions, tooltip: 'Song actions'),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg, required this.isMe, required this.showName, required this.accent, this.onLongPress});
  final TogetherChatMessage msg;
  final bool isMe;
  final bool showName;
  final Color accent;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width * 0.70;
    return Padding(
      padding: EdgeInsets.only(top: showName ? 10 : 2),
      child: Column(crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        if (showName && !isMe) Padding(padding: const EdgeInsets.only(bottom: 5),
          child: Row(children: [
            RoomProfile(name: msg.username, url: msg.avatar, size: 28),
            const SizedBox(width: 8),
            Expanded(child: Text(msg.username, style: roomText(13, color: AT.label2, weight: FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ])),
        GestureDetector(
          onLongPress: onLongPress,
          child: Container(
            constraints: BoxConstraints(maxWidth: maxW),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: isMe ? accent : AT.surfaceHi, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (_replyText(msg) != null) Container(margin: const EdgeInsets.only(bottom: 5), padding: const EdgeInsets.only(left: 8), decoration: const BoxDecoration(border: Border(left: BorderSide(color: Colors.white54, width: 2))), child: Text(_replyText(msg)!, maxLines: 2, overflow: TextOverflow.ellipsis, style: AT.footnote.copyWith(color: Colors.white70))),
              Text(msg.text, style: AT.callout.copyWith(fontSize: 16, height: 1.32, color: isMe && accent.computeLuminance() > 0.6 ? Colors.black : Colors.white)),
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
  List<Track> _songResults = [];
  List<SearchAlbumItem> _albumResults = [];
  List<SearchArtistItem> _artistResults = [];
  String? _drillTitle;
  List<Track> _drillTracks = [];
  bool _drillLoading = false;
  bool _searching = false;
  Timer? _debounce;
  int _req = 0;
  int _tabIdx = 0; // 0 Songs · 1 Favourites · 2 Playlists · 3 Albums · 4 Artists
  final Set<String> _added = {};
  final Map<String, Track> _selected = {};

  String _key(Track t) => '${t.title}|${t.artist}';

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  String get _placeholder => switch (_tabIdx) {
        1 => 'Search favourites',
        2 => 'Search playlists',
        3 => 'Search albums',
        4 => 'Search artists',
        _ => 'Search songs',
      };

  Future<void> _runSearch(String query) async {
    final my = ++_req;
    if (_tabIdx == 1 || _tabIdx == 2) {
      if (mounted) setState(() => _searching = false);
      return;
    }
    if (query.isEmpty) {
      if (mounted) {
        setState(() {
          _songResults = [];
          _albumResults = [];
          _artistResults = [];
          _searching = false;
        });
      }
      return;
    }
    setState(() => _searching = true);
    try {
      if (_tabIdx == 3) {
        final res = await SearchDataService.instance.search(
          query: query,
          filter: SearchFilter.albums,
        );
        if (!mounted || my != _req) return;
        setState(() => _albumResults = res.albums);
      } else if (_tabIdx == 4) {
        final res = await SearchDataService.instance.search(
          query: query,
          filter: SearchFilter.artists,
        );
        if (!mounted || my != _req) return;
        setState(() => _artistResults = res.artists);
      } else {
        final res = await SearchDataService.instance.search(
          query: query,
          filter: SearchFilter.songs,
        );
        if (!mounted || my != _req) return;
        final list = res.songs.map((s) => s.toTrack()).toList();
        if (list.isEmpty) {
          final fallback = await InnerTubeService.instance.search(query);
          if (mounted && my == _req) setState(() => _songResults = fallback);
        } else {
          setState(() => _songResults = list);
        }
      }
    } catch (_) {
      if (mounted && my == _req) appleToast(context, 'Search failed. Try again.');
    } finally {
      if (mounted && my == _req) setState(() => _searching = false);
    }
  }

  Future<void> _openPlaylist(UserPlaylist playlist) async {
    setState(() {
      _drillTitle = playlist.name;
      _drillTracks = LibraryStore.instance.playlistTracks(playlist);
      _drillLoading = false;
    });
  }

  Future<void> _openAlbum(SearchAlbumItem album) async {
    final browseId = (album.browseId ?? album.id).trim();
    if (browseId.isEmpty) return;
    setState(() {
      _drillTitle = album.title;
      _drillTracks = [];
      _drillLoading = true;
    });
    try {
      final res = await InnerTubeService.instance.getAlbum(
        browseId,
        albumTitle: album.title,
        artistName: album.subtitle,
      );
      if (!mounted) return;
      setState(() {
        _drillTracks = res?.tracks ?? const [];
        _drillLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _drillLoading = false);
        appleToast(context, 'Could not load album songs.');
      }
    }
  }

  Future<void> _openArtist(SearchArtistItem artist) async {
    final browseId = (artist.browseId ?? artist.id).trim();
    if (browseId.isEmpty) return;
    setState(() {
      _drillTitle = artist.title;
      _drillTracks = [];
      _drillLoading = true;
    });
    try {
      final channel = await InnerTubeService.instance.getArtistChannel(
        browseId,
        artistName: artist.title,
      );
      if (!mounted) return;
      final songs = (channel?['topSongs'] as List<dynamic>? ?? const [])
          .whereType<Track>()
          .toList();
      setState(() {
        _drillTracks = songs;
        _drillLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _drillLoading = false);
        appleToast(context, 'Could not load artist songs.');
      }
    }
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    final query = q.trim();
    if (_tabIdx == 1 || _tabIdx == 2) {
      setState(() {});
      return;
    }
    if (query.isEmpty) {
      ++_req;
      setState(() {
        _songResults = [];
        _albumResults = [];
        _artistResults = [];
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

  Widget _trackRow(
    Track tr,
    Set<String> queuedKeys,
    String? currentKey,
  ) {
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
            width: 44,
            height: 44,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AT.surfaceHi,
              borderRadius: BorderRadius.circular(AT.rSm),
            ),
            child: tr.coverUrl.isNotEmpty
                ? Image.network(
                    tr.coverUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 144,
                    errorBuilder: (_, _, _) => const SizedBox(),
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr.title,
                  style: AT.body.copyWith(fontSize: 16),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  tr.artist,
                  style: AT.footnote,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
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
            RoomRoundButton(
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
  }

  Widget _entityRow({
    required String title,
    required String subtitle,
    required String imageUrl,
    bool circular = false,
    required VoidCallback onTap,
  }) {
    return SpringPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AT.surfaceHi,
              borderRadius: BorderRadius.circular(circular ? 999 : AT.rSm),
            ),
            child: imageUrl.isNotEmpty
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 144,
                    errorBuilder: (_, _, _) => const SizedBox(),
                  )
                : Icon(
                    circular ? CupertinoIcons.person_fill : CupertinoIcons.music_albums,
                    color: AT.label2,
                    size: 20,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AT.body.copyWith(fontSize: 16),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: AT.footnote,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const Icon(CupertinoIcons.chevron_right, color: AT.label3, size: 16),
        ]),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    Set<String> queuedKeys,
    String? currentKey,
  ) {
    if (_drillTitle != null) {
      if (_drillLoading) {
        return const Center(child: CupertinoActivityIndicator());
      }
      if (_drillTracks.isEmpty) {
        return const Center(child: Text('No songs found', style: AT.subhead));
      }
      return ListView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
        controller: widget.scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: _drillTracks.length,
        itemBuilder: (_, i) => _trackRow(_drillTracks[i], queuedKeys, currentKey),
      );
    }

    final q = _ctrl.text.trim().toLowerCase();

    if (_tabIdx == 1) {
      final favs = LibraryStore.instance.likedTracks.where((t) {
        if (q.isEmpty) return true;
        return t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q);
      }).toList();
      if (favs.isEmpty) {
        return const Center(child: Text('No favourite songs yet', style: AT.subhead));
      }
      return ListView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
        controller: widget.scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: favs.length,
        itemBuilder: (_, i) => _trackRow(favs[i], queuedKeys, currentKey),
      );
    }

    if (_tabIdx == 2) {
      final playlists = LibraryStore.instance.playlists.where((p) {
        if (q.isEmpty) return true;
        return p.name.toLowerCase().contains(q);
      }).toList();
      if (playlists.isEmpty) {
        return const Center(child: Text('No playlists found', style: AT.subhead));
      }
      return ListView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
        controller: widget.scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: playlists.length,
        itemBuilder: (_, i) {
          final p = playlists[i];
          final pTracks = LibraryStore.instance.playlistTracks(p);
          final art = pTracks.isNotEmpty ? pTracks.first.coverUrl : '';
          return _entityRow(
            title: p.name,
            subtitle: '${pTracks.length} ${pTracks.length == 1 ? 'song' : 'songs'}',
            imageUrl: art,
            onTap: () => _openPlaylist(p),
          );
        },
      );
    }

    if (_searching &&
        ((_tabIdx == 0 && _songResults.isEmpty) ||
            (_tabIdx == 3 && _albumResults.isEmpty) ||
            (_tabIdx == 4 && _artistResults.isEmpty))) {
      return const Center(child: CupertinoActivityIndicator());
    }

    if (_tabIdx == 3) {
      if (_albumResults.isEmpty) {
        return Center(
          child: Text(
            q.isEmpty ? 'Search for albums to browse songs.' : 'No albums found',
            style: AT.subhead,
          ),
        );
      }
      return ListView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
        controller: widget.scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: _albumResults.length,
        itemBuilder: (_, i) {
          final a = _albumResults[i];
          return _entityRow(
            title: a.title,
            subtitle: a.subtitle,
            imageUrl: a.thumbnailUrl,
            onTap: () => _openAlbum(a),
          );
        },
      );
    }

    if (_tabIdx == 4) {
      if (_artistResults.isEmpty) {
        return Center(
          child: Text(
            q.isEmpty ? 'Search for artists to browse songs.' : 'No artists found',
            style: AT.subhead,
          ),
        );
      }
      return ListView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
        controller: widget.scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: _artistResults.length,
        itemBuilder: (_, i) {
          final a = _artistResults[i];
          return _entityRow(
            title: a.title,
            subtitle: a.subscriberText ?? a.subtitle,
            imageUrl: a.thumbnailUrl,
            circular: true,
            onTap: () => _openArtist(a),
          );
        },
      );
    }

    if (_songResults.isEmpty) {
      return Center(
        child: Text(
          q.isEmpty ? 'Search for songs to play together.' : 'No songs found',
          style: AT.subhead,
        ),
      );
    }
    return ListView.builder(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
      controller: widget.scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _songResults.length,
      itemBuilder: (_, i) => _trackRow(_songResults[i], queuedKeys, currentKey),
    );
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
      RoomSheetHeader(
        title: _drillTitle ?? (canDirect ? 'Add Music' : 'Request Music'),
        onClose: () => Navigator.pop(context),
      ),
      if (_drillTitle != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              RoomRoundButton(
                icon: CupertinoIcons.chevron_left,
                size: 34,
                iconSize: 16,
                tooltip: 'Back',
                onTap: () => setState(() {
                  _drillTitle = null;
                  _drillTracks = [];
                  _drillLoading = false;
                }),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _drillTitle!,
                  style: AT.subhead.copyWith(color: AT.label, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: ZenSearchField(
            controller: _ctrl,
            autofocus: _tabIdx == 0 || _tabIdx == 3 || _tabIdx == 4,
            placeholder: _placeholder,
            onChanged: _onChanged,
            onSubmitted: (v) => _runSearch(v.trim()),
            onClear: () => _onChanged(''),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              for (final (i, label) in const [
                'Songs',
                'Favourites',
                'Playlists',
                'Albums',
                'Artists',
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                SpringPressable(
                  onTap: () {
                    if (_tabIdx == i) return;
                    HapticFeedback.selectionClick();
                    setState(() => _tabIdx = i);
                    final q = _ctrl.text.trim();
                    if (q.isNotEmpty) _runSearch(q);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: _tabIdx == i
                          ? AppColors.accent.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _tabIdx == i
                            ? AppColors.accent.withValues(alpha: 0.6)
                            : Colors.white.withValues(alpha: 0.08),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      label,
                      style: roomText(
                        13,
                        weight: FontWeight.w600,
                        color: _tabIdx == i ? AppColors.accent : AT.label,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
      Expanded(
        child: _buildBody(context, queuedKeys, currentKey),
      ),
      if (_selected.isNotEmpty)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: RoomPillButton(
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
        RoomSheetHeader(title: 'Group Blend', onClose: () => Navigator.pop(context)),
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
                child: RoomPillButton(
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
              child: RoomPillButton(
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
