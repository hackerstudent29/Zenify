import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../design_system/apple/apple_kit.dart';
import '../../../design_system/apple/apple_tokens.dart';
import '../../../models/room_models.dart';
import '../../../services/auth_state.dart';
import '../../../services/together_service.dart';
import '../recap/room_recap_screen.dart';
import '../widgets/room_chrome.dart';

const _bg = Color(0xFF0C0C0E);
const _inset = Color(0xFF29292E);
const _card = Color(0xFF1D1D21);
const _months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
const _weekdays = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];

List<Map<String,dynamic>> _maps(dynamic value) {
  if(value==null)return [];
  if(value is! List || value.any((v)=>v is! Map))throw const FormatException('Invalid insights list');
  return value.map((v)=>Map<String,dynamic>.from(v as Map)).toList();
}
double _number(dynamic v,String key,{double fallback=0}) {
  if(v==null)return fallback;
  if(v is! num||!v.isFinite||v<0)throw FormatException('Invalid insights value: $key');
  return v.toDouble();
}
int _count(dynamic v,String key)=>_number(v,key).toInt();
String _string(dynamic v,String fallback) {
  final s=v?.toString().trim()??'';
  return s.isEmpty?fallback:s;
}

// Existing server-computed Room Together insights models. Public names and
// constructor arguments are preserved for compatibility with the project.
class InsightBucket {
  InsightBucket(this.label,this.minutes);
  final String label;
  final double minutes;
}
class InsightSession {
  InsightSession({required this.id,required this.roomName,required this.startedAt,
    required this.minutes,required this.role,required this.tracks,required this.reactions});
  final String id,roomName;
  final DateTime startedAt;
  final double minutes;
  final RoomRole role;
  final int tracks,reactions;
  factory InsightSession.fromJson(Map<String,dynamic> j){
    final id=_string(j['id'],'');
    if(id.isEmpty||j['startedAtMs'] is! num||j['minutes'] is! num){
      throw const FormatException('Invalid session');
    }
    return InsightSession(
      id:id,roomName:_string(j['roomName'],'Room'),
      startedAt:DateTime.fromMillisecondsSinceEpoch(_number(j['startedAtMs'],'startedAtMs').toInt()).toLocal(),
      minutes:_number(j['minutes'],'minutes'),
      role:RoomRole.parse(j['role']?.toString()),
      tracks:_count(j['tracks'],'tracks'),reactions:_count(j['reactions'],'reactions'),
    );
  }
}

class RoomInsights {
  RoomInsights({
    required this.roomsCreated,required this.roomsJoined,required this.listeningMinutes,
    required this.sessions,required this.avgSessionMinutes,required this.longestSessionMinutes,
    required this.tracksTogether,required this.reactions,required this.songsAdded,
    required this.timeline,required this.roleMinutes,required this.topArtists,
    required this.history,required this.milestones,
  });
  final int roomsCreated,roomsJoined,sessions,tracksTogether,reactions,songsAdded;
  final double listeningMinutes,avgSessionMinutes,longestSessionMinutes;
  final List<InsightBucket> timeline;
  final Map<RoomRole,double> roleMinutes;
  final List<(String,int)> topArtists;
  final List<InsightSession> history;
  final List<String> milestones;

  factory RoomInsights.fromJson(Map<String,dynamic> j){
    // Do not present a malformed/empty API response as zero listening time.
    if(j['listeningMinutes'] is! num||j['sessions'] is! num){
      throw const FormatException('Insights response missing totals');
    }
    final roles=<RoomRole,double>{};
    final rawRoles=j['roleMinutes'];
    if(rawRoles!=null){
      if(rawRoles is! Map)throw const FormatException('Invalid role totals');
      for(final e in rawRoles.entries){
        final role=RoomRole.parse(e.key.toString());
        roles[role]=(roles[role]??0)+_number(e.value,'roleMinutes');
      }
    }
    final history=_maps(j['history']).map(InsightSession.fromJson).toList()
      ..sort((a,b)=>b.startedAt.compareTo(a.startedAt));
    final rawMilestones=j['milestones'];
    if(rawMilestones!=null&&(rawMilestones is! List||rawMilestones.any((v)=>v is! String))){
      throw const FormatException('Invalid milestones');
    }
    return RoomInsights(
      roomsCreated:_count(j['roomsCreated'],'roomsCreated'),
      roomsJoined:_count(j['roomsJoined'],'roomsJoined'),
      listeningMinutes:_number(j['listeningMinutes'],'listeningMinutes'),
      sessions:_count(j['sessions'],'sessions'),
      avgSessionMinutes:_number(j['avgSessionMinutes'],'avgSessionMinutes'),
      longestSessionMinutes:_number(j['longestSessionMinutes'],'longestSessionMinutes'),
      tracksTogether:_count(j['tracksTogether'],'tracksTogether'),
      reactions:_count(j['reactions'],'reactions'),
      songsAdded:_count(j['songsAdded'],'songsAdded'),
      timeline:_maps(j['timeline']).map((e)=>InsightBucket(
        _string(e['label'],'—'),_number(e['minutes'],'timeline.minutes'))).toList(),
      roleMinutes:roles,
      topArtists:_maps(j['topArtists']).map((e)=>(_string(e['name'],'Unknown artist'),
        _count(e['plays'],'topArtists.plays'))).toList(),
      history:history,
      milestones:((rawMilestones as List?)??const []).cast<String>()
        .map((v)=>v.trim()).where((v)=>v.isNotEmpty).toList(),
    );
  }
}
String fmtMinutes(double value) {
  final m=value.isFinite?math.max(0,value.round()):0;
  if(m<60)return '$m min';
  final h=m~/60,r=m%60;
  return r==0?'$h h':'$h h $r m';
}
String _date(DateTime d)=>'${_weekdays[d.weekday-1]}, ${d.day} ${_months[d.month-1]} ${d.year}';
String _time(DateTime d) {
  final hour=d.hour%12==0?12:d.hour%12;
  return '$hour:${d.minute.toString().padLeft(2,'0')} ${d.hour<12?'AM':'PM'}';
}

/// P08 — approved Sessions First. Same existing route, no third-party charts,
/// new assets, playback subscription, simulated statistics, or service changes.
class RoomInsightsScreen extends StatefulWidget {
  const RoomInsightsScreen({super.key});
  @override State<RoomInsightsScreen> createState()=>_RoomInsightsScreenState();
}
class _RoomInsightsScreenState extends State<RoomInsightsScreen> {
  static const _ranges=['week','month','all'];
  static const _labels=['Week','Month','All time'];
  final Map<int,RoomInsights> _cache={};
  final _scroll=ScrollController();
  late final TogetherService _service=context.read<TogetherService>();
  late final AuthState _auth=context.read<AuthState>();
  late String _boundAccount;
  String get _account=>_auth.user?.id??'guest';
  int _range=1,_tab=0,_generation=0;
  bool _loading=true,_failed=false,_sheet=false,_deleting=false;
  RoomInsights? get _data=>_cache[_range];

  @override void initState(){
    super.initState();
    _boundAccount=_account;
    _auth.addListener(_onAuth);
    WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)_load();});
  }
  @override void dispose(){
    ++_generation;
    _auth.removeListener(_onAuth);
    _scroll.dispose();super.dispose();
  }
  void _onAuth(){
    if(!mounted||_boundAccount==_account)return;
    _boundAccount=_account;
    ++_generation;
    setState((){
      _cache.clear();_loading=true;_failed=false;_deleting=false;
      _range=1;_tab=0;
    });
    _load();
  }
  Future<void> _load() async {
    if(!mounted||_deleting)return;
    final generation=++_generation,range=_range,account=_account;
    setState((){_loading=true;_failed=false;});
    RoomInsights? data;
    try{
      final raw=await _service.fetchInsights(_ranges[range]);
      if(raw!=null)data=RoomInsights.fromJson(raw);
    }catch(_){}
    if(!mounted||generation!=_generation||account!=_account||range!=_range)return;
    setState((){
      _loading=false;_failed=data==null;
      if(data!=null)_cache[range]=data;
    });
  }

  Future<void> _chooseRange() async {
    if(_sheet||_deleting)return;
    _sheet=true;
    final account=_account;
    try{
      final index=await RoomSheet.show<int>(context,initial:.37,max:.62,
        builder:(ctx,sc)=>ListView(controller:sc,
          padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(ctx).bottom+14),children:[
            RoomSheetHeader(title:'Time range',onClose:()=>Navigator.pop(ctx)),
            Padding(padding:const EdgeInsets.fromLTRB(18,2,18,6),child:_Group(children:[
              for(var i=0;i<_labels.length;i++)_MenuRow(
                icon:i==2?CupertinoIcons.clock:CupertinoIcons.calendar,
                title:_labels[i],selected:i==_range,onTap:()=>Navigator.pop(ctx,i),showChevron:false),
            ])),
          ]));
      if(!mounted||account!=_account||index==null||index==_range)return;
      // The cache is keyed by range. Never display a previous range's totals
      // behind the new range label while the request is loading.
      if(_scroll.hasClients)_scroll.jumpTo(0);
      setState(()=>_range=index);
      await _load();
    }finally{_sheet=false;}
  }

  Future<void> _session(InsightSession session) async {
    if(_sheet||_deleting)return;
    _sheet=true;
    final account=_account;
    try{
      final open=await RoomSheet.show<bool>(context,initial:.55,max:.85,
        builder:(ctx,sc)=>ListView(controller:sc,
          padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(ctx).bottom+16),children:[
            RoomSheetHeader(title:'Session details',onClose:()=>Navigator.pop(ctx)),
            Padding(padding:const EdgeInsets.fromLTRB(18,4,18,6),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Row(children:[
                  _DateTile(session.startedAt,large:true),
                  const SizedBox(width:11),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    RoomMarquee(session.roomName,style:roomText(21,weight:FontWeight.w700)),
                    const SizedBox(height:4),
                    Text('${_date(session.startedAt)} · ${_time(session.startedAt)}',
                      style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
                  ])),
                ]),
                const SizedBox(height:15),
                _Group(children:[
                  _MenuRow(icon:CupertinoIcons.clock,title:'Duration',value:fmtMinutes(session.minutes)),
                  _MenuRow(icon:CupertinoIcons.music_note,title:'Your role',value:session.role.label),
                  _MenuRow(icon:CupertinoIcons.music_note,title:'Tracks',value:'${session.tracks}'),
                  _MenuRow(icon:CupertinoIcons.heart,title:'Reactions',value:'${session.reactions}'),
                ]),
                const SizedBox(height:14),
                RoomPillButton(label:'View Room Recap',expand:true,onTap:()=>Navigator.pop(ctx,true)),
              ],
            )),
          ]));
      if(mounted&&account==_account&&open==true&&ModalRoute.of(context)?.isCurrent==true){
        await Navigator.of(context).push(CupertinoPageRoute<void>(
          builder:(_)=>RoomRecapScreen(roomRef:session.id),
        ));
      }
    }finally{_sheet=false;}
  }

  Future<void> _milestone(String name) async {
    if(_sheet||_deleting)return;
    _sheet=true;
    try{
      await RoomSheet.show<void>(context,initial:.32,max:.64,
        builder:(ctx,sc)=>ListView(controller:sc,
          padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(ctx).bottom+16),children:[
            RoomSheetHeader(title:'Milestone',onClose:()=>Navigator.pop(ctx)),
            Padding(padding:const EdgeInsets.fromLTRB(18,4,18,6),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Row(children:[
                  const _Award(size:55),
                  const SizedBox(width:12),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(name,style:roomText(20,weight:FontWeight.w700)),
                    const SizedBox(height:3),Text('Unlocked',style:roomText(13,color:AT.label2)),
                  ])),
                ]),
                const SizedBox(height:15),
                RoomPillButton(label:'Done',expand:true,onTap:()=>Navigator.pop(ctx)),
              ],
            )),
          ]));
    }finally{_sheet=false;}
  }

  Future<void> _privacy() async {
    if(_sheet||_deleting)return;
    _sheet=true;
    final account=_account;
    try{
      final confirmed=await RoomSheet.show<bool>(context,initial:.46,max:.80,
        builder:(ctx,sc)=>_PrivacySheet(scroll:sc,service:_service,auth:_auth,account:account));
      if(!mounted||account!=_account||confirmed!=true)return;
      // The sheet returns true only after an explicit destructive confirmation.
      // Delete at page level so dismissal cannot prevent clearing stale data.
      ++_generation;
      setState(()=>_deleting=true);
      bool ok=false;
      try{ok=await _service.deleteInsightsHistory();}catch(_){}
      if(!mounted||account!=_account)return;
      setState((){
        _deleting=false;
        if(ok){
          _cache.clear();
          _tab=0;
          _loading=true;
          _failed=false;
        }
      });
      if(ok){
        if(_scroll.hasClients)_scroll.jumpTo(0);
        await _load();
        if(mounted&&account==_account)appleToast(context,'History deleted');
      }else{
        appleToast(context,'Could not delete history. Try again.');
        // A prior range refresh was invalidated when deletion started.
        await _load();
      }
    }finally{_sheet=false;}
  }

  void _selectTab(int index){
    if(index==_tab)return;
    setState(()=>_tab=index);
  }
  bool _empty(RoomInsights d)=>d.sessions==0&&d.listeningMinutes==0&&d.roomsCreated==0&&d.roomsJoined==0;

  List<Widget> _overview(RoomInsights d)=>[
    if(d.timeline.isNotEmpty)...[
      const _Heading('Listening activity'),
      _ActivityChart(key:ValueKey(_range),buckets:d.timeline),
    ],
    const _Heading('Overview'),
    _MetricGrid(items:[
      ('Rooms created','${d.roomsCreated}'),('Rooms joined','${d.roomsJoined}'),
      ('Longest session',fmtMinutes(d.longestSessionMinutes)),('Songs added','${d.songsAdded}'),
      ('Reactions','${d.reactions}'),('Sessions','${d.sessions}'),
    ]),
    if(d.roleMinutes.values.any((v)=>v>0))...[
      const _Heading('Time by role'),
      _RoleDistribution(minutes:d.roleMinutes),
    ],
    if(d.topArtists.isNotEmpty)...[
      const _Heading('Favourite artists'),
      for(var i=0;i<d.topArtists.length.clamp(0,5);i++)
        _ArtistRow(rank:i+1,artist:d.topArtists[i].$1,plays:d.topArtists[i].$2),
    ],
  ];

  List<Widget> _slivers(){
    final data=_data;
    if(_deleting)return [
      const SliverFillRemaining(hasScrollBody:false,child:Center(child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          CupertinoActivityIndicator(),SizedBox(height:10),Text('Deleting history…',style:AT.subhead),
        ],
      ))),
    ];
    return [
      // The compact summary remains visible on all three tabs.
      SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(18,6,18,8),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          _ListeningSummary(data:data,range:_labels[_range],onRange:_chooseRange),
          if(_loading&&data!=null)const Padding(padding:EdgeInsets.only(top:5,bottom:3),
            child:Center(child:CupertinoActivityIndicator(radius:7))),
          if(_failed&&data!=null)Padding(padding:const EdgeInsets.only(bottom:6),child:Row(children:[
            Expanded(child:Text('Could not refresh',style:roomText(12,color:AT.label2))),
            RoomPillButton(label:'Retry',compact:true,onTap:_load),
          ])),
          const SizedBox(height:6),
          RoomTabs(labels:const ['History','Insights','Milestones'],index:_tab,onChanged:_selectTab),
        ]))),
      if(data==null)
        SliverFillRemaining(hasScrollBody:false,child:
          _loading?const Center(child:CupertinoActivityIndicator()):
          _ErrorState(onRetry:_load))
      else if(_empty(data))
        const SliverToBoxAdapter(child:_Empty(title:'No room history yet'))
      else if(_tab==0)...[
        const SliverToBoxAdapter(child:Padding(padding:EdgeInsets.symmetric(horizontal:18),child:_Heading('Session history'))),
        if(data.history.isEmpty)
          const SliverToBoxAdapter(child:_Empty(title:'No sessions in this range'))
        else
          SliverPadding(padding:const EdgeInsets.symmetric(horizontal:18),sliver:SliverList(
            delegate:SliverChildBuilderDelegate((ctx,i){
              final session=data.history[i];
              return _SessionRow(key:ValueKey(session.id),session:session,onTap:()=>_session(session));
            },childCount:data.history.length),
          )),
      ] else if(_tab==1)
        SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.symmetric(horizontal:18),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:_overview(data))))
      else
        SliverPadding(padding:const EdgeInsets.symmetric(horizontal:18),sliver:SliverList(
          delegate:SliverChildBuilderDelegate((ctx,i){
            if(i==0)return data.milestones.isEmpty?
              const _Empty(title:'No milestones in this range',icon:CupertinoIcons.rosette):
              const _Heading('Milestones');
            final name=data.milestones[i-1];
            return _MilestoneRow(name:name,onTap:()=>_milestone(name));
          },childCount:data.milestones.length+1),
        )),
      const SliverToBoxAdapter(child:SizedBox(height:23)),
    ];
  }
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:_bg,body:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(14,4,14,6),child:Row(children:[
        RoomRoundButton(icon:CupertinoIcons.chevron_left,size:36,hitSize:44,
          tooltip:'Back',onTap:_deleting?null:()=>Navigator.maybePop(context)),
        const SizedBox(width:8),
        Expanded(child:Center(child:RoomMarquee('History & Insights',style:roomText(19,weight:FontWeight.w700)))),
        const SizedBox(width:8),
        RoomRoundButton(icon:CupertinoIcons.shield_lefthalf_fill,size:36,hitSize:44,
          tooltip:'Privacy',onTap:_deleting?null:_privacy),
      ])),
      Expanded(child:RefreshIndicator(
        color:AT.accent,backgroundColor:_inset,onRefresh:()async{if(!_deleting&&!_sheet)await _load();},
        child:CustomScrollView(controller:_scroll,
          physics:const AlwaysScrollableScrollPhysics(parent:BouncingScrollPhysics()),
          slivers:_slivers()),
      )),
    ])),
  );
}

class _ListeningSummary extends StatelessWidget {
  const _ListeningSummary({required this.data,required this.range,required this.onRange});
  final RoomInsights? data;
  final String range;
  final VoidCallback onRange;
  @override Widget build(BuildContext context){
    final d=data;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text('Listened together',style:roomText(14,color:AT.label2,weight:FontWeight.w500),
          maxLines:1,overflow:TextOverflow.ellipsis)),
        const SizedBox(width:8),
        // Small, neutral capsule with a fixed chevron, not a second header row.
        SpringPressable(onTap:onRange,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.96,
          child:Container(height:34,padding:const EdgeInsets.symmetric(horizontal:12),
            decoration:const ShapeDecoration(color:Color(0xFF242429),shape:StadiumBorder()),
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              Text(range,style:roomText(13,weight:FontWeight.w600)),
              const SizedBox(width:5),const Icon(CupertinoIcons.chevron_down,size:12,color:AT.label2),
            ]))),
      ]),
      const SizedBox(height:3),
      _ListeningTime(minutes:d?.listeningMinutes),
      const SizedBox(height:11),
      IntrinsicHeight(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Expanded(child:_SummaryStat(label:'Sessions',value:d==null?'—':'${d.sessions}')),
        const VerticalDivider(width:1,thickness:.5,color:AT.hairline),
        Expanded(child:Padding(padding:const EdgeInsets.only(left:11),child:_SummaryStat(
          label:'Songs played',value:d==null?'—':'${d.tracksTogether}'))),
        const VerticalDivider(width:1,thickness:.5,color:AT.hairline),
        Expanded(child:Padding(padding:const EdgeInsets.only(left:11),child:_SummaryStat(
          label:'Avg session',value:d==null?'—':fmtMinutes(d.avgSessionMinutes)))),
      ])),
      const SizedBox(height:5),
    ]);
  }
}
class _ListeningTime extends StatelessWidget {
  const _ListeningTime({this.minutes});
  final double? minutes;
  @override Widget build(BuildContext context){
    final base=roomText(38,weight:FontWeight.w700);
    final unit=roomText(20,color:AT.label2,weight:FontWeight.w600);
    final m=minutes?.round();
    return Semantics(label:minutes==null?'Listening time unavailable':fmtMinutes(minutes!),excludeSemantics:true,
      child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:
        Text.rich(TextSpan(style:base,children:[
          if(m==null)const TextSpan(text:'—')
          else if(m<60)...[TextSpan(text:'$m'),TextSpan(text:' min',style:unit)]
          else...[TextSpan(text:'${m~/60}'),TextSpan(text:' h',style:unit),
            if(m%60>0)...[TextSpan(text:' ${m%60}'),TextSpan(text:' m',style:unit)]],
        ]),maxLines:1,softWrap:false),
      ));
  }
}
class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label,required this.value});
  final String label,value;
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(value,
      style:roomText(20,weight:FontWeight.w700),maxLines:1)),
    const SizedBox(height:3),
    Text(label,style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
  ]);
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(top:13,bottom:8),
    child:Text(title,style:roomText(20,weight:FontWeight.w700),maxLines:1,overflow:TextOverflow.ellipsis));
}
class _DateTile extends StatelessWidget {
  const _DateTile(this.date,{this.large=false});
  final DateTime date;
  final bool large;
  @override Widget build(BuildContext context)=>Container(
    width:large?57:46,height:large?61:52,
    decoration:BoxDecoration(color:const Color(0xFF202024),borderRadius:BorderRadius.circular(10)),
    alignment:Alignment.center,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(_months[date.month-1].toUpperCase(),style:roomText(11,color:AT.accent,weight:FontWeight.w700)),
      const SizedBox(height:2),Text('${date.day}',style:roomText(large?25:22,weight:FontWeight.w700)),
    ]),
  );
}
class _SessionRow extends StatelessWidget {
  const _SessionRow({super.key,required this.session,required this.onTap});
  final InsightSession session;
  final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Column(children:[
    SpringPressable(onTap:onTap,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
      child:Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[
        _DateTile(session.startedAt),const SizedBox(width:11),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(session.roomName,style:roomText(16,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis),
          const SizedBox(height:4),Text('${session.role.label} · ${session.tracks} tracks',
            style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
        ])),
        const SizedBox(width:8),
        Text(fmtMinutes(session.minutes),style:roomText(12,color:AT.label2),maxLines:1),
        const SizedBox(width:8),
        const SizedBox(width:15,child:Icon(CupertinoIcons.chevron_right,size:13,color:AT.label3)),
      ]))),
    const Padding(padding:EdgeInsets.only(left:57),child:Divider(height:1,thickness:.5,color:AT.hairline)),
  ]);
}

/// Uses the exact server buckets. Horizontal laziness keeps a long all-time
/// timeline lightweight; tapping a bar only updates this small widget.
class _ActivityChart extends StatefulWidget {
  const _ActivityChart({super.key,required this.buckets});
  final List<InsightBucket> buckets;
  @override State<_ActivityChart> createState()=>_ActivityChartState();
}
class _ActivityChartState extends State<_ActivityChart> {
  final _scroll=ScrollController();
  late int _selected=math.max(0,widget.buckets.length-1);
  bool _positioned=false;
  @override void didUpdateWidget(covariant _ActivityChart old){
    super.didUpdateWidget(old);
    if(widget.buckets.length!=old.buckets.length){
      _selected=math.max(0,widget.buckets.length-1);
      _positioned=false;
    }
  }
  @override void dispose(){_scroll.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final buckets=widget.buckets;
    if(buckets.isEmpty)return const SizedBox.shrink();
    final selected=_selected.clamp(0,buckets.length-1).toInt();
    final maxValue=buckets.fold<double>(1,(a,b)=>math.max(a,b.minutes));
    return Container(padding:const EdgeInsets.fromLTRB(12,12,12,10),
      decoration:BoxDecoration(color:const Color(0xFF1B1B20),borderRadius:BorderRadius.circular(15)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        SizedBox(height:114,child:LayoutBuilder(builder:(ctx,c){
          final count=math.min(buckets.length,c.maxWidth<290?6:7);
          final slot=c.maxWidth/count;
          if(!_positioned){
            _positioned=true;
            WidgetsBinding.instance.addPostFrameCallback((_){
              if(mounted&&_scroll.hasClients)_scroll.jumpTo(_scroll.position.maxScrollExtent);
            });
          }
          return Stack(children:[
            const Positioned(top:29,left:0,right:0,child:Divider(height:1,thickness:.5,color:AT.hairline)),
            const Positioned(top:87,left:0,right:0,child:Divider(height:1,thickness:.5,color:AT.hairline)),
            ListView.builder(controller:_scroll,scrollDirection:Axis.horizontal,
              physics:const BouncingScrollPhysics(),itemExtent:slot,itemCount:buckets.length,
              itemBuilder:(_,i){
                final bucket=buckets[i],active=i==selected;
                final height=math.max(3.0,84*bucket.minutes/maxValue).toDouble();
                return Semantics(button:true,selected:active,label:'${bucket.label}: ${fmtMinutes(bucket.minutes)}',
                  child:GestureDetector(behavior:HitTestBehavior.opaque,onTap:(){
                    if(i==selected)return;
                    HapticFeedback.selectionClick();setState(()=>_selected=i);
                  },child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
                    SizedBox(height:86,child:Align(alignment:Alignment.bottomCenter,
                      child:AnimatedContainer(duration:roomMotion(context,240),curve:Curves.easeOutCubic,
                        height:height,width:math.min(22.0,slot*.6).toDouble(),
                        decoration:BoxDecoration(color:bucket.minutes==0?AT.surfaceHi:
                          active?AT.accent:AT.accent.withValues(alpha:.52),
                          borderRadius:BorderRadius.circular(5)),
                      ))),
                    const SizedBox(height:6),
                    Padding(padding:const EdgeInsets.symmetric(horizontal:2),child:Text(bucket.label,
                      style:roomText(11,color:active?AT.label:AT.label2,weight:active?FontWeight.w600:FontWeight.w400),
                      maxLines:1,overflow:TextOverflow.ellipsis)),
                    const SizedBox(height:3),
                  ])),
                );
              }),
          ]);
        })),
        const SizedBox(height:6),
        Semantics(liveRegion:true,child:Row(children:[
          Expanded(child:Text(buckets[selected].label,style:roomText(12,color:AT.label2),
            maxLines:1,overflow:TextOverflow.ellipsis)),
          const SizedBox(width:8),
          Text(fmtMinutes(buckets[selected].minutes),style:roomText(13,weight:FontWeight.w600),maxLines:1),
        ])),
      ]),
    );
  }
}
class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.items});
  final List<(String,String)> items;
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(ctx,c){
    final columns=c.maxWidth<245?1:2;
    final width=(c.maxWidth-(columns-1)*8)/columns;
    return Wrap(spacing:8,runSpacing:8,children:[
      for(final item in items)SizedBox(width:width,child:Container(
        constraints:const BoxConstraints(minHeight:68),
        padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
        decoration:BoxDecoration(color:_card,borderRadius:BorderRadius.circular(12)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item.$1,style:roomText(12,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis),
          const SizedBox(height:4),
          FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:
            Text(item.$2,style:roomText(21,weight:FontWeight.w700),maxLines:1)),
        ]),
      )),
    ]);
  });
}
const _roleColors={
  RoomRole.host:Color(0xFFFF375F),
  RoomRole.coHost:Color(0xFFF0A45A),
  RoomRole.dj:Color(0xFF9F79E4),
  RoomRole.member:Color(0xFF9999A7),
  RoomRole.listener:Color(0xFF55A6BD),
};
class _RoleDistribution extends StatelessWidget {
  const _RoleDistribution({required this.minutes});
  final Map<RoomRole,double> minutes;
  @override Widget build(BuildContext context){
    final roles=RoomRole.values.reversed.where((r)=>(minutes[r]??0)>0).toList();
    final total=roles.fold<double>(0,(a,r)=>a+minutes[r]!);
    if(total<=0)return const SizedBox.shrink();
    return Column(children:[
      ClipRRect(borderRadius:BorderRadius.circular(8),child:SizedBox(height:12,child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        for(var i=0;i<roles.length;i++)...[
          if(i>0)const SizedBox(width:2),
          Expanded(flex:math.max(1,(minutes[roles[i]]!/total*1000).round()),
            child:ColoredBox(color:_roleColors[roles[i]]!)),
        ],
      ]))),
      const SizedBox(height:8),
      for(final role in roles)Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[
        Container(width:9,height:9,decoration:BoxDecoration(color:_roleColors[role]!,borderRadius:BorderRadius.circular(3))),
        const SizedBox(width:8),
        Expanded(child:Text(role.label,style:roomText(13,color:AT.label2))),
        Text(fmtMinutes(minutes[role]!),style:roomText(13,weight:FontWeight.w600)),
      ])),
    ]);
  }
}
class _ArtistRow extends StatelessWidget {
  const _ArtistRow({required this.rank,required this.artist,required this.plays});
  final int rank,plays;
  final String artist;
  @override Widget build(BuildContext context)=>Column(children:[
    Padding(padding:const EdgeInsets.symmetric(vertical:11),child:Row(children:[
      SizedBox(width:17,child:Text('$rank',style:roomText(13,color:AT.label2),textAlign:TextAlign.center)),
      const SizedBox(width:9),
      Expanded(child:Text(artist,style:roomText(15,weight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis)),
      const SizedBox(width:8),Text('$plays plays',style:roomText(12,color:AT.label2)),
    ])),
    const Divider(height:1,thickness:.5,color:AT.hairline),
  ]);
}
class _Award extends StatelessWidget {
  const _Award({this.size=38});
  final double size;
  @override Widget build(BuildContext context)=>Container(width:size,height:size,
    decoration:const BoxDecoration(color:Color(0xFF33291E),shape:BoxShape.circle),
    child:Icon(CupertinoIcons.rosette,color:AT.amber,size:size*.52));
}
class _MilestoneRow extends StatelessWidget {
  const _MilestoneRow({required this.name,required this.onTap});
  final String name;
  final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Column(children:[
    SpringPressable(onTap:onTap,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
      child:Padding(padding:const EdgeInsets.symmetric(vertical:9),child:Row(children:[
        const _Award(),const SizedBox(width:11),
        Expanded(child:Text(name,style:roomText(15,weight:FontWeight.w600),maxLines:2,overflow:TextOverflow.ellipsis)),
        const SizedBox(width:7),const Icon(CupertinoIcons.chevron_right,size:13,color:AT.label3),
      ]))),
    const Padding(padding:EdgeInsets.only(left:49),child:Divider(height:1,thickness:.5,color:AT.hairline)),
  ]);
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title,this.icon=CupertinoIcons.music_note});
  final String title;
  final IconData icon;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:48,horizontal:16),child:Column(children:[
    Icon(icon,size:33,color:AT.label3),const SizedBox(height:12),
    Text(title,style:roomText(16,weight:FontWeight.w600),textAlign:TextAlign.center),
  ]));
}
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});
  final VoidCallback onRetry;
  @override Widget build(BuildContext context)=>Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
    const Icon(CupertinoIcons.wifi_slash,size:34,color:AT.label3),const SizedBox(height:11),
    Text('Could not load insights',style:roomText(15,color:AT.label2)),const SizedBox(height:13),
    RoomPillButton(label:'Retry',compact:true,onTap:onRetry),
  ]));
}
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;
  @override Widget build(BuildContext context)=>ClipRRect(borderRadius:BorderRadius.circular(13),
    child:ColoredBox(color:_inset,child:Column(children:[
      for(var i=0;i<children.length;i++)...[
        if(i>0)const Padding(padding:EdgeInsets.only(left:43),child:Divider(height:1,thickness:.5,color:AT.hairline)),
        children[i],
      ],
    ])));
}
class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon,required this.title,this.value,this.onTap,
    this.selected=false,this.destructive=false,this.showChevron=true});
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final bool selected,destructive,showChevron;
  @override Widget build(BuildContext context){
    final color=destructive?AT.red:AT.label;
    return SpringPressable(onTap:onTap,pressedScale:MediaQuery.disableAnimationsOf(context)?1:.98,
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
        child:ConstrainedBox(constraints:const BoxConstraints(minHeight:24),child:Row(children:[
          SizedBox(width:22,child:Icon(icon,size:18,color:destructive?AT.red:AT.label2)),
          const SizedBox(width:10),
          Expanded(child:Text(title,style:roomText(15,color:color),maxLines:1,overflow:TextOverflow.ellipsis)),
          if(value!=null)...[const SizedBox(width:7),Flexible(flex:2,child:Text(value!,
            style:roomText(13,color:AT.label2),maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.right))],
          if(selected)...[const SizedBox(width:7),const SizedBox(width:15,
            child:Icon(CupertinoIcons.checkmark,size:15,color:AT.accent))]
          else if(onTap!=null&&showChevron)...[const SizedBox(width:7),const SizedBox(width:15,
            child:Icon(CupertinoIcons.chevron_right,size:13,color:AT.label3))]
          else if(!showChevron)const SizedBox(width:15),
        ])),
      ));
  }
}

/// One shared RoomSheet route for privacy and the explicit delete confirmation.
/// The real server controls the save toggle; failures keep its last known value.
class _PrivacySheet extends StatefulWidget {
  const _PrivacySheet({required this.scroll,required this.service,required this.auth,required this.account});
  final ScrollController scroll;
  final TogetherService service;
  final AuthState auth;
  final String account;
  @override State<_PrivacySheet> createState()=>_PrivacySheetState();
}
class _PrivacySheetState extends State<_PrivacySheet>{
  bool? _save;
  int? _retentionDays;
  bool _loading=true,_failed=false,_busy=false,_confirm=false;
  bool get _sameAccount=>(widget.auth.user?.id??'guest')==widget.account;
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    if(!mounted||!_sameAccount)return;
    setState((){_loading=true;_failed=false;});
    Map<String,dynamic>? response;
    try{response=await widget.service.fetchInsightsPrivacy();}catch(_){}
    if(!mounted||!_sameAccount)return;
    final save=response?['saveHistory'];
    final days=response?['retentionDays'];
    setState((){
      _loading=false;
      _failed=save is! bool;
      if(save is bool)_save=save;
      if(days is num&&days.isFinite)_retentionDays=days.toInt();
    });
  }
  Future<void> _toggle(bool value) async {
    if(_busy||_loading||_failed||_save==null||!_sameAccount)return;
    final previous=_save;
    setState((){_save=value;_busy=true;});
    var ok=false;
    try{
      // Preserve the existing retention value when the backend provided it.
      ok=await widget.service.setInsightsPrivacy(saveHistory:value,retentionDays:_retentionDays);
    }catch(_){}
    if(!mounted||!_sameAccount)return;
    setState((){_busy=false;if(!ok)_save=previous;});
    if(!ok)appleToast(context,'Could not update setting.');
  }
  void _showConfirm(bool value){
    if(_busy||!_sameAccount)return;
    HapticFeedback.selectionClick();
    if(widget.scroll.hasClients)widget.scroll.jumpTo(0);
    setState(()=>_confirm=value);
  }
  Widget _settings()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    _Group(children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),child:Row(children:[
        Expanded(child:Text('Save room history',style:roomText(15),maxLines:1,overflow:TextOverflow.ellipsis)),
        if(_loading||_busy)const Padding(padding:EdgeInsets.symmetric(horizontal:7),child:CupertinoActivityIndicator(radius:8)),
        if(_save!=null)CupertinoSwitch(value:_save!,activeTrackColor:AT.green,
          onChanged:_loading||_failed||_busy?null:_toggle),
      ])),
    ]),
    if(_failed)...[
      const SizedBox(height:7),Row(children:[
        Expanded(child:Text('Could not load privacy setting.',style:roomText(12,color:AT.label2))),
        RoomPillButton(label:'Retry',compact:true,onTap:_load),
      ]),
    ],
    Padding(padding:const EdgeInsets.fromLTRB(1,8,1,14),child:Text(
      'Turning this off stops new room history from being saved. Existing history stays until you delete it.',
      style:roomText(13,color:AT.label2))),
    _Group(children:[
      _MenuRow(icon:CupertinoIcons.trash,title:'Delete all room history',destructive:true,
        onTap:_busy||_loading||!_sameAccount?null:()=>_showConfirm(true)),
    ]),
  ]);
  Widget _confirmation()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('All Room Together history and listening statistics will be permanently removed.',
      style:roomText(14,color:AT.label2)),
    const SizedBox(height:14),
    RoomPillButton(label:'Delete history',style:PillStyle.destructive,expand:true,
      onTap:_sameAccount?()=>Navigator.pop(context,true):null),
    const SizedBox(height:7),
    RoomPillButton(label:'Cancel',style:PillStyle.plain,expand:true,onTap:()=>_showConfirm(false)),
  ]);
  @override Widget build(BuildContext context)=>ListView(controller:widget.scroll,
    padding:EdgeInsets.only(bottom:MediaQuery.paddingOf(context).bottom+16),children:[
      RoomSheetHeader(title:_confirm?'Delete history?':'Privacy',
        leading:_confirm?RoomRoundButton(icon:CupertinoIcons.chevron_left,size:34,hitSize:40,
          tooltip:'Privacy',onTap:()=>_showConfirm(false)):null,onClose:()=>Navigator.pop(context,false)),
      Padding(padding:const EdgeInsets.fromLTRB(18,4,18,6),child:AnimatedSwitcher(
        duration:roomMotion(context,220),switchInCurve:Curves.easeOutCubic,
        layoutBuilder:(current,old)=>Stack(alignment:Alignment.topCenter,children:[
          for(final child in old)IgnorePointer(child:child),?current,
        ]),
        transitionBuilder:(child,animation)=>FadeTransition(opacity:animation,
          child:SlideTransition(position:Tween<Offset>(begin:const Offset(.035,0),end:Offset.zero).animate(animation),child:child)),
        child:KeyedSubtree(key:ValueKey(_confirm),child:_confirm?_confirmation():_settings()),
      )),
    ]);
}
