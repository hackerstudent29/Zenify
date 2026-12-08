/// Metadata enrichment entity for Zenify Replay.
///
/// Powers:
/// - F6: Composers, Singers & Film Soundtrack
/// - F8: Top Album
/// - F12: Music Geography (ISO 3166-1 alpha-2)
/// - F13: Era / Decade Breakdown
/// - Add-On: Languages Bar
class TrackMeta {
  const TrackMeta({
    required this.trackId,
    required this.language,
    required this.composers,
    required this.singers,
    this.movie,
    this.country = 'IN',
    this.year,
    this.genres = const [],
    this.albumId,
    this.durationMs,
    this.coverUrl,
    this.artistImageUrl,
    this.isVideo = false,
    required this.fetchedAt,
  });

  /// Stable track ID (YouTube videoId or internal ID).
  final String trackId;

  /// Primary language name or code, e.g. "Tamil", "Hindi", "Telugu", "English".
  final String language;

  /// Canonical list of individual composers/music directors.
  final List<String> composers;

  /// Canonical list of individual vocalists/singers.
  final List<String> singers;

  /// Movie / Film soundtrack title (e.g. "Leo", "Jailer", "Vikram").
  final String? movie;

  /// ISO 3166-1 alpha-2 country code of origin (e.g. "IN", "US", "GB", "KR").
  final String country;

  /// Release year (e.g. 2023, 1992).
  final int? year;

  /// List of musical genres or tags.
  final List<String> genres;

  /// Associated album ID.
  final String? albumId;

  /// Total duration in milliseconds.
  final int? durationMs;

  /// Original track/album cover artwork URL.
  final String? coverUrl;

  /// Original primary artist profile image URL.
  final String? artistImageUrl;

  /// Whether this track is a music video rather than a studio audio track.
  final bool isVideo;

  /// Timestamp when this metadata record was cached or fetched.
  final DateTime fetchedAt;

  TrackMeta copyWith({
    String? language,
    List<String>? composers,
    List<String>? singers,
    String? movie,
    String? country,
    int? year,
    List<String>? genres,
    String? albumId,
    int? durationMs,
    String? coverUrl,
    String? artistImageUrl,
    bool? isVideo,
    DateTime? fetchedAt,
  }) =>
      TrackMeta(
        trackId: trackId,
        language: language ?? this.language,
        composers: composers ?? this.composers,
        singers: singers ?? this.singers,
        movie: movie ?? this.movie,
        country: country ?? this.country,
        year: year ?? this.year,
        genres: genres ?? this.genres,
        albumId: albumId ?? this.albumId,
        durationMs: durationMs ?? this.durationMs,
        coverUrl: coverUrl ?? this.coverUrl,
        artistImageUrl: artistImageUrl ?? this.artistImageUrl,
        isVideo: isVideo ?? this.isVideo,
        fetchedAt: fetchedAt ?? this.fetchedAt,
      );

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'language': language,
        'composers': composers,
        'singers': singers,
        'movie': movie,
        'country': country,
        'year': year,
        'genres': genres,
        'albumId': albumId,
        'durationMs': durationMs,
        if (coverUrl != null && coverUrl!.isNotEmpty) 'coverUrl': coverUrl,
        if (artistImageUrl != null && artistImageUrl!.isNotEmpty)
          'artistImageUrl': artistImageUrl,
        if (isVideo) 'isVideo': true,
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  factory TrackMeta.fromJson(Map<String, dynamic> json) {
    return TrackMeta(
      trackId: json['trackId']?.toString() ?? '',
      language: json['language']?.toString() ?? 'Unknown',
      composers: _toStringList(json['composers']),
      singers: _toStringList(json['singers']),
      movie: json['movie']?.toString(),
      country: json['country']?.toString() ?? 'IN',
      year: (json['year'] as num?)?.toInt(),
      genres: _toStringList(json['genres']),
      albumId: json['albumId']?.toString(),
      durationMs: (json['durationMs'] as num?)?.toInt(),
      coverUrl: json['coverUrl']?.toString(),
      artistImageUrl: json['artistImageUrl']?.toString(),
      isVideo: json['isVideo'] == true,
      fetchedAt: DateTime.tryParse(json['fetchedAt']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
    );
  }

  static List<String> _toStringList(dynamic val) {
    if (val is List) {
      return val.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    }
    if (val is String && val.trim().isNotEmpty) {
      return val.split(',').map((e) => e.trim()).where((s) => s.isNotEmpty).toList();
    }
    return const [];
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackMeta &&
          runtimeType == other.runtimeType &&
          trackId == other.trackId &&
          language == other.language &&
          movie == other.movie &&
          country == other.country &&
          year == other.year;

  @override
  int get hashCode => Object.hash(trackId, language, movie, country, year);
}
