import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_menu_route.dart';
import '../../models/room_models.dart';
import '../../services/player_state.dart';
import '../../services/together_service.dart';
import 'achievements/achievements_screen.dart';
import 'activity/activity_feed.dart';
import 'bookmarks/moments_sheet.dart';
import 'dj/dj_settings_sheet.dart';
import 'insights/room_insights_screen.dart';
import 'invite/invitation_sheet.dart';
import 'recommendations/recommendations_sheet.dart';
import 'requests/requests_sheet.dart';
import 'stats/room_stats_sheet.dart';
import 'theme/room_theme_ui.dart';
import 'room_config_sheet.dart';

Color roleColor(RoomRole r) => switch (r) {
      RoomRole.host => AT.amber,
      RoomRole.coHost => AT.accent,
      RoomRole.dj => AT.blue,
      _ => AT.label3,
    };

class RolePill extends StatelessWidget {
  const RolePill(this.role, {super.key});
  final RoomRole role;
  @override
  Widget build(BuildContext context) {
    final c = roleColor(role);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: ShapeDecoration(color: c.withValues(alpha: 0.18), shape: const StadiumBorder()),
      child: Text(role.label, style: AT.micro.copyWith(color: role == RoomRole.listener || role == RoomRole.member ? AT.label2 : c)),
    );
  }
}

// ═══════════════════════════ Member sheet ═══════════════════════════

Future<void> showMemberSheet(BuildContext context, TogetherMember m) {
  return ZenMenuRoute.dropdown<void>(context:context,builder:(_)=>_MemberBody(member:m));
}

class _MemberBody extends StatelessWidget {
  const _MemberBody({required this.member});
  final TogetherMember member;

  /// Roles caller may assign (cosmetic filter; server re-validates everything).
  List<RoomRole> _assignable(TogetherService t) {
    final cfg = t.roomConfig;
    final mine = t.myRole;
    return RoomRole.values.where((r) {
      if (r == RoomRole.host) return false;
      if (cfg != null && !cfg.enabledRoles.contains(r)) return false;
      return t.isHost || r.rank < mine.rank;
    }).toList()
      ..sort((a, b) => b.rank.compareTo(a.rank));
  }

  Future<bool> _confirm(BuildContext context, String title, String msg, String action) async {
    return ZenDropdown.showConfirmSheet(context:context,title:title,message:msg,confirmLabel:action);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();
    // Re-read live member so role changes update in real time.
    final m = t.members.firstWhere((x) => x.userId == member.userId, orElse: () => member);
    final role = RoomRole.parse(m.role);
    final isMe = m.userId == t.myUserId;
    final canRoles = !isMe && role != RoomRole.host && t.can(RoomPermission.manageRoles);
    final canKick = !isMe && role != RoomRole.host && (t.isHost || (t.can(RoomPermission.moderateChat) && role.rank < t.myRole.rank));

    Future<void> run(Future<bool> Function() f, String fail) async {
      final ok = await f();
      if (!context.mounted) return;
      if (ok) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.heavyImpact();
        appleToast(context, fail);
      }
    }

    return ZenDropdown.actionList(
      title: isMe ? '${m.username} (You)' : m.username,
      subtitle: "${role.label} · ${m.lastPing > 0 ? 'Online' : 'Offline'}",
      groups: [[
          if (canRoles)
            ZenDropdownItem(
              icon: CupertinoIcons.arrow_up_arrow_down,
              title: 'Change role',
              onTap: () async {
                final opts = _assignable(t);
                if (opts.isEmpty) {
                  appleToast(context, 'No other roles are enabled in this room.');
                  return;
                }
                RoomRole? r;
                await ZenDropdown.show<void>(
                  context: context,
                  title: 'Role', subtitle: m.username,
                  compact: true,
                  items: [
                    for (final o in opts)
                      ZenDropdownItem(
                        title: o.label,
                        icon: CupertinoIcons.person_badge_plus,
                        isSelected: o == role,
                        onTap: () => r = o,
                      ),
                  ],
                );
                if (r != null && r != role) await run(() => t.setMemberRole(m.userId, r!), 'Could not change role.');
              },
            ),
          if (t.isHost && !isMe)
            ZenDropdownItem(
              icon: CupertinoIcons.star_fill,
              title: 'Make host',
              subtitle: 'You become a co-host',
              onTap: () async {
                if (await _confirm(context, 'Transfer ownership?', '${m.username} becomes the host. You keep a co-host role.', 'Transfer')) {
                  await run(() => t.transferOwnership(m.userId), 'Could not transfer ownership.');
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          if (canKick)
            ZenDropdownItem(
              icon: CupertinoIcons.person_badge_minus,
              title: 'Remove from room',
              isDestructive: true,
              onTap: () async {
                if (await _confirm(context, 'Remove ${m.username}?', 'They can rejoin with the code unless you block them.', 'Remove')) {
                  await run(() => t.removeMember(m.userId), 'Could not remove member.');
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          if (canKick)
            ZenDropdownItem(
              icon: CupertinoIcons.nosign,
              title: 'Block',
              isDestructive: true,
              onTap: () async {
                if (await _confirm(context, 'Block ${m.username}?', 'They cannot rejoin this room.', 'Block')) {
                  await run(() => t.blockMember(m.userId), 'Could not block member.');
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
      ]],
    );
  }
}

// ═══════════════════════════ Room menu ═══════════════════════════

Future<void> showRoomMenu(BuildContext context) {
  return ZenMenuRoute.dropdown<void>(context:context,builder:(_)=>const _MenuBody());
}

class _MenuBody extends StatefulWidget {
  const _MenuBody();
  @override
  State<_MenuBody> createState()=>_MenuBodyState();
}
class _MenuBodyState extends State<_MenuBody> {
  bool _share=true;
  bool _saving=false;

  Future<void> _leave(BuildContext context, TogetherService t) async {
    final host = t.isHost;
    final ok = await ZenDropdown.showConfirmSheet(context:context,title:'Leave Room?',
      message:host?'The room keeps playing. Host passes to the next eligible person.':'The room continues without you.', confirmLabel:'Leave');
    if (ok == true) {
      if (context.mounted) Navigator.pop(context);
      await t.leaveRoom();
    }
  }

  Future<void> _close(BuildContext context, TogetherService t) async {
    final ok = await ZenDropdown.showConfirmSheet(context:context,title:'Close Room?',
      message:'The session ends now for everyone. This cannot be undone.',confirmLabel:'Close Room');
    if (ok != true) return;
    final done = await t.closeRoom();
    if (!context.mounted) return;
    if (done) {
      HapticFeedback.heavyImpact();
      Navigator.pop(context);
    } else {
      appleToast(context, 'Could not close the room. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();
    final cfg = t.roomConfig;
    final ends = t.roomEndsAt;

    return ZenDropdown.actionList(
      title: cfg?.name.isNotEmpty == true ? cfg!.name : 'Room',
      subtitle: [t.myRole.label, if(ends!=null)'Ends ${_endsLabel(ends)}'].join(' · '),
      groups:[
        [
          ZenDropdownItem(title:t.roomCode,subtitle:'Room code',icon:CupertinoIcons.doc_on_doc,
            onTap: t.can(RoomPermission.invite) ? () {
              Clipboard.setData(ClipboardData(text:t.roomCode));
              appleToast(context,'Code copied',icon:CupertinoIcons.checkmark_circle_fill);
            }:null),
          ZenDropdownItem(title:'Invite People',icon:CupertinoIcons.qrcode,
            subtitle:t.joinRequests.isEmpty?'QR, links & waiting room':'${t.joinRequests.length} waiting',
            onTap:()=>showInvitationSheet(context)),
        ],
        [
          ZenDropdownItem(title:'Moments',icon:CupertinoIcons.bookmark,onTap:()=>showBookmarksSheet(context,momentActionsFor(context))),
          ZenDropdownItem(title:'Reaction Timeline',icon:CupertinoIcons.heart,onTap:()=>showReactionTimelineSheet(context,momentActionsFor(context))),
          ZenDropdownItem(title:'Song Requests',icon:CupertinoIcons.music_note_list,subtitle:t.pendingRequestCount==0?null:'${t.pendingRequestCount} pending',onTap:()=>showRequestsSheet(context)),
          ZenDropdownItem(title:'Discover',icon:CupertinoIcons.sparkles,onTap:()=>showRecommendationsSheet(context)),
        ],
        [
          ZenDropdownItem(title:'Activity',icon:CupertinoIcons.list_bullet,onTap:()=>showActivitySheet(context)),
          ZenDropdownItem(title:'Room Stats',icon:CupertinoIcons.chart_pie,onTap:()=>showRoomStatsSheet(context)),
          ZenDropdownItem(title:'Theme',icon:CupertinoIcons.paintbrush,onTap:()=>showThemeSheet(context)),
          ZenDropdownItem(title:'Party Display',icon:CupertinoIcons.tv,onTap:()=>Navigator.of(context).push(CupertinoPageRoute<void>(builder:(_)=>const _PartyDisplayScreen()))),
          ZenDropdownItem(title:'DJ Controls',icon:CupertinoIcons.slider_horizontal_3,onTap:()=>showDjSettingsSheet(context)),
          if(cfg!=null) ZenDropdownItem(title:t.isHost?'Permissions':'Roles & Permissions',icon:CupertinoIcons.lock_shield,onTap:()=>AppleSheet.show<void>(context,initial:.8,builder:(ctx,sc)=>_PermissionsBody(scroll:sc))),
        ],
        [
          ZenDropdownItem(title:'Room Insights',icon:CupertinoIcons.chart_bar,onTap:()=>Navigator.of(context).push(CupertinoPageRoute<void>(builder:(_)=>const RoomInsightsScreen()))),
          ZenDropdownItem(title:'Achievements',icon:CupertinoIcons.rosette,onTap:()=>Navigator.of(context).push(CupertinoPageRoute<void>(builder:(_)=>const AchievementsScreen()))),
          ZenDropdownItem(title:'Share Activity',icon:CupertinoIcons.eye,isSelected:_share,subtitle:'Share your status and position',enabled:!_saving,onTap:() async {
            setState((){_saving=true;_share=!_share;});
            try {
              final ok=await t.setActivityVisibility(_share);
              if(!ok && mounted){setState(()=>_share=!_share);if(context.mounted)appleToast(context,'Could not update privacy.');}
            }finally{if(mounted)setState(()=>_saving=false);}
          }),
          ZenDropdownItem(title:'Quiet Mode',icon:CupertinoIcons.bell_slash,isSelected:t.quietReactions,onTap:()=>t.setQuietReactions(!t.quietReactions)),
          ZenDropdownItem(title:'Connection Details',icon:CupertinoIcons.wifi,
            subtitle:[t.syncHealth.name, if(t.pingMs>0)'${t.pingMs} ms', t.leaveSync?'Detached':'In sync'].join(' · '),
            onTap: () => AppleSheet.show<void>(
                context,
                initial: .58,
                builder: (ctx, sc) => Consumer<TogetherService>(
                  builder: (ctx, t, _) => ListView(
                    controller: sc,
                    children: [
                      SheetHeader(
                        title: 'Connection Details',
                        subtitle: 'Room ${t.roomCode}',
                        onClose: () => Navigator.pop(ctx),
                      ),
                      GroupedSection(
                        title: 'Status',
                        children: [
                          AppleRow(
                            title: 'Room connection',
                            trailing: Text(
                              t.syncHealth == SyncHealth.disconnected ? 'Reconnecting' : 'Connected',
                              style: AT.subhead.copyWith(
                                color: t.syncHealth == SyncHealth.disconnected ? AT.amber : AT.green,
                              ),
                            ),
                          ),
                          AppleRow(
                            title: 'Music sync',
                            trailing: Text(
                              t.pingMs > 0 ? '${t.syncHealth.name} (${t.pingMs} ms)' : t.syncHealth.name,
                              style: AT.subhead,
                            ),
                          ),
                          AppleSwitchRow(
                            title: 'Follow room playback',
                            value: !t.leaveSync,
                            onChanged: (_) => t.toggleLeaveSync(),
                          ),
                        ],
                      ),
                      GroupedSection(
                        title: 'Diagnostics',
                        children: [
                          AppleRow(title: 'Queue revision', trailing: Text('${t.queueRevision}', style: AT.subhead)),
                          AppleRow(title: 'Last applied event', trailing: Text('#${t.lastSeq}', style: AT.subhead)),
                          AppleRow(title: 'Your role', trailing: Text(t.myRole.label, style: AT.subhead)),
                        ],
                      ),
                      if (t.syncHealth == SyncHealth.disconnected)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: PillButton(
                            label: 'Retry connection',
                            expand: true,
                            onTap: t.retryRoomConnection,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if(t.can(RoomPermission.manageRoles)) ZenDropdownItem(title:'Blocked Members',icon:CupertinoIcons.nosign,onTap:()=>AppleSheet.show<void>(context,initial:.65,builder:(ctx,sc)=>_BlockedMembers(scroll:sc))),
        ],
        [
          ZenDropdownItem(title:'Leave Room',icon:CupertinoIcons.square_arrow_left,onTap:()=>_leave(context,t)),
          if(t.isHost)ZenDropdownItem(title:'Close Room',isDestructive:true,icon:CupertinoIcons.xmark_octagon,onTap:()=>_close(context,t)),
        ]
      ]);
  }

  String _endsLabel(DateTime d) {
    final left = d.difference(DateTime.now());
    if (left.isNegative) return 'Ending…';
    if (left.inMinutes < 60) return 'in ${left.inMinutes} min';
    return 'in ${left.inHours} h ${left.inMinutes % 60} min';
  }
}

class _PermissionsBody extends StatefulWidget {
  const _PermissionsBody({required this.scroll});
  final ScrollController scroll;
  @override
  State<_PermissionsBody> createState() => _PermissionsBodyState();
}

class _PermissionsBodyState extends State<_PermissionsBody> {
  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();
    final cfg = t.roomConfig;
    if (cfg == null) return const SizedBox.shrink();
    final editable = t.isHost;

    return Column(children: [
      SheetHeader(title: 'Permissions', onClose: () => Navigator.pop(context)),
      Expanded(
        child: ListView(controller: widget.scroll, padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24), children: [
          GroupedSection(title: 'Roles in this room', children: [
            AppleRow(title: RoomRole.values.reversed.where(cfg.enabledRoles.contains).map((r) => r.label).join(' · ')),
          ]),
          PermissionEditor(
            config: cfg,
            readOnly: !editable,
            onChanged: () async {
              // Optimistic edit already applied to local copy; send patch, server echo is authoritative.
              final ok = await t.updateRoomConfig(cfg.toJson()..remove('password')..remove('name'));
              if (!ok && context.mounted) appleToast(context, 'Could not save permissions.');
            },
          ),
        ]),
      ),
    ]);
  }
}

class _BlockedMembers extends StatefulWidget{
 const _BlockedMembers({required this.scroll});final ScrollController scroll;
 @override State<_BlockedMembers> createState()=>_BlockedMembersState();
}
class _BlockedMembersState extends State<_BlockedMembers>{
 List<Map> items=[];bool loading=true,error=false;
 @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_)=>load());}
 Future<void> load()async{if(!mounted)return;setState(()=>loading=true);final t=context.read<TogetherService>();final r=await t.apiCall('GET','/rooms/${t.roomCode}/blocks');if(!mounted)return;setState((){loading=false;error=r==null;items=(r?['blocks'] as List? ?? []).whereType<Map>().toList();});}
 Future<void> unblock(String id)async{final t=context.read<TogetherService>();final r=await t.apiCall('DELETE','/rooms/${t.roomCode}/blocks/${Uri.encodeComponent(id)}');if(!mounted)return;if(r==null)appleToast(context,'Could not unblock');await load();}
 @override Widget build(BuildContext context)=>ListView(controller:widget.scroll,children:[SheetHeader(title:'Blocked members',onClose:()=>Navigator.pop(context)),if(loading)const Center(child:CupertinoActivityIndicator())else if(error)PillButton(label:'Retry',onTap:load)else GroupedSection(children:[if(items.isEmpty)const AppleRow(title:'No blocked members'),for(final m in items)AppleRow(title:(m['displayName']??m['userId']??'Unknown').toString(),trailing:PillButton(label:'Unblock',compact:true,onTap:()=>unblock(m['userId'].toString())))])]);
}

class _PartyDisplayScreen extends StatefulWidget {
  const _PartyDisplayScreen();
  @override
  State<_PartyDisplayScreen> createState() => _PartyDisplayScreenState();
}

class _PartyDisplayScreenState extends State<_PartyDisplayScreen> {
  bool _pureBlack = false;

  @override
  Widget build(BuildContext context) {
    final t = context.watch<TogetherService>();
    final player = context.watch<PlayerState>();
    final cur = t.currentTrack;
    final next = t.queue.isNotEmpty ? t.queue.first.track : null;

    return Scaffold(
      backgroundColor: _pureBlack ? Colors.black : AT.bg,
      body: Stack(
        children: [
          if (!_pureBlack && cur?.coverUrl.isNotEmpty == true)
            Positioned.fill(child: ArtworkAmbient(url: cur!.coverUrl)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleIconButton(
                        icon: CupertinoIcons.xmark,
                        onTap: () => Navigator.pop(context),
                        tooltip: 'Exit Party Display',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          t.roomConfig?.name ?? 'Room Together',
                          style: AT.headline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PillButton(
                        label: _pureBlack ? 'Ambient' : 'Black',
                        compact: true,
                        style: PillStyle.glass,
                        onTap: () => setState(() => _pureBlack = !_pureBlack),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (cur != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                        width: 220,
                        height: 220,
                        child: cur.coverUrl.isNotEmpty
                            ? Image.network(cur.coverUrl, fit: BoxFit.cover)
                            : const ColoredBox(color: AT.surfaceHi, child: Icon(CupertinoIcons.music_note, size: 64, color: AT.label2)),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(cur.title, style: AT.largeTitle, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    Text(cur.artist, style: AT.title3.copyWith(color: AT.label2), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 18),
                    ValueListenableBuilder<Duration>(
                      valueListenable: player.positionNotifier,
                      builder: (_, pos, _) {
                        final total = cur.durationSeconds > 0 ? cur.durationSeconds : 1;
                        final frac = (pos.inSeconds / total).clamp(0.0, 1.0);
                        return SizedBox(
                          width: 280,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: frac,
                              minHeight: 4,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(AT.accent),
                            ),
                          ),
                        );
                      },
                    ),
                  ] else
                    const Text('Waiting for music…', style: AT.title2),
                  const Spacer(),
                  if (next != null)
                    Text(
                      'Up next: ${next.title} · ${next.artist}',
                      style: AT.footnote,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
