import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show ColorFilter, Material, MaterialType;

import '../core/atlas_tokens.dart';
import '../widgets/atlas_art.dart';

import '../data/atlas_repository.dart';
import '../models/atlas_models.dart';
import '../services/passport_store.dart';
import '../widgets/atlas_components.dart';
import '../widgets/atlas_press.dart';

class PassportScreen extends StatelessWidget {
  const PassportScreen({
    super.key,
    required this.data,
    required this.onSelect,
    this.onCountry,
  });
  final AtlasData data;
  final ValueChanged<AtlasCity> onSelect;
  final ValueChanged<AtlasCountry>? onCountry;

  static const _grayscale = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: AtlasColors.bg,
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedBuilder(
          animation: PassportStore.instance,
          builder: (context, _) {
            final stamps = atlasStamps(data);
            final unlockedKeys = <String>{
              for (final s in stamps)
                s is AtlasCity
                    ? s.id
                    : 'country_${countryKey(s as AtlasCountry)}',
            };
            final allPlaces = <Object>[
              ...stamps,
              for (final c in data.countries)
                if (!unlockedKeys.contains('country_${countryKey(c)}')) c,
              for (final c in data.cities)
                if (!unlockedKeys.contains(c.id)) c,
            ];
            final cities = stamps.whereType<AtlasCity>().toList();
            final countries = <String>{
              for (final c in cities) c.iso,
              for (final c in stamps.whereType<AtlasCountry>())
                countryKey(c).toUpperCase(),
            };
            final journeys = PassportStore.instance.ids
                .where((id) => id.startsWith('journey_'))
                .length;
            final continents = <String>{
              for (final c in stamps.whereType<AtlasCountry>()) c.continent,
              for (final c in cities)
                if (data.countryByIso(c.iso) != null)
                  data.countryByIso(c.iso)!.continent,
            };

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                const AtlasSliverNav('Sound Passport'),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: AtlasColors.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _Stat(
                                cities.length,
                                'Cities',
                                total: data.cities.length,
                              ),
                            ),
                          ),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _Stat(
                                countries.length,
                                'Countries',
                                total: data.countries.length,
                              ),
                            ),
                          ),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _Stat(continents.length, 'Continents'),
                            ),
                          ),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _Stat(journeys, 'Journeys'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: AtlasSectionHeader('Milestones'),
                ),
                SliverToBoxAdapter(
                  child: _Milestones([
                    ('First Step', 'Explore a city', '🗺️', cities.isNotEmpty),
                    (
                      'Country Rover',
                      'Discover 3 countries',
                      '🌍',
                      countries.length >= 3,
                    ),
                    (
                      'Globe Trotter',
                      'Visit 3 continents',
                      '✈️',
                      continents.length >= 3,
                    ),
                    ('Voyager', 'Complete a journey', '🧭', journeys >= 1),
                    (
                      'Sound Master',
                      'Collect 10 cities',
                      '👑',
                      cities.length >= 10,
                    ),
                  ]),
                ),
                SliverToBoxAdapter(
                  child: AtlasSectionHeader(
                    'All Stamps (${stamps.length}/${allPlaces.length})',
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverGrid.builder(
                    itemCount: allPlaces.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.92,
                        ),
                    itemBuilder: (_, i) {
                      final place = allPlaces[i];
                      final key = place is AtlasCity
                          ? place.id
                          : 'country_${countryKey(place as AtlasCountry)}';
                      final unlocked = unlockedKeys.contains(key);
                      final name = place is AtlasCity
                          ? place.name
                          : (place as AtlasCountry).name;
                      Widget art = AtlasArt(place, kind: ArtKind.stamps);
                      if (!unlocked) {
                        art = Stack(
                          fit: StackFit.expand,
                          children: [
                            ColorFiltered(
                              colorFilter: _grayscale,
                              child: Opacity(opacity: 0.25, child: art),
                            ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: const Color(0x99000000),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Icon(
                                  CupertinoIcons.lock_fill,
                                  size: 11,
                                  color: Color(0xB3FFFFFF),
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                      return Semantics(
                        label: unlocked ? name : '$name (Locked)',
                        button: true,
                        child: AtlasPress(
                          scale: 0.94,
                          onTap: () {
                            if (place is AtlasCity) {
                              onSelect(place);
                            } else {
                              onCountry?.call(place as AtlasCountry);
                            }
                          },
                          child: art,
                        ),
                      );
                    },
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 140)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label, {this.total});
  final int value;
  final String label;
  final int? total;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TweenAnimationBuilder<double>(
        tween: Tween(end: value.toDouble()),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text(
          total != null ? '${v.round()}/$total' : '${v.round()}',
          style: AtlasText.number.copyWith(fontSize: total != null ? 22 : 28),
        ),
      ),
      const SizedBox(height: 2),
      Text(label, style: AtlasText.caption),
    ],
  );
}

class _Milestones extends StatelessWidget {
  const _Milestones(this.items);
  final List<(String, String, String, bool)> items;

  @override
  Widget build(BuildContext context) => AtlasShelf(
    height: 104,
    count: items.length,
    itemBuilder: (_, i) {
      final (title, desc, icon, on) = items[i];
      return Container(
        width: 148,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AtlasColors.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Opacity(
          opacity: on ? 1 : 0.5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(icon, style: const TextStyle(fontSize: 20)),
                  const Spacer(),
                  Icon(
                    on
                        ? CupertinoIcons.checkmark_seal_fill
                        : CupertinoIcons.lock_fill,
                    size: 14,
                    color: on ? AtlasColors.accent : AtlasColors.textTertiary,
                  ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AtlasText.headline.copyWith(fontSize: 14),
              ),
              Text(
                desc,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AtlasText.caption.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
      );
    },
  );
}
