import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/zen_cached_artwork.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/artist_service.dart';
import 'package:mobile/views/details/artist_screen.dart';

ArtistReleaseItem _release(String name, String id, {String type = 'Album'}) =>
    ArtistReleaseItem(
      title: name,
      browseId: id,
      type: type,
      year: '2023',
      coverUrl: '',
    );

Track _song(String name, String album, {String? albumId}) => Track(
  id: name,
  title: name,
  artist: 'Artist',
  album: album,
  albumBrowseId: albumId,
  coverUrl: '',
  source: 'local',
);

Widget _page(
  List<ArtistReleaseItem> albums, {
  List<Track> songs = const [],
  double scale = 1,
  ValueChanged<ArtistReleaseItem>? onOpen,
}) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: SingleChildScrollView(
          child: ArtistTopAlbums(
            albums: albums,
            songs: songs,
            onOpen: onOpen ?? (_) {},
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('ranks three unique albums and opens the correct release', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final albums = [
      _release('Fourth', 'd'),
      _release('Third', 'c'),
      _release('First', 'a'),
      _release('First', 'alt'),
      _release('Second', 'b'),
      _release('One song', 's', type: 'Single'),
    ];
    final opened = <ArtistReleaseItem>[];
    await tester.pumpWidget(
      _page(
        albums,
        songs: [
          _song('One song', 'One song', albumId: 's'),
          _song('Opening', 'Unknown', albumId: 'a'),
          _song('Other', 'First'),
          _song('Middle', 'second'),
          _song('Closing', 'Third'),
        ],
        onOpen: opened.add,
      ),
    );
    expect(find.text('Top Albums'), findsOneWidget);
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Fourth'), findsNothing);
    expect(find.text('One song'), findsNothing);
    expect(find.text('2023 · Includes “Opening”'), findsOneWidget);
    expect(find.byType(ZenCachedArtwork), findsNWidgets(3));
    final art = find.byType(ZenCachedArtwork);
    expect(tester.getSize(art.first), const Size.square(86));
    expect(tester.getTopLeft(art.first).dx, 17);
    expect(tester.getTopLeft(find.text('First')).dx, 114);
    expect(
      tester.getTopLeft(art.at(1)).dy - tester.getTopLeft(art.first).dy,
      100,
    );
    for (final title in ['First', 'Second', 'Third']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    expect(opened, [albums[2], albums[4], albums[1]]);
    expect(albums.first.title, 'Fourth');
  });

  testWidgets('empty and singles-only catalogues have no extra header', (
    tester,
  ) async {
    await tester.pumpWidget(_page([]));
    expect(find.text('Top Albums'), findsNothing);
    await tester.pumpWidget(
      _page([_release('One', 'x', type: 'EP'), _release('Two - Single', 'y')]),
    );
    expect(find.text('Top Albums'), findsNothing);
  });

  testWidgets('catalogue fallback fits large text and narrow screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _page([
        _release(
          'A title that takes more than one line on a narrow phone',
          'x',
        ),
        _release('Another record', 'y'),
      ], scale: 2),
    );
    expect(find.text('2023'), findsNWidgets(2));
    expect(find.byType(ZenCachedArtwork), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
