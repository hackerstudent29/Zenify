import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/auto_crossfade.dart';
import 'package:mobile/services/crossfade_controller.dart';

Track _track({
  required String id,
  required String title,
  required String artist,
  String album = 'Album',
  String language = '',
  int durationSeconds = 210,
}) {
  return Track(
    id: id,
    title: title,
    artist: artist,
    album: album,
    coverUrl: '',
    durationSeconds: durationSeconds,
    language: language,
  );
}

void main() {
  group('AutoCrossfade.resolve', () {
    test('selects varied, song-matched styles across different pairs', () {
      final lofiA = _track(
        id: 'lf1',
        title: 'Midnight Rain (Lo-Fi)',
        artist: 'Chill Artist',
        album: 'Single A',
      );
      final lofiB = _track(
        id: 'lf2',
        title: 'Slowed Reverb Dreams',
        artist: 'Dreamer',
        album: 'Single B',
      );
      final hiphopA = _track(
        id: 'hh1',
        title: 'Street Rap Freestyle',
        artist: 'MC One',
        album: 'Tape 1',
      );
      final hiphopB = _track(
        id: 'hh2',
        title: 'Drill Anthem',
        artist: 'MC Two',
        album: 'Tape 2',
      );
      final partyA = _track(
        id: 'pt1',
        title: 'Arabic Kuthu Dance',
        artist: 'Anirudh Ravichander',
        album: 'Beast',
      );
      final partyB = _track(
        id: 'pt2',
        title: 'EDM Club Remix',
        artist: 'DJ K',
        album: 'Club Hits',
      );

      final p1 = AutoCrossfade.resolve(
        from: lofiA,
        to: lofiB,
        setting: 'auto',
        seconds: 5,
        allowFx: true,
      );
      final p2 = AutoCrossfade.resolve(
        from: hiphopA,
        to: hiphopB,
        setting: 'auto',
        seconds: 5,
        allowFx: true,
      );
      final p3 = AutoCrossfade.resolve(
        from: partyA,
        to: partyB,
        setting: 'auto',
        seconds: 3,
        allowFx: true,
      );

      expect(
        {
          CrossfadeStyle.lofiDive,
          CrossfadeStyle.tapeStop,
          CrossfadeStyle.reverbWash,
        },
        contains(p1.style),
      );
      expect(
        {
          CrossfadeStyle.stutterGate,
          CrossfadeStyle.bassSwap,
          CrossfadeStyle.djBlend,
          CrossfadeStyle.turntable,
          CrossfadeStyle.tapeStop,
          CrossfadeStyle.slamCut,
        },
        contains(p2.style),
      );
      expect(p3.style.group, isNot(XfGroup.classic));
      expect({p1.style, p2.style, p3.style}.length, greaterThanOrEqualTo(2));
    });

    test('respects disabledStyles in Auto mode', () {
      final a = _track(
        id: 'r1',
        title: 'Romantic Love Melody',
        artist: 'Artist A',
        album: 'Alb 1',
      );
      final b = _track(
        id: 'r2',
        title: 'Kaadhal Acoustic Ballad',
        artist: 'Artist B',
        album: 'Alb 2',
      );

      const disabled = {'rnbGlide', 'radioTune', 'reverbWash'};
      final pick = AutoCrossfade.resolve(
        from: a,
        to: b,
        setting: 'auto',
        seconds: 5,
        allowFx: true,
        disabledStyles: disabled,
      );

      expect(disabled.contains(pick.style.id), isFalse);
    });
  });
}
