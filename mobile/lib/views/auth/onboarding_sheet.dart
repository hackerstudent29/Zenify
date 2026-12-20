import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart' show appleToast, Avatar;
import '../../design_system/apple/apple_music_kit.dart' show AM, AMChip;
import '../../design_system/apple/apple_tokens.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/artist_service.dart';
import '../../services/auth_state.dart';
import '../../services/country_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/innertube_service.dart';
import '../../services/settings_service.dart';
import '../../services/user_preferences_service.dart';

/// Drop-in replacement for mobile/lib/views/auth/onboarding_sheet.dart.
/// Uses the app's existing glass material, catalog, taste preferences and
/// playback recommendation data. No new dependency or API key is needed.
class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key, this.onCompleted, this.isEditing = false});

  final VoidCallback? onCompleted;
  final bool isEditing;

  static Future<bool?> show(
    BuildContext context, {
    bool isEditing = false,
    VoidCallback? onCompleted,
  }) {
    AM.impact();
    final reduce = AM.reduceMotion || MediaQuery.disableAnimationsOf(context);
    return DockVisibility.runModal(
      () => showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        isDismissible: isEditing,
        enableDrag: isEditing,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        sheetAnimationStyle: _motionStyle(reduce),
        builder: (ctx) => OnboardingSheet(
          isEditing: isEditing,
          onCompleted: onCompleted ?? () => Navigator.of(ctx).pop(true),
        ),
      ),
    );
  }

  @override
  State<OnboardingSheet> createState() => _OnboardingSheetState();
}

AnimationStyle _motionStyle(bool reduce) => AnimationStyle(
  duration: reduce ? Duration.zero : const Duration(milliseconds: 380),
  reverseDuration: reduce ? Duration.zero : const Duration(milliseconds: 260),
);

bool _reduceMotion(BuildContext context) =>
    AM.reduceMotion || MediaQuery.disableAnimationsOf(context);

Duration _duration(BuildContext context, int ms) =>
    _reduceMotion(context) ? Duration.zero : Duration(milliseconds: ms);

Color _fg(BuildContext context) => MediaActionSurface.foregroundOf(context);

// Use the canonical app spring, but respect the OS/app motion and haptic settings.
Widget _press(BuildContext context, {
  required Widget child,
  required VoidCallback? onTap,
  double scale = .97,
  String? label,
  bool? selected,
  bool lightweight = false,
}) {
  final plain = lightweight || _reduceMotion(context) || !SettingsState.instance.hapticsEnabled;
  // PressableScale performs its own haptic; avoid a duplicate haptic when used here.
  return Semantics(
    button: true,
    enabled: onTap != null,
    selected: selected,
    label: label,
    child: onTap == null ? child : plain
        ? GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child)
        : PressableScale(onTap: onTap, scale: scale, child: child),
  );
}

class _OnboardingSheetState extends State<OnboardingSheet>
    with HideDocksMixin<OnboardingSheet> {
  @override
  bool get hideMiniPlayerWhileActive => true;

  static const _totalSteps = 4;
  static const _vibes = {
    'Lo-fi & Chill', 'Romance', 'Party', 'Workout', 'Focus', 'Sleep',
  };

  int _step = 0;
  bool _forward = true;
  bool _saving = false;
  int? _age;
  String? _gender;

  late CountryInfo _country;
  late final TextEditingController _name;
  final _search = TextEditingController();
  final _languages = <String>[];
  final _genres = <String>[];
  final _artists = <String, OnboardingArtist>{};

  final _artistMeta = <String, OnboardingArtist>{};
  // IDs stay from InnerTube; the Apple Music image is just the visual.
  final _applePortraits = <String, String>{};
  final _portraitQueue = <String>[];
  final _queuedOrRunning = <String>{};
  int _runningPortraits = 0;
  static const _maxConcurrentPortraits = 3;

  Timer? _debounce;
  int _searchGeneration = 0;
  String _query = '';
  bool _searching = false;
  bool _searchFailed = false;
  List<OnboardingArtist> _results = const [];

  @override
  void initState() {
    super.initState();
    final saved = UserPreferencesService.instance.current;
    final auth = context.read<AuthState>().user;
    final resolvedAccount = auth?.isGuest == false
        ? UserPreferencesService.resolveDisplayName(
            accountName: auth?.name,
            displayName: auth?.displayName,
            username: auth?.username,
          )
        : '';
    _name = TextEditingController(
      text: (resolvedAccount.isNotEmpty && resolvedAccount != 'Listener')
          ? resolvedAccount
          : (saved?.displayName.isNotEmpty == true ? saved!.displayName : ''),
    );
    final savedAge = saved?.age;
    _age = savedAge != null && savedAge >= 13 && savedAge <= 100
        ? savedAge : null;
    _gender = saved?.gender;
    _country = CountryService.supportedCountries.firstWhere(
      (c) => c.code == saved?.countryCode.toUpperCase(),
      orElse: UserPreferencesService.detectRegionSilently,
    );
    if (saved != null) {
      _languages.addAll(saved.languages.where((x) =>
          UserPreferencesService.verifiedLanguages.any((l) => l.name == x))
          .toSet().take(6));
      _genres.addAll(saved.genres.where(
          UserPreferencesService.verifiedGenres.contains).toSet().take(8));
      for (final artist in saved.favoriteArtists.take(10)) {
        _artists[_key(artist.name)] = artist;
        _artistMeta[_key(artist.name)] = artist;
      }
    }
    _name.addListener(_nameChanged);
    unawaited(ArtistService.ensureAvatarsLoaded().then((_) {
      if (!mounted) return;
      setState(() {});
    }).catchError((Object _) {}));
  }

  void _nameChanged() {
    if (mounted && _step == 0) setState(() {});
  }

  @override
  void dispose() {
    _searchGeneration++;
    _debounce?.cancel();
    _name.removeListener(_nameChanged);
    _name.dispose();
    _search.dispose();
    _portraitQueue.clear();
    super.dispose();
  }

  String _key(String name) => name.trim().toLowerCase();

  bool get _canProceed {
    switch (_step) {
      case 0: return _age != null && _age! >= 13 && _age! <= 100;
      case 1: return _languages.isNotEmpty;
      case 2: return _genres.length >= 2;
      case 3: return _artists.length >= 3;
      default: return false;
    }
  }

  String get _hint {
    switch (_step) {
      case 0: return _age == null ? 'Select your age to continue' : '';
      case 1: return '${_languages.length} of 6 selected';
      case 2: return '${_genres.length} of 8 selected';
      case 3: return '${_artists.length} of 10 selected';
      default: return '';
    }
  }

  void _back() {
    if (_step == 0 || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() { _forward = false; _step--; });
  }

  Future<void> _next() async {
    if (_saving || !_canProceed) return;
    FocusScope.of(context).unfocus();
    if (_step < _totalSteps - 1) {
      setState(() { _forward = true; _step++; });
      if (_step == 3) {
        _schedulePortraits(_visibleArtists.map((a) => a.name));
      }
      return;
    }
    await _save();
  }

  Future<void> _save() async {
    if (_saving || !_canProceed || _age == null) return;
    setState(() => _saving = true);
    try {
      // Keep the selected canonical IDs/images as resolved so far.
      // Do not block the final action on network artwork.
      final name = _name.text.trim();
      final prefs = OnboardingPrefs(
        displayName: name,
        age: _age!,
        gender: _gender,
        countryCode: _country.code,
        countryName: _country.name,
        languages: List.of(_languages),
        genres: List.of(_genres),
        favoriteArtists: _artists.values.map((a) => _withPortrait(a)).toList(),
        completed: true,
      );
      await UserPreferencesService.instance.save(prefs);
      if (!mounted) return;
      if (name.isNotEmpty) {
        final auth = context.read<AuthState>();
        if (auth.user != null &&
            (name != auth.user!.name || name != auth.user!.displayName ||
                name != auth.user!.username)) {
          unawaited(auth.updateProfile(name: name, displayName: name, username: name));
        }
      }
      setState(() => _saving = false);
      widget.onCompleted?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      appleToast(context, 'Could not save preferences. Please try again.');
    }
  }

  Future<void> _pickAge() async {
    FocusScope.of(context).unfocus();
    final value = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .32),
      sheetAnimationStyle: _motionStyle(_reduceMotion(context)),
      builder: (_) => _AgePickerSheet(initialAge: _age),
    );
    if (value != null && mounted) {
      setState(() => _age = value);
    }
  }

  Future<void> _pickCountry() async {
    FocusScope.of(context).unfocus();
    CountryInfo? picked;
    await ZenDropdown.show<void>(
      context: context,
      title: 'Music region',
      compact: true,
      items: [
        for (final c in CountryService.supportedCountries)
          ZenDropdownItem(
            title: '${c.code}  ${c.name}',
            icon: CupertinoIcons.globe,
            isSelected: c.code == _country.code,
            onTap: () => picked = c,
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _country = picked!);
  }

  Future<void> _pickGender() async {
    FocusScope.of(context).unfocus();
    String? picked;
    await ZenDropdown.show<void>(
      context: context,
      title: 'Gender',
      compact: true,
      items: [
        for (final g in UserPreferencesService.genderOptions)
          ZenDropdownItem(
            title: g,
            icon: CupertinoIcons.person_circle,
            isSelected: _gender == g,
            onTap: () => picked = g,
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _gender = picked);
  }

  void _toggle(List<String> list, String value, int limit) {
    if (_saving) return;
    if (!list.contains(value) && list.length >= limit) {
      appleToast(context, 'Choose up to $limit.');
      return;
    }
    setState(() {
      if (list.contains(value)) { list.remove(value); } else { list.add(value); }
    });
  }

  OnboardingArtist _withPortrait(OnboardingArtist a) {
    final k = _key(a.name);
    final meta = _artistMeta[k];
    final image = _applePortraits[k] ??
        ArtistService.getCachedAppleHero(a.name) ??
        (meta?.image.isNotEmpty == true ? meta!.image : null) ??
        ArtistService.getCachedAvatar(a.name) ?? a.image;
    return OnboardingArtist(id: meta?.id ?? a.id, name: a.name, image: image);
  }

  List<OnboardingArtist> get _visibleArtists {
    if (_query.length >= 2) return _results.map(_withPortrait).toList();
    final list = <String, OnboardingArtist>{};
    for (final name in UserPreferencesService.curatedArtistsForLanguages(_languages)) {
      final k = _key(name);
      list[k] = _artistMeta[k] ?? OnboardingArtist(id: name, name: name, image: '');
    }
    for (final entry in _artists.entries) { list.putIfAbsent(entry.key, () => entry.value); }
    return list.values.map(_withPortrait).toList();
  }

  void _toggleArtist(OnboardingArtist artist) {
    if (_saving) return;
    final k = _key(artist.name);
    if (!_artists.containsKey(k) && _artists.length >= 10) {
      appleToast(context, 'Choose up to 10 artists.');
      return;
    }
    setState(() {
      if (_artists.containsKey(k)) { _artists.remove(k); }
      else { _artists[k] = _withPortrait(artist); }
    });
    _schedulePortraits([artist.name], priority: true);
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    final query = value.trim();
    final generation = ++_searchGeneration;
    setState(() {
      _query = query;
      _searching = query.length >= 2;
      _searchFailed = false;
      _results = const [];
    });
    if (query.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final hits = await InnerTubeService.instance.searchArtists(query, limit: 15);
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _results = [
            for (final hit in hits)
              OnboardingArtist(id: hit.id, name: hit.name, image: hit.image),
          ];
          for (final a in _results) { _artistMeta[_key(a.name)] = a; }
          _searching = false;
        });
        _schedulePortraits(_results.map((a) => a.name), priority: true);
      } catch (_) {
        if (!mounted || generation != _searchGeneration) return;
        setState(() { _searching = false; _searchFailed = true; });
      }
    });
  }

  /// Bounded, Apple-first portrait loading. No network calls from build().
  /// Search results can show their existing InnerTube image immediately.
  void _schedulePortraits(Iterable<String> names, {bool priority = false}) {
    final additions = <String>[];
    for (final name in names) {
      final key = _key(name);
      if (key.isEmpty) continue;
      if (_queuedOrRunning.add(key)) {
        additions.add(name);
      } else if (priority) {
        final queued = _portraitQueue.indexWhere((n) => _key(n) == key);
        if (queued >= 0) additions.add(_portraitQueue.removeAt(queued));
      }
    }
    if (priority) {
      _portraitQueue.insertAll(0, additions);
    } else {
      _portraitQueue.addAll(additions);
    }
    _drainPortraits();
  }

  void _drainPortraits() {
    if (!mounted) return;
    while (_runningPortraits < _maxConcurrentPortraits && _portraitQueue.isNotEmpty) {
      final name = _portraitQueue.removeAt(0);
      _runningPortraits++;
      unawaited(_resolvePortrait(name).whenComplete(() {
        _runningPortraits--;
        if (mounted) _drainPortraits();
      }));
    }
  }

  Future<void> _resolvePortrait(String name) async {
    final key = _key(name);
    // Keep identity resolution independent from the Apple artwork lookup.
    Future<void> innerTube() async {
      try {
        if (_artistMeta[key]?.id.isNotEmpty == true &&
            _artistMeta[key]!.id != name) return;
        final hit = await InnerTubeService.instance.searchArtist(name);
        if (!mounted || hit == null) return;
        final previous = _artistMeta[key];
        setState(() {
          _artistMeta[key] = OnboardingArtist(
            id: hit.browseId ?? previous?.id ?? name,
            name: name,
            image: hit.thumb ?? previous?.image ?? '',
          );
          if (_artists.containsKey(key)) {
            _artists[key] = _withPortrait(_artists[key]!);
          }
        });
      } catch (_) { /* Keep the available image or monogram. */ }
    }

    Future<void> apple() async {
      try {
        final image = ArtistService.getCachedAppleHero(name) ??
            await ArtistService.instance.fetchAppleMusicHeroBanner(name)
                .timeout(const Duration(seconds: 7));
        if (!mounted || image == null || image.isEmpty) return;
        setState(() {
          _applePortraits[key] = image;
          if (_artists.containsKey(key)) {
            _artists[key] = _withPortrait(_artists[key]!);
          }
        });
      } catch (_) { /* The InnerTube path supplies the fallback. */ }
    }

    await Future.wait([innerTube(), apple()]);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return AnimatedPadding(
      duration: _duration(context, 240),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxHeight.isFinite
              ? constraints.maxHeight : media.size.height;
          final height = math.min(available, math.min(media.size.height * .88, 730.0));
          return SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: MediaActionSurface(
                  allowAdaptive: false,
                  maxHeight: height,
                  radius: BorderRadius.circular(29),
                  child: Builder(builder: (glassContext) => SizedBox(
                    height: height,
                    child: Column(
                      children: [
                        _header(glassContext),
                        Expanded(
                          child: RepaintBoundary(
                            child: ClipRect(
                              child: AnimatedSwitcher(
                                duration: _duration(glassContext, 260),
                                reverseDuration: _duration(glassContext, 180),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                layoutBuilder: (current, previous) => Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    for (final old in previous) IgnorePointer(child: old),
                                    ?current,
                                  ],
                                ),
                                transitionBuilder: (child, animation) {
                                  final direction = _forward ? 1.0 : -1.0;
                                  return FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: Tween(
                                        begin: Offset(.045 * direction, 0),
                                        end: Offset.zero,
                                      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                                      child: child,
                                    ),
                                  );
                                },
                                child: KeyedSubtree(
                                  key: ValueKey(_step),
                                  child: _buildStep(glassContext),
                                ),
                              ),
                            ),
                          ),
                        ),
                        _footer(glassContext),
                      ],
                    ),
                  )),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext c) {
    final fg = _fg(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 9),
      child: Column(children: [
        Container(width: 34, height: 4, decoration: BoxDecoration(
          color: fg.withValues(alpha: .30), borderRadius: BorderRadius.circular(9),
        )),
        const SizedBox(height: 10),
        Row(children: [
          SizedBox(width: 44, height: 42, child: _step > 0
              ? _circleButton(c, CupertinoIcons.chevron_left, 'Back', _saving ? null : _back)
              : const SizedBox.shrink()),
          Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (int i = 0; i < 4; i++)
              AnimatedContainer(
                duration: _duration(c, 320), curve: SpringCurve(),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _step ? 29 : 20, height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  color: i == _step ? AM.rose : i < _step
                      ? AM.rose.withValues(alpha: .55) : fg.withValues(alpha: .16),
                ),
              ),
          ])),
          if (widget.isEditing)
            _circleButton(c, CupertinoIcons.xmark, 'Close',
                _saving ? null : () => Navigator.of(context).pop(false))
          else
            SizedBox(width: 44, child: Text('${_step + 1}/4',
              textAlign: TextAlign.end, style: AT.footnote.copyWith(color: fg.withValues(alpha: .65)))),
        ]),
      ]),
    );
  }

  Widget _circleButton(BuildContext c, IconData icon, String label, VoidCallback? tap) {
    final fg = _fg(c);
    return _press(c, label: label, onTap: tap, child: Container(
      width: 38, height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fg.withValues(alpha: 0.115), fg.withValues(alpha: 0.06)],
        ),
        border: Border.all(color: fg.withValues(alpha: 0.12), width: 0.7),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: fg, size: 16),
    ));
  }

  Widget _intro(BuildContext c, String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AT.title1.copyWith(fontSize: 27, color: _fg(c))),
      const SizedBox(height: 5),
      Text(subtitle, style: AT.body.copyWith(color: _fg(c).withValues(alpha: .68))),
      const SizedBox(height: 17),
    ],
  );

  Widget _buildStep(BuildContext c) {
    switch (_step) {
      case 0: return _profile(c);
      case 1: return _languageStep(c);
      case 2: return _genreStep(c);
      case 3: return _artistStep(c);
      default: return const SizedBox.shrink();
    }
  }

  ListView _list(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 3, 18, 12),
    physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: children,
  );

  Widget _label(BuildContext c, String t) => Padding(
    padding: const EdgeInsets.only(left: 9, bottom: 7),
    child: Text(t, style: AT.footnote.copyWith(color: _fg(c).withValues(alpha: .64))),
  );

  Widget _group(BuildContext c, List<Widget> rows) => Container(
    decoration: BoxDecoration(
      color: _fg(c).withValues(alpha: 0.065),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: _fg(c).withValues(alpha: 0.07), width: 0.7),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(children: [
      for (int i = 0; i < rows.length; i++) ...[
        if (i > 0) Padding(padding: const EdgeInsets.only(left: 13),
          child: Divider(height: 1, thickness: .65, color: _fg(c).withValues(alpha: .12))),
        rows[i],
      ],
    ]),
  );

  Widget _row(BuildContext c, String title, String value, VoidCallback onTap, {
    bool placeholder = false,
  }) => _press(c, label: '$title, $value', onTap: onTap, child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 52),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(children: [
        Text(title, style: AT.body.copyWith(color: _fg(c))),
        const SizedBox(width: 10),
        Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end, style: AT.body.copyWith(
            color: placeholder ? _fg(c).withValues(alpha: .58) : _fg(c).withValues(alpha: .88)))),
        const SizedBox(width: 8),
        Icon(CupertinoIcons.chevron_down, size: 13, color: _fg(c).withValues(alpha: .54)),
      ]),
    ),
  ));

  Widget _profile(BuildContext c) => _list([
    _intro(c, widget.isEditing ? 'Make it yours' : 'Welcome to Zenify',
        'A few details to personalize your music.'),
    _label(c, 'About you'),
    _group(c, [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: Row(children: [
          Text('Name', style: AT.body.copyWith(color: _fg(c))),
          const SizedBox(width: 12),
          Expanded(child: TextField(
            controller: _name,
            textAlign: TextAlign.end,
            textCapitalization: TextCapitalization.words,
            maxLength: 50,
            style: AT.body.copyWith(color: _fg(c)),
            cursorColor: AM.rose,
            decoration: InputDecoration(
              counterText: '', hintText: 'Your name',
              hintStyle: AT.body.copyWith(color: _fg(c).withValues(alpha: .5)),
              isDense: true, border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 17),
            ),
          )),
        ]),
      ),
      _row(c, 'Age', _age == null ? 'Select age' : '$_age years', _pickAge, placeholder: _age == null),
      _row(c, 'Gender', _gender ?? 'Select', _pickGender, placeholder: _gender == null),
    ]),
    const SizedBox(height: 17),
    _label(c, 'Music region'),
    _group(c, [_row(c, 'Region', '${_country.code}  ${_country.name}', _pickCountry)]),
    const SizedBox(height: 8),
    Padding(padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Text('Used to tailor local charts and recommendations.',
        style: AT.footnote.copyWith(color: _fg(c).withValues(alpha: .62)))),
  ]);

  Widget _selectionCaption(BuildContext c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(text, style: AT.footnote.copyWith(color: _fg(c).withValues(alpha: .65))),
  );

  BoxDecoration _choiceDecoration(BuildContext c, bool selected, {double radius = 15}) {
    final fg = _fg(c);
    if (radius >= 30) {
      return BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            fg.withValues(alpha: selected ? 0.16 : 0.105),
            fg.withValues(alpha: 0.055),
          ],
        ),
        border: Border.all(
          color: selected ? AM.rose.withValues(alpha: 0.48) : fg.withValues(alpha: 0.11),
          width: 0.7,
        ),
      );
    }
    return BoxDecoration(
      color: fg.withValues(alpha: selected ? 0.14 : 0.065),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: selected ? AM.rose.withValues(alpha: 0.48) : fg.withValues(alpha: 0.07),
        width: 0.7,
      ),
    );
  }

  Widget _languageStep(BuildContext c) {
    final options = UserPreferencesService.sortedLanguagesForCountry(_country.code);
    return _list([
      _intro(c, 'Music languages', 'Pick the languages you listen to.'),
      _selectionCaption(c, 'Choose 1–6 languages'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final l in options)
            AMChip(
              label: l.name,
              hint: l.nativeLabel,
              selected: _languages.contains(l.name),
              onTap: () => _toggle(_languages, l.name, 6),
            ),
        ],
      ),
    ]);
  }

  Widget _genreStep(BuildContext c) {
    final all = UserPreferencesService.sortedGenresForLanguages(_languages);
    Widget chips(Iterable<String> choices) => Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final genre in choices)
          AMChip(
            label: genre,
            selected: _genres.contains(genre),
            onTap: () => _toggle(_genres, genre, 8),
          ),
      ],
    );
    return _list([
      _intro(c, 'Genres & vibes', 'Choose the styles you love.'),
      _selectionCaption(c, 'Choose 2–8 preferences'),
      _label(c, 'Genres'),
      chips(all.where((g) => !_vibes.contains(g))),
      const SizedBox(height: 18),
      _label(c, 'Vibes'),
      chips(all.where(_vibes.contains)),
    ]);
  }

  Widget _artistStep(BuildContext c) {
    final visible = _visibleArtists;
    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(18, 3, 18, 10),
          sliver: SliverToBoxAdapter(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _intro(c, 'Favorite artists', 'Who do you love listening to?'),
              CupertinoSearchTextField(
                controller: _search, onChanged: _onSearch,
                placeholder: 'Search artists',
                style: AT.body.copyWith(color: _fg(c)),
                placeholderStyle: AT.body.copyWith(color: _fg(c).withValues(alpha: .55)),
                backgroundColor: _fg(c).withValues(alpha: .09),
                borderRadius: BorderRadius.circular(14),
                itemColor: _fg(c).withValues(alpha: .65),
                onSuffixTap: () { _search.clear(); _onSearch(''); },
              ),
              const SizedBox(height: 13),
              _selectionCaption(c, 'Choose 3–10 artists'),
              if (_artists.isNotEmpty && _query.length >= 2)
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final a in _artists.values)
                    _press(c, onTap: () => _toggleArtist(a),
                      label: 'Remove ${a.name}', child: Container(
                        decoration: _choiceDecoration(c, true, radius: 999),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(a.name, style: AT.caption.copyWith(color: _fg(c))),
                          const SizedBox(width: 5),
                          const Icon(CupertinoIcons.xmark, size: 12, color: AM.rose),
                        ]),
                      )),
                ]),
            ],
          ))),
        if (_searching)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24),
            child: Center(child: CupertinoActivityIndicator())))
        else if (_searchFailed || visible.isEmpty)
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(22),
            child: Center(child: Text(_searchFailed
                ? 'Search unavailable. Try again.' : 'No matching artists.',
                style: AT.body.copyWith(color: _fg(c).withValues(alpha: .7))))))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(15, 2, 15, 18),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: MediaQuery.textScalerOf(c).scale(14) > 20 ? 2 : 3,
                mainAxisSpacing: 11, crossAxisSpacing: 8,
                mainAxisExtent: MediaQuery.textScalerOf(c).scale(14) > 20 ? 155 : 120,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _artistTile(context, visible[i]),
                childCount: visible.length,
              ),
            ),
          ),
      ],
    );
  }

  Widget _artistTile(BuildContext c, OnboardingArtist artist) {
    final selected = _artists.containsKey(_key(artist.name));
    final primary = artist.image;
    final fallbackUrl = _artistMeta[_key(artist.name)]?.image ?? '';
    Widget monogram() => Avatar(name: artist.name, size: 72);
    Widget image(String url, {bool fallback = false}) => url.isEmpty ? monogram() :
        Image.network(url, width: 72, height: 72, fit: BoxFit.cover,
          cacheWidth: 220, gaplessPlayback: true,
          frameBuilder: (context, child, frame, synchronous) =>
              synchronous || frame != null ? child : monogram(),
          errorBuilder: (_, _, _) => !fallback && fallbackUrl.isNotEmpty &&
              fallbackUrl != url ? image(fallbackUrl, fallback: true) : monogram(),
        );
    return _press(c, selected: selected, label: artist.name, lightweight: true,
      onTap: () => _toggleArtist(artist), scale: .94,
      child: Column(children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle,
              border: Border.all(color: selected ? AM.rose : Colors.transparent, width: 2)),
            child: ClipOval(child: image(primary)),
          ),
          Positioned(right: 0, bottom: 0,
            child: AnimatedScale(scale: selected ? 1 : 0,
              duration: _duration(c, 230), curve: Curves.easeOutBack,
              child: Container(width: 22, height: 22,
                decoration: BoxDecoration(color: AM.rose, shape: BoxShape.circle,
                  border: Border.all(color: Theme.of(c).colorScheme.surface, width: 2)),
                child: const Icon(CupertinoIcons.checkmark_alt, size: 13, color: Colors.white),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Expanded(child: Text(artist.name,
          maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
          style: AT.caption.copyWith(fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? AM.rose : _fg(c)))),
      ]),
    );
  }

  Widget _footer(BuildContext c) {
    final fg = _fg(c);
    final active = _canProceed && !_saving;
    final label = _step == 3 ? (widget.isEditing ? 'Save Changes' : 'Start Listening') : 'Continue';
    return SafeArea(top: false, minimum: const EdgeInsets.fromLTRB(18, 6, 18, 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_hint.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 8),
            child: Text(_hint, textAlign: TextAlign.center,
              style: AT.footnote.copyWith(color: fg.withValues(alpha: .68)))),
        _press(c, label: label, onTap: active ? _next : null, child: Container(
          height: 48, width: double.infinity,
          decoration: BoxDecoration(
            color: fg.withValues(alpha: active ? 0.10 : 0.055),
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: _saving ? const CupertinoActivityIndicator(color: AM.rose)
              : Text(label, style: AT.headline.copyWith(
                  color: active ? AM.rose : fg.withValues(alpha: 0.36),
                  fontSize: 15, fontWeight: FontWeight.w600)),
        )),
      ]),
    );
  }
}

/// A real native-style fixed-extent wheel. Cancel does not commit an age.
/// Opening does not silently accept the initial wheel position.
class _AgePickerSheet extends StatefulWidget {
  const _AgePickerSheet({this.initialAge});
  final int? initialAge;

  @override
  State<_AgePickerSheet> createState() => _AgePickerSheetState();
}

class _AgePickerSheetState extends State<_AgePickerSheet> {
  late int? _value = widget.initialAge;
  late final FixedExtentScrollController _controller = FixedExtentScrollController(
    // Index 0 is the explicit unselected state so consent is not implicit.
    initialItem: widget.initialAge == null ? 0 : widget.initialAge! - 12,
  );

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    child: MediaActionSurface(
      allowAdaptive: false,
      radius: BorderRadius.circular(29),
      child: Builder(builder: (c) {
        final fg = _fg(c);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 34, height: 4, decoration: BoxDecoration(
            color: fg.withValues(alpha: .30), borderRadius: BorderRadius.circular(9))),
          const SizedBox(height: 12),
          Row(children: [
            _press(c, label: 'Cancel', onTap: () => Navigator.of(context).pop(),
              child: Padding(padding: const EdgeInsets.all(9),
                child: Text('Cancel', style: AT.body.copyWith(color: fg.withValues(alpha: .75))))),
            Expanded(child: Text('Select age', textAlign: TextAlign.center,
              style: AT.headline.copyWith(color: fg))),
            _press(c, label: 'Confirm age', onTap: _value == null ? null : () {
              Navigator.of(context).pop(_value);
            }, child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: BoxDecoration(
                color: fg.withValues(alpha: _value == null ? 0.055 : 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text('Done', style: AT.headline.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _value == null ? fg.withValues(alpha: .36) : AM.rose)),
            )),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: math.min(216.0, MediaQuery.sizeOf(c).height * .33),
            child: CupertinoPicker(
              scrollController: _controller, itemExtent: 43,
              diameterRatio: 1.24, squeeze: 1.1, useMagnifier: true, magnification: 1.07,
              backgroundColor: Colors.transparent,
              selectionOverlay: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: fg.withValues(alpha: .095),
                ),
              ),
              onSelectedItemChanged: (index) {
                setState(() => _value = index == 0 ? null : index + 12);
              },
              children: [
                Center(child: Text('Select age', style: AT.body.copyWith(color: fg.withValues(alpha: .6)))),
                for (int age = 13; age <= 100; age++)
                  Center(child: Text('$age years', style: AT.title2.copyWith(color: fg))),
              ],
            ),
          ),
        ]),
      );
    }),
    ),
  );
}
