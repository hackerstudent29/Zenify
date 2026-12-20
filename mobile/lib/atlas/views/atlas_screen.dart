import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../design_system/apple/apple_music_kit.dart' show AM;
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../services/settings_service.dart';

import '../../design_system/motion/zen_page_route.dart';
import '../core/atlas_tokens.dart';
import '../core/haptics.dart';
import '../data/atlas_music_source.dart';
import '../data/atlas_repository.dart';
import '../globe/globe_controller.dart';
import '../globe/globe_view.dart';
import '../models/atlas_models.dart';
import '../services/atlas_actions.dart';
import '../services/passport_store.dart';
import '../widgets/atlas_components.dart';
import '../widgets/atlas_press.dart';
import '../widgets/atlas_art.dart';
import '../widgets/atlas_toast.dart';
import '../../services/dock_visibility.dart';
import '../widgets/spring_in.dart';
import 'city_popup.dart';
import 'city_screen.dart';
import 'country_popup.dart';
import 'country_screen.dart';
import 'journey_detail_screen.dart';
import 'passport_screen.dart';
import 'search_sheet.dart';
import '../../services/system_notification_service.dart';

/// Sound Atlas. The globe is a fixed stage; shelves live in a draggable
/// bottom sheet (Apple Maps / Music style), so globe gestures never fight
/// page scrolling and the globe is never re-laid-out while scrolling.
class AtlasScreen extends StatefulWidget {
  const AtlasScreen({super.key});

  @override
  State<AtlasScreen> createState() => _AtlasScreenState();
}

class _AtlasScreenState extends State<AtlasScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  double _minFrac = .43, _maxFrac = .85;
  AtlasData? _data;
  GlobeController? _ctrl;
  List<AtlasCountry> _trending = const [];
  List<AtlasCity> _topCities = const [];
  final _sheet = DraggableScrollableController();
  final _popup = ValueNotifier<Object?>(null);
  final _selection = ValueNotifier<Object?>(null);
  ScrollController? _scroll;
  bool _active = true, _foreground = true, _modal = false;
  bool _playing = false;
  bool _timeOpen = false, _battlesOpen = false;
  static const _rose = Color(0xffff849b);
  static const _muted = Color(0xffb5b5bf);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sheet.addListener(_syncMotion);
    SystemNotificationService.instance.recordAtlasVisit();
    PassportStore.instance.load();
    final cached = AtlasRepository.instance.data;
    if (cached != null) {
      _attach(cached);
    } else {
      AtlasRepository.instance.load().then(_attach);
    }
  }

  void _attach(AtlasData d) {
    if (!mounted) return;
    final featured = ['tokyo', 'london', 'seoul', 'mumbai'];
    const charts = ['IN', 'JP', 'BR'];
    _trending = [
      for (final code in charts)
        ...d.countries.where((c) => c.iso == code && c.hasCharts),
      ...d.countries.where((c) => c.hasCharts && !charts.contains(c.iso)),
    ];
    _topCities = [
      for (final id in featured) ...d.cities.where((c) => c.id == id),
      ...d.cities.where((c) => c.tier == 1 && !featured.contains(c.id)),
    ];
    _ctrl = GlobeController(
      vsync: this,
      cities: d.cities,
      countries: d.countries,
    );
    _ctrl!.clearSelection();
    _selection.value = null;
    _syncMotion();
    setState(() => _data = d);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled &&
        DockActiveTabScope.isActiveOf(context);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncMotion();
  }

  void _syncMotion() {
    final covered = _sheet.isAttached && _sheet.size >= _maxFrac - .012;
    _ctrl?.setPaused(!_active || !_foreground || covered || _modal);
    if (covered && _popup.value != null) _popup.value = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sheet.removeListener(_syncMotion);
    _sheet.dispose();
    _popup.dispose();
    _selection.dispose();
    _ctrl?.dispose();
    super.dispose();
  }

  void _moveSheet(double target) {
    if (!_sheet.isAttached) return;
    if (_scroll?.hasClients == true && _scroll!.offset > 0) _scroll!.jumpTo(0);
    _sheet.animateTo(
      target,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  void _onGlobeTap(Offset p) {
    final hit = _ctrl!.hitTestAll(p);
    if (hit.city != null) {
      _openCityPopup(hit.city!);
    } else if (hit.country != null) {
      _openCountryPopup(hit.country!);
    } else {
      _dismissPopups();
    }
  }

  void _pick(Object place) {
    final ctrl = _ctrl!;
    H.select();
    _popup.value = null;
    if (_sheet.isAttached && _sheet.size > _minFrac + .001)
      _moveSheet(_minFrac);
    if (place is AtlasCity) {
      ctrl.selectCity(place);
      ctrl.flyToCity(place);
    } else {
      final country = place as AtlasCountry;
      ctrl.selectCountry(country);
      ctrl.flyToCountry(country);
    }
    // Separate atlas entries can share the ISO used for model equality.
    if (place is AtlasCountry &&
        _selection.value == place &&
        !identical(_selection.value, place)) {
      _selection.value = null;
    }
    _selection.value = place;
  }

  void _openCityPopup(AtlasCity city) => _pick(city);
  void _openCountryPopup(AtlasCountry c) => _pick(c);
  void _dismissPopups() {
    _popup.value = null;
    _selection.value = null;
    _ctrl?.clearSelection();
  }

  void _push(Widget page) =>
      Navigator.of(context).push(ZenPageRoute(builder: (_) => page));

  Future<void> _search() async {
    final d = _data;
    if (d == null) return;
    _modal = true;
    _syncMotion();
    try {
      final res = await showAtlasSearch(context, d);
      if (!mounted || res == null) return;
      if (res.city != null) {
        _pick(res.city!);
      } else if (res.country != null) {
        _pick(res.country!);
      } else if (res.journey != null) {
        _push(JourneyDetailScreen(journey: res.journey!));
      }
    } finally {
      if (mounted) {
        _modal = false;
        _syncMotion();
      }
    }
  }

  void _openPassport() {
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (ctx) => PassportScreen(
          data: _data!,
          onSelect: (city) {
            Navigator.of(ctx).pop();
            _pick(city);
          },
          onCountry: (country) {
            Navigator.of(ctx).pop();
            _pick(country);
          },
        ),
      ),
    );
  }

  Future<void> _play(Object place) async {
    if (_playing) return;
    _playing = true;
    try {
      if (place is AtlasCity) {
        await AtlasActions.instance.playCityMix(context, place);
        return;
      }
      final music = AtlasMusicSource.instance;
      final results = await music.getCountryCharts((place as AtlasCountry).iso);
      if (!mounted) return;
      if (results.tracks.isEmpty) {
        AtlasToast.show(context, 'No tracks available');
        return;
      }
      await music.playAll(results.tracks);
    } catch (_) {
      if (mounted) AtlasToast.show(context, 'Playback unavailable');
    } finally {
      _playing = false;
    }
  }

  Widget _icon(
    IconData icon,
    String label,
    VoidCallback tap, {
    bool circle = true,
    bool badge = false,
  }) => Semantics(
    button: true,
    label: label,
    child: AtlasPress(
      onTap: tap,
      scale: .89,
      child: SizedBox.square(
        dimension: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            circle
                ? SizedBox.square(
                    dimension: 38,
                    child: AppleGlass(
                      borderRadius: BorderRadius.circular(19),
                      shadow: false,
                      child: Center(
                        child: icon == CupertinoIcons.book
                            ? const CustomPaint(
                                size: Size(16, 19),
                                painter: _PassportIcon(),
                              )
                            : Icon(
                                icon,
                                size: 18,
                                color: LiquidGlassController
                                    .instance.headerForeground,
                              ),
                      ),
                    ),
                  )
                : SizedBox(
                    width: 38,
                    height: 38,
                    child: Center(
                      child: Icon(
                        icon,
                        size: 18,
                        color: LiquidGlassController.instance.headerForeground,
                      ),
                    ),
                  ),
            if (badge)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: AtlasColors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF0A101E),
                      width: 1.4,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  static const _line = SizedBox(
    height: .65,
    child: ColoredBox(color: AtlasColors.hairline, child: SizedBox.expand()),
  );
  Widget _header(AtlasData data) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      children: [
        if (Navigator.of(context).canPop()) ...[
          _icon(
            CupertinoIcons.chevron_back,
            'Back',
            () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Sound Atlas',
                  style: AtlasText.largeTitle.copyWith(
                    fontSize: 23,
                    letterSpacing: -.8,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${data.countryCount} countries · ${data.cityCount} cities',
                  style: AtlasText.footnote.copyWith(color: _muted),
                ),
              ),
            ],
          ),
        ),
        _icon(CupertinoIcons.search, 'Search Sound Atlas', _search),
        const SizedBox(width: 4),
        ListenableBuilder(
          listenable: PassportStore.instance,
          builder: (_, _) => _icon(
            CupertinoIcons.book,
            'Sound Passport',
            _openPassport,
            badge: PassportStore.instance.hasNewStamp,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = _data, c = _ctrl;
    if (d == null || c == null)
      return const Scaffold(
        backgroundColor: AtlasColors.bg,
        body: Center(child: CupertinoActivityIndicator()),
      );
    return ValueListenableBuilder<String?>(
      valueListenable: AtlasMusicSource.instance.nowPlayingId,
      builder: (context, id, _) => _body(context, d, c, id != null),
    );
  }

  Widget _body(
    BuildContext context,
    AtlasData d,
    GlobeController c,
    bool playing,
  ) {
    final pad = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final dock = size.height > 560 ? (playing ? 136.0 : 88.0) : 0.0;
    return Scaffold(
      backgroundColor: const Color(0xFF040812),
      body: LayoutBuilder(
          builder: (context, box) {
            final h = box.maxHeight;
            final top = pad.top + 64;
            _minFrac = ((342 + dock + pad.bottom) / h).clamp(.38, .62);
            _maxFrac = (1 - (top + 24) / h).clamp(_minFrac + .08, .94);
            final stage = h * (1 - _minFrac) - top;
            final controls = [
              _icon(CupertinoIcons.plus, 'Zoom in', () {
                _popup.value = null;
                c.zoomIn();
              }, circle: false),
              _icon(CupertinoIcons.minus, 'Zoom out', () {
                _popup.value = null;
                c.zoomOut();
              }, circle: false),
            ];
            return Stack(
              children: [
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF060D1C), Color(0xFF030710)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  bottom: h * _minFrac,
                  child: ClipRect(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: GlobeView(
                            controller: c,
                            countries: d.countries,
                            onTap: _onGlobeTap,
                            onInteractionStart: _dismissPopups,
                          ),
                        ),
                        Positioned(
                          right: 12,
                          bottom: 8,
                          child: Flex(
                            direction: stage > 160
                                ? Axis.vertical
                                : Axis.horizontal,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppleGlass(
                                borderRadius: BorderRadius.circular(22),
                                shadow: false,
                                child: Flex(
                                  mainAxisSize: MainAxisSize.min,
                                  direction: stage > 160
                                      ? Axis.vertical
                                      : Axis.horizontal,
                                  children: [
                                    controls.first,
                                    if (stage > 160)
                                      const SizedBox(width: 22, child: _line),
                                    controls.last,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6, height: 6),
                              _icon(CupertinoIcons.scope, 'Reset globe', () {
                                _dismissPopups();
                                c.resetCamera();
                              }),
                            ],
                          ),
                        ),
                        if (stage > 225)
                          Positioned.fill(child: _popupLayer(c, d)),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: pad.top,
                  height: 64,
                  left: 0,
                  right: 0,
                  child: _header(d),
                ),
                DraggableScrollableSheet(
                  controller: _sheet,
                  initialChildSize: _minFrac,
                  minChildSize: _minFrac,
                  maxChildSize: _maxFrac,
                  snap: true,
                  snapAnimationDuration: const Duration(milliseconds: 380),
                  builder: (context, sc) {
                    _scroll = sc;
                    return RepaintBoundary(
                      child: MediaActionSurface(
                        allowAdaptive: false,
                        radius: const BorderRadius.vertical(
                          top: Radius.circular(29),
                        ),
                        child: _sheetContent(sc, d),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
    );
  }

  Widget _heading(String label, VoidCallback onTap, {String? hint}) =>
      AtlasPress(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AtlasText.title2,
                      ),
                    ),
                    const Icon(
                      CupertinoIcons.chevron_forward,
                      color: _muted,
                      size: 16,
                    ),
                  ],
                ),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Text(hint, style: AtlasText.footnote.copyWith(color: _rose)),
              ],
            ],
          ),
        ),
      );
  static const _rule = Padding(
    padding: EdgeInsets.fromLTRB(18, 14, 18, 10),
    child: _line,
  );
  Widget _sheetContent(ScrollController sc, AtlasData d) {
    final factor = MediaQuery.textScalerOf(context).scale(14) / 14;
    return CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
      controller: sc,
      physics: const ClampingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Semantics(
            button: true,
            label: 'Toggle discovery sheet',
            child: AtlasPress(
              onTap: () => _moveSheet(
                _sheet.size > (_minFrac + _maxFrac) / 2 ? _minFrac : _maxFrac,
              ),
              child: SizedBox(
                height: 26,
                child: Center(
                  child: Container(
                    width: 38,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xff646469),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AnimatedBuilder(
            animation: _sheet,
            builder: (_, child) {
              final t = _sheet.isAttached
                  ? ((_sheet.size - _minFrac) / (_maxFrac - _minFrac)).clamp(
                      0.0,
                      1.0,
                    )
                  : 0.0;
              return ClipRect(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor:
                      1 -
                      const Interval(
                        .22,
                        1,
                        curve: Curves.easeInOut,
                      ).transform(t),
                  child: child,
                ),
              );
            },
            child: Column(
              children: [
                ValueListenableBuilder<Object?>(
                  valueListenable: _selection,
                  builder: (_, place, _) => place == null
                      ? const SizedBox.shrink()
                      : SpringIn(
                          key: ObjectKey(place),
                          from: .96,
                          child: ListenableBuilder(
                            listenable: PassportStore.instance,
                            builder: (_, _) => _panel(place, d),
                          ),
                        ),
                ),
                _heading('Popular Music Cities', _search),
                AtlasShelf(
                  height: 106 + 36 * factor,
                  count: _topCities.length,
                  gap: 11,
                  itemBuilder: (_, i) {
                    final city = _topCities[i];
                    return Semantics(
                      hint: city.genres.join(', '),
                      child: AtlasPress(
                        onTap: () => _pick(city),
                        child: SizedBox(
                          width: 99,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox.square(
                                dimension: 99,
                                child: AtlasArt(city, radius: 12),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                city.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AtlasText.headline.copyWith(
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                city.country == 'United Kingdom'
                                    ? 'UK'
                                    : city.country,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AtlasText.footnote.copyWith(
                                  color: _muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                _rule,
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _heading(
            'Trending Countries',
            _search,
            hint: '${_trending.length} charts',
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 3 * (34 + 30 * factor),
            child: PageView.builder(
              itemCount: (_trending.length + 2) ~/ 3,
              itemBuilder: (_, page) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  children: [
                    for (final country in _trending.skip(page * 3).take(3))
                      Expanded(child: _chartRow(country)),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: _rule),
        SliverToBoxAdapter(
          child: _heading('Musical Journeys', () => _routes(d)),
        ),
        SliverToBoxAdapter(
          child: AtlasShelf(
            height: 138,
            count: d.journeys.length,
            itemBuilder: (_, i) => _journey(d.journeys[i], d),
          ),
        ),
        const SliverToBoxAdapter(child: _rule),
        SliverToBoxAdapter(
          child: ListenableBuilder(
            listenable: PassportStore.instance,
            builder: (_, _) {
              final earned = atlasStamps(d);
              final list = earned.isEmpty
                  ? <Object>[
                      if (d.cityById('chennai') != null) d.cityById('chennai')!,
                      if (d.countryByIso('JP') != null) d.countryByIso('JP')!,
                      if (d.cityById('london') != null) d.cityById('london')!,
                    ]
                  : earned;
              return Column(
                children: [
                  _heading(
                    'Sound Passport',
                    _openPassport,
                    hint: earned.isEmpty
                        ? 'Preview'
                        : '${earned.length} stamp${earned.length == 1 ? '' : 's'}',
                  ),
                  AtlasShelf(
                    height: 91,
                    count: list.length,
                    itemBuilder: (_, i) {
                      final place = list[i];
                      return Semantics(
                        button: true,
                        label: place is AtlasCity
                            ? place.name
                            : (place as AtlasCountry).name,
                        child: AtlasPress(
                          onTap: () => _pick(place),
                          child: SizedBox(
                            width: 109,
                            child: AtlasArt(place, kind: ArtKind.stamps),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
        const SliverToBoxAdapter(child: _rule),
        SliverToBoxAdapter(
          child: _link(
            CupertinoIcons.clock,
            'Sound Time Machine',
            _timeOpen,
            () => setState(() => _timeOpen = !_timeOpen),
          ),
        ),
        if (_timeOpen)
          SliverToBoxAdapter(
            child: AtlasShelf(
              height: 72 + 34 * factor,
              count: _decades.length,
              itemBuilder: (_, i) {
                final (decade, label, emoji) = _decades[i];
                return AtlasTile(
                  width: 144,
                  onTap: () async {
                    final songs = await AtlasMusicSource.instance.topSongs(
                      label,
                      limit: 15,
                    );
                    if (!mounted) return;
                    if (songs.isNotEmpty) {
                      AtlasMusicSource.instance.playAll(songs);
                    } else {
                      AtlasToast.show(context, 'No tracks available');
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$emoji  $decade',
                        style: AtlasText.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AtlasText.footnote,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (d.battles.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: _line,
            ),
          ),
          SliverToBoxAdapter(
            child: _link(
              CupertinoIcons.waveform,
              'City Battles',
              _battlesOpen,
              () => setState(() => _battlesOpen = !_battlesOpen),
            ),
          ),
          if (_battlesOpen) ...[
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Text('Sample votes', style: AtlasText.footnote),
              ),
            ),
            SliverToBoxAdapter(
              child: AtlasShelf(
                height: 82 + 52 * factor,
                count: d.battles.length,
                itemBuilder: (_, i) => _BattleTile(
                  battle: d.battles[i],
                  onTap: () => _pick(d.battles[i].cityA),
                ),
              ),
            ),
          ],
        ],
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 152),
        ),
      ],
    );
  }

  Widget _link(IconData icon, String text, bool expanded, VoidCallback tap) =>
      AtlasPress(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            children: [
              Icon(icon, color: _rose, size: 21),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: AtlasText.headline)),
              AnimatedRotation(
                turns: expanded ? .25 : 0,
                duration: const Duration(milliseconds: 220),
                child: const Icon(
                  CupertinoIcons.chevron_forward,
                  size: 16,
                  color: _muted,
                ),
              ),
            ],
          ),
        ),
      );
  Widget _panel(Object place, AtlasData d) {
    final city = place is AtlasCity ? place : null;
    final country = place is AtlasCountry ? place : null;
    final stamped = PassportStore.instance.isStamped(
      city?.id ?? stampId(country!),
    );
    final subtitle = city != null
        ? [
            if (city.region.isNotEmpty && city.region != city.country)
              city.region,
            city.country,
          ].join(', ')
        : country!.continent;
    final count = country == null ? 0 : d.citiesInCountry(country.iso).length;
    final genre =
        city?.genres.join(' · ') ??
        "${country!.hasCharts ? 'Official charts' : 'Localized mix'} · $count music ${count == 1 ? 'city' : 'cities'}";
    void explore() => _push(
      city != null ? CityScreen(city: city) : CountryScreen(country: country!),
    );
    void preview() {
      if (_ctrl!.viewport.height < 240 ||
          _ctrl!.viewport.width < CityPopup.width + 24) {
        explore();
        return;
      }
      _popup.value = _popup.value == null ? place : null;
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AtlasPress(
                onTap: preview,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              AtlasCountryCode(
                                city?.iso ?? country!.iso,
                                fontSize: 15,
                                plain: true,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  city?.name ?? country!.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AtlasText.largeTitle.copyWith(fontSize: 26),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AtlasText.sub.copyWith(color: _muted),
                                ),
                              ),
                              if (stamped)
                                Text(
                                  '  ✓ Stamped',
                                  style: AtlasText.footnote.copyWith(
                                    color: _rose,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 7),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Transform.rotate(
                      angle: .105,
                      child: SizedBox(
                        width: 76,
                        height: 61,
                        child: AtlasArt(place, kind: ArtKind.stamps),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                genre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AtlasText.sub.copyWith(color: const Color(0xffdadade)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final play in [true, false]) ...[
                    if (!play) const SizedBox(width: 10),
                    Expanded(
                      child: AtlasPress(
                        onTap: play ? () => _play(place) : explore,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 41),
                          decoration: BoxDecoration(
                            color: play
                                ? AtlasColors.accent
                                : const Color(0xff333336),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (play)
                                const Icon(
                                  CupertinoIcons.play_fill,
                                  size: 15,
                                  color: AtlasColors.textPrimary,
                                ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  play ? 'Play' : 'Explore',
                                  style: AtlasText.headline,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (!play) const SizedBox(width: 6),
                              if (!play)
                                const Icon(
                                  CupertinoIcons.chevron_forward,
                                  size: 15,
                                  color: AtlasColors.textPrimary,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        _rule,
      ],
    );
  }

  Widget _chartRow(AtlasCountry c) => Row(
    children: [
      SizedBox.square(
        dimension: 50,
        child: AtlasPress(onTap: () => _pick(c), child: AtlasArt(c)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Container(
          decoration: _trending.indexOf(c) % 3 == 2
              ? null
              : const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: AtlasColors.hairline, width: .6),
                  ),
                ),
          child: Row(
            children: [
              Expanded(
                child: AtlasPress(
                  onTap: () => _pick(c),
                  child: SizedBox.expand(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.headline.copyWith(fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${c.flag}  ${c.continent} · Chart available',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.footnote.copyWith(color: _muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Play ${c.name}',
                child: AtlasPress(
                  onTap: () => _play(c),
                  child: const SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xff303034),
                        ),
                        child: SizedBox.square(
                          dimension: 33,
                          child: Icon(
                            CupertinoIcons.play_fill,
                            color: _rose,
                            size: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Explore ${c.name}',
                child: AtlasPress(
                  onTap: () => _push(CountryScreen(country: c)),
                  child: const SizedBox(
                    width: 32,
                    height: 44,
                    child: Icon(
                      CupertinoIcons.chevron_forward,
                      color: _muted,
                      size: 15,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _journey(AtlasJourney j, AtlasData d) {
    final start = j.stops.first, end = j.stops.last;
    final image = d.cityById(start.cityId);
    return AtlasPress(
      onTap: () => _push(JourneyDetailScreen(journey: j)),
      child: SizedBox(
        width: 246,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image != null) AtlasArt(image, kind: ArtKind.wide, radius: 0),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xdd000000)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Text(
                        j.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AtlasText.title2.copyWith(fontSize: 19),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${j.stops.length} stops · ${start.cityName} to ${end.cityName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AtlasText.footnote.copyWith(
                        color: AtlasColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _routes(AtlasData d) async {
    _modal = true;
    _syncMotion();
    try {
      final reduceMotion =
          SettingsState.instance.reduceMotion ||
          MediaQuery.disableAnimationsOf(context);
      final journey = await showModalBottomSheet<AtlasJourney>(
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
              : const Duration(milliseconds: 380),
          reverseDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 260),
        ),
        builder: (ctx) {
          final fg = Theme.of(ctx).colorScheme.onSurface;
          return SafeArea(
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
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 2, 16, 10),
                      child: Text(
                        'Musical Journeys',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AM.font,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFF5F5F7),
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    Flexible(
                      child: ListView.separated(
      // ignore: deprecated_member_use
      cacheExtent: 0,
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        itemCount: d.journeys.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          thickness: 0.5,
                          indent: 14,
                          endIndent: 14,
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                        itemBuilder: (_, i) {
                          final j = d.journeys[i];
                          return PressableScale(
                            scale: 0.985,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(ctx, j);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 13,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      j.title,
                                      style: const TextStyle(
                                        fontFamily: AM.font,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                        color: Color(0xFFF5F5F7),
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    CupertinoIcons.chevron_right,
                                    size: 14,
                                    color: Colors.white.withValues(alpha: 0.45),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                      child: PressableScale(
                        scale: 0.97,
                        onTap: () => Navigator.pop(ctx),
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: fg.withValues(alpha: 0.08),
                              width: 0.7,
                            ),
                          ),
                          child: const Text(
                            'Cancel',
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
                  ],
                ),
              ),
            ),
          );
        },
      );
      if (mounted && journey != null)
        _push(JourneyDetailScreen(journey: journey));
    } finally {
      if (mounted) {
        _modal = false;
        _syncMotion();
      }
    }
  }

  static const _decades = [
    ('1960s', '60s Classics', '🎸'),
    ('1970s', '70s Rock & Disco', '🪩'),
    ('1980s', '80s Synth & Pop', '📼'),
    ('1990s', '90s Grunge & Hip-Hop', '📻'),
    ('2000s', '2000s Pop & R&B', '💿'),
    ('2010s', '2010s Streaming Era', '🎧'),
    ('2020s', 'Modern Global Hits', '⚡'),
  ];

  /// Popover layer. Position is computed once when it opens (the camera is
  /// already centred on the target and any drag/zoom dismisses it), so
  /// nothing here rebuilds per frame.
  Widget _popupLayer(GlobeController ctrl, AtlasData data) {
    return ValueListenableBuilder<Object?>(
      valueListenable: _popup,
      builder: (context, v, _) {
        if (v == null || ctrl.viewport.height < CityPopup.totalHeight)
          return const SizedBox.shrink();
        final p = v is AtlasCity
            ? ctrl.projectCity(v)
            : ctrl.projectCountry(v as AtlasCountry);
        if (p == null) return const SizedBox.shrink();
        final w = CityPopup.width;
        const h = CityPopup.totalHeight;
        final boxW = ctrl.viewport.width;
        if (boxW < w + 24) return const SizedBox.shrink();
        final minTop = MediaQuery.paddingOf(context).top + 78.0;
        final rawMaxTop = ctrl.viewport.height - h - 12.0;
        final maxTop = rawMaxTop < minTop ? minTop : rawMaxTop;
        final flipped = p.dy - 12 - h < minTop;
        final top = (flipped ? p.dy + 12 : p.dy - 12 - h).clamp(
          minTop,
          maxTop,
        );
        final left = (p.dx - w / 2).clamp(12.0, boxW - w - 12).toDouble();
        final arrowX = (p.dx - left).clamp(30.0, w - 30).toDouble();
        final Widget card;
        if (v is AtlasCity) {
          card = CityPopup(
            city: v,
            arrowX: arrowX,
            flipped: flipped,
            onOpen: () => _push(CityScreen(city: v)),
            onPlay: () => AtlasActions.instance.playCityMix(context, v),
          );
        } else {
          final country = v as AtlasCountry;
          card = CountryPopup(
            country: country,
            cityCount: data.citiesInCountry(country.iso).length,
            arrowX: arrowX,
            flipped: flipped,
            onOpen: () => _push(CountryScreen(country: country)),
            onPlay: () {
              AtlasMusicSource.instance.getCountryCharts(country.iso).then((c) {
                if (c.tracks.isNotEmpty) {
                  AtlasMusicSource.instance.playAll(c.tracks);
                }
              });
            },
          );
        }
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: left,
              top: top,
              child: SpringIn(
                key: ValueKey(
                  v is AtlasCity ? 'c_${v.id}' : 'k_${(v as AtlasCountry).iso}',
                ),
                alignment: Alignment((arrowX / w) * 2 - 1, flipped ? -1 : 1),
                child: card,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BattleTile extends StatelessWidget {
  const _BattleTile({required this.battle, required this.onTap});
  final AtlasBattle battle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = battle;
    final a = (b.ratioA * 100).round();
    return AtlasTile(
      width: 252,
      radius: 16,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  '${b.cityA.flag} ${b.cityA.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AtlasText.headline.copyWith(fontSize: 14),
                ),
              ),
              Text(
                '  vs  ',
                style: AtlasText.caption.copyWith(color: AtlasColors.accent),
              ),
              Flexible(
                child: Text(
                  '${b.cityB.flag} ${b.cityB.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AtlasText.headline.copyWith(fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            b.tagline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AtlasText.footnote,
          ),
          const Spacer(),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Row(
              children: [
                Expanded(
                  flex: a.clamp(1, 99),
                  child: Container(height: 5, color: AtlasColors.accent),
                ),
                Expanded(
                  flex: (100 - a).clamp(1, 99),
                  child: Container(height: 5, color: AtlasColors.fill),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                '$a%',
                style: AtlasText.caption.copyWith(color: AtlasColors.accent),
              ),
              const Spacer(),
              Text('${100 - a}%', style: AtlasText.caption),
            ],
          ),
        ],
      ),
    );
  }
}

class _PassportIcon extends CustomPainter {
  const _PassportIcon();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = AtlasColors.textPrimary
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(1, 1, 16, 19),
        const Radius.circular(2.5),
      ),
      pen,
    );
    canvas.drawCircle(const Offset(9, 9), 4.5, pen);
    pen.strokeWidth = 1;
    canvas.drawOval(const Rect.fromLTWH(7, 4.5, 4, 9), pen);
    canvas.drawLine(const Offset(4.5, 9), const Offset(13.5, 9), pen);
    canvas.drawLine(const Offset(6, 16.5), const Offset(12, 16.5), pen);
  }

  @override
  bool shouldRepaint(_PassportIcon old) => false;
}
