# Zenify — Liquid Glass & Appearance Update

## Installation: read before replacing files

This update is based on `glass_island_settings_profile_bundle.zip`. It updates six source files, with TWO alternative versions of `shell_screen.dart`. **Use exactly one AppShell version.**

- If you applied the previous artist redesign (including its `player_shell.dart` artwork handoff), use the **After Artist Redesign** AppShell at the end of this document, OR apply `Zenify_Liquid_Glass_After_Artist_Redesign.patch` from the repo root.
- If your current AppShell matches the latest ZIP, use the **Bundle Baseline** AppShell, OR apply `Zenify_Liquid_Glass_Bundle.patch` from the repo root. This baseline does not add the prior artist handoff, so do not overwrite a previously updated AppShell with it.
- Replace/create the five common files below regardless of AppShell choice. Do not replace `player_shell.dart`, `dynamic_island_header.dart`, `artist_screen.dart`, profile or playback services for this update.
- No new package or asset is required by the authored changes. The existing Flutter SDK must support `ColorFilter` as `ImageFilter`, `ImageFilter.compose`, `MediaQuery.disableAnimationsOf`, and `Color.withValues` (the last is already used by your bundle). Compile on your machine to confirm SDK compatibility.
- Settings > Appearance & Media > Liquid Glass: choose Liquid Glass then Clear, or tap Reset for the new material defaults. Saved old custom settings are retained, including solid selection. Use Navigation Dock in Settings or inside Liquid Glass to choose Zenify Classic or Music Glass. The previous long-press selector is intentionally replaced by these discoverable settings entries.

## Changelog

- Main `AppleGlass`/`LiquidGlass`: low-absorption tinted transmission, mild backdrop saturation filter, bounded diffusion, narrow directional optical bevel with no fake rainbow/broad glow, subtle shadow, and press feedback with a near-critically damped spring. Existing widget API retained. The `refraction` property now controls optical edge thickness; this is not real image displacement.
- Glass controller: new liquid defaults for fresh installs, old stored config validated and preserved where supported, copy-on-edit snapshots, delayed writes, shared saved dock preference (`zenify_reference_music_dock`), debounced legacy config mirror. No new colour extraction provider.
- Legacy `glass_surface.dart`: default surfaces delegate to AppleGlass; explicitly supplied legacy GlassConfig keeps its rendering behavior. Other specialised glass systems (ZenGlass, glass_kit, custom shader sheets) are not replaced wholesale.
- Appearance studio: offline local preview, three backgrounds, four material presets, three tones, clarity/diffusion/opacity/rim, accent swatches, optional advanced colour richness/edge thickness/shadow, live-glass and reduce-motion switches, real dock selector and preview. No external image requests. Old separate photo tabs and redundant technical controls consolidated.
- Music Glass: four existing destinations, unified floating bar with spring-driven selected capsule, existing accent red. Classic is default and retains separated search and scroll morph. Music Glass stays expanded; the existing mini-player remains above it.
- Settings: appearance entries display actual controller state. No unrelated settings, profile, artist data or audio changes.
- Dynamic Island and mini-player use the shared material already; their source files, layouts, icons, controls and actions are unchanged. Dock geometry remains the existing AppShell geometry, and the chosen style controls compact versus expanded layout.

## Verification and limitations

- Checked delimiters and generated patches, and applied/reversed both patches against their respective baselines byte-for-byte. Flutter/Dart toolchain is unavailable here; no compilation, raster profiling, or device comparison was performed. The full application and pubspec were not supplied in this bundle.
- True iOS Liquid Glass uses system compositor effects not exposed by this Flutter implementation. Directional edge lighting approximates the optics, but true local backdrop refraction and automatic foreground sensing are not implemented. Clear glass can reduce contrast over bright artwork; select Tinted or Light if needed. Saturation uses a composed Flutter image filter, which should be tested on your Android rendering backend. No 60/120 FPS guarantee.
- Existing independent glass implementations with explicitly provided materials retain their semantics. Other screens not included in the bundle may have hard-coded foreground colours; verify Light mode on them.

## Build commands

From `mobile/`:

```powershell
flutter pub get
dart format lib/design_system/widgets/apple_glass.dart lib/design_system/widgets/glass_surface.dart lib/design_system/widgets/reference_music_dock.dart lib/views/settings/glass_customizer_screen.dart lib/views/settings/settings_screen.dart lib/views/shell_screen.dart
flutter analyze
flutter run --profile
```

Test: scroll Home/artist/library, open and close PlayerShell, use search and switch docks, toggle Live Glass, change material, restart the app, and compare with the reference images. Check raster performance in DevTools on your RMX5030.

---

# Common source files (replace/create all five)

## 1. `mobile/lib/design_system/widgets/apple_glass.dart`

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/glass_engine.dart';
import '../../services/settings_service.dart';
import 'pressable_scale.dart';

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

class LiquidGlassConfig {
  GlassMode mode = GlassMode.glass;
  String solidId = 'black';
  GlassTone tone = GlassTone.clear;
  String tintId = 'none';
  double tintStrength = .4;

  double style = .88; // 0 frosted … 1 liquid
  double blur = 6; // 0..28
  double saturation = 1.25; // 1..1.65
  double opacity = .10; // 0..1 fill amount
  double refraction = .65; // optical bevel thickness 0..1
  double rim = .7; // edge light 0..1 (0 = no edge line at all)
  double depth = .22; // shadow 0..1

  LiquidGlassConfig() {
    applyStyle(style);
  }

  /// Moves the whole look along frosted → liquid.
  void applyStyle(double v) {
    style = v.clamp(0.0, 1.0);
    blur = ui.lerpDouble(22, 3.5, style)!;
    saturation = ui.lerpDouble(1.04, 1.28, style)!;
    opacity = ui.lerpDouble(.24, .075, style)!;
    refraction = ui.lerpDouble(.12, .78, style)!;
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
        return const Color(0xFF101014).withValues(alpha: (.29 + opacity).clamp(.36, .78));
      case GlassTone.light:
        return Colors.white.withValues(alpha: (.46 + opacity).clamp(.56, .88));
    }
  }

  bool get lightSurface => isSolid ? solidId == 'white' : tone == GlassTone.light;
  Color get foreground => lightSurface ? const Color(0xFF1C1C1E) : Colors.white;

  String get materialName => isSolid ? 'Solid ${GlassSolids.ids[solidId]?.$1 ?? 'Black'}'
      : style < .30 ? 'Frosted' : style < .70 ? 'Soft Glass' : 'Liquid Glass';

  // Painters compare snapshots rather than repaint on every unrelated rebuild.
  bool sameMaterial(LiquidGlassConfig other) =>
      mode == other.mode && solidId == other.solidId && tone == other.tone &&
      tintId == other.tintId && tintStrength == other.tintStrength &&
      style == other.style && blur == other.blur && saturation == other.saturation &&
      opacity == other.opacity && refraction == other.refraction &&
      rim == other.rim && depth == other.depth;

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

class LiquidGlassController extends ChangeNotifier {
  LiquidGlassController._() { _load(); }
  static final instance = LiquidGlassController._();
  // Keep the existing preference key; explicit user customizations survive.
  static const _key = 'liquid_glass_config_v3';
  static const _dockKey = 'zenify_reference_music_dock';
  final ValueNotifier<bool> musicDock = ValueNotifier(false);
  LiquidGlassConfig c = LiquidGlassConfig();
  Timer? _debounce;
  bool _edited = false;
  bool _dockEdited = false;

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_dockEdited) musicDock.value = p.getBool(_dockKey) ?? false;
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

  void _save() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 260), () async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString(_key, jsonEncode(c.toJson()));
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
    final base = v.isSolid ? v.solidId : v.tone == GlassTone.light ? 'white' : 'default';
    const tintMap = {'rose':'rose', 'orange':'amber', 'yellow':'amber',
      'green':'emerald', 'mint':'ocean', 'blue':'ocean', 'purple':'violet'};
    legacy.setConfig(GlassConfig(
      preset: v.isSolid ? v.solidId : v.style < .30 ? 'frosted' : 'liquid',
      fluidity: v.isSolid ? 0 : (1 - v.opacity).clamp(0.05, 1.0),
      blur: v.isSolid ? 0 : v.blur,
      depth: v.depth, base: base, tint: tintMap[v.tintId] ?? 'none',
      tintStrength: v.tintStrength * .35, rim: !v.isSolid && v.rim > .01,
      rimStrength: v.rim, prism: 0, motion: GlassMotion.still,
    ));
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

  void preset(String id) {
    final n = LiquidGlassConfig();
    switch (id) {
      case 'frosted': n.applyStyle(.12); break;
      case 'soft': n.applyStyle(.52); break;
      case 'clear': n.applyStyle(1); break;
      case 'dark': n.applyStyle(.88); n.tone = GlassTone.dark; break;
      case 'light': n.applyStyle(.88); n.tone = GlassTone.light; break;
      case 'black': case 'grey': case 'white':
        n.mode = GlassMode.solid; n.solidId = id; break;
      default: n.applyStyle(.88); break;
    }
    _edited = true;
    c = n;
    notifyListeners();
    _save();
  }
  void reset() => preset('liquid');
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
  });

  final Widget child;
  final double radius;
  final BorderRadius? borderRadius;
  final LiquidGlassConfig? config;
  final Color? tintColor;
  final bool shadow;
  final VoidCallback? onTap;
  final bool interactive;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
  );

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _to(double v) {
    if (MediaQuery.disableAnimationsOf(context) || SettingsState.instance.reduceMotion) {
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
      listenable: widget.config == null
          ? Listenable.merge([LiquidGlassController.instance, SettingsState.instance])
          : SettingsState.instance,
      builder: (context, _) {
        var c = widget.config ?? LiquidGlassController.instance.c;
        if (!SettingsState.instance.glassEffects && !c.isSolid) {
          final light = c.lightSurface;
          c = c.clone()..mode = GlassMode.solid..solidId = light ? 'white' : 'black';
        }
        final br = widget.borderRadius ?? BorderRadius.circular(widget.radius);

        Widget body;
        if (c.isSolid) {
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
                  Positioned.fill(
                    child: _Backdrop(c),
                  ),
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

        Widget out = AnimatedBuilder(
          animation: _press,
          child: body,
          builder: (_, ch) {
            final s = 1 - .022 * _press.value.clamp(0.0, 1.0);
            return Transform.scale(scale: s, child: ch);
          },
        );

        if (widget.interactive) {
          out = Listener(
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
        }
        return out;
      },
    );
  }
}

/// One clipped backdrop pass. ColorFilter implements ImageFilter on modern
/// Flutter, so the colour transform is applied to the backdrop, not the icons.
class _Backdrop extends StatelessWidget {
  const _Backdrop(this.c);
  final LiquidGlassConfig c;

  @override
  Widget build(BuildContext context) {
    final sigma = c.blur.clamp(0.0, 28.0).toDouble();
    final sat = c.saturation.clamp(1.0, 1.65).toDouble();
    if (sigma < .1 && (sat - 1).abs() < .01) return const SizedBox.expand();
    final ui.ImageFilter? blur = sigma >= .1
        ? ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: ui.TileMode.clamp)
        : null;
    final inv = 1 - sat;
    final r = .2126 * inv, g = .7152 * inv, b = .0722 * inv;
    final ui.ColorFilter? color = (sat - 1).abs() < .01 ? null : ui.ColorFilter.matrix([
      r + sat, g, b, 0, 0,
      r, g + sat, b, 0, 0,
      r, g, b + sat, 0, 0,
      0, 0, 0, 1, 0,
    ]);
    final ui.ImageFilter filter = blur == null ? color! : color == null ? blur
        : ui.ImageFilter.compose(outer: color, inner: blur);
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
    canvas.clipPath(Path.combine(PathOperation.difference,
      Path()..addRect((Offset.zero & s).inflate(30)), Path()..addRRect(rr)));
    canvas.drawRRect(rr.shift(Offset(0, 2 + 4 * c.depth)), Paint()
      ..color = Colors.black.withValues(alpha: .20 * c.depth)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 + 7 * c.depth));
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _ShadowPainter o) => o.br != br || o.c.depth != c.depth;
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
      final amount = tintOverride != null ? (t.a * .20).clamp(0.0, .20)
          : c.tintStrength * .22;
      canvas.drawRect(rect, Paint()..color = t.withValues(alpha: amount));
    }
    // Subtle vertical absorption, no large white gradient or painted bloom.
    if (c.depth > .01) {
      canvas.drawRect(rect, Paint()..shader = LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Colors.white.withValues(alpha: .045 * c.depth), Colors.transparent,
          Colors.black.withValues(alpha: .065 * c.depth)],
        stops: const [0, .48, 1],
      ).createShader(rect));
    }
  }
  @override
  bool shouldRepaint(covariant _BodyPainter o) =>
      !o.c.sameMaterial(c) || o.br != br || o.tintOverride != tintOverride;
}

/// Thin, directional optical bevel. The highlight is an approximation of
/// glass edge lighting, not physical displacement of the backdrop.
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
      final thick = .8 + 2.1 * c.refraction;
      canvas.drawRRect(edge.deflate(thick * .6), Paint()
        ..style = PaintingStyle.stroke..strokeWidth = thick
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Colors.white.withValues(alpha: .19 * a * c.refraction),
            Colors.transparent, Colors.black.withValues(alpha: .16 * a * c.refraction),
            Colors.white.withValues(alpha: .13 * a * c.refraction)],
          stops: const [0, .35, .64, 1]).createShader(rect));
    }
    // A faint continuous rim remains visible along the unlit sides.
    canvas.drawRRect(edge, Paint()..style = PaintingStyle.stroke..strokeWidth = .65
      ..color = Colors.white.withValues(alpha: .16 * a));
    canvas.drawRRect(edge, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.05
      ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Colors.white.withValues(alpha: .82 * a),
          Colors.white.withValues(alpha: .12 * a), Colors.white.withValues(alpha: .06 * a),
          Colors.white.withValues(alpha: .62 * a)],
        stops: const [0, .30, .70, 1]).createShader(rect));
  }
  @override
  bool shouldRepaint(covariant _EdgePainter o) => o.br != br ||
      o.c.rim != c.rim || o.c.refraction != c.refraction;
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
    this.interactive = false,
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
  final bool interactive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LiquidGlassController.instance,
      builder: (context, _) {
        var c = LiquidGlassController.instance.c;
        if (overrideBlur != null || overrideSpecularRim == false ||
            overrideFluidity != null || overrideBaseColor != null) {
          c = c.clone();
          if (overrideFluidity != null && !c.isSolid) c.applyStyle(overrideFluidity!);
          if (overrideBaseColor != null) {
            final base = overrideBaseColor!;
            if (c.isSolid && GlassSolids.ids.containsKey(base)) c.solidId = base;
            if (!c.isSolid && base == 'white') c.tone = GlassTone.light;
            if (!c.isSolid && base == 'black') c.tone = GlassTone.dark;
          }
          if (overrideBlur != null) c.blur = overrideBlur!.clamp(0.0, 28.0);
          if (overrideSpecularRim == false) c.rim = 0;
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
          onTap: onTap,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
//  APPLE DOCK  — floating tab pill (selection capsule) + detached search circle
// ═════════════════════════════════════════════════════════════════════════════
class _DockSpec {
  const _DockSpec(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AppleDock extends StatefulWidget {
  const AppleDock({
    super.key,
    required this.index,
    required this.onSelect,
    this.height = 54,
    this.searchExpanded = false,
    this.onSearchTap,
    this.onBack,
    this.dockProgress = 1.0,
    this.onRestoreDockTap,
    this.onExploreTap,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final double height;
  final bool searchExpanded;
  final VoidCallback? onSearchTap;
  final VoidCallback? onBack;
  final double dockProgress;
  final VoidCallback? onRestoreDockTap;
  final VoidCallback? onExploreTap;

  @override
  State<AppleDock> createState() => _AppleDockState();
}

class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
  static const _items = [
    _DockSpec('Home', CupertinoIcons.house_fill),
    _DockSpec('Offline', CupertinoIcons.waveform_circle_fill),
    _DockSpec('Library', CupertinoIcons.music_albums_fill),
  ];
  static const _inset = 4.0;
  static const _count = 3;
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 27,
  );
  static const _soft = SpringDescription(mass: 1, stiffness: 300, damping: 30);

  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
    value: widget.index < _count ? widget.index.toDouble() : 0,
  );
  late final AnimationController _sel = AnimationController.unbounded(
    vsync: this,
    value: widget.index < _count ? 1 : 0,
  );
  late final AnimationController _lens = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _exp = AnimationController.unbounded(
    vsync: this,
    value: widget.searchExpanded ? 1 : 0,
  );

  double _itemW = 1;
  bool _dragging = false;
  int _near = 0;

  @override
  void dispose() {
    _pos.dispose();
    _sel.dispose();
    _lens.dispose();
    _exp.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AppleDock old) {
    super.didUpdateWidget(old);
    if (old.searchExpanded != widget.searchExpanded) {
      _springTo(_exp, widget.searchExpanded ? 1 : 0, spring: _soft);
    }
    if (old.index != widget.index && !_dragging) {
      if (widget.index < _count) {
        if (_sel.value < .05) _pos.value = widget.index.toDouble();
        _springTo(_pos, widget.index.toDouble());
        _springTo(_sel, 1, spring: _soft);
      } else {
        _springTo(_sel, 0, spring: _soft);
      }
    }
  }

  void _springTo(
    AnimationController c,
    double target, {
    double velocity = 0,
    SpringDescription spring = _spring,
  }) {
    if (SettingsState.instance.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      c.value = target;
      return;
    }
    c.animateWith(SpringSimulation(spring, c.value, target, velocity));
  }

  int _indexAt(double dx) =>
      ((dx - _inset) / _itemW).floor().clamp(0, _count - 1);

  double _fingerPos(double dx) {
    final raw = (dx - _inset) / _itemW - .5;
    if (raw < 0) return raw * .35;
    if (raw > _count - 1) return (_count - 1) + (raw - (_count - 1)) * .35;
    return raw;
  }

  void _tapAt(double dx) {
    final i = _indexAt(dx);
    if (i != widget.index) HapticFeedback.selectionClick();
    _springTo(_pos, i.toDouble());
    _springTo(_sel, 1, spring: _soft);
    widget.onSelect(i);
  }

  void _dragStart(DragStartDetails d) {
    _dragging = true;
    HapticFeedback.mediumImpact();
    _near = _indexAt(d.localPosition.dx);
    if (_sel.value < .5) _pos.value = _near.toDouble();
    _springTo(_sel, 1, spring: _soft);
    _springTo(_lens, 1, spring: _soft);
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final t = _fingerPos(d.localPosition.dx).clamp(-.35, _count - .65);
    _pos.value = _pos.value + (t - _pos.value) * .6;
    final n = _pos.value.round().clamp(0, _count - 1);
    if (n != _near) {
      _near = n;
      HapticFeedback.selectionClick();
    }
  }

  void _dragEnd(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = d.velocity.pixelsPerSecond.dx / _itemW;
    final target = (_pos.value + v * .08).round().clamp(0, _count - 1);
    _springTo(_pos, target.toDouble(), velocity: v);
    _springTo(_lens, 0, spring: _soft);
    if (target != widget.index) widget.onSelect(target);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final dp = widget.dockProgress.clamp(0.0, 1.0);
    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 8.0;
          final total = box.maxWidth;
          final fullPill = total - gap - h;
          return AnimatedBuilder(
            animation: _exp,
            builder: (_, _) {
              final rawE = _exp.value.clamp(0.0, 1.0);
              final effE = rawE * dp;
              final normalPillW = ui.lerpDouble(h, fullPill, dp)!;
              final pillW = ui.lerpDouble(normalPillW, h, effE)!;
              final searchW = effE > .01 ? (total - gap - pillW) : h;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SizedBox(
                    width: pillW,
                    height: h,
                    child: _pill(h, fullPill, effE, rawE, dp),
                  ),
                  SizedBox(width: searchW, height: h, child: _search(h, effE)),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _pill(double h, double fullW, double e, double rawE, double dp) {
    return AppleGlass(
      borderRadius: BorderRadius.circular(h / 2),
      interactive: false,
      child: Stack(
        children: [
          if (dp > .05 && rawE < .95)
            IgnorePointer(
              ignoring: rawE > .02 || dp < .6,
              child: Opacity(
                opacity: (dp * (1 - rawE * 1.8)).clamp(0.0, 1.0),
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: fullW,
                  maxWidth: fullW,
                  child: SizedBox(width: fullW, height: h, child: _tabs(h)),
                ),
              ),
            ),
          if (dp < .95)
            Positioned.fill(
              child: Opacity(
                opacity: ((1 - dp * 1.8) * (1 - e * 1.2)).clamp(0.0, 1.0),
                child: IgnorePointer(
                  ignoring: dp >= .6,
                  child: PressableScale(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      (widget.onRestoreDockTap ?? widget.onExploreTap)?.call();
                    },
                    child: const Center(
                      child: Icon(
                        Icons.grid_view_rounded,
                        size: 23,
                        color: kAppleRed,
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
                  opacity: (((e - .45) / .55) * dp).clamp(0.0, 1.0),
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
      ),
    );
  }

  Widget _tabs(double h) {
    return LayoutBuilder(
      builder: (context, box) {
        _itemW = (box.maxWidth - _inset * 2) / _count;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tapAt(d.localPosition.dx),
          onHorizontalDragStart: _dragStart,
          onHorizontalDragUpdate: _dragUpdate,
          onHorizontalDragEnd: _dragEnd,
          onHorizontalDragCancel: () {
            _dragging = false;
            _springTo(_lens, 0, spring: _soft);
            _springTo(_pos, math.min(widget.index, _count - 1).toDouble());
          },
          child: Padding(
            padding: const EdgeInsets.all(_inset),
            child: Stack(
              children: [
                // selection capsule — always under the active tab
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_pos, _sel, _lens]),
                    builder: (_, _) {
                      final vis = _sel.value.clamp(0.0, 1.0);
                      if (vis < .01) return const SizedBox.shrink();
                      final grow = 1 + .08 * _lens.value.clamp(0.0, 1.0);
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Transform.translate(
                          offset: Offset(_pos.value * _itemW, 0),
                          child: Transform.scale(
                            scale: grow,
                            child: _Capsule(
                              width: _itemW,
                              height: h - _inset * 2,
                              vis: vis,
                              press: _lens.value.clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Row(
                  children: [
                    for (int i = 0; i < _count; i++) Expanded(child: _item(i)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _search(double h, double e) {
    final selected = widget.index == 3;
    final expanded = widget.searchExpanded;
    return PressableScale(
      onTap: () {
        HapticFeedback.selectionClick();
        expanded ? widget.onSearchTap?.call() : widget.onSelect(3);
      },
      child: AppleGlass(
        borderRadius: BorderRadius.circular(h / 2),
        interactive: false,
        child: ListenableBuilder(
          listenable: LiquidGlassController.instance,
          builder: (context, _) {
            final fg = LiquidGlassController.instance.c.foreground;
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
                        Icon(
                          CupertinoIcons.search,
                          size: ui.lerpDouble(26, 20, e)!,
                          color: (selected || expanded)
                              ? kAppleRed
                              : fg.withValues(alpha: .95),
                        ),
                        if (e > .25) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Opacity(
                              opacity: ((e - .4) / .6).clamp(0.0, 1.0),
                              child: Text(
                                'Search songs, artists, albums',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.clip,
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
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
    );
  }

  Widget _item(int i) {
    final spec = _items[i];
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _pos,
          _sel,
          LiquidGlassController.instance,
        ]),
        builder: (_, _) {
          final fg = LiquidGlassController.instance.c.foreground;
          final sel = _sel.value.clamp(0.0, 1.0);
          final prox = (1 - (_pos.value - i).abs()).clamp(0.0, 1.0) * sel;
          final color = Color.lerp(
            fg.withValues(alpha: .85),
            kAppleRed,
            Curves.easeOut.transform(prox),
          )!;
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(spec.icon, size: 24, color: color),
              const SizedBox(height: 3),
              Text(
                spec.label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .1,
                  color: color,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Soft translucent capsule behind the active tab (iOS 26 look).
class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.width,
    required this.height,
    required this.vis,
    required this.press,
  });
  final double width, height, vis, press;

  @override
  Widget build(BuildContext context) {
    final c = LiquidGlassController.instance.c;
    final base = c.lightSurface ? Colors.black : Colors.white;
    final r = BorderRadius.circular(height / 2);
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          color: base.withValues(alpha: (.12 + .10 * press) * vis),
          boxShadow: press > .01
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .18 * press),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: c.isSolid || c.rim < .01
            ? null
            : CustomPaint(
                foregroundPainter: _CapsuleRim(
                  r,
                  vis * c.rim * (.5 + .5 * press),
                ),
              ),
      ),
    );
  }
}

class _CapsuleRim extends CustomPainter {
  _CapsuleRim(this.r, this.a);
  final BorderRadius r;
  final double a;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      r.toRRect(rect).deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: .7 * a),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: .4 * a),
          ],
          stops: const [0, .5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _CapsuleRim o) => o.a != a || o.r != r;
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

```

## 2. `mobile/lib/design_system/widgets/glass_surface.dart`

```dart
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/glass_engine.dart';
import '../../services/settings_service.dart';
import 'apple_glass.dart' show AppleGlass;

/// Renders every glass surface in the app (dock, mini player, island, buttons).
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding,
    this.config,
    this.tintColor,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;

  /// Overrides the global look (used for preset previews).
  final GlassConfig? config;

  /// Optional tint override for specific components (e.g. mini player).
  final Color? tintColor;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  final _engine = GlassEngine.instance;
  final _settings = SettingsState.instance;
  bool _retained = false;

  GlassConfig get _cfg {
    final base = widget.config ?? _engine.config;
    return _settings.glassEffects
        ? base
        : base.copyWith(fluidity: 0, motion: GlassMotion.still, prism: 0);
  }

  @override
  void initState() {
    super.initState();
    _engine.ensureLoaded();
    _engine.addListener(_onChange);
    _settings.addListener(_onChange);
    _syncMotion();
  }

  @override
  void didUpdateWidget(GlassSurface old) {
    super.didUpdateWidget(old);
    _syncMotion();
  }

  @override
  void dispose() {
    _engine.removeListener(_onChange);
    _settings.removeListener(_onChange);
    if (_retained) _engine.releaseMotion();
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    _syncMotion();
    setState(() {});
  }

  void _syncMotion() {
    final need = widget.config != null && _cfg.motion != GlassMotion.still;
    if (need && !_retained) {
      _retained = true;
      _engine.retainMotion();
    } else if (!need && _retained) {
      _retained = false;
      _engine.releaseMotion();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Default legacy consumers now use the same live material as the dock,
    // mini-player and Dynamic Island. Explicit per-widget GlassConfig
    // previews retain their original semantics and motion.
    if (widget.config == null) {
      return AppleGlass(
        borderRadius: widget.borderRadius,
        tint: widget.tintColor,
        child: widget.padding == null ? widget.child : Padding(
          padding: widget.padding!, child: widget.child),
      );
    }
    final cfg = _cfg;
    final br = widget.borderRadius;
    final solid = cfg.fluidity < 0.03 || cfg.blur < 0.5;

    final content = Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _GlassPainter(
                cfg,
                br,
                _engine.phase,
                tintOverride: widget.tintColor,
              ),
            ),
          ),
        ),
        if (widget.padding != null)
          Padding(padding: widget.padding!, child: widget.child)
        else
          widget.child,
      ],
    );

    return ClipRRect(
      borderRadius: br,
      child: solid
          ? content
          : BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: cfg.blur,
                sigmaY: cfg.blur,
                tileMode: TileMode.mirror,
              ),
              child: content,
            ),
    );
  }
}

class _GlassPainter extends CustomPainter {
  _GlassPainter(this.c, this.br, this.phase, {this.tintOverride}) : super(repaint: c.motion == GlassMotion.still ? null : phase);

  final GlassConfig c;
  final BorderRadius br;
  final ValueListenable<double> phase;
  final Color? tintOverride;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = br.toRRect(rect);
    final base = GlassPalette.baseColor(c.base);
    final light = GlassPalette.isLight(c.base);
    final ink = light ? Colors.black : Colors.white;
    final t = phase.value * c.speed;

    canvas.save();
    canvas.clipRRect(rrect);

    // 1 ─ base fill (opacity falls as fluidity rises)
    if (tintOverride != null) {
      canvas.drawRect(rect, Paint()..color = tintOverride!);
    } else {
      canvas.drawRect(
        rect,
        Paint()..color = base.withValues(alpha: lerpDouble(0.96, 0.06, c.fluidity)!),
      );
    }

    // 2 ─ tint wash / flowing colour
    final tintColor = GlassPalette.tints[c.tint]?.color;
    final aurora = c.tint == 'aurora';
    final flow = c.motion == GlassMotion.flow;
    final List<Color>? palette = aurora
        ? GlassPalette.aurora
        : tintColor != null
            ? [tintColor, tintColor, tintColor]
            : flow
                ? GlassPalette.aurora
                : null;
    if (palette != null) {
      final strength = (aurora || tintColor != null) ? c.tintStrength : 0.35;
      if (flow) {
        final r = math.max(size.width, size.height) * 0.62;
        for (var i = 0; i < 3; i++) {
          final centre = Offset(
            size.width * (0.5 + 0.45 * math.sin(t * 0.8 + i * 2.1)),
            size.height * (0.5 + 0.55 * math.cos(t * 0.65 + i * 1.7)),
          );
          canvas.drawCircle(
            centre,
            r,
            Paint()
              ..shader = RadialGradient(colors: [
                palette[i].withValues(alpha: 0.55 * strength),
                palette[i].withValues(alpha: 0),
              ]).createShader(Rect.fromCircle(center: centre, radius: r)),
          );
        }
      } else {
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                palette.first.withValues(alpha: 0.45 * strength),
                palette.last.withValues(alpha: 0.10 * strength),
              ],
            ).createShader(rect),
        );
      }
    }

    // 3 ─ frost veil
    if (c.frost > 0) {
      canvas.drawRect(rect, Paint()..color = Colors.white.withValues(alpha: c.frost * 0.35));
    }

    // 4 ─ depth (top highlight, bottom shade)
    if (c.depth > 0) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: (light ? 0.35 : 0.16) * c.depth),
              Colors.transparent,
              Colors.black.withValues(alpha: (light ? 0.06 : 0.20) * c.depth),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(rect),
      );
    }

    // 5 ─ prism fringe across the body
    if (c.prism > 0.01) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              for (final col in GlassPalette.spectrum) col.withValues(alpha: 0.07 * c.prism),
            ],
          ).createShader(rect),
      );
    }

    // 6 ─ shimmer band
    if (c.motion == GlassMotion.shimmer) {
      final bandW = size.width * 0.45;
      final progress = (t * 0.22) % 2.2; // sweep, then rest
      if (progress < 1) {
        final x = lerpDouble(-bandW * 1.5, size.width + bandW, progress)!;
        canvas.save();
        canvas.translate(x, 0);
        canvas.skew(-0.35, 0);
        final band = Rect.fromLTWH(0, 0, bandW, size.height);
        canvas.drawRect(
          band,
          Paint()
            ..shader = LinearGradient(colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: light ? 0.5 : 0.22),
              Colors.white.withValues(alpha: 0),
            ]).createShader(band),
        );
        canvas.restore();
      }
    }

    // 7 ─ edges
    final edge = rrect.deflate(0.5);
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = ink.withValues(alpha: 0.08),
    );

    final angle = c.lightAngle * math.pi / 180;
    if (c.rim && c.rimStrength > 0.01) {
      final a = c.rimStrength;
      canvas.drawRRect(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..shader = SweepGradient(
            transform: GradientRotation(angle),
            colors: [
              ink.withValues(alpha: 0.95 * a),
              ink.withValues(alpha: 0.04 * a),
              ink.withValues(alpha: 0.04 * a),
              ink.withValues(alpha: 0.55 * a),
              ink.withValues(alpha: 0.04 * a),
              ink.withValues(alpha: 0.04 * a),
              ink.withValues(alpha: 0.95 * a),
            ],
            stops: const [0, 0.2, 0.4, 0.5, 0.6, 0.8, 1],
          ).createShader(rect),
      );
    }

    if (c.prism > 0.01) {
      final rot = angle + (c.motion == GlassMotion.still ? 0 : t * 0.7);
      Shader sweep(double alpha) => SweepGradient(
            transform: GradientRotation(rot),
            colors: [
              for (final col in GlassPalette.spectrum) col.withValues(alpha: alpha * c.prism),
            ],
          ).createShader(rect);

      canvas.drawRRect(
        edge.deflate(1.2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5)
          ..shader = sweep(0.35),
      );
      canvas.drawRRect(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..shader = sweep(0.9),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassPainter old) =>
      !identical(old.c, c) || old.br != br || old.tintOverride != tintOverride;
}

```

## 3. `mobile/lib/design_system/widgets/reference_music_dock.dart`

Create or replace.

```dart
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import '../../services/settings_service.dart';
import 'apple_glass.dart';
import 'pressable_scale.dart';

/// Optional unified dock. Same four routes; no ownership of player controls.
class ReferenceMusicDock extends StatefulWidget {
  const ReferenceMusicDock({super.key, required this.height, required this.index,
    required this.onSelect});
  final double height;
  final int index;
  final ValueChanged<int> onSelect;
  @override
  State<ReferenceMusicDock> createState() => _ReferenceMusicDockState();
}

class _ReferenceMusicDockState extends State<ReferenceMusicDock>
    with SingleTickerProviderStateMixin {
  static const _labels = ['Home', 'Offline', 'Library', 'Search'];
  static const _icons = [CupertinoIcons.house_fill, CupertinoIcons.waveform_circle_fill,
    CupertinoIcons.music_albums_fill, CupertinoIcons.search];
  late final AnimationController _selection = AnimationController.unbounded(
    vsync: this, value: widget.index.clamp(0, 3).toDouble());
  @override
  void didUpdateWidget(covariant ReferenceMusicDock old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    final target = widget.index.clamp(0, 3).toDouble();
    if (SettingsState.instance.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _selection.value = target;
    } else {
      _selection.animateWith(SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 410, damping: 39),
        _selection.value, target, _selection.velocity));
    }
  }
  @override
  void dispose() { _selection.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AppleGlass(
    borderRadius: BorderRadius.circular(widget.height / 2),
    child: SizedBox(height: widget.height, child: ListenableBuilder(
      listenable: LiquidGlassController.instance,
      builder: (context, _) {
        final c = LiquidGlassController.instance.c;
        final fg = c.foreground;
        return Padding(padding: const EdgeInsets.all(4), child: LayoutBuilder(
          builder: (context, bounds) {
            final w = bounds.maxWidth / 4;
            return Stack(children: [
              AnimatedBuilder(animation: _selection, child: SizedBox(width: w,
                height: widget.height - 8, child: DecoratedBox(decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.height / 2),
                  color: fg.withValues(alpha: .11),
                ))), builder: (_, child) => Transform.translate(
                  offset: Offset(w * _selection.value.clamp(0.0, 3.0), 0), child: child)),
              Row(children: [for (var i = 0; i < 4; i++) Expanded(child: Semantics(
                button: true, selected: widget.index == i, label: _labels[i],
                child: PressableScale(onTap: () => widget.onSelect(i),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_icons[i], size: 22, color: widget.index == i ? kAppleRed : fg),
                    const SizedBox(height: 2),
                    Text(_labels[i], maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: widget.index == i ? kAppleRed : fg,
                        fontSize: 10, fontWeight: FontWeight.w600, height: 1.1)),
                  ])),
              ))]),
            ]);
          },
        ));
      },
    )),
  );
}

```

## 4. `mobile/lib/views/settings/glass_customizer_screen.dart`

```dart
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/reference_music_dock.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';

class GlassCustomizerScreen extends StatelessWidget {
  const GlassCustomizerScreen({super.key});
  @override
  Widget build(BuildContext context) => const LiquidGlassStudio();
}

/// Shared appearance selector, also used directly from Settings.
Future<void> showDockAppearance(BuildContext context) => showModalBottomSheet<void>(
  context: context, useRootNavigator: true, isScrollControlled: true,
  backgroundColor: const Color(0xFF1C1C1E),
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
  builder: (_) => SafeArea(child: SingleChildScrollView(child: Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(
        color: Colors.white30, borderRadius: BorderRadius.circular(4)))),
      const SizedBox(height: 20),
      const Text('Navigation dock', style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      const Text('Same destinations. Two different layouts.', style: TextStyle(color: Colors.white60, fontSize: 14)),
      const SizedBox(height: 18),
      const DockAppearanceChoices(),
    ]),
  ))),
);

class DockAppearanceChoices extends StatelessWidget {
  const DockAppearanceChoices({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: LiquidGlassController.instance.musicDock,
    builder: (_, music, __) => _Group(children: [
      for (final style in [false, true]) _ChoiceRow(
        title: style ? 'Music Glass' : 'Zenify Classic',
        subtitle: style ? 'Unified floating bar · always expanded' : 'Split search · scroll-responsive morph',
        selected: music == style,
        leading: Icon(style ? Icons.view_week_rounded : Icons.grid_view_rounded,
          color: Colors.white70, size: 21),
        onTap: () { lgHaptic(tick: true); LiquidGlassController.instance.setMusicDock(style); },
      ),
    ]),
  );
}

class LiquidGlassStudio extends StatefulWidget {
  const LiquidGlassStudio({super.key});
  @override
  State<LiquidGlassStudio> createState() => _LiquidGlassStudioState();
}

class _LiquidGlassStudioState extends State<LiquidGlassStudio> with HideDocksMixin {
  @override
  bool get hideMiniPlayerWhileActive => true;
  final _ctl = LiquidGlassController.instance;
  final _settings = SettingsState.instance;
  int _scene = 0, _tab = 0;
  bool _advanced = false, _playing = true;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0D0D0F),
    appBar: AppBar(backgroundColor: const Color(0xFF0D0D0F), foregroundColor: Colors.white,
      elevation: 0, scrolledUnderElevation: 0, title: const Text('Appearance', style: TextStyle(fontSize: 17)),
      actions: [TextButton(onPressed: () { lgHaptic(tick: true); _ctl.reset(); },
        child: const Text('Reset', style: TextStyle(color: kAppleRed)))],),
    body: ListenableBuilder(listenable: Listenable.merge([_ctl, _settings, _ctl.musicDock]),
      builder: (context, _) {
        final c = _ctl.c;
        final instant = _settings.reduceMotion || MediaQuery.disableAnimationsOf(context);
        return ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 40), children: [
          const Text('Liquid Glass', style: TextStyle(color: Colors.white, fontSize: 32,
            fontWeight: FontWeight.w700, letterSpacing: -1.2)),
          const SizedBox(height: 5),
          const Text('Light, colour and depth. Make Zenify yours.', style: TextStyle(color: Colors.white54, fontSize: 14)),
          const SizedBox(height: 20),
          _preview(c),
          const SizedBox(height: 10),
          Row(children: [for (var i = 0; i < 3; i++) Expanded(child: Padding(
            padding: EdgeInsets.only(right: i == 2 ? 0 : 5),
            child: _Segment(label: ['Artwork', 'Light', 'Text'][i], active: i == _scene,
              onTap: () { lgHaptic(tick: true); setState(() => _scene = i); }),
          ))]),
          _heading('Material'),
          _Group(children: [
            _ChoiceRow(title: 'Liquid Glass', subtitle: 'Clear colour and illuminated edges',
              selected: !c.isSolid && c.style >= .70,
              leading: const Icon(Icons.water_drop_outlined, color: Colors.white70),
              onTap: () { _settings.setGlassEffects(true); _ctl.preset('liquid'); }),
            _ChoiceRow(title: 'Soft Glass', subtitle: 'Balanced diffusion and contrast',
              selected: !c.isSolid && c.style >= .30 && c.style < .70,
              leading: const Icon(Icons.tonality_rounded, color: Colors.white70),
              onTap: () { _settings.setGlassEffects(true); _ctl.preset('soft'); }),
            _ChoiceRow(title: 'Frosted', subtitle: 'More privacy and less visible detail',
              selected: !c.isSolid && c.style < .30,
              leading: const Icon(Icons.ac_unit_rounded, color: Colors.white70),
              onTap: () { _settings.setGlassEffects(true); _ctl.preset('frosted'); }),
            _ChoiceRow(title: 'Solid', subtitle: 'No backdrop filter', selected: c.isSolid,
              leading: const Icon(CupertinoIcons.square_fill, color: Colors.white70),
              onTap: () => _ctl.edit((v) => v.mode = GlassMode.solid)),
          ]),
          if (c.isSolid) ...[
            _heading('Colour'),
            _Group(children: [for (final e in GlassSolids.ids.entries) _ChoiceRow(
              title: e.value.$1, selected: c.solidId == e.key,
              leading: _dot(e.value.$2), onTap: () => _ctl.edit((v) => v.solidId = e.key))]),
          ] else ...[
            _heading('Glass finish'),
            _Group(children: [
              Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                for (final tone in GlassTone.values) Expanded(child: _Segment(
                  label: switch (tone) { GlassTone.clear => 'Clear', GlassTone.dark => 'Tinted', GlassTone.light => 'Light' },
                  active: c.tone == tone, onTap: () => _ctl.edit((v) => v.tone = tone))),
              ])),
              _slider('Clarity', c.style, 0, 1, _ctl.setStyle),
              _slider('Diffusion', c.blur, 0, 28, (x) => _ctl.edit((v) => v.blur = x), unit: ' px'),
              _slider('Opacity', c.opacity, .04, .55, (x) => _ctl.edit((v) => v.opacity = x)),
              _slider('Edge light', c.rim, 0, 1, (x) => _ctl.edit((v) => v.rim = x)),
            ]),
            _heading('Colour accent'),
            _Group(children: [Padding(padding: const EdgeInsets.all(14), child: Wrap(
              spacing: 12, runSpacing: 12, children: [for (final e in GlassTints.ids.entries)
                Semantics(button: true, selected: c.tintId == e.key, label: e.value.$1,
                  child: GestureDetector(onTap: () { lgHaptic(tick: true); _ctl.edit((v) => v.tintId = e.key); },
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedContainer(duration: instant ? Duration.zero : const Duration(milliseconds: 160),
                        width: 36, height: 36, decoration: BoxDecoration(shape: BoxShape.circle,
                          color: e.value.$2 ?? const Color(0xFF363638), border: Border.all(
                            color: c.tintId == e.key ? Colors.white : Colors.white12,
                            width: c.tintId == e.key ? 2 : 1)),
                        child: c.tintId == e.key ? const Icon(Icons.check, size: 18, color: Colors.white) : null),
                      const SizedBox(height: 5), Text(e.value.$1, style: const TextStyle(color: Colors.white60, fontSize: 10)),
                    ]))),
              ],
            )) , if (c.tintId != 'none') _slider('Tint strength', c.tintStrength, 0, 1,
              (x) => _ctl.edit((v) => v.tintStrength = x))]),
            _heading('Advanced'),
            _Group(children: [
              ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('Optical adjustments', style: TextStyle(color: Colors.white, fontSize: 15)),
                trailing: Icon(_advanced ? Icons.expand_less : Icons.expand_more, color: Colors.white54),
                onTap: () => setState(() => _advanced = !_advanced)),
              AnimatedSize(duration: instant ? Duration.zero : const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic, alignment: Alignment.topCenter,
                child: !_advanced ? const SizedBox(width: double.infinity) : Column(children: [
                  _slider('Colour richness', c.saturation, 1, 1.65, (x) => _ctl.edit((v) => v.saturation = x), unit: '×'),
                  _slider('Edge thickness', c.refraction, 0, 1, (x) => _ctl.edit((v) => v.refraction = x)),
                  _slider('Shadow', c.depth, 0, 1, (x) => _ctl.edit((v) => v.depth = x)),
                ])),
            ]),
          ],
          _heading('Navigation dock'),
          const DockAppearanceChoices(),
          const Padding(padding: EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text(
            'Your playback buttons and navigation destinations stay the same.', style: TextStyle(color: Colors.white45, fontSize: 12))),
          _heading('Performance'),
          _Group(children: [
            SwitchListTile.adaptive(title: const Text('Live glass', style: TextStyle(color: Colors.white, fontSize: 15)),
              subtitle: const Text('Disable backdrop filters for a lighter GPU workload', style: TextStyle(color: Colors.white54, fontSize: 12)),
              value: _settings.glassEffects, activeColor: kAppleRed, onChanged: _settings.setGlassEffects),
            SwitchListTile.adaptive(title: const Text('Reduce motion', style: TextStyle(color: Colors.white, fontSize: 15)),
              value: _settings.reduceMotion, activeColor: kAppleRed, onChanged: _settings.setReduceMotion),
          ]),
          const SizedBox(height: 12),
          const Text('Preview uses local artwork samples. Changes are saved automatically.', style: TextStyle(color: Colors.white38, fontSize: 12)),
        ]);
      }),
  );

  Widget _preview(LiquidGlassConfig c) => ClipRRect(borderRadius: BorderRadius.circular(24),
    child: SizedBox(height: 244, child: Stack(fit: StackFit.expand, children: [
      RepaintBoundary(child: CustomPaint(painter: _SamplePainter(_scene))),
      Positioned(left: 14, right: 14, top: 14, child: AppleGlass(
        borderRadius: BorderRadius.circular(24), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(CupertinoIcons.waveform, size: 20, color: c.foreground), const SizedBox(width: 10),
            Expanded(child: Text('Preview', style: TextStyle(color: c.foreground, fontWeight: FontWeight.w600))),
            Icon(CupertinoIcons.ellipsis, color: c.foreground),
          ])),
      )),
      Positioned(left: 12, right: 12, bottom: 72, child: AppleGlass(
        borderRadius: BorderRadius.circular(28), child: SizedBox(height: 48, child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: [
            Container(width: 33, height: 33, decoration: BoxDecoration(borderRadius: BorderRadius.circular(7),
              gradient: const LinearGradient(colors: [Color(0xFFBD2854), Color(0xFF443CA4)])),
              child: const Icon(CupertinoIcons.music_note, size: 18, color: Colors.white)),
            const SizedBox(width: 9),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Glass preview', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.foreground, fontSize: 13, fontWeight: FontWeight.w600)),
              Text('Sample artwork', style: TextStyle(color: c.foreground.withValues(alpha: .65), fontSize: 11)),
            ])),
            IconButton(tooltip: _playing ? 'Pause preview' : 'Play preview', visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _playing = !_playing), icon: Icon(_playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, color: c.foreground, size: 22)),
            Icon(CupertinoIcons.forward_fill, size: 24, color: c.foreground), const SizedBox(width: 4),
          ]))),
      )),
      Positioned(left: 12, right: 12, bottom: 10, child: _ctl.musicDock.value
        ? ReferenceMusicDock(height: 54, index: _tab, onSelect: (i) => setState(() => _tab = i))
        : AppleDock(height: 54, index: _tab, onSelect: (i) => setState(() => _tab = i))),
    ])),
  );
  Widget _heading(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 23, 4, 8),
    child: Text(text, style: const TextStyle(color: Colors.white54, fontSize: 13, fontWeight: FontWeight.w600)));
  Widget _dot(Color color) => Container(width: 24, height: 24, decoration: BoxDecoration(color: color,
    shape: BoxShape.circle, border: Border.all(color: Colors.white24)));
  Widget _slider(String label, double value, double min, double max, ValueChanged<double> change, {String unit = '%'}) {
    final v = value.clamp(min, max).toDouble();
    final text = unit == '%' ? '${(v * 100).round()}%' : unit == '×' ? '${v.toStringAsFixed(2)}×' : '${v.round()}$unit';
    return Padding(padding: const EdgeInsets.fromLTRB(14, 9, 14, 1), child: Column(children: [
      Row(children: [Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14))),
        Text(text, style: const TextStyle(color: Colors.white54, fontSize: 13))]),
      SliderTheme(data: SliderTheme.of(context).copyWith(trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8)),
        child: Slider(value: v, min: min, max: max, activeColor: Colors.white,
          inactiveColor: Colors.white12, onChanged: change)),
    ]));
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children}); final List<Widget> children;
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(16),
    child: ColoredBox(color: const Color(0xFF1C1C1E), child: Column(children: [
      for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(height: 1, thickness: .5, indent: 14, color: Colors.white12), children[i]],
    ])));
}
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.title, this.subtitle, required this.selected, required this.onTap, this.leading});
  final String title; final String? subtitle; final bool selected; final VoidCallback onTap; final Widget? leading;
  @override
  Widget build(BuildContext context) => Semantics(selected: selected, button: true, child: ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2), leading: leading,
    title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
    subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: Colors.white54, fontSize: 12)),
    trailing: selected ? const Icon(Icons.check_rounded, color: kAppleRed, size: 21) : const SizedBox(width: 21),
    onTap: onTap));
}
class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.active, required this.onTap});
  final String label; final bool active; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(button: true, selected: active, child: InkWell(
    borderRadius: BorderRadius.circular(12), onTap: onTap, child: AnimatedContainer(
      duration: SettingsState.instance.reduceMotion || MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
        color: active ? const Color(0xFF414144) : const Color(0xFF242426)),
      child: Center(child: Text(label, maxLines: 1, style: TextStyle(color: active ? Colors.white : Colors.white60,
        fontWeight: FontWeight.w500, fontSize: 12))))));
}

/// Local vector sample: no network, no animated texture, no photo decoding.
class _SamplePainter extends CustomPainter {
  const _SamplePainter(this.scene); final int scene;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = scene == 1 ? const Color(0xFFF1F0EC) : const Color(0xFF161619));
    final colors = [const Color(0xFF0AAE8B), const Color(0xFFF23581), const Color(0xFFDEAA25), const Color(0xFF6550C9)];
    for (var i = 0; i < 6; i++) {
      final w = size.width / 2; final h = size.height / 3;
      final r = Rect.fromLTWH((i % 2) * w + 5, (i ~/ 2) * h + 5, w - 10, h - 10);
      final color = colors[i % colors.length];
      canvas.save(); canvas.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)));
      canvas.drawRect(r, Paint()..color = scene == 2 ? const Color(0xFF252529) : color);
      if (scene != 2) {
        canvas.drawCircle(r.center + Offset(r.width * .24, -r.height * .15), r.width * .36,
          Paint()..color = Colors.white.withValues(alpha: .22));
        canvas.drawCircle(r.center + Offset(-r.width * .23, r.height * .35), r.width * .25,
          Paint()..color = Colors.black.withValues(alpha: .30));
      }
      final t = TextPainter(text: TextSpan(text: scene == 2 ? 'Glass & light' : ['Dance','Pop','Indie','Soul','New','Mix'][i],
        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout(maxWidth: (r.width - 12).clamp(0.0, double.infinity));
      t.paint(canvas, Offset(r.left + 8, r.bottom - t.height - 5)); canvas.restore();
    }
  }
  @override
  bool shouldRepaint(covariant _SamplePainter old) => old.scene != scene;
}

```

## 5. `mobile/lib/views/settings/settings_screen.dart`

```dart
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_kit.dart' show appleToast, Avatar;
import '../../design_system/apple/apple_music_kit.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/sleep_timer_sheet.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/auth_state.dart';
import '../../services/cache_service.dart';
import '../../services/country_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/download_service.dart';
import '../../design_system/widgets/apple_glass.dart' show LiquidGlassController;
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../services/suggest_less_service.dart';
import '../../services/update_service.dart';
import '../../services/user_preferences_service.dart';
import '../auth/welcome_screen.dart';
import '../player/studio_fx_sheet.dart';
import '../profile/profile_edit_sheets.dart';
import '../profile/profile_screen.dart';
import '../support/report_issue_sheet.dart';
import 'crossfade_style_section.dart';
import 'glass_customizer_screen.dart';

class _QualityOption {
  const _QualityOption({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.points,
    this.isRecommended = false,
  });

  final String code;
  final String title;
  final String subtitle;
  final String badge;
  final List<String> points;
  final bool isRecommended;
}

const _audioQualityOptions = <_QualityOption>[
  _QualityOption(
    code: 'high',
    title: 'High',
    subtitle: '160 kbps Opus • Studio Master',
    badge: '160 kbps',
    isRecommended: true,
    points: [
      'Format: 160 kbps Opus / 320 kbps stream',
      'Data Usage: ~3.8 MB – 4.5 MB per 4-min song',
      'Device Fit: Recommended for all phones & headphones',
      'Network: Pristine studio sound on Wi-Fi & 4G / 5G',
    ],
  ),
  _QualityOption(
    code: 'medium',
    title: 'Medium',
    subtitle: '128 kbps AAC • Balanced',
    badge: '128 kbps',
    points: [
      'Format: 128 kbps AAC / Opus',
      'Data Usage: ~2.6 MB – 3.2 MB per 4-min song',
      'Device Fit: Good for everyday listening',
      'Network: Smooth playback on all cellular networks',
    ],
  ),
  _QualityOption(
    code: 'low',
    title: 'Data Saver',
    subtitle: '~70 kbps Opus • Fast Streaming',
    badge: '~70 kbps',
    points: [
      'Format: ~70 kbps Opus stream',
      'Data Usage: ~1.6 MB – 2.0 MB per 4-min song',
      'Device Fit: Low memory and CPU usage',
      'Network: 50%+ data savings on limited data plans',
    ],
  ),
  _QualityOption(
    code: 'ultra_low',
    title: 'Ultra Data Saver',
    subtitle: '~50 kbps Opus • Minimal Data',
    badge: '~50 kbps',
    points: [
      'Format: ~50 kbps Opus stream',
      'Data Usage: ~1.0 MB – 1.3 MB per 4-min song',
      'Device Fit: Maximum battery preservation',
      'Network: Plays reliably in low-coverage areas',
    ],
  ),
];

const _videoQualityOptions = <_QualityOption>[
  _QualityOption(
    code: '8k',
    title: '8K Ultra HD',
    subtitle: '4320p • Extreme Definition',
    badge: '4320p',
    points: [
      'Resolution: 7680×4320 (4320p 8K UHD)',
      'Data Usage: ~280 MB – 420 MB per 4-min video',
      'Device Fit: Flagship devices with 8K hardware decoder',
      'Network: Unmetered ultra-fast Wi-Fi or 5G',
    ],
  ),
  _QualityOption(
    code: '4k',
    title: '4K Cinema',
    subtitle: '2160p • Ultra Crisp',
    badge: '2160p',
    points: [
      'Resolution: 3840×2160 (2160p 4K UHD)',
      'Data Usage: ~120 MB – 180 MB per 4-min video',
      'Device Fit: Premium AMOLED & tablet screens',
      'Network: High-speed Wi-Fi or fast 5G',
    ],
  ),
  _QualityOption(
    code: '2k',
    title: '2K Quad HD',
    subtitle: '1440p • Pristine Clarity',
    badge: '1440p',
    points: [
      'Resolution: 2560×1440 (1440p QHD)',
      'Data Usage: ~60 MB – 90 MB per 4-min video',
      'Device Fit: Crisp on 2K / 120Hz displays',
      'Network: Solid broadband Wi-Fi or 4G/5G',
    ],
  ),
  _QualityOption(
    code: '1080p',
    title: 'Full HD',
    subtitle: '1080p • Studio Sharp',
    badge: '1080p',
    points: [
      'Resolution: 1920×1080 (1080p Full HD)',
      'Data Usage: ~28 MB – 45 MB per 4-min video',
      'Device Fit: Razor-sharp on 1080p phone screens',
      'Network: Standard Wi-Fi and reliable 4G',
    ],
  ),
  _QualityOption(
    code: '720p',
    title: 'HD',
    subtitle: '720p • Balanced Quality',
    badge: '720p',
    isRecommended: true,
    points: [
      'Resolution: 1280×720 (720p HD)',
      'Data Usage: ~12 MB – 18 MB per 4-min video',
      'Device Fit: Recommended for all phones • Cool & smooth',
      'Network: Fast buffer and instant seeking anywhere',
    ],
  ),
  _QualityOption(
    code: '480p',
    title: 'Standard',
    subtitle: '480p • Smooth Playback',
    badge: '480p',
    points: [
      'Resolution: 854×480 (480p SD)',
      'Data Usage: ~6 MB – 9 MB per 4-min video',
      'Device Fit: Lightweight on GPU, RAM and battery',
      'Network: Quick loading on weaker cellular signals',
    ],
  ),
  _QualityOption(
    code: '360p',
    title: 'Data Saver',
    subtitle: '360p • Minimal Bandwidth',
    badge: '360p',
    points: [
      'Resolution: 640×360 (360p Compact)',
      'Data Usage: ~3 MB – 5 MB per 4-min video',
      'Device Fit: Minimal heat and lowest power drain',
      'Network: Works smoothly on 2G / 3G and strict quotas',
    ],
  ),
];

const _imageQualityOptions = <_QualityOption>[
  _QualityOption(
    code: 'high',
    title: 'High',
    subtitle: '1000px HD • Retina Crisp',
    badge: '1000px HD',
    points: [
      'Resolution: 1000×1000 HD cover art',
      'Data Usage: ~180 KB – 320 KB per image',
      'Device Fit: Best for tablets & large flagship displays',
      'Network: Best on Wi-Fi & fast mobile data',
    ],
  ),
  _QualityOption(
    code: 'medium',
    title: 'Medium',
    subtitle: '450px • Standard HD',
    badge: '450px',
    isRecommended: true,
    points: [
      'Resolution: 450×450 standard cover art',
      'Data Usage: ~70 KB – 120 KB per image',
      'Device Fit: Recommended for all phones • Ultra-fast scroll',
      'Network: Balanced cache size and snappy loading',
    ],
  ),
  _QualityOption(
    code: 'low',
    title: 'Data Saver',
    subtitle: '200px • Compact',
    badge: '200px',
    points: [
      'Resolution: 200×200 compact thumbnail',
      'Data Usage: ~15 KB – 25 KB per image',
      'Device Fit: Minimal RAM footprint on entry devices',
      'Network: Maximum data savings on slow connections',
    ],
  ),
];

String _audioQualityLabel(String code) => switch (code) {
  'high' => 'High',
  'medium' => 'Medium',
  'low' => 'Data Saver',
  'ultra_low' => 'Ultra Data Saver',
  _ => 'High',
};

String _videoQualityLabel(String code) => switch (code) {
  '8k' => '8K Ultra HD (4320p)',
  '4k' => '4K Cinema (2160p)',
  '2k' => '2K Quad HD (1440p)',
  '1080p' => 'Full HD (1080p)',
  '720p' => 'HD (720p)',
  '480p' => 'Standard (480p)',
  '360p' => 'Data Saver (360p)',
  _ => 'HD (720p)',
};

String _imageQualityLabel(String code) => switch (code) {
  'high' => 'High',
  'medium' => 'Medium',
  'low' => 'Data Saver',
  _ => 'Medium',
};

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
  @override
  bool get hideMiniPlayerWhileActive => true;

  int _versionTaps = 0;
  String _version = 'v1.0.9 (Build 13)';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform()
        .then((info) {
          if (mounted) {
            setState(
              () => _version = 'v${info.version} (Build ${info.buildNumber})',
            );
          }
        })
        .catchError((_) {});
  }

  Future<void> _checkForUpdates() async {
    AM.impact();
    appleToast(
      context,
      'Checking for updates…',
      icon: CupertinoIcons.cloud_download,
    );
    final info = await UpdateService.instance.checkForUpdate(silent: false);
    if (!mounted) return;
    if (info != null && info.hasUpdate) {
      UpdateService.instance.showUpdateSheet(context, info);
      return;
    }
    await ZenDropdown.show(
      context: context,
      title: 'Up to Date',
      subtitle: 'Zenify release channel',
      items: [
        ZenDropdownItem(
          title: 'Current Build',
          subtitle: _version,
          icon: CupertinoIcons.checkmark_seal_fill,
        ),
        const ZenDropdownItem(
          title: 'Channel',
          subtitle: 'Production Stable',
          icon: CupertinoIcons.sparkles,
        ),
        const ZenDropdownItem(
          title: 'Status',
          subtitle: 'Latest version installed',
          icon: CupertinoIcons.checkmark_alt,
        ),
      ],
    );
  }

  void _onVersionTap() {
    _versionTaps++;
    if (_versionTaps >= 7) {
      _versionTaps = 0;
      HapticFeedback.heavyImpact();
      ZenDropdown.show(
        context: context,
        title: 'Diagnostics',
        subtitle: 'Audio & cache engine',
        items: [
          const ZenDropdownItem(
            title: 'Engine',
            subtitle: 'Media3 / ExoPlayer',
            icon: CupertinoIcons.gear,
          ),
          const ZenDropdownItem(
            title: 'Pipeline',
            subtitle: 'StudioFX 8D & EQ',
            icon: CupertinoIcons.waveform,
          ),
          ZenDropdownItem(
            title: 'Cache Cap',
            subtitle:
                '${SettingsState.instance.maxCacheGb.toStringAsFixed(2)} GB',
            icon: CupertinoIcons.archivebox,
          ),
          ZenDropdownItem(
            title: 'Glass Style',
            subtitle: LiquidGlassController.instance.c.materialName,
            icon: CupertinoIcons.circle_grid_hex,
          ),
        ],
      );
    } else {
      AM.tick();
    }
  }

  void _showQualityInfoPopup(
    BuildContext context,
    _QualityOption opt, {
    bool isAudio = false,
    bool isVideo = false,
  }) {
    HapticFeedback.lightImpact();
    final IconData iconData;
    if (isAudio) {
      iconData = CupertinoIcons.waveform;
    } else if (isVideo) {
      iconData = CupertinoIcons.videocam;
    } else {
      iconData = CupertinoIcons.photo;
    }

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Quality Info',
      barrierColor: Colors.black.withValues(alpha: 0.65),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim1, anim2) {
        return Center(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              width: math.min(MediaQuery.sizeOf(ctx).width - 48, 330),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.50),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AM.rose.withValues(alpha: 0.14),
                            border: Border.all(
                              color: AM.rose.withValues(alpha: 0.35),
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(iconData, size: 17, color: AM.rose),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      opt.title,
                                      style: const TextStyle(
                                        fontFamily: 'SF Pro',
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  if (opt.isRecommended) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AM.rose.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: AM.rose.withValues(
                                            alpha: 0.40,
                                          ),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        'RECOMMENDED',
                                        style: TextStyle(
                                          fontFamily: 'SF Pro',
                                          fontSize: 8,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.3,
                                          color: AM.rose,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                opt.badge,
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white.withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                          width: 0.6,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (int i = 0; i < opt.points.length; i++) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '• ',
                                  style: TextStyle(
                                    color: AM.rose,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    opt.points[i],
                                    style: const TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 13,
                                      height: 1.35,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (i < opt.points.length - 1)
                              const SizedBox(height: 8),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 42,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        color: const Color(0xFF2C2C2E),
                        borderRadius: BorderRadius.circular(14),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(ctx).pop();
                        },
                        child: const Text(
                          'Got It',
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(
              CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic),
            ),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildQualityOptionRow({
    required BuildContext context,
    required _QualityOption option,
    required bool isSelected,
    bool isAudio = false,
    bool isVideo = false,
    required VoidCallback onTap,
  }) {
    return PressableScale(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: isSelected
                  ? const Icon(
                      CupertinoIcons.checkmark_alt,
                      size: 20,
                      color: AM.rose,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          option.title,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 16,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected ? AM.rose : Colors.white,
                          ),
                        ),
                      ),
                      if (option.isRecommended) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AM.rose.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: AM.rose.withValues(alpha: 0.35),
                              width: 0.6,
                            ),
                          ),
                          child: const Text(
                            'RECOMMENDED',
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                              color: AM.rose,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    option.subtitle,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: Color(0xFFA1A1A6),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showQualityInfoPopup(
                context,
                option,
                isAudio: isAudio,
                isVideo: isVideo,
              ),
              child: Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                child: const Icon(
                  CupertinoIcons.info_circle,
                  size: 20,
                  color: Color(0xFFA1A1A6),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQualityPickerSheet({
    required BuildContext context,
    required String title,
    required String subtitle,
    required List<_QualityOption> options,
    required String currentCode,
    bool isAudio = false,
    bool isVideo = false,
    required ValueChanged<String> onSelected,
  }) {
    HapticFeedback.lightImpact();
    return DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        isScrollControlled: true,
        enableDrag: true,
        builder: (ctx) {
          final safeBottom = MediaQuery.paddingOf(ctx).bottom;
          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(30),
                ),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.6,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 36,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Grabber handle
                    Center(
                      child: Container(
                        width: 36,
                        height: 4.5,
                        margin: const EdgeInsets.only(top: 10, bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(2.5),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'SF Pro Display',
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFA1A1A6),
                              letterSpacing: -0.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: Color(0xFF38383A),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.only(
                          bottom: math.max(16, safeBottom + 8),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int i = 0; i < options.length; i++) ...[
                              _buildQualityOptionRow(
                                context: ctx,
                                option: options[i],
                                isSelected: options[i].code == currentCode,
                                isAudio: isAudio,
                                isVideo: isVideo,
                                onTap: () {
                                  AM.impact();
                                  onSelected(options[i].code);
                                  Navigator.pop(ctx);
                                },
                              ),
                              if (i < options.length - 1)
                                const Divider(
                                  height: 0.5,
                                  thickness: 0.5,
                                  indent: 56,
                                  color: Color(0xFF38383A),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickAudioQuality(SettingsState s) async {
    await _showQualityPickerSheet(
      context: context,
      title: 'Audio Quality',
      subtitle: 'Streaming fidelity for music playback',
      options: _audioQualityOptions,
      currentCode: s.audioQuality,
      isAudio: true,
      onSelected: (code) {
        s.setAudioQuality(code);
        appleToast(
          context,
          'Audio quality set to ${_audioQualityLabel(code)}',
          icon: CupertinoIcons.waveform,
        );
      },
    );
  }

  Future<void> _pickVideoQuality(SettingsState s) async {
    await _showQualityPickerSheet(
      context: context,
      title: 'Video Streaming Quality',
      subtitle: 'Playback resolution and data usage for music videos',
      options: _videoQualityOptions,
      currentCode: s.videoQuality,
      isAudio: false,
      isVideo: true,
      onSelected: (code) {
        s.setVideoQuality(code);
        appleToast(
          context,
          'Video streaming quality set to ${_videoQualityLabel(code)}',
          icon: CupertinoIcons.videocam,
        );
      },
    );
  }

  Future<void> _pickImageQuality(SettingsState s) async {
    await _showQualityPickerSheet(
      context: context,
      title: 'Artwork Quality',
      subtitle: 'Cover art resolution and cache usage',
      options: _imageQualityOptions,
      currentCode: s.imageQuality,
      isAudio: false,
      onSelected: (code) {
        s.setImageQuality(code);
        appleToast(
          context,
          'Artwork quality set to ${_imageQualityLabel(code)}',
          icon: CupertinoIcons.photo,
        );
      },
    );
  }

  Future<void> _pickDownloadAudioQuality(SettingsState s) async {
    await _showQualityPickerSheet(
      context: context,
      title: 'Download Audio Quality',
      subtitle: 'Audio fidelity for offline downloads',
      options: _audioQualityOptions,
      currentCode: s.downloadAudioQuality,
      isAudio: true,
      onSelected: (code) {
        s.setDownloadAudioQuality(code);
        appleToast(
          context,
          'Download audio quality set to ${_audioQualityLabel(code)}',
          icon: CupertinoIcons.arrow_down_circle,
        );
      },
    );
  }

  Future<void> _pickDownloadVideoQuality(SettingsState s) async {
    await _showQualityPickerSheet(
      context: context,
      title: 'Download Video Quality',
      subtitle: 'Video fidelity and storage size for offline videos',
      options: _videoQualityOptions,
      currentCode: s.downloadVideoQuality,
      isAudio: false,
      isVideo: true,
      onSelected: (code) {
        s.setDownloadVideoQuality(code);
        appleToast(
          context,
          'Download video quality set to ${_videoQualityLabel(code)}',
          icon: CupertinoIcons.arrow_down_circle,
        );
      },
    );
  }

  Future<void> _pickDownloadImageQuality(SettingsState s) async {
    await _showQualityPickerSheet(
      context: context,
      title: 'Download Artwork Quality',
      subtitle: 'Cover art resolution for offline downloads',
      options: _imageQualityOptions,
      currentCode: s.downloadImageQuality,
      isAudio: false,
      onSelected: (code) {
        s.setDownloadImageQuality(code);
        appleToast(
          context,
          'Download artwork quality set to ${_imageQualityLabel(code)}',
          icon: CupertinoIcons.photo,
        );
      },
    );
  }

  void _showStorageManagement(BuildContext context) {
    final downloads = DownloadService.instance;
    ZenDropdown.show(
      context: context,
      title: 'Storage Management',
      subtitle: 'Offline tracks and streaming cache usage',
      items: [
        ZenDropdownItem(
          title: 'Downloaded Songs',
          subtitle:
              '${downloads.downloadedCount} ${downloads.downloadedCount == 1 ? 'song' : 'songs'} (${downloads.formattedTotalSize})',
          icon: CupertinoIcons.arrow_down_circle,
        ),
        const ZenDropdownItem(
          title: 'Streaming & Artwork Cache',
          subtitle: 'Temporary audio, lyrics and artwork files',
          icon: CupertinoIcons.archivebox,
        ),
        ZenDropdownItem(
          title: 'Clear Temporary Cache',
          subtitle: 'Keeps downloaded songs and playlists safe',
          icon: CupertinoIcons.trash,
          isDestructive: true,
          onTap: () async {
            await _confirmClearCache();
          },
        ),
      ],
    );
  }

  Future<void> _confirmClearCache() async {
    final ok = await ZenDropdown.showConfirmSheet(
      context: context,
      title: 'Clear Cache',
      message:
          'This clears temporary streaming cache, cached artwork, and cached lyrics. Your downloaded offline music, playlists, and account data will not be affected.',
      confirmLabel: 'Clear Cache',
      isDestructive: true,
      icon: CupertinoIcons.trash,
    );
    if (ok && mounted) {
      await CacheService.clearAllMediaAndArtworkCache();
      if (mounted) {
        appleToast(
          context,
          'Cache cleared',
          icon: CupertinoIcons.checkmark_circle_fill,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final s = context.watch<SettingsState>();
    final user = auth.user;
    final name = UserPreferencesService.resolveDisplayName(
      accountName: user?.name,
      displayName: user?.displayName,
      username: user?.username,
    );

    return AMPage(
      title: 'Settings',
      children: [
        // 1. Account
        AMSection(
          children: [
            AMRow(
              leading: Avatar(name: name, size: 46),
              title: name,
              subtitle: auth.isLoggedIn
                  ? (user?.email ?? 'Signed in')
                  : 'Sign in to sync your library',
              chevron: auth.isLoggedIn,
              trailing: auth.isLoggedIn
                  ? null
                  : const Text(
                      'Sign In',
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        color: AM.rose,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                auth.isLoggedIn
                    ? CupertinoPageRoute<void>(
                        builder: (_) => const ProfileScreen(fromSettings: true),
                      )
                    : CupertinoPageRoute<void>(
                        fullscreenDialog: true,
                        builder: (_) => WelcomeScreen(
                          onFinished: () =>
                              Navigator.of(context, rootNavigator: true).pop(),
                        ),
                      ),
              ),
            ),
          ],
        ),

        // 2. Audio & Video
        AMSection(
          header: 'Audio & Video',
          footer:
              'Streaming resolution dynamically adapts to user limits and network bandwidth.',
          children: [
            AMRow(
              title: 'Audio Quality',
              value: _audioQualityLabel(s.audioQuality),
              chevron: true,
              onTap: () => _pickAudioQuality(s),
            ),
            AMRow(
              title: 'Video Streaming Quality',
              value: _videoQualityLabel(s.videoQuality),
              chevron: true,
              onTap: () => _pickVideoQuality(s),
            ),
            AMRow(
              title: 'Studio FX & Spatial Audio',
              subtitle: '8D rotation, parametric EQ and reverb',
              chevron: true,
              onTap: () => showStudioFxSheet(context),
            ),
            AMSwitchRow(
              title: 'Volume Normalization',
              value: s.normalizeVolume,
              onChanged: s.setNormalizeVolume,
            ),
          ],
        ),

        // 3. Playback
        AMSection(
          header: 'Playback',
          children: [
            AMSliderRow(
              title: 'Crossfade',
              valueLabel: s.crossfadeSeconds > 0
                  ? '${s.crossfadeSeconds}s'
                  : 'Off',
              value: s.crossfadeSeconds.toDouble(),
              max: 12,
              divisions: 12,
              onChanged: (v) => s.setCrossfadeSeconds(v.round()),
            ),
            const CrossfadeStyleSection(),
            AMSwitchRow(
              title: 'Gapless Playback',
              subtitle: 'Seamless transitions between tracks',
              value: s.gaplessPlayback,
              onChanged: s.setGaplessPlayback,
            ),
            AMSwitchRow(
              title: 'Autoplay Similar Music',
              subtitle: 'Keep playing similar songs when the queue ends',
              value: s.autoplaySimilar,
              onChanged: s.setAutoplaySimilar,
            ),
            AMSwitchRow(
              title: 'Explicit Content Filter',
              value: s.explicitFilter,
              onChanged: s.setExplicitFilter,
            ),
            Builder(
              builder: (ctx) {
                PlayerState? player;
                try {
                  player = ctx.watch<PlayerState>();
                } catch (_) {
                  player = null;
                }
                final active = player?.sleepTimerActive ?? false;
                final atEnd = player?.sleepAtEndOfTrack ?? false;
                final rem = player?.sleepRemaining;
                final valueText = active
                    ? (atEnd
                        ? 'End of song'
                        : SleepTimerSheet.formatCountdown(
                            rem ?? Duration.zero,
                          ))
                    : 'Off';
                return AMRow(
                  title: 'Sleep Timer',
                  subtitle: 'Stop playback after 10 min – 6 hrs',
                  value: valueText,
                  chevron: true,
                  onTap: () => SleepTimerSheet.show(ctx),
                );
              },
            ),
            AMSwitchRow(
              title: 'Sleep Timer Fade Out',
              subtitle: 'Gentle 4s fade before stopping playback',
              value: s.sleepFadeOut,
              onChanged: s.setSleepFadeOut,
            ),
          ],
        ),

        // 4. Appearance
        AMSection(
          header: 'Appearance & Media',
          children: [
            AMRow(
              title: 'Artwork Quality',
              value: _imageQualityLabel(s.imageQuality),
              chevron: true,
              onTap: () => _pickImageQuality(s),
            ),
            ListenableBuilder(
              listenable: LiquidGlassController.instance,
              builder: (context, _) => AMRow(
                title: 'Liquid Glass',
                subtitle: 'Material, clarity, colour and optical edge',
                value: LiquidGlassController.instance.c.materialName,
                chevron: true,
                onTap: () => Navigator.of(context, rootNavigator: true).push(
                  CupertinoPageRoute<void>(builder: (_) => const GlassCustomizerScreen()),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: LiquidGlassController.instance.musicDock,
              builder: (context, music, _) => AMRow(
                title: 'Navigation Dock',
                subtitle: 'Choose your preferred layout',
                value: music ? 'Music Glass' : 'Zenify Classic',
                chevron: true,
                onTap: () => showDockAppearance(context),
              ),
            ),
            AMSwitchRow(
              title: 'Fluid Mesh Canvas',
              subtitle: 'Reactive player backdrop',
              value: s.fluidMeshBg,
              onChanged: s.setFluidMeshBg,
            ),
            AMSwitchRow(
              title: 'Beat-Reactive Backdrop',
              subtitle: 'Pulse background glow with music bass and beat',
              value: s.beatReactiveBleed,
              onChanged: s.setBeatReactiveBleed,
            ),
            AMSwitchRow(
              title: 'Full-Bleed Artwork Player',
              subtitle: 'Edge-to-edge poster artwork with ambient fade',
              value: s.fullBleedArtworkPlayer,
              onChanged: s.setFullBleedArtworkPlayer,
            ),
          ],
        ),

        // 5. Music Preferences & Taste
        ValueListenableBuilder<CountryInfo>(
          valueListenable: CountryService.instance.countryNotifier,
          builder: (context, country, _) {
            return ValueListenableBuilder<OnboardingPrefs?>(
              valueListenable: UserPreferencesService.instance.prefsNotifier,
              builder: (context, prefs, _) {
                final langs = prefs?.languages ?? const [];
                final genres = prefs?.genres ?? const [];
                final artists = prefs?.favoriteArtists ?? const [];
                return AMSection(
                  header: 'Music Preferences & Taste',
                  footer:
                      'Personalizes your Home and Explore feeds across countries, languages, genres, and favorite artists.',
                  children: [
                    AMRow(
                      title: 'Country / Region',
                      value: '${country.flag}  ${country.name}',
                      chevron: true,
                      onTap: () => showRegionPickerSheet(context),
                    ),
                    AMRow(
                      title: 'Languages',
                      value: langs.isNotEmpty ? langs.join(', ') : 'All',
                      chevron: true,
                      onTap: () => showLanguagesPickerSheet(context),
                    ),
                    AMRow(
                      title: 'Genres & Vibes',
                      value: genres.isNotEmpty
                          ? genres.take(3).join(', ')
                          : 'All',
                      chevron: true,
                      onTap: () => showGenresPickerSheet(context),
                    ),
                    AMRow(
                      title: 'Favorite Artists',
                      value: artists.isNotEmpty
                          ? '${artists.length} selected'
                          : 'None',
                      chevron: true,
                      onTap: () => showArtistsPickerSheet(context),
                    ),
                    AnimatedBuilder(
                      animation: SuggestLessService.instance,
                      builder: (context, _) {
                        final count = SuggestLessService.instance.count;
                        return AMRow(
                          title: 'Suggested Less Songs',
                          subtitle: 'Songs hidden from suggestions',
                          value: count > 0 ? '$count hidden' : 'None',
                          chevron: true,
                          onTap: () => showSuggestLessManagerSheet(context),
                        );
                      },
                    ),
                  ],
                );
              },
            );
          },
        ),

        // 6. Accessibility
        AMSection(
          header: 'Accessibility',
          footer:
              'Reduce Motion replaces springs and glass animation with calm fades.',
          children: [
            AMSwitchRow(
              title: 'Haptic Feedback',
              subtitle: 'Taps on buttons, switches and sliders',
              value: s.hapticsEnabled,
              onChanged: s.setHapticsEnabled,
            ),
            AMSwitchRow(
              title: 'Reduce Motion',
              value: s.reduceMotion,
              onChanged: s.setReduceMotion,
            ),
            AMSwitchRow(
              title: 'Mono Audio',
              subtitle: 'Combine left and right channels',
              value: s.monoAudio,
              onChanged: s.setMonoAudio,
            ),
          ],
        ),

        // 6. Downloads
        AMSection(
          header: 'Downloads',
          footer:
              'Choose audio, video and artwork fidelity for offline media. High quality downloads provide crystal clear playback with lightweight storage.',
          children: [
            AMRow(
              title: 'Download Audio Quality',
              subtitle: _audioQualityLabel(s.downloadAudioQuality),
              chevron: true,
              onTap: () => _pickDownloadAudioQuality(s),
            ),
            AMRow(
              title: 'Download Video Quality',
              subtitle: _videoQualityLabel(s.downloadVideoQuality),
              chevron: true,
              onTap: () => _pickDownloadVideoQuality(s),
            ),
            AMRow(
              title: 'Download Artwork Quality',
              subtitle: _imageQualityLabel(s.downloadImageQuality),
              chevron: true,
              onTap: () => _pickDownloadImageQuality(s),
            ),
            AMSwitchRow(
              title: 'Download on Wi-Fi Only',
              value: s.downloadWifiOnly,
              onChanged: s.setDownloadWifiOnly,
            ),
            AMRow(
              title: 'Storage Management',
              subtitle: 'Offline tracks and streaming cache usage',
              chevron: true,
              onTap: () => _showStorageManagement(context),
            ),
            AMRow(
              title: 'Clear Cache',
              subtitle: 'Temporary audio, lyrics and artwork',
              titleColor: AM.rose,
              onTap: _confirmClearCache,
            ),
          ],
        ),

        // 7. Notifications
        AMSection(
          header: 'System Notifications',
          footer:
              'Zenify only sends high-value system alerts with zero routine spam. Quiet hours are respected from 10 PM to 9 AM.',
          children: [
            AMSwitchRow(
              title: 'App Updates',
              subtitle: 'New version releases and changelogs',
              value: s.notifyUpdates,
              onChanged: s.setNotifyUpdates,
            ),
            AMSwitchRow(
              title: 'Discovery & Replay',
              subtitle: 'Atlas world explorer and taste reminders',
              value: s.notifyDiscovery,
              onChanged: s.setNotifyDiscovery,
            ),
            AMSwitchRow(
              title: 'Weekly Sunday Digest',
              subtitle: 'Weekly listening hours and top artist summary at 8 PM',
              value: s.notifyWeeklyDigest,
              onChanged: s.setNotifyWeeklyDigest,
            ),
            AMSwitchRow(
              title: 'New Releases',
              subtitle: 'From your favorite and followed artists',
              value: s.newReleaseAlerts,
              onChanged: s.setNewReleaseAlerts,
            ),
            AMSwitchRow(
              title: 'Room Together Invites',
              subtitle: 'Live shared listening party invitations',
              value: s.notifyTogetherInvites,
              onChanged: s.setNotifyTogetherInvites,
            ),
            AMSwitchRow(
              title: 'Offline Downloads',
              subtitle: 'Alerts when background music downloads complete',
              value: s.notifyDownloads,
              onChanged: s.setNotifyDownloads,
            ),
          ],
        ),

        // 8. Privacy
        AMSection(
          header: 'Privacy',
          footer:
              'Private sessions allow listening without updating history or public status.',
          children: [
            AMSwitchRow(
              title: 'Private Session',
              subtitle: 'Listen without logging plays',
              value: s.privateSession,
              onChanged: s.setPrivateSession,
            ),
            AMSwitchRow(
              title: 'Listening History',
              subtitle: 'Builds your Replay stats and taste profile',
              value: s.saveListeningHistory,
              onChanged: s.setSaveListeningHistory,
            ),
          ],
        ),

        // 9. About & Support
        AMSection(
          header: 'Support & About',
          children: [
            AMRow(
              title: 'My Submitted Reports',
              subtitle: 'Complaints, suggested fixes & screenshots',
              chevron: true,
              onTap: () => showMyReportsSheet(context),
            ),
            AMRow(title: 'Version', value: _version, onTap: _onVersionTap),
            AMRow(
              title: 'Check for Updates',
              chevron: true,
              onTap: _checkForUpdates,
            ),
            AMRow(
              title: 'Open Source Licenses',
              chevron: true,
              onTap: () => showLicensePage(context: context),
            ),
          ],
        ),
      ],
    );
  }
}

```

---

# AppShell — Bundle Baseline

`mobile/lib/views/shell_screen.dart`

Use this variant ONLY if it matches your current baseline.

```dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../design_system/widgets/apple_glass.dart';
import '../design_system/widgets/reference_music_dock.dart';
import '../design_system/zen.dart';
import '../models/track.dart';
import '../services/album_resolver.dart';
import '../services/dock_visibility.dart';
import '../services/player_state.dart';
import '../services/room_deep_links.dart';
import '../services/search_nav.dart';
import '../services/update_service.dart';
import '../services/system_notification_service.dart';
import 'insights/insights_screen.dart';
import '../features/playlists/domain/playlist_models.dart';
import '../features/replay/presentation/v2/replay_host_adapter.dart';
import '../features/replay/data/replay_journal_reader.dart';
import '../utils/media_normalizer.dart';
import 'details/album_screen.dart';
import 'details/artist_screen.dart';
import '../atlas/atlas.dart';
import 'device/device_screen.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'player/player_shell.dart';
import 'search/search_screen.dart';
import 'room_together/room_together_screen.dart';

/// AppShell: 4 tabs, an Apple Music style liquid-glass dock (slide-to-switch lens +
/// round search button) and the persistent morphing PlayerShell whose mini player
/// floats as a glass pill right above the dock.
/// Scope allowing descendant sheets and modals to open pages inside the active tab navigator
/// without covering or hiding the bottom dock and mini player.
class ShellNavigationScope extends InheritedWidget {
  const ShellNavigationScope({
    super.key,
    required this.openInActiveTab,
    required this.closePlayerSheet,
    required super.child,
  });

  final void Function(Widget page) openInActiveTab;
  final VoidCallback closePlayerSheet;

  static void Function(Widget page)? _activeOpenInTab;

  static ShellNavigationScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellNavigationScope>();

  /// Opens [page] inside the currently active tab navigator, even when called
  /// from a root-navigator modal/sheet or overlay above [ShellScreen].
  static bool openPage(BuildContext context, Widget page) {
    final scope = of(context);
    if (scope != null) {
      scope.openInActiveTab(page);
      return true;
    }
    final active = _activeOpenInTab;
    if (active != null) {
      active(page);
      return true;
    }
    return false;
  }

  @override
  bool updateShouldNotify(ShellNavigationScope oldWidget) => false;
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _TabRouteObserver extends NavigatorObserver {
  _TabRouteObserver(this.onDepthChanged);
  final ValueChanged<int> onDepthChanged;
  int _depth = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null) {
      _depth++;
      onDepthChanged(_depth);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute != null) {
      _depth = math.max(0, _depth - 1);
      if (previousRoute.isFirst) {
        _depth = 0;
      }
      onDepthChanged(_depth);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _depth = math.max(0, _depth - 1);
    if (previousRoute?.isFirst == true) {
      _depth = 0;
    }
    onDepthChanged(_depth);
  }
}

class _ShellScreenState extends State<ShellScreen>
    with SingleTickerProviderStateMixin {
  // Floating dock geometry (Apple Music: 54pt glass pill + round search).
  static const double _navHeight = 54;
  static const double _navMargin = 8; // minimal bottom gap above gesture pill
  static const double _miniGap = 6; // distance between mini player and dock

  int _currentIndex = 0;
  int _prevIndex = 0; // tab to return to when "back" is tapped
  late final AnimationController _dockController;
  final _appearance = LiquidGlassController.instance;
  bool get _referenceDock => _appearance.musicDock.value;

  void _onDockAppearanceChanged() {
    if (!mounted) return;
    // Both styles share the existing PlayerShell. Restore the resting layout
    // before applying the new dock mode; no controls are rebuilt or replaced.
    _dockController.stop();
    if (_dockController.value != 1.0) _dockController.value = 1.0;
    setState(() {});
  }
  final List<int> _tabDepths = [0, 0, 0, 0];
  final List<int> _tabHistory = [];
  DateTime? _lastBackPress;
  final GlobalKey<PlayerShellState> _playerShellKey =
      GlobalKey<PlayerShellState>();
  StreamSubscription<String>? _notifSub;

  final List<GlobalKey<NavigatorState>> _navKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  late final List<Widget> _tabNavigators = [
    _buildTabNav(0, const HomeScreen()),
    _buildTabNav(1, const DeviceScreen()),
    _buildTabNav(2, const LibraryScreen()),
    _buildTabNav(3, SearchScreen(onBack: _onSearchBack)),
  ];

  void _onDockSelect(int i) {
    if (i == 3) {
      if (_currentIndex != 3) {
        _prevIndex = _currentIndex;
        // Coming to search from another page: reset search stack to default page
        if (_navKeys[3].currentState?.canPop() ?? false) {
          _navKeys[3].currentState?.popUntil((r) => r.isFirst);
        }
        SearchNav.phase.value = SearchPhase.off;
        _select(3);
      } else {
        // User is ALREADY on the Search tab:
        // 1. If deep in a pushed subpage (artist, album, etc.), pop back to default landing page
        if (_navKeys[3].currentState?.canPop() ?? false) {
          _navKeys[3].currentState?.popUntil((r) => r.isFirst);
          SearchNav.phase.value = SearchPhase.off;
          ZenHaptics.light();
          return;
        }
        // 2. Toggle between typing search mode and default landing page
        if (SearchNav.phase.value == SearchPhase.typing) {
          SearchNav.phase.value = SearchPhase.off;
        } else {
          SearchNav.phase.value = SearchPhase.typing;
        }
        ZenHaptics.light();
      }
    } else {
      // Switching to other tabs: reset search stack so returning later shows default page
      if (_currentIndex == 3 || (_navKeys[3].currentState?.canPop() ?? false)) {
        _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
      _select(i);
    }
  }

  void _onSearchBack() {
    if (_navKeys[3].currentState?.canPop() ?? false) {
      _navKeys[3].currentState?.popUntil((r) => r.isFirst);
    }
    SearchNav.phase.value = SearchPhase.off;
    _select(_prevIndex);
  }

  @override
  void initState() {
    super.initState();
    ShellNavigationScope._activeOpenInTab = _openInActiveTab;
    _dockController = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 320),
    );
    _appearance.musicDock.addListener(_onDockAppearanceChanged);
    RoomDeepLinks.instance.addListener(_onRoomDeepLink);
    RoomDeepLinks.instance.start().then((_) {
      if (mounted) _onRoomDeepLink();
    });

    _notifSub = SystemNotificationService.instance.onDeepLinkOpened
        .listen(_handleNotificationDeepLink);

    // Automatic background update verification & smart engagement checks
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final info = await UpdateService.instance.checkForUpdate(silent: true);
      if (!mounted) return;
      if (info != null &&
          info.hasUpdate &&
          !UpdateService.instance.hasDismissedPrompt) {
        UpdateService.instance.showUpdateSheet(context, info);
      }

      _runPeriodicEngagementChecks();
    });
  }

  void _handleNotificationDeepLink(String uri) {
    if (!mounted) return;
    final u = uri.trim();
    if (u == 'zenify://atlas') {
      _openInActiveTab(const AtlasScreen());
      SystemNotificationService.instance.recordAtlasVisit();
    } else if (u == 'zenify://replay' || u.startsWith('zenify://match/')) {
      _openInActiveTab(const InsightsScreen());
      SystemNotificationService.instance.recordReplayVisit();
    } else if (u.startsWith('zenify://gift/')) {
      final token = u.substring('zenify://gift/'.length).split('?').first.trim();
      if (token.isNotEmpty) {
        final host = AppReplayHost(playerState: context.read<PlayerState>());
        host.fetchGift(token).then((gift) {
          if (!mounted || gift == null) return;
          host.playTracks(
            [
              PlaylistTrack(
                trackId: gift.trackId,
                title: gift.title,
                artist: gift.artist,
                album: '',
                coverUrl: gift.coverUrl,
                durationSec: 210,
              ),
            ],
            title: 'Gift from ${gift.senderName}',
          );
          IslandNotifier.instance.show(
            IslandNotification(
              id: 'gift_$token',
              title: 'Gift from ${gift.senderName}',
              body: gift.note.isNotEmpty ? '${gift.title} — "${gift.note}"' : gift.title,
              leading: const Icon(CupertinoIcons.gift_fill, color: Color(0xFFE9C46A), size: 18),
            ),
          );
        });
      }
    } else if (u == 'zenify://update') {
      UpdateService.instance.checkForUpdate(silent: false).then((info) {
        if (mounted && info != null && info.hasUpdate) {
          UpdateService.instance.showUpdateSheet(context, info);
        }
      });
    } else if (u == 'zenify://downloads') {
      _select(2); // Library tab
    } else if (u.startsWith('zenify://room/')) {
      _openInActiveTab(const RoomTogetherScreen());
    }
  }

  Future<void> _runPeriodicEngagementChecks() async {
    await Future.delayed(const Duration(seconds: 4));
    if (!mounted) return;

    // 1. App Update system notification check
    final info = UpdateService.instance.availableUpdate;
    if (info != null && info.hasUpdate) {
      await SystemNotificationService.instance.notifyAppUpdate(
        latestVersion: info.latestVersion,
        releaseNotes: info.releaseNotes,
      );
    }

    if (!mounted) return;

    // 2. Unexplored Music Atlas discovery check
    await SystemNotificationService.instance.notifyAtlasDiscovery();

    if (!mounted) return;

    // 3. Replay Insights & Sunday Digest check
    try {
      final events = await ReplayJournalReader.readAll();
      final totalMins = events.fold<int>(
        0,
        (sum, e) => sum + (e.listenedMs ~/ 60000),
      );
      await SystemNotificationService.instance.notifyReplayInsights(
        totalMinutes: totalMins,
      );
      await SystemNotificationService.instance.notifySundayDigest(
        hours: totalMins / 60.0,
      );
    } catch (_) {}
  }

  void _onRoomDeepLink() {
    if (RoomDeepLinks.instance.pending == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || RoomDeepLinks.instance.pending == null) return;
      _openInActiveTab(const RoomTogetherScreen());
    });
  }

  @override
  void dispose() {
    if (identical(ShellNavigationScope._activeOpenInTab, _openInActiveTab)) {
      ShellNavigationScope._activeOpenInTab = null;
    }
    _notifSub?.cancel();
    RoomDeepLinks.instance.removeListener(_onRoomDeepLink);
    _appearance.musicDock.removeListener(_onDockAppearanceChanged);
    _dockController.dispose();
    super.dispose();
  }

  void _onTabDepthChanged(int tabIndex, int depth) {
    _tabDepths[tabIndex] = depth;
    // Keep bottom navigation dock persistent across all pages and tabs.
    if (depth == 0) {
      DockVisibility.reset();
      _dockController.stop();
      _dockController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      if (mounted) setState(() {});
    } else {
      if (_dockController.value != 1.0) {
        _dockController.value = 1.0;
      }
    }
  }

  Widget _buildTabNav(int index, Widget root) {
    return Navigator(
      key: _navKeys[index],
      observers: [_TabRouteObserver((d) => _onTabDepthChanged(index, d))],
      onGenerateRoute: (settings) =>
          ZenPageRoute(builder: (_) => root, settings: settings),
    );
  }

  void _openInActiveTab(Widget page) {
    // Pop any root modals/dialogs stacked above ShellScreen so the active tab is visible.
    final rootRoute = ModalRoute.of(context);
    final rootNav = Navigator.of(context, rootNavigator: true);
    if (rootRoute != null && !rootRoute.isCurrent) {
      rootNav.popUntil((r) => r == rootRoute || r.isFirst);
    }
    DockVisibility.reset();
    final player = _playerShellKey.currentState;
    if (player != null && player.isOpen) {
      player.closeSheet();
    }
    if (_dockController.value != 1.0) {
      _dockController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    _navKeys[_currentIndex].currentState?.push(
      ZenPageRoute(builder: (_) => page),
    );
  }

  void _select(int index) {
    if (index == _currentIndex) {
      ZenHaptics.light();
      if (_navKeys[index].currentState?.canPop() ?? false) {
        _navKeys[index].currentState?.popUntil((r) => r.isFirst);
      }
      if (index == 3) {
        SearchNav.phase.value = SearchPhase.off;
      }
      DockVisibility.reset();
      if (_dockController.value != 1.0) {
        _dockController.value = 1.0;
      }
      return;
    }
    // If leaving search tab to another tab, reset search navigator to default
    if (_currentIndex == 3 && (_navKeys[3].currentState?.canPop() ?? false)) {
      _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      SearchNav.phase.value = SearchPhase.off;
    }
    // If switching to search tab, ensure it is at default root page
    if (index == 3) {
      if (_navKeys[3].currentState?.canPop() ?? false) {
        _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _tabHistory.remove(_currentIndex);
    _tabHistory.add(_currentIndex);
    setState(() => _currentIndex = index);
    if (index == 1) {
      SystemNotificationService.instance.recordAtlasVisit();
    }
    DockVisibility.reset();
    if (_dockController.value != 1.0) {
      _dockController.value = 1.0;
    }
  }

  Future<void> _handleBack() async {
    // 0. Full player sheet (or a sub-panel like lyrics/queue) closes first.
    final player = _playerShellKey.currentState;
    if (player != null && player.isOpen) {
      if (player.isPanelOpen) {
        player.closePanel();
      } else {
        player.closeSheet();
      }
      return;
    }

    // 1. Pop nested subpages in the active tab.
    final currentNav = _navKeys[_currentIndex].currentState;
    if (currentNav != null && currentNav.canPop()) {
      currentNav.maybePop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (currentNav.canPop() == false)) {
          DockVisibility.reset();
          _dockController.stop();
          _dockController.animateTo(
            1.0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
          setState(() {});
        }
      });
      return;
    }

    // If on search tab and typing search is active, dismiss it back to default page.
    if (_currentIndex == 3 && SearchNav.phase.value == SearchPhase.typing) {
      SearchNav.phase.value = SearchPhase.off;
      return;
    }

    // 2. When end of inner navigation stack is reached, navigate back to the Home page.
    // The app should ONLY consider exiting when the user is already on the Home page.
    if (_currentIndex != 0) {
      _tabHistory.clear();
      _select(0);
      return;
    }

    // 3. User is already on the Home page at root: double-back-to-exit guard.
    final now = DateTime.now();
    if (_lastBackPress == null ||
        now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      ZenHaptics.light();

      final scaffoldMessenger = ScaffoldMessenger.of(context);
      scaffoldMessenger.hideCurrentSnackBar();

      final safeBottom = MediaQuery.paddingOf(context).bottom;
      final hasTrack = context.read<PlayerState>().currentTrack != null;
      // Position snackbar cleanly above the MiniPlayer + bottom dock clearance without overlapping
      final bottomMargin = hasTrack
          ? (safeBottom + _navHeight + _navMargin + _miniGap + 60.0 + 14.0)
          : (safeBottom + _navHeight + _navMargin + 16.0);

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: const Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.arrow_uturn_left,
                size: 14,
                color: Color(0xFFE11D48),
              ),
              SizedBox(width: 8),
              Text(
                'Press back again to exit the app.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xE618181B),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.8,
            ),
          ),
          margin: EdgeInsets.fromLTRB(28, 0, 28, bottomMargin),
        ),
      );
      return;
    }

    // 4. Confirmed double-back exit: stop playback immediately, clear background service & exit.
    try {
      final playerState = context.read<PlayerState>();
      await playerState.stopAndCleanForExit();
    } catch (_) {}
    try {
      await SystemNavigator.pop();
    } catch (_) {}
    exit(0);
  }

  void _goToArtist(dynamic trackOrArtist) {
    final Track? t = trackOrArtist is Track ? trackOrArtist : null;
    final String raw = t != null
        ? (t.artistNames.isNotEmpty ? t.artistNames.first : t.artist)
        : (trackOrArtist is String
              ? trackOrArtist
              : trackOrArtist?.artist?.toString() ?? '');
    final clean = MediaNormalizer.cleanArtistName(raw);
    final split = MediaNormalizer.splitArtistNames(clean);
    final artist = split.isNotEmpty ? split.first : clean;
    final String? browseId =
        (t != null && t.artists.isNotEmpty && t.artists.first.id.isNotEmpty)
        ? t.artists.first.id
        : null;
    if (artist.isNotEmpty && artist != 'Unknown Artist') {
      _openInActiveTab(
        ArtistScreen(
          artistName: artist,
          browseId: browseId,
          imageUrl: t?.coverUrl,
        ),
      );
    }
  }

  void _goToAlbum(dynamic track) {
    final Track? t = track is Track ? track : null;
    final bool isVideoTrack = (t != null && (t.isVideo || Track.detectIsVideo(t.title, t.album) || t.album.toLowerCase() == 'music video')) ||
        (track != null && Track.detectIsVideo(track.title?.toString() ?? '', track.album?.toString() ?? ''));

    final String rawTitle;
    final dynamic rawArtist;
    final String? cover;
    if (t != null) {
      rawTitle = isVideoTrack
          ? t.title
          : ((t.album.isNotEmpty && t.album != 'Single') ? t.album : t.title);
      rawArtist = t.artist;
      cover = t.coverUrl;
    } else {
      final a = track?.album?.toString();
      final trTitle = track?.title?.toString() ?? 'Album';
      rawTitle = isVideoTrack
          ? trTitle
          : ((a != null && a.isNotEmpty && a != 'Single') ? a : trTitle);
      rawArtist = track?.artist;
      cover = track?.coverUrl?.toString();
    }
    final title = isVideoTrack ? MediaNormalizer.cleanTitle(rawTitle) : MediaNormalizer.cleanAlbumTitle(rawTitle);
    final artist = MediaNormalizer.formatArtists(rawArtist);

    // Video songs NEVER redirect to albums — always open the Video Singles page.
    if (isVideoTrack) {
      final vidTrack = (t ??
              Track(
                id: track?.id?.toString() ?? '',
                title: title,
                artist: artist,
                coverUrl: cover ?? '',
                album: 'Music Video',
                isVideo: true,
              ))
          .copyWith(isVideo: true);
      _openInActiveTab(
        AlbumScreen(
          albumTitle: vidTrack.title,
          artistName: vidTrack.artist,
          coverUrl: vidTrack.coverUrl,
          browseId: null,
          initialTracks: [vidTrack],
          isVideo: true,
          isSingle: true,
        ),
      );
      return;
    }

    // A song's album browseId MUST be a real album ID, NEVER a playlist/radio ID.
    final albumBrowseId = AlbumResolver.sanitizeAlbumBrowseId(t?.albumBrowseId);
    final isSingle =
        albumBrowseId == null && AlbumResolver.isSingleReleaseTitle(rawTitle);

    _openInActiveTab(
      AlbumScreen(
        albumTitle: title,
        artistName: artist,
        coverUrl: cover,
        browseId: albumBrowseId,
        initialTracks: t != null ? [t] : null,
        isSingle: isSingle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final hasTrack = context.select<PlayerState, bool>(
      (p) => p.currentTrack != null,
    );

    return ShellNavigationScope(
      openInActiveTab: _openInActiveTab,
      closePlayerSheet: () {
        final player = _playerShellKey.currentState;
        if (player != null && player.isOpen) {
          player.closeSheet();
        }
      },
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _handleBack();
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          extendBody: true,
          backgroundColor: Zen.bg,
          body: ValueListenableBuilder<bool>(
            valueListenable: DockVisibility.hideNavDockNotifier,
            builder: (context, hideDocks, _) {
              return AnimatedBuilder(
                animation: _dockController,
                builder: (context, _) {
                  final dockProgress = hasTrack && !_referenceDock ? _dockController.value : 1.0;
                  // Interpolate mini player bottom:
                  // At dockProgress == 1.0 (resting): _navHeight + _navMargin + _miniGap
                  // At dockProgress == 0.0 (three-dock): _navMargin (flush with left and right docks)
                  final miniBottom = ui.lerpDouble(
                    _navMargin,
                    _navHeight + _navMargin + _miniGap,
                    dockProgress,
                  )!;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. Tab views with intelligent scroll awareness & persistent nested Navigators.
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            // Ignore horizontal lists (albums, artists, pills, shelves, filter tabs)
                            if (notification.metrics.axis != Axis.vertical) {
                              return false;
                            }

                            if (_referenceDock) return false;
                            final player = _playerShellKey.currentState;
                            if (player != null && player.isOpen) return false;

                            // Always restore dock near the top of the page
                            if (notification.metrics.pixels <= 15) {
                              if (_dockController.value < 1.0 &&
                                  !_dockController.isAnimating) {
                                _dockController.animateTo(
                                  1.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                );
                              }
                              return false;
                            }

                            if (notification is ScrollUpdateNotification) {
                              final delta = notification.scrollDelta ?? 0.0;
                              if (delta > 1.5 &&
                                  notification.metrics.pixels > 20) {
                                // User is scrolling down: immediately morph into three-dock island layout
                                if (_dockController.value > 0.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              } else if (delta < -3.0) {
                                // User scrolls up: restore to resting dock + floating mini player
                                if (_dockController.value < 1.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    1.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              }
                            } else if (notification is UserScrollNotification) {
                              if (notification.direction ==
                                      ScrollDirection.reverse &&
                                  notification.metrics.pixels > 20) {
                                if (_dockController.value > 0.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              } else if (notification.direction ==
                                  ScrollDirection.forward) {
                                if (_dockController.value < 1.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    1.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              }
                            }
                            return false;
                          },
                          child: ValueListenableBuilder<bool>(
                            valueListenable: PlayerShell.isPlayerOpenNotifier,
                            builder: (_, isPlayerOpen, child) => IgnorePointer(
                              ignoring: isPlayerOpen,
                              child: TickerMode(
                                enabled: !isPlayerOpen,
                                child: child!,
                              ),
                            ),
                            child: _AnimatedTabStack(
                              index: _currentIndex,
                              children: _tabNavigators,
                            ),
                          ),
                        ),
                      ),

                      // 2. Apple Music style glass dock (morphs between full tabs and squircle explore + search buttons).
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: safeBottom + _navMargin,
                        child: AnimatedSlide(
                          offset: hideDocks
                              ? const Offset(0, 3.0)
                              : Offset.zero,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeInOutCubic,
                          child: AnimatedOpacity(
                            opacity: hideDocks ? 0.0 : 1.0,
                            duration: const Duration(milliseconds: 200),
                            child: RepaintBoundary(
                              child: ValueListenableBuilder<double>(
                                valueListenable: PlayerShell.sheetProgress,
                                child: ValueListenableBuilder<SearchPhase>(
                                  valueListenable: SearchNav.phase,
                                  builder: (_, phase, _) => _referenceDock
                                      ? ReferenceMusicDock(height: _navHeight, index: _currentIndex, onSelect: _onDockSelect)
                                      : AppleDock(
                                    height: _navHeight,
                                    index: _currentIndex,
                                    searchExpanded: false,
                                    dockProgress: dockProgress,
                                    onSelect: _onDockSelect,
                                    onBack: _onSearchBack,
                                    onSearchTap: () {
                                      if (SearchNav.phase.value ==
                                          SearchPhase.typing) {
                                        SearchNav.phase.value = SearchPhase.off;
                                      } else {
                                        SearchNav.phase.value =
                                            SearchPhase.typing;
                                      }
                                    },
                                    onRestoreDockTap: () {
                                      _dockController.animateTo(
                                        1.0,
                                        duration: const Duration(
                                          milliseconds: 280,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      );
                                    },
                                  ),
                                ),
                                builder: (_, p, child) {
                                  final k = Curves.easeOut.transform(
                                    (p / 0.2).clamp(0.0, 1.0),
                                  );
                                  return IgnorePointer(
                                    ignoring: hideDocks || k > 0.5,
                                    child: Opacity(
                                      opacity: 1 - k,
                                      child: Transform.translate(
                                        offset: Offset(0, 90 * k),
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 3. Morphing PlayerShell (mini player pill morphs into center island).
                      Positioned.fill(
                        child: ValueListenableBuilder<bool>(
                          valueListenable:
                              DockVisibility.hideMiniPlayerNotifier,
                          builder: (_, hideMini, _) => PlayerShell(
                            key: _playerShellKey,
                            hideMini: hideMini,
                            dockProgress: dockProgress,
                            miniBottomOffset: miniBottom,
                            onGoToArtist: _goToArtist,
                            onGoToAlbum: _goToAlbum,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Keeps state and scroll position of all tabs while smoothly animating
/// tab switches with an Apple-style subtle direction-aware fluid spring and fade.
class _AnimatedTabStack extends StatefulWidget {
  const _AnimatedTabStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_AnimatedTabStack> createState() => _AnimatedTabStackState();
}

class _AnimatedTabStackState extends State<_AnimatedTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _prevIndex = 0;

  @override
  void initState() {
    super.initState();
    _prevIndex = widget.index;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(_AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _prevIndex = oldWidget.index;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isForward = widget.index >= _prevIndex;
    final double slideSign = isForward ? 1.0 : -1.0;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        final double slideOffset = (1.0 - t) * 0.025 * slideSign;

        final double opacity = t.clamp(0.0, 1.0);
        final Widget childWidget = FractionalTranslation(
          translation: Offset(slideOffset, 0),
          child: Transform.scale(
            scale: 0.992 + 0.008 * t,
            alignment: Alignment.center,
            child: child,
          ),
        );
        if (opacity >= 0.999) return childWidget;
        return Opacity(
          opacity: opacity,
          child: childWidget,
        );
      },
      child: IndexedStack(
        index: widget.index,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            DockActiveTabScope(
              isActive: i == widget.index,
              child: TickerMode(
                enabled: i == widget.index,
                child: widget.children[i],
              ),
            ),
        ],
      ),
    );
  }
}

```

---

# AppShell — After Artist Redesign

`mobile/lib/views/shell_screen.dart`

Use this variant ONLY if it matches your current baseline.

```dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../design_system/widgets/reference_music_dock.dart';
import '../models/artist_ref.dart';
import '../design_system/widgets/apple_glass.dart';
import '../design_system/zen.dart';
import '../models/track.dart';
import '../services/album_resolver.dart';
import '../services/dock_visibility.dart';
import '../services/player_state.dart';
import '../services/room_deep_links.dart';
import '../services/search_nav.dart';
import '../services/update_service.dart';
import '../services/system_notification_service.dart';
import 'insights/insights_screen.dart';
import '../features/playlists/domain/playlist_models.dart';
import '../features/replay/presentation/v2/replay_host_adapter.dart';
import '../features/replay/data/replay_journal_reader.dart';
import '../utils/media_normalizer.dart';
import 'details/album_screen.dart';
import 'details/artist_screen.dart';
import '../atlas/atlas.dart';
import 'device/device_screen.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'player/player_shell.dart';
import 'search/search_screen.dart';
import 'room_together/room_together_screen.dart';

/// AppShell: 4 tabs, an Apple Music style liquid-glass dock (slide-to-switch lens +
/// round search button) and the persistent morphing PlayerShell whose mini player
/// floats as a glass pill right above the dock.
/// Scope allowing descendant sheets and modals to open pages inside the active tab navigator
/// without covering or hiding the bottom dock and mini player.
class ShellNavigationScope extends InheritedWidget {
  const ShellNavigationScope({
    super.key,
    required this.openInActiveTab,
    required this.closePlayerSheet,
    required super.child,
  });

  final void Function(Widget page) openInActiveTab;
  final VoidCallback closePlayerSheet;

  static void Function(Widget page)? _activeOpenInTab;

  static ShellNavigationScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellNavigationScope>();

  /// Opens [page] inside the currently active tab navigator, even when called
  /// from a root-navigator modal/sheet or overlay above [ShellScreen].
  static bool openPage(BuildContext context, Widget page) {
    final scope = of(context);
    if (scope != null) {
      scope.openInActiveTab(page);
      return true;
    }
    final active = _activeOpenInTab;
    if (active != null) {
      active(page);
      return true;
    }
    return false;
  }

  @override
  bool updateShouldNotify(ShellNavigationScope oldWidget) => false;
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _TabRouteObserver extends NavigatorObserver {
  _TabRouteObserver(this.onDepthChanged);
  final ValueChanged<int> onDepthChanged;
  int _depth = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null) {
      _depth++;
      onDepthChanged(_depth);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute != null) {
      _depth = math.max(0, _depth - 1);
      if (previousRoute.isFirst) {
        _depth = 0;
      }
      onDepthChanged(_depth);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _depth = math.max(0, _depth - 1);
    if (previousRoute?.isFirst == true) {
      _depth = 0;
    }
    onDepthChanged(_depth);
  }
}

class _ShellScreenState extends State<ShellScreen>
    with SingleTickerProviderStateMixin {
  // Floating dock geometry (Apple Music: 54pt glass pill + round search).
  static const double _navHeight = 54;
  static const double _navMargin = 8; // minimal bottom gap above gesture pill
  static const double _miniGap = 6; // distance between mini player and dock

  bool _artistHandoff = false;

  void _onPlayerVisibilityChanged() {
    if (!PlayerShell.isPlayerOpenNotifier.value && _artistHandoff && mounted) {
      setState(() => _artistHandoff = false);
    }
  }

  int _currentIndex = 0;
  int _prevIndex = 0; // tab to return to when "back" is tapped
  late final AnimationController _dockController;
  final _appearance = LiquidGlassController.instance;
  bool get _referenceDock => _appearance.musicDock.value;

  void _onDockAppearanceChanged() {
    if (!mounted) return;
    // Both styles share the existing PlayerShell. Restore the resting layout
    // before applying the new dock mode; no controls are rebuilt or replaced.
    _dockController.stop();
    if (_dockController.value != 1.0) _dockController.value = 1.0;
    setState(() {});
  }
  final List<int> _tabDepths = [0, 0, 0, 0];
  final List<int> _tabHistory = [];
  DateTime? _lastBackPress;
  final GlobalKey<PlayerShellState> _playerShellKey =
      GlobalKey<PlayerShellState>();
  StreamSubscription<String>? _notifSub;

  final List<GlobalKey<NavigatorState>> _navKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  late final List<Widget> _tabNavigators = [
    _buildTabNav(0, const HomeScreen()),
    _buildTabNav(1, const DeviceScreen()),
    _buildTabNav(2, const LibraryScreen()),
    _buildTabNav(3, SearchScreen(onBack: _onSearchBack)),
  ];

  void _onDockSelect(int i) {
    if (i == 3) {
      if (_currentIndex != 3) {
        _prevIndex = _currentIndex;
        // Coming to search from another page: reset search stack to default page
        if (_navKeys[3].currentState?.canPop() ?? false) {
          _navKeys[3].currentState?.popUntil((r) => r.isFirst);
        }
        SearchNav.phase.value = SearchPhase.off;
        _select(3);
      } else {
        // User is ALREADY on the Search tab:
        // 1. If deep in a pushed subpage (artist, album, etc.), pop back to default landing page
        if (_navKeys[3].currentState?.canPop() ?? false) {
          _navKeys[3].currentState?.popUntil((r) => r.isFirst);
          SearchNav.phase.value = SearchPhase.off;
          ZenHaptics.light();
          return;
        }
        // 2. Toggle between typing search mode and default landing page
        if (SearchNav.phase.value == SearchPhase.typing) {
          SearchNav.phase.value = SearchPhase.off;
        } else {
          SearchNav.phase.value = SearchPhase.typing;
        }
        ZenHaptics.light();
      }
    } else {
      // Switching to other tabs: reset search stack so returning later shows default page
      if (_currentIndex == 3 || (_navKeys[3].currentState?.canPop() ?? false)) {
        _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
      _select(i);
    }
  }

  void _onSearchBack() {
    if (_navKeys[3].currentState?.canPop() ?? false) {
      _navKeys[3].currentState?.popUntil((r) => r.isFirst);
    }
    SearchNav.phase.value = SearchPhase.off;
    _select(_prevIndex);
  }

  @override
  void initState() {
    super.initState();
    ShellNavigationScope._activeOpenInTab = _openInActiveTab;
    PlayerShell.isPlayerOpenNotifier.addListener(_onPlayerVisibilityChanged);
    _dockController = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 320),
    );
    _appearance.musicDock.addListener(_onDockAppearanceChanged);
    RoomDeepLinks.instance.addListener(_onRoomDeepLink);
    RoomDeepLinks.instance.start().then((_) {
      if (mounted) _onRoomDeepLink();
    });

    _notifSub = SystemNotificationService.instance.onDeepLinkOpened
        .listen(_handleNotificationDeepLink);

    // Automatic background update verification & smart engagement checks
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final info = await UpdateService.instance.checkForUpdate(silent: true);
      if (!mounted) return;
      if (info != null &&
          info.hasUpdate &&
          !UpdateService.instance.hasDismissedPrompt) {
        UpdateService.instance.showUpdateSheet(context, info);
      }

      _runPeriodicEngagementChecks();
    });
  }

  void _handleNotificationDeepLink(String uri) {
    if (!mounted) return;
    final u = uri.trim();
    if (u == 'zenify://atlas') {
      _openInActiveTab(const AtlasScreen());
      SystemNotificationService.instance.recordAtlasVisit();
    } else if (u == 'zenify://replay' || u.startsWith('zenify://match/')) {
      _openInActiveTab(const InsightsScreen());
      SystemNotificationService.instance.recordReplayVisit();
    } else if (u.startsWith('zenify://gift/')) {
      final token = u.substring('zenify://gift/'.length).split('?').first.trim();
      if (token.isNotEmpty) {
        final host = AppReplayHost(playerState: context.read<PlayerState>());
        host.fetchGift(token).then((gift) {
          if (!mounted || gift == null) return;
          host.playTracks(
            [
              PlaylistTrack(
                trackId: gift.trackId,
                title: gift.title,
                artist: gift.artist,
                album: '',
                coverUrl: gift.coverUrl,
                durationSec: 210,
              ),
            ],
            title: 'Gift from ${gift.senderName}',
          );
          IslandNotifier.instance.show(
            IslandNotification(
              id: 'gift_$token',
              title: 'Gift from ${gift.senderName}',
              body: gift.note.isNotEmpty ? '${gift.title} — "${gift.note}"' : gift.title,
              leading: const Icon(CupertinoIcons.gift_fill, color: Color(0xFFE9C46A), size: 18),
            ),
          );
        });
      }
    } else if (u == 'zenify://update') {
      UpdateService.instance.checkForUpdate(silent: false).then((info) {
        if (mounted && info != null && info.hasUpdate) {
          UpdateService.instance.showUpdateSheet(context, info);
        }
      });
    } else if (u == 'zenify://downloads') {
      _select(2); // Library tab
    } else if (u.startsWith('zenify://room/')) {
      _openInActiveTab(const RoomTogetherScreen());
    }
  }

  Future<void> _runPeriodicEngagementChecks() async {
    await Future.delayed(const Duration(seconds: 4));
    if (!mounted) return;

    // 1. App Update system notification check
    final info = UpdateService.instance.availableUpdate;
    if (info != null && info.hasUpdate) {
      await SystemNotificationService.instance.notifyAppUpdate(
        latestVersion: info.latestVersion,
        releaseNotes: info.releaseNotes,
      );
    }

    if (!mounted) return;

    // 2. Unexplored Music Atlas discovery check
    await SystemNotificationService.instance.notifyAtlasDiscovery();

    if (!mounted) return;

    // 3. Replay Insights & Sunday Digest check
    try {
      final events = await ReplayJournalReader.readAll();
      final totalMins = events.fold<int>(
        0,
        (sum, e) => sum + (e.listenedMs ~/ 60000),
      );
      await SystemNotificationService.instance.notifyReplayInsights(
        totalMinutes: totalMins,
      );
      await SystemNotificationService.instance.notifySundayDigest(
        hours: totalMins / 60.0,
      );
    } catch (_) {}
  }

  void _onRoomDeepLink() {
    if (RoomDeepLinks.instance.pending == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || RoomDeepLinks.instance.pending == null) return;
      _openInActiveTab(const RoomTogetherScreen());
    });
  }

  @override
  void dispose() {
    if (identical(ShellNavigationScope._activeOpenInTab, _openInActiveTab)) {
      ShellNavigationScope._activeOpenInTab = null;
    }
    PlayerShell.isPlayerOpenNotifier.removeListener(_onPlayerVisibilityChanged);
    _notifSub?.cancel();
    RoomDeepLinks.instance.removeListener(_onRoomDeepLink);
    _appearance.musicDock.removeListener(_onDockAppearanceChanged);
    _dockController.dispose();
    super.dispose();
  }

  void _onTabDepthChanged(int tabIndex, int depth) {
    _tabDepths[tabIndex] = depth;
    // Keep bottom navigation dock persistent across all pages and tabs.
    if (depth == 0) {
      DockVisibility.reset();
      _dockController.stop();
      _dockController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      if (mounted) setState(() {});
    } else {
      if (!_artistHandoff && _dockController.value != 1.0) {
        _dockController.value = 1.0;
      }
    }
  }

  Widget _buildTabNav(int index, Widget root) {
    return Navigator(
      key: _navKeys[index],
      observers: [_TabRouteObserver((d) => _onTabDepthChanged(index, d))],
      onGenerateRoute: (settings) =>
          ZenPageRoute(builder: (_) => root, settings: settings),
    );
  }

  void _openInActiveTab(Widget page) {
    // Pop any root modals/dialogs stacked above ShellScreen so the active tab is visible.
    final rootRoute = ModalRoute.of(context);
    final rootNav = Navigator.of(context, rootNavigator: true);
    if (rootRoute != null && !rootRoute.isCurrent) {
      rootNav.popUntil((r) => r == rootRoute || r.isFirst);
    }
    DockVisibility.reset();
    final player = _playerShellKey.currentState;
    final artistHandoff = page is ArtistScreen && (player?.isOpen ?? false);
    if (artistHandoff && PlayerShell.isPlayerOpenNotifier.value && !_artistHandoff && mounted) {
      setState(() => _artistHandoff = true);
    }
    // Mount the destination behind the player; its route can animate during the cover flight.
    if (_dockController.value != 1.0) {
      _dockController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    _navKeys[_currentIndex].currentState?.push(
      ZenPageRoute(builder: (_) => page,
        pageType: artistHandoff ? ZenPageType.fade : null),
    );
    if (player != null && player.isOpen) player.closeSheet(artistHandoff: artistHandoff);
  }

  void _select(int index) {
    if (index == _currentIndex) {
      ZenHaptics.light();
      if (_navKeys[index].currentState?.canPop() ?? false) {
        _navKeys[index].currentState?.popUntil((r) => r.isFirst);
      }
      if (index == 3) {
        SearchNav.phase.value = SearchPhase.off;
      }
      DockVisibility.reset();
      if (_dockController.value != 1.0) {
        _dockController.value = 1.0;
      }
      return;
    }
    // If leaving search tab to another tab, reset search navigator to default
    if (_currentIndex == 3 && (_navKeys[3].currentState?.canPop() ?? false)) {
      _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      SearchNav.phase.value = SearchPhase.off;
    }
    // If switching to search tab, ensure it is at default root page
    if (index == 3) {
      if (_navKeys[3].currentState?.canPop() ?? false) {
        _navKeys[3].currentState?.popUntil((r) => r.isFirst);
      }
      SearchNav.phase.value = SearchPhase.off;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _tabHistory.remove(_currentIndex);
    _tabHistory.add(_currentIndex);
    setState(() => _currentIndex = index);
    if (index == 1) {
      SystemNotificationService.instance.recordAtlasVisit();
    }
    DockVisibility.reset();
    if (_dockController.value != 1.0) {
      _dockController.value = 1.0;
    }
  }

  Future<void> _handleBack() async {
    // 0. Full player sheet (or a sub-panel like lyrics/queue) closes first.
    final player = _playerShellKey.currentState;
    if (player != null && player.isOpen) {
      if (player.isPanelOpen) {
        player.closePanel();
      } else {
        player.closeSheet();
      }
      return;
    }

    // 1. Pop nested subpages in the active tab.
    final currentNav = _navKeys[_currentIndex].currentState;
    if (currentNav != null && currentNav.canPop()) {
      currentNav.maybePop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (currentNav.canPop() == false)) {
          DockVisibility.reset();
          _dockController.stop();
          _dockController.animateTo(
            1.0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
          setState(() {});
        }
      });
      return;
    }

    // If on search tab and typing search is active, dismiss it back to default page.
    if (_currentIndex == 3 && SearchNav.phase.value == SearchPhase.typing) {
      SearchNav.phase.value = SearchPhase.off;
      return;
    }

    // 2. When end of inner navigation stack is reached, navigate back to the Home page.
    // The app should ONLY consider exiting when the user is already on the Home page.
    if (_currentIndex != 0) {
      _tabHistory.clear();
      _select(0);
      return;
    }

    // 3. User is already on the Home page at root: double-back-to-exit guard.
    final now = DateTime.now();
    if (_lastBackPress == null ||
        now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      ZenHaptics.light();

      final scaffoldMessenger = ScaffoldMessenger.of(context);
      scaffoldMessenger.hideCurrentSnackBar();

      final safeBottom = MediaQuery.paddingOf(context).bottom;
      final hasTrack = context.read<PlayerState>().currentTrack != null;
      // Position snackbar cleanly above the MiniPlayer + bottom dock clearance without overlapping
      final bottomMargin = hasTrack
          ? (safeBottom + _navHeight + _navMargin + _miniGap + 60.0 + 14.0)
          : (safeBottom + _navHeight + _navMargin + 16.0);

      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: const Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.arrow_uturn_left,
                size: 14,
                color: Color(0xFFE11D48),
              ),
              SizedBox(width: 8),
              Text(
                'Press back again to exit the app.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xE618181B),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.8,
            ),
          ),
          margin: EdgeInsets.fromLTRB(28, 0, 28, bottomMargin),
        ),
      );
      return;
    }

    // 4. Confirmed double-back exit: stop playback immediately, clear background service & exit.
    try {
      final playerState = context.read<PlayerState>();
      await playerState.stopAndCleanForExit();
    } catch (_) {}
    try {
      await SystemNavigator.pop();
    } catch (_) {}
    exit(0);
  }

  void _goToArtist(dynamic trackOrArtist) {
    final Track? t = trackOrArtist is Track ? trackOrArtist : null;
    final ArtistRef? ref = trackOrArtist is ArtistRef ? trackOrArtist :
        (t != null && t.artists.isNotEmpty ? t.artists.first :
          (t != null && t.resolvedArtists.isNotEmpty ? t.resolvedArtists.first : null));
    final String raw = ref?.name ?? (t != null
        ? (t.artistNames.isNotEmpty ? t.artistNames.first : t.artist)
        : (trackOrArtist is String ? trackOrArtist : trackOrArtist?.artist?.toString() ?? ''));
    final clean = MediaNormalizer.cleanArtistName(raw);
    final split = MediaNormalizer.splitArtistNames(clean);
    final artist = split.isNotEmpty ? split.first : clean;
    final String? browseId = ref != null && ref.id.startsWith('UC') ? ref.id : null;
    if (artist.isNotEmpty && artist != 'Unknown Artist') {
      _openInActiveTab(
        ArtistScreen(
          artistName: artist,
          browseId: browseId,
          imageUrl: ref?.imageUrl,
        ),
      );
    }
  }

  void _goToAlbum(dynamic track) {
    final Track? t = track is Track ? track : null;
    final bool isVideoTrack = (t != null && (t.isVideo || Track.detectIsVideo(t.title, t.album) || t.album.toLowerCase() == 'music video')) ||
        (track != null && Track.detectIsVideo(track.title?.toString() ?? '', track.album?.toString() ?? ''));

    final String rawTitle;
    final dynamic rawArtist;
    final String? cover;
    if (t != null) {
      rawTitle = isVideoTrack
          ? t.title
          : ((t.album.isNotEmpty && t.album != 'Single') ? t.album : t.title);
      rawArtist = t.artist;
      cover = t.coverUrl;
    } else {
      final a = track?.album?.toString();
      final trTitle = track?.title?.toString() ?? 'Album';
      rawTitle = isVideoTrack
          ? trTitle
          : ((a != null && a.isNotEmpty && a != 'Single') ? a : trTitle);
      rawArtist = track?.artist;
      cover = track?.coverUrl?.toString();
    }
    final title = isVideoTrack ? MediaNormalizer.cleanTitle(rawTitle) : MediaNormalizer.cleanAlbumTitle(rawTitle);
    final artist = MediaNormalizer.formatArtists(rawArtist);

    // Video songs NEVER redirect to albums — always open the Video Singles page.
    if (isVideoTrack) {
      final vidTrack = (t ??
              Track(
                id: track?.id?.toString() ?? '',
                title: title,
                artist: artist,
                coverUrl: cover ?? '',
                album: 'Music Video',
                isVideo: true,
              ))
          .copyWith(isVideo: true);
      _openInActiveTab(
        AlbumScreen(
          albumTitle: vidTrack.title,
          artistName: vidTrack.artist,
          coverUrl: vidTrack.coverUrl,
          browseId: null,
          initialTracks: [vidTrack],
          isVideo: true,
          isSingle: true,
        ),
      );
      return;
    }

    // A song's album browseId MUST be a real album ID, NEVER a playlist/radio ID.
    final albumBrowseId = AlbumResolver.sanitizeAlbumBrowseId(t?.albumBrowseId);
    final isSingle =
        albumBrowseId == null && AlbumResolver.isSingleReleaseTitle(rawTitle);

    _openInActiveTab(
      AlbumScreen(
        albumTitle: title,
        artistName: artist,
        coverUrl: cover,
        browseId: albumBrowseId,
        initialTracks: t != null ? [t] : null,
        isSingle: isSingle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final hasTrack = context.select<PlayerState, bool>(
      (p) => p.currentTrack != null,
    );

    return ShellNavigationScope(
      openInActiveTab: _openInActiveTab,
      closePlayerSheet: () {
        final player = _playerShellKey.currentState;
        if (player != null && player.isOpen) {
          player.closeSheet();
        }
      },
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _handleBack();
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          extendBody: true,
          backgroundColor: Zen.bg,
          body: ValueListenableBuilder<bool>(
            valueListenable: DockVisibility.hideNavDockNotifier,
            builder: (context, hideDocks, _) {
              return AnimatedBuilder(
                animation: _dockController,
                builder: (context, _) {
                  final dockProgress = hasTrack && !_referenceDock ? _dockController.value : 1.0;
                  // Interpolate mini player bottom:
                  // At dockProgress == 1.0 (resting): _navHeight + _navMargin + _miniGap
                  // At dockProgress == 0.0 (three-dock): _navMargin (flush with left and right docks)
                  final miniBottom = ui.lerpDouble(
                    _navMargin,
                    _navHeight + _navMargin + _miniGap,
                    dockProgress,
                  )!;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. Tab views with intelligent scroll awareness & persistent nested Navigators.
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            // Ignore horizontal lists (albums, artists, pills, shelves, filter tabs)
                            if (notification.metrics.axis != Axis.vertical) {
                              return false;
                            }

                            if (_referenceDock || _artistHandoff) return false;
                            final player = _playerShellKey.currentState;
                            if (player != null && player.isOpen) return false;

                            // Always restore dock near the top of the page
                            if (notification.metrics.pixels <= 15) {
                              if (_dockController.value < 1.0 &&
                                  !_dockController.isAnimating) {
                                _dockController.animateTo(
                                  1.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                );
                              }
                              return false;
                            }

                            if (notification is ScrollUpdateNotification) {
                              final delta = notification.scrollDelta ?? 0.0;
                              if (delta > 1.5 &&
                                  notification.metrics.pixels > 20) {
                                // User is scrolling down: immediately morph into three-dock island layout
                                if (_dockController.value > 0.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              } else if (delta < -3.0) {
                                // User scrolls up: restore to resting dock + floating mini player
                                if (_dockController.value < 1.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    1.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              }
                            } else if (notification is UserScrollNotification) {
                              if (notification.direction ==
                                      ScrollDirection.reverse &&
                                  notification.metrics.pixels > 20) {
                                if (_dockController.value > 0.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              } else if (notification.direction ==
                                  ScrollDirection.forward) {
                                if (_dockController.value < 1.0 &&
                                    !_dockController.isAnimating) {
                                  _dockController.animateTo(
                                    1.0,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              }
                            }
                            return false;
                          },
                          child: ValueListenableBuilder<bool>(
                            valueListenable: PlayerShell.isPlayerOpenNotifier,
                            builder: (_, isPlayerOpen, child) => IgnorePointer(
                              ignoring: isPlayerOpen,
                              child: TickerMode(
                                enabled: !isPlayerOpen || _artistHandoff,
                                child: child!,
                              ),
                            ),
                            child: _AnimatedTabStack(
                              index: _currentIndex,
                              children: _tabNavigators,
                            ),
                          ),
                        ),
                      ),

                      // 2. Apple Music style glass dock (morphs between full tabs and squircle explore + search buttons).
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: safeBottom + _navMargin,
                        child: AnimatedSlide(
                          offset: hideDocks
                              ? const Offset(0, 3.0)
                              : Offset.zero,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeInOutCubic,
                          child: AnimatedOpacity(
                            opacity: hideDocks ? 0.0 : 1.0,
                            duration: const Duration(milliseconds: 200),
                            child: RepaintBoundary(
                              child: ValueListenableBuilder<double>(
                                valueListenable: PlayerShell.sheetProgress,
                                child: ValueListenableBuilder<SearchPhase>(
                                  valueListenable: SearchNav.phase,
                                  builder: (_, phase, _) => _referenceDock
                                      ? ReferenceMusicDock(height: _navHeight, index: _currentIndex, onSelect: _onDockSelect)
                                      : AppleDock(
                                    height: _navHeight,
                                    index: _currentIndex,
                                    searchExpanded: false,
                                    dockProgress: dockProgress,
                                    onSelect: _onDockSelect,
                                    onBack: _onSearchBack,
                                    onSearchTap: () {
                                      if (SearchNav.phase.value ==
                                          SearchPhase.typing) {
                                        SearchNav.phase.value = SearchPhase.off;
                                      } else {
                                        SearchNav.phase.value =
                                            SearchPhase.typing;
                                      }
                                    },
                                    onRestoreDockTap: () {
                                      _dockController.animateTo(
                                        1.0,
                                        duration: const Duration(
                                          milliseconds: 280,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      );
                                    },
                                  ),
                                ),
                                builder: (_, p, child) {
                                  final k = Curves.easeOut.transform(
                                    (p / 0.2).clamp(0.0, 1.0),
                                  );
                                  return IgnorePointer(
                                    ignoring: hideDocks || k > 0.5,
                                    child: Opacity(
                                      opacity: 1 - k,
                                      child: Transform.translate(
                                        offset: Offset(0, 90 * k),
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 3. Morphing PlayerShell (mini player pill morphs into center island).
                      Positioned.fill(
                        child: ValueListenableBuilder<bool>(
                          valueListenable:
                              DockVisibility.hideMiniPlayerNotifier,
                          builder: (_, hideMini, _) => PlayerShell(
                            key: _playerShellKey,
                            hideMini: hideMini,
                            dockProgress: dockProgress,
                            miniBottomOffset: miniBottom,
                            onGoToArtist: _goToArtist,
                            onGoToAlbum: _goToAlbum,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Keeps state and scroll position of all tabs while smoothly animating
/// tab switches with an Apple-style subtle direction-aware fluid spring and fade.
class _AnimatedTabStack extends StatefulWidget {
  const _AnimatedTabStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_AnimatedTabStack> createState() => _AnimatedTabStackState();
}

class _AnimatedTabStackState extends State<_AnimatedTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _prevIndex = 0;

  @override
  void initState() {
    super.initState();
    _prevIndex = widget.index;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(_AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _prevIndex = oldWidget.index;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isForward = widget.index >= _prevIndex;
    final double slideSign = isForward ? 1.0 : -1.0;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        final double slideOffset = (1.0 - t) * 0.025 * slideSign;

        final double opacity = t.clamp(0.0, 1.0);
        final Widget childWidget = FractionalTranslation(
          translation: Offset(slideOffset, 0),
          child: Transform.scale(
            scale: 0.992 + 0.008 * t,
            alignment: Alignment.center,
            child: child,
          ),
        );
        if (opacity >= 0.999) return childWidget;
        return Opacity(
          opacity: opacity,
          child: childWidget,
        );
      },
      child: IndexedStack(
        index: widget.index,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            DockActiveTabScope(
              isActive: i == widget.index,
              child: TickerMode(
                enabled: i == widget.index,
                child: widget.children[i],
              ),
            ),
        ],
      ),
    );
  }
}

```
