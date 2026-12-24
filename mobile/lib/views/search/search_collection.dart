import 'dart:convert';

import 'package:flutter/services.dart';

import '../../services/apple_editorial_service.dart';

/// Read only the tapped category. The initial listing needs no network.
class SearchCollection {
  const SearchCollection(this.songs, this.collections);

  final List<AppleEditorialItem> songs;
  final List<AppleEditorialItem> collections;

  static Future<SearchCollection> load(String slug) =>
      rootBundle.loadStructuredData<SearchCollection>(
        'assets/search/$slug.json',
        (source) async => parse(source),
      );

  static SearchCollection parse(String source) {
    final data = jsonDecode(source) as Map<String, dynamic>;
    List<AppleEditorialItem> read(String key) {
      final seen = <String>{};
      return (data[key] as List)
          .whereType<Map<String, dynamic>>()
          .map(AppleEditorialItem.fromJson)
          .where((e) => e.id.isNotEmpty && e.title.isNotEmpty && seen.add(e.id))
          .toList(growable: false);
    }

    final songs = read('songs');
    final collections = read('collections');
    if (songs.isEmpty || collections.isEmpty) {
      throw const FormatException('Incomplete search collection');
    }
    return SearchCollection(songs, collections);
  }
}
