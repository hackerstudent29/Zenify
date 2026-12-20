import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/search/search_category_card.dart';
import 'package:mobile/views/search/search_category_catalog.dart';
import 'package:mobile/views/search/search_collection.dart';

void main() {
  test('every search tile resolves to artwork and a distinct destination', () {
    expect(searchCategories, hasLength(43));
    expect(searchCategories.map((item) => item.slug).toSet(), hasLength(43));
    expect(searchCategories.take(4).map((e) => e.title), [
      'Shaadi Mubarak',
      'Tamil',
      'Bollywood',
      'Punjabi',
    ]);
    expect(searchCategories.singleWhere((c) => c.replay).title, 'Replay 2026');
    expect(searchCategories.last.title, 'Halloween');
    final destinations = <String>{};
    for (final spec in searchCategories) {
      expect(File(spec.artwork).lengthSync(), greaterThan(1000));
      if (spec.replay) continue;
      final page = SearchCollection.parse(
        File('assets/search/${spec.slug}.json').readAsStringSync(),
      );
      expect(page.songs.length, greaterThanOrEqualTo(12));
      expect(destinations.add(page.collections.first.id), isTrue);
      for (final song in page.songs) {
        final track = song.toTrack();
        expect(track.title, isNotEmpty);
        expect(track.artist, isNotEmpty);
        expect(track.coverUrl, startsWith('https://'));
      }
      for (final collection in page.collections) {
        expect(Uri.parse(collection.appleUrl).host, 'music.apple.com');
        expect(collection.artworkUrl, startsWith('https://'));
      }
    }
  });

  testWidgets('captions, hits and semantics survive both motion settings', (
    tester,
  ) async {
    for (final spec in [searchCategories[1], searchCategories.last]) {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 158,
              height: 89,
              child: DiscoveryCategoryCard(
                spec: spec,
                onTap: () => taps++,
                reduceMotion: spec.captured,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(spec.title),
        spec.captured ? findsNothing : findsOneWidget,
      );
      expect(find.bySemanticsLabel(spec.title), findsOneWidget);
      await tester.tap(find.byType(DiscoveryCategoryCard));
      await tester.pumpAndSettle();
      expect(taps, 1);
    }
  });
}
