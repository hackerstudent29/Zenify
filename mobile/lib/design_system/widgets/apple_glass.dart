import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/glass_engine.dart';
import '../../services/settings_service.dart';
import 'pressable_scale.dart';
import 'liquid_lens_backdrop.dart';

/// Apple Music accent (the rose-red used for the selected tab + search).
const Color kAppleRed = Color(0xFFFA2D48);

// ═════════════════════════════════════════════════════════════════════════════
//  CONFIG  — only what matters:
//    mode   : glass | solid (static grey / black / white, zero glass effects)
//    style  : 0 = frosted  …  1 = liquid   (one slider drives the whole look)
//    then blur / transparency / saturation / edge light / refraction / shadow
// ═════════════════════════════════════════════════════════════════════════════
enum GlassMode { glass, solid }

enum GlassTone { clear, dark, light }

class GlassSolids {
  static const ids = <String, (String, Color)>{
    'grey': ('Grey', Color(0xFF2C2C2E)),
    'black': ('Black', Color(0xFF0B0B0D)),
    'white': ('White', Color(0xFFF2F2F7)),
  };
}

class GlassTints {
  static const ids = <String, (String, Color?)>{
    'none': ('None', null),
    'rose': ('Rose', Color(0xFFFA2D48)),
    'orange': ('Orange', Color(0xFFFF9F0A)),
    'yellow': ('Yellow', Color(0xFFFFD60A)),
    'green': ('Green', Color(0xFF30D158)),
    'mint': ('Mint', Color(0xFF63E6E2)),
    'blue': ('Blue', Color(0xFF0A84FF)),
    'purple': ('Purple', Color(0xFFBF5AF2)),
  };
}

abstract final class ChromeForegrounds {
  static const ids = <String, (String, Color?)>{
    'auto': ('Auto', null),
    'white': ('White', Color(0xFFFFFFFF)),
    'offwhite': ('Off-White', Color(0xFFF2F2F7)),
    'silver': ('Silver', Color(0xFFC7C7CC)),
    'grey': ('Grey', Color(0xFF8E8E93)),
    'charcoal': ('Charcoal', Color(0xFF3A3A3C)),
    'black': ('Black', Color(0xFF000000)),
    'rose': ('Rose', Color(0xFFFA2D48)),
    'crimson': ('Crimson', Color(0xFFFF375F)),
    'coral': ('Coral', Color(0xFFFF6961)),
    'orange': ('Orange', Color(0xFFFF9F0A)),
    'amber': ('Amber', Color(0xFFFFB340)),
    'gold': ('Gold', Color(0xFFFFD60A)),
    'mint': ('Mint', Color(0xFF63E6E2)),
    'emerald': ('Emerald', Color(0xFF30D158)),
    'teal': ('Teal', Color(0xFF40C8E0)),
    'cyan': ('Cyan', Color(0xFF64D2FF)),
    'sky': ('Sky', Color(0xFF0D9BFA)),
    'blue': ('Blue', Color(0xFF0A84FF)),
    'indigo': ('Indigo', Color(0xFF5E5CE6)),
    'purple': ('Purple', Color(0xFFBF5AF2)),
  };
}

class LiquidGlassConfig {
  GlassMode mode = GlassMode.glass;
  String solidId = 'black';
  GlassTone tone = GlassTone.dark;
  String tintId = 'none';
  double tintStrength = .4;

  double style = .1573; // 0 frosted … 1 liquid
  double blur = 28.0; // 0..28
  double saturation = 1.0; // 1..1.65
  double opacity = .2852; // 0..1 fill amount
  double refraction = 0.0; // spatial lens distortion 0..1
  double rim = 0.0; // edge light 0..1 (0 = no edge line at all)
  double depth = 0.0; // shadow 0..1

  LiquidGlassConfig();

  factory LiquidGlassConfig.musicFrost() => LiquidGlassConfig()
    ..applyStyle(.12)
    ..tone = GlassTone.dark
    ..blur = 18
    ..opacity = .59
    ..saturation = 1.12
    ..refraction = 0
    ..rim = .12
    ..depth = .10;

  bool get isMusicFrost => sameMaterial(LiquidGlassConfig.musicFrost());

  /// Moves the whole look along frosted → liquid.
  void applyStyle(double v) {
    style = v.clamp(0.0, 1.0);
    blur = ui.lerpDouble(22, 3.5, style)!;
    saturation = ui.lerpDouble(1.04, 1.28, style)!;
    opacity = ui.lerpDouble(.24, .075, style)!;
    refraction = ui.lerpDouble(0, .86, style)!;
    rim = ui.lerpDouble(.35, .78, style)!;
  }

  bool get isSolid => mode == GlassMode.solid;
  Color get solidColor =>
      GlassSolids.ids[solidId]?.$2 ?? const Color(0xFF2C2C2E);
  Color? get tintColor => GlassTints.ids[tintId]?.$2;

  /// Low-absorption material: colour from the content remains visible.
  /// Clear is designed for the app's dark canvas; Light uses dark foreground.
  Color get glassFill {
    switch (tone) {
      case GlassTone.clear:
        return Colors.black.withValues(alpha: opacity.clamp(0.04, .55));
      case GlassTone.dark:
        return const Color(
          0xFF101014,
        ).withValues(alpha: (.20 + opacity).clamp(.24, .78));
      case GlassTone.light:
        return Colors.white.withValues(alpha: (.14 + opacity).clamp(.18, .78));
    }
  }

  bool get lightSurface =>
      isSolid ? solidId == 'white' : tone == GlassTone.light;
  Color get foreground => lightSurface ? const Color(0xFF1C1C1E) : Colors.white;

  bool get isSilkPreset =>
      !isSolid &&
      tone == GlassTone.clear &&
      tintId == 'none' &&
      (style - 0.88).abs() < 0.02 &&
      rim <= 0.35;

  String get materialName => isSolid
      ? 'Solid ${GlassSolids.ids[solidId]?.$1 ?? 'Black'}'
      : isMusicFrost
      ? 'Music Frost'
      : isSilkPreset
      ? 'Silk Glass'
      : style < .30
      ? 'Frosted'
      : style < .70
      ? 'Soft Glass'
      : 'Liquid Glass';

  // Painters compare snapshots rather than repaint on every unrelated rebuild.
  bool sameMaterial(LiquidGlassConfig other) =>
      mode == other.mode &&
      solidId == other.solidId &&
      tone == other.tone &&
      tintId == other.tintId &&
      tintStrength == other.tintStrength &&
      style == other.style &&
      blur == other.blur &&
      saturation == other.saturation &&
      opacity == other.opacity &&
      refraction == other.refraction &&
      rim == other.rim &&
      depth == other.depth;

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'solidId': solidId,
    'tone': tone.name,
    'tintId': tintId,
    'tintStrength': tintStrength,
    'style': style,
    'blur': blur,
    'saturation': saturation,
    'opacity': opacity,
    'refraction': refraction,
    'rim': rim,
    'depth': depth,
  };

  factory LiquidGlassConfig.fromJson(Map<String, dynamic> j) {
    final c = LiquidGlassConfig();
    double d(String k, double f, double lo, double hi) {
      final v = j[k];
      final n = v is num ? v.toDouble() : f;
      return n.isFinite ? n.clamp(lo, hi).toDouble() : f;
    }

    c.mode = GlassMode.values.asNameMap()[j['mode']] ?? c.mode;
    c.tone = GlassTone.values.asNameMap()[j['tone']] ?? c.tone;
    c.solidId = GlassSolids.ids.containsKey(j['solidId'])
        ? j['solidId'] as String
        : c.solidId;
    c.tintId = GlassTints.ids.containsKey(j['tintId'])
        ? j['tintId'] as String
        : c.tintId;
    c.tintStrength = d('tintStrength', c.tintStrength, 0, 1);
    c.style = d('style', c.style, 0, 1);
    c.blur = d('blur', c.blur, 0, 28);
    c.saturation = d('saturation', c.saturation, 1, 1.65);
    c.opacity = d('opacity', c.opacity, 0, 1);
    c.refraction = d('refraction', c.refraction, 0, 1);
    c.rim = d('rim', c.rim, 0, 1);
    c.depth = d('depth', c.depth, 0, 1);
    return c;
  }

  LiquidGlassConfig clone() => LiquidGlassConfig.fromJson(toJson());
}

enum MusicDockAccent {
  rose(kAppleRed, 'Rose'),
  blue(Color(0xFF0D9BFA), 'Blue');

  const MusicDockAccent(this.color, this.label);
  final Color color;
  final String label;
}

enum GlassMenuPresentation {
  auto('Auto'), floating('Floating only'), normal('Normal only');
  const GlassMenuPresentation(this.label);
  final String label;
}

class LiquidGlassController extends ChangeNotifier {
  LiquidGlassController._() {
    SettingsState.instance.onExternalSettingsLoaded = _applyCloudSettings;
    _load();
  }
  static final instance = LiquidGlassController._();
  // Keep the existing preference key; explicit user customizations survive.
  static const _key = 'liquid_glass_config_v3';
  static const _dockKey = 'zenify_reference_music_dock';
  static const _dockAccentKey = 'zenify_music_dock_accent';
  static const _fgDockKey = 'zenify_fg_dock';
  static const _fgMiniKey = 'zenify_fg_mini';
  static const _fgHeaderKey = 'zenify_fg_header';
  static const _fgDropdownKey = 'zenify_fg_dropdown';
  static const _tintDropdownKey = 'zenify_tint_dropdown';
  static const _dropdownMaterialKey = 'zenify_glass_dropdown_material';
  static const _menuKey = 'zenify_glass_menu_presentation';
  final ValueNotifier<GlassMenuPresentation> menuPresentation =
      ValueNotifier(GlassMenuPresentation.auto);
  bool _menuEdited = false;

  Future<void> setMenuPresentation(GlassMenuPresentation value) async {
    _menuEdited = true;
    menuPresentation.value = value;
    SettingsState.instance.recordExternalSetting('menuPresentation', value.name);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_menuKey, value.name);
    } catch (_) {}
  }

  final ValueNotifier<bool> musicDock = ValueNotifier(true);
  final ValueNotifier<MusicDockAccent> musicDockAccent =
      ValueNotifier(MusicDockAccent.blue);
  String dockForegroundId = 'silver';
  String miniPlayerForegroundId = 'auto';
  String headerForegroundId = 'auto';
  String dropdownForegroundId = 'auto';
  static const dropdownForegroundChoices = <String, (String, Color?)>{
    'adaptive': ('Adaptive', null),
    ...ChromeForegrounds.ids,
  };
  bool get adaptiveDropdown => dropdownForegroundId == 'adaptive';

  /// Contrast with the area behind the menu; never mutate the shared material.
  LiquidGlassConfig adaptiveDropdownConfig(double backdropLuminance) =>
      contrastingDropdownConfig(dropdownConfig, backdropLuminance);

  static LiquidGlassConfig contrastingDropdownConfig(LiquidGlassConfig base, double backdropLuminance) {
    final light = backdropLuminance < .30;
    final cfg = base.clone();
    cfg.tone = light ? GlassTone.light : GlassTone.dark;
    cfg.tintId = 'none';
    if (cfg.isSolid) {
      cfg.solidId = light ? 'white' : 'black';
    } else {
      // A translucent menu still needs a readable foreground on mixed artwork.
      cfg.opacity = math.max(cfg.opacity, .56);
    }
    return cfg;
  }
  String dropdownTintId = 'none';
  String? _dropdownOverride;
  String get dropdownMaterialId => _dropdownOverride ?? 'follow';

  static const dropdownMaterialIds = <String>{
    'follow',
    'music_frost',
    'silk',
    'liquid',
    'soft',
    'frosted',
    'black',
  };

  Color get dockForeground =>
      ChromeForegrounds.ids[dockForegroundId]?.$2 ?? c.foreground;
  Color get miniPlayerForeground =>
      ChromeForegrounds.ids[miniPlayerForegroundId]?.$2 ?? c.foreground;
  Color get headerForeground =>
      ChromeForegrounds.ids[headerForegroundId]?.$2 ?? c.foreground;
  LiquidGlassConfig get dropdownConfig => dropdownMaterialId == 'follow' || dropdownMaterialId == 'light_menu'
      ? c
      : configForPreset(dropdownMaterialId);
  Color get dropdownForeground {
    final cfg = dropdownConfig;
    return ChromeForegrounds.ids[dropdownForegroundId]?.$2 ??
        (cfg.isSolid
            ? (cfg.solidColor.computeLuminance() > .45
                  ? const Color(0xFF1C1C1E)
                  : Colors.white)
            : cfg.foreground);
  }
  Color? get dropdownTint => GlassTints.ids[dropdownTintId]?.$2;
  LiquidGlassConfig c = LiquidGlassConfig();
  Timer? _debounce;
  bool _edited = false;
  bool _dockEdited = false;
  bool _dockAccentEdited = false;

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_menuEdited) {
        final saved = p.getString(_menuKey);
        menuPresentation.value = GlassMenuPresentation.values.firstWhere(
          (v) => v.name == saved,
          orElse: () => GlassMenuPresentation.auto,
        );
      }
      if (!_dockEdited) musicDock.value = true;
      if (!_dockAccentEdited) {
        final savedAccent = p.getString(_dockAccentKey);
        musicDockAccent.value = savedAccent == 'rose'
            ? MusicDockAccent.rose
            : MusicDockAccent.blue;
      }
      final df = p.getString(_fgDockKey);
      if (df != null && ChromeForegrounds.ids.containsKey(df)) {
        dockForegroundId = df;
      }
      final mf = p.getString(_fgMiniKey);
      if (mf != null && ChromeForegrounds.ids.containsKey(mf)) {
        miniPlayerForegroundId = mf;
      }
      final hf = p.getString(_fgHeaderKey);
      if (hf != null && ChromeForegrounds.ids.containsKey(hf)) {
        headerForegroundId = hf;
      }
      final drf = p.getString(_fgDropdownKey);
      if (drf != null && dropdownForegroundChoices.containsKey(drf)) {
        dropdownForegroundId = drf;
      }
      final drt = p.getString(_tintDropdownKey);
      if (drt != null && GlassTints.ids.containsKey(drt)) {
        dropdownTintId = drt;
      }
      final drm = p.getString(_dropdownMaterialKey);
      if (drm != null && dropdownMaterialIds.contains(drm)) {
        _dropdownOverride ??= drm;
      }
      final raw = p.getString(_key);
      if (!_edited && raw != null) {
        c = LiquidGlassConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        notifyListeners();
      }
      await _syncLegacy();
    } catch (_) {}
  }

  Future<void> setMusicDock(bool value) async {
    _dockEdited = true;
    musicDock.value = value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_dockKey, musicDock.value);
    } catch (_) {}
  }

  Future<void> setMusicDockAccent(MusicDockAccent accent) async {
    _dockAccentEdited = true;
    musicDockAccent.value = accent;
    SettingsState.instance.recordExternalSetting('musicDockAccent', accent.name);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dockAccentKey, musicDockAccent.value.name);
    } catch (_) {}
  }

  Future<void> setDockForeground(String id) async {
    if (!ChromeForegrounds.ids.containsKey(id) || dockForegroundId == id) {
      return;
    }
    dockForegroundId = id;
    SettingsState.instance.recordExternalSetting('dockForegroundId', id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fgDockKey, id);
    } catch (_) {}
  }

  Future<void> setMiniPlayerForeground(String id) async {
    if (!ChromeForegrounds.ids.containsKey(id) ||
        miniPlayerForegroundId == id) {
      return;
    }
    miniPlayerForegroundId = id;
    SettingsState.instance.recordExternalSetting('miniPlayerForegroundId', id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fgMiniKey, id);
    } catch (_) {}
  }

  Future<void> setHeaderForeground(String id) async {
    if (!ChromeForegrounds.ids.containsKey(id) || headerForegroundId == id) {
      return;
    }
    headerForegroundId = id;
    SettingsState.instance.recordExternalSetting('headerForegroundId', id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fgHeaderKey, id);
    } catch (_) {}
  }

  Future<void> setDropdownForeground(String id) async {
    if (!dropdownForegroundChoices.containsKey(id) || dropdownForegroundId == id) {
      return;
    }
    dropdownForegroundId = id;
    SettingsState.instance.recordExternalSetting('dropdownForegroundId', id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fgDropdownKey, id);
    } catch (_) {}
  }

  Future<void> setDropdownTint(String id) async {
    if (!GlassTints.ids.containsKey(id) || dropdownTintId == id) {
      return;
    }
    dropdownTintId = id;
    SettingsState.instance.recordExternalSetting('dropdownTintId', id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tintDropdownKey, id);
    } catch (_) {}
  }

  Future<void> setDropdownMaterial(String id) async {
    if (!dropdownMaterialIds.contains(id) || _dropdownOverride == id) {
      return;
    }
    _dropdownOverride = id;
    SettingsState.instance.recordExternalSetting('dropdownMaterialId', id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dropdownMaterialKey, id);
    } catch (_) {}
  }

  void _applyCloudSettings(Map<String, dynamic> s) {
    bool changed = false;
    Future<SharedPreferences>? prefsFuture;
    Future<SharedPreferences> prefs() =>
        prefsFuture ??= SharedPreferences.getInstance();

    if (s['menuPresentation'] is String) {
      final name = s['menuPresentation'] as String;
      final match = GlassMenuPresentation.values.where((v) => v.name == name);
      if (match.isNotEmpty) {
        menuPresentation.value = match.first;
        unawaited(prefs().then((p) => p.setString(_menuKey, name)));
      }
    }
    if (s['musicDockAccent'] is String) {
      final name = s['musicDockAccent'] as String;
      musicDockAccent.value =
          name == 'rose' ? MusicDockAccent.rose : MusicDockAccent.blue;
      unawaited(
        prefs().then((p) => p.setString(_dockAccentKey, musicDockAccent.value.name)),
      );
    }
    if (s['dockForegroundId'] is String &&
        ChromeForegrounds.ids.containsKey(s['dockForegroundId'])) {
      dockForegroundId = s['dockForegroundId'] as String;
      unawaited(prefs().then((p) => p.setString(_fgDockKey, dockForegroundId)));
      changed = true;
    }
    if (s['miniPlayerForegroundId'] is String &&
        ChromeForegrounds.ids.containsKey(s['miniPlayerForegroundId'])) {
      miniPlayerForegroundId = s['miniPlayerForegroundId'] as String;
      unawaited(prefs().then((p) => p.setString(_fgMiniKey, miniPlayerForegroundId)));
      changed = true;
    }
    if (s['headerForegroundId'] is String &&
        ChromeForegrounds.ids.containsKey(s['headerForegroundId'])) {
      headerForegroundId = s['headerForegroundId'] as String;
      unawaited(prefs().then((p) => p.setString(_fgHeaderKey, headerForegroundId)));
      changed = true;
    }
    if (s['dropdownForegroundId'] is String &&
        dropdownForegroundChoices.containsKey(s['dropdownForegroundId'])) {
      dropdownForegroundId = s['dropdownForegroundId'] as String;
      unawaited(prefs().then((p) => p.setString(_fgDropdownKey, dropdownForegroundId)));
      changed = true;
    }
    if (s['dropdownTintId'] is String &&
        GlassTints.ids.containsKey(s['dropdownTintId'])) {
      dropdownTintId = s['dropdownTintId'] as String;
      unawaited(prefs().then((p) => p.setString(_tintDropdownKey, dropdownTintId)));
      changed = true;
    }
    if (s['dropdownMaterialId'] is String &&
        dropdownMaterialIds.contains(s['dropdownMaterialId'])) {
      _dropdownOverride = s['dropdownMaterialId'] as String;
      unawaited(
        prefs().then((p) => p.setString(_dropdownMaterialKey, dropdownMaterialId)),
      );
      changed = true;
    }
    if (s['liquidGlassConfig'] is Map) {
      try {
        c = LiquidGlassConfig.fromJson(
          Map<String, dynamic>.from(s['liquidGlassConfig'] as Map),
        );
        unawaited(prefs().then((p) => p.setString(_key, jsonEncode(c.toJson()))));
        unawaited(_syncLegacy());
        changed = true;
      } catch (_) {}
    }
    if (changed) notifyListeners();
  }

  void _save() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 260), () async {
      try {
        final json = c.toJson();
        SettingsState.instance.recordExternalSetting('liquidGlassConfig', json);
        final p = await SharedPreferences.getInstance();
        await p.setString(_key, jsonEncode(json));
        await _syncLegacy();
      } catch (_) {}
    });
  }

  // Older surfaces/settings still consume GlassEngine. Mirror once after
  // the gesture settles, not on every slider tick.
  Future<void> _syncLegacy() async {
    final legacy = GlassEngine.instance;
    await legacy.ensureLoaded();
    final v = c;
    final base = v.isSolid
        ? v.solidId
        : v.tone == GlassTone.light
        ? 'white'
        : 'default';
    const tintMap = {
      'rose': 'rose',
      'orange': 'amber',
      'yellow': 'amber',
      'green': 'emerald',
      'mint': 'ocean',
      'blue': 'ocean',
      'purple': 'violet',
    };
    legacy.setConfig(
      GlassConfig(
        preset: v.isSolid
            ? v.solidId
            : v.isSilkPreset
            ? 'silk'
            : v.style < .30
            ? 'frosted'
            : 'liquid',
        fluidity: v.isSolid ? 0 : (1 - v.opacity).clamp(0.05, 1.0),
        blur: v.isSolid ? 0 : v.blur,
        depth: v.depth,
        base: base,
        tint: tintMap[v.tintId] ?? 'none',
        tintStrength: v.tintStrength * .35,
        rim: !v.isSolid && v.rim > .01,
        rimStrength: v.rim,
        prism: 0,
        motion: GlassMotion.still,
      ),
    );
  }

  void edit(void Function(LiquidGlassConfig c) f) {
    final next = c.clone();
    f(next);
    if (next.sameMaterial(c)) return;
    _edited = true;
    c = next;
    notifyListeners();
    _save();
  }

  void setStyle(double v) => edit((c) => c.applyStyle(v));

  static LiquidGlassConfig configForPreset(String id) {
    final n = id == 'music_frost'
        ? LiquidGlassConfig.musicFrost()
        : LiquidGlassConfig();
    switch (id) {
      case 'music_frost':
        break;
      case 'silk':
        n.mode = GlassMode.glass;
        n.solidId = 'black';
        n.tone = GlassTone.clear;
        n.tintId = 'none';
        n.tintStrength = 0.4;
        n.applyStyle(0.88);
        n.rim = 0.25;
        n.depth = 0.22;
        break;
      case 'frosted':
        n.applyStyle(.12);
        break;
      case 'soft':
        n.applyStyle(.52);
        break;
      case 'clear':
        n.applyStyle(1);
        break;
      case 'dark':
        n.applyStyle(.88);
        n.tone = GlassTone.dark;
        break;
      case 'light':
        n.applyStyle(.88);
        n.tone = GlassTone.light;
        break;
      case 'black':
      case 'grey':
      case 'white':
        n.mode = GlassMode.solid;
        n.solidId = id;
        break;
      default:
        n.applyStyle(.88);
        break;
    }
    return n;
  }

  void preset(String id) {
    _edited = true;
    c = configForPreset(id);
    notifyListeners();
    _save();
  }

  void reset() {
    unawaited(setDockForeground('silver'));
    unawaited(setMiniPlayerForeground('auto'));
    unawaited(setHeaderForeground('auto'));
    unawaited(setDropdownForeground('auto'));
    unawaited(setDropdownTint('none'));
    unawaited(setDropdownMaterial('follow'));
    unawaited(setMenuPresentation(GlassMenuPresentation.auto));
    unawaited(setMusicDockAccent(MusicDockAccent.blue));
    _edited = true;
    c = LiquidGlassConfig();
    notifyListeners();
    _save();
  }
}

void lgHaptic({bool tick = false, int level = 1}) {
  if (!SettingsState.instance.hapticsEnabled) return;
  if (tick) {
    HapticFeedback.selectionClick();
    return;
  }
  switch (level) {
    case 0:
      HapticFeedback.selectionClick();
    case 2:
      HapticFeedback.mediumImpact();
    default:
      HapticFeedback.lightImpact();
  }
}

// ═════════════════════════════════════════════════════════════════════════════
//  RENDERER
//  glass : backdrop blur + saturation boost, soft fill, sheen, inner lens glow,
//          ONE thin specular edge (strength 0 = no edge at all).
//  solid : flat color. No blur, no rim, no sheen.
// ═════════════════════════════════════════════════════════════════════════════
/// Width-based proportions sampled from the recorded floating chrome.
abstract final class MusicChromeMetrics {
  static double side(double width) => (width * .047).clamp(14.0, 24.0).toDouble();
  static double dockHeight(double width) => (width * .147).clamp(48.0, 66.0).toDouble();
  static double miniHeight(double width) => (width * .114).clamp(42.0, 50.0).toDouble();
  static double stackGap(double width) => (width * .017).clamp(5.0, 8.0).toDouble();
  static const double bottomGap = 5;
}

class _MusicChromeSurface extends StatelessWidget {
  const _MusicChromeSurface({required this.radius, required this.child});

  static final _chromeBlur = ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18);

  final BorderRadius radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = SettingsState.instance.glassEffects;
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: glass ? const Color(0xCC29292C) : const Color(0xFF222224),
        borderRadius: radius,
        border: Border.all(color: const Color(0x0DFFFFFF), width: .6),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: radius,
      child: glass
          ? BackdropFilter(
              filter: _chromeBlur,
              child: surface,
            )
          : surface,
    );
  }
}

class LiquidGlass extends StatefulWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.radius = 20,
    this.borderRadius,
    this.config,
    this.tintColor,
    this.shadow = true,
    this.onTap,
    this.interactive = true,
    this.musicChrome = false,
  });

  final Widget child;
  final double radius;
  final BorderRadius? borderRadius;
  final LiquidGlassConfig? config;
  final Color? tintColor;
  final bool shadow;
  final VoidCallback? onTap;
  final bool interactive;
  final bool musicChrome;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  AnimationController get _press => _controller ??= AnimationController.unbounded(vsync:this);

  @override
  void didUpdateWidget(covariant LiquidGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interactive && !widget.interactive) {
      _controller?.stop();
      _controller?.value = 0;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _to(double v) {
    if (MediaQuery.disableAnimationsOf(context) ||
        SettingsState.instance.reduceMotion) {
      _press.value = 0;
      return;
    }
    _press.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 420, damping: 38),
        _press.value,
        v,
        _press.velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (widget.config == null) LiquidGlassController.instance,
        if (widget.musicChrome) LiquidGlassController.instance.musicDock,
        SettingsState.instance,
      ]),
      builder: (context, _) {
        var c = widget.config ?? LiquidGlassController.instance.c;
        if (!SettingsState.instance.glassEffects && !c.isSolid) {
          final light = c.lightSurface;
          c = c.clone()
            ..mode = GlassMode.solid
            ..solidId = light ? 'white' : 'black';
        }
        final br = widget.borderRadius ?? BorderRadius.circular(widget.radius);

        Widget body;
        if (widget.musicChrome && LiquidGlassController.instance.musicDock.value) {
          body = _MusicChromeSurface(radius: br, child: widget.child);
        } else if (c.isSolid) {
          body = CustomPaint(
            painter: widget.shadow ? _ShadowPainter(c, br) : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: widget.tintColor ?? c.solidColor,
                borderRadius: br,
              ),
              child: widget.child,
            ),
          );
        } else {
          body = CustomPaint(
            painter: widget.shadow ? _ShadowPainter(c, br) : null,
            child: ClipRRect(
              borderRadius: br,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Positioned.fill(child: _Backdrop(c)),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _BodyPainter(c, br, widget.tintColor),
                      ),
                    ),
                  ),
                  widget.child,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _EdgePainter(c, br)),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Passive glass has no press gesture. Keep its exact paint stack
        // without a ticker, listener or identity transform around the surface.
        if (!widget.interactive) return body;
        final out = AnimatedBuilder(
          animation: _press,
          child: body,
          builder: (_, ch) {
            final s = 1 - .022 * _press.value.clamp(0.0, 1.0);
            return Transform.scale(scale: s, child: ch);
          },
        );

        return Listener(
            onPointerDown: (_) => _to(1),
            onPointerUp: (_) => _to(0),
            onPointerCancel: (_) => _to(0),
            child: widget.onTap == null
                ? out
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      lgHaptic();
                      widget.onTap!();
                    },
                    child: out,
                  ),
          );
      },
    );
  }
}

/// One clipped backdrop pass. ColorFilter implements ImageFilter on modern
/// Flutter, so the colour transform is applied to the backdrop, not the icons.
class _Backdrop extends StatelessWidget {
  const _Backdrop(this.c);
  static ({double sigma, double sat, ui.ImageFilter filter})? _last;
  final LiquidGlassConfig c;

  @override
  Widget build(BuildContext context) {
    final sigma = c.blur.clamp(0.0, 28.0).toDouble();
    final sat = c.saturation.clamp(1.0, 2.0).toDouble();
    if (sigma < .1 && (sat - 1).abs() < .01) return const SizedBox.expand();
    final last = _last;
    if (last != null && last.sigma == sigma && last.sat == sat) {
      return BackdropFilter(filter: last.filter, child: const SizedBox.expand());
    }
    final ui.ImageFilter? blur = sigma >= .1
        ? ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.clamp,
          )
        : null;
    final inv = 1 - sat;
    final r = .2126 * inv, g = .7152 * inv, b = .0722 * inv;
    final ui.ColorFilter? color = (sat - 1).abs() < .01
        ? null
        : ui.ColorFilter.matrix([
            r + sat,
            g,
            b,
            0,
            0,
            r,
            g + sat,
            b,
            0,
            0,
            r,
            g,
            b + sat,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
          ]);
    final ui.ImageFilter filter = blur == null
        ? color!
        : color == null
        ? blur
        : ui.ImageFilter.compose(outer: color, inner: blur);
    _last = (sigma: sigma, sat: sat, filter: filter);
    return BackdropFilter(filter: filter, child: const SizedBox.expand());
  }
}

class _ShadowPainter extends CustomPainter {
  _ShadowPainter(this.c, this.br);
  final LiquidGlassConfig c;
  final BorderRadius br;

  @override
  void paint(Canvas canvas, Size s) {
    if (c.depth < .01 || s.isEmpty) return;
    final rr = br.toRRect(Offset.zero & s);
    // Difference clipping avoids darkening the transmitted backdrop.
    canvas.save();
    canvas.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect((Offset.zero & s).inflate(30)),
        Path()..addRRect(rr),
      ),
    );
    canvas.drawRRect(
      rr.shift(Offset(0, 2 + 4 * c.depth)),
      Paint()
        ..color = Colors.black.withValues(alpha: .20 * c.depth)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 + 7 * c.depth),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShadowPainter o) =>
      o.br != br || o.c.depth != c.depth;
}

class _BodyPainter extends CustomPainter {
  _BodyPainter(this.c, this.br, this.tintOverride);
  final LiquidGlassConfig c;
  final BorderRadius br;
  final Color? tintOverride;

  @override
  void paint(Canvas canvas, Size s) {
    if (s.isEmpty) return;
    final rect = Offset.zero & s;
    canvas.drawRect(rect, Paint()..color = c.glassFill);
    // Existing callers may supply an opaque colour. Treat it as a subtle tint
    // instead of replacing the glass body and blocking the actual backdrop.
    final t = tintOverride ?? c.tintColor;
    if (t != null) {
      final amount = tintOverride != null
          ? (t.a * .20).clamp(0.0, .20)
          : c.tintStrength * .22;
      canvas.drawRect(rect, Paint()..color = t.withValues(alpha: amount));
    }
    // Subtle vertical absorption, no large white gradient or painted bloom.
    if (c.depth > .01) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: .045 * c.depth),
              Colors.transparent,
              Colors.black.withValues(alpha: .065 * c.depth),
            ],
            stops: const [0, .48, 1],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BodyPainter o) =>
      !o.c.sameMaterial(c) || o.br != br || o.tintOverride != tintOverride;
}

/// Directional specular edge; spatial refraction is rendered separately.
class _EdgePainter extends CustomPainter {
  _EdgePainter(this.c, this.br);
  final LiquidGlassConfig c;
  final BorderRadius br;

  @override
  void paint(Canvas canvas, Size s) {
    if (s.isEmpty || c.rim < .01 || s.shortestSide < 5) return;
    final rect = Offset.zero & s;
    final edge = br.toRRect(rect).deflate(.55);
    final a = c.rim;
    if (c.refraction > .01) {
      final thick = .7 + 1.3 * c.refraction;
      canvas.drawRRect(
        edge.deflate(thick * .6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thick
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: .19 * a * c.refraction),
              Colors.transparent,
              Colors.black.withValues(alpha: .16 * a * c.refraction),
              Colors.white.withValues(alpha: .13 * a * c.refraction),
            ],
            stops: const [0, .35, .64, 1],
          ).createShader(rect),
      );
    }
    // Continuous base rim so pills never look like broken lines on dark backgrounds.
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7
        ..color = Colors.white.withValues(alpha: .18 * a),
    );
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: .65 * a),
            Colors.white.withValues(alpha: .20 * a),
            Colors.white.withValues(alpha: .14 * a),
            Colors.white.withValues(alpha: .48 * a),
          ],
          stops: const [0, .30, .70, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _EdgePainter o) =>
      o.br != br || o.c.rim != c.rim || o.c.refraction != c.refraction;
}

// ═════════════════════════════════════════════════════════════════════════════
//  APPLE GLASS  — wrapper used all over the app. Same API as before.
// ═════════════════════════════════════════════════════════════════════════════
class AppleGlass extends StatelessWidget {
  const AppleGlass({
    super.key,
    required this.borderRadius,
    this.child,
    this.blur = 5, // kept for call-site compat, ignored
    this.saturation = 1.7, // kept for call-site compat, ignored
    this.tint,
    this.shadow = true,
    this.overrideFluidity,
    this.overrideBaseColor,
    this.overrideBlur,
    this.overrideSpecularRim,
    this.overrideConfig,
    this.rimScale = 1.0,
    this.interactive = false,
    this.musicChrome = false,
    this.onTap,
  });

  final BorderRadius borderRadius;
  final Widget? child;
  final double blur;
  final double saturation;
  final Color? tint;
  final bool shadow;
  final double? overrideFluidity;
  final String? overrideBaseColor;
  final double? overrideBlur;
  final bool? overrideSpecularRim;
  final LiquidGlassConfig? overrideConfig;
  final double rimScale;
  final bool interactive;
  final bool musicChrome;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LiquidGlassController.instance,
      builder: (context, _) {
        var c = overrideConfig ?? LiquidGlassController.instance.c;
        if (overrideBlur != null ||
            overrideSpecularRim == false ||
            overrideFluidity != null ||
            overrideBaseColor != null ||
            rimScale != 1.0) {
          c = c.clone();
          if (overrideFluidity != null && !c.isSolid)
            c.applyStyle(overrideFluidity!);
          if (overrideBaseColor != null) {
            final base = overrideBaseColor!;
            if (c.isSolid && GlassSolids.ids.containsKey(base))
              c.solidId = base;
            if (!c.isSolid && base == 'white') c.tone = GlassTone.light;
            if (!c.isSolid && base == 'black') c.tone = GlassTone.dark;
          }
          if (overrideBlur != null) c.blur = overrideBlur!.clamp(0.0, 28.0);
          if (overrideSpecularRim == false) {
            c.rim = 0;
          } else if (rimScale != 1.0) {
            c.rim = (c.rim * rimScale).clamp(0.0, 1.0);
          }
        }
        final neutral =
            tint == null ||
            tint == const Color(0x0F101014) ||
            tint == const Color(0x26121216) ||
            tint == const Color(0x30121216);
        return LiquidGlass(
          borderRadius: borderRadius,
          config: c,
          tintColor: neutral ? null : tint,
          shadow: shadow,
          interactive: interactive,
          musicChrome: musicChrome,
          onTap: onTap,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
//  DRAGGABLE GLASS DOCK — one gesture engine for Classic and Music Glass.
//  Geometry remains coupled to the existing PlayerShell compact morph.
// ═════════════════════════════════════════════════════════════════════════════
class AppleDock extends StatefulWidget {
  const AppleDock({
    super.key,
    required this.index,
    required this.onSelect,
    this.height = 54,
    this.searchExpanded = false,
    this.onSearchTap,
    this.onBack,
    this.dockProgress = 1,
    this.onRestoreDockTap,
    this.onExploreTap,
    this.unified = false,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final double height, dockProgress;
  final bool searchExpanded, unified;
  final VoidCallback? onSearchTap, onBack, onRestoreDockTap, onExploreTap;
  @override
  State<AppleDock> createState() => _AppleDockState();
}

class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
  static const _labels = ['Home', 'New', 'Radio', 'Library', 'Search'];
  static const _inset = 4.0;
  static const _settle = SpringDescription(
    mass: 1,
    stiffness: 440,
    damping: 39,
  );
  static const _lift = SpringDescription(mass: 1, stiffness: 360, damping: 36);
  int get _count => widget.unified ? 5 : 4;
  bool get _hasSelection => widget.index >= 0 && widget.index < _count;
  bool get _reduce =>
      SettingsState.instance.reduceMotion ||
      MediaQuery.disableAnimationsOf(context);
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.index.clamp(0, _count - 1).toDouble(),
  );
  late final AnimationController _visible = AnimationController.unbounded(
    vsync: this,
    value: _hasSelection ? 1 : 0,
  );
  late final AnimationController _raised = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _expandSearch = AnimationController.unbounded(
    vsync: this,
    value: !widget.unified && widget.searchExpanded ? 1 : 0,
  );
  late final Listenable _selectionMotion = Listenable.merge([
    _position,
    _visible,
    _raised,
    LiquidGlassController.instance,
    SettingsState.instance,
  ]);
  double _itemWidth = 1;
  bool _dragging = false;
  int _near = -1;
  int? _targetIndex;

  void _spring(
    AnimationController controller,
    double target, {
    double? velocity,
    SpringDescription spring = _settle,
  }) {
    if (_reduce) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        velocity ?? controller.velocity,
      ),
    );
  }

  void _settleTo(int index, {double? velocity}) {
    _targetIndex = index;
    _spring(
      _position,
      index.clamp(0, _count - 1).toDouble(),
      velocity: velocity,
    );
    _spring(_visible, index < _count ? 1 : 0, spring: _lift);
    _spring(_raised, 0, spring: _lift);
  }

  @override
  void didUpdateWidget(covariant AppleDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unified != widget.unified ||
        oldWidget.searchExpanded != widget.searchExpanded) {
      _spring(_expandSearch, !widget.unified && widget.searchExpanded ? 1 : 0);
    }
    if (widget.dockProgress < .93 && oldWidget.dockProgress >= .93) {
      _dragging = false;
      _settleTo(widget.index);
    } else if (oldWidget.unified != widget.unified ||
        (oldWidget.index != widget.index &&
            !_dragging &&
            _targetIndex != widget.index)) {
      _settleTo(widget.index);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _visible.dispose();
    _raised.dispose();
    _expandSearch.dispose();
    super.dispose();
  }

  double _finger(double x) => ((x - _inset) / _itemWidth - .5)
      .clamp(0.0, (_count - 1).toDouble())
      .toDouble();
  int _index(double x) =>
      ((x - _inset) / _itemWidth).floor().clamp(0, _count - 1);
  void _tap(int i) {
    if (i != widget.index) HapticFeedback.selectionClick();
    _settleTo(i);
    widget.onSelect(i); // Existing same-tab and Search behaviour is preserved.
  }

  void _start(DragStartDetails d) {
    _dragging = true;
    _targetIndex = null;
    _position.stop();
    _near = _index(d.localPosition.dx);
    _position.value = _finger(d.localPosition.dx);
    _spring(_visible, 1, spring: _lift);
    _spring(_raised, 1, spring: _lift);
    HapticFeedback.selectionClick();
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    // Direct gesture tracking, no animation restart on every pointer event.
    _position.value = _finger(d.localPosition.dx);
    final next = _position.value.round().clamp(0, _count - 1);
    if (next != _near) {
      _near = next;
      HapticFeedback.selectionClick();
    }
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = (d.velocity.pixelsPerSecond.dx / _itemWidth)
        .clamp(-8.0, 8.0)
        .toDouble();
    final target = (_position.value + v * .065).round().clamp(0, _count - 1);
    _settleTo(target, velocity: v);
    if (target != widget.index) widget.onSelect(target);
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    _settleTo(widget.index);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: LayoutBuilder(
      builder: (context, bounds) {
        final h = widget.height;
        final dp = widget.dockProgress.clamp(0.0, 1.0).toDouble();
        final total = bounds.maxWidth;
        if (total < h * 2 + 8) return const SizedBox.shrink();
        final fullPill = widget.unified ? total : total - h - 8;
        return AnimatedBuilder(
          animation: _expandSearch,
          builder: (_, _) {
            final rawE = widget.unified
                ? 0.0
                : _expandSearch.value.clamp(0.0, 1.0).toDouble();
            final e = rawE * dp;
            final pillW = ui.lerpDouble(ui.lerpDouble(h, fullPill, dp)!, h, e)!;
            final searchW = widget.unified
                ? h
                : (e > .01 ? total - pillW - 8 : h);
            final searchAlpha = widget.unified
                ? (1 - dp * 1.6).clamp(0.0, 1.0).toDouble()
                : 1.0;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  right: 0,
                  top: 0,
                  width: searchW,
                  height: h,
                  child: IgnorePointer(
                    ignoring: searchAlpha < .65,
                    child: ExcludeSemantics(
                      excluding: searchAlpha < .65,
                      child: Opacity(
                        opacity: searchAlpha,
                        child: _search(h, e),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  width: pillW,
                  height: h,
                  child: _pill(h, fullPill, dp, e, rawE),
                ),
              ],
            );
          },
        );
      },
    ),
  );

  Widget _pill(double h, double fullW, double dp, double e, double rawE) {
    final fullyOpen = dp >= .999 && rawE <= .001;
    final tabsAlpha = (dp * (1 - rawE * 1.8)).clamp(0.0, 1.0).toDouble();
    // Keep the base glass clipped, but not the raised selection lens. This
    // permits the optical capsule to float above/below the dock during a drag.
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        AppleGlass(
          borderRadius: BorderRadius.circular(h / 2),
          rimScale: 0.42,
          interactive: false,
          child: const SizedBox.expand(),
        ),
        if (dp > .05 && rawE < .95)
          IgnorePointer(
            ignoring: dp < .93 || rawE > .02,
            child: ExcludeSemantics(
              excluding: dp < .93 || rawE > .02,
              child: fullyOpen
                  ? _tabs(h)
                  : ClipRect(
                      child: Opacity(
                        opacity: tabsAlpha,
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: fullW,
                          maxWidth: fullW,
                          child: SizedBox(
                            width: fullW,
                            height: h,
                            child: _tabs(h),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        if (dp < .95)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: dp >= .6,
              child: ExcludeSemantics(
                excluding: dp >= .6,
                child: Opacity(
                  opacity: (1 - dp * 1.8).clamp(0.0, 1.0).toDouble(),
                  child: Semantics(
                    button: true,
                    label: 'Restore navigation dock',
                    child: PressableScale(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        (widget.onRestoreDockTap ?? widget.onExploreTap)
                            ?.call();
                      },
                      child: const Center(
                        child: _DockGlyph(4, size: 24, color: kAppleRed),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (e > .02)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: dp < .6 || e < .5,
              child: Opacity(
                opacity: (((e - .45) / .55) * dp).clamp(0.0, 1.0).toDouble(),
                child: PressableScale(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onBack?.call();
                  },
                  child: Center(
                    child: Icon(
                      CupertinoIcons.chevron_back,
                      size: 24,
                      color: LiquidGlassController.instance.c.foreground,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _tabs(double h) => LayoutBuilder(
    builder: (_, box) {
      final width = (box.maxWidth - 2 * _inset)
          .clamp(1.0, double.infinity)
          .toDouble();
      _itemWidth = width / _count;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTapDown: (d) {
          if (_index(d.localPosition.dx) == widget.index)
            _spring(_raised, 1, spring: _lift);
        },
        onTapCancel: () {
          if (!_dragging) _spring(_raised, 0, spring: _lift);
        },
        onTapUp: (d) => _tap(_index(d.localPosition.dx)),
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: _update,
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: _cancel,
        child: AnimatedBuilder(
          animation: _selectionMotion,
          builder: (_, _) {
            final c = LiquidGlassController.instance.c;
            final fg = c.foreground;
            final pos = _position.value
                .clamp(0.0, (_count - 1).toDouble())
                .toDouble();
            final vis = _visible.value.clamp(0.0, 1.0).toDouble();
            final lift = _raised.value.clamp(0.0, 1.0).toDouble();
            final optical = !c.isSolid && SettingsState.instance.glassEffects;
            final w = _itemWidth;
            final center = _inset + (pos + .5) * w;
            final lensW = w * (1 + .24 * lift);
            final lensH = h - 2 * _inset + 17 * lift;
            final lensRadius = BorderRadius.circular(lensH / 2);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (vis > .005)
                  Positioned(
                    left: center - lensW / 2,
                    top: (h - lensH) / 2,
                    width: lensW,
                    height: lensH,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: lensRadius,
                          color: fg.withValues(
                            alpha: (.105 + .025 * lift) * vis,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _inset),
                    child: Row(
                      children: [
                        for (var i = 0; i < _count; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: widget.index == i,
                              label: _labels[i],
                              onTap: () => _tap(i),
                              child: ExcludeSemantics(
                                child: _item(i, pos, vis, fg),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // Sample what has ALREADY been painted: the dock and neighbouring
                // icons. Only the transient lifted lens uses a second backdrop pass.
                // A sharp centre and restrained diffusion preserve label legibility.
                if (vis > .005 && lift > .015 && optical && c.refraction > .015)
                  Positioned(
                    left: center - lensW / 2,
                    top: (h - lensH) / 2,
                    width: lensW,
                    height: lensH,
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: lensRadius,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            LiquidLensBackdrop(
                              borderRadius: lensRadius,
                              strength: c.refraction * lift,
                              diffusion: math.min(c.blur, 1.3) * lift,
                              saturation: c.saturation,
                              fallback: const SizedBox.expand(),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: lensRadius,
                                color: fg.withValues(alpha: .022 * lift),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (vis > .005 && optical && c.rim > .005)
                  Positioned(
                    left: center - lensW / 2,
                    top: (h - lensH) / 2,
                    width: lensW,
                    height: lensH,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _DockLensRim(vis * c.rim, lift, c.refraction),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      );
    },
  );

  Widget _item(int i, double pos, double vis, Color fg) {
    final proximity = (1 - (pos - i).abs()).clamp(0.0, 1.0).toDouble() * vis;
    final baseFg = LiquidGlassController.instance.dockForeground;
    final color = Color.lerp(baseFg.withValues(alpha: .91), kAppleRed, proximity)!;
    final iconSize = (widget.height * .56).clamp(26.0, 32.0).toDouble();
    final primaryIconSize = (widget.height * .58).clamp(28.0, 34.0).toDouble();
    final labelSize = (widget.height * .175).clamp(9.0, 10.5).toDouble();
    final labelGap = (widget.height * .045).clamp(2.0, 3.0).toDouble();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox.square(
          dimension: primaryIconSize,
          child: Center(
            child: _DockGlyph(
              i,
              size: i == 3 ? primaryIconSize : iconSize,
              color: color,
            ),
          ),
        ),
        SizedBox(height: labelGap),
        Flexible(
          child: Text(
            _labels[i],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro',
              fontSize: labelSize,
              height: 1.1,
              letterSpacing: -0.1,
              fontWeight: proximity > .5 ? FontWeight.w500 : FontWeight.w400,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _search(double h, double e) => Semantics(
    button: true,
    label: 'Search',
    selected: widget.index == 4,
    child: PressableScale(
      onTap: () {
        HapticFeedback.selectionClick();
        widget.searchExpanded && !widget.unified
            ? widget.onSearchTap?.call()
            : widget.onSelect(4);
      },
      child: AppleGlass(
        borderRadius: BorderRadius.circular(h / 2),
        rimScale: 0.42,
        interactive: false,
        child: ListenableBuilder(
          listenable: LiquidGlassController.instance,
          builder: (_, _) {
            final fg = LiquidGlassController.instance.c.foreground;
            final color = widget.index == 4 || widget.searchExpanded
                ? kAppleRed
                : fg;
            return SizedBox(
              height: h,
              child: Padding(
                padding: EdgeInsets.only(left: 20 * e),
                child: Align(
                  alignment: Alignment(-e, 0),
                  child: ClipRect(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _DockGlyph(
                          4,
                          size: ui.lerpDouble(26, 20, e)!,
                          color: color,
                        ),
                        if (e > .25) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Opacity(
                              opacity: ((e - .4) / .6)
                                  .clamp(0.0, 1.0)
                                  .toDouble(),
                              child: Text(
                                'Search songs, artists, albums',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.clip,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: fg.withValues(alpha: .65),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// A thin optical contour. The tiny spectral streak is limited to the raised
/// lens, not a rainbow outline around every glass surface.
class _DockLensRim extends CustomPainter {
  const _DockLensRim(this.opacity, this.lift, this.refraction);
  final double opacity, lift, refraction;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(
      rect.deflate(.55),
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .85 + .35 * lift
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: .85 * opacity),
            Colors.white.withValues(alpha: .12 * opacity),
            Colors.white.withValues(alpha: .46 * opacity),
            Colors.white.withValues(alpha: .72 * opacity),
          ],
          stops: const [0, .37, .68, 1],
        ).createShader(rect),
    );
    final prism = opacity * lift * refraction * .45;
    if (prism < .005) return;
    // A short refractive glint along the upper and lower inner curved rim.
    canvas.save();
    canvas.clipRRect(rr);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          const Color(0xFFB7E7FF).withValues(alpha: prism),
          const Color(0xFFFFCE91).withValues(alpha: prism),
          const Color(0xFFB1A4FF).withValues(alpha: prism * .8),
          Colors.transparent,
        ],
      ).createShader(rect);
    final x = size.width * .20, right = size.width * .80;
    canvas.drawPath(
      Path()
        ..moveTo(x, 3)
        ..quadraticBezierTo(size.width / 2, .2, right, 3),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(x, size.height - 3)
        ..quadraticBezierTo(
          size.width / 2,
          size.height - .2,
          right,
          size.height - 3,
        ),
      p,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DockLensRim old) =>
      old.opacity != opacity ||
      old.lift != lift ||
      old.refraction != refraction;
}

/// Base class: paints on a 24x24 grid and scales to [size].
abstract class _GridIcon extends StatelessWidget {
  const _GridIcon({super.key, this.size = 28, this.color = Colors.white});
  final double size;
  final Color color;

  void paintIcon(Canvas canvas, Paint paint);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GridPainter(paintIcon, color)),
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.draw, this.color);
  final void Function(Canvas, Paint) draw;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    draw(canvas, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) =>
      old.color != color || old.draw != draw;
}

/// Home icon: pentagon house silhouette with bottom door notch.
class HomeIcon extends _GridIcon {
  const HomeIcon({super.key, super.size, super.color});

  Path _roundedPoly(List<Offset> pts, List<double> radii) {
    final path = Path();
    final n = pts.length;
    for (var i = 0; i < n; i++) {
      final v = pts[i];
      final a = pts[(i - 1 + n) % n];
      final b = pts[(i + 1) % n];
      final u = (a - v) / (a - v).distance;
      final w = (b - v) / (b - v).distance;
      final r = radii[i];
      final theta = math.acos(u.dx * w.dx + u.dy * w.dy);
      final d = r / math.tan(theta / 2);
      final p1 = v + u * d;
      final p2 = v + w * d;
      if (i == 0) {
        path.moveTo(p1.dx, p1.dy);
      } else {
        path.lineTo(p1.dx, p1.dy);
      }
      path.arcToPoint(p2, radius: Radius.circular(r), clockwise: true);
    }
    path.close();
    return path;
  }

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    const left = 3.07, right = 20.93, bottom = 22.80;
    const eave = 11.73, apex = 4.37;

    final house = _roundedPoly(
      const [
        Offset(left, eave),
        Offset(12, apex),
        Offset(right, eave),
        Offset(right, bottom),
        Offset(left, bottom),
      ],
      const [0.57, 0.80, 0.57, 1.15, 1.15],
    );

    final door = Path()
      ..addRRect(RRect.fromLTRBAndCorners(9.33, 15.87, 14.68, 24.00,
          topLeft: const Radius.circular(0.40),
          topRight: const Radius.circular(0.40)));

    canvas.drawPath(Path.combine(PathOperation.difference, house, door), paint);
  }
}

/// New icon: four equal rounded squares in a 2x2 grid.
class NewIcon extends _GridIcon {
  const NewIcon({super.key, super.size, super.color});

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    const s = 7.5;
    const r = Radius.circular(1.67);
    for (final x in [3.80, 12.70]) {
      for (final y in [5.15, 14.10]) {
        canvas.drawRRect(RRect.fromLTRBR(x, y, x + s, y + s, r), paint);
      }
    }
  }
}

/// Radio icon: centre dot + three round-capped arcs per side.
class RadioIcon extends _GridIcon {
  const RadioIcon({super.key, super.size, super.color});

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    const c = Offset(12, 13.149);
    canvas.drawCircle(c, 1.577, paint);

    final stroke = Paint()
      ..color = paint.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.618
      ..strokeCap = StrokeCap.round;

    const half = 45.7 * math.pi / 180;
    for (final r in const [4.204, 7.399, 10.662]) {
      final rect = Rect.fromCircle(center: c, radius: r);
      canvas.drawArc(rect, -half, 2 * half, false, stroke);
      canvas.drawArc(rect, math.pi - half, 2 * half, false, stroke);
    }
  }
}

/// Search icon: thin ring + thicker round-capped handle at 45 deg.
class SearchIcon extends _GridIcon {
  const SearchIcon({super.key, super.size, super.color});

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    final ring = Paint()
      ..color = paint.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.555;
    canvas.drawCircle(const Offset(10.454, 11.547), 6.019, ring);

    final handle = Paint()
      ..color = paint.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.319
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        const Offset(15.118, 16.212), const Offset(19.242, 20.336), handle);
  }
}

class _DockGlyph extends StatelessWidget {
  const _DockGlyph(this.kind, {required this.size, required this.color});
  final int kind;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) {
    switch (kind) {
      case 0:
        return HomeIcon(size: size, color: color);
      case 1:
        return NewIcon(size: size, color: color);
      case 2:
        return RadioIcon(size: size, color: color);
      case 3:
        return Icon(CupertinoIcons.music_albums_fill, size: size, color: color);
      case 4:
      default:
        return SearchIcon(size: size, color: color);
    }
  }
}

/// Fades the right edge of single-line text.
class RightEdgeFade extends StatelessWidget {
  const RightEdgeFade({super.key, required this.child, this.fade = 28});
  final Widget child;
  final double fade;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        colors: const [Colors.black, Colors.black, Colors.transparent],
        stops: [0, ((r.width - fade) / r.width).clamp(0.0, 1.0), 1],
      ).createShader(r),
      child: child,
    );
  }
}
