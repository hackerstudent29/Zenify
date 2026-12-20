import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../services/auth_state.dart';
import '../../services/room_deep_links.dart';
import '../../services/together_service.dart';
import 'widgets/room_chrome.dart';

typedef _Json = Map<String, dynamic>;
typedef JoinInvitation = Future<bool> Function(String code, String? token);
const _bg = Color(0xFF0C0C0E);
const _inset = Color(0xFF29292E);

List<_Json> _rows(dynamic raw) => raw is List
    ? raw.whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList()
    : <_Json>[];
_Json _map(dynamic raw) => raw is Map ? Map<String,dynamic>.from(raw) : <String,dynamic>{};
String _text(_Json row,String key) => row[key]?.toString().trim() ?? '';
String _id(_Json row) => _text(row,'id');
String _upper(_Json row,String key) => _text(row,key).toUpperCase();
String _person(_Json row) {
  for(final key in ['displayName','name','username']) {
    final value=_text(row,key);
    if(value.isNotEmpty)return value;
  }
  return 'Listener';
}
String _avatar(_Json p) => _text(p,'avatarUrl').isNotEmpty?_text(p,'avatarUrl'):_text(p,'avatar');
_Json _profile(_Json p)=>{...p,..._map(p['user'])};
String _name(_Json p,String fallback)=>_text(p,'name').isEmpty?fallback:_text(p,'name');
String _host(_Json p) {
  final host=_map(p['host']);
  return host.isNotEmpty?_person(host):_text(p,'hostName');
}
String _mode(_Json p)=>switch(_text(p,'mode').toLowerCase()){
  'dj'=>'DJ','collab'||'jam'=>'Jam',_=>'',
};
String _joinText(Iterable<String> values)=>values.where((v)=>v.isNotEmpty).join(' · ');
String _username(_Json p) {
  final value=_text(p,'username');
  return value.isEmpty?'':value.startsWith('@')?value:'@$value';
}
String _date(_Json p) {
  final d=DateTime.tryParse(_text(p,'startsAt'))?.toLocal();
  if(d==null)return 'Time unavailable';
  const days=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
  const months=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  final h=d.hour%12==0?12:d.hour%12;
  final minute=d.minute.toString().padLeft(2,'0');
  return '${days[d.weekday-1]}, ${d.day} ${months[d.month-1]} · $h:$minute ${d.hour<12?'AM':'PM'}';
}
String _duration(_Json p) {
  final n=int.tryParse(_text(p,'durationMinutes'));
  if(n==null||n<=0)return '—';
  return n%60==0?'${n~/60} hour${n==60?'':'s'}':'$n min';
}
String _ago(DateTime? date) {
  if(date==null)return '';
  final n=DateTime.now().difference(date.toLocal());
  if(n.inMinutes<=0)return 'Just now';
  if(n.inMinutes<60)return '${n.inMinutes} min ago';
  if(n.inHours<24)return '${n.inHours} hr ago';
  if(n.inDays==1)return 'Yesterday';
  return '${n.inDays} days ago';
}
DateTime? _requestDate(_Json p)=>DateTime.tryParse(_text(p,'createdAt'));
List<_Json> _attendees(_Json p) {
  final ids=<String>{};
  return _rows(p['attendees']).where((raw){
    final status=_upper(raw,'rsvp').isNotEmpty?_upper(raw,'rsvp'):_upper(raw,'status');
    if(['PENDING','DECLINED','REJECTED'].contains(status))return false;
    final person=_profile(raw);
    final id=_id(person).isNotEmpty?_id(person):_text(person,'userId');
    return id.isEmpty||ids.add(id);
  }).map(_profile).toList();
}

enum _Kind { room, party, friend }
class _History {
  const _History(this.kind,this.data,this.status,this.at);
  final _Kind kind;
  final _Json data;
  final String status;
  final DateTime at;
}
class _RoomInvite {
  _RoomInvite(this.link):received=DateTime.now();
  RoomLink link;
  final DateTime received;
  _Json? preview;
  String? error;
  bool attempted=false;
  bool waiting=false;
  String get code=>link.code;
  String get title=>_name(preview??{},'Room $code');
  _Json get safeData=>{...?preview,'name':title,'code':code};
}

/// Local, in-memory links and confirmed response history, scoped to the
/// current Room Together screen/account. Tokens never enter history or disk.
/// The mobile API has no incoming live-room inbox endpoint. This accepts
/// actual links opened while the inbox is visible and links entered manually;
/// it never invents a received invite or a server-side decline.
class InvitationInboxSession extends ChangeNotifier {
  String? _account;
  final List<_RoomInvite> _rooms=[];
  final List<_History> _history=[];
  bool _disposed=false;
  bool hasPendingRooms(String account)=>!_disposed&&_account==account&&_rooms.isNotEmpty;
  void bindAccount(String account) {
    if(_disposed||_account==account)return;
    _account=account;
    _rooms.clear();
    _history.clear();
    notifyListeners();
  }
  void remember(RoomLink link) {
    if(_disposed)return;
    final index=_rooms.indexWhere((r)=>r.code==link.code);
    if(index>=0) {
      final previous=_rooms[index];
      if(link.token!=null&&link.token!=previous.link.token) {
        // A fresh link for the room can replace an expired token.
        _rooms[index]=_RoomInvite(link);
      }
    } else {
      _rooms.insert(0,_RoomInvite(link));
      if(_rooms.length>30)_rooms.removeLast();
    }
    notifyListeners();
  }
  _RoomInvite? _find(String code) {
    for(final r in _rooms) {if(r.code==code)return r;}
    return null;
  }
  void _record(_Kind kind,_Json data,String status) {
    if(_disposed)return;
    final id=kind==_Kind.room?_text(data,'code'):_id(data);
    _history.removeWhere((h)=>h.kind==kind&&
      (kind==_Kind.room?_text(h.data,'code'):_id(h.data))==id);
    // Only display data, not a raw API response or invite credential.
    final copy=<String,dynamic>{
      'id':_id(data),'name':_name(data,kind==_Kind.friend?_person(data):'Room'),
      'displayName':_text(data,'displayName'),'username':_text(data,'username'),
      'avatarUrl':_avatar(data),'coverUrl':_text(data,'coverUrl'),
      'code':_text(data,'code'),'startsAt':_text(data,'startsAt'),
      'durationMinutes':data['durationMinutes'],'mode':data['mode'],
      'hostName':_host(data),
      // Attendance list is already supplied by the party endpoint.
      if(kind==_Kind.party)'attendees':_attendees(data).map((p)=><String,dynamic>{
        'id':_id(p),'displayName':_person(p),'username':_text(p,'username'),'avatarUrl':_avatar(p),
      }).toList(),
    };
    _history.insert(0,_History(kind,copy,status,DateTime.now()));
    if(_history.length>60)_history.removeLast();
    notifyListeners();
  }
  void _finishRoom(_RoomInvite room,String status) {
    _rooms.remove(room);
    _record(_Kind.room,room.safeData,status);
  }
  @override void dispose(){
    _disposed=true;_rooms.clear();_history.clear();super.dispose();
  }
}

/// P07 — Grouped Inbox. Uses the existing API for parties and friends, and
/// existing room preview/join callbacks for the locally received room links.
class InvitationsPage extends StatefulWidget {
  const InvitationsPage({super.key,required this.session,this.onJoin});
  final InvitationInboxSession session;
  final JoinInvitation? onJoin;
  @override State<InvitationsPage> createState()=>_InvitationsPageState();
}

class _InvitationsPageState extends State<InvitationsPage> {
  late final TogetherService _service=context.read<TogetherService>();
  late final AuthState _auth=context.read<AuthState>();
  InvitationInboxSession get _session=>widget.session;
  final _scroll=ScrollController();
  List<_Json> _partyPending=[],_partyHistory=[],_requests=[];
  bool _loading=true,_partyFailed=false,_socialFailed=false,_busy=false,_sheet=false,_history=false;
  bool _syncingRooms=false,_disposed=false;
  int _generation=0;
  String get _account=>_auth.user?.id??'guest';
  late String _boundAccount;
  @override void initState(){
    super.initState();
    _boundAccount=_account;
    _session.bindAccount(_boundAccount);
    _session.addListener(_onSession);
    _auth.addListener(_onAuth);
    WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)_load();});
  }
  @override void dispose(){
    _disposed=true;++_generation;
    _session.removeListener(_onSession);
    _auth.removeListener(_onAuth);
    _scroll.dispose();super.dispose();
  }
  void _onAuth(){
    if(!mounted||_boundAccount==_account)return;
    _boundAccount=_account;
    // Stop old-account results being applied; route safely returns to hub.
    ++_generation;
    _session.bindAccount(_account);
    if(mounted)setState((){
      _partyPending=[];_partyHistory=[];_requests=[];
      _busy=false;_loading=true;_partyFailed=false;_socialFailed=false;
    });
    if(mounted)_load();
  }
  void _onSession(){
    if(!mounted||_disposed)return;
    setState((){});
    if(!_loading&&!_busy&&!_sheet)unawaited(_syncRooms());
  }
  Future<_Json?> _get(String path) async {
    try{return await _service.apiCall('GET',path);}catch(_){return null;}
  }
  Future<void> _load() async {
    if(!mounted)return;
    final generation=++_generation,account=_account;
    setState(()=>_loading=true);
    final responses=await Future.wait([_get('/v2/parties'),_get('/v2/social')]);
    if(!mounted||generation!=_generation||account!=_account)return;
    final parties=responses[0],social=responses[1];
    setState((){
      _partyFailed=parties==null||parties['parties'] is! List;
      _socialFailed=social==null||social['requests'] is! List;
      if(!_partyFailed){
        final all=_rows(parties!['parties']).where((p)=>_id(p).isNotEmpty&&p['isHost']!=true).toList();
        _partyPending=all.where((p)=>_upper(p,'rsvp')=='PENDING'&&
          ['UPCOMING','STARTED'].contains(_upper(p,'status'))).toList();
        _partyPending.sort((a,b)=>(DateTime.tryParse(_text(a,'startsAt'))??DateTime(9999))
          .compareTo(DateTime.tryParse(_text(b,'startsAt'))??DateTime(9999)));
        _partyHistory=all.where((p)=>['ACCEPTED','DECLINED'].contains(_upper(p,'rsvp'))||
          (_upper(p,'rsvp')=='PENDING'&&!['UPCOMING','STARTED'].contains(_upper(p,'status')))).toList();
      }
      if(!_socialFailed){
        final seen=<String>{};
        _requests=_rows(social!['requests']).where((p)=>_id(p).isNotEmpty&&seen.add(_id(p))).toList();
      }
      _loading=false;
    });
    if(!_busy&&!_sheet)unawaited(_syncRooms(force:true));
  }

  Future<void> _syncRooms({bool force=false}) async {
    if(_syncingRooms||_disposed||!mounted||_loading||_busy||_sheet)return;
    _syncingRooms=true;
    final account=_account;
    try {
      final list=List<_RoomInvite>.of(_session._rooms);
      for(final r in list){
        if(!mounted||_account!=account||_busy||_sheet)break;
        if(force||!r.attempted)await _preview(r);
      }
    }finally{
      _syncingRooms=false;
      if(mounted&&!_busy&&!_sheet&&_session._rooms.any((r)=>!r.attempted)) {
        scheduleMicrotask(()=>_syncRooms());
      }
    }
  }
  Future<void> _preview(_RoomInvite room) async {
    room.attempted=true;
    final account=_account;
    _Json? data;
    try{data=await _service.apiCall('GET','/v2/preview/${Uri.encodeComponent(room.code)}');}catch(_){}
    if(!mounted||account!=_account||!_session._rooms.contains(room))return;
    final error=_service.lastRoomError;
    setState((){
      if(data!=null){room.preview=data;room.error=null;}
      else {room.preview=null;room.error=error??'UNAVAILABLE';}
    });
    // A private room can be hidden from public preview while its token is
    // still valid. Let the actual join validate the token, rather than
    // declaring a private invitation expired based on a failed preview.
    if(data==null&&room.link.token==null&&['ROOM_ENDED','ROOM_NOT_FOUND'].contains(error)){
      _session._finishRoom(room,'Expired');
    }
  }

  Future<void> _respond(_Kind kind,_Json p,bool accept,{bool fromSheet=false}) async {
    if(_busy||(!fromSheet&&_sheet)||_id(p).isEmpty)return;
    final account=_account;
    if(!accept){
      if(!fromSheet)_sheet=true;
      bool ok=false;
      try{
        ok=await _confirm(context,kind==_Kind.friend?'Decline friend request?':'Decline invitation?',
          kind==_Kind.friend?'Decline ${_person(p)}’s request?':'Decline the invitation to ${_name(p,'this party')}?',
          'Decline');
      }finally{if(!fromSheet)_sheet=false;}
      if(!mounted||account!=_account||!ok)return;
    }
    if(!mounted||_busy||account!=_account)return;
    setState(()=>_busy=true);
    final id=Uri.encodeComponent(_id(p));
    final section=kind==_Kind.party?'parties':'social';
    _Json? result;
    try{result=await _service.apiCall('POST','/v2/$section/$id/${accept?'accept':'decline'}');}catch(_){}
    if(!mounted||account!=_account)return;
    if(result==null){
      setState(()=>_busy=false);
      appleToast(context,'Could not complete action. Try again.');
      return;
    }
    setState((){
      if(kind==_Kind.party)_partyPending.removeWhere((v)=>_id(v)==_id(p));
      else _requests.removeWhere((v)=>_id(v)==_id(p));
    });
    _session._record(kind,p,accept?(kind==_Kind.party?'Going':'Friends'):'Declined');
    await _load();
    if(!mounted||account!=_account)return;
    setState(()=>_busy=false);
    appleToast(context,accept?(kind==_Kind.party?'Added to Scheduled Parties':'Friend request accepted'):'Invitation declined');
    unawaited(_syncRooms());
  }

  Future<void> _details(_Kind kind,_Json p,{String? status}) async {
    if(_sheet||_busy)return;
    _sheet=true;
    final account=_account;
    try{
      final choice=await RoomSheet.show<String>(context,initial:kind == _Kind.party ? .59 : .39,
        builder:(ctx,sc)=>_RequestSheet(scroll:sc,kind:kind,data:p,historyStatus:status));
      if(!mounted||account!=_account||choice==null||status!=null)return;
      if(choice=='accept'||choice=='decline')await _respond(kind,p,choice=='accept',fromSheet:true);
    }finally{_sheet=false;if(mounted)unawaited(_syncRooms());}
  }

  Future<void> _openRoom(_RoomInvite room,{bool fromSheet=false}) async {
    if(_busy||(_sheet&&!fromSheet)||!_session._rooms.contains(room))return;
    if(!fromSheet)_sheet=true;
    final account=_account;
    try{
      // Wait for any background preview fetches to finish before requesting
      // entry, so unrelated GETs cannot replace the join error code.
      while((_syncingRooms||_loading)&&mounted&&account==_account){
        await Future<void>.delayed(const Duration(milliseconds:30));
      }
      if(!mounted||account!=_account)return;
      setState(()=>_busy=true);
      try{await _preview(room);}
      finally{if(mounted&&account==_account)setState(()=>_busy=false);}
      if(!mounted||account!=_account||!_session._rooms.contains(room))return;
      final data=room.preview;
      final canJoin=widget.onJoin!=null&&(data!=null||room.link.token!=null||(_service.inRoom&&_service.roomCode==room.code));
      final choice=await RoomSheet.show<String>(context,initial:.62,
        builder:(ctx,sc)=>_RoomPreviewSheet(scroll:sc,room:room,canJoin:canJoin,
          sameRoom:_service.inRoom&&_service.roomCode==room.code));
      if(!mounted||account!=_account||choice==null)return;
      if(choice=='decline'){
        await _declineRoom(room,fromSheet:true);return;
      }
      if(choice=='retry'){
        await _preview(room);return;
      }
      if(choice!='join'||!canJoin)return;
      if(_service.inRoom){
        if(_service.roomCode==room.code){
          _session._finishRoom(room,'Joined');
          if(mounted&&ModalRoute.of(context)?.isCurrent==true)Navigator.pop(context);
          return;
        }
        final returnCurrent=await _switchNotice(room.title);
        if(mounted&&returnCurrent&&_service.inRoom&&ModalRoute.of(context)?.isCurrent==true)Navigator.pop(context);
        return;
      }
      setState(()=>_busy=true);
      bool joined=false;
      try{joined=await widget.onJoin?.call(room.code,room.link.token)??false;}catch(_){}
      if(!mounted||account!=_account)return;
      setState(()=>_busy=false);
      if(joined&&_service.inRoom&&_service.roomCode==room.code){
        _session._finishRoom(room,'Joined');
        if(ModalRoute.of(context)?.isCurrent!=true)return;
        await RoomSheet.show<void>(context,initial:.33,max:.61,builder:(ctx,sc)=>ListView(
          controller:sc,padding:const EdgeInsets.only(bottom:18),children:[
            RoomSheetHeader(title:'Room joined',onClose:()=>Navigator.pop(ctx)),
            Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Column(children:[
              const Icon(CupertinoIcons.checkmark_circle_fill,color:AT.green,size:37),
              const SizedBox(height:8),Text(room.title,style:roomText(19,weight:FontWeight.w700),maxLines:1,overflow:TextOverflow.ellipsis),
              const SizedBox(height:13),
              RoomPillButton(label:'Open Room',expand:true,onTap:()=>Navigator.pop(ctx)),
            ])),
          ]));
        if(mounted&&_service.inRoom&&ModalRoute.of(context)?.isCurrent==true)Navigator.pop(context);
      }else if(_service.lastRoomError=='WAITING_APPROVAL'){
        // The existing join callback has already presented the approval sheet.
        if(mounted)setState(()=>room.waiting=true);
      }else if(['INVITE_INVALID','ROOM_ENDED','ROOM_NOT_FOUND'].contains(_service.lastRoomError)){
        _session._finishRoom(room,'Expired');
      }
    }finally{
      if(!fromSheet)_sheet=false;
      if(mounted&&!_sheet)unawaited(_syncRooms());
    }
  }

  Future<bool> _switchNotice(String name) async => await RoomSheet.show<bool>(context,initial:.37,max:.72,
    builder:(ctx,sc)=>ListView(controller:sc,padding:const EdgeInsets.only(bottom:18),children:[
      RoomSheetHeader(title:'Already in a room',onClose:()=>Navigator.pop(ctx,false)),
      Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('You’re listening in ${_service.roomConfig?.name??_service.roomCode}. Leave it before joining $name.',
          style:roomText(14,color:AT.label2)),
        const SizedBox(height:13),
        RoomPillButton(label:'Return to current room',expand:true,onTap:()=>Navigator.pop(ctx,true)),
        RoomPillButton(label:'Stay here',style:PillStyle.plain,expand:true,onTap:()=>Navigator.pop(ctx,false)),
      ])),
    ]))??false;

  Future<void> _declineRoom(_RoomInvite room,{bool fromSheet=false}) async {
    if(_busy||(_sheet&&!fromSheet))return;
    if(!fromSheet)_sheet=true;
    final account=_account;
    try{
      final ok=await _confirm(context,'Remove invitation?',
        'Remove the link to ${room.title} from this inbox?','Remove');
      if(mounted&&account==_account&&ok&&_session._rooms.contains(room)){
        _session._finishRoom(room,'Dismissed');
        appleToast(context,'Invitation removed');
      }
    }finally{if(!fromSheet)_sheet=false;if(mounted&&!_sheet)unawaited(_syncRooms());}
  }

  Future<void> _enterLink({bool fromSheet=false}) async {
    if(_busy||(_sheet&&!fromSheet))return;
    if(!fromSheet)_sheet=true;
    final account=_account;
    try{
      final link=await RoomSheet.show<RoomLink>(context,initial:.40,max:.80,
        builder:(ctx,sc)=>_LinkSheet(scroll:sc));
      if(!mounted||account!=_account||link==null)return;
      _session.remember(link);
      final room=_session._find(link.code);
      if(room!=null)await _openRoom(room,fromSheet:true);
    }finally{
      if(!fromSheet)_sheet=false;
      if(mounted&&!_sheet)unawaited(_syncRooms());
    }
  }
  Future<void> _more() async {
    if(_busy||_sheet)return;
    _sheet=true;
    try{
      final action=await RoomSheet.show<String>(context,initial:.31,max:.62,builder:(ctx,sc)=>ListView(
        controller:sc,padding:const EdgeInsets.only(bottom:15),children:[
          RoomSheetHeader(title:'Invitations',onClose:()=>Navigator.pop(ctx)),
          Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:_Group(children:[
            _MenuRow(icon:CupertinoIcons.clock,title:'Past invitations',onTap:()=>Navigator.pop(ctx,'history')),
            _MenuRow(icon:CupertinoIcons.link,title:'Enter invite code or link',onTap:()=>Navigator.pop(ctx,'link')),
          ])),
        ]));
      if(!mounted)return;
      if(action=='history'){
        if(_scroll.hasClients)_scroll.jumpTo(0);
        setState(()=>_history=true);
      }else if(action=='link')await _enterLink(fromSheet:true);
    }finally{_sheet=false;if(mounted)unawaited(_syncRooms());}
  }
  void _back(){
    if(_history){
      if(_scroll.hasClients)_scroll.jumpTo(0);
      setState(()=>_history=false);
    }else Navigator.maybePop(context);
  }

  Widget _roomRow(_RoomInvite room){
    final p=room.preview??{};
    final host=_host(p);
    final count=int.tryParse(_text(p,'count'));
    final meta=_joinText([count==null?'':'$count listening',_mode(p)]);
    final detail=room.waiting?'Awaiting approval':room.error!=null?'Preview unavailable':meta;
    return _InboxRow(
      kind:_Kind.room,leading:_Artwork(data:p),title:room.title,
      subtitle:host.isNotEmpty?'Hosted by $host':room.code,
      detail:detail.isEmpty?null:detail,
      detailColor:room.waiting||room.error!=null?AT.label2:AT.green,
      onTap:_busy?null:()=>_openRoom(room),
      actions:_InlineActions(
        label:room.waiting?'View':'Join',onPrimary:_busy?null:()=>_openRoom(room),
        onDecline:_busy?null:()=>_declineRoom(room),declineLabel:'Remove room link',
      ),
    );
  }
  Widget _partyRow(_Json p)=>_InboxRow(
    kind:_Kind.party,leading:_Artwork(data:p),title:_name(p,'Party'),
    subtitle:_date(p),detail:_host(p).isEmpty?null:'From ${_host(p)}',
    onTap:_busy?null:()=>_details(_Kind.party,p),
    actions: _InlineActions(label:'Accept',onPrimary:_busy||_partyFailed?null:()=>_respond(_Kind.party,p,true),
      onDecline:_busy||_partyFailed?null:()=>_respond(_Kind.party,p,false)),
  );
  Widget _friendRow(_Json p)=>_InboxRow(
    kind:_Kind.friend,leading:RoomProfile(name:_person(p),url:_avatar(p),size:48),title:_person(p),
    subtitle:_joinText([_username(p),_ago(_requestDate(p))]),onTap:_busy?null:()=>_details(_Kind.friend,p),
    actions:_InlineActions(label:'Accept',onPrimary:_busy||_socialFailed?null:()=>_respond(_Kind.friend,p,true),
      onDecline:_busy||_socialFailed?null:()=>_respond(_Kind.friend,p,false)),
  );
  String _partyHistoryStatus(_Json p) {
    final status=_upper(p,'status');
    if(['CANCELED','CANCELLED'].contains(status))return 'Cancelled';
    if(_upper(p,'rsvp')=='DECLINED')return 'Declined';
    if(_upper(p,'rsvp')=='ACCEPTED')return ['ENDED','COMPLETED'].contains(status)?'Ended':'Going';
    return 'Expired';
  }
  List<_History> get _past{
    final ids=_partyHistory.map(_id).toSet();
    final result=_session._history.where((h)=>h.kind!=_Kind.party||!ids.contains(_id(h.data))).toList();
    for(final p in _partyHistory){
      result.add(_History(_Kind.party,p,_partyHistoryStatus(p),
        DateTime.tryParse(_text(p,'updatedAt'))??_requestDate(p)??DateTime.tryParse(_text(p,'startsAt'))??DateTime(1970)));
    }
    result.sort((a,b)=>b.at.compareTo(a.at));
    return result;
  }
  Widget _historyRow(_History h) {
    final p=h.data;
    final kind=h.kind;
    final label=kind==_Kind.room?'Room invitation':kind==_Kind.party?'Scheduled party':'Friend request';
    return _InboxRow(kind:kind,
      leading:kind==_Kind.friend?RoomProfile(name:_person(p),url:_avatar(p),size:48):_Artwork(data:p),
      title:kind==_Kind.friend?_person(p):_name(p,'Room'),
      subtitle:kind==_Kind.party?_date(p):kind==_Kind.friend?_username(p):_text(p,'code'),
      detail:label,onTap:_busy?null:()=>_details(kind,p,status:h.status),
      actions:Row(mainAxisSize:MainAxisSize.min,children:[
        Text(h.status,style:roomText(12,color:['Joined','Friends','Going'].contains(h.status)?AT.green:AT.label2),maxLines:1),
        const SizedBox(width:6),const Icon(CupertinoIcons.chevron_right,color:AT.label3,size:13),
      ]),
    );
  }

  List<Widget> _body(){
    if(_history){
      final past=_past;
      return [
        if(past.isEmpty)const _Empty(title:'No past invitations'),
        for(final h in past)_historyRow(h),
        if(past.isNotEmpty)Padding(padding:const EdgeInsets.only(top:12),child:Text(
          'Room links and friend responses are kept for this Room Together session.',
          style:roomText(12,color:AT.label2))),
      ];
    }
    final rooms=_session._rooms;
    final none=rooms.isEmpty&&_partyPending.isEmpty&&_requests.isEmpty;
    return [
      if(_loading&&none)const Padding(padding:EdgeInsets.only(top:52),child:Center(child:CupertinoActivityIndicator())),
      if(rooms.isNotEmpty)...[
        _Heading('Live room invites',count:rooms.length),
        for(final room in rooms)_roomRow(room),
      ],
      if(_partyPending.isNotEmpty)...[
        _Heading('Scheduled parties',count:_partyPending.length),
        for(final p in _partyPending)_partyRow(p),
      ],
      if(_partyFailed) _LoadError(title:'Scheduled invitations unavailable',onTap:_busy?null:_load),
      if(_requests.isNotEmpty)...[
        _Heading('Friend requests',count:_requests.length),
        for(final p in _requests)_friendRow(p),
      ],
      if(_socialFailed) _LoadError(title:'Friend requests unavailable',onTap:_busy?null:_load),
      if(none&&!_loading&&!_partyFailed&&!_socialFailed)const _Empty(title:'You’re all caught up'),
      if(rooms.isEmpty&&!_loading)
        Padding(padding:const EdgeInsets.only(top:12),child:SpringPressable(
          onTap:_busy?null:_enterLink,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.97,
          child:Row(children:[
            const Icon(CupertinoIcons.link,size:17,color:AT.accent),
            const SizedBox(width:10),
            Expanded(child:Text('Enter invite code or link',style:roomText(14,color:AT.accent,weight:FontWeight.w600))),
            const Icon(CupertinoIcons.chevron_right,size:13,color:AT.label3),
          ]))),
    ];
  }
  @override Widget build(BuildContext context)=>PopScope(
    canPop:!_history,
    onPopInvokedWithResult:(didPop,_) {if(!didPop&&_history)_back();},
    child:Scaffold(backgroundColor:_bg,body:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(14,4,14,6),child:Row(children:[
        RoomRoundButton(icon:CupertinoIcons.chevron_left,size:36,hitSize:44,tooltip:'Back',onTap:_back),
        const SizedBox(width:8),
        Expanded(child:Center(child:RoomMarquee(_history?'Past invitations':'Invitations',
          style:roomText(19,weight:FontWeight.w700)))),
        const SizedBox(width:8),
        if(_history)const SizedBox(width:44)else RoomRoundButton(icon:CupertinoIcons.ellipsis,size:36,hitSize:44,
          tooltip:'Invitation options',onTap:_busy?null:_more),
      ])),
      Expanded(child:RefreshIndicator(
        color:AT.accent,backgroundColor:_inset,onRefresh:()async{if(!_busy&&!_sheet)await _load();},
        child:TweenAnimationBuilder<double>(key:ValueKey(_history),tween:Tween(begin:0,end:1),
          duration:roomMotion(context,200),curve:Curves.easeOutCubic,
          builder:(_,opacity,child)=>Opacity(opacity:opacity,child:child),
          child:ListView(controller:_scroll,padding:const EdgeInsets.fromLTRB(18,2,18,24),
            physics:const AlwaysScrollableScrollPhysics(parent:BouncingScrollPhysics()),children:_body())),
      )),
      if(_busy)const Padding(padding:EdgeInsets.only(bottom:10),child:CupertinoActivityIndicator()),
    ]))),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title,{required this.count});
  final String title;
  final int count;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(top:14,bottom:5),child:Row(children:[
    Expanded(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:roomText(19,weight:FontWeight.w700))),
    const SizedBox(width:8),Text('$count',style:roomText(12,color:AT.label2)),
  ]));
}
class _Empty extends StatelessWidget {
  const _Empty({required this.title});
  final String title;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:47),child:Column(children:[
    const Icon(CupertinoIcons.tray,size:34,color:AT.label3),const SizedBox(height:10),
    Text(title,style:roomText(16,weight:FontWeight.w600),textAlign:TextAlign.center),
  ]));
}
class _LoadError extends StatelessWidget {
  const _LoadError({required this.title,this.onTap});
  final String title;
  final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Row(children:[
    Expanded(child:Text(title,style:roomText(13,color:AT.label2))),
    RoomPillButton(label:'Retry',compact:true,onTap:onTap),
  ]));
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.data,this.size=49});
  final _Json data;
  final double size;
  @override Widget build(BuildContext context){
    final url=_text(data,'coverUrl');
    final uri=Uri.tryParse(url);
    final valid=uri!=null&&['http','https'].contains(uri.scheme)&&uri.host.isNotEmpty;
    final width=(size*MediaQuery.devicePixelRatioOf(context)).round().clamp(1,640).toInt();
    Widget fallback()=>Image.asset('assets/search/party.webp',fit:BoxFit.cover,cacheWidth:width,
      errorBuilder:(_,_,_)=>const ColoredBox(color:_inset,child:Center(child:Icon(CupertinoIcons.music_note,color:AT.label2,size:22))));
    return ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox.square(dimension:size,
      child:valid?Image.network(url,fit:BoxFit.cover,cacheWidth:width,gaplessPlayback:true,errorBuilder:(_,_,_)=>fallback()):fallback()));
  }
}
class _InboxRow extends StatelessWidget{
  const _InboxRow({required this.kind,required this.leading,required this.title,required this.subtitle,
    this.detail,this.detailColor=AT.label2,this.onTap,required this.actions});
  final _Kind kind;
  final Widget leading,actions;
  final String title,subtitle;
  final String? detail;
  final Color detailColor;
  final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>Column(children:[
    Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[
      Expanded(child:SpringPressable(onTap:onTap,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
        child:Row(children:[
          leading,const SizedBox(width:10),
          Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(title,style:roomText(16,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis),
            if(subtitle.isNotEmpty)...[const SizedBox(height:3),
              Text(subtitle,style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis)],
            if(detail!=null&&detail!.isNotEmpty)...[const SizedBox(height:3),
              Row(children:[
                if(detailColor==AT.green)...[
                  const DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,color:AT.green),child:SizedBox.square(dimension:6)),
                  const SizedBox(width:4),
                ],
                Expanded(child:Text(detail!,style:roomText(12,color:detailColor),maxLines:1,overflow:TextOverflow.ellipsis)),
              ]),
            ],
          ])),
        ]))),
      const SizedBox(width:7),actions,
    ])),
    const Padding(padding:EdgeInsets.only(left:59),child:Divider(height:1,thickness:.5,color:AT.hairline)),
  ]);
}
class _InlineActions extends StatelessWidget {
  const _InlineActions({required this.label,this.onPrimary,this.onDecline,this.declineLabel='Decline invitation'});
  final String label,declineLabel;
  final VoidCallback? onPrimary,onDecline;
  @override Widget build(BuildContext context)=>Row(mainAxisSize:MainAxisSize.min,children:[
    RoomPillButton(label:label,compact:true,onTap:onPrimary),
    RoomRoundButton(icon:CupertinoIcons.xmark,size:30,hitSize:42,iconSize:13,tooltip:declineLabel,onTap:onDecline),
  ]);
}

class _Group extends StatelessWidget{
  const _Group({required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context)=>ClipRRect(borderRadius:BorderRadius.circular(13),child:ColoredBox(color:_inset,
    child:Column(children:[
      for(var i=0;i<children.length;i++)...[
        if(i>0)const Padding(padding:EdgeInsets.only(left:42),child:Divider(height:1,thickness:.5,color:AT.hairline)),
        children[i],
      ],
    ])));
}
class _MenuRow extends StatelessWidget{
  const _MenuRow({required this.icon,required this.title,this.value,this.onTap});
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>SpringPressable(onTap:onTap,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
    child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),child:ConstrainedBox(
      constraints:const BoxConstraints(minHeight:24),child:Row(children:[
        SizedBox(width:22,child:Icon(icon,size:18,color:AT.label2)),
        const SizedBox(width:9),
        Expanded(child:Text(title,style:roomText(15),maxLines:1,overflow:TextOverflow.ellipsis)),
        if(value!=null)...[const SizedBox(width:7),
          Flexible(flex:2,child:Text(value!,style:roomText(13,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.right))],
        if(onTap!=null)...[const SizedBox(width:7),const SizedBox(width:15,child:Icon(CupertinoIcons.chevron_right,color:AT.label3,size:13))],
      ]),
    )));
}
class _Profile extends StatelessWidget{
  const _Profile({required this.leading,required this.name,required this.subtitle,this.extra});
  final Widget leading;
  final String name,subtitle;
  final Widget? extra;
  @override Widget build(BuildContext context)=>Row(children:[
    leading,const SizedBox(width:11),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      RoomMarquee(name,style:roomText(20,weight:FontWeight.w700)),
      if(subtitle.isNotEmpty)...[const SizedBox(height:3),
        Text(subtitle,style:roomText(13,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis)],
      if(extra!=null)...[const SizedBox(height:6),extra!],
    ])),
  ]);
}
class _PeopleStack extends StatelessWidget {
  const _PeopleStack(this.people);
  final List<_Json> people;
  @override Widget build(BuildContext context){
    const size=24.0,step=17.0;
    final n=people.length.clamp(0,4).toInt();
    if(n==0)return const SizedBox.shrink();
    return SizedBox(width:size+(n-1)*step,height:size,child:Stack(children:[
      for(var i=0;i<n;i++)Positioned(left:i*step,child:RoomProfile(name:_person(people[i]),url:_avatar(people[i]),size:size)),
    ]));
  }
}

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.scroll,required this.kind,required this.data,this.historyStatus});
  final ScrollController scroll;
  final _Kind kind;
  final _Json data;
  final String? historyStatus;
  @override State<_RequestSheet> createState()=>_RequestSheetState();
}
class _RequestSheetState extends State<_RequestSheet> {
  bool _people=false;
  _Json get p=>widget.data;
  bool get _party=>widget.kind==_Kind.party;
  bool get _friend=>widget.kind==_Kind.friend;
  List<_Json> get _going=>_attendees(p);
  void _switch(bool people){
    if(widget.scroll.hasClients)widget.scroll.jumpTo(0);
    HapticFeedback.selectionClick();setState(()=>_people=people);
  }
  Widget _main(){
    final history=widget.historyStatus;
    final going=_going;
    final person=_profile(p);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _Profile(leading:_friend?RoomProfile(name:_person(person),url:_avatar(person),size:64):_Artwork(data:p,size:62),
        name:_friend?_person(person):_name(p,'Room'),
        subtitle:_friend?_username(person):_host(p).isNotEmpty?'Invited by ${_host(p)}':_text(p,'code'),
        extra:_party?SpringPressable(onTap:()=>_switch(true),child:Row(children:[
          if(going.isNotEmpty)...[_PeopleStack(going),const SizedBox(width:7)],
          Expanded(child:Text(p['attendees'] is List?'${going.length} going':'View attendees',style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis)),
          const Icon(CupertinoIcons.chevron_right,size:12,color:AT.label3),
        ])):null),
      const SizedBox(height:15),
      _Group(children:[
        if(_party)...[
          _MenuRow(icon:CupertinoIcons.calendar,title:'Starts',value:_date(p)),
          _MenuRow(icon:CupertinoIcons.waveform,title:'Session',value:_mode(p).isEmpty?'—':_mode(p)),
          _MenuRow(icon:CupertinoIcons.clock,title:'Duration',value:_duration(p)),
        ],
        if(_friend&&_requestDate(p)!=null)_MenuRow(icon:CupertinoIcons.clock,title:'Request',value:_ago(_requestDate(p))),
        _MenuRow(icon:CupertinoIcons.info_circle,title:'Status',value:history??'Pending'),
      ]),
      if(history==null)...[
        const SizedBox(height:13),Row(children:[
          Expanded(child:RoomPillButton(label:'Decline',style:PillStyle.destructive,expand:true,onTap:()=>Navigator.pop(context,'decline'))),
          const SizedBox(width:8),
          Expanded(child:RoomPillButton(label:_party?'Accept invitation':'Accept',expand:true,onTap:()=>Navigator.pop(context,'accept'))),
        ]),
      ],
    ]);
  }
  Widget _attendeeList()=>Column(children:[
    if(_going.isEmpty)const _Empty(title:'No attendees yet'),
    for(final person in _going)Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
      RoomProfile(name:_person(person),url:_avatar(person),size:42),const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(_person(person),style:roomText(15,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis),
        if(_username(person).isNotEmpty)Text(_username(person),style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
      ])),
      Text('Going',style:roomText(12,color:AT.green)),
    ])),
  ]);
  @override Widget build(BuildContext context)=>ListView(controller:widget.scroll,
    padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+16),children:[
      RoomSheetHeader(title:_people?'Attendees':_party?'Party details':_friend?'Friend request':'Room invitation',
        leading:_people?RoomRoundButton(icon:CupertinoIcons.chevron_left,size:34,hitSize:40,tooltip:'Party details',onTap:()=>_switch(false)):null,
        onClose:()=>Navigator.pop(context)),
      Padding(padding:const EdgeInsets.fromLTRB(18,4,18,6),child:AnimatedSwitcher(
        duration:roomMotion(context,220),switchInCurve:Curves.easeOutCubic,
        layoutBuilder:(current,old)=>Stack(alignment:Alignment.topCenter,children:[
          for(final child in old)IgnorePointer(child:child),?current,
        ]),
        transitionBuilder:(child,animation)=>FadeTransition(opacity:animation,
          child:SlideTransition(position:Tween<Offset>(begin:const Offset(.035,0),end:Offset.zero).animate(animation),child:child)),
        child:KeyedSubtree(key:ValueKey(_people),child:_people?_attendeeList():_main()),
      )),
    ]);
}

class _RoomPreviewSheet extends StatelessWidget {
  const _RoomPreviewSheet({required this.scroll,required this.room,required this.canJoin,required this.sameRoom});
  final ScrollController scroll;
  final _RoomInvite room;
  final bool canJoin,sameRoom;
  @override Widget build(BuildContext context){
    final p=room.preview??{};
    final count=int.tryParse(_text(p,'count')),capacity=int.tryParse(_text(p,'capacity'));
    final full=!sameRoom&&count!=null&&capacity!=null&&capacity>0&&count>=capacity;
    final approval=_upper(p,'inviteMode')=='APPROVAL';
    final access=switch(_upper(p,'visibility')){'PUBLIC'=>'Public','PRIVATE'=>'Private',_=>'Unverified'};
    final song=_map(p['nowPlaying']);
    final host=_host(p);
    return ListView(controller:scroll,padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+15),children:[
      RoomSheetHeader(title:'Room invitation',onClose:()=>Navigator.pop(context)),
      Padding(padding:const EdgeInsets.fromLTRB(18,3,18,6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _Profile(leading:_Artwork(data:p,size:62),name:room.title,
          subtitle:host.isEmpty?room.code:'Hosted by $host',
          extra:count==null?null:Text(_joinText(['$count listening',_mode(p)]),style:roomText(12,color:AT.green),maxLines:1,overflow:TextOverflow.ellipsis)),
        const SizedBox(height:15),
        if(room.preview!=null)_Group(children:[
          if(_mode(p).isNotEmpty)_MenuRow(icon:CupertinoIcons.waveform,title:'Session',value:_mode(p)),
          if(count!=null)_MenuRow(icon:CupertinoIcons.person_2,title:'People',value:capacity==null?'$count':'$count / $capacity'),
          _MenuRow(icon:CupertinoIcons.lock,title:'Access',value:access),
          _MenuRow(icon:CupertinoIcons.info_circle,title:'Joining',
            value:p['hasPassword']==true?'Password required':approval?'Host approval':p.containsKey('inviteMode')?'Open':'Unverified'),
        ])else Text('Room preview unavailable. ${room.link.token!=null?'Your invitation will be verified when you join.':'Check the room code or try again.'}',
          style:roomText(13,color:AT.label2)),
        if(_text(song,'title').isNotEmpty)...[
          const SizedBox(height:13),
          Row(children:[
            _Artwork(data:song,size:42),const SizedBox(width:9),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(_text(song,'title'),style:roomText(15,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis),
              Text(_text(song,'artist'),style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
            ])),
            const Icon(CupertinoIcons.music_note,color:AT.accent,size:17),
          ]),
        ],
        if(room.waiting)...[
          const SizedBox(height:11),Text('Waiting for host approval. You can retry entry once approved.',style:roomText(12,color:AT.label2)),
        ],
        const SizedBox(height:14),
        Row(children:[
          Expanded(child:RoomPillButton(label:'Remove',style:PillStyle.destructive,expand:true,onTap:()=>Navigator.pop(context,'decline'))),
          const SizedBox(width:8),
          Expanded(child:RoomPillButton(label:full?'Room full':sameRoom?'Open Room':canJoin?(approval?'Request to join':'Join Room'):'Retry',
            expand:true,onTap:full?null:()=>Navigator.pop(context,canJoin?'join':'retry'))),
        ]),
      ])),
    ]);
  }
}

Future<bool> _confirm(BuildContext context,String title,String message,String label) async =>
  await RoomSheet.show<bool>(context,initial:.34,max:.67,builder:(ctx,sc)=>ListView(
    controller:sc,padding:const EdgeInsets.only(bottom:18),children:[
      RoomSheetHeader(title:title,onClose:()=>Navigator.pop(ctx,false)),
      Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(message,style:roomText(14,color:AT.label2)),const SizedBox(height:13),
        RoomPillButton(label:label,style:PillStyle.destructive,expand:true,onTap:()=>Navigator.pop(ctx,true)),
        RoomPillButton(label:'Keep invitation',style:PillStyle.plain,expand:true,onTap:()=>Navigator.pop(ctx,false)),
      ])),
    ]))??false;

/// Code and token parsing uses the existing trusted Zenify app-link parser.
/// No requests are made to an arbitrary host; the code goes to TogetherService.
RoomLink? _parse(String raw){
  final value=raw.trim();
  if(RegExp(r'^[0-9A-Z]{6}$').hasMatch(value.toUpperCase()))return RoomLink(value.toUpperCase(),null);
  final uri=Uri.tryParse(value);
  return uri==null?null:parseRoomLink(uri);
}
class _LinkSheet extends StatefulWidget{
  const _LinkSheet({required this.scroll});
  final ScrollController scroll;
  @override State<_LinkSheet> createState()=>_LinkSheetState();
}
class _LinkSheetState extends State<_LinkSheet>{
  final _input=TextEditingController();
  String? _error;
  bool _submitted=false;
  @override void dispose(){_input.dispose();super.dispose();}
  void _submit(){
    if(_submitted)return;
    final link=_parse(_input.text);
    if(link==null){setState(()=>_error='Enter a valid 6-character room code or Zenify invitation link.');return;}
    _submitted=true;
    FocusScope.of(context).unfocus();Navigator.pop(context,link);
  }
  @override Widget build(BuildContext context)=>ListView(controller:widget.scroll,
    keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
    padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+16),children:[
      RoomSheetHeader(title:'Join Room',onClose:()=>Navigator.pop(context)),
      Padding(padding:const EdgeInsets.fromLTRB(18,5,18,6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        CupertinoTextField(controller:_input,placeholder:'Room code or link',style:roomText(16),
          autocorrect:false,enableSuggestions:false,textInputAction:TextInputAction.go,
          prefix:const Padding(padding:EdgeInsets.only(left:12),child:Icon(CupertinoIcons.link,size:18,color:AT.label2)),
          padding:const EdgeInsets.all(13),clearButtonMode:OverlayVisibilityMode.editing,
          decoration:BoxDecoration(color:_inset,borderRadius:BorderRadius.circular(13)),
          onChanged:(_)=>setState(()=>_error=null),
          onSubmitted:(_)=>_submit()),
        if(_error!=null)Padding(padding:const EdgeInsets.only(top:7),child:Text(_error!,style:roomText(12,color:AT.red))),
        const SizedBox(height:13),
        RoomPillButton(label:'Find Room',expand:true,onTap:_input.text.trim().isNotEmpty?_submit:null),
      ])),
    ]);
}
