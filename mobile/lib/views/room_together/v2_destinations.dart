import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../services/together_service.dart';
import 'discover_rooms_page.dart';
import 'social_connections_page.dart';
import 'scheduled_parties_page.dart';
import 'invitations_page.dart';

typedef Json = Map<String, dynamic>;
List<Json> _rows(dynamic raw) => raw is List ? raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : [];
String _s(Json j, String k, [String fallback = '']) => j[k]?.toString() ?? fallback;
String _person(Json j) => _s(j, 'displayName', _s(j, 'name', _s(j, 'username', 'Listener')));
String _mode(Json j) => _s(j, 'mode') == 'dj' ? 'DJ' : 'Jam';
String _date(DateTime d) => '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')} · ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';

/// Single entry point for the redesigned Room Together destinations.
class TogetherDestination extends StatelessWidget {
  const TogetherDestination({
    super.key, required this.title, this.onJoin, this.onJoinInvitation,
    this.invitationSession,
  });
  final String title;
  final Future<bool> Function(String code)? onJoin;
  final JoinInvitation? onJoinInvitation;
  final InvitationInboxSession? invitationSession;

  @override
  Widget build(BuildContext context) {
    return switch (title) {
      'Discover Rooms' => DiscoverRoomsPage(onJoin: onJoin),
      'Social' => SocialConnectionsPage(onJoin: onJoin),
      'Scheduled Parties' => ScheduledPartiesPage(onJoin: onJoin),
      'Invitations' => invitationSession != null
        ? InvitationsPage(session: invitationSession!, onJoin: onJoinInvitation)
        : _StandaloneInvitations(onJoin: onJoinInvitation),
      _ => Scaffold(
        backgroundColor: AT.bg,
        body: SafeArea(child: Center(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: AT.title2),
            const SizedBox(height: 12),
            PillButton(label: 'Back', onTap: () => Navigator.maybePop(context)),
          ],
        ))),
      ),
    };
  }
}

/// Keeps other existing callers source-compatible without leaking a
/// session object if they do not pass the lobby-owned inbox.
class _StandaloneInvitations extends StatefulWidget {
  const _StandaloneInvitations({this.onJoin});
  final JoinInvitation? onJoin;
  @override State<_StandaloneInvitations> createState() => _StandaloneInvitationsState();
}
class _StandaloneInvitationsState extends State<_StandaloneInvitations> {
  final _session = InvitationInboxSession();
  @override void dispose() { _session.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => InvitationsPage(session: _session, onJoin: widget.onJoin);
}

Future<bool> showTogetherJoinPreview(BuildContext context,TogetherService service,String code) async {
  final data=await service.apiCall('GET','/v2/preview/${Uri.encodeComponent(code)}');
  if(!context.mounted)return false;
  if(data==null){appleToast(context,'Room preview unavailable: ${service.lastRoomError??'try again'}');return false;}
  final cover = _s(data, 'coverUrl');
  final nowPlaying = data['nowPlaying'] is Map ? Map<String, dynamic>.from(data['nowPlaying'] as Map) : null;
  final choice=await AppleSheet.show<bool>(context,initial:.62,builder:(ctx,sc)=>ListView(controller:sc,children:[
    SheetHeader(title:'Join Room',onClose:()=>Navigator.pop(ctx)),
    Padding(padding:const EdgeInsets.fromLTRB(20,0,20,16),child:Row(children:[
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 55,
          height: 55,
          child: cover.startsWith('https://')
              ? Image.network(cover, fit: BoxFit.cover, errorBuilder: (_, _, _) => const IconTile(CupertinoIcons.music_note, size: 55))
              : const IconTile(CupertinoIcons.music_note, size: 55),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_s(data,'name','Room'),style:AT.title2, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (_s(data, 'hostName').isNotEmpty) Text('Hosted by ${_s(data, 'hostName')}', style: AT.subhead, maxLines: 1, overflow: TextOverflow.ellipsis),
      ])),
    ])),
    GroupedSection(children:[
      if(data['mode']!=null)AppleRow(leading: const IconTile(CupertinoIcons.waveform, size: 28), title:'Session',trailing:Text(_mode(data),style:AT.subhead)),
      if(data['count']!=null)AppleRow(leading: const IconTile(CupertinoIcons.person_2, size: 28), title:'Participants',trailing:Text('${_s(data,'count')}/${_s(data,'capacity')}',style:AT.subhead)),
      AppleRow(leading: const IconTile(CupertinoIcons.lock, size: 28), title:'Access',trailing:Text(data['visibility']=='PRIVATE'?'Private':'Public',style:AT.subhead)),
      if(data['hasPassword']==true)const AppleRow(leading: IconTile(CupertinoIcons.lock_shield, size: 28), title:'Password required'),
      if(data['inviteMode']=='APPROVAL')const AppleRow(leading: IconTile(CupertinoIcons.hand_raised, size: 28), title:'Host approval required'),
    ]),
    if (nowPlaying != null)
      GroupedSection(title: 'Now playing', children: [
        AppleRow(
          leading: _artStatic(nowPlaying, size: 40),
          title: _s(nowPlaying, 'title', 'Playing'),
          subtitle: _s(nowPlaying, 'artist'),
        ),
      ]),
    Padding(padding:const EdgeInsets.fromLTRB(20, 8, 20, 20),child:PillButton(label:'Join Room',expand:true,onTap:()=>Navigator.pop(ctx,true))),
  ]));
  if (choice != true || !context.mounted) return false;
  if (service.inRoom && service.roomCode != code.toUpperCase()) {
    final confirmSwitch = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Switch rooms?'),
        content: Text('You are currently in ${service.roomConfig?.name ?? service.roomCode}. Join ${_s(data, 'name', code)} instead?'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Switch')),
        ],
      ),
    );
    return confirmSwitch ?? false;
  }
  return true;
}

Widget _artStatic(Json j, {double size = 40}) => ClipRRect(
  borderRadius: BorderRadius.circular(8),
  child: SizedBox(
    width: size,
    height: size,
    child: _s(j, 'coverUrl').startsWith('https://')
        ? Image.network(_s(j, 'coverUrl'), fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AT.surfaceHi, child: Icon(CupertinoIcons.music_note, color: AT.label2, size: 18)))
        : const ColoredBox(color: AT.surfaceHi, child: Icon(CupertinoIcons.music_note, color: AT.label2, size: 18)),
  ),
);

/// Compact live shelves for the home screen. Empty/error states reflect API results.
class TogetherHubShelves extends StatefulWidget {
  const TogetherHubShelves({super.key, required this.service, required this.open, this.onJoin});
  final TogetherService service;
  final void Function(String) open;
  final Future<bool> Function(String code)? onJoin;
  @override State<TogetherHubShelves> createState() => _TogetherHubShelvesState();
}
class _TogetherHubShelvesState extends State<TogetherHubShelves> {
  late final Future<List<Json?>> _data;
  @override void initState() {
    super.initState();
    _data = Future.wait([
      widget.service.apiCall('GET','/v2/discover?scope=friends'),
      widget.service.apiCall('GET','/v2/discover?scope=all'),
      widget.service.apiCall('GET','/v2/parties'),
      widget.service.apiCall('GET','/v2/social'),
    ]);
  }
  Future<void> _previewAndJoin(String code) async {
    if (code.isEmpty) return;
    final ok = await showTogetherJoinPreview(context, widget.service, code);
    if (ok && mounted) await widget.onJoin?.call(code);
  }
  Widget _discoverRooms(Json? data) {
    final rooms = _rows(data?['rooms']).take(2).toList();
    return GroupedSection(title: 'Discover rooms', children: [
      for (final r in rooms)
        AppleRow(
          leading: _artStatic(r, size: 48),
          title: _s(r, 'name', 'Room'),
          subtitle: '${_mode(r)} · ${_s(r, 'count', '0')} listening',
          trailing: PillButton(
            label: 'Join',
            compact: true,
            onTap: () => _previewAndJoin(_s(r, 'code')),
          ),
          onTap: () => _previewAndJoin(_s(r, 'code')),
        ),
      AppleRow(
        title: 'Explore all rooms',
        subtitle: data == null ? 'Open to refresh' : rooms.isEmpty ? 'No active rooms yet' : null,
        chevron: true,
        onTap: () => widget.open('Discover Rooms'),
      ),
    ]);
  }
  @override Widget build(BuildContext context) => FutureBuilder<List<Json?>>(future:_data,builder:(ctx,snap){
    final data=snap.data;
    final friends = _rows(data?[3]?['friends']);
    final parties=_rows(data?[2]?['parties']).where((p)=>p['status']=='UPCOMING').take(2).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children:[
      if (friends.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Row(
            children: [
              const Expanded(child: Text('Friends', style: AT.title3)),
              SpringPressable(
                onTap: () => widget.open('Social'),
                child: Text('See All', style: AT.subhead.copyWith(color: AT.accent)),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 82,
          child: ListView.separated(
      addAutomaticKeepAlives: false,
      // ignore: deprecated_member_use
      cacheExtent: 0,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: friends.length.clamp(0, 10),
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, i) {
              final f = friends[i];
              return SpringPressable(
                onTap: () => widget.open('Social'),
                child: SizedBox(
                  width: 56,
                  child: Column(
                    children: [
                      Avatar(name: _person(f), size: 47, dot: f['online'] == true ? AT.green : null),
                      const SizedBox(height: 5),
                      Text(_person(f), style: AT.micro, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
      _discoverRooms(data?[1]),
      GroupedSection(title:'Upcoming parties',children:[
        for(final p in parties) ...[
          Builder(builder: (_) {
            final dt = DateTime.tryParse(_s(p, 'startsAt'))?.toLocal();
            return AppleRow(
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: AT.surfaceHi, borderRadius: BorderRadius.circular(9)),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(dt == null ? '—' : ['MON','TUE','WED','THU','FRI','SAT','SUN'][dt.weekday - 1], style: AT.micro.copyWith(color: AT.accent)),
                    Text(dt?.day.toString() ?? '—', style: AT.headline),
                  ],
                ),
              ),
              title: _s(p, 'name'),
              subtitle: dt == null ? 'Upcoming' : _date(dt),
              chevron: true,
              onTap: () => widget.open('Scheduled Parties'),
            );
          }),
        ],
        AppleRow(title:'Scheduled Parties',chevron:true,onTap:()=>widget.open('Scheduled Parties')),
      ]),
    ]);
  });
}
