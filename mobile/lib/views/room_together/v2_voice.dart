import 'widgets/room_chrome.dart';
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import '../../design_system/apple/apple_kit.dart';
import '../../design_system/apple/apple_tokens.dart';
import '../../services/together_service.dart';
import '../../services/player_state.dart';

class TogetherVoice extends ChangeNotifier {
  lk.Room? room;
  bool busy = false, mic = false, canSpeak = false, speaker = true, closed = false;
  bool duckingEnabled = false;
  double duckingStrength = 0.0;
  String code = '', error = '', _selfUserId = '';
  int generation = 0;
  final gains = <String, double>{};
  final muted = <String>{};
  final applied = <String, double>{};
  double gain = 1.0;

  PlayerState? _player;
  double? _preDuckMusicVol;
  bool _isDucked = false;
  Timer? _duckRestoreTimer;

  bool get connected => room?.connectionState == lk.ConnectionState.connected;
  List<String> get speakers =>
      room?.activeSpeakers.map((p) => p.identity).toList() ?? [];
  List<lk.RemoteParticipant> get peers =>
      room?.remoteParticipants.values.toList() ?? [];

  void attachPlayer(PlayerState? player, {String? selfUserId}) {
    if (player != null) _player = player;
    if (selfUserId != null && selfUserId.isNotEmpty) _selfUserId = selfUserId;
  }

  void changed() {
    if (!closed) {
      unawaited(apply());
      _updateDucking();
      notifyListeners();
    }
  }

  void _updateDucking() {
    final p = _player;
    if (p == null) return;
    if (!duckingEnabled || !connected) {
      _restoreDuck();
      return;
    }
    final audibleSpeaker = speakers.any((id) {
      if (id == _selfUserId) return false;
      if (muted.contains(id)) return false;
      final g = (gains[id] ?? 1.0) * gain;
      return g > 0.01;
    });
    if (audibleSpeaker) {
      _duckRestoreTimer?.cancel();
      _duckRestoreTimer = null;
      if (!_isDucked) {
        _preDuckMusicVol = p.volumeNotifier.value;
        _isDucked = true;
        final target = (_preDuckMusicVol! * (1.0 - duckingStrength)).clamp(0.05, 1.0);
        p.setVolume(target);
      }
    } else if (_isDucked && _duckRestoreTimer == null) {
      _duckRestoreTimer = Timer(const Duration(milliseconds: 900), _restoreDuck);
    }
  }

  void _restoreDuck() {
    _duckRestoreTimer?.cancel();
    _duckRestoreTimer = null;
    if (_isDucked && _player != null && _preDuckMusicVol != null) {
      _player!.setVolume(_preDuckMusicVol!);
    }
    _isDucked = false;
    _preDuckMusicVol = null;
  }

  Future<void> _ensureMediaAudioMode() async {
    try {
      await rtc.Helper.setAndroidAudioConfiguration(
        rtc.AndroidAudioConfiguration(
          manageAudioFocus: false,
          androidAudioMode: rtc.AndroidAudioMode.normal,
          androidAudioStreamType: rtc.AndroidAudioStreamType.music,
          androidAudioAttributesUsageType:
              rtc.AndroidAudioAttributesUsageType.media,
          androidAudioAttributesContentType:
              rtc.AndroidAudioAttributesContentType.music,
        ),
      );
    } catch (_) {}
  }

  Future<void> connect(
    TogetherService t, {
    PlayerState? player,
    String? selfUserId,
    bool enableMic = false,
  }) async {
    attachPlayer(player, selfUserId: selfUserId ?? t.myUserId);
    if (busy || closed || !t.inRoom) return;
    if (connected && code == t.roomCode) {
      if (enableMic && !mic) await toggleMic();
      return;
    }
    if (room != null) await disconnect();
    if (closed || !t.inRoom) return;
    final g = ++generation;
    code = t.roomCode;
    busy = true;
    error = '';
    changed();
    try {
      final data = await t.apiCall('POST', '/v2/rooms/$code/voice-token');
      if (g != generation || closed || t.roomCode != code) return;
      if (data == null) throw StateError('Voice unavailable');
      canSpeak = data['canSpeak'] == true;
      await _ensureMediaAudioMode();
      final r = lk.Room(
        roomOptions: const lk.RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          defaultAudioPublishOptions: lk.AudioPublishOptions(dtx: true),
        ),
      );
      room = r;
      r.addListener(changed);
      await r.connect(data['url'] as String, data['token'] as String);
      if (g != generation || closed || t.roomCode != code) {
        await r.disconnect();
        await r.dispose();
        return;
      }
      // Re-enforce media audio mode after WebRTC connects so Android never
      // stays stuck in muffled phone-call / radio-style MODE_IN_COMMUNICATION.
      await _ensureMediaAudioMode();
      if (enableMic && canSpeak) {
        await r.localParticipant?.setMicrophoneEnabled(true);
        mic = true;
        await _ensureMediaAudioMode();
      } else {
        mic = false;
      }
    } catch (_) {
      if (g == generation && !closed) {
        await disconnect();
        error = 'Voice connection unavailable';
        changed();
      }
    } finally {
      if (g == generation && !closed) {
        busy = false;
        changed();
      }
    }
  }

  Future<void> toggleMic() async {
    if (!connected || !canSpeak || busy) return;
    busy = true;
    notifyListeners();
    try {
      final next = !mic;
      await room!.localParticipant?.setMicrophoneEnabled(next);
      mic = next;
      await _ensureMediaAudioMode();
      error = '';
    } catch (_) {
      error = 'Microphone permission unavailable';
    }
    busy = false;
    changed();
  }

  Future<void> toggleSpeaker() async {
    try {
      final next = !speaker;
      await rtc.Helper.setSpeakerphoneOn(next);
      speaker = next;
    } catch (_) {
      error = 'Output switching unavailable';
    }
    changed();
  }

  Future<void> apply() async {
    for (final p in peers) {
      for (final pub in p.trackPublications.values) {
        final track = pub.track;
        if (track is lk.RemoteAudioTrack) {
          final v = muted.contains(p.identity)
              ? 0.0
              : ((gains[p.identity] ?? 1.0) * gain).clamp(0.0, 1.0);
          if (applied[pub.sid] == v) continue;
          applied[pub.sid] = v;
          try {
            await rtc.Helper.setVolume(v, track.mediaStreamTrack);
          } catch (_) {
            applied.remove(pub.sid);
          }
        }
      }
    }
  }

  void setGain(String id, double v) {
    gains[id] = v;
    changed();
  }

  void mute(String id) {
    if (!muted.remove(id)) muted.add(id);
    changed();
  }

  void setDuckingEnabled(bool val) {
    duckingEnabled = val;
    changed();
  }

  void setDuckingStrength(double val) {
    duckingStrength = val.clamp(0.0, 0.8);
    if (_isDucked && _player != null && _preDuckMusicVol != null) {
      _player!.setVolume(
        (_preDuckMusicVol! * (1.0 - duckingStrength)).clamp(0.05, 1.0),
      );
    }
    notifyListeners();
  }

  Future<void> disconnect() async {
    ++generation;
    _restoreDuck();
    final old = room;
    room = null;
    code = '';
    busy = false;
    mic = false;
    canSpeak = false;
    applied.clear();
    gains.clear();
    muted.clear();
    if (!closed) notifyListeners();
    if (old != null) {
      old.removeListener(changed);
      try {
        await old.localParticipant?.setMicrophoneEnabled(false);
      } catch (_) {}
      try {
        await old.disconnect();
      } finally {
        await old.dispose();
      }
    }
  }

  @override
  void dispose() {
    closed = true;
    unawaited(disconnect());
    super.dispose();
  }
}

Widget _profile(TogetherMember m) {
  final url = m.avatar;
  final avatar = url != null && url.startsWith('https://')
      ? ClipOval(
          child: Image.network(
            url,
            width: 26,
            height: 26,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Avatar(name: m.username, size: 26),
          ),
        )
      : Avatar(name: m.username, size: 26);
  return Container(
    width: 28,
    height: 28,
    padding: const EdgeInsets.all(1),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: AT.green, width: 1.5),
    ),
    child: avatar,
  );
}

class TogetherVoiceRow extends StatelessWidget {
  const TogetherVoiceRow({
    super.key,
    required this.voice,
    required this.service,
    required this.player,
  });
  final TogetherVoice voice;
  final TogetherService service;
  final PlayerState player;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (ctx, _) {
      final activeIds = voice.speakers;
      final speakers = service.members
          .where((m) => activeIds.contains(m.userId))
          .toList();
      final statusText = speakers.isNotEmpty
          ? (speakers.length == 1
              ? '${speakers.first.username} is speaking'
              : '${speakers.map((m) => m.username).take(2).join(', ')} speaking')
          : voice.connected
              ? 'Nobody speaking'
              : voice.busy
                  ? 'Connecting voice…'
                  : 'Join voice chat';
      return SizedBox(
        height: 42,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Row(
            children: [
              if (speakers.isNotEmpty)
                _profile(speakers.first)
              else
                Icon(
                  voice.connected ? CupertinoIcons.mic : CupertinoIcons.mic_slash,
                  size: 17,
                  color: voice.connected ? AT.label2 : AT.label3,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusText,
                  style: AT.footnote.copyWith(
                    color: speakers.isNotEmpty ? AT.green : AT.label2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              RoomRoundButton(
                size: 32,
                icon: voice.mic
                    ? CupertinoIcons.mic_fill
                    : CupertinoIcons.mic_slash,
                onTap: voice.busy
                    ? null
                    : voice.connected
                        ? (voice.canSpeak ? voice.toggleMic : null)
                        : () => voice.connect(
                              service,
                              player: player,
                              selfUserId: service.myUserId,
                            ),
              ),
              const SizedBox(width: 6),
              RoomRoundButton(
                size: 32,
                icon: CupertinoIcons.slider_horizontal_3,
                onTap: () => showVoiceMixer(context, voice, service, player),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _slider(
  String label,
  double v,
  ValueChanged<double> change, {
  double max = 1.0,
}) =>
    Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: AT.body)),
              Text('${(v * 100).round()}%', style: AT.footnote),
            ],
          ),
          CupertinoSlider(
            value: v.clamp(0.0, max),
            max: max,
            onChanged: change,
            activeColor: AT.accent,
          ),
        ],
      ),
    );

Future<void> showVoiceMixer(
  BuildContext context,
  TogetherVoice voice,
  TogetherService service,
  PlayerState player,
) =>
    RoomSheet.show<void>(
      context,
      initial: .72,
      builder: (ctx, sc) => ListenableBuilder(
        listenable: voice,
        builder: (ctx, _) => ListView(
          controller: sc,
          children: [
            RoomSheetHeader(
              title: 'Personal Audio Mixer',
              subtitle: 'Only changes what you hear',
              onClose: () => Navigator.pop(ctx),
            ),
            if (!voice.connected)
              Padding(
                padding: const EdgeInsets.all(20),
                child: RoomPillButton(
                  label: 'Join voice',
                  loading: voice.busy,
                  expand: true,
                  onTap: voice.busy
                      ? null
                      : () => voice.connect(
                            service,
                            player: player,
                            selfUserId: service.myUserId,
                          ),
                ),
              ),
            if (voice.error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  voice.error,
                  style: AT.footnote.copyWith(color: AT.accent),
                ),
              ),
            GroupedSection(
              title: 'Your audio',
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: player.volumeNotifier,
                  builder: (_, v, _) => _slider('Music', v, player.setVolume),
                ),
                _slider('Voice chat', voice.gain, (v) {
                  voice.gain = v;
                  voice.changed();
                }),
                AppleSwitchRow(
                  title: 'Smart voice ducking',
                  subtitle: 'Lower music smoothly when someone speaks',
                  value: voice.duckingEnabled,
                  onChanged: voice.setDuckingEnabled,
                ),
                if (voice.duckingEnabled)
                  _slider(
                    'Ducking strength',
                    voice.duckingStrength,
                    voice.setDuckingStrength,
                    max: 0.8,
                  ),
                if (voice.connected)
                  AppleSwitchRow(
                    title: 'Microphone',
                    value: voice.mic,
                    onChanged: voice.canSpeak ? (_) => voice.toggleMic() : null,
                  ),
                if (voice.connected)
                  AppleSwitchRow(
                    title: 'Speaker output',
                    value: voice.speaker,
                    onChanged: (_) => voice.toggleSpeaker(),
                  ),
              ],
            ),
            if (voice.connected)
              GroupedSection(
                title: 'Individual voices',
                children: [
                  if (voice.peers.isEmpty)
                    const AppleRow(title: 'No other voice participants'),
                  for (final p in voice.peers) ...[
                    _slider(
                      p.name.isEmpty ? p.identity : p.name,
                      voice.gains[p.identity] ?? 1.0,
                      (v) => voice.setGain(p.identity, v),
                    ),
                    AppleSwitchRow(
                      title: 'Mute for me',
                      value: voice.muted.contains(p.identity),
                      onChanged: (_) => voice.mute(p.identity),
                    ),
                  ],
                ],
              ),
            if (voice.connected)
              GroupedSection(
                children: [
                  AppleRow(
                    title: 'Reset voice mix',
                    onTap: () {
                      voice.gains.clear();
                      voice.muted.clear();
                      voice.gain = 1.0;
                      voice.duckingEnabled = false;
                      voice.duckingStrength = 0.0;
                      voice.changed();
                    },
                  ),
                  AppleRow(
                    title: 'Disconnect voice',
                    destructive: true,
                    onTap: voice.disconnect,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
