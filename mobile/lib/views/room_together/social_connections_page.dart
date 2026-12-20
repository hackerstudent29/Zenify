import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../services/together_service.dart';
import 'discover_rooms_page.dart' show openTogetherConnectionRoom;
import 'widgets/room_chrome.dart';

typedef _Json = Map<String, dynamic>;

const _background = Color(0xFF0C0C0E);
const _searchSurface = Color(0xFF1E1E22);
const _groupSurface = Color(0xFF29292E);

List<_Json> _maps(dynamic value) => value is List
    ? value.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
    : const [];
String _value(_Json data, String key) => data[key]?.toString().trim() ?? '';
String _personId(_Json p) => _value(p, 'id');
String _personName(_Json p) {
  for (final key in ['displayName', 'name', 'username']) {
    final value = _value(p, key);
    if (value.isNotEmpty) return value;
  }
  return 'Listener';
}
String _username(_Json p) {
  final name = _value(p, 'username');
  return name.isEmpty ? '' : name.startsWith('@') ? name : '@$name';
}
String _avatarUrl(_Json p) => _value(p, 'avatarUrl').isNotEmpty
    ? _value(p, 'avatarUrl') : _value(p, 'avatar');
String _roomCode(_Json room) => (_value(room, 'code').isNotEmpty
    ? _value(room, 'code') : _value(room, 'roomCode')).toUpperCase();
String _roomName(_Json room) =>
    _value(room, 'name').isNotEmpty ? _value(room, 'name') : 'Room';
String _mode(_Json room) => switch (_value(room, 'mode').toLowerCase()) {
  'dj' => 'DJ',
  'collab' || 'jam' => 'Jam',
  _ => '',
};
int? _count(_Json room) {
  final n = int.tryParse(_value(room, 'count'));
  return n != null && n >= 0 ? n : null;
}
String _roomSubtitle(_Json room) {
  final names = _maps(room['friends']).map(_personName).take(2).join(', ');
  return [names.isNotEmpty ? names : _value(room, 'hostName'), _mode(room)]
      .where((v) => v.isNotEmpty).join(' · ');
}

/// Page-local cache: never subscribes to playback/voice progress, and never
/// treats a failed fetch as an empty friends list.
class _SocialData extends ChangeNotifier {
  _SocialData(this.service);
  final TogetherService service;
  _Json? data;
  bool loading = true, failed = false, busy = false;
  bool _disposed = false;
  int _generation = 0;

  List<_Json> people(String key) => _maps(data?[key])
      .where((p) => _personId(p).isNotEmpty).toList(growable: false);
  List<_Json> get rooms {
    final byCode = <String, _Json>{};
    for (final r in _maps(data?['rooms'])) {
      final code = _roomCode(r);
      if (code.isNotEmpty) byCode[code] = r;
    }
    return byCode.values.toList(growable: false);
  }
  bool has(String key, String id) => id.isNotEmpty &&
      people(key).any((p) => _personId(p) == id);

  _Json latest(_Json original) {
    final id = _personId(original);
    var p = original;
    for (final key in ['followers', 'following', 'outgoing', 'requests', 'friends']) {
      for (final candidate in people(key)) {
        if (_personId(candidate) == id) p = {...p, ...candidate};
      }
    }
    return p;
  }

  _Json? roomFor(_Json p) {
    final id = _personId(p);
    if (!has('friends', id)) return null;
    final current = _roomCode(p);
    for (final r in rooms) {
      if (current.isNotEmpty && _roomCode(r) == current) return r;
      if (_value(r, 'hostId') == id) return r;
      final host = r['host'];
      if (host is Map && host['id']?.toString() == id) return r;
      if (_maps(r['friends']).any((f) =>
          _personId(f) == id || _value(f, 'userId') == id)) return r;
      final hostName = _value(r, 'hostName').toLowerCase();
      if (hostName.isNotEmpty && hostName != 'listener') {
        final matches = people('friends').where((f) =>
          _personName(f).toLowerCase() == hostName ||
          _value(f, 'username').toLowerCase() == hostName).toList();
        if (matches.length == 1 && _personId(matches.single) == id) return r;
      }
    }
    return null;
  }

  void _emit() { if (!_disposed) notifyListeners(); }

  Future<void> load() async {
    if (_disposed) return;
    final generation = ++_generation;
    loading = true;
    failed = false;
    _emit();
    _Json? response;
    try { response = await service.apiCall('GET', '/v2/social'); } catch (_) {}
    if (_disposed || generation != _generation) return;
    loading = false;
    failed = response == null;
    if (response != null) data = response;
    _emit();
  }

  Future<String?> change(String id, String action) async {
    if (_disposed || id.isEmpty) return 'User unavailable.';
    if (busy) return 'Please wait.';
    busy = true;
    _emit();
    _Json? response;
    try {
      response = await service.apiCall(
        'POST', '/v2/social/${Uri.encodeComponent(id)}/$action',
      );
    } catch (_) {}
    if (_disposed) return 'Page closed.';
    if (response == null) {
      busy = false;
      _emit();
      return 'Could not complete action. Try again.';
    }
    await load(); // The server, not demo state, decides the relationship.
    if (_disposed) return null;
    busy = false;
    _emit();
    return failed ? 'Action completed, but could not refresh.' : null;
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}

/// P05 - approved Connections layout.
class SocialConnectionsPage extends StatefulWidget {
  const SocialConnectionsPage({super.key, this.onJoin});
  final Future<bool> Function(String code)? onJoin;

  @override
  State<SocialConnectionsPage> createState() => _SocialConnectionsPageState();
}

class _SocialConnectionsPageState extends State<SocialConnectionsPage> {
  late final _SocialData _social;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  int _scope = 0;
  String _query = '';
  bool _opening = false, _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    _social = _SocialData(context.read<TogetherService>());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _social.load();
    });
  }

  @override
  void dispose() {
    _social.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _show(_Panel panel, {_Json? person}) async {
    if (_sheetOpen || _opening) return;
    FocusScope.of(context).unfocus();
    _sheetOpen = true;
    try {
      final screen = MediaQuery.sizeOf(context).height -
          MediaQuery.paddingOf(context).top - 8;
      final requestRows = _social.people('requests').length.clamp(1, 4).toInt();
      final target = switch (panel) {
        _Panel.add => 195.0,
        _Panel.requests => 136.0 + requestRows * 56,
        _Panel.profile => person != null && _social.roomFor(person) != null ? 320.0 : 236.0,
        _ => 270.0,
      };
      final initial = (target / (screen > 0 ? screen : 720.0)).clamp(.30, .58).toDouble();
      final code = await RoomSheet.show<String>(
        context,
        // Compact content-driven first snap; shared drag-to-expand handles
        // taller compatibility views, request lists and the keyboard.
        initial: initial,
        builder: (ctx, scroll) => _SocialSheet(
          social: _social, scroll: scroll, initial: panel, person: person,
        ),
      );
      if (!mounted) return;
      if (code != null && code.isNotEmpty) await _joinPreview(code);
    } finally {
      _sheetOpen = false;
    }
  }

  Future<void> _joinPreview(String code) async {
    if (!mounted || _opening || code.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _opening = true);
    try {
      final close = await openTogetherConnectionRoom(
        context, _social.service, code, onJoin: widget.onJoin,
      );
      if (mounted && close && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Widget _header() {
    final n = _social.people('requests').length;
    return SizedBox(height: 48, child: Row(children: [
      SizedBox(width: 88, child: Align(alignment: Alignment.centerLeft,
        child: RoomRoundButton(icon: CupertinoIcons.chevron_left, hitSize: 44,
          tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()))),
      Expanded(child: Center(child: Text('Social', maxLines: 1,
        overflow: TextOverflow.ellipsis, style: roomText(19, weight: FontWeight.w700)))),
      SizedBox(width: 88, child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          RoomRoundButton(icon: CupertinoIcons.tray, hitSize: 44,
            tooltip: 'Friend requests', onTap: () => _show(_Panel.requests)),
          if (n > 0) Positioned(right: 0, top: 0, child: IgnorePointer(
            child: Container(
              constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.accent,
                border: Border.all(color: _background, width: 1.5),
                borderRadius: BorderRadius.circular(12)),
              child: Text(n > 99 ? '99+' : '$n',
                style: roomText(10, weight: FontWeight.w700)),
            ),
          )),
        ]),
        RoomRoundButton(icon: CupertinoIcons.person_badge_plus, hitSize: 44,
          tooltip: 'Add friends', onTap: () => _show(_Panel.add)),
      ])),
    ]));
  }

  Widget _heading(String title, {int? count}) => SliverToBoxAdapter(
    child: Padding(padding: const EdgeInsets.fromLTRB(0, 13, 0, 8),
      child: Row(children: [
        Expanded(child: Text(title, style: roomText(18, weight: FontWeight.w700))),
        if (count != null) Text('$count', style: roomText(12, color: AT.label2)),
      ])),
  );

  List<Widget> _feed() {
    final source = const ['friends', 'following', 'followers'][_scope];
    final q = _query.trim().toLowerCase();
    final people = _social.people(source).where((p) =>
        q.isEmpty || '${_personName(p)} ${_username(p)}'.toLowerCase().contains(q)).toList();
    final online = _social.people('friends').where((p) => p['online'] == true).toList();
    final rooms = _social.rooms;
    if (_social.data == null) {
      return [SliverFillRemaining(hasScrollBody: false, child: Center(
        child: _social.loading ? const CupertinoActivityIndicator(radius: 11)
          : Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Could not load friends', style: roomText(15, color: AT.label2)),
            const SizedBox(height: 12),
            RoomPillButton(label: 'Retry', compact: true, onTap: _social.load),
          ]),
      ))];
    }
    return [
      if (_social.failed) SliverToBoxAdapter(child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text('Could not refresh. Pull down to retry.',
          style: roomText(12, color: AT.label2)),
      )),
      if (q.isEmpty && online.isNotEmpty) ...[
        _heading('Active friends'),
        SliverToBoxAdapter(child: SizedBox(height: 79,
          child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
            scrollDirection: Axis.horizontal, itemCount: online.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (ctx, i) {
              final person = online[i];
              return SpringPressable(
                onTap: () => _show(_Panel.profile, person: person),
                pressedScale: MediaQuery.disableAnimationsOf(ctx) ? 1 : .96,
                child: SizedBox(width: 60, child: Column(children: [
                  _PresenceAvatar(person: person, size: 51),
                  const SizedBox(height: 5),
                  Text(_personName(person), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: roomText(11.5)),
                ])),
              );
            },
          ),
        )),
      ],
      if (q.isEmpty && rooms.isNotEmpty) ...[
        _heading('Friends in rooms'),
        SliverList.builder(itemCount: rooms.length, itemBuilder: (ctx, i) => _RoomLine(
          key: ValueKey(_roomCode(rooms[i])), room: rooms[i],
          divider: i < rooms.length - 1, onTap: () => _joinPreview(_roomCode(rooms[i])),
        )),
      ],
      SliverToBoxAdapter(child: Padding(
        padding: const EdgeInsets.only(top: 13, bottom: 2),
        child: RoomTabs(labels: const ['Friends', 'Following', 'Followers'],
          index: _scope, onChanged: (index) => setState(() => _scope = index)),
      )),
      _heading(const ['Friends', 'Following', 'Followers'][_scope], count: people.length),
      if (people.isEmpty) SliverToBoxAdapter(child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 23),
        child: Column(children: [
          Text(q.isEmpty ? 'Nobody here yet' : 'No matching people',
            style: roomText(14, color: AT.label2)),
          if (q.isEmpty) ...[
            const SizedBox(height: 12),
            RoomPillButton(label: 'Add friends', compact: true, onTap: () => _show(_Panel.add)),
          ],
        ]),
      )) else SliverList.builder(itemCount: people.length, itemBuilder: (ctx, i) =>
        _PersonLine(key: ValueKey(_personId(people[i])), person: people[i],
          divider: i < people.length - 1,
          onTap: () => _show(_Panel.profile, person: people[i]))),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    body: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListenableBuilder(listenable: _social, builder: (ctx, _) => Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _header()),
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 7),
          child: _SearchBox(controller: _search, hint: 'Find friends',
            onChanged: (value) {
              if (_scroll.hasClients) _scroll.jumpTo(0);
              setState(() => _query = value);
            })),
        Expanded(child: Stack(children: [
          RefreshIndicator(
            color: AppColors.accent, backgroundColor: AT.surfaceHi,
            onRefresh: _social.load,
            child: CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverMainAxisGroup(slivers: _feed()),
              )],
            ),
          ),
          if (_opening) const Positioned(top: 5, right: 20, child: IgnorePointer(
            child: DecoratedBox(decoration: ShapeDecoration(
              shape: CircleBorder(), color: AT.surfaceHi),
              child: Padding(padding: EdgeInsets.all(8), child: CupertinoActivityIndicator(radius: 8))),
          )),
        ])),
      ])),
    ))),
  );
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({required this.controller, required this.hint, required this.onChanged,
    this.onSubmitted});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => SizedBox(height: 38, child: CupertinoTextField(
    controller: controller, placeholder: hint, placeholderStyle: roomText(14, color: AT.label2),
    style: roomText(14), cursorColor: AppColors.accent,
    prefix: const Padding(padding: EdgeInsets.only(left: 10, right: 3),
      child: Icon(CupertinoIcons.search, size: 17, color: AT.label2)),
    clearButtonMode: OverlayVisibilityMode.editing,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    decoration: BoxDecoration(color: _searchSurface, borderRadius: BorderRadius.circular(12)),
    textInputAction: TextInputAction.search,
    onChanged: onChanged, onSubmitted: onSubmitted,
  ));
}

class _PresenceAvatar extends StatelessWidget {
  const _PresenceAvatar({required this.person, required this.size, this.showOnline = true});
  final _Json person;
  final double size;
  final bool showOnline;
  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
    RoomProfile(name: _personName(person), url: _avatarUrl(person), size: size),
    if (showOnline && person['online'] == true)
      Positioned(right: 0, bottom: 0, child: Semantics(label: 'Online', child: Container(
        width: 11, height: 11,
        decoration: BoxDecoration(color: AT.green, shape: BoxShape.circle,
          border: Border.all(color: _background, width: 2)),
      ))),
  ]);
}

class _RoomArt extends StatelessWidget {
  const _RoomArt({required this.room, this.size = 48});
  final _Json room;
  final double size;
  @override
  Widget build(BuildContext context) {
    final url = _value(room, 'coverUrl');
    final uri = Uri.tryParse(url);
    final valid = uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
    final fallback = ColoredBox(color: AT.surfaceHi,
      child: Center(child: Icon(CupertinoIcons.music_note, size: size * .43, color: AT.label3)));
    return ClipRRect(borderRadius: BorderRadius.circular(9), child: SizedBox.square(
      dimension: size,
      child: valid ? Image.network(url, fit: BoxFit.cover,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(48, 400).toInt(),
        errorBuilder: (_, _, _) => fallback) : fallback,
    ));
  }
}

class _LineText extends StatelessWidget {
  const _LineText({required this.title, required this.subtitle});
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: roomText(14.5, weight: FontWeight.w600)),
      if (subtitle.isNotEmpty) ...[
        const SizedBox(height: 3),
        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: roomText(12, color: AT.label2)),
      ],
    ],
  );
}

/// Fixed trailing chevron geometry. The text alone gets the remaining width.
/// No Expanded/Flexible around the arrow, so it cannot drift inward.
class _TrailingChevron extends StatelessWidget {
  const _TrailingChevron();
  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 15, height: 20,
    child: Align(alignment: Alignment.centerRight,
      child: Icon(CupertinoIcons.chevron_right, size: 13, color: AT.label3)),
  );
}

class _PersonLine extends StatelessWidget {
  const _PersonLine({super.key, required this.person, required this.onTap,
    this.divider = false, this.trailing, this.compact = false});
  final _Json person;
  final VoidCallback onTap;
  final bool divider, compact;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final size = compact ? 42.0 : 44.0;
    final height = compact ? 56.0 : 63.0;
    return Column(children: [
      Row(children: [
        Expanded(child: SpringPressable(
          onTap: onTap, pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .98,
          child: SizedBox(height: height, child: Row(children: [
            _PresenceAvatar(person: person, size: size),
            const SizedBox(width: 10),
            Expanded(child: _LineText(title: _personName(person), subtitle: _username(person))),
            if (trailing == null) ...[const SizedBox(width: 8), const _TrailingChevron()],
          ])),
        )),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]),
      if (divider) Padding(padding: EdgeInsets.only(left: size + 10),
        child: const Divider(height: 0, thickness: .5, color: AT.hairline)),
    ]);
  }
}

class _RoomLine extends StatelessWidget {
  const _RoomLine({super.key, required this.room, required this.onTap,
    this.divider = false, this.profile = false});
  final _Json room;
  final VoidCallback onTap;
  final bool divider, profile;
  @override
  Widget build(BuildContext context) {
    final count = _count(room);
    final subtitle = profile
        ? [_mode(room), if (count != null) '$count listening'].where((s) => s.isNotEmpty).join(' · ')
        : _roomSubtitle(room);
    return Column(children: [
      Row(children: [
        Expanded(child: SpringPressable(onTap: onTap,
          pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .98,
          child: SizedBox(height: profile ? 60 : 63, child: Row(children: [
            _RoomArt(room: room, size: profile ? 45 : 48),
            const SizedBox(width: 10),
            Expanded(child: _LineText(title: _roomName(room), subtitle: subtitle)),
          ])),
        )),
        const SizedBox(width: 8),
        if (!profile) ...[
          const _GreenDot(),
          const SizedBox(width: 4),
          Text(count?.toString() ?? 'Live', style: roomText(12, color: AT.label2)),
          const SizedBox(width: 9),
        ],
        RoomPillButton(label: 'Join', compact: true, onTap: onTap),
      ]),
      if (divider) const Padding(padding: EdgeInsets.only(left: 58),
        child: Divider(height: 0, thickness: .5, color: AT.hairline)),
    ]);
  }
}

class _GreenDot extends StatelessWidget {
  const _GreenDot();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(color: AT.green, shape: BoxShape.circle),
    child: SizedBox.square(dimension: 6),
  );
}

enum _Panel { profile, compatibility, requests, add, friendship, remove, share }

/// All profile-related views share a single draggable RoomSheet route. Inner
/// navigation changes the content rather than stacking a backdrop per view.
class _SocialSheet extends StatefulWidget {
  const _SocialSheet({required this.social, required this.scroll,
    required this.initial, this.person});
  final _SocialData social;
  final ScrollController scroll;
  final _Panel initial;
  final _Json? person;

  @override
  State<_SocialSheet> createState() => _SocialSheetState();
}

class _SocialSheetState extends State<_SocialSheet> {
  late _Panel _panel = widget.initial;
  late _Json? _selected = widget.person;
  final _history = <(_Panel, _Json?)>[];
  final _input = TextEditingController();
  int _requestTab = 0, _searchGeneration = 0, _compatGeneration = 0;
  bool _searching = false, _searched = false, _compatLoading = false;
  List<_Json> _results = [];
  _Json? _compat;
  String? _notice, _searchError;
  _SocialData get _social => widget.social;

  @override
  void dispose() {
    ++_searchGeneration;
    ++_compatGeneration;
    _input.dispose();
    super.dispose();
  }

  void _go(_Panel next, {_Json? person}) {
    FocusScope.of(context).unfocus();
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
    setState(() {
      _history.add((_panel, _selected));
      _panel = next;
      if (person != null) _selected = person;
      _notice = null;
    });
    if (next == _Panel.compatibility) _loadCompatibility();
  }

  void _back() {
    if (_history.isEmpty) { Navigator.of(context).pop(); return; }
    FocusScope.of(context).unfocus();
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
    setState(() {
      final entry = _history.removeLast();
      _panel = entry.$1;
      _selected = entry.$2;
      _notice = null;
    });
  }

  void _returnToProfile() {
    setState(() {
      while (_history.isNotEmpty) {
        final entry = _history.removeLast();
        if (entry.$1 == _Panel.profile) {
          _selected = entry.$2;
          break;
        }
      }
      _panel = _Panel.profile;
    });
  }

  Future<void> _change(_Json p, String action) async {
    if (_social.busy) return;
    setState(() => _notice = null);
    final message = await _social.change(_personId(p), action);
    if (!mounted) return;
    setState(() => _notice = message);
    if (message == null && action == 'remove' && _panel == _Panel.remove) {
      _returnToProfile();
    }
  }

  Future<void> _find() async {
    final query = _input.text.trim();
    if (query.length < 2 || _searching) return;
    final generation = ++_searchGeneration;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true; _searched = true; _searchError = null; _results = [];
    });
    _Json? result;
    try {
      result = await _social.service.apiCall('GET',
        '/v2/social/search?${Uri(queryParameters: {'q': query}).query}');
    } catch (_) {}
    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _searching = false;
      _searchError = result == null ? 'Search unavailable. Try again.' : null;
      _results = _maps(result?['users']).where((p) => _personId(p).isNotEmpty).toList();
    });
  }

  Future<void> _loadCompatibility() async {
    final id = _personId(_selected ?? {});
    if (id.isEmpty) return;
    final generation = ++_compatGeneration;
    setState(() { _compatLoading = true; _compat = null; });
    _Json? response;
    try {
      response = await _social.service.apiCall('GET',
        '/v2/social/${Uri.encodeComponent(id)}/compatibility');
    } catch (_) {}
    if (!mounted || generation != _compatGeneration) return;
    setState(() { _compatLoading = false; _compat = response; });
  }

  Widget _header(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
    child: SizedBox(height: 44, child: Row(children: [
      if (_history.isEmpty) const SizedBox(width: 44) else
        RoomRoundButton(icon: CupertinoIcons.chevron_left, size: 36, hitSize: 44,
          iconSize: 17, tooltip: 'Back', onTap: _back),
      Expanded(child: Center(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: roomText(18, weight: FontWeight.w700)))),
      RoomRoundButton(icon: CupertinoIcons.xmark, size: 36, hitSize: 44, iconSize: 16,
        tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
    ])),
  );

  Widget _identity(_Json p) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 5, 12, 10),
    child: Row(children: [
      _PresenceAvatar(person: p, size: 54, showOnline: false),
      const SizedBox(width: 11),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RoomMarquee(_personName(p), style: roomText(20, weight: FontWeight.w700)),
        if (_username(p).isNotEmpty || p['online'] == true) ...[
          const SizedBox(height: 5),
          Row(children: [
            if (_username(p).isNotEmpty)
              Flexible(child: Text(_username(p), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: roomText(12, color: AT.label2))),
            if (p['online'] == true) ...[
              if (_username(p).isNotEmpty) const SizedBox(width: 7),
              const _GreenDot(), const SizedBox(width: 4),
              Text('Online', style: roomText(12, color: AT.green)),
            ],
          ]),
        ],
      ])),
      if (_history.isNotEmpty) RoomRoundButton(icon: CupertinoIcons.chevron_left,
        size: 36, hitSize: 44, iconSize: 17, tooltip: 'Back', onTap: _back),
      RoomRoundButton(icon: CupertinoIcons.xmark, size: 36, hitSize: 44,
        iconSize: 16, tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
    ]),
  );

  Widget _group(List<Widget> children) => ClipRRect(
    borderRadius: BorderRadius.circular(13),
    child: ColoredBox(color: _groupSurface, child: Column(children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const Padding(padding: EdgeInsets.only(left: 41),
          child: Divider(height: 0, thickness: .5, color: AT.hairline)),
        children[i],
      ],
    ])),
  );

  Widget _label(String text) => Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 5),
    child: Text(text, style: roomText(13, color: AT.label2, weight: FontWeight.w600)));

  Widget _profile(_Json p) {
    final id = _personId(p);
    final follows = _social.has('following', id);
    final friend = _social.has('friends', id);
    final incoming = _social.has('requests', id);
    final outgoing = _social.has('outgoing', id);
    final room = _social.roomFor(p);
    final enabled = !_social.busy && !_social.loading && !_social.failed && id.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _identity(p),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: RoomPillButton(
            label: follows ? 'Following' : 'Follow',
            icon: follows ? CupertinoIcons.check_mark : CupertinoIcons.plus,
            color: follows ? AT.label : AppColors.accent, compact: true, expand: true,
            onTap: enabled ? () => _change(p, follows ? 'unfollow' : 'follow') : null,
          )),
          const SizedBox(width: 8),
          Expanded(child: RoomPillButton(
            label: friend ? 'Friends' : incoming ? 'Accept' : outgoing ? 'Requested' : 'Add Friend',
            icon: friend ? CupertinoIcons.check_mark : outgoing ? null : CupertinoIcons.person_badge_plus,
            color: friend || outgoing ? AT.label : AppColors.accent, compact: true, expand: true,
            onTap: !enabled || (!friend && outgoing) ? null : () {
              if (friend) _go(_Panel.friendship);
              else _change(p, incoming ? 'accept' : 'add');
            },
          )),
        ]),
        const SizedBox(height: 9),
        if (room != null) ...[
          _label('In a room'),
          _RoomLine(room: room, profile: true, onTap: () => Navigator.of(context).pop(_roomCode(room))),
          const SizedBox(height: 9),
        ],
        _group([
          _SheetActionRow(label: 'Music Compatibility', icon: CupertinoIcons.sparkles,
            onTap: () => _go(_Panel.compatibility)),
          if (incoming)
            _SheetActionRow(label: 'Decline request', icon: CupertinoIcons.xmark,
              destructive: true, onTap: enabled ? () => _change(p, 'decline') : null),
          if (_social.service.inRoom)
            _SheetActionRow(label: 'Share room code', icon: CupertinoIcons.share,
              onTap: () => _go(_Panel.share)),
        ]),
      ])),
    ]);
  }

  String _shared(dynamic value) {
    if (value is! List) return '';
    return value.map((v) {
      if (v is Map) return v['name']?.toString() ?? v['title']?.toString() ?? '';
      return v.toString();
    }).where((v) => v.trim().isNotEmpty).join(' · ');
  }

  Widget _compatibility(_Json person) {
    final result = _compat;
    if (_compatLoading) return const Padding(padding: EdgeInsets.all(26),
      child: Center(child: CupertinoActivityIndicator()));
    if (result == null) return Column(children: [
      Text('Could not load compatibility', style: roomText(14, color: AT.label2)),
      const SizedBox(height: 12),
      RoomPillButton(label: 'Retry', compact: true, onTap: _loadCompatibility),
    ]);
    if (result['available'] != true) return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Text(_value(result, 'reason').isNotEmpty ? _value(result, 'reason')
        : 'Compatibility is unavailable until both listeners share preferences.',
        textAlign: TextAlign.center, style: roomText(13, color: AT.label2)),
    );
    final score = double.tryParse(_value(result, 'score'));
    final artists = _shared(result['commonArtists']);
    final genres = _shared(result['commonGenres']);
    final languages = _shared(result['commonLanguages']);
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 17), child: Row(
        mainAxisAlignment: MainAxisAlignment.center, children: [
          Expanded(child: _MatchPerson(person: {
            'name': _social.service.myUsername.isEmpty ? 'You' : _social.service.myUsername,
          }, label: 'You')),
          Expanded(child: Column(children: [
            Text(score != null && score.isFinite && score >= 0 && score <= 100
                ? '${score.round()}%' : '—',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: roomText(34, color: AppColors.accent, weight: FontWeight.w700)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(height: 3),
            Text('Music match', maxLines: 1, style: roomText(12, color: AT.label2)),
          ])),
          Expanded(child: _MatchPerson(person: person, label: _personName(person))),
        ],
      )),
      if ([artists, genres, languages].any((v) => v.isNotEmpty)) _group([
        if (artists.isNotEmpty) _CompatibilityLine(icon: CupertinoIcons.music_note,
          label: 'Common artists', value: artists),
        if (genres.isNotEmpty) _CompatibilityLine(icon: CupertinoIcons.waveform,
          label: 'Shared genres', value: genres),
        if (languages.isNotEmpty) _CompatibilityLine(icon: CupertinoIcons.globe,
          label: 'Shared languages', value: languages),
      ]),
    ]);
  }

  Widget _requests() {
    final incoming = _social.people('requests');
    final sent = _social.people('outgoing');
    final people = _requestTab == 0 ? incoming : sent;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      RoomTabs(labels: [
        'Incoming${incoming.isEmpty ? '' : ' · ${incoming.length}'}',
        'Sent${sent.isEmpty ? '' : ' · ${sent.length}'}',
      ], index: _requestTab, onChanged: (v) => setState(() => _requestTab = v)),
      const SizedBox(height: 6),
      if (people.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 22),
          child: Center(child: Text(_requestTab == 0 ? 'No new requests' : 'No sent requests',
            style: roomText(13, color: AT.label2))))
      else for (var i = 0; i < people.length; i++) _PersonLine(
        key: ValueKey(_personId(people[i])), person: people[i], compact: true,
        divider: i < people.length - 1,
        onTap: () => _go(_Panel.profile, person: people[i]),
        trailing: _requestTab == 0 ? Row(mainAxisSize: MainAxisSize.min, children: [
          RoomPillButton(label: 'Accept', compact: true,
            onTap: _social.busy || _social.failed ? null : () => _change(people[i], 'accept')),
          const SizedBox(width: 3),
          RoomRoundButton(icon: CupertinoIcons.xmark, size: 32, hitSize: 40,
            iconSize: 14, tooltip: 'Decline request',
            onTap: _social.busy || _social.failed ? null : () => _change(people[i], 'decline')),
        ]) : Text('Requested', style: roomText(12, color: AT.label2)),
      ),
    ]);
  }

  Widget _add() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [
      Expanded(child: _SearchBox(controller: _input, hint: 'Exact username',
        onChanged: (_) => setState(() {
          ++_searchGeneration; _searching = false; _searched = false;
          _searchError = null; _results = [];
        }), onSubmitted: (_) => _find())),
      const SizedBox(width: 7),
      RoomPillButton(label: 'Search', compact: true, loading: _searching,
        onTap: _input.text.trim().length >= 2 && !_searching ? _find : null),
    ]),
    if (_searchError != null) Padding(padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(_searchError!, style: roomText(13, color: AT.label2)))
    else if (_searched && !_searching && _results.isEmpty) Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(child: Text('No matching public user', style: roomText(13, color: AT.label2))))
    else if (_results.isNotEmpty) ...[
      const SizedBox(height: 6),
      for (var i = 0; i < _results.length; i++) _searchResult(_results[i], i < _results.length - 1),
    ],
  ]);

  Widget _searchResult(_Json original, bool divider) {
    final p = _social.latest(original);
    final id = _personId(p);
    final friend = _social.has('friends', id);
    final outgoing = _social.has('outgoing', id);
    final incoming = _social.has('requests', id);
    return _PersonLine(person: p, compact: true, divider: divider,
      onTap: () => _go(_Panel.profile, person: p),
      trailing: friend || outgoing
        ? Text(friend ? 'Friends' : 'Requested', style: roomText(12, color: AT.label2))
        : RoomPillButton(label: incoming ? 'Accept' : 'Add', compact: true,
          onTap: _social.busy || _social.failed ? null : () => _change(p, incoming ? 'accept' : 'add')),
    );
  }

  Widget _content() {
    final person = _social.latest(_selected ?? {});
    final title = switch (_panel) {
      _Panel.profile => _personName(person),
      _Panel.compatibility => 'Music Compatibility',
      _Panel.requests => 'Friend requests',
      _Panel.add => 'Add Friends',
      _Panel.friendship => 'Friendship',
      _Panel.remove => 'Remove friend?',
      _Panel.share => 'Share room code',
    };
    if (_panel == _Panel.profile) return _profile(person);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header(title),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: switch (_panel) {
        _Panel.compatibility => _compatibility(person),
        _Panel.requests => _requests(),
        _Panel.add => _add(),
        _Panel.friendship => _group([
          _SheetActionRow(label: 'Remove Friend', icon: CupertinoIcons.person_badge_minus,
            destructive: true, onTap: _social.busy || _social.failed ? null : () => _go(_Panel.remove)),
        ]),
        _Panel.remove => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 14),
            child: Text('Remove ${_personName(person)} from your friends?',
              style: roomText(14, color: AT.label2))),
          RoomPillButton(label: 'Remove Friend', style: PillStyle.destructive, expand: true,
            loading: _social.busy, onTap: _social.busy || _social.failed ? null : () => _change(person, 'remove')),
          const SizedBox(height: 8),
          RoomPillButton(label: 'Cancel', style: PillStyle.plain, expand: true, onTap: _back),
        ]),
        _Panel.share => Column(children: [
          Text(_social.service.inRoom ? _social.service.roomCode : 'Room unavailable',
            style: roomText(23, weight: FontWeight.w700)),
          const SizedBox(height: 16),
          RoomPillButton(label: 'Copy room code', icon: CupertinoIcons.doc_on_doc, expand: true,
            onTap: !_social.service.inRoom ? null : () async {
              try {
                await Clipboard.setData(ClipboardData(text: _social.service.roomCode));
                if (mounted) setState(() => _notice = 'Room code copied.');
              } catch (_) {
                if (mounted) setState(() => _notice = 'Could not copy room code.');
              }
            }),
        ]),
        _Panel.profile => const SizedBox.shrink(),
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _social,
    builder: (ctx, _) => ListView(
      controller: widget.scroll,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(ctx).bottom + 15),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        AnimatedSwitcher(
          duration: roomMotion(ctx, 210),
          switchInCurve: Curves.easeOutCubic, switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(position: Tween<Offset>(
              begin: const Offset(0, .025), end: Offset.zero,
            ).animate(animation), child: child)),
          // Keep only the current panel interactive during an inner transition.
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [
              for (final child in previousChildren) IgnorePointer(
                child: ExcludeFocus(child: ExcludeSemantics(child: child))),
              ?currentChild,
            ],
          ),
          child: KeyedSubtree(key: ValueKey((_panel, _personId(_selected ?? {}))),
            child: _content()),
        ),
        if (_notice != null || _social.failed) Padding(
          padding: const EdgeInsets.fromLTRB(18, 9, 18, 0),
          child: Text(_notice ?? 'Could not refresh friends. Pull down on Social to retry.',
            style: roomText(12, color: AT.label2)),
        ),
        if (_social.failed) Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: RoomPillButton(label: 'Retry', compact: true,
            loading: _social.loading, onTap: _social.loading ? null : _social.load),
        ),
      ],
    ),
  );
}

class _MatchPerson extends StatelessWidget {
  const _MatchPerson({required this.person, required this.label});
  final _Json person;
  final String label;
  @override
  Widget build(BuildContext context) => Column(children: [
    _PresenceAvatar(person: person, size: 56, showOnline: false),
    const SizedBox(height: 6),
    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: roomText(12, color: AT.label2)),
  ]);
}

/// Shared action row: exact 12 dp side insets and a fixed 15 dp right slot.
class _SheetActionRow extends StatelessWidget {
  const _SheetActionRow({required this.label, required this.icon, this.onTap, this.destructive = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool destructive;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true, enabled: onTap != null, label: label,
    child: SpringPressable(onTap: onTap,
      pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .98,
      child: SizedBox(
        height: 44, width: double.infinity,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Icon(icon, size: 18, color: destructive ? AT.red : AT.label2),
            const SizedBox(width: 11),
            Expanded(child: RoomMarquee(label,
              style: roomText(14, color: destructive ? AT.red : AT.label))),
            const SizedBox(width: 8),
            const _TrailingChevron(),
          ])),
      ),
    ),
  );
}

class _CompatibilityLine extends StatelessWidget {
  const _CompatibilityLine({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    child: Row(children: [
      Icon(icon, size: 19, color: AT.label2),
      const SizedBox(width: 11),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: roomText(13, weight: FontWeight.w600)),
        const SizedBox(height: 4),
        RoomMarquee(value, style: roomText(12, color: AT.label2)),
      ])),
    ]),
  );
}
