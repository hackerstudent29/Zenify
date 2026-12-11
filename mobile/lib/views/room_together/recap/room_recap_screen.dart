import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../design_system/apple/apple_kit.dart';
import '../../../design_system/apple/apple_tokens.dart';
import '../../../models/room_phase2_models.dart';
import '../../../services/library_store.dart';
import '../../../services/together_service.dart';
import '../../../utils/share_image.dart';

/// Opens after ROOM_CLOSED / ROOM_RECAP_READY, or from insights history.
/// [roomRef] = room code or room id the backend accepts at GET /recaps/{ref}.
class RoomRecapScreen extends StatefulWidget {
  const RoomRecapScreen({super.key, required this.roomRef});
  final String roomRef;
  @override
  State<RoomRecapScreen> createState() => _RoomRecapScreenState();
}

class _RoomRecapScreenState extends State<RoomRecapScreen> {
  RoomRecap? _r;
  bool _failed = false;
  int _tries = 0;
  int _idx = 0;
  final _shareKey = GlobalKey();
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    final r = await context.read<TogetherService>().fetchRecap(widget.roomRef);
    if (!mounted) return;
    if (r == null && _tries++ < 3) {
      // Recap is generated server-side after close; give it a moment.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted) return _load();
    }
    if (mounted) {
      setState(() {
        _r = r;
        _failed = r == null;
      });
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final ok = await shareBoundaryAsImage(_shareKey, fileName: 'zenify_recap_${widget.roomRef}', text: 'Our Room Together recap on Zenify');
    if (!mounted) return;
    setState(() => _sharing = false);
    if (!ok) appleToast(context, 'Could not create the image.');
  }

  String _dur(double m) => m < 60 ? '${m.round()} min' : '${(m / 60).toStringAsFixed(m % 60 == 0 ? 0 : 1)} h';

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      backgroundColor: AT.bg,
      body: Stack(children: [
        Positioned.fill(child: ArtworkAmbient(url: r?.coverUrl ?? '')),
        SafeArea(
          child: _failed
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Recap is not ready', style: AT.headline),
                  const SizedBox(height: 12),
                  PillButton(label: 'Try again', compact: true, style: PillStyle.glass, onTap: () {
                    _tries = 0;
                    _load();
                  }),
                  const SizedBox(height: 8),
                  PillButton(label: 'Close', compact: true, style: PillStyle.plain, onTap: () => Navigator.pop(context)),
                ]))
              : r == null
                  ? const Center(child: CupertinoActivityIndicator())
                  : ListView(physics: const BouncingScrollPhysics(), padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
                      Row(children: [
                        CircleIconButton(icon: CupertinoIcons.chevron_left, onTap: () => Navigator.pop(context)),
                        const Spacer(),
                        CircleIconButton(icon: CupertinoIcons.share, onTap: _sharing ? null : _share, tooltip: 'Share Room Wrapped'),
                      ]),
                      const SizedBox(height: 16),
                      Text(r.roomName, style: AT.largeTitle),
                      const SizedBox(height: 4),
                      const Text('Room Wrapped', style: AT.subhead),
                      const SizedBox(height: 16),
                      RepaintBoundary(key: _shareKey, child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(color: const Color(0xFF24212E), borderRadius: BorderRadius.circular(16)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('SESSION COMPLETE', style: AT.micro.copyWith(color: AT.accent, letterSpacing: 1.2)),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('Together for', style: AT.subhead),
                              Text(_dur(r.durationMinutes), style: AT.largeTitle.copyWith(fontSize: 38)),
                              const SizedBox(height: 2),
                              Text('A night worth remembering', style: AT.caption.copyWith(color: Colors.white60)),
                            ])),
                            SizedBox(width: 96, height: 96, child: Stack(alignment: Alignment.center, children: [
                              for (final size in [96.0, 80.0, 64.0, 48.0, 32.0]) Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF83768F), width: 1.5))),
                              Container(width: 16, height: 16, decoration: const BoxDecoration(color: AT.accent, shape: BoxShape.circle)),
                            ])),
                          ]),
                          const SizedBox(height: 12),
                          const Divider(color: AT.hairline),
                          Row(children: [
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${r.songs}', style: AT.title3), const Text('Songs played', style: AT.footnote)])),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${r.participants}', style: AT.title3), const Text('Listeners', style: AT.footnote)])),
                          ]),
                        ]),
                      )),
                      const SizedBox(height: 16),
                      GroupedSection(children: [
                        AppleRow(
                          leading: const IconTile(CupertinoIcons.music_note_list, size: 28, color: AT.accent),
                          title: 'Save Session Mix',
                          subtitle: 'Private playlist from this session',
                          chevron: true,
                          onTap: () {
                            LibraryStore.instance.createPlaylist('${r.roomName} Mix');
                            appleToast(context, 'Saved "${r.roomName} Mix" to Playlists', icon: CupertinoIcons.checkmark_circle_fill);
                          },
                        ),
                      ]),
                      const SizedBox(height: 12),
                      PillTabs(labels: const ['Room', 'You'], index: _idx, onChanged: (i) => setState(() => _idx = i)),
                      const SizedBox(height: 14),
                      if (_idx == 0) ...[
                        const Text('Top tracks', style: AT.title3),
                        if (r.topTrack != null) AppleRow(leading: const IconTile(CupertinoIcons.music_note), title: r.topTrack!, subtitle: 'Most played song'),
                        if (r.topArtist != null) AppleRow(leading: const IconTile(CupertinoIcons.person), title: r.topArtist!, subtitle: 'Most played artist'),
                        if (r.mostReactedTrack != null) AppleRow(leading: const IconTile(CupertinoIcons.heart), title: r.mostReactedTrack!, subtitle: 'Most reacted song'),
                        const SizedBox(height: 12),
                        const Text('Room highlights', style: AT.title3),
                        AppleRow(title: 'Reactions', trailing: Text('${r.reactions}', style: AT.subhead)),
                        if (r.topDj != null) AppleRow(title: 'Top DJ', trailing: Text(r.topDj!, style: AT.subhead)),
                        for (final highlight in r.highlights) AppleRow(title: highlight),
                      ] else const Text('Personal session metrics are not available in this server response.', style: AT.subhead),
                      const SizedBox(height: 12),
                      PillButton(label: 'Share Room Wrapped', icon: CupertinoIcons.share, expand: true, loading: _sharing, onTap: _share),
                    ]),
        ),
      ]),
    );
  }
}
