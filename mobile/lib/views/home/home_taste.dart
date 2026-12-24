import '../../models/track.dart';
import '../../services/smart_queue_engine.dart';
import '../../utils/media_normalizer.dart';

/// The candidate pool may contain discovery results. Only explicit listener
/// signals can admit them to a personal shelf. Editorial shelves stay separate.
class HomeTaste {
  HomeTaste({
    required List<Track> recent,
    required List<Track> liked,
    required Iterable<Track> candidates,
    required Iterable<Track> releases,
    required Iterable<String> preferredArtists,
    required Iterable<({String name, int plays})> topArtists,
    required Iterable<String> languages,
    required Iterable<String> genres,
    required Iterable<Map<String, dynamic>> sessions,
    required this.suppressed,
  }) {
    for (final group in sessions) {
      for (final e in (group['events'] as List? ?? [group]).whereType<Map>()) {
        final duration = (e['trackDurationMs'] as num?) ?? 0;
        final played = (e['listenedMs'] as num?) ?? 0;
        if (e['isSkip'] != true && !(duration > 0 && played >= duration * .75))
          continue;
        final k = signature(
          '${e['trackTitle'] ?? ''}',
          '${e['artistName'] ?? ''}',
        );
        if (e['isSkip'] == true) {
          final id = _cleanId('${e['trackId'] ?? ''}');
          if (k.isNotEmpty) _skips.add(k);
          if (id.isNotEmpty) _skipIds.add(id);
        } else if (duration > 0 && played >= duration * .75) {
          _completed[k] = (_completed[k] ?? 0) + 1;
        }
      }
    }
    _languages.addAll(languages.map(_key).where((e) => e.isNotEmpty));
    _genres.addAll(genres.map(_key).where((e) => e.isNotEmpty));
    final weights = <String, int>{};
    final names = <String, String>{};
    void vote(String raw, int weight) {
      for (final name in MediaNormalizer.splitArtistNames(raw)) {
        final key = _key(name);
        if (key.isEmpty || key == 'unknown artist' || key == 'various artists')
          continue;
        names.putIfAbsent(key, () => name.trim());
        weights[key] = (weights[key] ?? 0) + weight;
      }
    }

    for (final artist in preferredArtists) {
      vote(artist, 12);
    }
    for (final a in topArtists) {
      if (a.plays > 0) vote(a.name, a.plays.clamp(1, 40));
    }
    favourites = clean(liked);
    history = clean(recent);
    final likedSet = favourites.toSet();
    final moods = <String, int>{};
    for (final track in [...history, ...favourites]) {
      final score = 1 + (_completed[_sig(track)] ?? 0).clamp(0, 6);
      for (final artist in namesOf(track)) {
        vote(artist, score + (likedSet.contains(track) ? 2 : 0));
      }
      final m = _mood(track);
      if (m != null) moods[m] = (moods[m] ?? 0) + score;
    }
    final ranked = weights.keys.toList()
      ..sort((a, b) {
        final c = weights[b]!.compareTo(weights[a]!);
        return c == 0 ? a.compareTo(b) : c;
      });
    artists = ranked.take(15).map((k) => names[k]!).toList();
    _artists.addAll(ranked);
    for (final g in _genres) {
      final id = switch (g) {
        'chill' || 'lofi' || 'acoustic' => 'Relax',
        'workout' || 'dance' || 'electronic' => 'Energy',
        'classical' || 'focus' => 'Focus',
        'love' || 'romance' => 'Love',
        'heartbreak' => 'Heartbreak',
        'melancholy' => 'Feeling Blue',
        'party' => 'Feel Good',
        _ => null,
      };
      if (id != null) moods[id] = (moods[id] ?? 0) + 2;
    }
    if (moods.isNotEmpty)
      mood = moods.keys.reduce((a, b) => moods[a]! >= moods[b]! ? a : b);
    final recentKeys = {
      for (final t in [...history, ...favourites]) _sig(t),
    };
    final cache = <String, int>{};
    int score(Track t) => cache.putIfAbsent(t.id, () {
      final affinity = namesOf(
        t,
      ).fold<int>(0, (n, a) => n + (weights[_key(a)] ?? 0));
      return affinity * 4 +
          (_completed[_sig(t)] ?? 0) * 3 +
          (_languages.contains(_key(t.language)) ? 2 : 0);
    });
    List<Track> rank(Iterable<Track> tracks) {
      final rows =
          clean(tracks)
              .where((t) => matches(t) || recentKeys.contains(_sig(t)))
              .indexed
              .toList()
            ..sort((a, b) {
              final c = score(b.$2).compareTo(score(a.$2));
              return c == 0 ? a.$1.compareTo(b.$1) : c;
            });
      return rows.map((e) => e.$2).toList();
    }

    fresh = rank(releases);
    final recommended = rank(candidates);
    discovery = clean([
      ...fresh,
      ...recommended,
    ]).where((t) => !recentKeys.contains(_sig(t))).toList();
    mix = clean([...history, ...favourites, ...discovery]);
    // The mix begins with history in the same order. Parse artist credits
    // once for this snapshot, shared by station and Fans Like shelves.
    _credits = [
      for (final t in mix) namesOf(t).map(_key).toList(growable: false),
    ];
    _signatures = null;
  }

  final bool Function(Track) suppressed;
  final _languages = <String>{}, _genres = <String>{}, _artists = <String>{};
  final _skips = <String>{}, _skipIds = <String>{};
  final _completed = <String, int>{};
  late final List<Track> favourites, history, fresh, discovery, mix;
  late final List<String> artists;
  String? mood;
  bool get tamil => _languages.contains('tamil');
  String get language => _languages.firstOrNull ?? '';
  static String _key(String s) => s.trim().toLowerCase();
  static final _prefix = RegExp(r'^yt[-:]');
  static String _cleanId(String id) => id.replaceFirst(_prefix, '').trim();
  // Preserve non-Latin titles and names when the shared ASCII signature drops them.
  static String signature(String title, String artist) {
    final normalized = SmartQueueEngine.normalizeSignature(title, artist);
    final parts = normalized.split('|');
    if (parts.length == 2 &&
        parts.every((p) => p.isNotEmpty) &&
        !RegExp(r'[^\x00-\x7F]').hasMatch(title + artist))
      return normalized;
    return '${_key(MediaNormalizer.cleanCompactTitle(title))}|${_key(artist)}';
  }

  Map<Track, String>? _signatures = Map<Track, String>.identity();
  late final List<List<String>> _credits;
  final _names = Map<Track, List<String>>.identity();
  List<String> namesOf(Track track) =>
      _names.putIfAbsent(track, () => track.artistNames);
  bool features(Track track, String name) {
    final key = _key(name);
    return namesOf(track).any((n) => _key(n) == key);
  }

  String _sig(Track t) =>
      _signatures?.putIfAbsent(t, () => signature(t.title, t.artist)) ??
      signature(t.title, t.artist);

  bool matches(Track t) =>
      t.artistNames.any((n) => _artists.contains(_key(n))) ||
      _languages.contains(_key(t.language)) ||
      (_genres.isNotEmpty && _genres.contains(SmartQueueEngine.detectGenre(t)));
  bool allowed(Track t) =>
      t.id.isNotEmpty &&
      !t.isVideo &&
      !Track.detectIsVideo(t.title, t.album) &&
      !suppressed(t) &&
      !_skipIds.contains(_cleanId(t.id)) &&
      !_skips.contains(_sig(t));
  List<Track> clean(Iterable<Track> tracks) {
    final ids = <String>{}, sigs = <String>{};
    return tracks
        .where(
          (t) => allowed(t) && ids.add(_cleanId(t.id)) && sigs.add(_sig(t)),
        )
        .toList();
  }

  static String? _mood(Track t) => switch (SmartQueueEngine.detectVibe(t)) {
    SmartVibe.romantic => 'Love',
    SmartVibe.chill => 'Relax',
    SmartVibe.energetic => 'Energy',
    SmartVibe.party => 'Feel Good',
    SmartVibe.sad => 'Feeling Blue',
    _ => null,
  };
  // Classify once per taste snapshot rather than rescanning the whole
  // catalogue separately for each visible mood chip.
  late final Map<String, List<Track>> _moods = _groupMoods();
  Map<String, List<Track>> _groupMoods() {
    final grouped = <String, List<Track>>{};
    for (final track in mix) {
      final label = _mood(track);
      if (label != null) (grouped[label] ??= []).add(track);
    }
    return grouped;
  }

  List<Track> forMood(String name) => [...?_moods[name]];

  /// Rank collaborators and neighbours in actual listening order before
  /// filling remaining slots with other familiar artists.
  List<String> neighbours(String lead) {
    final weights = <String, int>{};
    void add(int index, int n) {
      for (final k in _credits[index]) {
        weights[k] = (weights[k] ?? 0) + n;
      }
    }

    final anchor = _key(lead);
    for (var i = 0; i < _credits.length; i++) {
      if (!_credits[i].contains(anchor)) continue;
      add(i, 4);
      if (i < history.length) {
        if (i > 0) add(i - 1, 1);
        if (i + 1 < history.length) add(i + 1, 1);
      }
    }
    final others = artists.where((a) => _key(a) != anchor).toList()
      ..sort((a, b) {
        final d = (weights[_key(b)] ?? 0).compareTo(weights[_key(a)] ?? 0);
        return d != 0 ? d : artists.indexOf(a).compareTo(artists.indexOf(b));
      });
    return [lead, ...others.take(2)];
  }

  List<Track> forArtists(List<String> names) {
    if (names.isEmpty) return [];
    final keys = names.map(_key).toSet();
    final first = _key(names.first);
    final lead = <Track>[], related = <Track>[];
    for (var i = 0; i < mix.length; i++) {
      final names = _credits[i];
      if (names.contains(first)) {
        lead.add(mix[i]);
      } else if (names.any(keys.contains)) {
        related.add(mix[i]);
      }
    }
    return lead..addAll(related);
  }
}
