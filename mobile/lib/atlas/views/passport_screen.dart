import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart'
    show
        ColorFilter,
        Colors,
        Divider,
        Material,
        MaterialType,
        showModalBottomSheet;

import '../../design_system/apple/apple_music_kit.dart' show AM;
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';
import '../core/atlas_tokens.dart';
import '../widgets/atlas_art.dart';

import '../data/atlas_repository.dart';
import '../models/atlas_models.dart';
import '../services/passport_store.dart';
import '../widgets/atlas_components.dart';
import '../widgets/atlas_press.dart';

class PassportScreen extends StatefulWidget {
  const PassportScreen({
    super.key,
    required this.data,
    required this.onSelect,
    this.onCountry,
  });
  final AtlasData data;
  final ValueChanged<AtlasCity> onSelect;
  final ValueChanged<AtlasCountry>? onCountry;

  @override
  State<PassportScreen> createState() => _PassportScreenState();
}

class _PassportScreenState extends State<PassportScreen> {
  late final Set<String> _justUnlocked;
  int _tab = 0; // 0 = All, 1 = Countries, 2 = Cities

  static const _grayscale = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  void initState() {
    super.initState();
    _justUnlocked = PassportStore.instance.unseenIds;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PassportStore.instance.markSeen();
    });
  }

  Widget _stampArt(Object place, String key, bool unlocked, int index) {
    Widget art = AtlasArt(place, kind: ArtKind.stamps);
    final isNew = unlocked && _justUnlocked.contains(key);
    if (isNew) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.72, end: 1.0),
        duration: Duration(milliseconds: 480 + (index % 6) * 55),
        curve: Curves.elasticOut,
        builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AtlasColors.accent, width: 1.8),
              ),
              child: art,
            ),
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AtlasColors.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'NEW',
                  style: TextStyle(
                    fontFamily: 'SF Pro',
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFFFFFF),
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (!unlocked) {
      return Stack(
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
    return art;
  }

  Future<void> _openCountryChecklist(
    BuildContext context,
    AtlasCountry country,
    List<AtlasCity> countryCities,
  ) async {
    final reduceMotion =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final collectedCount = countryCities
        .where((c) => PassportStore.instance.isStamped(c.id))
        .length;
    final countryUnlocked = PassportStore.instance.isStamped(stampId(country));

    await DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        isScrollControlled: true,
        enableDrag: true,
        sheetAnimationStyle: AnimationStyle(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 340),
          reverseDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 240),
        ),
        builder: (ctx) => SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: MediaActionSurface(
            allowAdaptive: false,
            radius: BorderRadius.circular(29),
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 34,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
                    child: Row(
                      children: [
                        AtlasCountryCode(country.iso, size: 36, fontSize: 12.5),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                country.name,
                                style: const TextStyle(
                                  fontFamily: AM.font,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFF5F5F7),
                                ),
                              ),
                              Text(
                                countryCities.isEmpty
                                    ? (countryUnlocked
                                          ? 'Stamp collected'
                                          : 'Play a song from ${country.name} to unlock')
                                    : '$collectedCount of ${countryCities.length} city stamps collected',
                                style: TextStyle(
                                  fontFamily: AM.font,
                                  fontSize: 12.5,
                                  color: Colors.white.withValues(alpha: 0.62),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (countryCities.isNotEmpty)
                    Flexible(
                      child: ListView.separated(
      // ignore: deprecated_member_use
      cacheExtent: 0,
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        itemCount: countryCities.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          thickness: 0.5,
                          indent: 14,
                          endIndent: 14,
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                        itemBuilder: (_, i) {
                          final city = countryCities[i];
                          final has = PassportStore.instance.isStamped(city.id);
                          return PressableScale(
                            scale: 0.985,
                            onTap: () {
                              Navigator.pop(ctx);
                              widget.onSelect(city);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    has
                                        ? CupertinoIcons.checkmark_seal_fill
                                        : CupertinoIcons.lock_fill,
                                    size: 16,
                                    color: has
                                        ? AM.rose
                                        : Colors.white.withValues(alpha: 0.35),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      city.name,
                                      style: TextStyle(
                                        fontFamily: AM.font,
                                        fontSize: 15,
                                        fontWeight: has
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: has
                                            ? const Color(0xFFF5F5F7)
                                            : Colors.white.withValues(
                                                alpha: 0.65,
                                              ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    has ? 'Collected' : 'Play to unlock',
                                    style: TextStyle(
                                      fontFamily: AM.font,
                                      fontSize: 12,
                                      color: has
                                          ? AM.rose
                                          : Colors.white.withValues(alpha: 0.42),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Row(
                      children: [
                        if (widget.onCountry != null) ...[
                          Expanded(
                            child: PressableScale(
                              scale: 0.97,
                              onTap: () {
                                Navigator.pop(ctx);
                                widget.onCountry!(country);
                              },
                              child: Container(
                                height: 46,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.11),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Open Country',
                                  style: TextStyle(
                                    fontFamily: AM.font,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AM.rose,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: PressableScale(
                            scale: 0.97,
                            onTap: () => Navigator.pop(ctx),
                            child: Container(
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.075),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                'Done',
                                style: TextStyle(
                                  fontFamily: AM.font,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFF5F5F7),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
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
            final unlockedCountries = stamps.whereType<AtlasCountry>().toList();
            final unlockedCities = stamps.whereType<AtlasCity>().toList();
            final allCountries = <AtlasCountry>[
              ...unlockedCountries,
              for (final c in data.countries)
                if (!unlockedKeys.contains('country_${countryKey(c)}')) c,
            ];
            final allCities = <AtlasCity>[
              ...unlockedCities,
              for (final c in data.cities)
                if (!unlockedKeys.contains(c.id)) c,
            ];
            final journeys = PassportStore.instance.ids
                .where((id) => id.startsWith('journey_'))
                .length;
            final continents = <String>{
              for (final c in unlockedCountries) c.continent,
              for (final c in unlockedCities)
                if (data.countryByIso(c.iso) != null)
                  data.countryByIso(c.iso)!.continent,
            };

            return CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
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
                                unlockedCities.length,
                                'Cities',
                                total: data.cities.length,
                              ),
                            ),
                          ),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _Stat(
                                unlockedCountries.length,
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
                    ('First Step', 'Explore a city', '🗺️', unlockedCities.isNotEmpty),
                    (
                      'Country Rover',
                      'Unlock 3 countries',
                      '🌍',
                      unlockedCountries.length >= 3,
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
                      unlockedCities.length >= 10,
                    ),
                  ]),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18, bottom: 4),
                    child: SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: [
                          AtlasChip(
                            'All',
                            selected: _tab == 0,
                            onTap: () => setState(() => _tab = 0),
                          ),
                          const SizedBox(width: 8),
                          AtlasChip(
                            'Countries (${unlockedCountries.length}/${allCountries.length})',
                            selected: _tab == 1,
                            onTap: () => setState(() => _tab = 1),
                          ),
                          const SizedBox(width: 8),
                          AtlasChip(
                            'Cities (${unlockedCities.length}/${allCities.length})',
                            selected: _tab == 2,
                            onTap: () => setState(() => _tab = 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_tab != 2) ...[
                  SliverToBoxAdapter(
                    child: AtlasSectionHeader(
                      'Country Stamps (${unlockedCountries.length}/${allCountries.length})',
                      subtitle: 'Tap a country to see cities to collect',
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverGrid.builder(
                      itemCount: allCountries.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.78,
                          ),
                      itemBuilder: (ctx, i) {
                        final country = allCountries[i];
                        final key = 'country_${countryKey(country)}';
                        final unlocked = unlockedKeys.contains(key);
                        final cCities = data.citiesInCountry(country.iso);
                        final cCollected = cCities
                            .where((c) => unlockedKeys.contains(c.id))
                            .length;
                        return Semantics(
                          label: unlocked
                              ? country.name
                              : '${country.name} (Locked)',
                          button: true,
                          child: AtlasPress(
                            scale: 0.94,
                            onTap: () => _openCountryChecklist(
                              ctx,
                              country,
                              cCities,
                            ),
                            child: Column(
                              children: [
                                Expanded(
                                  child: _stampArt(country, key, unlocked, i),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  cCities.isEmpty
                                      ? country.name
                                      : '${country.name} · $cCollected/${cCities.length}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AtlasText.caption.copyWith(
                                    color: unlocked
                                        ? AtlasColors.textPrimary
                                        : AtlasColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                if (_tab != 1) ...[
                  SliverToBoxAdapter(
                    child: AtlasSectionHeader(
                      'City Stamps (${unlockedCities.length}/${allCities.length})',
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverGrid.builder(
                      itemCount: allCities.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.92,
                          ),
                      itemBuilder: (_, i) {
                        final city = allCities[i];
                        final unlocked = unlockedKeys.contains(city.id);
                        return Semantics(
                          label: unlocked
                              ? city.name
                              : '${city.name} (Locked)',
                          button: true,
                          child: AtlasPress(
                            scale: 0.94,
                            onTap: () => widget.onSelect(city),
                            child: _stampArt(city, city.id, unlocked, i),
                          ),
                        );
                      },
                    ),
                  ),
                ],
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
