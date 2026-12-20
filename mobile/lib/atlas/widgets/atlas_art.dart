import 'package:flutter/cupertino.dart';

import '../data/atlas_repository.dart';
import '../models/atlas_models.dart';
import '../services/passport_store.dart';

enum ArtKind { square, wide, stamps }

String countryKey(AtlasCountry country) => switch (country.name) {
  'N. Cyprus' => 'northern_cyprus',
  'Somaliland' => 'somaliland',
  _ => country.id,
};

String stampId(AtlasCountry country) =>
    'country_${countryKey(country).toUpperCase()}';

/// Existing v1 stamps are ISO based. The two extra regions have separate keys.
List<Object> atlasStamps(AtlasData data) {
  final items = <Object>[];
  for (final id in PassportStore.instance.ids) {
    if (id.startsWith('journey_')) continue;
    if (id.startsWith('country_')) {
      for (final country in data.countries) {
        if (stampId(country) == id) {
          items.add(country);
          break;
        }
      }
    } else {
      final city = data.cityById(id);
      if (city != null) items.add(city);
    }
  }
  return items;
}

/// Fixed decode buckets keep a second copy out of memory for nearby tile sizes.
class AtlasArt extends StatelessWidget {
  const AtlasArt(
    this.place, {
    super.key,
    this.kind = ArtKind.square,
    this.radius = 10,
  });
  final Object place;
  final ArtKind kind;
  final double radius;

  static String path(Object place, ArtKind kind) {
    final id = place is AtlasCity
        ? 'cities_${kind.name}_${place.id}'
        : 'countries_${kind.name}_${countryKey(place as AtlasCountry)}';
    return 'assets/atlas/sa_$id.webp';
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final px = box.maxWidth * MediaQuery.devicePixelRatioOf(context);
      final width = switch (kind) {
        ArtKind.stamps => px <= 192 ? 256 : 384,
        ArtKind.square => px <= 180 ? 288 : 480,
        ArtKind.wide => px <= 720 ? 960 : 1280,
      };
      final stamp = kind == ArtKind.stamps;
      final image = Image.asset(
        path(place, kind),
        cacheWidth: width,
        width: box.maxWidth,
        height: box.maxHeight,
        excludeFromSemantics: true,
        filterQuality: FilterQuality.medium,
        fit: stamp ? BoxFit.contain : BoxFit.cover,
        errorBuilder: (_, _, _) => const Center(
          child: Icon(CupertinoIcons.globe, color: CupertinoColors.systemGrey),
        ),
      );
      return stamp
          ? image
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: image,
            );
    },
  );
}

class AtlasBanner extends StatelessWidget {
  const AtlasBanner(this.place, {super.key});
  final Object place;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: AtlasArt(place, kind: ArtKind.wide, radius: 16),
      ),
    ),
  );
}
