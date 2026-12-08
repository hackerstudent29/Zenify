# Zenify — Optical Liquid Glass v3

## Apply to the previous Liquid Glass update

These four source files are based on the exact previous `Zenify_Liquid_Glass_Complete_Source.md` versions of `apple_glass.dart` and `glass_customizer_screen.dart`. Replace the two existing files and create the two new files. Keep all the other previous changes (including `settings_screen.dart`, `reference_music_dock.dart`, `glass_surface.dart`, and your chosen AppShell). Do not overwrite the artist page, PlayerShell, Dynamic Island or playback files.

Register the shader under your **existing** `flutter:` block in `mobile/pubspec.yaml`. If there is already a `shaders:` list, append the entry instead of duplicating the key:

```yaml
flutter:
  shaders:
    - shaders/zenify_liquid_lens.frag
```

The pubspec itself was not supplied, so it is not replaced. No third-party package is introduced. A Flutter SDK exposing `dart:ui.ImageFilter.shader` and `ImageFilter.isShaderFilterSupported` is required to compile this version. A supported Impeller backend is required for the optical shader at runtime; incompatible renderers use the previous blur material. An old SDK lacking these APIs must be upgraded or retain the previous renderer.

```powershell
cd mobile
flutter pub get
dart format lib/design_system/widgets/apple_glass.dart lib/design_system/widgets/liquid_lens_backdrop.dart lib/views/settings/glass_customizer_screen.dart
flutter analyze
flutter run --profile
```

The optional patch applies from the repository root after the previous Liquid Glass update (`git apply --check` then `git apply`). It does not include the pubspec edit.

## What changed

- Spatial distortion of the actual backdrop in a rounded-edge band, mild central magnification, anisotropic nine-tap diffusion, saturation in the same pass, and independent directional rim paint. Foreground icons, text and artwork are outside the shader pass. No repeated screen captures, timer or continuously animated texture. Shader program is shared; shader instances and uniforms are per surface and filters are cached by dimensions and material values.
- Existing `refraction` preference now means lens displacement as well as a restrained optical rim. Clear/tinted/light settings and the existing solid fallback remain; light and tinted fills transmit more of the background. Preserved existing preferences; select Reset or Liquid Glass preset for the new defaults. Use the Lens distortion slider independently of diffusion and edge light.
- Persistent, collapsible bottom preview with responsive sizing, artwork/light/text samples with line detail, playback/dock demonstrations, and renderer status. It is a sibling of the scrolling controls rather than a row in the scrolling list. On very short viewports the preview automatically collapses to leave room for settings.
- Both dock styles, settings navigation, Dynamic Island and mini-player geometry/buttons/actions remain unchanged. Any surface already using the common AppleGlass/LiquidGlass renderer inherits the new material. Specialised surfaces bypassing that renderer are not migrated.

## Verification and limits

- Exact prior baseline files matched the prior source document; patch applied cleanly against those two files, and all four output files matched. Basic lexical delimiter checks passed. Flutter, Dart and a GLSL validator are not installed here; the app and shader have not been compiled or rendered on-device.
- The shader relies on the Flutter image-filter input texture being aligned to the clipped surface. Backend-specific input bounds, GPU texture orientation, transforms and clipping need device verification. If image-filter creation/asset loading fails at runtime the blur fallback is used; shader visual errors or excessive raster time still need manual testing. Mixed-corner shapes use the smallest corner radius for the optical profile. This is an independently implemented spatial refraction approximation, not Apple's native compositor, physical ray tracing or exact replication.
- Nine texture samples per output pixel may cost more than a standard blur on some devices. No frame-rate guarantee. Test in profile mode and compare raster times. Turn Lens distortion to zero for conventional blur, or disable Live glass for solid fallback. The preview is deliberately fixed above the bottom safe area, not freely draggable.
- The status label reports shader program/filter availability; it does not certify that visual output is correct. Foreground colours are still controlled by existing settings and callers; check readability on bright scenes.

---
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
  double refraction = .65; // spatial lens distortion 0..1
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
        return const Color(0xFF101014).withValues(alpha: (.20 + opacity).clamp(.24, .78));
      case GlassTone.light:
        return Colors.white.withValues(alpha: (.14 + opacity).clamp(.18, .78));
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
                    child: LiquidLensBackdrop(
                      borderRadius: br,
                      strength: c.refraction,
                      diffusion: c.blur,
                      saturation: c.saturation,
                      fallback: _Backdrop(c),
                    ),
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

## 2. `mobile/lib/design_system/widgets/liquid_lens_backdrop.dart`

```dart
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Shared shader program, separate uniforms per surface. No snapshots, polling,
/// or continuous ticker. Requires Flutter's Impeller shader image-filter API.
class LiquidLensBackdrop extends StatefulWidget {
  const LiquidLensBackdrop({super.key, required this.borderRadius,
    required this.strength, required this.diffusion,
    required this.saturation, required this.fallback});

  final BorderRadius borderRadius;
  final double strength, diffusion, saturation;
  final Widget fallback;

  static final status = ValueNotifier<String>('Not checked');
  static Future<ui.FragmentProgram?>? _cached;
  static Future<ui.FragmentProgram?> get program => _cached ??= _load();

  static Future<ui.FragmentProgram?> _load() async {
    try {
      if (!ui.ImageFilter.isShaderFilterSupported) {
        _report('Blur fallback · renderer unsupported');
        return null;
      }
      final p = await ui.FragmentProgram.fromAsset(
        'shaders/zenify_liquid_lens.frag');
      _report('Optical lens available');
      return p;
    } catch (error) {
      debugPrint('Zenify lens load: $error');
      _report('Blur fallback · shader unavailable');
      return null;
    }
  }

  static void _report(String value) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (status.value != value) status.value = value;
    });
  }

  @override
  State<LiquidLensBackdrop> createState() => _LiquidLensBackdropState();
}

class _LiquidLensBackdropState extends State<LiquidLensBackdrop> {
  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;
  (double, double, double, double, double, double)? _key;

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  ui.ImageFilter? _resolve(ui.FragmentProgram program, Size size) {
    // Current surfaces are symmetric rounded rectangles. Use the smallest
    // corner radius for the optical profile if a caller has mixed corners.
    final r = widget.borderRadius;
    final rr = r.toRRect(Offset.zero & size);
    final radius = [rr.tlRadiusX, rr.tlRadiusY, rr.trRadiusX, rr.trRadiusY,
      rr.blRadiusX, rr.blRadiusY, rr.brRadiusX, rr.brRadiusY]
        .reduce((a, b) => a < b ? a : b);
    final key = (size.width, size.height, radius, widget.strength,
      widget.diffusion, widget.saturation);
    if (_key == key) return _filter;
    ui.FragmentShader? next;
    try {
      next = program.fragmentShader();
      // Floats 0 and 1 and sampler 0 are assigned by the engine.
      next.setFloat(2, size.width);
      next.setFloat(3, size.height);
      next.setFloat(4, radius);
      next.setFloat(5, widget.strength.clamp(0.0, 1.0).toDouble());
      next.setFloat(6, widget.diffusion.clamp(0.0, 28.0).toDouble());
      next.setFloat(7, widget.saturation.clamp(1.0, 1.65).toDouble());
      final filter = ui.ImageFilter.shader(next);
      final old = _shader;
      _shader = next;
      _filter = filter;
      _key = key;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      return filter;
    } catch (error) {
      next?.dispose();
      _key = key;
      _filter = null;
      debugPrint('Zenify lens filter: $error');
      LiquidLensBackdrop._report('Blur fallback · filter unavailable');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.strength < .015) return widget.fallback;
    return FutureBuilder<ui.FragmentProgram?>(
      future: LiquidLensBackdrop.program,
      builder: (context, snapshot) {
        final program = snapshot.data;
        if (program == null) return widget.fallback;
        return LayoutBuilder(builder: (context, constraints) {
          final size = constraints.biggest;
          if (!size.width.isFinite || !size.height.isFinite || size.isEmpty) {
            return widget.fallback;
          }
          final filter = _resolve(program, size);
          if (filter == null) return widget.fallback;
          return BackdropFilter(filter: filter, child: const SizedBox.expand());
        });
      },
    );
  }
}
```

## 3. `mobile/lib/views/settings/glass_customizer_screen.dart`

```dart
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/liquid_lens_backdrop.dart';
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
  bool _advanced = false, _playing = true, _previewExpanded = true;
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
        return LayoutBuilder(builder: (context, constraints) {
          final sceneHeight = (constraints.maxHeight * .33).clamp(132.0, 214.0).toDouble();
          final canExpand = constraints.maxHeight >= 330;
          return Column(children: [
            Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
          const Text('Liquid Glass', style: TextStyle(color: Colors.white, fontSize: 32,
            fontWeight: FontWeight.w700, letterSpacing: -1.2)),
          const SizedBox(height: 5),
          const Text('Light, colour and depth. Make Zenify yours.', style: TextStyle(color: Colors.white54, fontSize: 14)),
          _heading('Material'),
          _Group(children: [
            _ChoiceRow(title: 'Liquid Glass', subtitle: 'Clear transmission and spatial refraction',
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
              _slider('Lens distortion', c.refraction, 0, 1, (x) => _ctl.edit((v) => v.refraction = x)),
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
        ])),
            _floatingPreview(c, sceneHeight, canExpand, instant),
          ]);
        });
      }),
  );

  // This panel is a sibling of the scrolling list, never one of its rows.
  // The list receives the remaining height, so sliders cannot be obscured.
  Widget _floatingPreview(LiquidGlassConfig c, double height,
      bool canExpand, bool instant) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF19191C),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: Colors.white12, width: .7),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 18,
          offset: Offset(0, -3))],
      ),
      child: Padding(padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const SizedBox(width: 8),
            const Text('Live preview', style: TextStyle(color: Colors.white,
              fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(width: 8),
            Expanded(child: ValueListenableBuilder<String>(
              valueListenable: LiquidLensBackdrop.status,
              builder: (_, status, __) => Text(
                c.isSolid || !_settings.glassEffects ? 'Solid material'
                  : c.refraction < .015 ? 'Blur only' : status,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
            )),
            IconButton(tooltip: _previewExpanded ? 'Collapse preview' : 'Expand preview',
              visualDensity: VisualDensity.compact,
              onPressed: canExpand ? () => setState(() => _previewExpanded = !_previewExpanded) : null,
              icon: Icon(_previewExpanded && canExpand ? Icons.expand_more : Icons.expand_less,
                color: Colors.white70, size: 20)),
          ]),
          if (canExpand) AnimatedSize(
            duration: instant ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic, alignment: Alignment.bottomCenter,
            child: !_previewExpanded ? const SizedBox(width: double.infinity) : Column(
              mainAxisSize: MainAxisSize.min, children: [
                _preview(c, height),
                const SizedBox(height: 6),
                Row(children: [for (var i = 0; i < 3; i++) Expanded(child: Padding(
                  padding: EdgeInsets.only(right: i == 2 ? 0 : 5),
                  child: _Segment(label: ['Artwork', 'Light', 'Text'][i], active: i == _scene,
                    onTap: () { lgHaptic(tick: true); setState(() => _scene = i); }),
                ))]),
              ],
            ),
          ),
        ])),
    ),
  );

  Widget _preview(LiquidGlassConfig c, double height) => ClipRRect(borderRadius: BorderRadius.circular(24),
    child: SizedBox(height: height, child: Stack(fit: StackFit.expand, children: [
      RepaintBoundary(child: CustomPaint(painter: _SamplePainter(_scene))),
      if (height >= 190) Positioned(left: 14, right: 14, top: 8, child: AppleGlass(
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
      t.paint(canvas, Offset(r.left + 8, r.bottom - t.height - 5));
      // Strong diagonal lines and small text make refraction testable, not
      // just visible as a colour gradient. These are local demo graphics.
      final stroke = Paint()..color = Colors.white.withValues(alpha: .32)
        ..strokeWidth = 1.4;
      for (var k = 0; k < 4; k++) {
        final x = r.left + r.width * .38 + k * 13;
        canvas.drawLine(Offset(x, r.top), Offset(x + 30, r.bottom), stroke);
      }
      canvas.restore();
    }
  }
  @override
  bool shouldRepaint(covariant _SamplePainter old) => old.scene != scene;
}
```

## 4. `mobile/shaders/zenify_liquid_lens.frag`

```glsl
#include <flutter/runtime_effect.glsl>

// ImageFilter.shader supplies the first vec2 and sampler automatically.
uniform vec2 uInputSize;
uniform vec2 uSurfaceSize;
uniform float uRadius;
uniform float uStrength;
uniform float uDiffusion;
uniform float uSaturation;
uniform sampler2D uBackdrop;
out vec4 fragColor;

float roundedDistance(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - halfSize + radius;
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

vec4 sampleBackdrop(vec2 p) {
    vec2 uv = clamp(p / uInputSize, 0.5 / uInputSize,
                    vec2(1.0) - 0.5 / uInputSize);
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    return texture(uBackdrop, uv);
}

void main() {
    vec2 size = max(uInputSize, vec2(1.0));
    vec2 surface = max(uSurfaceSize, vec2(1.0));
    vec2 scale = size / surface;
    vec2 pixel = FlutterFragCoord().xy;
    vec2 p = (pixel / size - 0.5) * surface;
    vec2 halfSize = surface * 0.5;
    float radius = clamp(uRadius, 0.0, min(halfSize.x, halfSize.y));
    float d = roundedDistance(p, halfSize, radius);
    // Gradient of the signed distance field: the outward surface normal.
    vec2 q = abs(p) - halfSize + radius;
    vec2 outside = max(q, vec2(0.0));
    vec2 signP = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    vec2 normal = length(outside) > 0.0001
        ? outside / max(length(outside), 0.0001) * signP
        : (q.x > q.y ? vec2(signP.x, 0.0) : vec2(0.0, signP.y));
    vec2 tangent = vec2(-normal.y, normal.x);
    float thickness = clamp(min(surface.x, surface.y) * 0.24, 4.0, 16.0);
    float edge = 1.0 - smoothstep(0.0, thickness, max(-d, 0.0));
    float bend = uStrength * thickness * 0.84 * edge * edge;
    // Pull background pixels toward the inner lens. This is a spatial warp,
    // not an opacity gradient: lines visibly curve across the bevel.
    vec2 source = pixel - (normal * bend + p * (0.012 * uStrength)) * scale;
    float spread = max(0.0, uDiffusion) * 0.62;
    float along = spread * 0.74 + edge * uStrength * 1.35;
    float across = spread + edge * uStrength * 2.5;
    vec2 a = normal * across * scale;
    vec2 b = tangent * along * scale;
    // Fixed nine-tap anisotropic diffusion; sharp foreground is drawn later.
    vec4 col = sampleBackdrop(source) * 0.28;
    col += (sampleBackdrop(source + a) + sampleBackdrop(source - a)
          + sampleBackdrop(source + b) + sampleBackdrop(source - b)) * 0.12;
    col += (sampleBackdrop(source + a + b) + sampleBackdrop(source + a - b)
          + sampleBackdrop(source - a + b) + sampleBackdrop(source - a - b)) * 0.06;
    // Preserve premultiplied alpha. Luma-preserving saturation.
    vec3 rgb = col.rgb / max(col.a, 0.0001);
    float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    rgb = clamp(mix(vec3(luma), rgb, uSaturation), 0.0, 1.0);
    fragColor = vec4(rgb * col.a, col.a);
}
```

