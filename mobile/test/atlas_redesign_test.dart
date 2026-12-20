import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/atlas/atlas.dart';
import 'package:mobile/atlas/globe/globe_view.dart';
import 'package:mobile/atlas/widgets/atlas_art.dart';
import 'package:mobile/models/track.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AtlasRepository.instance.load();
    await PassportStore.instance.load();
  });
  test('All 759 location assets are packaged with distinct paths', () async {
    final d = await AtlasRepository.instance.load();
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final files = manifest.listAssets().toSet();
    final paths = {
      for (final place in <Object>[...d.countries, ...d.cities])
        for (final kind in ArtKind.values) AtlasArt.path(place, kind),
    };
    expect(paths.length, 759);
    expect(files.containsAll(paths), isTrue);
  });
  for (final size in const [Size(402, 874), Size(320, 640), Size(850, 390)]) {
    testWidgets('Atlas and discovery sheet $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        MaterialApp(theme: ThemeData.dark(), home: const AtlasScreen()),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 650));
      expect(find.text('Sound Atlas'), findsOneWidget);
      expect(find.text('Explore'), findsOneWidget);
      final c = t.widget<GlobeView>(find.byType(GlobeView)).controller;
      expect(c.selectedCity?.id, 'chennai');
      expect(t.takeException(), isNull);
      await t.tap(find.bySemanticsLabel('Toggle discovery sheet'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(c.paused, isTrue);
      expect(find.text('Trending Countries'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.bySemanticsLabel('Toggle discovery sheet'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(c.paused, isFalse);
      await t.drag(find.byType(GlobeView), const Offset(-60, 0));
      await t.pump();
      expect(c.selectedCity, isNull);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Globe, sheets, charts and route transitions', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(402, 874);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: const AtlasScreen()),
    );
    Future<void> settle() async {
      for (var j = 0; j < 25; j++) {
        await t.pump(const Duration(milliseconds: 32));
      }
    }

    await settle();
    final globe = t.widget<GlobeView>(find.byType(GlobeView)).controller;
    await t.tap(find.bySemanticsLabel('Zoom in'));
    await settle();
    expect(globe.zoom, greaterThan(1));
    await t.tap(find.bySemanticsLabel('Reset globe'));
    await settle();
    expect(globe.zoom, closeTo(1, .02));
    await t.tap(find.text('Tokyo'));
    await settle();
    expect(globe.selectedCity?.id, 'tokyo');
    await t.drag(
      find.bySemanticsLabel('Toggle discovery sheet'),
      const Offset(0, -350),
    );
    await settle();
    expect(globe.paused, isTrue);
    await t.tap(find.text('Japan').hitTestable().first);
    await settle();
    expect(globe.paused, isFalse);
    expect(globe.selectedCountry?.iso, 'JP');
    await t.tap(find.text('Explore'));
    await settle();
    expect(find.byType(CountryScreen), findsOneWidget);
    expect(globe.paused, isTrue);
    expect(
      atlasStamps(
        AtlasRepository.instance.data!,
      ).whereType<AtlasCountry>().any((c) => c.iso == 'JP'),
      isFalse,
    );
    await t.runAsync(() async {
      await PassportStore.instance.stampForTrack(
        Track(
          id: 'test-jp',
          title: 'Idol',
          artist: 'YOASOBI',
          album: '',
          coverUrl: '',
        ),
      );
    });
    await settle();
    expect(PassportStore.instance.isStamped('tokyo'), isTrue);
    final jpCities = AtlasRepository.instance.citiesInCountry('JP');
    expect(
      atlasStamps(
        AtlasRepository.instance.data!,
      ).whereType<AtlasCountry>().any((c) => c.iso == 'JP'),
      jpCities.length <= 1 ? isTrue : isFalse,
    );
    await t.runAsync(() async {
      for (final c in jpCities) {
        await PassportStore.instance.stampCity(c);
      }
    });
    await settle();
    Navigator.pop(t.element(find.byType(CountryScreen)));
    await settle();
    expect(globe.paused, isFalse);
    await t.tap(find.bySemanticsLabel('Sound Passport').first);
    await settle();
    expect(find.byType(PassportScreen), findsOneWidget);
    expect(
      atlasStamps(
        AtlasRepository.instance.data!,
      ).whereType<AtlasCountry>().any((c) => c.iso == 'JP'),
      isTrue,
    );
    await t.pumpWidget(const SizedBox.shrink());
  });
}
