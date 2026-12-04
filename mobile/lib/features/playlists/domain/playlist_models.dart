enum PlaylistKind { artist, topSongs, overall }

class PlaylistTrack {
  const PlaylistTrack({
    required this.trackId,
    required this.title,
    required this.artist,
    this.album = '',
    this.coverUrl,
    this.durationSec = 0,
    this.score = 0,
  });

  final String trackId;
  final String title;
  final String artist;
  final String album;
  final String? coverUrl;
  final int durationSec;
  final double score;

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'album': album,
        'coverUrl': coverUrl,
        'durationSec': durationSec,
      };

  factory PlaylistTrack.fromJson(Map<String, dynamic> j) => PlaylistTrack(
        trackId: j['trackId']?.toString() ?? '',
        title: j['title']?.toString() ?? '',
        artist: j['artist']?.toString() ?? '',
        album: j['album']?.toString() ?? '',
        coverUrl: j['coverUrl']?.toString(),
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
      );
}

/// A generated, not-yet-saved playlist the user can rename before creating.
class PlaylistDraft {
  const PlaylistDraft({
    required this.kind,
    required this.name,
    required this.description,
    required this.tracks,
    this.artistName,
  });

  final PlaylistKind kind;
  final String name;
  final String description;
  final List<PlaylistTrack> tracks;
  final String? artistName;

  int get totalSeconds => tracks.fold<int>(0, (a, t) => a + t.durationSec);

  PlaylistDraft copyWith({String? name, String? description, List<PlaylistTrack>? tracks}) => PlaylistDraft(
        kind: kind,
        name: name ?? this.name,
        description: description ?? this.description,
        tracks: tracks ?? this.tracks,
        artistName: artistName,
      );
}

/// Hints used only to name playlists.
class NamingHints {
  const NamingHints({
    required this.periodLabel,
    this.isYear = false,
    this.isMonth = false,
    this.isAllTime = false,
    this.monthName,
    this.nightShare = 0,
    this.morningShare = 0,
    this.topLanguage,
    this.topArtist,
    this.topArtistShare = 0,
    this.repeatHeavy = false,
  });

  final String periodLabel;
  final bool isYear;
  final bool isMonth;
  final bool isAllTime;
  final String? monthName;
  final double nightShare;
  final double morningShare;
  final String? topLanguage;
  final String? topArtist;
  final double topArtistShare;
  final bool repeatHeavy;
}
