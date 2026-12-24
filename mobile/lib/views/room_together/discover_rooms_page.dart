import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/together_service.dart';
import 'widgets/room_chrome.dart';

typedef _Json = Map<String, dynamic>;

List<_Json> _maps(dynamic value) => value is List
    ? value.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
    : const [];
String _text(_Json data, String key) => data[key]?.toString().trim() ?? '';
String _code(_Json room) => (_text(room, 'code').isNotEmpty
        ? _text(room, 'code')
        : _text(room, 'roomCode'))
    .toUpperCase();
String _name(_Json room) =>
    _text(room, 'name').isEmpty ? 'Room' : _text(room, 'name');
String _mode(_Json room) => switch (_text(room, 'mode').toLowerCase()) {
      'dj' => 'DJ',
      'collab' || 'jam' => 'Jam',
      _ => '',
    };
String _person(_Json data) {
  for (final key in ['displayName', 'name', 'username']) {
    final name = _text(data, key);
    if (name.isNotEmpty) return name;
  }
  return '';
}
String _avatar(_Json data) {
  final url = _text(data, 'avatarUrl');
  return url.isNotEmpty ? url : _text(data, 'avatar');
}
int? _number(_Json data, String key) {
  final value = int.tryParse(_text(data, key));
  return value != null && value >= 0 ? value : null;
}
String _subtitle(_Json room) {
  final names = _maps(room['friends']).map(_person).where((n) => n.isNotEmpty)
      .take(2).join(', ');
  return [names.isNotEmpty ? names : _text(room, 'hostName'), _mode(room)]
      .where((s) => s.isNotEmpty).join(' · ');
}

const _surface = Color(0xFF0C0C0E);
const _searchSurface = Color(0xFF1E1E22);

/// P04: Discover Rooms • Friends First.
/// Uses the existing v2 discovery and join endpoints; no demo data.
class DiscoverRoomsPage extends StatefulWidget {
  const DiscoverRoomsPage({super.key, this.onJoin});
  final Future<bool> Function(String code)? onJoin;

  @override
  State<DiscoverRoomsPage> createState() => _DiscoverRoomsPageState();
}

class _DiscoverRoomsPageState extends State<DiscoverRoomsPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  int _scope = 0;
  int _request = 0;
  String _query = '';
  String _modeFilter = '';
  _Json? _data;
  bool _loading = true;
  bool _failed = false;
  bool _opening = false;
  bool _filterOpen = false;

  TogetherService get _service => context.read<TogetherService>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted) return;
    _debounce?.cancel();
    final request = ++_request;
    if (reset && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _loading = true;
      _failed = false;
      if (reset) _data = null;
    });
    final path = '/v2/discover?${Uri(queryParameters: {
      'q': _query.trim(),
      'scope': const ['all', 'friends', 'nearby'][_scope],
      'mode': _modeFilter,
    }).query}';
    _Json? result;
    try {
      result = await _service.apiCall('GET', path);
    } catch (_) {
      // Keep the previous feed when a refresh fails.
    }
    if (!mounted || request != _request) return;
    setState(() {
      _loading = false;
      _failed = result == null;
      if (result != null) _data = result;
    });
  }

  void _searchChanged(String value) {
    if (_query == value) return;
    _debounce?.cancel();
    ++_request; // Invalidate responses for the previous query immediately.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _query = value;
      _data = null;
      _failed = false;
      _loading = true;
    });
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _load(reset: true);
    });
  }

  Future<void> _filter(BuildContext anchorContext) async {
    if (_filterOpen || _opening) return;
    _filterOpen = true;
    FocusScope.of(context).unfocus();
    try {
      final selected = await ZenDropdown.showCompact<String>(
        context: context,
        anchor: ZenDropdown.anchorOf(anchorContext),
        selected: _modeFilter,
        options: const [
          (value: '', label: 'Any Mode'),
          (value: 'collab', label: 'Jam'),
          (value: 'dj', label: 'DJ'),
        ],
        iconFor: (value) => switch (value) {
          'collab' => CupertinoIcons.person_2,
          'dj' => CupertinoIcons.headphones,
          _ => CupertinoIcons.slider_horizontal_3,
        },
      );
      if (!mounted || selected == null || selected == _modeFilter) return;
      setState(() => _modeFilter = selected);
      await _load(reset: true);
    } finally {
      _filterOpen = false;
    }
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _modeFilter = '';
    });
    _load(reset: true);
  }

  Future<void> _open(_Json room) async {
    final code = _code(room);
    if (_opening || code.isEmpty) return;
    FocusScope.of(context).unfocus();
    final service = _service;
    setState(() => _opening = true);
    try {
      final close = await openTogetherConnectionRoom(
        context, service, code, onJoin: widget.onJoin,
      );
      if (mounted && close && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Widget _header() => SizedBox(
    height: 48,
    child: Row(children: [
      RoomRoundButton(
        icon: CupertinoIcons.chevron_left, hitSize: 44,
        tooltip: 'Back', onTap: () => Navigator.of(context).maybePop(),
      ),
      Expanded(child: Center(child: Text(
        'Discover Rooms', maxLines: 1, overflow: TextOverflow.ellipsis,
        style: roomText(19, weight: FontWeight.w700),
      ))),
      Builder(builder: (anchorContext) => Stack(
        clipBehavior: Clip.none,
        children: [
          RoomRoundButton(
            icon: CupertinoIcons.slider_horizontal_3, hitSize: 44,
            tooltip: 'Filter rooms', onTap: () => _filter(anchorContext),
          ),
          if (_modeFilter.isNotEmpty)
            const Positioned(
              right: 4, top: 3,
              child: IgnorePointer(child: DecoratedBox(
                decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                child: SizedBox.square(dimension: 7),
              )),
            ),
        ],
      )),
    ]),
  );

  Widget _searchField() => SizedBox(
    height: 38,
    child: CupertinoTextField(
      controller: _search,
      placeholder: 'Search rooms',
      placeholderStyle: roomText(14, color: AT.label2),
      style: roomText(14),
      cursorColor: AppColors.accent,
      prefix: const Padding(
        padding: EdgeInsets.only(left: 10, right: 3),
        child: Icon(CupertinoIcons.search, size: 17, color: AT.label2),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      clearButtonMode: OverlayVisibilityMode.editing,
      decoration: BoxDecoration(
        color: _searchSurface, borderRadius: BorderRadius.circular(12),
      ),
      textInputAction: TextInputAction.search,
      onChanged: _searchChanged,
      onSubmitted: (_) => _load(reset: true),
    ),
  );

  List<Widget> _feed() {
    final data = _data ?? const <String, dynamic>{};
    // Merge duplicates by room code, retaining real friend metadata.
    final all = <String, _Json>{};
    final friendCodes = <String>{};
    for (final room in _maps(data['rooms'])) {
      final code = _code(room);
      if (code.isEmpty) continue;
      all[code] = room;
      if (_maps(room['friends']).isNotEmpty || _scope == 1) friendCodes.add(code);
    }
    for (final room in _scope == 2 ? const <_Json>[] : _maps(data['friendRooms'])) {
      final code = _code(room);
      if (code.isEmpty) continue;
      all[code] = {...?all[code], ...room};
      friendCodes.add(code);
    }
    final friends = all.values.where((r) => friendCodes.contains(_code(r))).toList();
    final others = all.values.where((r) => !friendCodes.contains(_code(r))).toList();
    final rooms = _scope == 1 ? friends
        : _scope == 2 ? all.values.toList() : [...friends, ...others];
    final unavailable = _text(data, 'unavailable');

    if (_data == null && _loading) {
      return [const SliverFillRemaining(hasScrollBody: false, child: Center(
        child: CupertinoActivityIndicator(radius: 11),
      ))];
    }
    if (rooms.isEmpty) {
      return [SliverFillRemaining(hasScrollBody: false, child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(_failed || unavailable.isNotEmpty
                ? CupertinoIcons.exclamationmark_circle : CupertinoIcons.search,
                color: AT.label2, size: 31),
            const SizedBox(height: 12),
            Text(_failed ? 'Could not load rooms'
                : unavailable.isNotEmpty ? unavailable : 'No rooms found',
                textAlign: TextAlign.center, style: roomText(16, weight: FontWeight.w600)),
            if (_failed) ...[
              const SizedBox(height: 14),
              RoomPillButton(label: 'Retry', compact: true, onTap: () => _load()),
            ] else if (_query.isNotEmpty || _modeFilter.isNotEmpty) ...[
              const SizedBox(height: 14),
              RoomPillButton(label: 'Clear filters', compact: true, onTap: _clearFilters),
            ],
          ]),
        ),
      ))];
    }

    final featured = _scope != 2 && _query.trim().isEmpty && friends.isNotEmpty;
    return [
      if (_failed || unavailable.isNotEmpty)
        SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
          child: Text(_failed ? 'Could not refresh. Pull down to retry.' : unavailable,
              style: roomText(12, color: AT.label2)),
        )),
      if (featured) ...[
        _section('Friends are here'),
        SliverToBoxAdapter(child: _FriendFeature(
          key: ValueKey(_code(friends.first)),
          room: friends.first, onTap: () => _open(friends.first),
        )),
        if (friends.length > 1) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 4)),
          _rowsSliver(friends.skip(1).toList()),
        ],
        if (_scope == 0 && others.isNotEmpty) ...[
          _section('Explore live rooms'),
          _rowsSliver(others),
        ],
      ] else ...[
        _section(_scope == 2 ? 'Nearby rooms' : 'Explore live rooms'),
        _rowsSliver(rooms),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }

  Widget _section(String title) => SliverToBoxAdapter(child: Padding(
    padding: const EdgeInsets.fromLTRB(0, 18, 0, 10),
    child: Text(title, style: roomText(19, weight: FontWeight.w700)),
  ));

  Widget _rowsSliver(List<_Json> rooms) => SliverList.builder(
    itemCount: rooms.length,
    itemBuilder: (context, index) {
      final room = rooms[index];
      return _RoomRow(
        key: ValueKey(_code(room)), room: room,
        divider: index < rooms.length - 1,
        onTap: () => _open(room),
      );
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _surface,
    body: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _header()),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(children: [
            _searchField(),
            const SizedBox(height: 10),
            RoomTabs(
              labels: const ['All', 'Friends', 'Nearby'], index: _scope,
              onChanged: (index) {
                if (index == _scope) return;
                setState(() => _scope = index);
                _load(reset: true);
              },
            ),
          ]),
        ),
        const SizedBox(height: 4),
        Expanded(child: Stack(children: [
          RefreshIndicator(
            color: AppColors.accent, backgroundColor: AT.surfaceHi,
            onRefresh: () => _load(),
            child: CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverMainAxisGroup(slivers: _feed()),
                ),
              ],
            ),
          ),
          if (_opening)
            const Positioned(top: 8, right: 20, child: IgnorePointer(
              child: DecoratedBox(
                decoration: ShapeDecoration(color: AT.surfaceHi, shape: CircleBorder()),
                child: Padding(padding: EdgeInsets.all(8), child: CupertinoActivityIndicator(radius: 8)),
              ),
            )),
        ])),
      ]),
    ))),
  );
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.data, required this.size, this.radius = 8, this.panorama = false});
  final _Json data;
  final double size;
  final double radius;
  final bool panorama;

  @override
  Widget build(BuildContext context) {
    final url = _text(data, 'coverUrl');
    final parsed = Uri.tryParse(url);
    final valid = parsed != null && parsed.scheme == 'https' && parsed.host.isNotEmpty;
    final fallback = ColoredBox(
      color: AT.surfaceHi,
      child: Center(child: Icon(CupertinoIcons.music_note,
          size: panorama ? 36 : size * .42, color: AT.label3)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: panorama ? double.infinity : size, height: size,
        child: valid ? LayoutBuilder(builder: (context, constraints) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final width = (constraints.maxWidth * dpr).round().clamp(48, 1200).toInt();
          return Image.network(url, fit: BoxFit.cover, cacheWidth: width,
              errorBuilder: (_, _, _) => fallback);
        }) : fallback,
      ),
    );
  }
}

class _LiveDot extends StatelessWidget {
  const _LiveDot();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(color: AT.green, shape: BoxShape.circle),
    child: SizedBox.square(dimension: 6),
  );
}

class _FriendFeature extends StatelessWidget {
  const _FriendFeature({super.key, required this.room, required this.onTap});
  final _Json room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final profiles = _maps(room['friends']).where((p) => _person(p).isNotEmpty).take(2).toList();
    final count = _number(room, 'count');
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: 'Preview ${_name(room)}',
      child: SpringPressable(
        onTap: onTap, pressedScale: reduce ? 1 : .98,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(height: 158, child: Stack(fit: StackFit.expand, children: [
            _Artwork(data: room, size: 158, radius: 0, panorama: true),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0x63000000), Colors.transparent, Color(0x30000000)],
              stops: [0, .55, 1],
            ))),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xD9000000)],
              stops: [.28, 1],
            ))),
            Positioned(top: 10, left: 12, child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: const ShapeDecoration(color: Color(0xB0000000), shape: StadiumBorder()),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const _LiveDot(), const SizedBox(width: 5),
                Text(count == null ? 'Live' : '$count listening',
                    style: roomText(11, weight: FontWeight.w600)),
              ]),
            )),
            Positioned(left: 12, right: 12, bottom: 12, child: Row(
              crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min, children: [
                  RoomMarquee(_name(room), style: roomText(21, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Row(children: [
                    if (profiles.isNotEmpty) ...[
                      SizedBox(width: 23 + 17.0 * (profiles.length - 1), height: 23,
                        child: Stack(children: [
                          for (var i = 0; i < profiles.length; i++)
                            Positioned(left: i * 17.0, child: RoomProfile(
                              name: _person(profiles[i]), url: _avatar(profiles[i]), size: 23,
                            )),
                        ])),
                      const SizedBox(width: 5),
                    ],
                    Expanded(child: Text(_subtitle(room), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: roomText(12, color: const Color(0xE6FFFFFF)))),
                  ]),
                ])),
                const SizedBox(width: 12),
                Container(
                  height: 32, alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: const ShapeDecoration(color: Colors.white, shape: StadiumBorder()),
                  child: Text('Join', style: roomText(13, color: Colors.black, weight: FontWeight.w700)),
                ),
              ],
            )),
          ])),
        ),
      ),
    );
  }
}

class _RoomRow extends StatelessWidget {
  const _RoomRow({super.key, required this.room, required this.onTap, required this.divider});
  final _Json room;
  final VoidCallback onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final count = _number(room, 'count');
    return Column(children: [
      Semantics(button: true, label: 'Preview ${_name(room)}', child: SpringPressable(
        onTap: onTap,
        pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .98,
        child: SizedBox(height: 66, child: Row(children: [
          _Artwork(data: room, size: 50),
          const SizedBox(width: 10),
          Expanded(child: Column(
            mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_name(room), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: roomText(15, weight: FontWeight.w600)),
              if (_subtitle(room).isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(_subtitle(room), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: roomText(12, color: AT.label2)),
              ],
            ],
          )),
          const SizedBox(width: 8),
          const _LiveDot(),
          const SizedBox(width: 4),
          Text(count?.toString() ?? 'Live', style: roomText(12, color: AT.label2)),
          const SizedBox(width: 8),
          const Icon(CupertinoIcons.chevron_right, size: 11, color: AT.label3),
        ])),
      )),
      if (divider) const Padding(
        padding: EdgeInsets.only(left: 60),
        child: Divider(height: 0, thickness: .5, color: AT.hairline),
      ),
    ]);
  }
}

Future<bool> _showPreview(
  BuildContext context, _Json data,
  {required bool canJoin, required bool sameRoom}
) async {
  final count = _number(data, 'count');
  final capacity = _number(data, 'capacity');
  final full = !sameRoom && count != null && capacity != null && capacity > 0 && count >= capacity;
  final password = data['hasPassword'] == true;
  final approval = _text(data, 'inviteMode').toUpperCase() == 'APPROVAL';
  final visibility = _text(data, 'visibility').toUpperCase();
  final access = switch (visibility) {
    'PUBLIC' => 'Public', 'PRIVATE' => 'Private', _ => '',
  };
  final mode = _mode(data);
  final nowPlaying = data['nowPlaying'] is Map
      ? Map<String, dynamic>.from(data['nowPlaying'] as Map) : null;
  final info = <Widget>[
    if (mode.isNotEmpty) _InfoRow(icon: CupertinoIcons.waveform, label: 'Session', value: mode),
    if (count != null) _InfoRow(icon: CupertinoIcons.person_2, label: 'Participants',
        value: capacity != null && capacity > 0 ? '$count/$capacity' : '$count'),
    if (access.isNotEmpty) _InfoRow(icon: CupertinoIcons.lock, label: 'Access', value: access),
  ];
  final notes = <String>[
    if (full) 'This room is full.',
    if (password && !full && !sameRoom) 'A password is required to join.',
    if (approval && !full && !sameRoom) 'The host must approve your request.',
  ];
  return await RoomSheet.show<bool>(context, initial: .66, builder: (ctx, sc) => ListView(
    controller: sc,
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(ctx).bottom + 14),
    children: [
      RoomSheetHeader(title: 'Join Room', onClose: () => Navigator.pop(ctx)),
      Padding(padding: const EdgeInsets.fromLTRB(18, 2, 18, 15), child: Row(children: [
        _Artwork(data: data, size: 73, radius: 12),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RoomMarquee(_name(data), style: roomText(20, weight: FontWeight.w700)),
          if (_text(data, 'hostName').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Hosted by ${_text(data, 'hostName')}', maxLines: 1,
                overflow: TextOverflow.ellipsis, style: roomText(13, color: AT.label2)),
          ],
        ])),
      ])),
      if (info.isNotEmpty)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: DecoratedBox(
          decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(13)),
          child: Column(children: [
            for (var i = 0; i < info.length; i++) ...[
              if (i > 0) const Padding(padding: EdgeInsets.only(left: 42),
                  child: Divider(color: AT.hairline, thickness: .5, height: 0)),
              info[i],
            ],
          ]),
        )),
      for (final note in notes)
        Padding(padding: const EdgeInsets.fromLTRB(20, 9, 20, 0), child: Row(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(CupertinoIcons.info_circle, color: AT.label2, size: 15),
            const SizedBox(width: 7),
            Expanded(child: Text(note, style: roomText(12, color: AT.label2))),
          ],
        )),
      if (nowPlaying != null && _text(nowPlaying, 'title').isNotEmpty) ...[
        Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
          child: Text('Now playing', style: roomText(15, weight: FontWeight.w700))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Row(children: [
          _Artwork(data: nowPlaying, size: 42),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_text(nowPlaying, 'title'), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: roomText(14, weight: FontWeight.w600)),
            if (_text(nowPlaying, 'artist').isNotEmpty)
              Text(_text(nowPlaying, 'artist'), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: roomText(12, color: AT.label2)),
          ])),
          const Icon(CupertinoIcons.waveform, size: 18, color: AppColors.accent),
        ])),
      ],
      Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 0), child: RoomPillButton(
        label: full ? 'Room full' : sameRoom ? 'Open Room' : 'Join Room',
        expand: true, onTap: full || !canJoin ? null : () => Navigator.pop(ctx, true),
      )),
    ],
  )) ?? false;
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => SizedBox(height: 43, child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(children: [
      Icon(icon, size: 18, color: AT.label2),
      const SizedBox(width: 12),
      Expanded(child: Text(label, style: roomText(14))),
      Text(value, style: roomText(13, color: AT.label2)),
    ]),
  ));
}

Future<bool> _showSwitchNotice(BuildContext context, TogetherService service, String name) async {
  return await RoomSheet.show<bool>(context, initial: .38, max: .7, builder: (ctx, sc) => ListView(
    controller: sc, padding: const EdgeInsets.only(bottom: 20), children: [
      RoomSheetHeader(title: 'Switch rooms?', onClose: () => Navigator.pop(ctx)),
      Padding(padding: const EdgeInsets.fromLTRB(18, 2, 18, 16), child: Text(
        'You’re in ${service.roomConfig?.name ?? service.roomCode}. Leave it before joining $name.',
        style: roomText(14, color: AT.label2),
      )),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Column(children: [
        RoomPillButton(label: 'Return to current room', expand: true, onTap: () => Navigator.pop(ctx, true)),
        const SizedBox(height: 8),
        RoomPillButton(label: 'Stay here', style: PillStyle.plain, expand: true, onTap: () => Navigator.pop(ctx, false)),
      ])),
    ],
  )) ?? false;
}

/// Called only for P04 server responses; other join routes keep their existing UI.
Future<String?> showDiscoverPasswordSheet(BuildContext context, {bool wrong = false}) =>
    RoomSheet.show<String>(context, initial: .48, max: .94,
      builder: (ctx, sc) => _PasswordSheet(scroll: sc, wrong: wrong));

class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet({required this.scroll, required this.wrong});
  final ScrollController scroll;
  final bool wrong;

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _controller = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.trim().isNotEmpty) Navigator.pop(context, _controller.text);
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: widget.scroll, padding: const EdgeInsets.only(bottom: 20),
    children: [
      RoomSheetHeader(title: 'Room password', onClose: () => Navigator.pop(context)),
      Padding(padding: const EdgeInsets.fromLTRB(18, 2, 18, 0), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.wrong) ...[
            Text('Wrong password. Try again.', style: roomText(13, color: AT.red)),
            const SizedBox(height: 8),
          ],
          CupertinoTextField(
            controller: _controller, obscureText: _hidden,
            autocorrect: false, enableSuggestions: false,
            placeholder: 'Password', placeholderStyle: roomText(14, color: AT.label2),
            style: roomText(15), cursorColor: AppColors.accent,
            decoration: BoxDecoration(color: AT.fill, borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            suffix: RoomRoundButton(
              icon: _hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
              tooltip: _hidden ? 'Show password' : 'Hide password',
              size: 32, hitSize: 44, iconSize: 17,
              onTap: () => setState(() => _hidden = !_hidden),
            ),
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 14),
          RoomPillButton(label: 'Join Room', expand: true,
            onTap: _controller.text.trim().isEmpty ? null : _submit),
        ],
      )),
    ],
  );
}

Future<void> showDiscoverWaitingSheet(BuildContext context) async {
  await RoomSheet.show<void>(context, initial: .38, max: .72, builder: (ctx, sc) => ListView(
    controller: sc, padding: const EdgeInsets.only(bottom: 20), children: [
      RoomSheetHeader(title: 'Join request', onClose: () => Navigator.pop(ctx)),
      Padding(padding: const EdgeInsets.fromLTRB(18, 6, 18, 0), child: Column(children: [
        const Icon(CupertinoIcons.hourglass, size: 31, color: AppColors.accent),
        const SizedBox(height: 12),
        Text('Waiting for host', style: roomText(19, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Your request to join was sent.', textAlign: TextAlign.center,
            style: roomText(13, color: AT.label2)),
        const SizedBox(height: 18),
        RoomPillButton(label: 'Done', expand: true, onTap: () => Navigator.pop(ctx)),
      ])),
    ],
  ));
}

Future<void> _showJoined(BuildContext context, String name) async {
  await RoomSheet.show<void>(context, initial: .38, max: .72, builder: (ctx, sc) => ListView(
    controller: sc, padding: const EdgeInsets.only(bottom: 20), children: [
      RoomSheetHeader(title: 'Room joined', onClose: () => Navigator.pop(ctx)),
      Padding(padding: const EdgeInsets.fromLTRB(18, 4, 18, 0), child: Column(children: [
        const Icon(CupertinoIcons.checkmark_circle, size: 34, color: AT.green),
        const SizedBox(height: 12),
        RoomMarquee(name, style: roomText(19, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('You’re listening together.', textAlign: TextAlign.center,
            style: roomText(13, color: AT.label2)),
        const SizedBox(height: 18),
        RoomPillButton(label: 'Done', expand: true, onTap: () => Navigator.pop(ctx)),
      ])),
    ],
  ));
}


/// Shared P04/P05 preview and join flow. Returns true only when the caller
/// should return to an actual active room. Never fabricates a join or
/// implicitly leaves a hosted/current room.
Future<bool> openTogetherConnectionRoom(
  BuildContext context, TogetherService service, String rawCode, {
  Future<bool> Function(String code)? onJoin,
}) async {
  final code = rawCode.trim().toUpperCase();
  if (code.isEmpty || !context.mounted) return false;
  try {
    final preview = await service.apiCall(
      'GET', '/v2/preview/${Uri.encodeComponent(code)}',
    );
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    if (preview == null) {
      appleToast(context, 'Room preview unavailable. Try again.');
      return false;
    }
    final selected = await _showPreview(
      context, preview,
      canJoin: onJoin != null || (service.inRoom && service.roomCode == code),
      sameRoom: service.inRoom && service.roomCode == code,
    );
    if (!context.mounted || !selected) return false;
    if (service.inRoom) {
      if (service.roomCode == code) return true;
      return await _showSwitchNotice(context, service, _name(preview));
    }
    final joined = await onJoin?.call(code) ?? false;
    if (!context.mounted || !joined || !service.inRoom ||
        service.roomCode != code || ModalRoute.of(context)?.isCurrent != true) return false;
    await _showJoined(context, _name(preview));
    return context.mounted;
  } catch (_) {
    if (context.mounted) appleToast(context, 'Could not open this room. Try again.');
    return false;
  }
}
