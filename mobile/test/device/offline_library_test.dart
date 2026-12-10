import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/device_media_service.dart';

Track localTrack(String id, String artist, {bool video = false, String album = 'Album'}) => Track(
  id: id, title: 'Official Music Video', artist: artist, album: album,
  coverUrl: '', streamUrl: 'content://media/external/audio/media/1',
  source: 'local', isVideo: video, durationSeconds: 120,
);

void main() {
  test('local audio uses scanner type, not title heuristics', () {
    final track = localTrack('device_audio_1', 'Anirudh Ravichander');
    expect(track.isLocal, isTrue);
    expect(track.isVideo, isFalse);
    expect(track.title, 'Official Music Video');
    expect(track.album, 'Album');
  });
  test('local collaborator tags are split and deduplicated', () {
    final track = localTrack('device_audio_2', 'Anirudh Ravichander & Lothika; Lothika');
    expect(DeviceMediaService.artistNames(track), ['Anirudh Ravichander', 'Lothika']);
    expect(DeviceMediaService.artistNames(localTrack('device_audio_3', 'Unknown Artist')), isEmpty);
  });
  test('local group counts distinguish songs and videos', () {
    final group = DeviceCollection('artist:a', 'Artist', [
      DeviceMediaItem(track: localTrack('device_audio_1', 'Artist'), uri: 'content://media/a/1', dateAddedSec: 0, sizeBytes: 0),
      DeviceMediaItem(track: localTrack('device_video_1', 'Artist', video: true), uri: 'content://media/v/1', dateAddedSec: 0, sizeBytes: 0),
    ]);
    expect(group.songCount, 1);
    expect(group.videoCount, 1);
    expect(group.tracks.every((t) => t.isLocal), isTrue);
    expect(DeviceMediaService.hasAlbum(group.tracks.last), isFalse);
  });
}
