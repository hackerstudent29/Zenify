import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../services/dock_visibility.dart';
import '../../services/together_service.dart';
import 'discover_rooms_page.dart' show openTogetherConnectionRoom;
import 'recap/room_recap_screen.dart';
import 'widgets/room_chrome.dart';

typedef _Json = Map<String, dynamic>;
const _bg = Color(0xFF0C0C0E);
const _group = Color(0xFF29292E);
const _months = ['JAN','FEB','MAR','APR','MAY','JUN','JUL','AUG','SEP','OCT','NOV','DEC'];
const _weekdays = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];

List<_Json> _maps(dynamic v) => v is List
    ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
    : <_Json>[];
_Json _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String,dynamic>{};
String _str(_Json j, String k) => j[k]?.toString().trim() ?? '';
String _person(_Json j) {
  for (final key in ['displayName', 'name', 'username']) {
    final s = _str(j, key);
    if (s.isNotEmpty) return s;
  }
  return 'Listener';
}
String _id(_Json j) => _str(j,'id').isNotEmpty ? _str(j,'id') : _str(j,'userId');
_Json _profile(_Json j) => {...j, ..._map(j['user'])};
String _avatar(_Json j) => _str(j,'avatarUrl').isNotEmpty ? _str(j,'avatarUrl') : _str(j,'avatar');
String _name(_Json j) => _str(j,'name').isEmpty ? 'Party' : _str(j,'name');
String _mode(_Json j) => _str(j,'mode').toLowerCase() == 'dj' ? 'DJ' : 'Jam';
String _status(_Json j) => _str(j,'status').toUpperCase();
String _rsvp(_Json j) => _str(j,'rsvp').toUpperCase();
bool _host(_Json j) => j['isHost'] == true;
bool _upcoming(_Json j) => _status(j) == 'UPCOMING';
bool _live(_Json j) => _status(j) == 'STARTED';
bool _pending(_Json j) => !_host(j) && _upcoming(j) && _rsvp(j) == 'PENDING';
bool _past(_Json j) => !_upcoming(j) && !_live(j);
DateTime? _date(_Json j) => DateTime.tryParse(_str(j,'startsAt'))?.toLocal();
bool _ready(_Json j) => _host(j) && _upcoming(j) &&
    _date(j) != null && !_date(j)!.isAfter(DateTime.now());
String _code(_Json j) => _str(j,'roomCode').toUpperCase();
String _hostName(_Json j) {
  if (_host(j)) return 'You';
  final host = _map(j['host']);
  return host.isNotEmpty ? _person(host) :
      _str(j,'hostName').isNotEmpty ? _str(j,'hostName') : 'Host';
}
String _pad(int n) => n.toString().padLeft(2,'0');
String _time(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${_pad(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String _when(DateTime? d) {
  if (d == null) return 'Time unavailable';
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final day = _sameDay(d,now) ? 'Today' : _sameDay(d,tomorrow) ? 'Tomorrow' :
      '${_weekdays[d.weekday-1]}, ${d.day} ${_months[d.month-1]}${d.year != now.year ? ' ${d.year}' : ''}';
  return '$day · ${_time(d)}';
}
String _duration(_Json j) {
  final min = int.tryParse(_str(j,'durationMinutes'));
  if (min == null || min <= 0) return '—';
  return min % 60 == 0 ? '${min ~/ 60} hr' : '$min min';
}
String _statusLabel(_Json p) {
  if (_live(p)) return 'Live';
  if (_ready(p)) return 'Ready to start';
  if (_pending(p)) return 'Invited';
  if (_upcoming(p)) return _rsvp(p) == 'DECLINED' ? 'Declined' : 'Upcoming';
  return switch (_status(p)) {
    'CANCELLED' || 'CANCELED' => 'Cancelled',
    'ENDED' || 'COMPLETED' => 'Ended',
    _ => _str(p,'status').isEmpty ? 'Unknown' : _str(p,'status'),
  };
}

/// Existing API returns attendees as profiles; also accepts an optional nested
/// user and RSVP when the backend provides them. Never invent an attendance count.
List<_Json> _people(_Json p, {required bool invited}) {
  final result = <_Json>[];
  final seen = <String>{};
  void add(_Json raw) {
    final person = _profile(raw);
    final id = _id(person);
    if (id.isNotEmpty && !seen.add(id)) return;
    result.add(person);
  }
  for (final row in _maps(p['attendees'])) {
    final rsvp = _rsvp(row).isEmpty ? _status(row) : _rsvp(row);
    if (invited ? rsvp == 'PENDING' : !['PENDING','DECLINED','REJECTED'].contains(rsvp)) add(row);
  }
  if (invited) {
    for (final row in _maps(p['invited'])) {
      final rsvp = _rsvp(row).isEmpty ? _status(row) : _rsvp(row);
      if (rsvp.isEmpty || rsvp == 'PENDING') add(row);
    }
  }
  return result;
}
List<_Json> _going(_Json p) => _people(p, invited:false);
List<_Json> _invited(_Json p) {
  final going = _going(p).map(_id).where((id)=>id.isNotEmpty).toSet();
  return _people(p,invited:true).where((person)=>!going.contains(_id(person))).toList();
}
bool _canJoin(_Json p) => _live(p) && _code(p).isNotEmpty && _rsvp(p) != 'DECLINED' && _rsvp(p) != 'PENDING';

/// P06 — the approved Featured layout. Only page-local state; it does not
/// subscribe to playback progress, lyrics or voice streams.
class ScheduledPartiesPage extends StatefulWidget {
  const ScheduledPartiesPage({super.key, this.onJoin});
  final Future<bool> Function(String code)? onJoin;
  @override
  State<ScheduledPartiesPage> createState() => _ScheduledPartiesPageState();
}

class _ScheduledPartiesPageState extends State<ScheduledPartiesPage> {
  late final TogetherService _service = context.read<TogetherService>();
  final _scroll = ScrollController();
  List<_Json> _parties = [];
  int _tab = 0, _generation = 0;
  bool _loading = true, _failed = false, _busy = false, _sheet = false;
  Timer? _clock;
  String _readySignature = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _load(); });
    // Only rebuild when a scheduled start becomes eligible.
    _clock = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final next = _parties.where(_ready).map(_id).join(',');
      if (next != _readySignature) setState(() => _readySignature = next);
    });
  }
  @override
  void dispose() {
    _clock?.cancel();
    _scroll.dispose();
    ++_generation;
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (!mounted) return;
    setState(() { _loading = true; _failed = false; });
    _Json? result;
    try { result = await _service.apiCall('GET','/v2/parties'); } catch (_) {}
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _failed = result == null || result['parties'] is! List;
      if (!_failed) {
        _parties = _maps(result!['parties']).where((p)=>_id(p).isNotEmpty).toList();
        _readySignature = _parties.where(_ready).map(_id).join(',');
      }
    });
  }

  Future<bool> _post(String path, [_Json? body]) async {
    if (!mounted || _busy) return false;
    setState(() => _busy = true);
    _Json? result;
    try { result = await _service.apiCall('POST',path,body); } catch (_) {}
    if (!mounted) return false;
    if (result == null) {
      setState(() => _busy = false);
      appleToast(context, 'Could not complete action. Try again.');
      return false;
    }
    await _load();
    if (!mounted) return true;
    setState(() => _busy = false);
    if (_failed) appleToast(context, 'Saved. Pull down to refresh.');
    return true;
  }
  String _path(_Json p, String action) => '/v2/parties/${Uri.encodeComponent(_id(p))}/$action';

  Future<void> _create() async {
    if (_sheet || _busy) return;
    _sheet = true;
    try {
      final draft = await _showEditor(context);
      if (mounted && draft != null) {
        if (await _post('/v2/parties',draft) && mounted) {
          setState(()=>_tab=0);
          if (!_failed) appleToast(context,'Party scheduled');
        }
      }
    } finally { _sheet = false; }
  }

  Future<void> _rsvpAction(_Json p, bool accept) async {
    if (_busy || _sheet) return;
    if (!accept) {
      _sheet = true;
      bool ok = false;
      try { ok = await _confirm(context,'Decline invitation?', 'You can no longer join this invitation.', 'Decline'); }
      finally { _sheet = false; }
      if (!ok || !mounted) return;
    }
    await _post(_path(p, accept ? 'accept' : 'decline'));
  }

  Future<void> _details(_Json party, {bool attendees = false}) async {
    if (_busy || _sheet) return;
    _sheet = true;
    try {
      // The route returns an intent; network operations occur only after the
      // sheet is dismissed, so route contexts cannot be accidentally popped.
      var p = party;
      var panel = attendees ? _Panel.attendees : _Panel.details;
      while (mounted) {
        final choice = await _showDetails(context,p,panel:panel);
        if (!mounted || choice == null) return;
        if (choice == 'invite') {
          final refreshed = await _invite(p);
          if (!mounted) return;
          if (refreshed) {
            for(final latest in _parties) {
              if (_id(latest) == _id(p)) { p = latest; break; }
            }
          }
          panel = _Panel.details;
          continue;
        }
        if (choice == 'reschedule') {
          final draft = await _showEditor(context, existing:p);
          if (!mounted) return;
          if (draft != null && await _post(_path(p,'reschedule'),draft)) return;
          panel = _Panel.details;
          continue;
        }
        if (choice == 'cancel' || choice == 'decline') {
          final cancel = choice == 'cancel';
          final ok = await _confirm(context, cancel?'Cancel this party?':'Decline invitation?',
            cancel?'The scheduled session will be cancelled for everyone.':'You can no longer join this invitation.',
            cancel?'Cancel party':'Decline');
          if (!mounted) return;
          if (ok && await _post(_path(p,choice))) return;
          panel = _Panel.details;
          continue;
        }
        if (choice == 'accept') {
          await _post(_path(p,'accept'));
          return;
        }
        if (choice == 'start') { await _start(p); return; }
        if (choice == 'join') { await _join(p); return; }
        if (choice == 'recap' && _code(p).isNotEmpty) {
          await Navigator.of(context).push(CupertinoPageRoute<void>(
            builder:(_)=>RoomRecapScreen(roomRef:_code(p))));
          return;
        }
        return;
      }
    } finally { _sheet = false; }
  }

  Future<bool> _invite(_Json p) async {
    final ids = await RoomSheet.show<List<String>>(context, initial:.65,
      builder:(ctx,scroll)=>_InviteSheet(scroll:scroll, service:_service, party:p));
    if (!mounted || ids == null || ids.isEmpty || _busy) return false;
    setState(()=>_busy=true);
    var success = 0;
    // The existing server accepts one userId per invite. Avoid assuming a
    // bulk-invitation endpoint exists.
    for (final id in ids) {
      if (!mounted) break;
      try {
        if (await _service.apiCall('POST',_path(p,'invite'),{'userId':id}) != null) success++;
      } catch (_) {}
    }
    if (!mounted) return success > 0;
    await _load();
    if (!mounted) return success > 0;
    setState(()=>_busy=false);
    appleToast(context, success == ids.length ? 'Invitations sent' :
        success == 0 ? 'Could not send invitations. Try again.' :
        'Sent $success of ${ids.length}. Retry the remaining friends.');
    return success > 0;
  }

  Future<void> _start(_Json p) async {
    if (!mounted || _busy || !_ready(p)) return;
    if (_service.inRoom) {
      final back = await RoomSheet.show<bool>(context,initial:.39,max:.65,
        builder:(ctx,sc)=>ListView(controller:sc,children:[
          RoomSheetHeader(title:'Already in a room',onClose:()=>Navigator.pop(ctx,false)),
          Padding(padding:const EdgeInsets.fromLTRB(18,0,18,20),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('Leave your current room before starting this party.',style:roomText(14,color:AT.label2)),
              const SizedBox(height:12),
              RoomPillButton(label:'Return to current room',expand:true,onTap:()=>Navigator.pop(ctx,true)),
              RoomPillButton(label:'Stay here',style:PillStyle.plain,expand:true,onTap:()=>Navigator.pop(ctx,false)),
            ])),
        ]));
      if (mounted && back == true && _service.inRoom) Navigator.pop(context);
      return;
    }
    setState(()=>_busy=true);
    var ok = false;
    try { ok = await _service.startScheduledParty(_id(p)); } catch (_) {}
    if (!mounted) return;
    setState(()=>_busy=false);
    if (ok && _service.inRoom && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    } else {
      appleToast(context,'Could not start party. Try again.');
      await _load();
    }
  }

  Future<void> _join(_Json p) async {
    if (!_canJoin(p) || !mounted || _busy) return;
    setState(()=>_busy=true);
    // Shared P04/P05 preview, approval/password handling and safe switch notice.
    final ok = await openTogetherConnectionRoom(context,_service,_code(p),onJoin:widget.onJoin);
    if (!mounted) return;
    setState(()=>_busy=false);
    if (ok && _service.inRoom && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }
  Future<void> _primary(_Json p) async {
    if (_sheet || _busy) return;
    _sheet = true;
    try {
      if (_ready(p)) { await _start(p); }
      else if (_canJoin(p)) { await _join(p); }
    } finally { _sheet = false; }
  }

  List<_Json> get _up {
    final list = _parties.where((p)=>(_upcoming(p)||_live(p)) &&
        !_pending(p) && (_host(p)||_rsvp(p)!='DECLINED')).toList();
    list.sort((a,b)=>(_date(a)??DateTime(9999)).compareTo(_date(b)??DateTime(9999)));
    return list;
  }
  List<_Json> get _invitations => _parties.where(_pending).toList()
      ..sort((a,b)=>(_date(a)??DateTime(9999)).compareTo(_date(b)??DateTime(9999)));
  List<_Json> get _history => _parties.where(_past).toList()
      ..sort((a,b)=>(_date(b)??DateTime(1970)).compareTo(_date(a)??DateTime(1970)));

  void _changeTab(int? index) {
    if (index == null || index == _tab) return;
    HapticFeedback.selectionClick();
    setState(()=>_tab=index);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _row(_Json p,{bool dateTile=true}) => _PartyRow(
    party:p,dateTile:dateTile,enabled:!_busy,
    onDetails:()=>_details(p),
    onPrimary:()=>_primary(p),
    onAccept:()=>_rsvpAction(p,true),
    onDecline:()=>_rsvpAction(p,false),
  );

  List<Widget> _content() {
    if (_loading && _parties.isEmpty) return [const Padding(
      padding:EdgeInsets.only(top:64),child:Center(child:CupertinoActivityIndicator()))];
    if (_failed && _parties.isEmpty) return [
      _Empty(title:'Could not load parties', icon:CupertinoIcons.wifi_slash,
        button:'Retry',onTap:_load),
    ];
    final active = _up.where((p)=>_ready(p)||_live(p)).toList();
    final later = _up.where((p)=>!_ready(p)&&!_live(p)).toList();
    return [
      if (_failed) Padding(padding:const EdgeInsets.only(bottom:10),child:Row(children:[
        Expanded(child:Text('Could not refresh',style:roomText(13,color:AT.label2))),
        RoomPillButton(label:'Retry',compact:true,onTap:_load),
      ])),
      if (_tab==0) ...[
        if(active.isNotEmpty) ...[
          _Heading(active.any(_live)?'Happening now':'Ready to start'),
          for(final p in active) _row(p,dateTile:false),
          const SizedBox(height:12),
        ],
        if(later.isNotEmpty) ...[
          const _Heading('Next party'),
          _FeaturedParty(party:later.first, onDetails:()=>_details(later.first),
              onPeople:()=>_details(later.first,attendees:true),enabled:!_busy),
          if(later.length>1) ...[
            const SizedBox(height:16),const _Heading('Later'),
            for(final p in later.skip(1)) _row(p),
          ],
        ],
        if(active.isEmpty&&later.isEmpty)
          _Empty(title:'No upcoming parties',button:'Schedule party',onTap:_busy?null:_create),
      ] else if (_tab==1) ...[
        if (_invitations.isEmpty) const _Empty(title:'No invitations'),
        for(final p in _invitations) _row(p),
      ] else ...[
        if (_history.isEmpty) const _Empty(title:'No past parties'),
        for(final p in _history) _row(p),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pending = _invitations.length;
    return Scaffold(
      backgroundColor:_bg,
      body:SafeArea(child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(14,4,14,5),child:Row(children:[
          RoomRoundButton(icon:CupertinoIcons.chevron_left,size:36,hitSize:44,
            tooltip:'Back',onTap:()=>Navigator.maybePop(context)),
          const SizedBox(width:8),
          Expanded(child:Center(child:RoomMarquee('Scheduled Parties',style:roomText(19,weight:FontWeight.w700)))),
          const SizedBox(width:8),
          RoomRoundButton(icon:CupertinoIcons.plus,size:36,hitSize:44,tooltip:'Schedule party',
              onTap:_busy?null:_create),
        ])),
        Padding(padding:const EdgeInsets.fromLTRB(18,4,18,10),child:SizedBox(width:double.infinity,
          child:_Segment(index:_tab, labels:const ['Upcoming','Invitations','Past'],
            pendingIndex:pending>0?1:null,onChanged:_changeTab))),
        Expanded(child:RefreshIndicator(
          color:AT.accent,backgroundColor:_group,onRefresh:() async { if(!_busy) await _load(); },
          child:TweenAnimationBuilder<double>(
            key:ValueKey(_tab),tween:Tween<double>(begin:0,end:1),
            duration:roomMotion(context,180),curve:Curves.easeOutCubic,
            builder:(_,opacity,child)=>Opacity(opacity:opacity,child:child),
            child:CustomScrollView(controller:_scroll,
            physics:const AlwaysScrollableScrollPhysics(parent:BouncingScrollPhysics()),
            slivers:[
              SliverPadding(padding:const EdgeInsets.fromLTRB(18,2,18,24),sliver:
                SliverList(delegate:SliverChildListDelegate(_content()))),
            ])),
        )),
        if (_busy) const Padding(padding:EdgeInsets.only(bottom:10),child:CupertinoActivityIndicator()),
      ])),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.index,required this.labels,required this.onChanged,this.pendingIndex});
  final int index;
  final List<String> labels;
  final ValueChanged<int?> onChanged;
  final int? pendingIndex;
  @override Widget build(BuildContext context) => CupertinoSlidingSegmentedControl<int>(
    groupValue:index,backgroundColor:const Color(0xFF1E1E22),thumbColor:const Color(0xFF3A3A40),
    padding:const EdgeInsets.all(3),
    children:{for(var i=0;i<labels.length;i++) i:Padding(
      padding:const EdgeInsets.symmetric(horizontal:2,vertical:7),
      child:Row(mainAxisAlignment:MainAxisAlignment.center,mainAxisSize:MainAxisSize.min,children:[
        Flexible(child:Text(labels[i],maxLines:1,overflow:TextOverflow.ellipsis,
          style:roomText(13,color:i==index?AT.label:AT.label2,weight:FontWeight.w600))),
        if(i==pendingIndex) ...[const SizedBox(width:4),
          const DecoratedBox(decoration:BoxDecoration(color:AT.accent,shape:BoxShape.circle),child:SizedBox.square(dimension:6))],
      ]))},
    onValueChanged:onChanged,
  );
}
class _Heading extends StatelessWidget {
  const _Heading(this.label);
  final String label;
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.only(top:8,bottom:8),
    child:Text(label,style:roomText(20,weight:FontWeight.w700)));
}
class _Empty extends StatelessWidget {
  const _Empty({required this.title,this.icon=CupertinoIcons.calendar,this.button,this.onTap});
  final String title;
  final IconData icon;
  final String? button;
  final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.symmetric(vertical:48),child:Column(children:[
      Icon(icon,size:37,color:AT.label3),const SizedBox(height:12),
      Text(title,style:roomText(16,weight:FontWeight.w600),textAlign:TextAlign.center),
      if(button!=null)...[const SizedBox(height:14),RoomPillButton(label:button!,compact:true,onTap:onTap)],
    ]));
}

/// Real server artwork where present; fall back to an image already bundled
/// with Zenify. Decode at display size to avoid oversized image allocations.
class _Art extends StatelessWidget {
  const _Art({required this.party,this.size=52,this.hero=false});
  final _Json party;
  final double size;
  final bool hero;
  @override Widget build(BuildContext context) {
    final cover = _str(party,'coverUrl');
    final uri = Uri.tryParse(cover);
    final isNetwork = uri != null && ['http','https'].contains(uri.scheme) && uri.host.isNotEmpty;
    final width = ((hero?MediaQuery.sizeOf(context).width:size)*MediaQuery.devicePixelRatioOf(context)).round().clamp(1,1600).toInt();
    Widget fallback()=>Image.asset('assets/search/party.webp',fit:BoxFit.cover,cacheWidth:width,
      errorBuilder:(_,_,_)=>const ColoredBox(color:Color(0xFF352739),
        child:Center(child:Icon(CupertinoIcons.music_note,color:AT.label2,size:26))));
    return ClipRRect(borderRadius:BorderRadius.circular(hero?16:9),
      child:SizedBox(width:hero?double.infinity:size,height:hero?180:size,
        child:isNetwork?Image.network(cover,fit:BoxFit.cover,cacheWidth:width,gaplessPlayback:true,
            errorBuilder:(_,_,_)=>fallback()):fallback()));
  }
}

class _StackedPeople extends StatelessWidget {
  const _StackedPeople({required this.people,this.size=26});
  final List<_Json> people;
  final double size;
  @override Widget build(BuildContext context) {
    final count=people.length.clamp(0,4).toInt();
    if(count==0)return const SizedBox.shrink();
    final step=size*.69;
    return SizedBox(width:size+(count-1)*step,height:size,child:Stack(children:[
      for(var i=0;i<count;i++) Positioned(left:i*step,child:
        RoomProfile(name:_person(people[i]),url:_avatar(people[i]),size:size)),
    ]));
  }
}
class _FeaturedParty extends StatelessWidget {
  const _FeaturedParty({required this.party,required this.onDetails,required this.onPeople,required this.enabled});
  final _Json party;
  final VoidCallback onDetails,onPeople;
  final bool enabled;
  @override Widget build(BuildContext context) {
    final attendees = _going(party);
    final invited = _invited(party);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      RepaintBoundary(child:SpringPressable(
        onTap:enabled?onDetails:null,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
        child:ClipRRect(borderRadius:BorderRadius.circular(16),child:Stack(children:[
          _Art(party:party,hero:true),
          const Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(
            gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
              colors:[Color(0x55000000),Colors.transparent,Color(0xE9000000)],stops:[0,.35,1])))),
          Positioned(top:12,left:12,right:12,child:Align(alignment:Alignment.centerLeft,child:
            Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
              decoration:const ShapeDecoration(color:Color(0xB3222226),shape:StadiumBorder()),
              child:Row(mainAxisSize:MainAxisSize.min,children:[
                const Icon(CupertinoIcons.calendar,size:13,color:Colors.white),
                const SizedBox(width:5),
                Flexible(child:Text(_when(_date(party)),maxLines:1,overflow:TextOverflow.ellipsis,
                  style:roomText(12,color:Colors.white,weight:FontWeight.w600))),
              ])))) ,
          Positioned(left:14,right:14,bottom:14,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            RoomMarquee(_name(party),style:roomText(25,color:Colors.white,weight:FontWeight.w700)),
            const SizedBox(height:3),
            Text('${_mode(party)} · Hosted by ${_hostName(party)}',maxLines:1,overflow:TextOverflow.ellipsis,
              style:roomText(13,color:const Color(0xFFE2E2E4))),
          ])),
        ])))),
      Padding(padding:const EdgeInsets.only(top:10,bottom:4),child:Row(children:[
        Expanded(child:SpringPressable(onTap:enabled?onPeople:null,
          pressedScale:MediaQuery.disableAnimationsOf(context)?1:.97,
          child:Row(children:[
            if(attendees.isNotEmpty)...[_StackedPeople(people:attendees),const SizedBox(width:8)],
            Expanded(child:Text('${attendees.length} going${invited.isNotEmpty?' · ${invited.length} invited':''}',
              maxLines:1,overflow:TextOverflow.ellipsis,style:roomText(12,color:AT.label2))),
            if(attendees.isNotEmpty||invited.isNotEmpty) const Icon(CupertinoIcons.chevron_right,size:11,color:AT.label3),
          ]))),
        const SizedBox(width:12),
        CupertinoButton(padding:const EdgeInsets.symmetric(horizontal:18),minimumSize:const Size(44,36),
          color:Colors.white,borderRadius:BorderRadius.circular(30),
          onPressed:enabled?onDetails:null,
          child:Text('Details',style:roomText(14,color:Colors.black,weight:FontWeight.w700))),
      ])),
    ]);
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile(this.date);
  final DateTime? date;
  @override Widget build(BuildContext context)=>Container(
    width:46,height:53,decoration:BoxDecoration(color:const Color(0xFF202024),borderRadius:BorderRadius.circular(10)),
    alignment:Alignment.center,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(date==null?'—':_months[date!.month-1],style:roomText(10,color:AT.accent,weight:FontWeight.w700)),
      Text(date?.day.toString()??'—',style:roomText(22,weight:FontWeight.w700)),
    ]));
}

class _PartyRow extends StatelessWidget {
  const _PartyRow({required this.party,required this.dateTile,required this.enabled,required this.onDetails,
    required this.onPrimary,required this.onAccept,required this.onDecline});
  final _Json party;
  final bool dateTile,enabled;
  final VoidCallback onDetails,onPrimary,onAccept,onDecline;
  @override Widget build(BuildContext context) {
    final status = _statusLabel(party);
    final label = _ready(party)?'Start':_canJoin(party)?'Join':null;
    return Column(children:[
      Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
        Expanded(child:SpringPressable(onTap:enabled?onDetails:null,
          pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
          child:Row(children:[
            if(dateTile)_DateTile(_date(party)) else _Art(party:party,size:48),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(_name(party),style:roomText(16,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis),
              const SizedBox(height:3),
              Text('${_when(_date(party))} · ${_mode(party)} · ${_hostName(party)}',
                maxLines:1,overflow:TextOverflow.ellipsis,style:roomText(12,color:AT.label2)),
              if(status!='Upcoming'&&status!='Invited') ...[
                const SizedBox(height:3),
                Text(status,maxLines:1,overflow:TextOverflow.ellipsis,
                  style:roomText(11,color:_live(party)?AT.green:AT.label2,weight:FontWeight.w600)),
              ],
            ])),
          ]))),
        const SizedBox(width:8),
        if(_pending(party)) ...[
          RoomPillButton(label:'Accept',compact:true,onTap:enabled?onAccept:null),
          RoomRoundButton(icon:CupertinoIcons.xmark,size:30,hitSize:42,iconSize:13,tooltip:'Decline invitation',onTap:enabled?onDecline:null),
        ] else if(label!=null)
          RoomPillButton(label:label,compact:true,onTap:enabled?onPrimary:null)
        else
          SpringPressable(onTap:enabled?onDetails:null,child:
            const SizedBox(width:22,height:44,child:Align(alignment:Alignment.centerRight,
              child:Icon(CupertinoIcons.chevron_right,size:14,color:AT.label3)))),
      ])),
      const Padding(padding:EdgeInsets.only(left:60),child:Divider(height:1,thickness:.5,color:AT.hairline)),
    ]);
  }
}

enum _Panel { details, attendees }

Future<String?> _showDetails(BuildContext context,_Json p,{required _Panel panel}) {
  return RoomSheet.show<String>(context,
    initial: panel == _Panel.attendees ? .52 : _host(p) && _upcoming(p) ? .72 : .56,
    builder:(ctx,sc)=>_DetailsSheet(party:p,scroll:sc,initial:panel));
}

class _DetailsSheet extends StatefulWidget {
  const _DetailsSheet({required this.party,required this.scroll,required this.initial});
  final _Json party;
  final ScrollController scroll;
  final _Panel initial;
  @override State<_DetailsSheet> createState()=>_DetailsSheetState();
}
class _DetailsSheetState extends State<_DetailsSheet> {
  late _Panel _panel=widget.initial;
  Timer? _readyTimer;
  @override void initState(){
    super.initState();
    final starts=_date(widget.party);
    if(_host(widget.party)&&_upcoming(widget.party)&&starts!=null&&starts.isAfter(DateTime.now())){
      final delay=starts.difference(DateTime.now());
      _readyTimer=Timer(delay.isNegative?Duration.zero:delay,(){if(mounted)setState((){});});
    }
  }
  @override void dispose(){_readyTimer?.cancel();super.dispose();}
  void _switch(_Panel panel) {
    if (_panel==panel)return;
    HapticFeedback.selectionClick();
    if(widget.scroll.hasClients)widget.scroll.jumpTo(0);
    setState(()=>_panel=panel);
  }
  @override Widget build(BuildContext context) {
    final attending=_panel==_Panel.attendees;
    return ListView(controller:widget.scroll,
      padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+14),
      children:[
        RoomSheetHeader(title:attending?'Attendees':'Party details',
          leading:attending?RoomRoundButton(icon:CupertinoIcons.chevron_left,
            size:34,hitSize:40,tooltip:'Party details',onTap:()=>_switch(_Panel.details)):null,
          onClose:()=>Navigator.pop(context)),
        Padding(padding:const EdgeInsets.fromLTRB(18,4,18,6),
          child:AnimatedSwitcher(duration:roomMotion(context,220),
            switchInCurve:Curves.easeOutCubic,switchOutCurve:Curves.easeInCubic,
            layoutBuilder:(current,previous)=>Stack(alignment:Alignment.topCenter,children:[
              for(final child in previous)IgnorePointer(child:child),
              ?current,
            ]),
            transitionBuilder:(child,animation)=>FadeTransition(opacity:animation,
              child:SlideTransition(position:Tween<Offset>(
                begin:const Offset(.035,0),end:Offset.zero).animate(animation),child:child)),
            child:attending
              ? _AttendeeBody(key:const ValueKey('attendees'),party:widget.party)
              : _DetailsBody(key:const ValueKey('details'),party:widget.party,
                  onAttendees:()=>_switch(_Panel.attendees)))),
      ]);
  }
}

class _DetailsBody extends StatelessWidget {
  const _DetailsBody({super.key,required this.party,required this.onAttendees});
  final _Json party;
  final VoidCallback onAttendees;
  @override Widget build(BuildContext context) {
    void action(String value)=>Navigator.pop(context,value);
    final going=_going(party), invited=_invited(party);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        _Art(party:party,size:62),const SizedBox(width:11),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          RoomMarquee(_name(party),style:roomText(20,weight:FontWeight.w700)),
          const SizedBox(height:3),
          Text('Hosted by ${_hostName(party)}',style:roomText(13,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
          SpringPressable(onTap:onAttendees,child:Padding(
            padding:const EdgeInsets.only(top:7),child:Row(children:[
              if(going.isNotEmpty)...[_StackedPeople(people:going,size:23),const SizedBox(width:6)],
              Expanded(child:Text('${going.length} going${invited.isNotEmpty?' · ${invited.length} invited':''}',
                maxLines:1,overflow:TextOverflow.ellipsis,style:roomText(12,color:AT.label2))),
              const Icon(CupertinoIcons.chevron_right,size:12,color:AT.label3),
            ]))),
        ])),
      ]),
      const SizedBox(height:16),
      _Inset(children:[
        _MenuRow(icon:CupertinoIcons.calendar,title:'Starts',value:_when(_date(party))),
        _MenuRow(icon:CupertinoIcons.waveform,title:'Session',value:_mode(party)),
        _MenuRow(icon:CupertinoIcons.clock,title:'Duration',value:_duration(party)),
        _MenuRow(icon:CupertinoIcons.info_circle,title:'Status',value:_statusLabel(party)),
      ]),
      if(_host(party)&&_upcoming(party)) ...[
        const SizedBox(height:12),
        _Inset(children:[
          _MenuRow(icon:CupertinoIcons.person_add,title:'Invite Friends',onTap:()=>action('invite')),
          _MenuRow(icon:CupertinoIcons.calendar,title:'Reschedule',onTap:()=>action('reschedule')),
          _MenuRow(icon:CupertinoIcons.xmark_circle,title:'Cancel Party',destructive:true,onTap:()=>action('cancel')),
        ]),
        const SizedBox(height:12),
        RoomPillButton(label:'Start Party',expand:true,onTap:_ready(party)?()=>action('start'):null),
        if(!_ready(party))Padding(padding:const EdgeInsets.only(top:7),child:Text('Available at the scheduled time.',
            textAlign:TextAlign.center,style:roomText(12,color:AT.label2))),
      ] else if(_pending(party)) ...[
        const SizedBox(height:14),
        Row(children:[
          Expanded(child:RoomPillButton(label:'Decline',style:PillStyle.destructive,expand:true,onTap:()=>action('decline'))),
          const SizedBox(width:9),
          Expanded(child:RoomPillButton(label:'Accept invitation',expand:true,onTap:()=>action('accept'))),
        ]),
      ] else if(_canJoin(party)) ...[
        const SizedBox(height:14),RoomPillButton(label:'Join Room',expand:true,onTap:()=>action('join')),
      ] else if(_past(party)&&_code(party).isNotEmpty&&!['CANCELLED','CANCELED'].contains(_status(party))) ...[
        const SizedBox(height:14),RoomPillButton(label:'View recap',expand:true,onTap:()=>action('recap')),
      ],
    ]);
  }
}

class _Inset extends StatelessWidget {
  const _Inset({required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context)=>ClipRRect(borderRadius:BorderRadius.circular(13),child:
    ColoredBox(color:_group,child:Column(children:[
      for(var i=0;i<children.length;i++)...[
        if(i>0)const Padding(padding:EdgeInsets.only(left:43),child:Divider(height:1,thickness:.5,color:AT.hairline)),
        children[i],
      ],
    ])));
}
class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon,required this.title,this.value,this.onTap,this.destructive=false});
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final bool destructive;
  @override Widget build(BuildContext context){
    final color=destructive?AT.red:AT.label;
    return SpringPressable(onTap:onTap,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),child:ConstrainedBox(
        constraints:const BoxConstraints(minHeight:24),child:Row(children:[
          SizedBox(width:22,child:Icon(icon,size:18,color:destructive?AT.red:AT.label2)),
          const SizedBox(width:10),
          Expanded(child:Text(title,style:roomText(15,color:color,weight:FontWeight.w500),maxLines:1,overflow:TextOverflow.ellipsis)),
          if(value!=null)...[const SizedBox(width:8),
            Flexible(flex:2,child:Text(value!,style:roomText(13,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.right))],
          if(onTap!=null)...[const SizedBox(width:7),const SizedBox(width:15,
            child:Icon(CupertinoIcons.chevron_right,size:13,color:AT.label3))],
        ]),
      )));
  }
}

class _AttendeeBody extends StatelessWidget {
  const _AttendeeBody({super.key,required this.party});
  final _Json party;
  @override Widget build(BuildContext context){
    final going=_going(party),invited=_invited(party);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(going.isNotEmpty)...[
        _Heading('Going · ${going.length}'),
        for(final person in going) _PersonRow(person:person,status:'Going'),
      ],
      if(invited.isNotEmpty)...[
        _Heading('Invited · ${invited.length}'),
        for(final person in invited) _PersonRow(person:person,status:'Pending'),
      ],
      if(going.isEmpty&&invited.isEmpty)const _Empty(title:'No attendees yet',icon:CupertinoIcons.person_2),
      if(_host(party)&&_upcoming(party))...[
        const SizedBox(height:14),
        RoomPillButton(label:'Invite Friends',expand:true,onTap:()=>Navigator.pop(context,'invite')),
      ],
    ]);
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.person,this.status,this.trailing,this.onTap});
  final _Json person;
  final String? status;
  final Widget? trailing;
  final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>SpringPressable(onTap:onTap,
    pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
    child:Column(children:[
      Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
        RoomProfile(name:_person(person),url:_avatar(person),size:43),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_person(person),style:roomText(15,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis),
          if(_str(person,'username').isNotEmpty)
            Text('@${_str(person,'username').replaceFirst(RegExp(r'^@'),'')}',style:roomText(12,color:AT.label2),
              maxLines:1,overflow:TextOverflow.ellipsis),
        ])),
        if(status!=null)Text(status!,style:roomText(12,color:status=='Going'?AT.green:AT.label2)),
        if(trailing!=null)...[const SizedBox(width:8),trailing!],
      ])),
      const Padding(padding:EdgeInsets.only(left:53),child:Divider(height:1,thickness:.5,color:AT.hairline)),
    ]));
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.scroll,required this.service,required this.party});
  final ScrollController scroll;
  final TogetherService service;
  final _Json party;
  @override State<_InviteSheet> createState()=>_InviteSheetState();
}
class _InviteSheetState extends State<_InviteSheet>{
  List<_Json> _friends=[];
  final _selected=<String>{};
  final _search=TextEditingController();
  bool _loading=true,_failed=false;
  @override void initState(){super.initState();_load();}
  @override void dispose(){_search.dispose();super.dispose();}
  Future<void> _load() async {
    setState((){_loading=true;_failed=false;});
    _Json? data;
    try{data=await widget.service.apiCall('GET','/v2/social');}catch(_){}
    if(!mounted)return;
    final seen=<String>{};
    setState((){
      _loading=false;_failed=data==null||data['friends'] is! List;
      _friends=_maps(data?['friends']).map(_profile).where((p)=>_id(p).isNotEmpty&&seen.add(_id(p))).toList();
    });
  }
  @override Widget build(BuildContext context){
    final existing={..._going(widget.party).map(_id),..._invited(widget.party).map(_id),_id(_map(widget.party['host']))};
    final query=_search.text.trim().toLowerCase();
    final filtered=_friends.where((p)=>_person(p).toLowerCase().contains(query)||_str(p,'username').toLowerCase().contains(query)).toList();
    return ListView(controller:widget.scroll,padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+14),children:[
      RoomSheetHeader(title:'Invite Friends',onClose:()=>Navigator.pop(context)),
      Padding(padding:const EdgeInsets.fromLTRB(18,2,18,12),child:CupertinoSearchTextField(
        controller:_search,placeholder:'Search friends',style:roomText(15),
        backgroundColor:_group,onChanged:(_)=>setState((){}))),
      Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(_loading)const Padding(padding:EdgeInsets.all(24),child:Center(child:CupertinoActivityIndicator()))
        else if(_failed)_Empty(title:'Could not load friends',button:'Retry',onTap:_load)
        else if(filtered.isEmpty)_Empty(title:query.isEmpty?'No friends yet':'No matching friends',icon:CupertinoIcons.person_2)
        else for(final person in filtered)
          _PersonRow(person:person,status:existing.contains(_id(person))?'Already invited':null,
            trailing:existing.contains(_id(person))?null:Icon(
              _selected.contains(_id(person))?CupertinoIcons.checkmark_circle_fill:CupertinoIcons.circle,
              size:23,color:_selected.contains(_id(person))?AT.accent:AT.label3),
            onTap:existing.contains(_id(person))?null:()=>setState((){
              if(!_selected.add(_id(person)))_selected.remove(_id(person));
            })),
        const SizedBox(height:14),
        RoomPillButton(label:_selected.isEmpty?'Send invitations':'Send ${_selected.length} invitation${_selected.length==1?'':'s'}',
          expand:true,onTap:_selected.isEmpty?null:()=>Navigator.pop(context,_selected.toList())),
      ])),
    ]);
  }
}

Future<bool> _confirm(BuildContext context,String title,String message,String action) async =>
    await RoomSheet.show<bool>(context,initial:.35,max:.67,builder:(ctx,sc)=>ListView(controller:sc,children:[
      RoomSheetHeader(title:title,onClose:()=>Navigator.pop(ctx,false)),
      Padding(padding:const EdgeInsets.fromLTRB(18,0,18,18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(message,style:roomText(14,color:AT.label2)),
        const SizedBox(height:14),
        RoomPillButton(label:action,style:PillStyle.destructive,expand:true,onTap:()=>Navigator.pop(ctx,true)),
        RoomPillButton(label:'Keep',style:PillStyle.plain,expand:true,onTap:()=>Navigator.pop(ctx,false)),
      ])),
    ]))??false;

/// The editor uses the same rounded frosted surface as RoomSheet but protects
/// unfinished edits from barrier taps and an accidental downward swipe.
/// Close/back requests can explicitly discard; all other party sheets drag.
Future<_Json?> _showEditor(BuildContext context,{_Json? existing}) {
  HapticFeedback.selectionClick();
  final reduced=MediaQuery.disableAnimationsOf(context);
  return DockVisibility.runModal(()=>showModalBottomSheet<_Json>(
    context:context,useRootNavigator:true,isScrollControlled:true,
    backgroundColor:Colors.transparent,barrierColor:Colors.black54,
    isDismissible:false,enableDrag:false,useSafeArea:false,
    sheetAnimationStyle:AnimationStyle(duration:reduced?Duration.zero:const Duration(milliseconds:360),
      reverseDuration:reduced?Duration.zero:const Duration(milliseconds:250)),
    builder:(ctx)=>AnimatedPadding(duration:roomMotion(ctx,220),curve:Curves.easeOutCubic,
      padding:EdgeInsets.only(top:MediaQuery.paddingOf(ctx).top+8,bottom:MediaQuery.viewInsetsOf(ctx).bottom),
      child:AppleBlur(sigma:24,tint:const Color(0xED1C1C21),borderRadius:const BorderRadius.vertical(top:Radius.circular(28)),
        child:_PartyEditor(existing:existing))),
  ));
}

class _PartyEditor extends StatefulWidget {
  const _PartyEditor({this.existing});
  final _Json? existing;
  @override State<_PartyEditor> createState()=>_PartyEditorState();
}
class _PartyEditorState extends State<_PartyEditor>{
  late final _name=TextEditingController(text:widget.existing==null?'':_nameOfExisting());
  String _nameOfExisting()=>_str(widget.existing!,'name');
  late DateTime _starts=_initialDate();
  late final DateTime _originalStarts=_starts;
  int _modeIndex=0,_durationIndex=1;
  bool _closing=false;
  bool get _editing=>widget.existing!=null;
  bool get _dirty=>_editing?_starts!=_originalStarts:_name.text.isNotEmpty||_modeIndex!=0||_durationIndex!=1||_starts!=_originalStarts;
  bool get _valid=>(_editing||_name.text.trim().isNotEmpty)&&_starts.isAfter(DateTime.now());
  DateTime _initialDate(){
    final now=DateTime.now();
    final fallback=DateTime(now.year,now.month,now.day,now.hour,now.minute).add(const Duration(hours:1));
    final d=widget.existing==null?null:_date(widget.existing!);
    return d!=null&&d.isAfter(now)?d:fallback;
  }
  @override void initState(){super.initState();_originalStarts;_name;}
  @override void dispose(){_name.dispose();super.dispose();}
  Future<void> _close() async {
    if(_closing)return;
    _closing=true;
    FocusScope.of(context).unfocus();
    bool discard=!_dirty;
    if(!discard){
      discard=await showCupertinoDialog<bool>(context:context,builder:(ctx)=>CupertinoAlertDialog(
        title:const Text('Discard changes?'),
        actions:[
          CupertinoDialogAction(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep editing')),
          CupertinoDialogAction(isDestructiveAction:true,onPressed:()=>Navigator.pop(ctx,true),child:const Text('Discard')),
        ]))??false;
    }
    _closing=false;
    if(mounted&&discard)Navigator.pop(context);
  }
  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final result=await RoomSheet.show<DateTime>(context,initial:.69,max:.94,
      builder:(ctx,sc)=>_DateSheet(scroll:sc,initial:_starts));
    if(mounted&&result!=null)setState(()=>_starts=result);
  }
  void _save(){
    if(!_valid){setState((){});return;}
    FocusScope.of(context).unfocus();
    // Reschedule sends only the changed start time; the existing API handles
    // name/mode/duration on creation.
    Navigator.pop(context,<String,dynamic>{
      if(!_editing)...{'name':_name.text.trim(),'mode':_modeIndex==1?'dj':'collab',
        'durationMinutes':[30,60,120][_durationIndex]},
      'startsAt':_starts.toUtc().toIso8601String(),
    });
  }
  @override Widget build(BuildContext context)=>PopScope(
    canPop:false,onPopInvokedWithResult:(didPop,_) {if(!didPop)_close();},
    child:SafeArea(top:false,child:SingleChildScrollView(
      physics:const BouncingScrollPhysics(),child:Column(mainAxisSize:MainAxisSize.min,children:[
        GestureDetector(onVerticalDragEnd:(d){if((d.primaryVelocity??0)>250)_close();},
          child:Center(child:Padding(padding:const EdgeInsets.only(top:9,bottom:4),child:
            Container(width:34,height:4,decoration:BoxDecoration(color:AT.label3,borderRadius:BorderRadius.circular(4)))))),
        RoomSheetHeader(title:_editing?'Reschedule Party':'Schedule Party',onClose:_close),
        Padding(padding:const EdgeInsets.fromLTRB(18,5,18,18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(!_editing)...[
            CupertinoTextField(controller:_name,placeholder:'Party name',maxLength:100,
              textCapitalization:TextCapitalization.sentences,style:roomText(16),
              prefix:const Padding(padding:EdgeInsets.only(left:12),child:Icon(CupertinoIcons.music_note,size:18,color:AT.label2)),
              padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:_group,borderRadius:BorderRadius.circular(13)),
              onChanged:(_)=>setState((){})),
            const SizedBox(height:13),Text('Session',style:roomText(13,color:AT.label2,weight:FontWeight.w600)),
            const SizedBox(height:6),_Segment(index:_modeIndex,labels:const ['Jam','DJ'],
              onChanged:(v){if(v!=null)setState(()=>_modeIndex=v);}),
            const SizedBox(height:13),Text('Duration',style:roomText(13,color:AT.label2,weight:FontWeight.w600)),
            const SizedBox(height:6),_Segment(index:_durationIndex,labels:const ['30 min','1 hour','2 hours'],
              onChanged:(v){if(v!=null)setState(()=>_durationIndex=v);}),
            const SizedBox(height:15),
          ],
          _Inset(children:[_MenuRow(icon:CupertinoIcons.calendar,title:'Starts',value:_when(_starts),onTap:_pickDate)]),
          if(!_starts.isAfter(DateTime.now()))Padding(padding:const EdgeInsets.only(top:7),
            child:Text('Choose a future date and time.',style:roomText(12,color:AT.red))),
          const SizedBox(height:13),
          RoomPillButton(label:_editing?'Save changes':'Schedule Party',expand:true,onTap:_valid?_save:null),
        ])),
      ])),
    ));
}

class _DateSheet extends StatefulWidget {
  const _DateSheet({required this.scroll,required this.initial});
  final ScrollController scroll;
  final DateTime initial;
  @override State<_DateSheet> createState()=>_DateSheetState();
}
class _DateSheetState extends State<_DateSheet> {
  late final DateTime _minimum=DateTime.now();
  late DateTime _date=widget.initial.isAfter(_minimum)?widget.initial:_minimum.add(const Duration(minutes:1));
  late final DateTime _pickerInitial=_date;
  DateTime? _calendarInitial;
  bool _showCalendar=false;
  @override Widget build(BuildContext context) {
    final valid=_date.isAfter(DateTime.now());
    return ListView(controller:widget.scroll,padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+14),children:[
      RoomSheetHeader(title:'Date & Time',onClose:()=>Navigator.pop(context)),
      Padding(padding:const EdgeInsets.fromLTRB(18,2,18,12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _Inset(children:[_MenuRow(icon:CupertinoIcons.calendar,title:'Date',
          value:'${_date.day} ${_months[_date.month-1]} ${_date.year}',
          onTap:()=>setState((){
            _showCalendar=!_showCalendar;
            if(_showCalendar)_calendarInitial=DateTime(_date.year,_date.month,_date.day);
          }))]),
        AnimatedSize(duration:roomMotion(context,240),curve:Curves.easeOutCubic,alignment:Alignment.topCenter,
          child:_showCalendar?SizedBox(height:158,child:CupertinoDatePicker(
            mode:CupertinoDatePickerMode.date,
            initialDateTime:_calendarInitial!,
            minimumDate:DateTime(_minimum.year,_minimum.month,_minimum.day),
            onDateTimeChanged:(d)=>setState(()=>_date=DateTime(d.year,d.month,d.day,_date.hour,_date.minute)),
          )):const SizedBox.shrink()),
        const SizedBox(height:10),
        Text('Time',style:roomText(13,color:AT.label2,weight:FontWeight.w600)),
        SizedBox(height:154,child:CupertinoDatePicker(
          mode:CupertinoDatePickerMode.time,use24hFormat:false,initialDateTime:_pickerInitial,
          onDateTimeChanged:(d)=>setState(()=>_date=DateTime(_date.year,_date.month,_date.day,d.hour,d.minute)),
        )),
        if(!valid)Text('Choose a future date and time.',style:roomText(12,color:AT.red))
        else Text(_when(_date),style:roomText(13,color:AT.label2),textAlign:TextAlign.center),
        const SizedBox(height:12),
        RoomPillButton(label:'Done',expand:true,onTap:valid?(){
          if(_date.isAfter(DateTime.now()))Navigator.pop(context,_date);
          else setState((){});
        }:null),
      ])),
    ]);
  }
}
