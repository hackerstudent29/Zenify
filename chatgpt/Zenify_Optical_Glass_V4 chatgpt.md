# Zenify — Optical Liquid Glass V4 + draggable navigation dock

## Read before replacing files

This is the consolidated source for the latest Optical Liquid Glass V3 update, the new draggable selection capsule, both navigation styles, and the restored scroll-responsive compact dock. All code blocks below are full files, not snippets. Back up or commit your local code first.

**If you installed the previous Optical Glass V3 and artist redesign:** replace the four files in Part A only, or apply `Zenify_Drag_Glass_Dock_Update.patch` from the repository root (the directory containing `mobile/`). The Part B files are unchanged copies of earlier updates. The Part C files are unchanged copies of the earlier artist redesign; do not overwrite your newer local artist/player changes unnecessarily.

**If you haven't installed the previous updates:** Parts A + B provide the full cumulative glass/dock/settings implementation; the AppShell in Part A expects the artist-handoff-capable `PlayerShell.closeSheet(artistHandoff: ...)` from Part C. If your PlayerShell lacks that argument, install the prior Part C artist/player files too, or merge that earlier handoff change into your local versions. Do not replace an independently modified PlayerShell blindly. No new route, mini-player control or Dynamic Island component is introduced here.

Register the shader path inside your existing `flutter: shaders:` list in `mobile/pubspec.yaml` (do not add duplicate sections):

```yaml
flutter:
  shaders:
    - shaders/zenify_liquid_lens.frag
```

Then run from `mobile/`:

```powershell
flutter pub get
dart format lib/design_system/widgets/apple_glass.dart lib/design_system/widgets/reference_music_dock.dart lib/views/shell_screen.dart lib/views/settings/glass_customizer_screen.dart
flutter analyze
flutter run --profile
```

## What changed in V4

- Both dock designs now use the same drag engine. Classic keeps three navigation destinations plus a separate Search circle. Music Glass keeps the four existing destinations in a unified expanded bar. No Radio or New page was fabricated: Offline remains Offline.
- Tap or drag across the tabs; the pill tracks the finger directly, previews the candidate accent colour, gives selection haptics, and commits the page on release. A cancelled drag returns to the selected page. Search participates in unified-style dragging; in Classic it remains a separate tap target. On external tab changes the capsule follows the active index. No extra navigation calls are intentionally issued for a drag returning to its starting tab.
- While held or dragged, the selected capsule grows by up to 24% in width and 17 logical pixels relative to its resting selection height, with a thin directional rim and restrained spectral edge glint. The raised lens samples the already painted dock/icons with the existing V3 GPU filter on supported renderers; icons are normally crisp. On unsupported renderers the raised capsule remains translucent with an optical rim, without actual distortion of the icons. The coloured glint is a painted approximation rather than physical chromatic aberration.
- Both layouts restore the old compact row when scrolling down: left restore-dock grid, unchanged centre mini-player, separate Search on the right. Scroll up, reach the top, or tap the restore button to expand. The existing PlayerShell geometry is reused: 54dp side buttons at 16dp margins, 76dp compact mini-player side margins (6dp horizontal gaps at the compact endpoint), original 50dp compact player height. Rapid scroll reversals retarget the same animation instead of waiting for it to finish. The scroll handler ignores horizontal shelves, absent tracks, hidden docks and open player/artist-handoff states.
- Home, Offline, Library, Search and restore icons are original vector paths with filled Apple-Music-like silhouettes. Offline has a downward-arrow glyph rather than an inaccurate Radio symbol. Existing accent colour and destinations remain unchanged.
- Settings' saved dock preference and the floating optical preview remain intact. The preview now includes a compact/expanded toggle and uses the actual draggable dock widget. The mock player in the preview adjusts independently; the live mini-player's code is not modified.
- The previous V3 shader, filter, saved glass parameters, legacy glass integration, settings entries, artist handoff, Dynamic Island, playback, lyrics, Studio FX, crossfade and queue systems are retained. The last two files are supplied only for users who have not yet applied the artist redesign.

## Device verification checklist

1. Settings > Liquid Glass: choose Liquid Glass, Clear, and lens distortion > 0. Check the renderer status; a supported renderer is needed for real refraction. Toggle the floating preview's compact layout and drag the expanded dock.
2. Test both Classic and Music Glass. Tap every tab, press and drag in either direction, cancel a drag, release quickly, and drag back to the starting tab. Check that the page commits only once and that Search retains its existing behavior.
3. Start a song, scroll vertically down/up, reverse direction mid-animation, tap the compact restore button, open PlayerShell and navigate to an artist. Verify the artwork lands in the original mini-player and there is no overlap at either resting endpoint. Check no-track and hidden-dock states.
4. Test dark/light/solid glass, glass effects off, reduced motion, smaller screens, landscape, accessibility and 60/120Hz performance. Check the actual GPU frame timings in Flutter DevTools. 

## Verification and limitations

The four-file incremental patch was applied against the exact previous V3/artist-handoff baselines and checked byte-for-byte; reverse patch applicability also passed. Part B and C were checked against the previous source, and a lexical delimiter check passed. Flutter/Dart SDK and a complete runnable app are unavailable here. No Flutter compilation, shader compilation, device screenshot verification or FPS measurement was performed. Shader texture alignment and nested-filter behavior depend on the actual Flutter/Impeller backend. The visual target is based on your supplied screenshot, not access to Apple's proprietary compositor. The full source assumes your app still uses the architecture and dependencies from the supplied bundles; local edits may require merging rather than replacement.

---

## Part A — four newly modified files

### `mobile/lib/design_system/widgets/apple_glass.dart`

```dart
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
//  DRAGGABLE GLASS DOCK — one gesture engine for Classic and Music Glass.
//  Geometry remains coupled to the existing PlayerShell compact morph.
// ═════════════════════════════════════════════════════════════════════════════
class AppleDock extends StatefulWidget {
  const AppleDock({super.key, required this.index, required this.onSelect,
    this.height = 54, this.searchExpanded = false, this.onSearchTap,
    this.onBack, this.dockProgress = 1, this.onRestoreDockTap,
    this.onExploreTap, this.unified = false});
  final int index;
  final ValueChanged<int> onSelect;
  final double height, dockProgress;
  final bool searchExpanded, unified;
  final VoidCallback? onSearchTap, onBack, onRestoreDockTap, onExploreTap;
  @override
  State<AppleDock> createState() => _AppleDockState();
}

class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
  static const _labels = ['Home', 'Offline', 'Library', 'Search'];
  static const _inset = 4.0;
  static const _settle = SpringDescription(mass: 1, stiffness: 440, damping: 39);
  static const _lift = SpringDescription(mass: 1, stiffness: 360, damping: 36);
  int get _count => widget.unified ? 4 : 3;
  bool get _hasSelection => widget.index >= 0 && widget.index < _count;
  bool get _reduce => SettingsState.instance.reduceMotion || MediaQuery.disableAnimationsOf(context);
  late final AnimationController _position = AnimationController.unbounded(vsync: this,
    value: widget.index.clamp(0, _count - 1).toDouble());
  late final AnimationController _visible = AnimationController.unbounded(vsync: this,
    value: _hasSelection ? 1 : 0);
  late final AnimationController _raised = AnimationController.unbounded(vsync: this, value: 0);
  late final AnimationController _expandSearch = AnimationController.unbounded(vsync: this,
    value: !widget.unified && widget.searchExpanded ? 1 : 0);
  late final Listenable _selectionMotion = Listenable.merge([_position, _visible, _raised,
    LiquidGlassController.instance, SettingsState.instance]);
  double _itemWidth = 1;
  bool _dragging = false;
  int _near = -1;
  int? _targetIndex;

  void _spring(AnimationController controller, double target, {double? velocity,
      SpringDescription spring = _settle}) {
    if (_reduce) { controller.value = target; return; }
    controller.animateWith(SpringSimulation(spring, controller.value, target, velocity ?? controller.velocity));
  }
  void _settleTo(int index, {double? velocity}) {
    _targetIndex = index;
    _spring(_position, index.clamp(0, _count - 1).toDouble(), velocity: velocity);
    _spring(_visible, index < _count ? 1 : 0, spring: _lift);
    _spring(_raised, 0, spring: _lift);
  }
  @override
  void didUpdateWidget(covariant AppleDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unified != widget.unified || oldWidget.searchExpanded != widget.searchExpanded) {
      _spring(_expandSearch, !widget.unified && widget.searchExpanded ? 1 : 0);
    }
    if (widget.dockProgress < .93 && oldWidget.dockProgress >= .93) {
      _dragging = false;
      _settleTo(widget.index);
    } else if (oldWidget.unified != widget.unified || (oldWidget.index != widget.index && !_dragging && _targetIndex != widget.index)) {
      _settleTo(widget.index);
    }
  }
  @override
  void dispose() {
    _position.dispose(); _visible.dispose(); _raised.dispose(); _expandSearch.dispose();
    super.dispose();
  }
  double _finger(double x) => ((x - _inset) / _itemWidth - .5).clamp(0.0, (_count - 1).toDouble()).toDouble();
  int _index(double x) => ((x - _inset) / _itemWidth).floor().clamp(0, _count - 1);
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
    if (next != _near) { _near = next; HapticFeedback.selectionClick(); }
  }
  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = (d.velocity.pixelsPerSecond.dx / _itemWidth).clamp(-8.0, 8.0).toDouble();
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
  Widget build(BuildContext context) => SizedBox(height: widget.height,
    child: LayoutBuilder(builder: (context, bounds) {
      final h = widget.height;
      final dp = widget.dockProgress.clamp(0.0, 1.0).toDouble();
      final total = bounds.maxWidth;
      if (total < h * 2 + 8) return const SizedBox.shrink();
      final fullPill = widget.unified ? total : total - h - 8;
      return AnimatedBuilder(animation: _expandSearch, builder: (_, __) {
        final rawE = widget.unified ? 0.0 : _expandSearch.value.clamp(0.0, 1.0).toDouble();
        final e = rawE * dp;
        final pillW = ui.lerpDouble(ui.lerpDouble(h, fullPill, dp)!, h, e)!;
        final searchW = widget.unified ? h : (e > .01 ? total - pillW - 8 : h);
        final searchAlpha = widget.unified ? (1 - dp * 1.6).clamp(0.0, 1.0).toDouble() : 1.0;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned(right: 0, top: 0, width: searchW, height: h,
            child: IgnorePointer(ignoring: searchAlpha < .65,
              child: ExcludeSemantics(excluding: searchAlpha < .65,
                child: Opacity(opacity: searchAlpha, child: _search(h, e))))),
          Positioned(left: 0, top: 0, width: pillW, height: h,
            child: _pill(h, fullPill, dp, e, rawE)),
        ]);
      });
    }));

  Widget _pill(double h, double fullW, double dp, double e, double rawE) {
    final fullyOpen = dp >= .999 && rawE <= .001;
    final tabsAlpha = (dp * (1 - rawE * 1.8)).clamp(0.0, 1.0).toDouble();
    // Keep the base glass clipped, but not the raised selection lens. This
    // permits the optical capsule to float above/below the dock during a drag.
    return Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
      AppleGlass(borderRadius: BorderRadius.circular(h / 2),
        interactive: false, child: const SizedBox.expand()),
      if (dp > .05 && rawE < .95)
        IgnorePointer(ignoring: dp < .93 || rawE > .02,
          child: ExcludeSemantics(excluding: dp < .93 || rawE > .02,
            child: fullyOpen ? _tabs(h) : ClipRect(child: Opacity(opacity: tabsAlpha,
              child: OverflowBox(alignment: Alignment.centerLeft,
                minWidth: fullW, maxWidth: fullW,
                child: SizedBox(width: fullW, height: h, child: _tabs(h))))))),
      if (dp < .95)
        Positioned.fill(child: IgnorePointer(ignoring: dp >= .6,
          child: ExcludeSemantics(excluding: dp >= .6,
            child: Opacity(opacity: (1 - dp * 1.8).clamp(0.0, 1.0).toDouble(),
              child: Semantics(button: true, label: 'Restore navigation dock',
                child: PressableScale(onTap: () { HapticFeedback.selectionClick();
                  (widget.onRestoreDockTap ?? widget.onExploreTap)?.call(); },
                  child: const Center(child: _DockGlyph(4, size: 24, color: kAppleRed)))))))),
      if (e > .02)
        Positioned.fill(child: IgnorePointer(ignoring: dp < .6 || e < .5,
          child: Opacity(opacity: (((e - .45) / .55) * dp).clamp(0.0, 1.0).toDouble(),
            child: PressableScale(onTap: () { HapticFeedback.selectionClick(); widget.onBack?.call(); },
              child: Center(child: Icon(CupertinoIcons.chevron_back, size: 24,
                color: LiquidGlassController.instance.c.foreground)))))),
    ]);
  }

  Widget _tabs(double h) => LayoutBuilder(builder: (_, box) {
    final width = (box.maxWidth - 2 * _inset).clamp(1.0, double.infinity).toDouble();
    _itemWidth = width / _count;
    return GestureDetector(behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onTapDown: (d) {
        if (_index(d.localPosition.dx) == widget.index) _spring(_raised, 1, spring: _lift);
      },
      onTapCancel: () { if (!_dragging) _spring(_raised, 0, spring: _lift); },
      onTapUp: (d) => _tap(_index(d.localPosition.dx)),
      onHorizontalDragStart: _start, onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end, onHorizontalDragCancel: _cancel,
      child: AnimatedBuilder(animation: _selectionMotion, builder: (_, __) {
        final c = LiquidGlassController.instance.c;
        final fg = c.foreground;
        final pos = _position.value.clamp(0.0, (_count - 1).toDouble()).toDouble();
        final vis = _visible.value.clamp(0.0, 1.0).toDouble();
        final lift = _raised.value.clamp(0.0, 1.0).toDouble();
        final optical = !c.isSolid && SettingsState.instance.glassEffects;
        final w = _itemWidth;
        final center = _inset + (pos + .5) * w;
        final lensW = w * (1 + .24 * lift);
        final lensH = h - 2 * _inset + 17 * lift;
        final lensRadius = BorderRadius.circular(lensH / 2);
        return Stack(clipBehavior: Clip.none, children: [
          if (vis > .005) Positioned(left: center - lensW / 2, top: (h - lensH) / 2,
            width: lensW, height: lensH,
            child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
              borderRadius: lensRadius,
              color: fg.withValues(alpha: (.105 + .025 * lift) * vis),
            )))),
          Positioned.fill(child: Padding(padding: const EdgeInsets.symmetric(horizontal: _inset),
            child: Row(children: [for (var i = 0; i < _count; i++) Expanded(child: Semantics(
              button: true, selected: widget.index == i, label: _labels[i],
              onTap: () => _tap(i),
              child: ExcludeSemantics(child: _item(i, pos, vis, fg)),
            ))]))),
          // Sample what has ALREADY been painted: the dock and neighbouring
          // icons. Only the transient lifted lens uses a second backdrop pass.
          // A sharp centre and restrained diffusion preserve label legibility.
          if (vis > .005 && lift > .015 && optical && c.refraction > .015)
            Positioned(left: center - lensW / 2, top: (h - lensH) / 2,
              width: lensW, height: lensH, child: IgnorePointer(child: ClipRRect(
                borderRadius: lensRadius,
                child: Stack(fit: StackFit.expand, children: [
                  LiquidLensBackdrop(borderRadius: lensRadius,
                    strength: c.refraction * lift,
                    diffusion: math.min(c.blur, 1.3) * lift,
                    saturation: c.saturation,
                    fallback: const SizedBox.expand()),
                  DecoratedBox(decoration: BoxDecoration(borderRadius: lensRadius,
                    color: fg.withValues(alpha: .022 * lift))),
                ]),
              ))),
          if (vis > .005 && optical && c.rim > .005)
            Positioned(left: center - lensW / 2, top: (h - lensH) / 2,
              width: lensW, height: lensH, child: IgnorePointer(child: CustomPaint(
                painter: _DockLensRim(vis * c.rim, lift, c.refraction)))),
        ]);
      }),
    );
  });

  Widget _item(int i, double pos, double vis, Color fg) {
    final proximity = (1 - (pos - i).abs()).clamp(0.0, 1.0).toDouble() * vis;
    final color = Color.lerp(fg.withValues(alpha: .91), kAppleRed, proximity)!;
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      _DockGlyph(i, size: 24, color: color), const SizedBox(height: 2),
      Text(_labels[i], maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: 'SF Pro', fontSize: 10.5, height: 1.15,
          fontWeight: FontWeight.w600, color: color)),
    ]);
  }

  Widget _search(double h, double e) => Semantics(button: true, label: 'Search',
    selected: widget.index == 3, child: PressableScale(onTap: () {
      HapticFeedback.selectionClick();
      widget.searchExpanded && !widget.unified ? widget.onSearchTap?.call() : widget.onSelect(3);
    }, child: AppleGlass(borderRadius: BorderRadius.circular(h / 2), interactive: false,
      child: ListenableBuilder(listenable: LiquidGlassController.instance, builder: (_, __) {
        final fg = LiquidGlassController.instance.c.foreground;
        final color = widget.index == 3 || widget.searchExpanded ? kAppleRed : fg;
        return SizedBox(height: h, child: Padding(padding: EdgeInsets.only(left: 20 * e),
          child: Align(alignment: Alignment(-e, 0), child: ClipRect(child: Row(
            mainAxisSize: MainAxisSize.min, children: [
              _DockGlyph(3, size: ui.lerpDouble(26, 20, e)!, color: color),
              if (e > .25) ...[const SizedBox(width: 8), Flexible(child: Opacity(
                opacity: ((e - .4) / .6).clamp(0.0, 1.0).toDouble(),
                child: Text('Search songs, artists, albums', maxLines: 1, softWrap: false,
                  overflow: TextOverflow.clip, style: TextStyle(fontSize: 16,
                    fontWeight: FontWeight.w500, color: fg.withValues(alpha: .65)))))],
            ],
          ))),
        ));
      }),
    )));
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
    final rr = RRect.fromRectAndRadius(rect.deflate(.55), Radius.circular(size.height / 2));
    canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = .85 + .35 * lift
      ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Colors.white.withValues(alpha: .85 * opacity),
          Colors.white.withValues(alpha: .12 * opacity), Colors.white.withValues(alpha: .46 * opacity),
          Colors.white.withValues(alpha: .72 * opacity)], stops: const [0, .37, .68, 1]).createShader(rect));
    final prism = opacity * lift * refraction * .45;
    if (prism < .005) return;
    // A short refractive glint along the upper and lower inner curved rim.
    canvas.save();
    canvas.clipRRect(rr);
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round..shader = LinearGradient(colors: [
        Colors.transparent, const Color(0xFFB7E7FF).withValues(alpha: prism),
        const Color(0xFFFFCE91).withValues(alpha: prism),
        const Color(0xFFB1A4FF).withValues(alpha: prism * .8), Colors.transparent,
      ]).createShader(rect);
    final x = size.width * .20, right = size.width * .80;
    canvas.drawPath(Path()..moveTo(x, 3)..quadraticBezierTo(size.width / 2, .2, right, 3), p);
    canvas.drawPath(Path()..moveTo(x, size.height - 3)..quadraticBezierTo(size.width / 2, size.height - .2, right, size.height - 3), p);
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _DockLensRim old) => old.opacity != opacity || old.lift != lift || old.refraction != refraction;
}

/// Original vector paths, inspired by the filled, compact Apple Music symbols.
/// Offline keeps its actual download meaning instead of pretending to be Radio.
class _DockGlyph extends StatelessWidget {
  const _DockGlyph(this.kind, {required this.size, required this.color});
  final int kind;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: size,
    child: CustomPaint(painter: _DockGlyphPainter(kind, color)));
}
class _DockGlyphPainter extends CustomPainter {
  const _DockGlyphPainter(this.kind, this.color);
  final int kind;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save(); canvas.scale(size.width / 24, size.height / 24);
    final fill = Paint()..color = color..isAntiAlias = true;
    final line = Paint()..color = color..style = PaintingStyle.stroke
      ..strokeWidth = 2.1..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    RRect r(double x, double y, double w, double h, double rad) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(rad));
    switch (kind) {
      case 0:
        final home = Path()..fillType = PathFillType.evenOdd
          ..moveTo(2, 10)..lineTo(10.5, 2.5)..quadraticBezierTo(12, 1.2, 13.5, 2.5)
          ..lineTo(22, 10)..quadraticBezierTo(23, 11, 21.5, 12)..lineTo(21, 12)
          ..lineTo(21, 20)..quadraticBezierTo(21, 22, 19, 22)..lineTo(5, 22)
          ..quadraticBezierTo(3, 22, 3, 20)..lineTo(3, 12)..lineTo(2.5, 12)
          ..quadraticBezierTo(1, 11, 2, 10)..close()
          ..addRRect(r(9, 14.5, 6, 7.5, 1.3));
        canvas.drawPath(home, fill);
        break;
      case 1:
        final disk = Path()..fillType = PathFillType.evenOdd
          ..addOval(const Rect.fromLTWH(1.5, 1.5, 21, 21))
          ..moveTo(10.8, 6)..lineTo(13.2, 6)..lineTo(13.2, 13)
          ..lineTo(16, 10.4)..lineTo(17.6, 12)..lineTo(12, 17.6)
          ..lineTo(6.4, 12)..lineTo(8, 10.4)..lineTo(10.8, 13)..close();
        canvas.drawPath(disk, fill);
        break;
      case 2:
        canvas.drawRRect(r(6, 1, 12, 1.8, .9), fill);
        canvas.drawRRect(r(4, 4, 16, 1.8, .9), fill);
        final music = Path()..fillType = PathFillType.evenOdd..addRRect(r(2.5, 7, 19, 15, 3))
          ..moveTo(10, 11)..lineTo(17.2, 9.4)..lineTo(17.2, 17.2)
          ..cubicTo(17.2, 20, 12.2, 20.1, 12.4, 17.7)
          ..cubicTo(12.5, 16, 14.1, 15.4, 15.6, 15.7)..lineTo(15.6, 12.7)
          ..lineTo(11.7, 13.5)..lineTo(11.7, 18.4)
          ..cubicTo(11.7, 21, 6.5, 21.1, 6.8, 18.7)
          ..cubicTo(7, 17.2, 8.5, 16.6, 10, 16.9)..close();
        canvas.drawPath(music, fill);
        break;
      case 3:
        canvas.drawCircle(const Offset(10.4, 10.4), 6.8, line);
        canvas.drawLine(const Offset(15.4, 15.4), const Offset(21, 21), line);
        break;
      default:
        for (var row = 0; row < 2; row++) {
          for (var col = 0; col < 2; col++) {
            canvas.drawRRect(r(2 + col * 10.5, 2 + row * 10.5, 9, 9, 2), fill);
          }
        }
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _DockGlyphPainter old) => old.kind != kind || old.color != color;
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

### `mobile/lib/design_system/widgets/reference_music_dock.dart`

```dart
import 'package:flutter/material.dart';
import 'apple_glass.dart';

/// Music Glass keeps its unified four-tab resting appearance, but uses the
/// same draggable lens and compact geometry as the split-search Classic dock.
class ReferenceMusicDock extends StatelessWidget {
  const ReferenceMusicDock({super.key, required this.height, required this.index,
    required this.onSelect, this.dockProgress = 1, this.onRestoreDockTap});
  final double height, dockProgress;
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback? onRestoreDockTap;
  @override
  Widget build(BuildContext context) => AppleDock(height: height, index: index,
    onSelect: onSelect, unified: true, dockProgress: dockProgress,
    onRestoreDockTap: onRestoreDockTap);
}
```

### `mobile/lib/views/shell_screen.dart`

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
import '../services/settings_service.dart';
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
  double _dockTarget = 1.0;

  // Single target prevents restarting animations for every scroll event and
  // permits a change of scroll direction to reverse an in-flight morph.
  void _moveDock(double target, {bool immediate = false}) {
    if (immediate || SettingsState.instance.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _dockTarget = target;
      _dockController.value = target;
      return;
    }
    if (_dockTarget == target && (_dockController.isAnimating || _dockController.value == target)) return;
    _dockTarget = target;
    _dockController.animateTo(target, duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic);
  }
  final _appearance = LiquidGlassController.instance;
  bool get _referenceDock => _appearance.musicDock.value;

  void _onDockAppearanceChanged() {
    if (!mounted) return;
    // Both styles share the existing PlayerShell. Restore the resting layout
    // before applying the new dock mode; no controls are rebuilt or replaced.
    _moveDock(1.0, immediate: true);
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
    if (tabIndex != _currentIndex) return;
    // Keep bottom navigation dock persistent across all pages and tabs.
    if (depth == 0) {
      DockVisibility.reset();
      _moveDock(1.0);
      if (mounted) setState(() {});
    } else {
      if (!_artistHandoff) {
        _moveDock(1.0, immediate: true);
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
    _moveDock(1.0);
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
      _moveDock(1.0, immediate: true);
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
    _moveDock(1.0, immediate: true);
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
          _moveDock(1.0);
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
                  final dockProgress = hasTrack ? _dockController.value : 1.0;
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
                            if (notification.metrics.axis != Axis.vertical ||
                                !hasTrack || hideDocks || _artistHandoff ||
                                DockVisibility.hideMiniPlayerNotifier.value) return false;
                            final player = _playerShellKey.currentState;
                            if (player != null && player.isOpen) return false;
                            if (notification.metrics.pixels <= 15) {
                              _moveDock(1.0);
                              return false;
                            }
                            if (notification is ScrollUpdateNotification && notification.dragDetails != null) {
                              final delta = notification.scrollDelta ?? 0.0;
                              if (delta > 1.5 && notification.metrics.pixels > 20) {
                                _moveDock(0.0);
                              } else if (delta < -3.0) {
                                _moveDock(1.0);
                              }
                            } else if (notification is UserScrollNotification) {
                              if (notification.direction == ScrollDirection.reverse && notification.metrics.pixels > 20) {
                                _moveDock(0.0);
                              } else if (notification.direction == ScrollDirection.forward) {
                                _moveDock(1.0);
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
                                      ? ReferenceMusicDock(height: _navHeight, index: _currentIndex,
                                          onSelect: _onDockSelect, dockProgress: dockProgress,
                                          onRestoreDockTap: () => _moveDock(1.0))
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
                                      _moveDock(1.0);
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

### `mobile/lib/views/settings/glass_customizer_screen.dart`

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
        subtitle: style ? 'Unified floating bar · scroll-responsive morph' : 'Split search · scroll-responsive morph',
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
  bool _compactPreview = false;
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
            IconButton(tooltip: _compactPreview ? 'Preview expanded dock' : 'Preview compact dock',
              visualDensity: VisualDensity.compact,
              onPressed: canExpand && _previewExpanded ? () => setState(() => _compactPreview = !_compactPreview) : null,
              icon: Icon(_compactPreview ? Icons.unfold_more : Icons.unfold_less,
                color: Colors.white70, size: 19)),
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

  Widget _preview(LiquidGlassConfig c, double height) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 1, end: _compactPreview ? 0 : 1),
    duration: _settings.reduceMotion || MediaQuery.disableAnimationsOf(context)
      ? Duration.zero : const Duration(milliseconds: 240),
    curve: Curves.easeOutCubic,
    builder: (context, progress, _) => ClipRRect(borderRadius: BorderRadius.circular(24),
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
      Positioned(left: 72 - 60 * progress, right: 72 - 60 * progress,
        bottom: 10 + 62 * progress, child: AppleGlass(
        borderRadius: BorderRadius.circular(28), child: SizedBox(height: 48, child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: [
            Container(width: 27 + 6 * progress, height: 27 + 6 * progress, decoration: BoxDecoration(borderRadius: BorderRadius.circular(7),
              gradient: const LinearGradient(colors: [Color(0xFFBD2854), Color(0xFF443CA4)])),
              child: const Icon(CupertinoIcons.music_note, size: 18, color: Colors.white)),
            const SizedBox(width: 9),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Glass preview', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.foreground, fontSize: 13, fontWeight: FontWeight.w600)),
              Text('Sample artwork', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.foreground.withValues(alpha: .65), fontSize: 11)),
            ])),
            IconButton(tooltip: _playing ? 'Pause preview' : 'Play preview', visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _playing = !_playing), icon: Icon(_playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, color: c.foreground, size: 22)),
            if (progress > .55) ...[Icon(CupertinoIcons.forward_fill, size: 24, color: c.foreground), const SizedBox(width: 4)],
          ]))),
      )),
      Positioned(left: 12, right: 12, bottom: 10, child: _ctl.musicDock.value
        ? ReferenceMusicDock(height: 54, index: _tab, dockProgress: progress,
          onRestoreDockTap: () => setState(() => _compactPreview = false),
          onSelect: (i) => setState(() { _tab = i; _compactPreview = false; }))
        : AppleDock(height: 54, index: _tab, dockProgress: progress,
          onRestoreDockTap: () => setState(() => _compactPreview = false),
          onSelect: (i) => setState(() { _tab = i; _compactPreview = false; }))),
    ])),
  ));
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

## Part B — four unchanged files carried forward from V3 and the appearance update

### `mobile/lib/design_system/widgets/glass_surface.dart`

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

### `mobile/lib/design_system/widgets/liquid_lens_backdrop.dart`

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

### `mobile/shaders/zenify_liquid_lens.frag`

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

### `mobile/lib/views/settings/settings_screen.dart`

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

## Part C — optional unchanged artist redesign companions (only if not already installed)

### `mobile/lib/views/details/artist_screen.dart`

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:provider/provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../../utils/media_normalizer.dart';
import 'album_screen.dart';

/* ------------------------------------------------------------------ */
/*  Shared sizes & colours                                              */
/* ------------------------------------------------------------------ */
const double _kGap = 14;
const double _kRowH = 54;
const int _kStackSongs = 5;
const int _kSheetSongs = 50;

/// Apple Music rose.
const Color _kRose = Color(0xFFFF375F);

/// Apple-style continuous (squircle) corners.
ShapeBorder _sq(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r * 2),
      side: side,
    );

/* ------------------------------------------------------------------ */
/*  Motion primitives                                                   */
/* ------------------------------------------------------------------ */
const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 21);
const _kReveal = SpringDescription(mass: 1, stiffness: 170, damping: 26);

class _SpringCurve extends Curve {
  const _SpringCurve();
  static final _sim = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 200, damping: 17),
    0,
    1,
    0,
  );
  @override
  double transformInternal(double t) => _sim.x(t * 0.9);
}

const _spring = _SpringCurve();

/// Squishy press feedback.
class _Press extends StatefulWidget {
  const _Press({required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  void _to(double v) =>
      _c.animateWith(SpringSimulation(_kPress, _c.value, v, 0));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _to(widget.scale),
    onTapUp: (_) => _to(1),
    onTapCancel: () => _to(1),
    onTap: widget.onTap,
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _c.value, child: child),
    ),
  );
}

/// One soft fade + small rise on page open.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    void go() => _c.animateWith(SpringSimulation(_kReveal, 0, 1, 0));
    if (widget.delay == Duration.zero) {
      go();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) go();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
    ? widget.child
    : AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (_, child) => Opacity(
      opacity: _c.value.clamp(0.0, 1.0).toDouble(),
      child: Transform.translate(
        offset: Offset(0, (1 - _c.value) * 14),
        child: child,
      ),
    ),
  );
}

/// Horizontal shelf settles on a card with a spring.
class _SnapPhysics extends ScrollPhysics {
  const _SnapPhysics({super.parent, required this.itemExtent});
  final double itemExtent;

  @override
  _SnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapPhysics(parent: buildParent(ancestor), itemExtent: itemExtent);

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 120,
    ratio: 1.05,
  );

  @override
  Simulation? createBallisticSimulation(ScrollMetrics m, double velocity) {
    if ((velocity <= 0 && m.pixels <= m.minScrollExtent) ||
        (velocity >= 0 && m.pixels >= m.maxScrollExtent)) {
      return super.createBallisticSimulation(m, velocity);
    }
    final page = m.pixels / itemExtent;
    final tol = toleranceFor(m).velocity;
    final t = velocity < -tol
        ? page.floorToDouble()
        : velocity > tol
        ? page.ceilToDouble()
        : page.roundToDouble();
    final target = (t * itemExtent)
        .clamp(m.minScrollExtent, m.maxScrollExtent)
        .toDouble();
    if ((target - m.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      m.pixels,
      target,
      velocity,
      tolerance: toleranceFor(m),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/* ------------------------------------------------------------------ */
/*  Small widgets                                                       */
/* ------------------------------------------------------------------ */
class _Img extends StatelessWidget {
  const _Img(
    this.url, {
    this.radius = 6.0,
    this.circular = false,
    this.fallbackVideoId,
    this.targetSize = 400,
  });
  final String url;
  final double radius;
  final bool circular;
  final String? fallbackVideoId;
  final int targetSize;

  @override
  Widget build(BuildContext context) {
    final img = ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: targetSize,
      isArtistAvatar: circular,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: Container(color: AppColors.surface2),
      errorWidget: Container(
        color: AppColors.surface2,
        child: Icon(
          circular ? CupertinoIcons.person_fill : CupertinoIcons.music_note,
          color: AppColors.textTertiary,
        ),
      ),
    );
    if (circular) return ClipOval(child: img);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: _sq(radius)),
      child: img,
    );
  }
}

typedef _Eq = EqualizerBars;

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) =>
        Opacity(opacity: 0.35 + 0.35 * _c.value, child: child),
    child: Column(
      children: List.generate(
        4,
        (i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: Colors.white24,
                  shape: _sq(8),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 12,
                      width: 150 + (i % 3) * 30.0,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 10,
                      width: 90,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(5),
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
  );
}

class _ArtistSheetEntry {
  const _ArtistSheetEntry({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    required this.onTap,
    this.circular = false,
    this.isVideo = false,
  });
  final String title;
  final String subtitle;
  final String coverUrl;
  final VoidCallback onTap;
  final bool circular;
  final bool isVideo;
}

class _SecHeader extends StatelessWidget {
  const _SecHeader(this.title, {this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 10),
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(
                      CupertinoIcons.chevron_right,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),

        ],
      ),
    );

    if (onSeeAll != null) {
      return _Press(scale: 0.985, onTap: onSeeAll, child: row);
    }
    return row;
  }
}

/// Round translucent button used in the action row.
class _ActionCircle extends StatelessWidget {
  const _ActionCircle({
    required this.icon,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      curve: _spring,
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: active ? 0.24 : 0.11),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: .12), width: .5),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(
          icon,
          key: ValueKey(icon),
          size: 20,
          color: active ? _kRose : Colors.white,
        ),
      ),
    ),
  );
}

/// Star presentation for the existing follow/unfollow action.
class _FollowCircle extends StatelessWidget {
  const _FollowCircle({required this.following, required this.onTap});
  final bool following;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 550),
      curve: _spring,
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: following ? 0.24 : 0.11),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: .12), width: .5),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(
          scale: a,
          child: FadeTransition(opacity: a, child: c),
        ),
        child: Icon(
          following
              ? CupertinoIcons.star_fill
              : CupertinoIcons.star,
          key: ValueKey(following),
          size: 21,
          color: Colors.white,
        ),
      ),
    ),
  );
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.isPlaying, required this.onTap, this.enabled = true});
  final bool isPlaying, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: isPlaying ? 'Pause artist' : 'Play artist',
    enabled: enabled,
    child: _Press(
      scale: .95,
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : .35,
        duration: const Duration(milliseconds: 180),
        child: Container(
          width: 64, height: 64,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              key: ValueKey(isPlaying), color: Colors.black, size: 29),
          ),
        ),
      ),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.circular = false,
  });
  final String url, title, subtitle;
  final VoidCallback onTap;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.16),
        blurRadius: 6,
        offset: const Offset(0, 4),
      ),
    ];
    final align = circular ? TextAlign.center : TextAlign.start;
    return _Press(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: circular
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: circular
                  ? BoxDecoration(shape: BoxShape.circle, boxShadow: shadow)
                  : ShapeDecoration(shape: _sq(6.0), shadows: shadow),
              child: _Img(url, circular: circular, radius: 6.0),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.15,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = ((w - 28) / 2.06).clamp(115.0, 220.0).toDouble();
    final cw = ext - 14;
    final shelfH = cw + 60;
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: _kGap),
          child: builder(i),
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.track,
    required this.onTap,
    this.fallbackYear,
  });
  final Track track;
  final VoidCallback onTap;
  final String? fallbackYear;

  @override
  Widget build(BuildContext context) {
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.18),
        blurRadius: 8,
        offset: const Offset(0, 5),
      ),
    ];
    var displayYear = (track.year != null && track.year!.isNotEmpty)
        ? track.year!
        : '';
    if (displayYear.isEmpty && fallbackYear != null && fallbackYear!.isNotEmpty) {
      displayYear = fallbackYear!;
    }
    final yearMatch = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(displayYear);
    if (yearMatch != null) {
      displayYear = yearMatch.group(0)!;
    } else {
      displayYear = '';
    }

    final cleanTitle = MediaNormalizer.cleanVideoTitle(
      track.title,
      knownArtists: track.artist,
    );

    return _Press(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: _sq(8.0),
                shadows: shadow,
              ),
              child: _Img(
                track.coverUrl,
                radius: 8.0,
                fallbackVideoId: track.id,
                targetSize: 400,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            cleanTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.0,
              height: 1.25,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.15,
            ),
          ),
          if (displayYear.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              displayYear,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                height: 1.25,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VideoShelf extends StatelessWidget {
  const _VideoShelf({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = (w * 0.82).clamp(220.0, 360.0).toDouble();
    final cw = ext - 14;
    final shelfH = (cw * 9 / 16) + 52;
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: _kGap),
          child: builder(i),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Songs: row, paged "stack", and the See All sheet                    */
/* ------------------------------------------------------------------ */
class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.track,
    required this.current,
    required this.playing,
    required this.onTap,
    this.leftPad = 20,
    this.rightPad = 8,
  });
  final Track track;
  final bool current, playing;
  final VoidCallback onTap;
  final double leftPad, rightPad;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      if (track.album.trim().isNotEmpty && !MediaNormalizer.isMetadataNoise(track.album)) track.album,
      if (track.year?.trim().isNotEmpty ?? false) track.year!,
    ].join(' · ');
    return _Press(
      scale: 0.98,
      onTap: onTap,
      child: SizedBox(
        height: _kRowH,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(left: leftPad, right: rightPad),
              child: Row(
                children: [
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Img(track.coverUrl, radius: 7),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: current ? 1 : 0,
                          child: Container(
                            decoration: ShapeDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: _sq(7),
                            ),
                            alignment: Alignment.center,
                            child: _Eq(playing: playing),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            color: current ? _kRose : Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                            letterSpacing: -0.2,
                          ),
                          child: Text(
                            MediaNormalizer.cleanCompactTitle(track.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (metadata.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          metadata,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        ],
                      ],
                    ),
                  ),
                  _Press(
                    scale: 0.8,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ZenDropdown.showTrackMenu(context: context, track: track);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        CupertinoIcons.ellipsis,
                        color: Colors.white.withValues(alpha: 0.6),
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: leftPad + 54,
              right: rightPad,
              bottom: 0,
              child: Container(height: 0.5, color: Colors.white.withValues(alpha: .12)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Top five tracks in a vertical list; See All retains the existing full queue.
class _TopSongsStack extends StatelessWidget {
  const _TopSongsStack({required this.songs, required this.curId,
    required this.isPlaying, required this.onPlay});
  final List<Track> songs;
  final String? curId;
  final bool isPlaying;
  final void Function(int) onPlay;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < songs.length; i++)
        _SongRow(track: songs[i], current: curId == songs[i].id,
          playing: curId == songs[i].id && isPlaying,
          leftPad: 18, rightPad: 12, onTap: () => onPlay(i)),
    ],
  );
}

/// Featured release card using the existing glass renderer.
class _LatestRelease extends StatelessWidget {
  const _LatestRelease({
    required this.release,
    required this.subtitle,
    required this.onTap,
  });
  final _Release release;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.98,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
      child: AppleGlass(
        borderRadius: BorderRadius.circular(22),
        shadow: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
        children: [
          SizedBox(
            width: 76,
            height: 76,
            child: _Img(release.cover, radius: 6.0),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Featured Release', style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 4),
                Text(
                  release.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            CupertinoIcons.chevron_right,
            size: 14,
            color: AppColors.textTertiary,
          ),
        ],
          ),
        ),
      ),
    ),
  );
}

/* ------------------------------------------------------------------ */
/*  About                                                               */
/* ------------------------------------------------------------------ */
class _Link {
  const _Link(this.label, this.url);
  final String label, url;
}

class _ParsedBio {
  const _ParsedBio(this.text, this.links);
  final String text;
  final List<_Link> links;
}

/// Splits raw bio text into clean prose + real, tappable source links
/// (so "From Wikipedia (https://…)" never shows up as dead text).
_ParsedBio _parseBio(String raw, String name) {
  if (raw.trim().isEmpty) return const _ParsedBio('', []);
  final urlRe = RegExp(r'https?://[^\s\)\]>"]+');
  final urls = urlRe
      .allMatches(raw)
      .map((m) => m.group(0)!.replaceAll(RegExp(r'[.,;]+$'), ''))
      .toList();
  final mentionsWiki = RegExp('wikipedia', caseSensitive: false).hasMatch(raw);

  var text = raw.replaceAll(
    RegExp(r'\s*From Wikipedia[\s\S]*$', caseSensitive: false),
    '',
  );
  text = text
      .replaceAll(urlRe, '')
      .replaceAll(RegExp(r'\(\s*\)'), '')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();

  String? wiki, cc;
  for (final u in urls) {
    if (wiki == null && u.contains('wikipedia.org')) wiki = u;
    if (cc == null && u.contains('creativecommons.org')) cc = u;
  }
  if (wiki == null && mentionsWiki) {
    wiki =
        'https://en.wikipedia.org/w/index.php?search=${Uri.encodeQueryComponent(name)}';
  }
  return _ParsedBio(text, [
    if (wiki != null) _Link('Wikipedia', wiki),
    if (cc != null) _Link('CC BY-SA 3.0', cc),
  ]);
}

Future<void> _openUrl(String url) async {
  HapticFeedback.selectionClick();
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.link});
  final _Link link;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.94,
    onTap: () => _openUrl(link.url),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.link, size: 14, color: _kRose),
          const SizedBox(width: 6),
          Text(
            link.label,
            style: const TextStyle(
              color: _kRose,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Clean, vertical About card: photo → one audience figure → bio → sources.
/// Every block is its own row, so nothing can overlap, whatever the length
/// of the number ("12.4M", "1.2 Cr", "3,48,00,000"…).
class _AboutCard extends StatefulWidget {
  const _AboutCard({
    required this.imageUrl,
    required this.statValue,
    required this.statLabel,
    required this.bio,
  });
  final String imageUrl, statValue, statLabel;
  final _ParsedBio bio;

  @override
  State<_AboutCard> createState() => _AboutCardState();
}

class _AboutCardState extends State<_AboutCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.bio.text;
    final canExpand = text.length > 170;
    final hasStat = widget.statValue.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: _sq(18)),
        child: ColoredBox(
          color: Colors.white.withValues(alpha: .07),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1.55,
                child: widget.imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: widget.imageUrl,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        placeholder: (_, _) =>
                            Container(color: AppColors.surface2),
                        errorWidget: (_, _, _) => Container(
                          color: AppColors.surface2,
                          child: const Icon(
                            CupertinoIcons.person_fill,
                            color: AppColors.textTertiary,
                            size: 36,
                          ),
                        ),
                      )
                    : Container(
                        color: AppColors.surface2,
                        child: const Icon(
                          CupertinoIcons.person_fill,
                          color: AppColors.textTertiary,
                          size: 36,
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasStat) ...[
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.statValue,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.statLabel,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (text.isNotEmpty) ...[
                      if (hasStat) ...[
                        const SizedBox(height: 14),
                        Container(height: 0.5, color: AppColors.hairline),
                        const SizedBox(height: 14),
                      ],
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: canExpand
                            ? () {
                                HapticFeedback.selectionClick();
                                setState(() => _open = !_open);
                              }
                            : null,
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                text,
                                maxLines: _open ? null : 4,
                                overflow: _open
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.86),
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                              if (canExpand) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _open ? 'Less' : 'More',
                                  style: const TextStyle(
                                    color: _kRose,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (widget.bio.links.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(height: 0.5, color: AppColors.hairline),
                      const SizedBox(height: 12),
                      const Text(
                        'Source',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final l in widget.bio.links) _LinkChip(link: l),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Screen                                                              */
/* ------------------------------------------------------------------ */
class _Release {
  _Release(
    this.title,
    this.cover, {
    this.browseId,
    this.year = '',
    this.type = 'Album',
  });
  final String title, cover;
  final String? browseId;
  final String year;
  final String type;
  final List<Track> tracks = [];
}

class ArtistScreen extends StatefulWidget {
  const ArtistScreen({
    super.key,
    required this.artistName,
    this.imageUrl,
    this.bio,
    this.browseId,
  });

  final String artistName;
  final String? imageUrl;
  final String? bio;
  final String? browseId;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _sc = ScrollController();
  List<Track> _tracks = [];
  ArtistProfile? _artistProfile;
  bool _loading = true;
  String? _resolvedImage;
  String? _resolvedBanner;
  String? _resolvedBio;
  final Map<String, String> _resolvedVideoTitles = {};
  final Map<String, String> _resolvedVideoYears = {};
  final Map<String, String> _resolvedVideoArtists = {};
  final Set<String> _resolvingVideoIds = {};
  final Set<String> _attemptedVideoIds = {};

  void _resolveVideosMetadata(List<Track> videos) {
    if (videos.isEmpty) return;
    final candidates = <Track>[];
    for (final vt in videos) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (cleanId.isEmpty) continue;

      if (vt.year != null && RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        _resolvedVideoYears[cleanId] ??= RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(vt.year!)!.group(0)!;
      }
      if (vt.artist.isNotEmpty &&
          vt.artist.toLowerCase() != 'unknown artist' &&
          !MediaNormalizer.isDistributorOrLabel(vt.artist) &&
          !MediaNormalizer.isNonArtistCreditSegment(vt.artist)) {
        _resolvedVideoArtists[cleanId] ??= vt.artist;
      }

      // Immediately hydrate from shared InnerTube cache if already resolved elsewhere
      final cached = InnerTubeService.instance.getCachedVideoDetails(cleanId);
      if (cached != null) {
        if (cached.cleanTitle.isNotEmpty) {
          _resolvedVideoTitles[cleanId] = cached.cleanTitle;
        }
        if (cached.year != null && cached.year!.isNotEmpty) {
          _resolvedVideoYears[cleanId] ??= cached.year!;
        }
        if (cached.artists.isNotEmpty) {
          _resolvedVideoArtists[cleanId] = cached.artists;
        }
        _attemptedVideoIds.add(cleanId);
        continue;
      }

      if (_resolvingVideoIds.contains(cleanId) || _attemptedVideoIds.contains(cleanId)) {
        continue;
      }
      final needsYear = !_resolvedVideoYears.containsKey(cleanId);
      final needsTitleOrArtist =
          !_resolvedVideoTitles.containsKey(cleanId) ||
          InnerTubeService.needsVideoEnrichment(vt, requireYear: needsYear);
      if (!needsYear && !needsTitleOrArtist) continue;

      _resolvingVideoIds.add(cleanId);
      _attemptedVideoIds.add(cleanId);
      candidates.add(vt);
    }
    if (candidates.isEmpty) return;

    final artistFallback = _artistProfile?.name ?? widget.artistName;
    InnerTubeService.instance
        .enrichVideoTracks(
          candidates,
          knownArtist: artistFallback,
          requireYear: true,
          maxConcurrent: 3,
          onBatchProgress: (updatedBatch) {
            if (!mounted || updatedBatch.isEmpty) return;
            var changed = false;
            for (final u in updatedBatch) {
              final cid = u.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
              if (cid.isEmpty) continue;
              if (u.title.isNotEmpty && _resolvedVideoTitles[cid] != u.title) {
                _resolvedVideoTitles[cid] = u.title;
                changed = true;
              }
              if (u.year != null && u.year!.isNotEmpty && _resolvedVideoYears[cid] != u.year) {
                _resolvedVideoYears[cid] = u.year!;
                changed = true;
              }
              if (u.artist.isNotEmpty &&
                  !MediaNormalizer.isDistributorOrLabel(u.artist) &&
                  _resolvedVideoArtists[cid] != u.artist) {
                _resolvedVideoArtists[cid] = u.artist;
                changed = true;
              }
            }
            if (changed) setState(() {});
          },
        )
        .whenComplete(() {
          for (final c in candidates) {
            _resolvingVideoIds.remove(c.id.replaceFirst(RegExp(r'^(yt-|yt:)'), ''));
          }
        });
  }

  // ---- Living cover (same behaviour as the album page) ----
  /// Flip to -1 if the tilt parallax feels inverted on your device.
  static const double _kTiltSign = 1;
  late final AnimationController _live = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);
  StreamSubscription<AccelerometerEvent>? _accel;
  Offset? _neutral;
  Color _tint = const Color(0xFF3A3A3C);
  String? _coverKey;
  bool _animatedCover = false;
  bool _reduceMotion = false;
  bool _routeActive = true;
  bool _appResumed = true;
  bool _scrolling = false;
  bool _heroVisible = true;
  double _heroH = 460;

  /// Resolves a sharp yet fast-loading artist hero picture without forced cropping.
  static String resolveFullArtistHeroUrl(String? url) {
    if (url == null || url.trim().isEmpty) return '';
    var u = url.trim();
    if (u.contains('googleusercontent.com') || u.contains('ggpht.com')) {
      final base = u.replaceAll(
        RegExp(
          r'=(?:w\d+-h\d+|s\d+|w\d+)(?:-[a-z0-9_-]+)*$',
          caseSensitive: false,
        ),
        '',
      );
      return '$base=w720-l85-rj';
    }
    return MediaNormalizer.upgradeBannerUrl(u);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final cachedProfile = ArtistService.instance.getCached(
      widget.artistName,
      browseId: widget.browseId,
    );
    if (cachedProfile != null &&
        (cachedProfile.topSongs.isNotEmpty || cachedProfile.albums.isNotEmpty ||
         cachedProfile.singles.isNotEmpty || cachedProfile.musicVideos.isNotEmpty ||
         cachedProfile.featuredPlaylists.isNotEmpty || cachedProfile.relatedArtists.isNotEmpty ||
         cachedProfile.bio.isNotEmpty || cachedProfile.imageUrl.isNotEmpty ||
         cachedProfile.coverUrl.isNotEmpty || cachedProfile.subscriberCount.isNotEmpty ||
         (cachedProfile.monthlyAudience?.isNotEmpty ?? false))) {
      _artistProfile = cachedProfile;
      _tracks = List.of(cachedProfile.topSongs);
      if (cachedProfile.imageUrl.isNotEmpty) {
        _resolvedImage = cachedProfile.imageUrl;
      }
      if (cachedProfile.coverUrl.isNotEmpty) {
        _resolvedBanner = cachedProfile.coverUrl;
      }
      if (cachedProfile.bio.isNotEmpty) {
        _resolvedBio = cachedProfile.bio;
      }
      _loading = false;
    } else {
      final cachedAvatar = ArtistService.getCachedAvatar(widget.artistName);
      if (cachedAvatar != null && cachedAvatar.isNotEmpty) {
        _resolvedImage = cachedAvatar;
      }
    }

    final seedUrl =
        _resolvedBanner ?? _resolvedImage ?? widget.imageUrl ?? '';
    if (seedUrl.isEmpty) {
      // Resolve the artist's hero avatar fast (~200-400ms) in parallel without waiting for full discography
      ArtistService.resolveArtistAvatar(widget.artistName).then((url) {
        if (mounted &&
            url.isNotEmpty &&
            (_resolvedImage == null || _resolvedImage!.isEmpty)) {
          setState(() {
            _resolvedImage = url;
          });
        }
      });
    }

    _load();
    LibraryStore.instance.ensureLoaded();
    LibraryStore.instance.addListener(_onLibrary);
    _sc.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LibraryStore.instance.removeListener(_onLibrary);
    _sc.removeListener(_onScroll);
    _accel?.cancel();
    _live.dispose();
    _tilt.dispose();
    _sc.dispose();
    super.dispose();
  }

  /* ------------------------- living cover ------------------------ */
  double get _offset => _sc.hasClients ? _sc.offset : 0.0;

  void _onScroll() {
    final vis = _offset < _heroH * 0.8;
    if (vis != _heroVisible) {
      _heroVisible = vis;
      _syncMotion();
    }
  }

  bool _onScrollNote(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification && !_scrolling) {
      _scrolling = true;
      _syncMotion();
    } else if (n is ScrollEndNotification && _scrolling) {
      _scrolling = false;
      _syncMotion();
    }
    return false;
  }

  /// Nothing moves when reduce-motion is on, the screen is covered or the
  /// hero is off-screen; drift/breathing also rest while scrolling or app is backgrounded.
  void _syncMotion() {
    if (!mounted) return;
    final canRun = !_reduceMotion && _routeActive && _heroVisible && _appResumed;
    if (canRun && !_scrolling) {
      if (!_live.isAnimating) _live.repeat(reverse: true);
    } else {
      _live.stop();
    }
    if (canRun && !_scrolling) {
      _startTilt();
    } else {
      _stopTilt();
    }
    if (_reduceMotion) _tilt.value = Offset.zero;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    if (_appResumed != isResumed) {
      _appResumed = isResumed;
      _syncMotion();
    }
  }

  void _startTilt() {
    if (_accel != null) return;
    try {
      _accel =
          accelerometerEventStream(
            samplingPeriod: SensorInterval.gameInterval,
          ).listen((e) {
            final n = _neutral ??= Offset(e.x, e.y);
            _neutral = Offset(
              n.dx + (e.x - n.dx) * 0.004,
              n.dy + (e.y - n.dy) * 0.004,
            );
            final tx = ((e.x - n.dx) / 4.5 * _kTiltSign)
                .clamp(-1.0, 1.0)
                .toDouble();
            final ty = ((e.y - n.dy) / 4.5 * _kTiltSign)
                .clamp(-1.0, 1.0)
                .toDouble();
            final c = _tilt.value;
            _tilt.value = Offset(
              c.dx + (tx - c.dx) * 0.12,
              c.dy + (ty - c.dy) * 0.12,
            );
          }, onError: (_) {});
    } catch (_) {}
  }

  void _stopTilt() {
    _accel?.cancel();
    _accel = null;
  }

  Future<ui.Image?> _loadImage(ImageProvider provider) async {
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      final done = Completer<ui.Image>();
      late ImageStreamListener l;
      l = ImageStreamListener(
        (info, _) {
          if (!done.isCompleted) done.complete(info.image.clone());
          stream.removeListener(l);
        },
        onError: (e, _) {
          if (!done.isCompleted) done.completeError(e);
          stream.removeListener(l);
        },
      );
      stream.addListener(l);
      return await done.future.timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Averages the image into one colour for the hero tint.
  Future<void> _extractTint(String url) async {
    try {
      final img = await _loadImage(
        ResizeImage(CachedNetworkImageProvider(url), width: 16, height: 16),
      );
      if (img == null) return;
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      if (bd == null) return;
      double r = 0, g = 0, b = 0, w = 0;
      for (var i = 0; i + 3 < bd.lengthInBytes; i += 4) {
        final pr = bd.getUint8(i).toDouble(),
            pg = bd.getUint8(i + 1).toDouble(),
            pb = bd.getUint8(i + 2).toDouble();
        final mx = math.max(pr, math.max(pg, pb)),
            mn = math.min(pr, math.min(pg, pb));
        final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
        final row = (i ~/ 4) ~/ 16;
        final lowerWeight = row >= 8 ? 1.8 : .8;
        final weight = (0.3 + sat * 1.2) * lowerWeight;
        r += pr * weight;
        g += pg * weight;
        b += pb * weight;
        w += weight;
      }
      if (w == 0) return;
      final hsl = HSLColor.fromColor(
        Color.fromARGB(255, (r / w).round(), (g / w).round(), (b / w).round()),
      );
      final tuned = hsl
          .withSaturation(hsl.saturation.clamp(0.16, 0.58).toDouble())
          .withLightness(hsl.lightness.clamp(0.27, 0.40).toDouble())
          .toColor();
      if (mounted && _coverKey == url) setState(() => _tint = tuned);
    } catch (_) {}
  }

  /// If the image is already an animated GIF / WebP, skip the fake drift.
  Future<void> _detectAnimated(String url) async {
    final lower = url.toLowerCase();
    // Google CDN `-rj` URLs always return static JPEGs; skip duplicate file download
    if (lower.contains('-rj') ||
        (!lower.contains('.gif') && !lower.contains('.webp'))) {
      return;
    }
    var animated = false;
    try {
      final file = await DefaultCacheManager().getSingleFile(url);
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      animated = codec.frameCount > 1;
      codec.dispose();
    } catch (_) {}
    if (!mounted || _coverKey != url) return;
    if (animated != _animatedCover) setState(() => _animatedCover = animated);
  }

  /* ---------------------------- data ---------------------------- */
  Future<void> _load() async {
    try {
      final info = await ArtistService.instance.getArtist(
        widget.artistName,
        browseId: widget.browseId,
      );
      if (info != null) {
        if (mounted) {
          setState(() {
            _artistProfile = info;
            _tracks = List.of(info.topSongs);
            if (info.imageUrl.isNotEmpty) _resolvedImage = info.imageUrl;
            if (info.coverUrl.isNotEmpty) _resolvedBanner = info.coverUrl;
            if (info.bio.isNotEmpty) _resolvedBio = info.bio;
            _loading = false;
          });
        }
        _resolveVideosMetadata(info.musicVideos);
        _fillSongs();
        return;
      }

      final r = await InnerTubeService.instance.search(widget.artistName);
      if (mounted) {
        setState(() {
          _tracks = r;
          _loading = false;
        });
      }
      _fillSongs();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Tops the list up (in the background) so the See All sheet can reach 50.
  Future<void> _fillSongs() async {
    if (_tracks.length >= _kSheetSongs) return;
    final lower = widget.artistName.toLowerCase();
    final songs = List<Track>.of(_tracks);
    final seen = songs.map((s) => s.id).toSet();
    for (final q in [widget.artistName, '${widget.artistName} songs']) {
      if (songs.length >= _kSheetSongs) break;
      try {
        final r = await InnerTubeService.instance
            .search(q)
            .timeout(const Duration(seconds: 5));
        for (final s in r) {
          if (songs.length >= _kSheetSongs) break;
          if ((s.artist.toLowerCase() == lower || s.resolvedArtists.any((a) => a.name.toLowerCase() == lower)) && seen.add(s.id))
            songs.add(s);
        }
      } catch (_) {}
    }
    if (mounted && songs.length > _tracks.length)
      setState(() => _tracks = songs);
  }

  /* --------------------------- actions -------------------------- */
  void _play(List<Track> list, int i, {bool shuffle = false}) {
    if (list.isEmpty) return;
    HapticFeedback.mediumImpact();
    final startIdx = i.clamp(0, list.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.artist,
      id: widget.artistName,
      tracks: list,
      startTrack: list[startIdx],
      title: widget.artistName,
    );
    context.read<PlayerState>().setQueue(
      list,
      startIndex: startIdx,
      shuffle: shuffle,
      collectionLocked: true,
      context: ctx,
    );
  }

  void _openAlbum(_Release r) {
    final lowerType = r.type.toLowerCase();
    final isSingleRelease =
        lowerType == 'single' ||
        AlbumResolver.isSingleReleaseTitle(r.title);
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (_) => AlbumScreen(
          albumTitle: isSingleRelease
              ? MediaNormalizer.cleanTitle(r.title)
              : MediaNormalizer.cleanAlbumTitle(r.title),
          artistName: MediaNormalizer.stripIdNoise(widget.artistName),
          coverUrl: r.cover,
          browseId: AlbumResolver.sanitizeAlbumBrowseId(r.browseId),
          isSingle: isSingleRelease,
        ),
      ),
    );
  }

  void _share(String name) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: name));
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'copy_artist_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Copied',
        body: name,
        leading: const Icon(
          CupertinoIcons.link,
          color: Color(0xFFE11D48),
          size: 18,
        ),
      ),
    );
  }

  /// Bottom sheet with up to 50 songs (the stack's songs come first).
  void _showAllSongs(List<Track> list, String name) {
    HapticFeedback.selectionClick();
    final player = context.read<PlayerState>();
    DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        builder: (sheetCtx) => DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, sc) => BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(30)),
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
              child: ListenableBuilder(
                listenable: player,
                builder: (context, child) {
                  final cur = player.currentTrack?.id;
                  return CustomScrollView(
                    controller: sc,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            const SizedBox(height: 10),
                            Container(
                              width: 36,
                              height: 4.5,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(2.5),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Top Songs',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.5,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$name · ${list.length} ${list.length == 1 ? 'song' : 'songs'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _Press(
                                    scale: 0.88,
                                    onTap: () => Navigator.of(sheetCtx).pop(),
                                    child: Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.white.withValues(alpha: 0.14),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.xmark,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 20),
                              height: 0.5,
                              color: AppColors.hairline,
                            ),
                          ],
                        ),
                      ),
                      SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) => _SongRow(
                          track: list[i],
                          current: cur == list[i].id,
                          playing: cur == list[i].id && player.isPlaying,
                          rightPad: 12,
                          onTap: () => _play(list, i),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: MediaQuery.paddingOf(sheetCtx).bottom + 24,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showAllSection({
    required String title,
    required String subtitle,
    required List<_ArtistSheetEntry> entries,
  }) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        builder: (sheetCtx) => DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, sc) => BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(30)),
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
          child: CustomScrollView(
            controller: sc,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _Press(
                            scale: 0.88,
                            onTap: () => Navigator.of(sheetCtx).pop(),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.xmark,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      height: 0.5,
                      color: AppColors.hairline,
                    ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: entries.length,
                itemBuilder: (_, i) {
                  final e = entries[i];
                  return _Press(
                    scale: 0.985,
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      e.onTap();
                    },
                    child: Container(
                      height: 64,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          SizedBox(
                            width: e.isVideo ? 72 : 48,
                            height: 48,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _Img(
                                  e.coverUrl,
                                  radius: e.circular ? 24 : 6,
                                  circular: e.circular,
                                ),
                                if (e.isVideo)
                                  Center(
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.55,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.play_fill,
                                        size: 11,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                if (e.subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    e.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const Icon(
                            CupertinoIcons.chevron_right,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(sheetCtx).bottom + 24,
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

  void _menu(String name, List<Track> songs, String img) {
    HapticFeedback.selectionClick();
    final following = LibraryStore.instance.isFollowing(name);
    final audience = _audienceLine;
    ZenDropdown.show<void>(
      context: context,
      title: name,
      subtitle: audience.isNotEmpty ? audience : 'Artist',
      coverUrl: img,
      isCircularCover: true,
      shareText: '$name on Zenify',
      shareUrl: 'https://zenify.app/artist/${Uri.encodeComponent(name)}',
      items: [
        if (songs.isNotEmpty)
          ZenDropdownItem(
            title: 'Play Top Songs',
            icon: CupertinoIcons.play_fill,
            onTap: () => _play(songs, 0),
          ),
        if (songs.isNotEmpty)
          ZenDropdownItem(
            title: 'Shuffle Artist',
            icon: CupertinoIcons.shuffle,
            onTap: () => _play(songs, 0, shuffle: true),
          ),
        ZenDropdownItem(
          title: following ? 'Unfollow Artist' : 'Follow Artist',
          icon: following
              ? CupertinoIcons.person_crop_circle_badge_checkmark
              : CupertinoIcons.person_crop_circle_badge_plus,
          onTap: () => LibraryStore.instance.toggleFollow(name, img),
        ),
        ZenDropdownItem(
          title: 'Add to Story',
          icon: CupertinoIcons.paperplane_fill,
          onTap: () {
            Navigator.of(context, rootNavigator: true).push(
              CupertinoPageRoute(
                builder: (_) => StoryPreviewScreen(
                  content: ArtistStoryContent(
                    artistName: name,
                    coverUrl: img,
                    audience: audience.isNotEmpty ? audience : null,
                    topTracks: songs,
                    albumCovers:
                        _artistProfile?.albums
                            .map((a) => a.coverUrl)
                            .where((u) => u.isNotEmpty)
                            .toList() ??
                        const [],
                  ),
                ),
              ),
            );
          },
        ),
        ZenDropdownItem(
          title: 'Copy Artist Link',
          icon: CupertinoIcons.link,
          onTap: () => _share(name),
        ),
      ],
    );
  }

  void _showArtistInfo(String name, String image, _ParsedBio bio) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context, useRootNavigator: true, isScrollControlled: true,
      backgroundColor: const Color(0xFF202024),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: SizedBox(height: MediaQuery.sizeOf(context).height * .74,
          child: Column(children: [
            const SizedBox(height: 12),
            Container(width: 34, height: 4, decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2))),
            Padding(padding: const EdgeInsets.all(18), child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700))),
            Expanded(child: SingleChildScrollView(child: Padding(padding: const EdgeInsets.only(bottom: 24),
              child: _AboutCard(imageUrl: image, statValue: _statValue, statLabel: _statLabel, bio: bio)))),
          ]),
        ),
      ),
    );
  }

  /* -------------------------- derived data ----------------------- */
  static String _stripUnit(String s) => s
      .replaceAll(
        RegExp(r'\s*monthly\s*(listeners|audience)?', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'\s*(listeners|audience)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*subscribers?', caseSensitive: false), '')
      .trim();

  String get _monthly => _artistProfile?.monthlyAudience ?? '';
  String get _subs {
    final s = _artistProfile?.subscriberCount ?? '';
    return s == 'Top Artist' ? '' : s;
  }

  /// Listeners when available; subscribers only if there are no listeners.
  /// Strictly prevents duplicate words like "monthly audience monthly listeners".
  String get _audienceLine {
    if (_monthly.isNotEmpty) {
      final clean = _stripUnit(_monthly);
      return clean.isNotEmpty ? '$clean monthly listeners' : '';
    }
    if (_subs.isNotEmpty) {
      final clean = _stripUnit(_subs);
      return clean.isNotEmpty ? '$clean subscribers' : '';
    }
    return '';
  }

  String get _statValue => _stripUnit(_monthly.isNotEmpty ? _monthly : _subs);
  String get _statLabel =>
      _monthly.isNotEmpty ? 'Monthly Listeners' : 'Subscribers';

  double _nameSize(String n) {
    final len = n.length;
    if (len <= 12) return 36;
    if (len <= 20) return 32;
    if (len <= 32) return 28;
    return 24;
  }

  /* ----------------------------- build ---------------------------- */
  @override
  Widget build(BuildContext context) {
    // Playback position updates should not rebuild the artist's shelves.
    context.select<PlayerState, (String?, String?, bool)>((p) =>
        (p.currentTrack?.id, p.currentTrack?.artist, p.isPlaying));
    final player = context.read<PlayerState>();
    final width = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    final textScaler = MediaQuery.textScalerOf(context);

    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = TickerMode.valuesOf(context).enabled;
    if (reduce != _reduceMotion || active != _routeActive) {
      _reduceMotion = reduce;
      _routeActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
    }

    final rawCleaned = MediaNormalizer.stripIdNoise(
      MediaNormalizer.formatArtists(widget.artistName),
    );
    final name = (rawCleaned.isNotEmpty && !rawCleaned.startsWith('UC'))
        ? rawCleaned
        : (_artistProfile?.name.isNotEmpty == true ? _artistProfile!.name : 'Artist');
    final namePainter = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          fontSize: _nameSize(name),
          height: 1.06,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.0,
        ),
      ),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: math.max(120.0, width - 40));
    // Stable geometry: artwork resolution must not move the controls under a finger.
    const playAreaH = 14.0 + 64.0 + 14.0;
    final footerH = namePainter.height + playAreaH;
    namePainter.dispose();
    final heroSpace = math.max(MediaQuery.paddingOf(context).top + 110,
      math.min(width * .93, screenH * .47));
    final heroH = heroSpace + footerH;
    final heroImgH = heroH;
    _heroH = heroH;
    final following = LibraryStore.instance.isFollowing(name);
    final curTrack = player.currentTrack;
    final curIsArtist =
        curTrack != null &&
        (curTrack.artist.toLowerCase() == name.toLowerCase() ||
            curTrack.resolvedArtists.any(
              (a) => a.name.toLowerCase() == name.toLowerCase(),
            ));
    final isArtistPlaying = player.isPlaying && curIsArtist;

    final lower = name.toLowerCase();
    final own = _tracks.where((t) => t.artist.toLowerCase() == lower ||
        t.resolvedArtists.any((a) => a.name.toLowerCase() == lower)).toList();
    // Provider's artist-specific topSongs are authoritative. Generic search is not.
    final allSongs = _artistProfile != null ? _tracks : own;
    final audioSongs = allSongs
        .where((t) =>
            !t.isVideo &&
            !Track.detectIsVideo(t.title, t.album) &&
            t.album.toLowerCase() != 'music video')
        .toList();
    final songs = audioSongs.take(_kSheetSongs).toList(); // sheet + queue
    final stackSongs = songs.take(_kStackSongs).toList(); // first section

    final rawAlbums = _artistProfile?.albums ?? const <ArtistReleaseItem>[];
    final rawSingles = _artistProfile?.singles ?? const <ArtistReleaseItem>[];
    final albums = rawAlbums
        .where(
          (a) =>
              a.type.toLowerCase() == 'album' &&
              !AlbumResolver.isSingleReleaseTitle(a.title),
        )
        .map(
          (a) => _Release(
            a.title,
            a.coverUrl,
            browseId: a.browseId,
            year: a.year,
            type: 'Album',
          ),
        )
        .toList();
    final seenSingleKeys = <String>{};
    final singles = <_Release>[];
    for (final s in [
      ...rawSingles.where((s) => s.type.toLowerCase() != 'album'),
      ...rawAlbums.where(
        (a) =>
            a.type.toLowerCase() != 'album' ||
            AlbumResolver.isSingleReleaseTitle(a.title),
      ),
    ]) {
      final key = (s.browseId != null && s.browseId!.isNotEmpty)
          ? s.browseId!
          : MediaNormalizer.cleanCompactTitle(s.title).toLowerCase();
      if (key.isEmpty || !seenSingleKeys.add(key)) continue;
      singles.add(
        _Release(
          s.title,
          s.coverUrl,
          browseId: s.browseId,
          year: s.year,
          type: s.type.toLowerCase() == 'ep' ? 'EP' : 'Single',
        ),
      );
    }
    final releases = [...albums, ...singles];
    int releaseYear(_Release r) => int.tryParse(
        RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(r.year)?.group(0) ?? '') ?? 0;
    _Release? latest;
    for (final release in releases) {
      if (latest == null || releaseYear(release) > releaseYear(latest)) latest = release;
    }
    final featuredRelease = latest;
    final profileVideos = _artistProfile?.musicVideos ?? const <Track>[];
    final extraVideos = _tracks
        .where((t) =>
            t.isVideo ||
            Track.detectIsVideo(t.title, t.album) ||
            t.album.toLowerCase() == 'music video')
        .toList();
    final seenVidIds = <String>{};
    final musicVideos = <Track>[];
    for (final v in [...profileVideos, ...extraVideos]) {
      if (seenVidIds.add(v.id)) musicVideos.add(v);
    }
    final videoTracks = musicVideos.map((v) {
      final cleanId = v.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      var art = _resolvedVideoArtists[cleanId] ?? v.artist;
      if (art.isEmpty ||
          art.toLowerCase() == 'unknown artist' ||
          MediaNormalizer.isDistributorOrLabel(art) ||
          MediaNormalizer.isNonArtistCreditSegment(art)) {
        art = MediaNormalizer.extractArtistsFromVideoTitle(
          v.title,
          defaultArtist: name,
        );
      }
      if (art.isEmpty) art = name;
      final resolvedTitle = _resolvedVideoTitles[cleanId];
      final cleanTitle = (resolvedTitle != null && resolvedTitle.isNotEmpty)
          ? resolvedTitle
          : MediaNormalizer.cleanVideoTitle(v.title, knownArtists: art);
      final resolvedYr = _resolvedVideoYears[cleanId] ?? v.year;
      return v.copyWith(
        isVideo: true,
        title: cleanTitle,
        artist: art,
        year: resolvedYr,
      );
    }).toList();
    final featuredPlaylists = _artistProfile?.featuredPlaylists ?? const [];

    String resolveVideoYear(Track vt) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (_resolvedVideoYears.containsKey(cleanId) && _resolvedVideoYears[cleanId]!.isNotEmpty) {
        return _resolvedVideoYears[cleanId]!;
      }
      if (vt.year != null && RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        return RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(vt.year!)!.group(0)!;
      }
      // Schedule background resolution once if not already attempted for this videoId
      if (cleanId.isNotEmpty &&
          !_attemptedVideoIds.contains(cleanId) &&
          !_resolvingVideoIds.contains(cleanId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _resolveVideosMetadata([vt]);
        });
      }
      return '';
    }

    final related =
        _artistProfile != null && _artistProfile!.relatedArtists.isNotEmpty
        ? _artistProfile!.relatedArtists
        : const <RelatedArtistItem>[];

    final rawImg =
        _resolvedImage ??
        widget.imageUrl ??
        '';
    final img = rawImg.isNotEmpty
        ? MediaNormalizer.upgradeArtworkUrl(rawImg, isArtistAvatar: true)
        : '';
    final rawBanner =
        _resolvedBanner ??
        _resolvedImage ??
        widget.imageUrl ??
        (img.isNotEmpty ? img : '');
    final bannerImg = rawBanner.isNotEmpty
        ? resolveFullArtistHeroUrl(rawBanner)
        : '';

    if (_coverKey != bannerImg && bannerImg.isNotEmpty) {
      _coverKey = bannerImg;
      _extractTint(bannerImg);
      _detectAnimated(bannerImg);
    }

    final bio = _parseBio((_resolvedBio ?? widget.bio ?? '').trim(), name);

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: _tint),
                duration: reduce ? Duration.zero : const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, color, __) {
                  final base = Color.lerp(color ?? _tint, const Color(0xFF101014), .25)!;
                  return Stack(children: [
                    _backdrop(base, heroH),
                    _heroArt(base, heroH, heroImgH, bannerImg, img, footerH),
                  ]);
                },
              ),
            ),
          ),
              NotificationListener<ScrollNotification>(
                onNotification: _onScrollNote,
                child: CustomScrollView(
                  controller: _sc,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    // ───────── Hero text + actions ─────────
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(height: heroSpace),
                          _Reveal(
                            delay: const Duration(milliseconds: 120),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    name,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: _nameSize(name),
                                      height: 1.06,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.0,
                                      shadows: [
                                        Shadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.48,
                                          ),
                                          blurRadius: 12,
                                        ),
                                      ],
                                    ),
                                  ),

                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          // Shuffle · Play · Follow
                          _Reveal(
                            delay: const Duration(milliseconds: 220),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (bio.text.isNotEmpty || _statValue.isNotEmpty)
                                    _ActionCircle(
                                      icon: CupertinoIcons.info_circle,
                                      onTap: () => _showArtistInfo(name, bannerImg.isNotEmpty ? bannerImg : img, bio),
                                    )
                                  else if (songs.isNotEmpty)
                                    _ActionCircle(
                                      icon: CupertinoIcons.shuffle,
                                      onTap: () => _play(songs, 0, shuffle: true),
                                    )
                                  else
                                    const SizedBox(width: 44),
                                  const SizedBox(width: 24),
                                  _PlayPill(
                                      enabled: songs.isNotEmpty || curIsArtist,
                                      isPlaying: isArtistPlaying,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        if (isArtistPlaying) {
                                          player.pause();
                                        } else if (curIsArtist) {
                                          player.resume();
                                        } else {
                                          _play(songs, 0);
                                        }
                                      },
                                  ),
                                  const SizedBox(width: 24),
                                  _FollowCircle(
                                    following: following,
                                    onTap: () {
                                      HapticFeedback.mediumImpact();
                                      LibraryStore.instance.toggleFollow(
                                        name,
                                        img,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                      ),
                    ),

                    // ───────── Body: independent lazy sliver children ─────────
                    SliverList(
                      delegate: SliverChildListDelegate([
                            if (_loading)
                              const Padding(
                                padding: EdgeInsets.only(top: 28),
                                child: _Skeleton(),
                              )
                            else ...[
                            if (songs.isEmpty && featuredRelease == null && musicVideos.isEmpty &&
                                featuredPlaylists.isEmpty && related.isEmpty && bio.text.isEmpty && _statValue.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(40),
                                child: Center(
                                  child: Text(
                                    'No artist content available.',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              if (featuredRelease != null) ...[
                                _LatestRelease(
                                  release: featuredRelease,
                                  subtitle: featuredRelease.year.isNotEmpty
                                      ? '${featuredRelease.type} · ${featuredRelease.year}'
                                      : featuredRelease.type,
                                  onTap: () => _openAlbum(featuredRelease),
                                ),
                              ],

                              if (stackSongs.isNotEmpty) ...[
                              _SecHeader(
                                'Top Songs',
                                onSeeAll: () => _showAllSongs(songs, name),
                              ),
                              _TopSongsStack(
                                songs: stackSongs,
                                curId: curTrack?.id,
                                isPlaying: player.isPlaying,
                                onPlay: (i) => _play(songs, i),
                              ),
                              ],

                              if (albums.isNotEmpty) ...[
                                _SecHeader(
                                  'Albums',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Albums',
                                    subtitle:
                                        '$name · ${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                                    entries: [
                                      for (final a in albums)
                                        _ArtistSheetEntry(
                                          title:
                                              MediaNormalizer.cleanAlbumTitle(
                                                a.title,
                                              ),
                                          subtitle: a.year.isNotEmpty
                                              ? a.year
                                              : 'Album',
                                          coverUrl: a.cover,
                                          onTap: () => _openAlbum(a),
                                        ),
                                    ],
                                  ),
                                ),
                                _Shelf(
                                  key: const PageStorageKey('artist-albums'),
                                  count: albums.length,
                                  builder: (i) => _Cover(
                                    url: albums[i].cover,
                                    title: MediaNormalizer.cleanAlbumTitle(
                                      albums[i].title,
                                    ),
                                    subtitle: albums[i].year.isNotEmpty
                                        ? albums[i].year
                                        : 'Album',
                                    onTap: () => _openAlbum(albums[i]),
                                  ),
                                ),
                              ],

                              if (singles.isNotEmpty) ...[
                                _SecHeader(
                                  'Singles & EPs',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Singles & EPs',
                                    subtitle:
                                        '$name · ${singles.length} ${singles.length == 1 ? 'release' : 'releases'}',
                                    entries: [
                                      for (final s in singles)
                                        _ArtistSheetEntry(
                                          title:
                                              MediaNormalizer.cleanCompactTitle(
                                                s.title,
                                              ),
                                          subtitle: s.year.isNotEmpty
                                              ? '${s.type} · ${s.year}'
                                              : (s.tracks.length == 1
                                                    ? 'Single'
                                                    : 'EP'),
                                          coverUrl: s.cover,
                                          onTap: () => _openAlbum(s),
                                        ),
                                    ],
                                  ),
                                ),
                                _Shelf(
                                  key: const PageStorageKey('artist-singles'),
                                  count: singles.length,
                                  builder: (i) => _Cover(
                                    url: singles[i].cover,
                                    title: MediaNormalizer.cleanCompactTitle(
                                      singles[i].title,
                                    ),
                                    subtitle: singles[i].year.isNotEmpty
                                        ? '${singles[i].type} · ${singles[i].year}'
                                        : (singles[i].tracks.length == 1
                                              ? 'Single'
                                              : 'EP'),
                                    onTap: () => _openAlbum(singles[i]),
                                  ),
                                ),
                              ],

                              if (musicVideos.isNotEmpty) ...[
                                _SecHeader(
                                  'Music Videos',
                                  onSeeAll: musicVideos.length > 2
                                      ? () => _showAllSection(
                                          title: 'Music Videos',
                                          subtitle:
                                              '$name · ${musicVideos.length} ${musicVideos.length == 1 ? 'video' : 'videos'}',
                                          entries: [
                                            for (
                                              var idx = 0;
                                              idx < videoTracks.length;
                                              idx++
                                            )
                                              _ArtistSheetEntry(
                                                title:
                                                    MediaNormalizer.cleanVideoTitle(
                                                      videoTracks[idx].title,
                                                      knownArtists:
                                                          videoTracks[idx].artist,
                                                    ),
                                                subtitle: resolveVideoYear(
                                                  videoTracks[idx],
                                                ),
                                                coverUrl:
                                                    videoTracks[idx].coverUrl,
                                                isVideo: true,
                                                onTap: () =>
                                                    _play(videoTracks, idx),
                                              ),
                                          ],
                                        )
                                      : null,
                                ),
                                _VideoShelf(
                                  key: const PageStorageKey('artist-videos'),
                                  count: videoTracks.length,
                                  builder: (i) => _VideoCard(track: videoTracks[i], fallbackYear: resolveVideoYear(videoTracks[i]), onTap: () => _play(videoTracks, i)),
                                ),
                              ],

                              if (featuredPlaylists.isNotEmpty) ...[
                                _SecHeader(
                                  'Featured On',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Featured On',
                                    subtitle: 'Playlists featuring $name',
                                    entries: [
                                      for (final p in featuredPlaylists)
                                        _ArtistSheetEntry(
                                          title: p.title,
                                          subtitle: p.subtitle ?? 'Playlist',
                                          coverUrl: p.coverUrl,
                                          onTap: () => Navigator.push(
                                            context,
                                            ZenPageRoute(
                                              builder: (_) => AlbumScreen(
                                                albumTitle: p.title,
                                                artistName: name,
                                                coverUrl: p.coverUrl,
                                                browseId: p.browseId,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                _Shelf(
                                  key: const PageStorageKey('artist-featuredPlaylists'),
                                  count: featuredPlaylists.length,
                                  builder: (i) => _Cover(
                                    url: featuredPlaylists[i].coverUrl,
                                    title: featuredPlaylists[i].title,
                                    subtitle:
                                        featuredPlaylists[i].subtitle ??
                                        'Playlist',
                                    onTap: () => Navigator.push(
                                      context,
                                      ZenPageRoute(
                                        builder: (_) => AlbumScreen(
                                          albumTitle:
                                              featuredPlaylists[i].title,
                                          artistName: name,
                                          coverUrl:
                                              featuredPlaylists[i].coverUrl,
                                          browseId:
                                              featuredPlaylists[i].browseId,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (related.isNotEmpty) ...[
                                _SecHeader(
                                  'Fans Might Also Like',
                                  onSeeAll: () => _showAllSection(
                                    title: 'Fans Might Also Like',
                                    subtitle: 'Similar to $name',
                                    entries: [
                                      for (final r in related)
                                        _ArtistSheetEntry(
                                          title: r.name,
                                          subtitle: 'Artist',
                                          coverUrl: r.imageUrl,
                                          circular: true,
                                          onTap: () => Navigator.push(
                                            context,
                                            ZenPageRoute(
                                              builder: (_) => ArtistScreen(
                                                artistName: r.name,
                                                browseId:
                                                    (r.browseId != null &&
                                                        r.browseId!.isNotEmpty)
                                                    ? r.browseId
                                                    : null,
                                                imageUrl: r.imageUrl.isNotEmpty
                                                    ? r.imageUrl
                                                    : null,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                _Shelf(
                                  key: const PageStorageKey('artist-related'),
                                  count: related.length,
                                  builder: (i) => _Cover(
                                    url: related[i].imageUrl,
                                    title: related[i].name,
                                    subtitle: 'Artist',
                                    circular: true,
                                    onTap: () => Navigator.push(
                                      context,
                                      ZenPageRoute(
                                        builder: (_) => ArtistScreen(
                                          artistName: related[i].name,
                                          browseId:
                                              (related[i].browseId != null &&
                                                  related[i]
                                                      .browseId!
                                                      .isNotEmpty)
                                              ? related[i].browseId
                                              : null,
                                          imageUrl:
                                              related[i].imageUrl.isNotEmpty
                                              ? related[i].imageUrl
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (bio.text.isNotEmpty ||
                                  _statValue.isNotEmpty) ...[
                                const _SecHeader('About'),
                                _AboutCard(
                                  imageUrl: bannerImg.isNotEmpty
                                      ? bannerImg
                                      : (img.isNotEmpty ? img : ''),
                                  statValue: _statValue,
                                  statLabel: _statLabel,
                                  bio: bio,
                                ),
                              ],
                            ],
                            SizedBox(
                              height: 180 + MediaQuery.paddingOf(context).bottom,
                            ),
                      ]),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DynamicIslandHeader(
                  title: name,
                  showBack: true,
                  scrollController: _sc,
                  revealOffset: heroSpace - 40,
                  onBack: () => Navigator.pop(context),
                  onMore: () => _menu(name, songs, img),
                ),
              ),
        ],
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  /// Fixed artist-derived surface: darkens with scroll without a black seam.
  Widget _backdrop(Color base, double heroH) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sc,
      builder: (_, __) {
        final progress = (_offset / math.max(1.0, heroH)).clamp(0.0, 1.0).toDouble();
        final top = Color.lerp(base, const Color(0xFF101014), progress * .35)!;
        final bottom = Color.lerp(base, const Color(0xFF101014), .55 + progress * .18)!;
        return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [top, Color.lerp(top, bottom, .42)!, bottom],
          stops: const [0, .53, 1],
        )));
      },
    ),
  );

  /// Full-bleed image: slow drift + tilt parallax, liquid edge into the tint.
  Widget _fullArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    final quickPreviewUrl = (widget.imageUrl != null &&
            widget.imageUrl!.isNotEmpty &&
            widget.imageUrl != banner)
        ? widget.imageUrl!
        : ((avatar.isNotEmpty && avatar != banner) ? avatar : '');

    final Widget imageWidget;
    if (banner.isEmpty) {
      imageWidget = quickPreviewUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: quickPreviewUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: heroImgH,
              alignment: Alignment.topCenter,
              fadeInDuration: Duration.zero,
              placeholder: (c, u) => ColoredBox(color: base),
              errorWidget: (c, u, e) => ColoredBox(color: base),
            )
          : ColoredBox(color: base);
    } else {
      imageWidget = Stack(
        fit: StackFit.expand,
        children: [
          if (quickPreviewUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: quickPreviewUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: heroImgH,
              alignment: Alignment.topCenter,
              fadeInDuration: Duration.zero,
              placeholder: (c, u) => ColoredBox(color: base),
              errorWidget: (c, u, e) => ColoredBox(color: base),
            ),
          CachedNetworkImage(
            imageUrl: banner,
            fit: BoxFit.cover,
            width: double.infinity,
            height: heroImgH,
            alignment: Alignment.topCenter,
            useOldImageOnUrlChange: true,
            fadeInDuration: const Duration(milliseconds: 180),
            placeholder: (c, u) => quickPreviewUrl.isNotEmpty
                ? const SizedBox.shrink()
                : ColoredBox(color: base),
            errorWidget: (c, u, e) => banner != avatar && avatar.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: avatar,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: heroImgH,
                    alignment: Alignment.topCenter,
                    errorWidget: (_, _, _) => ColoredBox(color: base),
                  )
                : (quickPreviewUrl.isNotEmpty
                    ? const SizedBox.shrink()
                    : ColoredBox(color: base)),
          ),
        ],
      );
    }

    final media = RepaintBoundary(
      child: Transform.scale(
        scaleX: 1.0, // strictly 1.0: zero horizontal zoom or side-crop
        scaleY: 1.0, // strictly 1.0: zero top/bottom cut
        alignment: Alignment.center,
        child: imageWidget,
      ),
    );

    return SizedBox(
      height: heroH,
      width: double.infinity,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0, .73, 1],
        ).createShader(bounds),
        child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -5,
            left: -5,
            right: -5,
            height: heroImgH + 10,
            child: AnimatedBuilder(
              animation: Listenable.merge([_live, _tilt]),
              child: media,
              builder: (_, child) {
                final a = _live.value * math.pi;
                final t = _tilt.value;
                final d = !_animatedCover;
                final dx = _reduceMotion ? 0.0 : (d ? math.cos(a) * 3 : 0.0) - t.dx * 4;
                final dy = _reduceMotion ? 0.0 : (d ? math.cos(2 * a) * 1.5 : 0.0) + t.dy * 2;
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: child,
                );
              },
            ),
          ),
          // status-bar scrim
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 80,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),
          // Tint the lower portrait; the mask dissolves it into the page surface.
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: footerH + 44.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    base.withValues(alpha: 0.30),
                    base.withValues(alpha: 0.62),
                    base.withValues(alpha: 0.90),
                    base,
                  ],
                  stops: const [0.0, 0.26, 0.54, 0.80, 1.0],
                ),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  /// Scrolling gradually blurs the image, pushes it back (parallax + soft
  /// zoom) and dissolves it into the backdrop. Pulling down stretches it.
  Widget _heroArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: heroH,
      child: ClipRect(
        child: AnimatedBuilder(
            animation: _sc,
            child: RepaintBoundary(
              child: _fullArt(base, heroH, heroImgH, banner, avatar, footerH),
            ),
            builder: (_, child) {
              final o = _offset;
              final p = (o / (heroImgH * 0.7)).clamp(0.0, 1.0).toDouble();
              if (p >= 1) return const SizedBox.shrink();
              final e = Curves.easeInOut.transform(p);
              final sigma = _reduceMotion ? 0.0 : e * 18;
              final over = o < 0 ? -o : 0.0;
              final scale = 1.0 + (_reduceMotion ? 0.0 : (over / (heroImgH * 1.8)).clamp(0.0, .22).toDouble());

              Widget w = child!;
              if (sigma > 0.4) {
                w = ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: sigma,
                    sigmaY: sigma,
                    tileMode: TileMode.clamp,
                  ),
                  child: w,
                );
              }
              w = Transform.scale(
                scale: scale,
                alignment: Alignment.topCenter,
                child: w,
              );
              w = Transform.translate(
                offset: Offset(0, o > 0 ? -o * 0.45 : 0),
                child: w,
              );

              // Dissolve toward the artist colour instead of a black panel.
              final blackCover = ((o - (heroImgH * 0.4)) / (heroImgH * 0.5))
                  .clamp(0.0, 1.0)
                  .toDouble();
              if (blackCover > 0.0) {
                w = Stack(
                  fit: StackFit.expand,
                  children: [
                    w,
                    ColoredBox(
                      color: base.withValues(alpha: blackCover),
                    ),
                  ],
                );
              }
              return Opacity(opacity: 1 - Curves.easeInOut.transform(p), child: w);
            },
          ),
      ),
    );
  }
}
```

### `mobile/lib/views/player/player_shell.dart`

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/zen.dart' hide SpringCurve;
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/scrubber_slider.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/player_state.dart';
import '../../services/queue_state.dart';
import '../../services/settings_service.dart';
import '../lyrics/lyrics_sheet.dart';
import 'bleed_artwork.dart';
import 'player_kit.dart';
import 'queue_panel.dart';
import 'studio_fx_sheet.dart';
import 'xfade_layer.dart';
import '../../services/crossfade_controller.dart';
import '../details/artist_screen.dart';
import '../../design_system/widgets/interactive_artists_text.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/library_store.dart';
import '../../services/lyrics_sync_service.dart';
import '../../services/media_router.dart';
import '../../utils/media_normalizer.dart';
import '../shell_screen.dart' show ShellNavigationScope;

const double _kPaused = 0.86; // artwork shrink while paused
// Mini player geometry. [full] = normal pill, [compact] = narrow pill that
// sits beside the dock. Art inset is always (height - art) / 2 = 8, so the
// cover is evenly spaced from the left, top and bottom of the pill.
const double _kMiniH = 54;
const double _kMiniArt = 38;
const double _kMiniSide = 16;
const double _kMiniHCompact = 50;
const double _kMiniArtCompact = 34;
const double _kMiniSideCompact = 76;
const double _kMiniGap = 12; // between cover and text
const double _kMiniBtn = 44; // play / next hit area

/// Single source of truth for the mini pill. The pill AND the flying cover
/// read these numbers, so the cover always lands exactly in the pill's art slot.
class _MiniGeo {
  _MiniGeo(this.dp, this.bottom)
    : side = lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!,
      h = lerpDouble(_kMiniHCompact, _kMiniH, dp)!,
      art = lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!;
  final double dp;
  final double bottom; // distance from screen bottom to the pill bottom
  final double side; // left / right margin of the pill
  final double h;
  final double art;
  double get insetTop => (h - art) / 2;
  double get insetLeft => lerpDouble(10.0, 14.0, dp)!;
  double get inset => insetTop;

  // landscape: wide thumb (capped); portrait / square: square slot, content is cropped
  double artW(double ar) => ar > 1.08 ? math.min(art * ar, art * 1.8) : art;
  Rect artRect(Size size, [double ar = 1.0]) => Rect.fromLTWH(
    side + insetLeft,
    size.height - bottom - h + insetTop,
    artW(ar),
    art,
  );
}

class _WindowClipper extends CustomClipper<RRect> {
  _WindowClipper(this.window, this.radius);
  final Size window; // in the cover's LOCAL (pre-scale) coordinates
  final double radius;
  @override
  RRect getClip(Size box) {
    final w = math.min(box.width, window.width);
    final h = math.min(box.height, window.height);
    final maxR = math.min(w, h) / 2;
    return RRect.fromRectAndRadius(
      Rect.fromCenter(center: box.center(Offset.zero), width: w, height: h),
      Radius.circular(math.min(radius, maxR)),
    );
  }

  @override
  bool shouldReclip(_WindowClipper o) =>
      o.window != window || o.radius != radius;
}

double _clampAr(double ar) => ar.clamp(9 / 22, 22 / 9).toDouble();

/// Rotation morph start: same offset from the screen centre, size unchanged.
Rect _mapRect(Rect r, Size from, Size to) {
  if (from.isEmpty || to.isEmpty) return r;
  return Rect.fromCenter(
    center: to.center(Offset.zero) + (r.center - from.center(Offset.zero)),
    width: r.width,
    height: r.height,
  );
}

enum _Slot { meta, seek, transport, volume, tools, body }

class _SlotPose {
  const _SlotPose(this.u0, this.u1, this.s0);
  final Offset u0; // old centre, relative to the OLD screen centre
  final Offset u1; // new centre, relative to the NEW screen centre
  final double s0; // old size / new size
}

/// Approximate slot rects of the audio layouts (same numbers as
/// `_sheetColumn` / `_landscapeContent`). Only the START pose uses these,
/// so a few px of error never show: the morph always ends on the real layout.
Map<_Slot, Rect> _slotRects(
  Size size,
  EdgeInsets safe,
  bool land, {
  bool fullBleed = false,
}) {
  if (!land && fullBleed) {
    final bi = _blockBottomInset(safe);
    const dh = _kSeekH + _kRowGap + _kTransportH;
    final seekTop = size.height - bi - dh;
    final seekW = math.min(size.width - 48, 420.0);
    final trW = math.min(size.width - 48, 340.0);
    final toolW = math.min(size.width - 48, 260.0);
    return {
      _Slot.meta: Rect.fromLTWH(
        24,
        seekTop - _kMetaGap - _kMetaH,
        size.width - 48,
        _kMetaH,
      ),
      _Slot.seek: Rect.fromLTWH(
        (size.width - seekW) / 2,
        seekTop,
        seekW,
        _kSeekH,
      ),
      _Slot.transport: Rect.fromLTWH(
        (size.width - trW) / 2,
        seekTop + _kSeekH + _kRowGap,
        trW,
        _kTransportH,
      ),
      _Slot.tools: Rect.fromLTWH(
        (size.width - toolW) / 2,
        size.height - safe.bottom - 16 - 44,
        toolW,
        44,
      ),
      _Slot.body: Rect.fromLTRB(0, safe.top + 97, size.width, size.height),
    };
  }
  if (!land) {
    final g = _PortraitAudioGeo(size, safe);
    return {
      _Slot.meta: Rect.fromLTWH(g.controlInset, g.metaTop, g.controlWidth, g.metaH),
      _Slot.seek: Rect.fromLTWH(g.controlInset, g.seekTop, g.controlWidth, g.seekH),
      _Slot.transport: Rect.fromLTWH(
        (size.width - g.transportW) / 2, g.transportTop, g.transportW, g.transportH,
      ),
      _Slot.tools: Rect.fromLTWH(
        (size.width - g.toolsW) / 2, size.height - g.toolsBottom - 44, g.toolsW, 44,
      ),
      _Slot.body: Rect.fromLTRB(0, safe.top + 97, size.width, size.height),
    };
  }
  final art = _landscapeArtRect(size, safe);
  final pad = _landscapePad(size);
  final paneLeft = art.right + 40;
  final paneRight = math.max(safe.right + pad, size.width - paneLeft - 560);
  final paneW = size.width - paneLeft - paneRight;
  final top = art.top + 4;
  final ctrlH = math.max(0.0, art.bottom - top - 54);
  const metaH = 50.0;
  const volH = 28.0;
  final trH = (ctrlH * 0.30).clamp(68.0, 92.0).toDouble();
  final gap = math.max(0.0, (ctrlH - (metaH + _kSeekH + trH + volH)) / 3);
  final seekTop = top + metaH + gap;
  final trTop = seekTop + _kSeekH + gap;
  return {
    _Slot.meta: Rect.fromLTWH(paneLeft, top, paneW, metaH),
    _Slot.seek: Rect.fromLTWH(paneLeft, seekTop, paneW, _kSeekH),
    _Slot.transport: Rect.fromLTWH(paneLeft, trTop, paneW, trH),
    _Slot.volume: Rect.fromLTWH(paneLeft, trTop + trH + gap, paneW, volH),
    _Slot.tools: Rect.fromLTWH(
      paneLeft + (paneW - 196) / 2,
      art.bottom - 46,
      196,
      46,
    ),
    _Slot.body: Rect.fromLTRB(
      paneLeft,
      top,
      size.width - paneRight,
      art.bottom,
    ),
  };
}

/// Big card for a video (portrait). Fits inside the art region, centered.
Rect _videoBigRect(Size size, EdgeInsets safe, double ar) {
  final region = Rect.fromLTRB(
    16,
    safe.top + 63, // same top as _bigOrFallback
    size.width - 16,
    _bleedRect(size, safe).bottom, // same bottom as the full-bleed slot
  );
  double w = region.width;
  double h = w / ar;
  if (h > region.height) {
    h = region.height;
    w = h * ar;
  }
  return Rect.fromCenter(center: region.center, width: w, height: h);
}

/// Landscape video: the cover flies out to fill the whole screen (contain).
Rect _videoFullRect(Size size, double ar) {
  double w = size.width;
  double h = w / ar;
  if (h > size.height) {
    h = size.height;
    w = h * ar;
  }
  return Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
}

/// Shared side margin in landscape (art's left edge == right pane's right edge).
double _landscapePad(Size size) => math.max(28.0, size.width * 0.06);

/// Landscape: big square artwork on the left, centred vertically (Apple Music).
Rect _landscapeArtRect(Size size, EdgeInsets safe) {
  final vPad = math.max(
    math.max(safe.top, safe.bottom),
    math.max(16.0, size.height * 0.075),
  );
  final side = math
      .min(size.height - vPad * 2, size.width * 0.46)
      .clamp(120.0, 640.0)
      .toDouble();
  final symSafe = math.max(safe.left, safe.right);
  final left = symSafe + _landscapePad(size);
  final top = (size.height - side) / 2;
  return Rect.fromLTWH(left, top, side, side);
}

/// Artwork corner radii (visual points, independent of the morph scale).
const double _kRadiusMini = 6;
const double _kRadiusBig = 12;
const double _kRadiusDocked = 7;

/// Auto-hide bottom controls after 3 seconds of inactivity in lyrics mode.
/// The countdown only starts once the lyrics are fully visible.
const Duration _kIdleHide = Duration(seconds: 3);

/// After the lyrics / queue appear, scroll notifications are ignored for this
/// long so the initial auto-scroll can never hide the controls.
const Duration _kPanelScrollGrace = Duration(milliseconds: 900);

/// Rotation morph: slightly under-damped (ζ≈0.73) so the cover overshoots a
/// hair and settles like a real object.
const SpringDescription _kRotSpring = SpringDescription(
  mass: 1,
  stiffness: 170,
  damping: 19,
);

/// `_dock` during a rotation: critically damped, no bounce.
const SpringDescription _kRotDockSpring = SpringDescription(
  mass: 1,
  stiffness: 190,
  damping: 27.6,
);

/// Landscape video fit <-> fill zoom.
const SpringDescription _kFillSpring = SpringDescription(
  mass: 1,
  stiffness: 260,
  damping: 26,
);

/// ±10s buttons / double-tap flash: lively kick with a bouncy return.
const SpringDescription _kSkipSpring = SpringDescription(
  mass: 0.7,
  stiffness: 300,
  damping: 13,
);

/// Cover docking spring (art <-> header). Critically damped: no bounce.
const SpringDescription _kDockSpring = SpringDescription(
  mass: 1,
  stiffness: 360,
  damping: 38, // ζ≈1
);

/// Sheet close spring. CRITICALLY damped (damping = 2·√stiffness). Softer than
/// before so the glide to the mini player is clearly visible (~0.35s) even
/// from a light flick, and it never undershoots below 0.
const SpringDescription _kCloseSpring = SpringDescription(
  mass: 1.0,
  stiffness: 220,
  damping: 29.7, // ζ≈1
);

/// Sheet open spring. Tiny settle, like iOS.
const SpringDescription _kOpenSpring = SpringDescription(
  mass: 1.0,
  stiffness: 380,
  damping: 37,
);

/// Button press: fast, no overshoot. Release: lively bounce back.
const SpringDescription _kPressSpring = SpringDescription(
  mass: 1,
  stiffness: 700,
  damping: 40,
);
const SpringDescription _kReleaseSpring = SpringDescription(
  mass: 1,
  stiffness: 420,
  damping: 15,
);

/// LANDSCAPE: controls <-> lyrics / queue swap. Critically damped (ζ≈1,
/// damping = 2·√stiffness): a soft, fast ease with zero overshoot.
const SpringDescription _kPanelSpring = SpringDescription(
  mass: 1,
  stiffness: 300,
  damping: 34.6,
);

/// LANDSCAPE video: controls show / hide. A hair under critical = a tiny
/// natural settle on the scale, none on the opacity (it is clamped).
const SpringDescription _kVideoUiSpring = SpringDescription(
  mass: 1,
  stiffness: 360,
  damping: 30,
);

/// The mini player pill is fully gone once the sheet is this far open.
const double _kMiniFadeSpan = 0.14;

/// Page dim behind the sheet (0..1 black) when fully open.
const double _kScrimMax = 0.6;

/// Where the sheet starts (fraction of screen height from top).
/// 0.70 means the sheet starts from 30% height of the screen from bottom.
const double _kSheetStartY = 0.70;

/// Sheet opacity: exactly 0% until the sheet has travelled _kSheetFadeStart,
/// then an ease-in (quadratic) ramp, reaching 100% only at _kSheetFadeEnd.
const double _kSheetFadeStart = 0.20;
const double _kSheetFadeEnd = 0.95;

/// Tap vs scroll threshold for the controls show / hide logic.
const double _kTapSlop = 18.0;

/// The parent (tab bar / dock) rebuilds on [PlayerShell.sheetProgress]. Every
/// publish = one parent rebuild in the middle of the animation, so only
/// publish in coarse steps (+ the end points).
const double _kPublishStep = 0.2;

/// Sheet progress below which the dock / tab bar is allowed to come back
/// DURING a close. 0.0 = only after the cover has fully landed in the mini
/// player (the dock's blurred glass then can't steal frames from the glide).
/// Raise it (e.g. 0.08) if you want the dock to return slightly earlier.
const double _kDockReturnAt = 0.0;

/// Lyrics / queue body: fades in only AFTER the cover has docked, and fades
/// out quickly. While the cover glides the body is not painted at all, so the
/// glide is just one image moving = buttery smooth.
const Duration _kBodyFadeIn = Duration(milliseconds: 240);
const Duration _kBodyFadeOut = Duration(milliseconds: 110);

double _smooth(double x) {
  final v = x.clamp(0.0, 1.0).toDouble();
  return v * v * (3 - 2 * v);
}

double _sheetAlpha(double t) {
  final x = ((t - _kSheetFadeStart) / (_kSheetFadeEnd - _kSheetFadeStart))
      .clamp(0.0, 1.0)
      .toDouble();
  return x * x;
}

/// The heavy body (lyrics / queue) is gone by the time the sheet is 70% open,
/// so a closing swipe never has to paint it while the cover flies down.
double _bodyAlpha(double t) => _smooth((t - 0.7) / 0.3);

/// Tap open/close have no finger momentum, so they use softer springs and
/// the cover flight stays visible. Drag releases keep the stiff ones.
const SpringDescription _kOpenTapSpring = SpringDescription(
  mass: 1.0,
  stiffness: 340,
  damping: 35,
);

/// Vertical gap used TWICE in the open sheet, so the rhythm is even.
const double _kRowGap = 56.0;

// Fixed heights of the open-sheet blocks.
const double _kSeekH = 52.0;
const double _kTransportH = 90.0; // height of the play / pause button box
const double _kMetaH = 50.0; // title + artist row (incl. its bottom padding)
const double _kMetaGap = 3.0; // gap between the title row and the seekbar

/// Distance from the screen bottom to the bottom of the seekbar / transport
/// block (= top of the last row + _kRowGap).
double _blockBottomInset(EdgeInsets safe) => 44.0 + 16 + safe.bottom + _kRowGap;

/// Classic portrait audio layout, calibrated against the reference player.
/// All positions are logical pixels; safe areas and compact heights are respected.
/// The same rects drive both the steady layout and rotation start poses.
class _PortraitAudioGeo {
  _PortraitAudioGeo(this.size, this.safe);
  final Size size;
  final EdgeInsets safe;

  double get scale => math.min(size.width / 424.0, size.height / 932.0)
      .clamp(0.72, 1.25).toDouble();
  double get controlInset => math.max(
    math.max(size.width * 0.076, (size.width - 420.0) / 2),
    math.max(safe.left, safe.right) + 8.0,
  );
  double get controlWidth => math.max(0.0, size.width - 2 * controlInset);
  double get toolsBottom => safe.bottom + 21.0 * scale;
  double get toolsCenter => size.height - toolsBottom - 22.0;
  double get transportH => 90.0 * scale;
  double get transportCenter => toolsCenter - 112.0 * scale;
  double get transportTop => transportCenter - transportH / 2;
  double get blockBottom => size.height - transportCenter - transportH / 2;
  double get transportW => math.min(size.width * 0.75, 340.0);
  // Reference scrubber: 38dp gesture area, 22dp time/badge row.
  double get seekH => 60.0;
  double get seekTop => transportCenter - 123.0 * scale - 25.0;
  double get rowGap => math.max(0.0, transportTop - seekTop - seekH);
  double get metaH => math.max(50.0, 50.0 * scale);
  double get metaCenter => math.min(
    transportCenter - 175.0 * scale,
    seekTop - metaH / 2 - 2.0,
  );
  double get metaTop => metaCenter - metaH / 2;
  double get metaBottom => size.height - metaCenter - metaH / 2;
  double get toolsW => math.min(size.width * 0.486 + 44.0, 260.0);

  Rect get artwork {
    final top = math.max(safe.top + 24.0 * scale, size.height * 0.1165);
    final available = math.max(0.0, metaTop - top - 40.0 * scale);
    final side = math.max(1.0, math.min(
      math.min(size.width * 0.888, 480.0),
      math.min(available, size.width - 2 * math.max(safe.left, safe.right)),
    ));
    return Rect.fromLTWH((size.width - side) / 2, top, side, side);
  }
}

/// Where the full-bleed cover sits.
Rect _bleedRect(Size size, EdgeInsets safe) {
  final dockedBlockH = _kSeekH + _kRowGap + _kTransportH;
  final titleTop =
      size.height -
      _blockBottomInset(safe) -
      dockedBlockH -
      _kMetaGap -
      _kMetaH;
  final bottom = titleTop - 16.0;
  final topLimit = math.max(safe.top, 24.0) + 8.0;
  final maxH = math.max(180.0, bottom - topLimit);
  final side = math.min(size.width, maxH).clamp(180.0, size.width).toDouble();
  final top = bottom - side;
  return Rect.fromLTWH((size.width - side) / 2, top, side, side);
}

enum _Axis { none, x, y }

/// What fills the middle of the open sheet.
enum _Panel { art, lyrics, queue }

/// Drop this ONCE above your tab bar content:
///
///   Stack(children: [ pages, const Positioned.fill(child: PlayerShell()) ])
///
/// Motion model (all springs):
///  • `_sheet`  0 = docked mini, 1 = fully open. Drives the cover flight.
///  • `_dock`   0 = big artwork, 1 = artwork docked top-left in the header.
///    (PORTRAIT only: in landscape the cover never docks, it stays on the left.)
///  • `_bodyIn` 0 = lyrics / queue hidden, 1 = visible. Portrait: rises only
///    AFTER the cover has docked. Landscape: a spring cross-fade with the
///    controls on the right pane.
///  • `_chrome` 0 = bottom controls shown, 1 = hidden (lyrics idle / scroll).
///  • `_videoUiC` landscape video: 1 = controls shown, 0 = hidden.
///
/// PERFORMANCE RULES used everywhere below:
///  1. The widget tree NEVER changes shape while something animates.
///  2. Heavy bodies are mounted BEFORE the glide starts, invisible and
///     NOT PAINTED (Opacity 0 skips painting entirely).
///  3. While the cover glides / the sheet moves, lyrics tickers are muted and
///     nothing heavy is painted: the GPU only moves one cached image.
class PlayerShell extends StatefulWidget {
  static final ValueNotifier<bool> isPlayerOpenNotifier = ValueNotifier<bool>(
    false,
  );
  static final ValueNotifier<int> openRequestNotifier = ValueNotifier<int>(0);

  /// 0 = mini, 1 = fully open. Drive the dock with it.
  static final ValueNotifier<double> sheetProgress = ValueNotifier<double>(0);

  /// Requests any mounted [PlayerShell] to expand smoothly to the full-screen
  /// Now Playing sheet (e.g., when the user taps a YouTube video card).
  static void requestOpen() {
    openRequestNotifier.value++;
  }

  const PlayerShell({
    super.key,
    this.hideMini = false,
    this.miniBottomOffset = 76,
    this.dockProgress = 1.0,
    this.lyricsBuilder,
    this.onGoToArtist,
    this.onGoToAlbum,
    this.isExplicitTrack,
    this.audioQualityLabel,
  });

  final bool hideMini;
  final double dockProgress;

  /// Distance from screen bottom (excluding safe area) to the mini player.
  final double miniBottomOffset;

  /// Inline lyrics body. Defaults to your existing [LyricsSheet].
  final WidgetBuilder? lyricsBuilder;

  /// Called from the track menus. Receives the track (or artist name).
  final void Function(dynamic track)? onGoToArtist;
  final void Function(dynamic track)? onGoToAlbum;

  /// Optional metadata adapters. The model/service remains the source of truth.
  /// No explicit badge or lossless claim is inferred from a title or cover.
  final bool Function(Track track)? isExplicitTrack;
  final String? Function(Track track)? audioQualityLabel;

  @override
  State<PlayerShell> createState() => PlayerShellState();
}

class PlayerShellState extends State<PlayerShell>
    with TickerProviderStateMixin {
  bool get isOpen => _open || _sheet.value > 0.05;
  bool get isPanelOpen => _panel != _Panel.art;
  void closePanel() => _setPanel(_Panel.art);
  void closeSheet({bool artistHandoff = false}) {
    if (!_closing) _close(artistHandoff: artistHandoff);
  }
  void openSheet({double velocity = 0}) => _openSheet(velocity: velocity);

  late final AnimationController _sheet;
  late final AnimationController _pause;
  late final AnimationController _dock;
  late final AnimationController _bodyIn;
  late final AnimationController _chrome;
  late final AnimationController _artX;
  late final AnimationController _vidX;
  late final AnimationController _miniX;
  late final AnimationController _press;
  late final AnimationController _videoUiC; // landscape video controls
  late final AnimationController _rot; // rotation morph 0 -> 1
  late final AnimationController _fillC; // landscape video: 0 fit, 1 fill
  Rect? _rotFrom;
  Rect _curRect = Rect.zero; // where the cover REALLY is (after dock / morph)
  bool _rotPending =
      false; // rotation just happened: frame 1 keeps the old rect
  Size _lastSize = Size.zero;
  EdgeInsets _lastSafe = EdgeInsets.zero;
  bool _rotToLand = false; // direction of the running morph
  double _rotA0 = 0; // start angle of the morph (±90°)
  Map<_Slot, _SlotPose> _slotPose = {};
  Set<_Slot> _rotAppear = {}; // hidden before the turn: fade in while rotating
  bool _rotFromVideoLand = false; // leaving the black landscape video page

  /// Unclamped: lets the cover overshoot for a natural settle.
  double get _rotRaw => _rotPending ? 0.0 : _rot.value;

  /// Clamped + snapped to exactly 1.0 when settled (no permanent saveLayer).
  double get _rotV {
    if (_rotPending) return 0.0;
    final v = _rot.value;
    return v >= 0.998 ? 1.0 : v.clamp(0.0, 1.0).toDouble();
  }

  bool _rotInit = false, _landSeen = false;

  _Panel _bodyPanel = _Panel.art; // what is actually mounted in the middle
  Timer? _mountTimer;
  Timer? _closeSafetyTimer;

  // bumped on every skip so the prev / next icons can nudge with a spring
  final ValueNotifier<int> _prevPulse = ValueNotifier<int>(0);
  final ValueNotifier<int> _nextPulse = ValueNotifier<int>(0);

  // landscape video: ±10s buttons, double-tap skip, fit/fill, swipe-down exit
  final ValueNotifier<int> _skipBackPulse = ValueNotifier<int>(0);
  final ValueNotifier<int> _skipFwdPulse = ValueNotifier<int>(0);
  final ValueNotifier<_SkipFlash?> _skipFlash = ValueNotifier<_SkipFlash?>(
    null,
  );
  DateTime _flashAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _vidLastTap = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _vidChainUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _vidTapTimer;
  bool _videoFill = false;
  double _vidScale = 1.0;
  double _vidDrag = 0.0;
  double _vidDragX = 0.0;

  /// true while ANYTHING is moving (sheet, dock glide, body fade, drag,
  /// close). Used to mute the lyrics / queue tickers so the whole frame
  /// budget belongs to the motion.
  final ValueNotifier<bool> _dockGliding = ValueNotifier<bool>(false);

  static _Panel _preferredMode = _Panel.art;
  bool _open = false;
  _Panel _panel = _Panel.art;
  bool _dragging = false;
  bool _startedClosed = true;
  bool? _wasPlaying;
  int _dir = 1;
  double _travel = 700;
  bool _warm = false;
  Timer? _warmTimer;

  bool _landscape = false;
  bool _videoUiShown = true;
  bool _videoLyrics = false;
  int _videoLyricsOffsetMs = 0;
  String? _currentVideoTrackId;
  Timer? _videoUiTimer;

  bool _chromeHidden = false;
  bool _reordering = false;
  double _scrollAcc = 0;
  final ValueNotifier<bool> _lyricsImmersive = ValueNotifier<bool>(false);

  Timer? _idleTimer;
  int _activePointers = 0;
  bool _userScrolling = false; // finger is dragging (or flinging) a list
  Offset? _downPos;
  bool _pointerMoved = false;
  int _closeToken = 0;
  int _panelToken = 0;
  int _bodyToken = 0;
  bool _closing = false;
  bool _bodyShowing = false; // lyrics / queue body is (becoming) visible
  double _lastPublished = 0;
  bool _scrollGraceActive = false;
  Timer? _scrollGraceTimer;

  /// true when the body swap must be instant (art <-> panel). lyrics <-> queue
  /// keeps a short cross-fade.
  bool _instantSwap = true;

  // where (as a fraction of the lyrics region) the lyrics finish fading out
  // above the seekbar / transport block
  double _lyricsFadeEnd = 0.78;

  bool get _docked => _panel != _Panel.art;

  String? _trackKey;
  String? _shownCover;

  // ── full bleed state ──
  BleedArtwork? _bleedArt;
  String _bleedUrl = '';
  String? _bakingUrl;
  bool _bakeFailed = false;
  int _bakeAttempts = 0;
  DateTime? _nextBakeRetryAt;
  Timer? _bakeRetryTimer;
  int _artworkGeneration = 0;

  List<Color> _palette = const [Color(0xFF34343A), Color(0xFF202024)];

  Color get _seekTint =>
      Color.lerp(
        Colors.white,
        _palette.isNotEmpty ? _palette.first : Colors.white,
        0.35,
      ) ??
      Colors.white;

  bool _playing = false;
  bool _isVideo = false;
  bool _lastIsVideo = false;
  dynamic _duration;

  // gesture state
  _Axis _miniAxis = _Axis.none;
  Offset _miniAcc = Offset.zero;
  _Axis _artAxis = _Axis.none;
  Offset _artAcc = Offset.zero;
  bool _artDragging = false;

  @override
  void initState() {
    super.initState();
    _sheet = AnimationController.unbounded(vsync: this, value: 0);
    _pause = AnimationController.unbounded(vsync: this, value: 1);
    LyricsSyncService.instance.addListener(_onLyricsSyncUpdated);
    _dock = AnimationController.unbounded(vsync: this, value: 0);
    _bodyIn = AnimationController.unbounded(vsync: this, value: 0);
    _chrome = AnimationController.unbounded(vsync: this, value: 0);
    _artX = AnimationController.unbounded(vsync: this, value: 0);
    _vidX = AnimationController.unbounded(vsync: this, value: 0);
    _miniX = AnimationController.unbounded(vsync: this, value: 0);
    _press = AnimationController.unbounded(vsync: this, value: 1);
    _videoUiC = AnimationController.unbounded(vsync: this, value: 1);
    _rot = AnimationController.unbounded(vsync: this, value: 1);
    _fillC = AnimationController.unbounded(vsync: this, value: 0);
    _rot.addStatusListener(_onAnyStatus); // mutes lyrics tickers while morphing
    PlayerShell.openRequestNotifier.addListener(_onOpenRequested);
    _sheet.addListener(_publishProgress);
    _sheet.addListener(_syncDockVisibility);
    _sheet.addListener(_syncGlide);
    _sheet.addStatusListener(_onAnyStatus);
    _dock.addListener(_onDockTick);
    _dock.addStatusListener(_onAnyStatus);
    _bodyIn.addStatusListener(_onAnyStatus);
  }

  void _onAnyStatus(AnimationStatus _) => _syncGlide();

  /// Mutes lyrics / queue tickers while anything moves. NOTE: it must also
  /// listen to the STATUS of the controllers: the last tick of a spring
  /// still reports isAnimating == true, so without the status listener this
  /// would get stuck on "gliding".
  void _syncGlide() {
    final g =
        _dock.isAnimating ||
        _bodyIn.isAnimating ||
        _sheet.isAnimating ||
        _rot.isAnimating ||
        _closing ||
        _dragging;
    if (_dockGliding.value != g) _dockGliding.value = g;
  }

  /// The cover has (almost) docked: only NOW the lyrics / queue fade in.
  /// (Portrait only: in landscape the cover never docks.)
  void _onDockTick() {
    _syncGlide();
    if (_panel != _Panel.art && !_bodyShowing && _open && _dock.value > 0.9) {
      _showBody();
    }
  }

  /// Fades the lyrics / queue body in and starts the idle countdown only when
  /// it is fully visible (a laggy glide can no longer eat the 3 seconds).
  /// Landscape uses a critically damped SPRING (interruptible, carries
  /// velocity); portrait keeps the short timed fade.
  void _startScrollGrace() {
    _scrollGraceTimer?.cancel();
    _scrollGraceActive = true;
    _scrollGraceTimer = Timer(_kPanelScrollGrace, () {
      _scrollGraceActive = false;
    });
  }

  void _showBody() {
    if (_bodyShowing) return;
    _bodyShowing = true;
    _startScrollGrace();
    final token = ++_bodyToken;
    final Future<void> fut = _landscape
        ? _bodyIn.springTo(
            1.0,
            spring: _kPanelSpring,
            velocity: _bodyIn.velocity,
          )
        : _bodyIn.animateTo(1.0, duration: _kBodyFadeIn, curve: Curves.easeOut);
    fut.whenComplete(() {
      if (!mounted || token != _bodyToken || _panel == _Panel.art) return;
      if (_panel == _Panel.lyrics) _scheduleIdle();
    });
  }

  void _syncDockVisibility() {
    if (_closing &&
        _sheet.value < _kDockReturnAt &&
        PlayerShell.isPlayerOpenNotifier.value) {
      PlayerShell.isPlayerOpenNotifier.value = false;
    }
  }

  /// Parent rebuilds on this: only publish coarse steps + the end points.
  void _publishProgress() {
    final v = _sheet.value.clamp(0.0, 1.0).toDouble();
    if ((v - _lastPublished).abs() < _kPublishStep && v != 0.0 && v != 1.0) {
      return;
    }
    _lastPublished = v;
    PlayerShell.sheetProgress.value = v;
  }

  void _onOpenRequested() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !isOpen) {
        _openSheet();
      }
    });
  }

  @override
  void dispose() {
    PlayerShell.openRequestNotifier.removeListener(_onOpenRequested);
    LyricsSyncService.instance.removeListener(_onLyricsSyncUpdated);
    _sheet.removeListener(_publishProgress);
    _sheet.removeListener(_syncDockVisibility);
    _sheet.removeListener(_syncGlide);
    _sheet.removeStatusListener(_onAnyStatus);
    _dock.removeListener(_onDockTick);
    _dock.removeStatusListener(_onAnyStatus);
    _bodyIn.removeStatusListener(_onAnyStatus);
    _rot.removeStatusListener(_onAnyStatus);
    _vidTapTimer?.cancel();
    _skipFlash.dispose();
    _skipBackPulse.dispose();
    _skipFwdPulse.dispose();
    _warmTimer?.cancel();
    _bakeRetryTimer?.cancel();
    _mountTimer?.cancel();
    _idleTimer?.cancel();
    _scrollGraceTimer?.cancel();
    _closeSafetyTimer?.cancel();
    _videoUiTimer?.cancel();
    _lyricsImmersive.dispose();
    _dockGliding.dispose();
    _prevPulse.dispose();
    _nextPulse.dispose();
    for (final c in [
      _sheet,
      _pause,
      _dock,
      _bodyIn,
      _chrome,
      _artX,
      _vidX,
      _miniX,
      _press,
      _videoUiC,
      _rot,
      _fillC,
    ]) {
      c.dispose();
    }
    _preferredMode = _Panel.art;
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  bool _immersiveBarsActive = false;

  void _syncSystemUiForOrientation(bool immersive) {
    if (_immersiveBarsActive == immersive) return;
    _immersiveBarsActive = immersive;
    if (immersive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final l = s.width > s.height;
    if (_rotInit && l != _landSeen && _open && _curRect != Rect.zero) {
      _planRotation(_lastSize, _lastSafe, _landSeen, s, pad, l);
      _rotFrom = _mapRect(_curRect, _lastSize, s);
      _rotToLand = l;
      _rotFromVideoLand = _isVideo && !l;
      _rotPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _rotPending = false;
        _resetVideoForRotation(l);
        if (_reduceMotion) {
          _rotFrom = null;
          _rot.value = 1;
          return;
        }
        _rot.value = 0;
        _rot.springTo(1, spring: _kRotSpring).whenComplete(() {
          if (!mounted || _rot.isAnimating) return;
          _rotFrom = null;
          _rot.value = 1;
        });
      });
    }
    _landSeen = l;
    _lastSize = s;
    _lastSafe = pad;
    _rotInit = true;
  }

  /// Works out where every component sat in the OLD layout once the whole
  /// screen is turned 90° into the new window.
  void _planRotation(
    Size oldS,
    EdgeInsets oldSafe,
    bool oldLand,
    Size newS,
    EdgeInsets newSafe,
    bool newLand,
  ) {
    final oldC = oldS.center(Offset.zero);
    final newC = newS.center(Offset.zero);
    // Which way the phone was turned: the notch / cutout side is the hint.
    // If the spin looks backwards on your device, flip `leftTurn`.
    final leftTurn = newLand
        ? newSafe.left >= newSafe.right
        : oldSafe.left >= oldSafe.right;
    _rotA0 = (newLand ? 1.0 : -1.0) * (leftTurn ? 1.0 : -1.0) * math.pi / 2;

    _slotPose = {};
    if (!_isVideo) {
      final fullBleed = SettingsState.instance.fullBleedArtworkPlayer;
      final o = _slotRects(oldS, oldSafe, oldLand, fullBleed: fullBleed);
      final n = _slotRects(newS, newSafe, newLand, fullBleed: fullBleed);
      n.forEach((k, b) {
        final a = o[k];
        if (a == null || a.isEmpty || b.isEmpty) return;
        _slotPose[k] = _SlotPose(
          a.center - oldC,
          b.center - newC,
          math
              .sqrt((a.width * a.height) / (b.width * b.height))
              .clamp(0.6, 1.6)
              .toDouble(),
        );
      });
    }
    final inPanel = _panel != _Panel.art;
    _rotAppear = {
      if (!newLand && inPanel) ...[_Slot.seek, _Slot.transport],
      if (newLand && inPanel) _Slot.meta,
    };
  }

  _Slot? _slotOf(double b) {
    if (b == 0.58) return _Slot.meta;
    if (b == 0.64) return _Slot.seek;
    if (b == 0.70) return _Slot.transport;
    if (b == 0.74) return _Slot.volume;
    if (b == 0.76) return _Slot.tools;
    return null;
  }

  /// Turns [child] from its place in the OLD layout (screen rotated 90°)
  /// into its real place. The path is an arc around the screen centre, the
  /// angle follows the (slightly under-damped) spring. Constant tree shape.
  Widget _applyMorph(_Slot? slot, Widget child) {
    final pose = slot == null ? null : _slotPose[slot];
    final t = _rotFrom == null
        ? 0.0
        : 1.0 - _rotRaw; // 1 -> 0 (< 0 = overshoot)
    var m = Matrix4.identity();
    var op = 1.0;
    if (t != 0.0) {
      if (pose != null) {
        final ang = _rotA0 * t;
        final v = pose.u1 + (pose.u0 - pose.u1) * t;
        final cs = math.cos(ang), sn = math.sin(ang);
        final rv = Offset(v.dx * cs - v.dy * sn, v.dx * sn + v.dy * cs);
        final d = rv - pose.u1;
        final sc = 1 + (pose.s0 - 1) * t;
        m =
            Matrix4.translationValues(d.dx, d.dy, 0) *
            Matrix4.rotationZ(ang) *
            Matrix4.diagonal3Values(sc, sc, 1);
      }
      if (pose == null || (slot != null && _rotAppear.contains(slot))) {
        op = _smooth((_rotV - 0.15) / 0.6);
      }
    }
    return Opacity(
      opacity: op,
      child: Transform(
        alignment: Alignment.center,
        transform: m,
        child: RepaintBoundary(child: child),
      ),
    );
  }

  void _resetVideoForRotation(bool toLand) {
    _videoFill = false;
    _fillC.value = 0;
    _vidTapTimer?.cancel();
    _videoUiTimer?.cancel();
    if (toLand && _isVideo) {
      _videoUiShown = false; // controls spring in once the video has landed
      _videoUiC.value = 0;
      _pokeVideoUi();
    }
  }

  /// 0..1 progress of the rotation morph for a block that starts at [begin].
  double _rotStage(double begin) {
    final r = _rotV;
    if (r >= 1.0) return 1.0;
    return Curves.easeOutCubic.transform(
      ((r - begin) / (1 - begin)).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Controls arrive from the right going to landscape, from below going
  /// to portrait.
  Offset _rotSlide(double stage) =>
      _rotToLand ? Offset(40 * (1 - stage), 0) : Offset(0, 32 * (1 - stage));

  /// Constant tree shape: always Opacity + Transform (state is never lost).
  Widget _rotReveal({
    required double begin,
    bool slide = true,
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: _rot,
      child: child,
      builder: (_, c) {
        final s = _rotStage(begin);
        return Opacity(
          opacity: s,
          child: Transform.translate(
            offset: slide ? _rotSlide(s) : Offset.zero,
            child: c,
          ),
        );
      },
    );
  }

  /* ───────────────────────── sync with player ───────────────────────── */

  // One identity for the displayed cover, foreground bake, mesh and prewarm.
  // Do not replace a valid album image with a video thumbnail.
  String _artworkUrl(String cover, String? trackId) {
    final raw = cover.trim();
    return raw.isNotEmpty
        ? raw
        : MediaNormalizer.upgradeArtworkUrl(raw, videoId: trackId);
  }

  void _applyBleed(BleedArtwork art) {
    _bleedArt = art;
    if (art.colors.isNotEmpty) _palette = art.colors;
    _bakeFailed = false;
    _bakeAttempts = 0;
    _nextBakeRetryAt = null;
    _bakeRetryTimer?.cancel();
    _bakeRetryTimer = null;
  }

  /// Cached results are synchronous; asynchronous results are generation guarded.
  void _ensureBleed() {
    final url = _bleedUrl;
    if (url.isEmpty || _bleedArt?.key == url || _bakingUrl == url) return;
    if (_bakeFailed &&
        (_bakeAttempts >= 3 ||
            _nextBakeRetryAt == null ||
            DateTime.now().isBefore(_nextBakeRetryAt!)))
      return;
    final service = BleedArtworkService.instance;
    final cached = service.peek(url);
    if (cached != null) {
      _applyBleed(cached);
      return;
    }
    final provider = BleedArtworkService.providerForUrl(url);
    if (provider == null) {
      _bakeFailed = true;
      _bakeAttempts = 3;
      return;
    }
    final generation = _artworkGeneration;
    bool valid() =>
        mounted && generation == _artworkGeneration && _bleedUrl == url;
    _bakingUrl = url;
    _nextBakeRetryAt = null;
    _bakeFailed = false;
    _bakeAttempts++;
    _bakeRetryTimer?.cancel();
    unawaited(() async {
      BleedArtwork? art;
      try {
        art = await service.load(
          url,
          provider,
          onColorsReady: (colors) {
            if (!valid() || colors.isEmpty) return;
            // The mesh is already cached now; one rebuild updates the background
            // and the UI tint. No independent palette extractor competes with it.
            setState(() => _palette = colors);
          },
        );
      } catch (error) {
        debugPrint('PlayerShell artwork: $error');
      }
      if (!valid()) return;
      _bakingUrl = null;
      setState(() {
        if (art != null) {
          _applyBleed(art);
        } else {
          _bakeFailed = true;
          if (_bakeAttempts < 3) {
            final delay = Duration(seconds: 2 * _bakeAttempts);
            _nextBakeRetryAt = DateTime.now().add(delay);
            _bakeRetryTimer = Timer(delay, () {
              if (valid()) _ensureBleed();
            });
          } else {
            _nextBakeRetryAt = null;
          }
        }
      });
    }());
  }

  void _syncTrack(dynamic track) {
    final key = '${track.id}|${track.title}|${track.artist}|${track.coverUrl}';
    if (key == _trackKey) return;
    _trackKey = key;
    final trackId = track.id?.toString();
    _currentVideoTrackId = trackId;
    final isLocalTrack =
        (track.source?.toString() == 'local') ||
        (trackId != null && trackId.startsWith('device_'));
    _videoLyricsOffsetMs = isLocalTrack
        ? 0
        : LyricsSyncService.instance.getOffsetMs(trackId);
    if (!isLocalTrack && trackId != null && trackId.isNotEmpty) {
      unawaited(LyricsSyncService.instance.fetchOffsetForTrack(trackId));
    }
    final url = (track.coverUrl as String?) ?? '';
    final nextArtwork = _artworkUrl(url, trackId);
    // Metadata-only changes do not invalidate a valid artwork request.
    if (_bleedUrl != nextArtwork) {
      _artworkGeneration++;
      _bleedUrl = nextArtwork;
      _shownCover = nextArtwork;
      _bakeFailed = false;
      _bakeAttempts = 0;
      _nextBakeRetryAt = null;
      _bakeRetryTimer?.cancel();
      _bakeRetryTimer = null;
      _bakingUrl = null;
      final service = BleedArtworkService.instance;
      _bleedArt = service.peek(_bleedUrl);
      final early = service.peekMesh(_bleedUrl);
      _palette =
          _bleedArt?.colors ??
          early?.colors ??
          const [Color(0xFF34343A), Color(0xFF202024)];
    }

    final nextIsVideo = track is Track ? track.isVideo : _isVideo;
    if (nextIsVideo != _lastIsVideo) {
      _dir = 0; // Smooth cross-dissolve when morphing Song <-> Video
      _lastIsVideo = nextIsVideo;
      if (nextIsVideo &&
          (_panel == _Panel.lyrics || _bodyPanel == _Panel.lyrics)) {
        _panel = _Panel.art;
        _bodyPanel = _Panel.art;
        _bodyShowing = false;
        _dock.value = 0.0;
        _bodyIn.value = 0.0;
        _setChromeHidden(false);
      }
    }

    _ensureBleed();

    // Follow the user's active player mode (e.g. lyrics mode) for the next song too
    // (only for non-video songs; video songs only display lyrics in landscape mode).
    if (!nextIsVideo &&
        _open &&
        _preferredMode == _Panel.lyrics &&
        _panel != _Panel.lyrics) {
      _panel = _Panel.lyrics;
      _bodyPanel = _Panel.lyrics;
      _bodyShowing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _dock.value = _landscape ? 0.0 : 1.0; // landscape never docks
        _bodyIn.value = 1.0;
      });
    }

    if (_panel == _Panel.lyrics) _scheduleIdle();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _trackKey != key) return;

      if (context.read<PlayerState>().isSwitchingMediaModeNotifier.value)
        return;
      final queue = context.read<QueueState>();
      queue.syncCurrent(track);

      // Prewarm using the same exact identity as the visible cover and mesh.
      if (queue.hasNext) {
        final nextTrack = queue.upNext.first.track;
        final nextArtwork = _artworkUrl(nextTrack.coverUrl, nextTrack.id);
        if (nextArtwork.isNotEmpty) {
          unawaited(BleedArtworkService.instance.prewarm(nextArtwork));
        }
      }
      final currentProvider = BleedArtworkService.providerForUrl(_bleedUrl);
      if (currentProvider != null && _trackKey == key) {
        unawaited(precacheImage(currentProvider, context));
      }
    });
  }

  void _syncPlaying(bool playing) {
    if (_wasPlaying == playing) return;
    final first = _wasPlaying == null;
    _wasPlaying = playing;
    final target = playing ? 1.0 : _kPaused;
    if (first) {
      _pause.value = target;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pause.springTo(target, spring: kPauseSpring);
      });
    }
  }

  /* ───────────────────────── navigation helpers ───────────────────────── */

  void _openArtist(String artistName) {
    final t = context.read<PlayerState>().currentTrack;
    if (t != null && (t.source == 'local' || t.id.startsWith('device_'))) {
      return;
    }
    if (widget.onGoToArtist != null) {
      // AppShell owns the close: mount the artist first and start one artwork flight.
      widget.onGoToArtist!(t ?? artistName);
    } else {
      closeSheet();
      final browseId =
          (t != null && t.artists.isNotEmpty && t.artists.first.id.isNotEmpty)
          ? t.artists.first.id
          : null;
      final page = ArtistScreen(artistName: artistName, browseId: browseId);
      if (!ShellNavigationScope.openPage(context, page)) {
        Navigator.push(context, ZenPageRoute(builder: (_) => page));
      }
    }
  }

  void _openAlbum(dynamic track) {
    final tid = track?.id?.toString() ?? '';
    final tsrc = track is Track ? track.source : null;
    if (tsrc == 'local' || tid.startsWith('device_')) return;
    _close();
    if (widget.onGoToAlbum != null) {
      widget.onGoToAlbum!(track);
    } else if (track is Track) {
      MediaRouter.openForTrack(context, track, useShellTab: true);
    } else if (track != null) {
      final isVid = AlbumResolver.isVideoContext(
        isVideo: false,
        title: track?.title?.toString(),
        album: track?.album?.toString(),
        coverUrl: track?.coverUrl?.toString(),
      );
      MediaRouter.openRelease(
        context,
        albumTitle: isVid
            ? (track?.title?.toString() ?? 'Music Video')
            : ((track?.album as String?)?.isNotEmpty == true
                  ? track!.album!.toString()
                  : (track?.title?.toString() ?? 'Single')),
        artistName: track?.artist?.toString() ?? 'Artist',
        coverUrl: track?.coverUrl?.toString(),
        isVideo: isVid,
        isSingle: isVid,
        useShellTab: true,
      );
    }
  }

  void _showMediaNavigationSheet(dynamic track) {
    final effectiveTrack = track is Track
        ? track
        : (context.read<PlayerState>().currentTrack ??
              Track(
                id: track?.id?.toString() ?? '',
                title: track?.title?.toString() ?? '',
                artist: track?.artist?.toString() ?? '',
                album: track?.album?.toString() ?? '',
                coverUrl: track?.coverUrl?.toString() ?? '',
              ));
    final isVid = AlbumResolver.isVideoTrack(effectiveTrack);

    MediaNavigationSheet.show(
      context: context,
      track: effectiveTrack,
      artists: effectiveTrack.artists.isNotEmpty ? effectiveTrack.artists : effectiveTrack.resolvedArtists,
      showAlbum: !isVid,
      isVideo: isVid,
      landscape: _landscape,
    );
  }

  dynamic _artistsOf(dynamic track) => track is Track
      ? track.resolvedArtists
      : (track?.artist?.toString() ?? '');

  /* ───────────────────────── transport (queue aware) ───────────────────────── */

  void _next() {
    _dir = 1;
    _nextPulse.value++;
    context.read<PlayerState>().next(source: 'manual');
  }

  void _prev() {
    _dir = -1;
    _prevPulse.value++;
    context.read<PlayerState>().previous();
  }

  void _jumpTo(QueueEntry e) {
    _dir = 1;
    context.read<PlayerState>().jumpTo(e);
  }

  void _playHistory(QueueEntry e) {
    _dir = -1;
    context.read<PlayerState>().playFromHistory(e);
  }

  /// Landscape video: seek ±[seconds] (clamped to the track).
  void _skip(int seconds, {bool gesture = false}) {
    final p = context.read<PlayerState>();
    final Duration cur = p.positionNotifier.value;
    final Duration total = (p.duration as Duration?) ?? Duration.zero;
    var t = cur + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (total > Duration.zero && t > total) t = total;
    (seconds < 0 ? _skipBackPulse : _skipFwdPulse).value++;
    HapticFeedback.selectionClick();
    p.seek(t);
    if (gesture) {
      _flashSkip(seconds);
    } else {
      _pokeVideoUi();
    }
  }

  /// "10 seconds" burst on the tapped half; chained taps accumulate.
  void _flashSkip(int seconds) {
    final side = seconds < 0 ? -1 : 1;
    final now = DateTime.now();
    final prev = _skipFlash.value;
    final chain =
        prev != null &&
        prev.side == side &&
        now.difference(_flashAt) < const Duration(milliseconds: 900);
    _flashAt = now;
    _skipFlash.value = _SkipFlash(
      side,
      chain ? prev.secs + seconds.abs() : seconds.abs(),
      (prev?.tick ?? 0) + 1,
    );
  }

  /// Tap = show / hide controls. Double-tap (or keep tapping) on the left /
  /// right third = ∓10s. The hide is delayed ~290ms so a double-tap never
  /// flickers the controls.
  void _onVideoTapUp(Offset pos, Size size) {
    final now = DateTime.now();
    final third = size.width / 3;
    final side = pos.dx < third ? -1 : (pos.dx > size.width - third ? 1 : 0);
    final dbl = now.difference(_vidLastTap) < const Duration(milliseconds: 280);
    final chain = now.isBefore(_vidChainUntil);
    _vidLastTap = now;
    if (side != 0 && (dbl || chain)) {
      _vidTapTimer?.cancel();
      _vidChainUntil = now.add(const Duration(milliseconds: 650));
      _skip(side * 10, gesture: true);
      return;
    }
    if (_videoUiShown) {
      _vidTapTimer?.cancel();
      _vidTapTimer = Timer(const Duration(milliseconds: 290), () {
        if (mounted) _setVideoUi(false);
      });
    } else {
      _pokeVideoUi();
    }
  }

  void _toggleFill() {
    _videoFill = !_videoFill;
    HapticFeedback.selectionClick();
    _fillC.springTo(
      _videoFill ? 1.0 : 0.0,
      spring: _kFillSpring,
      velocity: _fillC.velocity,
    );
    if (_videoUiShown) _pokeVideoUi();
  }

  /* ───────────── landscape video controls (spring show / hide) ───────────── */

  void _setVideoUi(bool show) {
    _videoUiShown = show;
    _videoUiTimer?.cancel();
    _videoUiC.springTo(
      show ? 1.0 : 0.0,
      spring: _kVideoUiSpring,
      velocity: _videoUiC.velocity,
    );
  }

  /// Shows the controls and (re)starts the 3s auto-hide. [toggle] = a tap on
  /// the video: hides them when they are already visible.
  void _pokeVideoUi({bool toggle = false}) {
    if (toggle && _videoUiShown) {
      _setVideoUi(false);
      return;
    }
    if (!_videoUiShown) _setVideoUi(true);
    _videoUiTimer?.cancel();
    _videoUiTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final isScrubbing = context.read<PlayerState>().scrubbingNotifier.value;
      if (isScrubbing) {
        _pokeVideoUi();
        return;
      }
      if (_playing) _setVideoUi(false);
    });
  }

  void _onLyricsSyncUpdated() {
    final next = LyricsSyncService.instance.getOffsetMs(_currentVideoTrackId);
    if (mounted && next != _videoLyricsOffsetMs) {
      setState(() => _videoLyricsOffsetMs = next);
    }
  }

  void _stepVideoLyricsOffset(int deltaMs) {
    HapticFeedback.selectionClick();
    setState(() {
      _videoLyricsOffsetMs = (_videoLyricsOffsetMs + deltaMs)
          .clamp(-kLyricsSyncMaxOffsetMs, kLyricsSyncMaxOffsetMs)
          .toInt();
    });
    if (_currentVideoTrackId != null && _currentVideoTrackId!.isNotEmpty) {
      unawaited(
        LyricsSyncService.instance.setOffsetMs(
          _currentVideoTrackId,
          _videoLyricsOffsetMs,
        ),
      );
    }
    _pokeVideoUi();
  }

  void _resetVideoLyricsOffset() {
    if (_videoLyricsOffsetMs != 0) {
      HapticFeedback.lightImpact();
      setState(() => _videoLyricsOffsetMs = 0);
      if (_currentVideoTrackId != null && _currentVideoTrackId!.isNotEmpty) {
        unawaited(
          LyricsSyncService.instance.setOffsetMs(_currentVideoTrackId, 0),
        );
      }
    } else {
      HapticFeedback.selectionClick();
    }
    _pokeVideoUi();
  }

  void _expandVideoToLandscape() {
    HapticFeedback.lightImpact();
    _syncSystemUiForOrientation(true);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  void _exitLandscapeToPortrait() {
    HapticFeedback.lightImpact();
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _open && !_landscape) {
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    });
  }

  /* ───────────────────────── sheet motion ───────────────────────── */

  void _openSheet({double velocity = 0}) {
    HapticFeedback.lightImpact();
    try {
      context.read<PlayerState>().syncPositionNow();
    } catch (_) {}
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _closeToken++; // cancels any pending close finalizer
    _closeSafetyTimer?.cancel();
    _closing = false;
    if (_bleedArt == null && _bakingUrl == null && _bleedUrl.isNotEmpty) {
      _bakeFailed = false;
      _bakeAttempts = 0;
      _nextBakeRetryAt = null;
      _ensureBleed();
    }
    PlayerShell.isPlayerOpenNotifier.value = true;
    final restoreLyrics = _preferredMode == _Panel.lyrics;
    if (!_open) {
      setState(() {
        _open = true;
        if (restoreLyrics) {
          _panel = _Panel.lyrics;
          _bodyPanel = _Panel.art;
          _dock.value = _landscape ? 0.0 : 1.0; // landscape never docks
        }
      });
    }
    if (_isVideo && _landscape) {
      _videoUiShown = false; // force a fresh reveal
      _videoUiC.value = 0;
      _pokeVideoUi();
    }
    if (_reduceMotion) {
      _sheet.value = 1;
      if (mounted && _panel == _Panel.lyrics) {
        if (_bodyPanel != _Panel.lyrics) {
          setState(() {
            _instantSwap = true;
            _bodyPanel = _Panel.lyrics;
          });
        }
        _showBody();
      }
      return;
    }

    // interruptible: tapping mid-flight carries the current velocity
    final v = velocity != 0 ? velocity : _sheet.velocity;
    _sheet
        .springTo(
          1,
          spring: v.abs() > 0.08 ? _kOpenSpring : _kOpenTapSpring,
          velocity: v,
        )
        .then((_) {
          if (!mounted || _panel != _Panel.lyrics) return;
          if (_bodyPanel != _Panel.lyrics) {
            setState(() {
              _instantSwap = true;
              _bodyPanel = _Panel.lyrics;
            });
          }
          // sheet has landed: now the lyrics fade in (idle timer starts after)
          _showBody();
        });
  }

  void _close({double velocity = 0, bool artistHandoff = false}) {
    if (!_open && _sheet.value <= 0.001) {
      PlayerShell.isPlayerOpenNotifier.value = false;
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      return;
    }
    _closing = true;
    _mountTimer?.cancel();
    _idleTimer?.cancel();
    _scrollGraceTimer?.cancel();
    _closeSafetyTimer?.cancel();
    _videoUiTimer?.cancel();
    _panelToken++; // cancels a pending panel warm-up
    _activePointers = 0;
    _userScrolling = false;
    _scrollAcc = 0;

    _chromeHidden = false;
    _lyricsImmersive.value = false;
    if (_chrome.value != 0) _chrome.springTo(0, spring: kSnappySpring);
    // For artist navigation, keep the current artwork anchor while the sheet
    // closes. A lyrics-header cover should fly straight to the mini artwork,
    // not grow back into the expanded artwork first.
    if (artistHandoff) {
      _dock.stop();
    } else if (_dock.value != 0) {
      _dock.springTo(0, spring: _kCloseSpring);
    }
    _syncGlide();

    final token = ++_closeToken;
    if (_reduceMotion) {
      _sheet.value = 0;
      _finishClose(token);
      return;
    }
    final rawV = velocity != 0 ? velocity : _sheet.velocity;
    // Always carry some downward momentum (so a light flick never creeps),
    // but clamp it so the critically damped spring can't overshoot past 0.
    final v = math.min(rawV, -0.9).clamp(-14.0, -0.9).toDouble();

    late void Function() settleListener;
    settleListener = () {
      if (!_closing || token != _closeToken) {
        _sheet.removeListener(settleListener);
        return;
      }
      // Instant cutoff near bottom: prevents creeping/stalling at the asymptote
      if (_sheet.value <= (artistHandoff ? .004 : .02)) {
        _sheet.removeListener(settleListener);
        _sheet.stop();
        _sheet.value = 0;
        _finishClose(token);
      }
    };
    _sheet.addListener(settleListener);

    _sheet
        .springTo(
          0,
          spring: artistHandoff
              ? const SpringDescription(mass: 1, stiffness: 180, damping: 27)
              : const SpringDescription(mass: 0.9, stiffness: 340, damping: 32),
          velocity: v,
        )
        .then((_) {
          _sheet.removeListener(settleListener);
          _finishClose(token);
        });

    // Safety net: force close after 650ms max so it can NEVER get stuck
    Timer(const Duration(milliseconds: 650), () {
      if (!mounted || token != _closeToken) return;
      if (_open || _sheet.value.abs() > 0.0005) {
        _sheet.removeListener(settleListener);
        _sheet.stop();
        _sheet.value = 0;
        _finishClose(token);
      }
    });
  }

  void _finishClose(int token) {
    if (!mounted || token != _closeToken || !_closing) return;
    _closeSafetyTimer?.cancel();
    _closing = false;
    _bodyToken++;
    _bodyShowing = false;
    _bodyIn.value = 0;
    _dock.value = 0;
    _chrome.value = 0;
    _chromeHidden = false;
    _lyricsImmersive.value = false;
    _artX.value = 0;
    setState(() {
      _open = false;
      _panel = _Panel.art;
      _bodyPanel = _Panel.art;
      _instantSwap = true;
    });
    _syncGlide();
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    // Give the dock / tab bar back one frame AFTER the cover has landed, so
    // its glass animation never competes with the close glide.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _closeToken) return;
      PlayerShell.isPlayerOpenNotifier.value = false;
    });
  }

  void _dragStart() {
    _sheet.stop();
    _closeToken++; // a drag takes over from any running close
    _closeSafetyTimer?.cancel();
    _closing = false;
    _dragging = true;
    _startedClosed = !_open;
    if (_startedClosed) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _syncGlide();
    // dock hides the instant a drag-open begins
    if (_startedClosed) PlayerShell.isPlayerOpenNotifier.value = true;
  }

  void _dragUpdate(double dy) {
    _sheet.value = (_sheet.value - dy / _travel).clamp(0.0, 1.0);
    if (_sheet.value > 0.08 && !PlayerShell.isPlayerOpenNotifier.value) {
      PlayerShell.isPlayerOpenNotifier.value = true;
    }
  }

  void _dragEnd(double vy) {
    _dragging = false;
    final vt = -vy / _travel; // t / second, + = opening
    final t = _sheet.value;
    final bool target;
    if (_startedClosed) {
      target = vy < -40 || vt > 0.06 || t > 0.15 || _miniAcc.dy < -18;
    } else {
      // close only on a real downward pull (>28% travelled) or a fast downward flick
      target = vy < -120 || vt > 0.12 || (t > 0.72 && vy < 900);
    }
    target ? _openSheet(velocity: vt) : _close(velocity: vt);
  }

  /* ───────────────────────── panels (art / lyrics / queue) ───────────────────────── */

  void _setPanel(_Panel p) {
    if (_isVideo && p == _Panel.lyrics)
      return; // Completely blocked for video songs
    if (p == _Panel.lyrics || p == _Panel.art) {
      _preferredMode = p;
    }
    if (_panel == p) return;
    HapticFeedback.selectionClick();
    _mountTimer?.cancel();
    final token = ++_panelToken;
    final wasDocked = _docked;
    _scrollGraceTimer?.cancel();
    _scrollGraceActive = p != _Panel.art;

    // Mount the new body NOW. It is invisible AND not painted (_bodyIn == 0),
    // so the expensive build / layout happens BEFORE any motion starts.
    setState(() {
      _panel = p;
      _instantSwap = p == _Panel.art || !wasDocked;
      if (p != _Panel.art) _bodyPanel = p;
    });

    _scrollAcc = 0;
    _userScrolling = false;
    _activePointers = 0;
    _idleTimer?.cancel();
    _showChrome(); // every panel switch starts with the controls visible

    // ── LANDSCAPE: the cover stays on the left, only the right pane swaps.
    // One spring on `_bodyIn` drives the whole cross-fade (controls scale /
    // fade out, body lifts / fades in). Interruptible, velocity-carrying.
    if (_landscape) {
      if (p == _Panel.lyrics) {
        try {
          context.read<PlayerState>().requestLyricsNow();
        } catch (_) {}
      }
      if (p == _Panel.art) {
        _bodyShowing = false;
        _bodyToken++;
        _bodyIn.springTo(
          0.0,
          spring: _kPanelSpring,
          velocity: _bodyIn.velocity,
        );
        // unmount the old body only after it has fully faded out
        _mountTimer = Timer(const Duration(milliseconds: 600), () {
          if (mounted && _panel == _Panel.art && _bodyPanel != _Panel.art) {
            setState(() => _bodyPanel = _Panel.art);
          }
        });
      } else if (_bodyShowing) {
        // lyrics <-> queue: short cross-fade handled by the AnimatedSwitcher
        _startScrollGrace();
        if (p == _Panel.lyrics) _scheduleIdle();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || token != _panelToken || _panel == _Panel.art) return;
          _showBody();
        });
      }
      return;
    }

    if (p == _Panel.art) {
      // Fade the heavy lyrics/queue body out FIRST so it is completely skipped
      // from painting before the cover springs back to center (prevents
      // frame-drops on dense lyrics from swallowing the dock spring).
      _bodyShowing = false;
      _bodyToken++;
      final wasVisible = _bodyIn.value > 0.05;
      final fadeFut = _bodyIn.animateTo(
        0.0,
        duration: _kBodyFadeOut,
        curve: Curves.easeIn,
      );
      // unmount the old body only after it has fully faded out
      _mountTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted && _panel == _Panel.art && _bodyPanel != _Panel.art) {
          setState(() => _bodyPanel = _Panel.art);
        }
      });
      if (!wasVisible) {
        _dock.springTo(0, spring: _kDockSpring, velocity: _dock.velocity);
      } else {
        fadeFut.whenComplete(() {
          if (!mounted || token != _panelToken || _panel != _Panel.art) return;
          _dock.springTo(0, spring: _kDockSpring, velocity: _dock.velocity);
        });
      }
      return;
    }

    if (wasDocked) {
      // lyrics <-> queue: the cover is already docked, just cross-fade.
      if (!_bodyShowing) {
        _showBody();
      } else {
        _startScrollGrace();
      }
      _dock.springTo(1, spring: _kDockSpring, velocity: _dock.velocity);
      if (p == _Panel.lyrics) _scheduleIdle();
      return;
    }

    // art -> lyrics / queue: let the heavy body build + layout first, then
    // glide. The body itself fades in only after the cover has docked.
    _warmThenGlide(token);
  }

  Future<void> _warmThenGlide(int token) async {
    for (var i = 0; i < 2; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || token != _panelToken) return;
    }
    _dock.springTo(1, spring: _kDockSpring, velocity: _dock.velocity);
  }

  void _togglePanel(_Panel p) {
    if (_isVideo && p == _Panel.lyrics)
      return; // Completely blocked for video songs
    _setPanel(_panel == p ? _Panel.art : p);
  }

  /* ───────────── controls show / hide: ONE intent model ─────────────
   *
   * 1. A finger touching / moving NEVER shows the controls. Only a real tap
   *    (no movement) while they are hidden reveals them.
   * 2. Scroll direction decides (lyrics AND queue), but ONLY for scrolls
   *    that were started by a finger. Auto-scroll is ignored entirely.
   * 3. The 3s idle timer is lyrics-only. It starts only once the lyrics are
   *    fully visible, and only runs while no finger is down and no user
   *    scroll / fling is in progress.
   */

  bool get _chromeCapable => _panel == _Panel.lyrics || _panel == _Panel.queue;

  void _showChrome() {
    if (!_chromeHidden && _chrome.value <= 0.01) return;
    _chromeHidden = false;
    _lyricsImmersive.value = false;
    _chrome.springTo(0, spring: kSnappySpring, velocity: _chrome.velocity);
  }

  void _setChromeHidden(bool hide) {
    if (!_chromeCapable) return;
    if (!hide) {
      _showChrome();
      return;
    }
    if (_chromeHidden) return;
    _chromeHidden = true;
    _idleTimer?.cancel();
    _lyricsImmersive.value = _panel == _Panel.lyrics;
    _chrome.springTo(1, spring: kSoftSpring, velocity: _chrome.velocity);
  }

  /// (Re)starts the 3s idle countdown. Lyrics only, only while shown, and
  /// only once the lyrics body is actually visible.
  void _scheduleIdle() {
    _idleTimer?.cancel();
    if (_panel != _Panel.lyrics || _chromeHidden || !_bodyShowing) return;
    _idleTimer = Timer(_kIdleHide, _hideChrome);
  }

  void _hideChrome() {
    if (!mounted || _panel != _Panel.lyrics || _chromeHidden || !_playing) return;
    if (_dragging ||
        _activePointers > 0 ||
        _userScrolling ||
        _dock.isAnimating ||
        _bodyIn.isAnimating ||
        _sheet.isAnimating) {
      _idleTimer = Timer(const Duration(seconds: 1), _hideChrome);
      return;
    }
    _setChromeHidden(true);
  }

  void _onPointerDown(PointerDownEvent e) {
    _activePointers++;
    if (_activePointers == 1) {
      _downPos = e.position;
      _pointerMoved = false;
    } else {
      _pointerMoved = true; // multi-touch is never a tap
    }
    _idleTimer?.cancel(); // touching = intent to interact, never hide now
  }

  void _onPointerMove(PointerMoveEvent e) {
    final p = _downPos;
    if (!_pointerMoved && p != null && (e.position - p).distance > _kTapSlop) {
      _pointerMoved = true;
    }
  }

  void _onPointerEnd(PointerEvent e, {required bool up}) {
    final wasTap =
        up && !_pointerMoved && _activePointers == 1 && !_userScrolling;
    _activePointers = math.max(0, _activePointers - 1);
    if (wasTap && _chromeHidden) _showChrome(); // tap reveals
    if (_activePointers == 0) {
      _downPos = null;
      _scheduleIdle(); // finger gone: start counting (no-op if hidden / queue)
    }
  }

  /// Shared by lyrics and queue. Only FINGER scrolls count: the lyrics'
  /// automatic follow-scroll (and the initial jump to the current line) has
  /// no dragDetails and can therefore never hide the controls.
  bool _onPanelScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || _reordering || _dragging) {
      return false;
    }
    // while the body is not fully there (glide / fade) or right after it
    // appeared, the list positions itself: ignore all of it
    if (!_bodyShowing ||
        _bodyIn.isAnimating ||
        _dock.isAnimating ||
        _scrollGraceActive) {
      return false;
    }

    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) {
        _userScrolling = true;
        _scrollAcc = 0;
        _idleTimer?.cancel();
      }
    } else if (n is ScrollUpdateNotification) {
      // Only real user finger dragging should hide/show bottom controls;
      // ignore programmatic auto-scrolls (e.g. lyrics jump on load).
      if (n.dragDetails == null) return false;
      if (!_userScrolling) return false; // programmatic scroll
      final dy = n.scrollDelta ?? 0;
      if (dy != 0) {
        if (_scrollAcc.sign != dy.sign) _scrollAcc = 0;
        _scrollAcc += dy;
        // content moving up (user scrolls down): hide bottom controls
        if (_scrollAcc > 12 && n.metrics.pixels > 5) {
          _setChromeHidden(true);
        } else if (_scrollAcc < -10) {
          // content moving down: reveal bottom controls
          _setChromeHidden(false);
        }
      }
    } else if (n is ScrollEndNotification) {
      if (_userScrolling) {
        _userScrolling = false;
        _scrollAcc = 0;
        _scheduleIdle();
      }
    } else if (n is OverscrollNotification &&
        n.overscroll < 0 &&
        _userScrolling) {
      _setChromeHidden(false);
    }
    return false;
  }

  /// Where the big artwork rests in normal mode (classic Apple Music centered card).
  Rect _bigOrFallback(Size size, EdgeInsets safe) {
    return _PortraitAudioGeo(size, safe).artwork;
  }

  /* ───────────────────────── mini gestures ───────────────────────── */

  void _miniStart(DragStartDetails _) {
    _miniAxis = _Axis.none;
    _miniAcc = Offset.zero;
    _miniX.stop();
  }

  void _miniUpdate(DragUpdateDetails d) {
    _miniAcc += d.delta;
    if (_miniAxis == _Axis.none) {
      if (_miniAcc.distance < 4) return;
      _miniAxis = _miniAcc.dx.abs() > _miniAcc.dy.abs() ? _Axis.x : _Axis.y;
      if (_miniAxis == _Axis.y) {
        _dragStart();
        if (!_open) setState(() => _open = true);
        _dragUpdate(_miniAcc.dy);
        return;
      }
    }
    if (_miniAxis == _Axis.x) {
      _miniX.value += d.delta.dx * 0.8;
    } else if (_miniAxis == _Axis.y) {
      if (!_dragging) {
        _dragStart();
        if (!_open) setState(() => _open = true);
      }
      _dragUpdate(d.delta.dy);
    }
  }

  void _miniEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (_miniAxis == _Axis.x) {
      if (_miniAcc.dx < -56 || v.dx < -500) {
        _next();
      } else if (_miniAcc.dx > 56 || v.dx > 500) {
        _prev();
      }
      _miniX.springTo(0, spring: kSoftSpring, velocity: v.dx * 0.8);
    } else if (_dragging || _miniAxis == _Axis.y) {
      _dragEnd(v.dy);
    }
    _miniAxis = _Axis.none;
  }

  /* ───────────────────────── artwork gestures (open sheet) ───────────────────────── */

  void _artStart(DragStartDetails _) {
    _artAxis = _Axis.none;
    _artAcc = Offset.zero;
    _artDragging = false;
    _artX.stop();
  }

  void _artUpdate(DragUpdateDetails d) {
    _artAcc += d.delta;
    if (_artAxis == _Axis.none) {
      if (_artAcc.distance < 6) return;
      _artAxis = _artAcc.dx.abs() > _artAcc.dy.abs() ? _Axis.x : _Axis.y;
      if (_artAxis == _Axis.y && _artAcc.dy > 0) {
        _dragStart();
        _artDragging = true;
        _dragUpdate(_artAcc.dy);
      }
      return;
    }
    if (_artAxis == _Axis.x) {
      _artX.value += d.delta.dx * 0.7;
    } else if (_artDragging) {
      _dragUpdate(d.delta.dy);
    }
  }

  void _artEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (_artAxis == _Axis.x) {
      if (_artAcc.dx < -60 || v.dx < -400) {
        _next();
      } else if (_artAcc.dx > 60 || v.dx > 400) {
        _prev();
      }
      _artX.springTo(0, spring: kSoftSpring, velocity: v.dx * 0.7);
    } else if (_artAxis == _Axis.y) {
      if (_artDragging) {
        _artDragging = false;
        _dragEnd(v.dy);
      } else if (_artAcc.dy < -35 || v.dy < -250) {
        _setPanel(_Panel.lyrics);
      }
    }
    _artAxis = _Axis.none;
  }

  /* ───────────────────────── actions ───────────────────────── */

  void _showTrackMenu(dynamic track) {
    if (track == null && _trackKey == null) return;
    final Track t = _toTrack(track);
    final isLocal = t.source == 'local' || t.id.startsWith('device_');
    ZenDropdown.showTrackMenu(
      context: context,
      track: t,
      landscape: _landscape,
      onGoToArtist: (isLocal || t.resolvedArtists.length > 1)
          ? null
          : () => _openArtist(t.artist),
      onGoToAlbum: isLocal ? null : () => _openAlbum(t),
    );
  }

  Track _toTrack(dynamic track) {
    if (track is Track) return track;
    final id = track?.id?.toString() ?? _trackKey ?? '';
    final fromStore = LibraryStore.instance.getTrackById(id);
    if (fromStore != null) return fromStore;
    return Track(
      id: id,
      title: track?.title?.toString() ?? '',
      artist: track?.artist?.toString() ?? '',
      album: track?.album?.toString() ?? '',
      coverUrl: _shownCover ?? (track?.coverUrl as String?) ?? '',
      durationSeconds: (track?.durationSeconds as num?)?.toInt() ?? 0,
    );
  }

  void _toggleLike(dynamic track) {
    final t = _toTrack(track);
    if (t.id.isEmpty) return;
    HapticFeedback.lightImpact();
    LibraryStore.instance.toggleLike(t);
  }

  /* ───────────────────────── build ───────────────────────── */

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerState, dynamic>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();
    final wasPlaying = _playing;
    _playing = context.select<PlayerState, bool>((p) => p.isPlaying);
    if (wasPlaying && !_playing && _panel == _Panel.lyrics) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_playing && _panel == _Panel.lyrics) {
          _showChrome();
        }
      });
    } else if (!wasPlaying && _playing && _panel == _Panel.lyrics && !_chromeHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _playing && _panel == _Panel.lyrics && !_chromeHidden) {
          _scheduleIdle();
        }
      });
    }
    _isVideo = context.select<PlayerState, bool>((p) => p.isCurrentVideo);
    _duration = context.select<PlayerState, dynamic>((p) => p.duration);
    bool isFullBleed = false;
    try {
      isFullBleed = context.select<SettingsState, bool>(
        (s) => s.fullBleedArtworkPlayer,
      );
    } catch (_) {
      isFullBleed = SettingsState.instance.fullBleedArtworkPlayer;
    }
    final player = context.read<PlayerState>();

    final mq = MediaQuery.of(context);
    final size = mq.size;
    final safe = mq.padding;

    // Orientation: set BEFORE _syncTrack / the builders read it. On rotation
    // with a panel open, re-sync dock / body state (portrait docks the cover,
    // landscape never does).
    final land = size.width > size.height;
    if (land != _landscape) {
      _landscape = land;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncSystemUiForOrientation(land && (_open || _sheet.value > 0.05));
        final inPanel = _panel != _Panel.art;
        final dockTarget = (!land && inPanel) ? 1.0 : 0.0;
        // spring the dock instead of jumping: pause-scale, radius and halo
        // all follow it, so nothing pops during the rotation
        if (_open && !_reduceMotion && _dock.value != dockTarget) {
          _dock.springTo(dockTarget, spring: _kRotDockSpring, velocity: 0);
        } else {
          _dock.value = dockTarget;
        }
        if (_open && !_reduceMotion && land && inPanel) {
          _bodyIn.value = 0;
          _bodyIn.springTo(1.0, spring: _kRotDockSpring, velocity: 0);
        } else {
          _bodyIn.value = inPanel ? 1.0 : 0.0;
        }
        _bodyShowing = inPanel && _open;
        if (inPanel) setState(() => _bodyPanel = _panel);
      });
    }

    _syncTrack(track);
    _ensureBleed();
    _syncPlaying(_playing);

    if (_panel == _Panel.lyrics &&
        !player.isLoadingLyrics &&
        !player.hasLyrics) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_panel == _Panel.lyrics &&
            !player.isLoadingLyrics &&
            !player.hasLyrics) {
          _setPanel(_Panel.art);
        }
      });
    }

    // pre-mount the sheet once, so opening never builds it mid-animation
    _warmTimer ??= Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _warm = true);
    });

    _travel = size.height * _kSheetStartY; // sheet follows the finger 1:1

    final isExpanded = _open || _sheet.value > 0.05 || _docked;

    return PopScope(
      canPop: !isExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_landscape && _isVideo) {
          _exitLandscapeToPortrait();
          return;
        }
        if (_docked) {
          _setPanel(_Panel.art);
        } else if (_open || _sheet.value > 0.05) {
          _close();
        }
      },
      child: SizedBox.expand(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _buildScrim(),
            _buildMini(player, track, safe),
            _buildSheet(player, track, size, safe, isFullBleed),
            _buildArtOverlay(player, track, size, safe, isFullBleed),
            _buildNotifOverlay(size, safe),
          ],
        ),
      ),
    );
  }

  Widget _buildNotifOverlay(Size size, EdgeInsets safe) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sheet,
      builder: (_, child) =>
          (_open || _sheet.value > 0.15) ? child! : const SizedBox.shrink(),
      child: IslandNotificationOverlay(
        topOffset: size.width > size.height
            ? math.max(12.0, safe.top + 8.0)
            : math.max(54.0, safe.top + 4.0) + 46.0 + 8.0,
      ),
    ),
  );

  Widget _buildScrim() => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: _sheet,
        builder: (_, _) {
          final t = _sheet.value.clamp(0.0, 1.0);
          if (t <= 0.001) return const SizedBox.shrink();
          return ColoredBox(
            // ease-in: no early dark ramp
            color: Colors.black.withValues(
              alpha: _kScrimMax * Curves.easeIn.transform(t),
            ),
          );
        },
      ),
    ),
  );

  /* ───────────────────────── MINI PLAYER (Apple Music glass pill) ───────────────────────── */

  double _miniOpacity(double t) {
    final x = (t / _kMiniFadeSpan).clamp(0.0, 1.0);
    return 1 - x * x * (3 - 2 * x);
  }

  _MiniGeo _miniGeo(EdgeInsets safe) => _MiniGeo(
    widget.dockProgress.clamp(0.0, 1.0),
    widget.miniBottomOffset + safe.bottom,
  );

  Widget _buildMini(PlayerState player, dynamic track, EdgeInsets safe) {
    final g = _miniGeo(safe);
    final dp = g.dp;
    final glyph = lerpDouble(22.0, 24.0, dp)!;

    final pill = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openSheet(),
      onPanStart: _miniStart,
      onPanUpdate: _miniUpdate,
      onPanEnd: _miniEnd,
      onPanCancel: () => _miniEnd(DragEndDetails()),
      child: AppleGlass(
        borderRadius: BorderRadius.circular(g.h / 2),
        child: ListenableBuilder(
          listenable: LiquidGlassController.instance,
          builder: (context, _) {
            final fg = LiquidGlassController.instance.c.foreground;
            return Padding(
              // Balanced left inset for the capsule curve, perfectly aligned with artRect
              padding: EdgeInsets.only(left: g.insetLeft, right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: AnimatedBuilder(
                      animation: _miniX,
                      builder: (_, _) => Transform.translate(
                        offset: Offset(_miniX.value, 0),
                        child: Row(
                          children: [
                            // The overlay draws the (single) cover while the
                            // sheet is open / opening, so this one hides then.
                            // It keeps its size, so the text never shifts.
                            AnimatedBuilder(
                              animation: _sheet,
                              builder: (_, child) => Opacity(
                                opacity: (_open || _sheet.value > 0.001)
                                    ? 0.0
                                    : 1.0,
                                child: child,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    _kRadiusMini,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.24,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    _kRadiusMini,
                                  ),
                                  child: ValueListenableBuilder<double?>(
                                    valueListenable: player.videoAspectNotifier,
                                    builder: (_, aspect, _) {
                                      final ar = _isVideo
                                          ? _clampAr(aspect ?? (16 / 9))
                                          : 1.0;
                                      final w = g.artW(ar);
                                      return SizedBox(
                                        width: w,
                                        height: g.art,
                                        child: XfadeLayer(
                                          incoming:
                                              (_open || _sheet.value > 0.001)
                                              ? CoverImage(
                                                  (track.coverUrl as String?) ??
                                                      '',
                                                )
                                              : _TrackMediaView(
                                                  player: player,
                                                  coverUrl:
                                                      (track.coverUrl
                                                          as String?) ??
                                                      '',
                                                  isVideo: _isVideo,
                                                  videoFit: BoxFit.cover,
                                                  isMini: true,
                                                ),
                                          outgoing: (s) =>
                                              CoverImage(s.from.coverUrl),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: _kMiniGap),
                            Expanded(
                              child: RightEdgeFade(
                                child: _miniText(track, dp, fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  PressableScale(
                    onTap: player.togglePlay,
                    scale: 0.88,
                    child: SizedBox(
                      width: _kMiniBtn,
                      height: _kMiniBtn,
                      child: _PlayGlyph(
                        playing: _playing,
                        size: glyph,
                        color: fg,
                      ),
                    ),
                  ),
                  // next button: collapses to zero width in compact mode
                  ClipRect(
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: dp,
                      child: Opacity(
                        opacity: dp,
                        child: PressableScale(
                          onTap: _next,
                          scale: 0.88,
                          child: SizedBox(
                            width: _kMiniBtn,
                            height: _kMiniBtn,
                            child: Center(
                              child: SpringPop(
                                pulse: _nextPulse,
                                dx: 8,
                                scale: 0.14,
                                child: Icon(
                                  CupertinoIcons.forward_fill,
                                  color: fg,
                                  size: glyph,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    return Positioned(
      left: g.side,
      right: g.side,
      bottom: g.bottom,
      height: g.h,
      child: AnimatedSlide(
        offset: widget.hideMini ? const Offset(0, 3.5) : Offset.zero,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: widget.hideMini ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 200),
          child: AnimatedBuilder(
            animation: _sheet,
            child: pill,
            builder: (_, child) {
              final t = _sheet.value.clamp(0.0, 1.0);
              final o = _miniOpacity(t);
              return IgnorePointer(
                ignoring: widget.hideMini || (!_dragging && t > 0.3),
                child: Opacity(
                  opacity: widget.hideMini ? 0.0 : o,
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - o)),
                    child: Transform.scale(
                      scale: 1 - 0.04 * (1 - o),
                      child: child,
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

  Widget _miniText(dynamic track, double dp, [Color color = Colors.white]) {
    final titleSize = lerpDouble(13.0, 14.5, dp)!;
    final artistSize = lerpDouble(11.5, 12.5, dp)!;

    final artistString = track is Track
        ? track.artist
        : MediaNormalizer.formatArtists(track?.artist?.toString());

    final titleText = track is Track
        ? track.compactTitle
        : MediaNormalizer.cleanCompactTitle(track?.title?.toString());
    final titleStyle = TextStyle(
      fontFamily: 'SF Pro',
      color: color,
      fontSize: titleSize,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    );
    final artistStyle = TextStyle(
      fontFamily: 'SF Pro',
      color: color.withValues(alpha: 0.65),
      fontSize: artistSize,
      height: 1.2,
      fontWeight: FontWeight.w500,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CrossfadeTypewriterText(
          text: titleText,
          outgoingText: (s) => s.from.compactTitle,
          style: titleStyle,
          idleChild: SwapText(
            titleText,
            dir: _dir,
            style: titleStyle,
          ),
        ),
        CrossfadeTypewriterText(
          text: artistString,
          outgoingText: (s) => s.from.artist,
          style: artistStyle,
          idleChild: SwapText(
            artistString,
            dir: _dir,
            style: artistStyle,
          ),
        ),
      ],
    );
  }

  /* ───────────────────────── ARTWORK OVERLAY (the ONE morphing cover) ───────────────────────── */

  ({double w, double h}) _dockSize(double targetAr) {
    if (!_isVideo) return (w: 56.0, h: 56.0);
    if (targetAr >= 1.0) {
      return (w: 56.0, h: (56.0 / targetAr).clamp(28.0, 56.0));
    }
    return (w: (56.0 * targetAr).clamp(28.0, 56.0), h: 56.0);
  }

  Widget _buildArtOverlay(
    PlayerState player,
    dynamic track,
    Size size,
    EdgeInsets safe,
    bool isFullBleed,
  ) {
    return ValueListenableBuilder<double?>(
      valueListenable: player.videoAspectNotifier,
      builder: (context, aspect, _) {
        final targetAr = _isVideo ? _clampAr(aspect ?? (16 / 9)) : 1.0;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetAr),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (context, ar, _) {
            final url =
                ((_shownCover?.isNotEmpty == true
                    ? _shownCover
                    : (track?.coverUrl as String?))) ??
                '';
            final currentKey = ValueKey<String>(
              'cover-$url-${_isVideo ? 'v' : 'a'}',
            );

            final land = size.width > size.height;
            final landVideo = land && _isVideo;
            final bleed = isFullBleed && !_isVideo;
            final mini = _miniGeo(safe).artRect(size, ar);
            // Landscape: video flies out to FULL SCREEN, normal songs to the
            // square slot on the left. Portrait is unchanged.
            final rawTargetBig = _isVideo
                ? (land
                      ? _videoFullRect(size, ar)
                      : _videoBigRect(size, safe, ar))
                : land
                ? _landscapeArtRect(size, safe)
                : (bleed ? _bleedRect(size, safe) : _bigOrFallback(size, safe));
            return TweenAnimationBuilder<Rect?>(
              tween: RectTween(end: rawTargetBig),
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeOutCubic,
              builder: (context, animRect, _) {
                final targetBig = animRect ?? rawTargetBig;
                final dockSz = _dockSize(targetAr);
                final dockH = dockSz.h;
                final dockW = dockSz.w;
                final headerInset = (!land && !_isVideo && !isFullBleed)
                    ? _PortraitAudioGeo(size, safe).controlInset
                    : 24.0;
                final dockTop = safe.top + 29 + (56.0 - dockH) / 2;
                final docked = Rect.fromLTWH(headerInset, dockTop, dockW, dockH);
                final big = targetBig.size;

                final media = _TrackMediaView(
                  player: player,
                  coverUrl: url,
                  isVideo: _isVideo,
                  videoFit: BoxFit.contain,
                );

                final cover = RepaintBoundary(
                  child: SizedBox(
                    width: big.width,
                    height: big.height,
                    child: XfadeLayer(
                      motion: true,
                      incoming: AnimatedSwitcher(
                        duration:
                            CrossfadeController.instance.session.value != null
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, anim) {
                          final incoming = child.key == currentKey;
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset(
                                  (incoming ? 0.08 : -0.08) * _dir,
                                  0,
                                ),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          );
                        },
                        child: SizedBox.expand(
                          key: currentKey,
                          child: bleed
                              ? BleedArtworkImage(
                                  art: _isVideo ? null : _bleedArt,
                                  plain: media,
                                  dock: _dock,
                                  sheet: _sheet,
                                )
                              : media,
                        ),
                      ),
                      outgoing: (s) {
                        final a = bleed
                            ? BleedArtworkService.instance.peek(
                                _artworkUrl(s.from.coverUrl, s.from.id),
                              )
                            : null;
                        return a != null &&
                                _dock.value < 0.05 &&
                                _sheet.value > 0.92
                            ? RawImage(
                                image: a.image,
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.medium,
                              )
                            : CoverImage(s.from.coverUrl);
                      },
                    ),
                  ),
                );

                final bool fluidMesh = SettingsState.instance.fluidMeshBg;
                final glowColor = fluidMesh
                    ? (_bleedArt?.average ??
                          (_palette.isNotEmpty
                              ? _palette.first
                              : const Color(0xFFB4123A)))
                    : Colors.transparent;
                final glow = RepaintBoundary(
                  child: Center(
                    child: Container(
                      width: big.width * 0.88,
                      height: big.height * 0.88,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(big.width * 0.44),
                        boxShadow: [
                          BoxShadow(
                            color: glowColor.withValues(alpha: 0.5),
                            blurRadius: 60,
                            spreadRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
                final shadow = RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(big.width * 0.032),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 36,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                  ),
                );

                return Positioned.fill(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _sheet,
                      _dock,
                      _pause,
                      _artX,
                      _press,
                      _rot,
                    ]),
                    child: cover,
                    builder: (context, child) {
                      final t = _sheet.value.clamp(0.0, 1.0);
                      final d = _dock.value.clamp(0.0, 1.0).toDouble();

                      final dest = Rect.lerp(targetBig, docked, d)!;
                      final tgt = Rect.lerp(_rotFrom ?? dest, dest, _rotRaw)!;
                      _curRect = tgt;
                      final px = Curves.easeOutQuad.transform(t);
                      final sp = (t + px) / 2;
                      var cx = lerpDouble(mini.center.dx, tgt.center.dx, px)!;
                      var cy = lerpDouble(mini.center.dy, tgt.center.dy, t)!;
                      final rotT = _rotFrom == null ? 0.0 : 1.0 - _rotRaw;
                      final rotAng = _rotA0 * rotT;
                      if (rotT != 0.0) {
                        final nc = size.center(Offset.zero);
                        final vx = cx - nc.dx, vy = cy - nc.dy;
                        final cs = math.cos(rotAng), sn = math.sin(rotAng);
                        cx = nc.dx + vx * cs - vy * sn;
                        cy = nc.dy + vx * sn + vy * cs;
                      }

                      // landscape video lands edge to edge: radius melts to 0
                      final radius = lerpDouble(
                        _kRadiusMini,
                        landVideo
                            ? 0.0
                            : lerpDouble(
                                _kRadiusBig,
                                _isVideo ? 10.0 : _kRadiusDocked,
                                d,
                              )!,
                        t,
                      )!;

                      final pauseValue = bleed ? 1.0 : _pause.value;
                      final pressValue = bleed ? 1.0 : _press.value;
                      final pauseScale = (landVideo || bleed)
                          ? 1.0
                          : ((1 - (1 - pauseValue) * (1 - d) * t) * pressValue);
                      final dx = _artX.value * t * (1 - d);

                      final ww = lerpDouble(mini.width, tgt.width, sp)!;
                      final hh = lerpDouble(mini.height, tgt.height, sp)!;
                      final geomScale = math.max(
                        ww / big.width,
                        hh / big.height,
                      );
                      final s = geomScale * pauseScale;
                      final m =
                          Matrix4.translationValues(cx + dx, cy, 0) *
                          Matrix4.rotationZ(rotAng) *
                          Matrix4.diagonal3Values(s, s, 1) *
                          Matrix4.translationValues(
                            -big.width / 2,
                            -big.height / 2,
                            0,
                          );

                      final pauseHalo = bleed
                          ? 1.0
                          : _smooth((pauseValue - _kPaused) / (1 - _kPaused));
                      final haloO = landVideo
                          ? 0.0
                          : (_smooth((t - 0.9) / 0.1) *
                                    (1 - _smooth(d / 0.12)) *
                                    pauseHalo *
                                    _smooth((_rotV - 0.55) / 0.45))
                                .clamp(0.0, 1.0)
                                .toDouble();

                      final skipClip = bleed && d < 0.05 && t > 0.9;
                      // Landscape video: the cover flies to the full-screen rect
                      // (opening OR rotating) and dissolves into the sheet's own
                      // video at the very end.
                      final coverFade = landVideo
                          ? math.max(
                              1.0 - _smooth((t - 0.75) / 0.23),
                              1.0 - _smooth((_rotV - 0.8) / 0.18),
                            )
                          : 1.0;
                      final hidden =
                          (!_open && t <= 0.001) ||
                          (landVideo && coverFade <= 0.002);

                      return Offstage(
                        offstage: hidden,
                        child: Opacity(
                          opacity: coverFade,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                key: const ValueKey('halo'),
                                left: targetBig.left,
                                top: targetBig.top,
                                width: big.width,
                                height: big.height,
                                child: Transform.translate(
                                  offset: Offset(
                                    cx + dx - targetBig.center.dx,
                                    cy - targetBig.center.dy,
                                  ),
                                  child: IgnorePointer(
                                    child: Opacity(
                                      opacity: haloO,
                                      child: bleed ? glow : shadow,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                key: const ValueKey('cover'),
                                left: 0,
                                top: 0,
                                width: big.width,
                                height: big.height,
                                child: Transform(
                                  transform: m,
                                  child: IgnorePointer(
                                    ignoring: t < 0.95 || landVideo,
                                    child: Semantics(
                                      button: true,
                                      label: _docked
                                          ? 'Show album art'
                                          : 'Show lyrics',
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapDown: (_) {
                                          if ((!bleed || _docked) &&
                                              !_isVideo) {
                                            _press.springTo(
                                              0.94,
                                              spring: _kPressSpring,
                                            );
                                          }
                                        },
                                        onTapUp: (_) => _press.springTo(
                                          1,
                                          spring: _kReleaseSpring,
                                        ),
                                        onTapCancel: () => _press.springTo(
                                          1,
                                          spring: _kReleaseSpring,
                                        ),
                                        onTap: () {
                                          if (_docked) {
                                            _setPanel(_Panel.art);
                                            return;
                                          }
                                          if (_isVideo)
                                            return; // In art mode, video doesn't flip on tap
                                          _setPanel(_Panel.lyrics);
                                        },
                                        // landscape: the cover never docks, so swipe-to-skip stays on
                                        onPanStart: (_docked && !land)
                                            ? null
                                            : _artStart,
                                        onPanUpdate: (_docked && !land)
                                            ? null
                                            : _artUpdate,
                                        onPanEnd: (_docked && !land)
                                            ? null
                                            : _artEnd,
                                        onPanCancel: (_docked && !land)
                                            ? null
                                            : () => _artEnd(DragEndDetails()),
                                        child: ClipRRect(
                                          clipper: _WindowClipper(
                                            Size(
                                              ww / geomScale,
                                              hh / geomScale,
                                            ),
                                            radius / s,
                                          ),
                                          clipBehavior: skipClip
                                              ? Clip.none
                                              : Clip.antiAlias,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              child!,
                                              if (_isVideo && !land && t > 0.85)
                                                Positioned(
                                                  left: 12,
                                                  top: 12,
                                                  child: Opacity(
                                                    opacity:
                                                        ((((t - 0.85) / 0.15) *
                                                                    (1 -
                                                                        d *
                                                                            2.5)) *
                                                                _smooth(
                                                                  (_rotV -
                                                                          0.7) /
                                                                      0.3,
                                                                ))
                                                            .clamp(0.0, 1.0),
                                                    child: _SpringButton(
                                                      size: 42,
                                                      label:
                                                          'Expand video to landscape',
                                                      onTap:
                                                          _expandVideoToLandscape,
                                                      child: _vidDisc(
                                                        38,
                                                        const _BracketIcon(
                                                          size: 18,
                                                          color: Colors.white,
                                                          collapse: false,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /* ───────────────────────── FULL SHEET ───────────────────────── */

  Widget _buildSheet(
    PlayerState player,
    dynamic track,
    Size size,
    EdgeInsets safe,
    bool isFullBleed,
  ) {
    final bool fluidMesh = SettingsState.instance.fluidMeshBg;
    // Built ONCE per setState; the builders below reuse these instances.
    final backdrop = IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            // One opaque, artwork-derived field behind every player panel.
            if (fluidMesh)
              ClipRect(
                child: BleedBackdrop(
                  coverUrl: _bleedUrl,
                  trackId: track.id.toString(),
                  art: _bakeFailed ? null : _bleedArt,
                  pending:
                      _bleedArt == null &&
                      _bleedUrl.isNotEmpty &&
                      (!_bakeFailed || _nextBakeRetryAt != null),
                  // No alternate palette or panel-specific rendering mode.
                  // The service cache supplies the artwork-derived field.
                  fallbackColors: const [],
                  flowEnabled: !_reduceMotion,
                  managedArtwork: true,
                ),
              ),
          ],
        ),
      ),
    );
    final column = RepaintBoundary(
      child: _sheetColumn(player, track, safe, size, isFullBleed),
    );

    // Leaving the black landscape video: fade the black out instead of
    // snapping to the portrait backdrop.
    final veil = IgnorePointer(
      child: AnimatedBuilder(
        animation: _rot,
        builder: (_, _) {
          final a = _rotFromVideoLand ? 1.0 - _smooth(_rotV / 0.55) : 0.0;
          return Opacity(
            opacity: a,
            child: const ColoredBox(color: Colors.black),
          );
        },
      ),
    );

    // CONSTANT tree shape: the Opacity is ALWAYS present.
    final backdropLayer = AnimatedBuilder(
      animation: _sheet,
      child: backdrop,
      builder: (_, c) => Opacity(
        opacity: _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()),
        child: c,
      ),
    );

    // ClipRect: the sheet is exactly ONE rectangle, nothing can peek out of
    // its edges while it moves.
    final sheetBody = ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [backdropLayer, veil, column],
      ),
    );

    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _sheet,
        builder: (context, _) {
          final t = _sheet.value.clamp(0.0, 1.0).toDouble();
          final visible = _open || t > 0.001;
          if (!visible && !_warm) return const SizedBox.shrink();

          final y =
              (1 - t) * _travel; // starts 30% from bottom, 1:1 with the finger

          return TickerMode(
            enabled: visible,
            child: Offstage(
              offstage: !visible,
              child: IgnorePointer(
                ignoring: t < 0.02,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {}, // absorb taps: no click-through
                  child: Transform.translate(
                    offset: Offset(0, y),
                    child: sheetBody,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Top stop is tiny so the first row is never faded out. The child sits in
  /// its own RepaintBoundary so the mask never forces the list to re-raster.
  Widget _edgeFade(
    Widget child, {
    double topStop = 0.012,
    double bottomStop = 0.93,
  }) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [0, topStop, bottomStop, 1],
      ).createShader(r),
      child: RepaintBoundary(child: child),
    );
  }

  /// Scroll-to-dismiss for LYRICS only: pulling down past the top with a
  /// FINGER drags the sheet. (The queue does not dismiss any more.)
  Widget _dismissOnOverscroll(Widget child) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (_reordering || _landscape) return false;
        if (n is OverscrollNotification &&
            n.overscroll < 0 &&
            n.dragDetails != null) {
          if (!_dragging) _dragStart();
          _dragUpdate(-n.overscroll);
          return true;
        }
        if (n is ScrollEndNotification && _dragging) {
          _dragEnd(n.dragDetails?.velocity.pixelsPerSecond.dy ?? 0);
        }
        return false;
      },
      child: child,
    );
  }

  /// Lyrics fade completely out right above the seekbar. When the controls
  /// hide, the fade opens up to the bottom edge again. The lyrics sit in a
  /// RepaintBoundary, so animating the mask never re-rasters the lyrics.
  Widget _lyricsFade(Widget child) {
    return AnimatedBuilder(
      animation: _chrome,
      child: RepaintBoundary(child: child),
      builder: (_, c) {
        final h = _chrome.value.clamp(0.0, 1.0).toDouble();
        final end = lerpDouble(_lyricsFadeEnd, 1.0, h)!;
        final mid = lerpDouble(_lyricsFadeEnd - 0.09, 0.84, h)!;
        final start = lerpDouble(_lyricsFadeEnd - 0.24, 0.56, h)!;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Color(0x73000000),
              Colors.transparent,
            ],
            stops: [0, 0.008, start, mid, end],
          ).createShader(r),
          child: c,
        );
      },
    );
  }

  Widget _panelBody(dynamic track) {
    switch (_bodyPanel) {
      case _Panel.art:
        // empty: the artwork itself is drawn (and animated) by the overlay
        return const SizedBox.expand(key: ValueKey('art'));
      case _Panel.lyrics:
        final lyricsOwnerKey = context.select<PlayerState, String?>(
          (p) => p.lyricsTrackId,
        );
        final resolvedLyricsKey = lyricsOwnerKey ?? _trackKey;
        return RepaintBoundary(
          key: const ValueKey('lyrics-body'),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 460),
            transitionBuilder: (child, anim) {
              final isIncoming = child.key == ValueKey('lyrics-$resolvedLyricsKey');
              if (!isIncoming) {
                final outFade = CurvedAnimation(
                  parent: anim,
                  curve: const Interval(0.55, 1.0, curve: Curves.easeOut),
                );
                return FadeTransition(opacity: outFade, child: child);
              }
              final inFade = CurvedAnimation(
                parent: anim,
                curve: const Interval(0.45, 1.0, curve: Curves.easeOutCubic),
              );
              final inSlide = Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(inFade);
              return FadeTransition(
                opacity: inFade,
                child: SlideTransition(position: inSlide, child: child),
              );
            },
            layoutBuilder: (cur, prev) =>
                Stack(fit: StackFit.expand, children: [...prev, ?cur]),
            child: KeyedSubtree(
              key: ValueKey('lyrics-$resolvedLyricsKey'),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onPanelScroll,
                child: _dismissOnOverscroll(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
                    child: _lyricsFade(
                      // tickers run ONLY while nothing moves: the glide / drag /
                      // close own the whole frame budget
                      ValueListenableBuilder<bool>(
                        valueListenable: _dockGliding,
                        child:
                            widget.lyricsBuilder?.call(context) ??
                            LyricsSheet(
                              immersiveListenable: _lyricsImmersive,
                              lockTrackId: lyricsOwnerKey,
                            ),
                        builder: (_, gliding, lyrics) => TickerMode(
                          enabled: !gliding && _bodyShowing && _open,
                          child: lyrics!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      case _Panel.queue:
        // NO _dismissOnOverscroll here: pulling the queue down must never
        // close the player.
        return RepaintBoundary(
          key: const ValueKey('queue-body'),
          child: KeyedSubtree(
            key: const ValueKey('queue'),
            child: NotificationListener<ScrollNotification>(
              onNotification: _onPanelScroll,
              child: _edgeFade(
                QueuePanel(
                  onJumpTo: _jumpTo,
                  onPlayHistory: _playHistory,
                  onGoToArtist: widget.onGoToArtist,
                  onReorderingChanged: (v) => _reordering = v,
                ),
              ),
            ),
          ),
        );
    }
  }

  /// Fades [child] with the `_dock` spring. Opacity only: no layout happens
  /// during the glide. CONSTANT TREE SHAPE: the child is ALWAYS mounted
  /// (Opacity 0.0 skips painting but keeps the subtree alive).
  Widget _dockFade({
    bool inverse = false,
    double from = 0.0,
    bool withSheet = false, // also multiply by the sheet's own fade-in
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: withSheet ? Listenable.merge([_dock, _sheet]) : _dock,
      child: child,
      builder: (_, c) {
        final d = _dock.value.clamp(0.0, 1.0).toDouble();
        var f = inverse ? 1 - d : ((d - from) / (1 - from)).clamp(0.0, 1.0);
        if (withSheet) {
          f *= _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble());
        }
        f = f.clamp(0.0, 1.0).toDouble();
        return IgnorePointer(
          ignoring: f < 0.6,
          child: Opacity(opacity: f, child: c),
        );
      },
    );
  }

  /// Fades the heavy lyrics / queue body with `_bodyIn` (rises only after the
  /// cover has docked) and with its own steep sheet curve (gone by 70% open,
  /// so a closing swipe never paints it). Opacity 0 = NOT painted at all.
  Widget _bodyFade({required Widget child}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_bodyIn, _sheet, _rot]),
      child: child,
      builder: (_, c) {
        // the heavy body rotates too, but only fades in once it is mostly there
        final rs = _smooth((_rotV - 0.25) / 0.5);
        final f =
            _bodyIn.value.clamp(0.0, 1.0).toDouble() *
            _bodyAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()) *
            rs;
        return _applyMorph(
          _Slot.body,
          IgnorePointer(
            ignoring: f < 0.6,
            child: Opacity(opacity: f, child: c),
          ),
        );
      },
    );
  }

  /// Glides the bottom controls away (and back) with the `_chrome` spring.
  /// Constant tree shape: controls stay mounted.
  Widget _chromeCollapse({required Widget child}) {
    return AnimatedBuilder(
      animation: _chrome,
      child: child,
      builder: (_, c) {
        final h = _chrome.value.clamp(0.0, 1.0).toDouble();
        return IgnorePointer(
          ignoring: h > 0.35,
          child: RepaintBoundary(
            child: Opacity(
              opacity: (1 - h).clamp(0.0, 1.0),
              child: Transform.translate(offset: Offset(0, h * 240), child: c),
            ),
          ),
        );
      },
    );
  }

  /// Fades a (small) widget with the sheet's own fade-in. Constant tree shape.
  Widget _sheetFade({required Widget child}) {
    return AnimatedBuilder(
      animation: _sheet,
      child: child,
      builder: (_, c) => Opacity(
        opacity: _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()),
        child: c,
      ),
    );
  }

  /// Plain fade following `_chrome`.
  Widget _chromeFade({required Widget child}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_chrome, _rot]),
      child: child,
      builder: (_, c) => Opacity(
        opacity: ((1 - _chrome.value) * _rotStage(0.25))
            .clamp(0.0, 1.0)
            .toDouble(),
        child: c,
      ),
    );
  }

  /// Staggered rise-in of the controls as the sheet opens (and the reverse on
  /// close). [begin] is the sheet progress at which this element starts.
  Widget _rise({required double begin, required Widget child}) {
    final slot = _slotOf(begin);
    return AnimatedBuilder(
      animation: Listenable.merge([_sheet, _rot]),
      child: child,
      builder: (_, c) {
        final t = _sheet.value.clamp(0.0, 1.0);
        final v = ((t - begin) / (1 - begin)).clamp(0.0, 1.0);
        final e = Curves.easeOutCubic.transform(v);
        return _applyMorph(
          slot,
          Opacity(
            opacity: e,
            child: Transform.translate(
              offset: Offset(0, (1 - e) * 22),
              child: c,
            ),
          ),
        );
      },
    );
  }

  /// Blocks taps on empty gaps around visible bottom controls from falling
  /// through to underlying lyrics lines.
  Widget _bottomControlsHitShield({
    required Listenable animation,
    required bool Function() isActive,
  }) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, child) => IgnorePointer(ignoring: !isActive(), child: child),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        onDoubleTap: () {},
        onLongPress: () {},
      ),
    );
  }

  /// Soft shade behind the bottom controls (lyrics mode only).
  Widget _bottomBlur(double height, bool on) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          child: _chromeFade(
            child: const RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x00000000),
                      Color(0x12000000),
                      Color(0x30000000),
                    ],
                    stops: [0.0, 0.6, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheetColumn(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
    bool isFullBleed,
  ) {
    // ── LANDSCAPE: left artwork (drawn by the overlay) + right pane, or a
    // full-screen video. Same pointer Listener so the controls logic is shared.
    if (_landscape) {
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: (e) => _onPointerEnd(e, up: true),
        onPointerCancel: (e) => _onPointerEnd(e, up: false),
        child: _landscapeContent(player, track, safe, size),
      );
    }

    final isLyrics = _panel == _Panel.lyrics;
    final isQueue = _panel == _Panel.queue;
    // layout follows the MOUNTED body, so a fading-out queue never jumps
    // over the controls while it disappears
    final isQueueBody = _bodyPanel == _Panel.queue;

    final blurH = 300.0 + safe.bottom;

    // Vertical rhythm (bottom → top), anchored above the last row:
    //
    //   [ last row: Studio FX · Lyrics · Queue ]
    //        ↕ _kRowGap
    //   [ Previous · Play/Pause · Next ]
    //        ↕ _kRowGap
    //   [ seekbar + times ]
    //        ↕ gMeta
    //   [ title / artist row ]   (art mode only)
    final geo = _PortraitAudioGeo(size, safe);
    // Keep the existing video geometry; audio controls use the reference layout.
    final referenceAudio = !_isVideo && !isFullBleed;
    final transportH = referenceAudio ? geo.transportH : _kTransportH;
    final blockBottomInset = referenceAudio ? geo.blockBottom : _blockBottomInset(safe);
    final rowGap = referenceAudio ? geo.rowGap : _kRowGap;
    final seekH = referenceAudio ? geo.seekH : _kSeekH;
    final dockedBlockH = seekH + rowGap + transportH;
    final queueReserve = blockBottomInset + dockedBlockH + 8;
    final controlInset = referenceAudio ? geo.controlInset : 24.0;

    // lyrics finish fading just above the seekbar
    final regionTop = safe.top + 97;
    final regionH = math.max(1.0, size.height - regionTop);
    final dockedControlsTop = size.height - blockBottomInset - dockedBlockH;
    _lyricsFadeEnd = ((dockedControlsTop - 4 - regionTop) / regionH)
        .clamp(0.5, 0.98)
        .toDouble();

    final middleRegion = Expanded(
      child: AnimatedBuilder(
        animation: _chrome,
        builder: (_, child) {
          final h = _chrome.value.clamp(0.0, 1.0).toDouble();
          return Padding(
            padding: EdgeInsets.only(
              top: isQueueBody ? 4 : 0,
              // controls shown: the list stops above them. Controls hidden:
              // the list grows to the bottom edge. Never content under them.
              bottom: isQueueBody ? lerpDouble(queueReserve, 0, h)! : 0,
            ),
            child: child,
          );
        },
        child: SizedBox.expand(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: isQueueBody ? null : (_) => _dragStart(),
            onVerticalDragUpdate: isQueueBody
                ? null
                : (d) => _dragUpdate(d.delta.dy),
            onVerticalDragEnd: isQueueBody
                ? null
                : (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
            onVerticalDragCancel: isQueueBody ? null : () => _dragEnd(0),
            child: RepaintBoundary(
              // Body appears only AFTER the cover has docked (see _showBody),
              // so the glide itself never paints lyrics / queue.
              child: _bodyFade(
                child: AnimatedSwitcher(
                  // art <-> panel swaps are instant; only lyrics <-> queue
                  // cross-fades.
                  duration: Duration(milliseconds: _instantSwap ? 0 : 200),
                  transitionBuilder: (c, a) =>
                      FadeTransition(opacity: a, child: c),
                  layoutBuilder: (cur, prev) =>
                      Stack(fit: StackFit.expand, children: [...prev, ?cur]),
                  child: _panelBody(track),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final grabber = _sheetFade(
      child: Center(
        child: SizedBox(
          width: 140,
          child: Semantics(
            button: true,
            label: 'Close player',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              onPanStart: (_) => _dragStart(),
              onPanUpdate: (d) => _dragUpdate(d.delta.dy),
              onPanEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
              child: Padding(
                padding: EdgeInsets.only(top: safe.top + 12, bottom: 12),
                child: const SizedBox(width: 36, height: 5),
              ),
            ),
          ),
        ),
      ),
    );

    // Fixed height ALWAYS (it is never unmounted), so the lyrics region below
    // never gets resized while the cover glides.
    final compactHeader = _dockFade(
      withSheet: true,
      child: _compactHeader(player, track),
    );

    // Title row: fixed spot above the seekbar, fades out when the cover docks
    final meta = Positioned(
      left: 0,
      right: 0,
      bottom: referenceAudio
          ? geo.metaBottom
          : blockBottomInset + dockedBlockH + _kMetaGap,
      child: _chromeCollapse(
        child: _dockFade(
          inverse: true,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: controlInset),
            child: _rise(
              begin: 0.58,
              child: referenceAudio
                  ? SizedBox(
                      height: geo.metaH,
                      child: Center(child: _metaRow(track, referencePortrait: true)),
                    )
                  : _metaRow(track),
            ),
          ),
        ),
      ),
    );

    // Seekbar + transport: one fixed spot, identical in every mode.
    final controls = Positioned(
      left: 0,
      right: 0,
      bottom: blockBottomInset,
      child: _chromeCollapse(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: controlInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _rise(
                begin: 0.64,
                child: SizedBox(
                  height: referenceAudio ? seekH : null,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Padding(
                        padding: referenceAudio
                            ? EdgeInsets.zero
                            : const EdgeInsets.only(top: 2, bottom: 2),
                        child: XfadeLayer(
                          crossDissolve: true,
                          incoming: ScrubberSlider(
                            key: ValueKey(_trackKey),
                            positionNotifier: player.positionNotifier,
                            duration: _duration,
                            referenceStyle: referenceAudio,
                            onSeek: (pos) => player.seek(pos),
                            activeColor: _seekTint.withValues(alpha: 0.62),
                            trackColor: _seekTint.withValues(alpha: referenceAudio ? 0.30 : 0.22),
                            timeColor: Colors.white.withValues(alpha: referenceAudio ? 0.43 : 0.55),
                            middleWidget: (!isLyrics && !isQueue)
                                ? Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: referenceAudio ? 3 : 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: referenceAudio ? 0.12 : 0.16),
                                      borderRadius: BorderRadius.circular(referenceAudio ? 6 : 10),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.waveform,
                                          size: 11,
                                          color: Colors.white.withValues(
                                            alpha: referenceAudio ? 0.65 : 0.85,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _qualityLabel(track),
                                          style: TextStyle(
                                            fontFamily: 'SF Pro',
                                            fontSize: referenceAudio ? 10.5 : 10,
                                            fontWeight: referenceAudio ? FontWeight.w500 : FontWeight.w600,
                                            color: Colors.white.withValues(alpha: referenceAudio ? 0.75 : 1.0),
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : null,
                          ),
                          outgoing: (s) => ScrubberSlider(
                            positionNotifier:
                                CrossfadeController.instance.outPosition,
                            duration: s.fromDuration,
                            referenceStyle: referenceAudio,
                            enabled: false,
                            onSeek: (_) {},
                            activeColor: _seekTint.withValues(alpha: 0.62),
                            trackColor: _seekTint.withValues(alpha: referenceAudio ? 0.30 : 0.22),
                            timeColor: Colors.white.withValues(alpha: referenceAudio ? 0.43 : 0.55),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: rowGap),
              _rise(
                begin: 0.70,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: SizedBox(
                      height: transportH,
                      child: _transport(
                        player,
                        referenceWidth: referenceAudio ? geo.transportW : null,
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

    // Last row: preserve button designs and pin the reference spacing to safe area.
    final tools = Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: _chromeCollapse(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, referenceAudio ? geo.toolsBottom : safe.bottom + 16),
              child: _rise(
                begin: 0.76,
                child: _tools(
                  isLyrics,
                  hasLyrics: player.hasLyrics || player.isLoadingLyrics,
                  maxWidth: referenceAudio ? geo.toolsW : 260.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final content = Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            _rotReveal(begin: 0.04, slide: false, child: grabber),
            _rotReveal(begin: 0.08, child: compactHeader),
            middleRegion,
          ],
        ),
        _bottomBlur(blurH, isLyrics),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: queueReserve,
          child: _bottomControlsHitShield(
            animation: _chrome,
            isActive: () =>
                (isLyrics || _bodyPanel == _Panel.lyrics) &&
                _chrome.value.clamp(0.0, 1.0) <= 0.35,
          ),
        ),
        meta,
        controls,
        tools,
        Positioned(
          top: safe.top + 8,
          left: 0,
          right: 0,
          child: Center(
            child: _rotReveal(
              begin: 0.04,
              slide: false,
              child: _sheetFade(
                child: _chromeFade(
                  child: (isLyrics || isQueue)
                      ? const SizedBox.shrink()
                      : _buildMediaModeSwitchTopIcon(player),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerEnd(e, up: true),
      onPointerCancel: (e) => _onPointerEnd(e, up: false),
      child: content,
    );
  }

  /* ───────────────────────── LANDSCAPE ───────────────────────── */

  Widget _landscapeContent(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
  ) {
    if (_isVideo) return _landscapeVideo(player, track, safe, size);

    final art = _landscapeArtRect(size, safe);
    final hasLyrics = player.hasLyrics || player.isLoadingLyrics;
    _lyricsFadeEnd = 0.99;

    final pad = _landscapePad(size);
    final symSafe = math.max(safe.left, safe.right);
    final paneLeft = art.right + 40;
    final paneRight = math.max(symSafe + pad, size.width - paneLeft - 560);
    final fullRight = math.max(12.0, symSafe + 12.0);

    Widget buildControlsColumn(double w, double h, bool spaceBetween) {
      final transportH = (h * 0.30).clamp(68.0, 92.0).toDouble();
      return SizedBox(
        width: w,
        height: spaceBetween ? h : null,
        child: Column(
          mainAxisSize: spaceBetween ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: spaceBetween
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _rise(begin: 0.58, child: _metaRow(track, compact: true)),
            _rise(
              begin: 0.64,
              child: XfadeLayer(
                crossDissolve: true,
                incoming: ScrubberSlider(
                  positionNotifier: player.positionNotifier,
                  duration: _duration,
                  onSeek: (pos) => player.seek(pos),
                  activeColor: _seekTint.withValues(alpha: 0.65),
                  trackColor: _seekTint.withValues(alpha: 0.22),
                  timeColor: Colors.white.withValues(alpha: 0.55),
                  middleWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.waveform,
                        size: 11,
                        color: Colors.white.withValues(alpha: 0.58),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Lossless',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.58),
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ),
                ),
                outgoing: (s) => ScrubberSlider(
                  positionNotifier: CrossfadeController.instance.outPosition,
                  duration: s.fromDuration,
                  onSeek: (_) {},
                  activeColor: _seekTint.withValues(alpha: 0.65),
                  trackColor: _seekTint.withValues(alpha: 0.22),
                  timeColor: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
            _rise(
              begin: 0.70,
              child: SizedBox(
                height: transportH,
                child: _transportLandscape(player, w, transportH),
              ),
            ),
            _rise(
              begin: 0.74,
              child: _LandscapeVolumeSlider(
                player: player,
                activeColor: _seekTint.withValues(alpha: 0.68),
                trackColor: _seekTint.withValues(alpha: 0.22),
              ),
            ),
          ],
        ),
      );
    }

    final controls = AnimatedBuilder(
      animation: _bodyIn,
      builder: (_, c) {
        final b = _smooth(_bodyIn.value);
        return IgnorePointer(
          ignoring: b > 0.1,
          child: Opacity(
            opacity: (1 - b).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 12 * b),
              child: Transform.scale(scale: 1 - 0.05 * b, child: c),
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (_, box) {
            final w = box.maxWidth; // == header width == tools width
            final h = box.maxHeight;
            final spaceBetween = h >= 210;
            if (spaceBetween) {
              return buildControlsColumn(w, h, true);
            }
            return Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: buildControlsColumn(w, h, false),
              ),
            );
          },
        ),
      ),
    );

    final body = AnimatedBuilder(
      animation: _bodyIn,
      builder: (_, c) {
        final b = _smooth(_bodyIn.value);
        return IgnorePointer(
          ignoring: b < 0.5,
          child: Opacity(
            opacity: b,
            child: Transform.translate(
              offset: Offset(0, 22 * (1 - b)),
              child: c,
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: _bodyFade(
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: _instantSwap ? 0 : 200),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
            layoutBuilder: (cur, prev) =>
                Stack(fit: StackFit.expand, children: [...prev, ?cur]),
            child: _panelBody(track),
          ),
        ),
      ),
    );

    // Default: Lyrics + Queue centered at bottom. When one is open, the other
    // collapses and the active button glides to the full right side so content
    // uses the entire bottom area cleanly for both Lyrics and Queue.
    final tools = Positioned(
      left: paneLeft,
      right: 0,
      bottom: size.height - art.bottom,
      child: AnimatedBuilder(
        animation: Listenable.merge([_bodyIn, _rot]),
        builder: (_, _) {
          final b = _smooth(_bodyIn.value);
          final hf = (1 - b).clamp(0.0, 1.0);
          final inLyrics = _panel == _Panel.lyrics;
          final inQueue = _panel == _Panel.queue;
          final hideLyrics = _bodyPanel == _Panel.queue;
          final hideQueue = _bodyPanel == _Panel.lyrics;
          final anyPanel = _bodyPanel != _Panel.art;
          final rightEdge = lerpDouble(paneRight, fullRight, b)!;

          Widget slot(bool hide, Widget child) => ClipRect(
            child: Align(
              widthFactor: hide ? hf : 1.0,
              child: Opacity(
                opacity: hide ? hf : 1.0,
                child: IgnorePointer(ignoring: hide && b > 0.3, child: child),
              ),
            ),
          );

          final inner = Padding(
            padding: EdgeInsets.only(right: rightEdge),
            child: Align(
              alignment: Alignment(lerpDouble(0.0, 1.0, b)!, 0.0),
              child: ValueListenableBuilder<Track?>(
                valueListenable: player.counterpartTrackNotifier,
                builder: (_, counterpart, _) {
                  final hasCounterpart = counterpart != null;
                  final gap = hasCounterpart
                      ? (anyPanel ? 40.0 * hf : 40.0)
                      : (anyPanel ? 104.0 * hf : 104.0);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      slot(
                        hideLyrics,
                        PlateButton(
                          size: 46,
                          active: inLyrics,
                          onTap: hasLyrics
                              ? () => _togglePanel(_Panel.lyrics)
                              : null,
                          child: Opacity(
                            opacity: hasLyrics ? 1.0 : 0.28,
                            child: SpringPop(
                              trigger: inLyrics,
                              scale: 0.3,
                              child: Icon(
                                inLyrics
                                    ? CupertinoIcons.quote_bubble_fill
                                    : CupertinoIcons.quote_bubble,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: gap),
                      if (hasCounterpart) ...[
                        slot(
                          anyPanel,
                          ValueListenableBuilder<bool>(
                            valueListenable:
                                player.isSwitchingMediaModeNotifier,
                            builder: (_, switching, _) => PlateButton(
                              size: 46,
                              onTap: switching
                                  ? null
                                  : () {
                                      HapticFeedback.lightImpact();
                                      player.toggleSongVideoMode();
                                    },
                              child: switching
                                  ? const CupertinoActivityIndicator(
                                      color: Colors.white,
                                      radius: 9,
                                    )
                                  : const Icon(
                                      CupertinoIcons.videocam_fill,
                                      size: 22,
                                    ),
                            ),
                          ),
                        ),
                        SizedBox(width: gap),
                      ],
                      slot(
                        hideQueue,
                        PlateButton(
                          size: 46,
                          active: inQueue,
                          onTap: () => _togglePanel(_Panel.queue),
                          child: SpringPop(
                            trigger: inQueue,
                            scale: 0.3,
                            child: const Icon(
                              CupertinoIcons.list_bullet,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          return _applyMorph(_Slot.tools, inner);
        },
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: paneLeft,
          right: paneRight,
          top: art.top + 4,
          bottom: size.height - art.bottom,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              body,
              Positioned.fill(top: 0, bottom: 54, child: controls),
            ],
          ),
        ),
        Positioned(
          left: paneLeft,
          right: 0,
          bottom: size.height - art.bottom,
          height: 54,
          child: _bottomControlsHitShield(
            animation: Listenable.merge([_chrome, _bodyIn]),
            isActive: () =>
                (_panel == _Panel.lyrics || _bodyPanel == _Panel.lyrics) &&
                _bodyIn.value > 0.1 &&
                _chrome.value.clamp(0.0, 1.0) <= 0.35,
          ),
        ),
        tools,
      ],
    );
  }

  /// Round dark disc behind the video buttons.
  Widget _vidDisc(double size, Widget icon) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Color(0x66000000),
    ),
    child: icon,
  );

  /// Full-screen landscape video.
  ///  • video layer fades in at the END of the rotation morph (the flying
  ///    cover dissolves into it), controls spring in after that
  ///  • tap = controls, double-tap L/R = ∓10s, pinch = fit/fill,
  ///    swipe down = exit, prev / next track in the transport row
  Widget _landscapeVideo(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
  ) {
    final title = track is Track
        ? track.title
        : MediaNormalizer.cleanTitle(track?.title?.toString());
    final artist = track is Track
        ? track.artist
        : MediaNormalizer.formatArtists(track?.artist?.toString());
    // Symmetric horizontal margin clearing camera cutouts evenly on both sides
    final edgeX = math.max(24.0, math.max(safe.left, safe.right) + 12.0);

    double fillOf(double? aspect) {
      final fit = _videoFullRect(size, _clampAr(aspect ?? (16 / 9)));
      return math.max(size.width / fit.width, size.height / fit.height);
    }

    final black = AnimatedBuilder(
      animation: _rot,
      builder: (_, _) => Opacity(
        opacity: _smooth(_rotV / 0.5),
        child: const ColoredBox(color: Colors.black),
      ),
    );

    final videoLayer = RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: player.videoAspectNotifier,
        builder: (_, aspect, _) {
          final fs = fillOf(aspect);
          return AnimatedBuilder(
            animation: Listenable.merge([_fillC, _rot]),
            child: _TrackMediaView(
              player: player,
              coverUrl: _shownCover ?? '',
              isVideo: true,
              videoFit: BoxFit.contain,
            ),
            builder: (_, c) => Opacity(
              opacity: _smooth((_rotV - 0.6) / 0.3),
              child: Transform.scale(
                scale: lerpDouble(1.0, fs, _fillC.value)!,
                child: c,
              ),
            ),
          );
        },
      ),
    );

    final ui = RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: player.videoAspectNotifier,
        builder: (_, aspect, _) {
          final canFill = fillOf(aspect) > 1.02;
          return AnimatedBuilder(
            animation: Listenable.merge([_videoUiC, _rot, _fillC]),
            builder: (_, _) {
              final v = _videoUiC.value;
              final o =
                  v.clamp(0.0, 1.0).toDouble() * _smooth((_rotV - 0.7) / 0.3);
              final pop = 0.92 + 0.08 * v.clamp(0.0, 1.06);
              return IgnorePointer(
                ignoring: o < 0.5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: o,
                      child: const ColoredBox(color: Color(0x66000000)),
                    ),
                    // exit (top left)
                    Positioned(
                      top: safe.top + 16,
                      left: edgeX,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, -14 * (1 - o)),
                          child: Transform.scale(
                            scale: pop,
                            child: _SpringButton(
                              size: 52,
                              label: 'Exit full screen',
                              onTap: _exitLandscapeToPortrait,
                              child: _vidDisc(
                                46,
                                const Icon(
                                  CupertinoIcons.xmark,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // lyrics syncer (top center, when lyrics are turned on)
                    Positioned(
                      top: safe.top + 16,
                      left: edgeX + 184,
                      right: edgeX + 184,
                      child:
                          Selector<PlayerState, ({bool synced, bool hasLines})>(
                            selector: (_, p) => (
                              synced: p.lyricsSynced,
                              hasLines: p.lyricsLines.isNotEmpty,
                            ),
                            builder: (_, data, _) {
                              final showSyncer =
                                  _videoLyrics && data.synced && data.hasLines;
                              return Align(
                                alignment: Alignment.topCenter,
                                child: IgnorePointer(
                                  ignoring: !showSyncer,
                                  child: AnimatedOpacity(
                                    opacity: showSyncer ? o : 0.0,
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    child: Transform.translate(
                                      offset: Offset(0, -14 * (1 - o)),
                                      child: Transform.scale(
                                        scale: pop * (showSyncer ? 1.0 : 0.94),
                                        child: SizedBox(
                                          height: 52,
                                          child: Center(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: VideoLyricsSyncBar(
                                                offsetMs: _videoLyricsOffsetMs,
                                                onStep: _stepVideoLyricsOffset,
                                                onReset:
                                                    _resetVideoLyricsOffset,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                    ),
                    // lyrics + switch to song + fit/fill (top right)
                    Positioned(
                      top: safe.top + 16,
                      right: edgeX,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, -14 * (1 - o)),
                          child: Transform.scale(
                            scale: pop,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ValueListenableBuilder<Track?>(
                                  valueListenable:
                                      player.counterpartTrackNotifier,
                                  builder: (_, counterpart, _) {
                                    final hasNextBtn =
                                        counterpart != null || canFill;
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        right: hasNextBtn ? 10 : 0,
                                      ),
                                      child: _SpringButton(
                                        size: 52,
                                        label: _videoLyrics
                                            ? 'Hide lyrics'
                                            : 'Show lyrics',
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          setState(
                                            () => _videoLyrics = !_videoLyrics,
                                          );
                                          if (_videoLyrics) {
                                            player.requestLyricsNow();
                                          }
                                          _pokeVideoUi();
                                        },
                                        child: Container(
                                          width: 46,
                                          height: 46,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: _videoLyrics
                                                ? Colors.white.withValues(
                                                    alpha: 0.28,
                                                  )
                                                : const Color(0x66000000),
                                            border: _videoLyrics
                                                ? Border.all(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.55,
                                                        ),
                                                    width: 1.0,
                                                  )
                                                : null,
                                          ),
                                          child: Icon(
                                            _videoLyrics
                                                ? CupertinoIcons
                                                      .quote_bubble_fill
                                                : CupertinoIcons.quote_bubble,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                ValueListenableBuilder<Track?>(
                                  valueListenable:
                                      player.counterpartTrackNotifier,
                                  builder: (_, counterpart, _) {
                                    if (counterpart == null) {
                                      return const SizedBox.shrink();
                                    }
                                    return ValueListenableBuilder<bool>(
                                      valueListenable:
                                          player.isSwitchingMediaModeNotifier,
                                      builder: (_, switching, _) => Padding(
                                        padding: EdgeInsets.only(
                                          right: canFill ? 10 : 0,
                                        ),
                                        child: _SpringButton(
                                          size: 52,
                                          label: 'Switch to Song',
                                          onTap: switching
                                              ? () {}
                                              : () {
                                                  HapticFeedback.lightImpact();
                                                  player.toggleSongVideoMode();
                                                  _pokeVideoUi();
                                                },
                                          child: _vidDisc(
                                            46,
                                            switching
                                                ? const CupertinoActivityIndicator(
                                                    color: Colors.white,
                                                    radius: 9,
                                                  )
                                                : const Icon(
                                                    CupertinoIcons.music_note_2,
                                                    color: Colors.white,
                                                    size: 20,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                if (canFill)
                                  _SpringButton(
                                    size: 52,
                                    label: _videoFill
                                        ? 'Fit to screen'
                                        : 'Fill screen',
                                    onTap: _toggleFill,
                                    child: _vidDisc(
                                      46,
                                      Icon(
                                        _videoFill
                                            ? CupertinoIcons
                                                  .arrow_down_right_arrow_up_left
                                            : CupertinoIcons
                                                  .arrow_up_left_arrow_down_right,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // -10 · play / pause · +10
                    Center(
                      child: Opacity(
                        opacity: o,
                        child: Transform.scale(
                          scale: pop,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SkipSpinButton(
                                size: 72,
                                forward: false,
                                pulse: _skipBackPulse,
                                label: 'Back 10 seconds',
                                onTap: () => _skip(-10),
                                child: _vidDisc(
                                  66,
                                  const Icon(
                                    CupertinoIcons.gobackward_10,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 30),
                              _SpringButton(
                                size: 96,
                                label: _playing ? 'Pause' : 'Play',
                                pressedScale: 0.9,
                                onTap: () {
                                  player.togglePlay();
                                  _pokeVideoUi();
                                },
                                child: _vidDisc(
                                  90,
                                  _PlayGlyph(playing: _playing, size: 44),
                                ),
                              ),
                              const SizedBox(width: 30),
                              _SkipSpinButton(
                                size: 72,
                                forward: true,
                                pulse: _skipFwdPulse,
                                label: 'Forward 10 seconds',
                                onTap: () => _skip(10),
                                child: _vidDisc(
                                  66,
                                  const Icon(
                                    CupertinoIcons.goforward_10,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // artist · title · seekbar (bottom)
                    Positioned(
                      left: edgeX,
                      right: edgeX,
                      bottom: safe.bottom + 14,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, 22 * (1 - o)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MarqueeScroll(
                                resetKey: _trackKey,
                                animate: _playing,
                                child: Text(
                                  artist,
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro',
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              MarqueeScroll(
                                resetKey: _trackKey,
                                animate: _playing,
                                child: Text(
                                  title,
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro Display',
                                    color: Colors.white,
                                    fontSize: 26,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              XfadeLayer(
                                crossDissolve: true,
                                incoming: ScrubberSlider(
                                  positionNotifier: player.positionNotifier,
                                  duration: _duration,
                                  onSeek: (pos) {
                                    player.seek(pos);
                                    _pokeVideoUi();
                                  },
                                  activeColor: Colors.white,
                                  trackColor: Colors.white.withValues(
                                    alpha: 0.3,
                                  ),
                                  timeColor: Colors.white.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                                outgoing: (s) => ScrubberSlider(
                                  positionNotifier:
                                      CrossfadeController.instance.outPosition,
                                  duration: s.fromDuration,
                                  onSeek: (_) {},
                                  activeColor: Colors.white,
                                  trackColor: Colors.white.withValues(
                                    alpha: 0.3,
                                  ),
                                  timeColor: Colors.white.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _onVideoTapUp(d.localPosition, size),
      onScaleStart: (_) {
        _vidX.stop();
        _vidScale = 1.0;
        _vidDrag = 0.0;
        _vidDragX = 0.0;
      },
      onScaleUpdate: (d) {
        if (d.pointerCount >= 2) {
          _vidScale = d.scale;
        } else {
          _vidDrag += d.focalPointDelta.dy;
          _vidDragX += d.focalPointDelta.dx;
          if (_vidDragX.abs() > _vidDrag.abs()) {
            _vidX.value += d.focalPointDelta.dx * 0.78;
          }
        }
      },
      onScaleEnd: (d) {
        final vx = d.velocity.pixelsPerSecond.dx;
        final vy = d.velocity.pixelsPerSecond.dy;
        if (_vidScale > 1.12 && !_videoFill) {
          _toggleFill();
        } else if (_vidScale < 0.88 && _videoFill) {
          _toggleFill();
        } else if (_vidScale == 1.0 &&
            _vidDragX.abs() > _vidDrag.abs() * 1.2 &&
            (_vidDragX.abs() > 60 ||
                (_vidDragX.abs() > 25 && vx.abs() > 450))) {
          if (_vidDragX < 0) {
            _next();
          } else {
            _prev();
          }
        } else if (_vidScale == 1.0 &&
            (_vidDrag > 90 || (_vidDrag > 30 && vy > 900))) {
          _exitLandscapeToPortrait(); // swipe down
        }
        _vidX.springTo(0, spring: kSoftSpring, velocity: vx * 0.65);
        _vidScale = 1.0;
        _vidDrag = 0.0;
        _vidDragX = 0.0;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          black,
          AnimatedBuilder(
            animation: _vidX,
            child: videoLayer,
            builder: (_, c) {
              final x = _vidX.value;
              if (x == 0.0) return c!;
              final op = (1.0 - (x.abs() / (size.width * 0.75)))
                  .clamp(0.45, 1.0)
                  .toDouble();
              return Opacity(
                opacity: op,
                child: Transform.translate(offset: Offset(x, 0), child: c),
              );
            },
          ),
          Positioned.fill(
            child: IgnorePointer(child: _SkipFlashLayer(flash: _skipFlash)),
          ),
          if (_videoLyrics)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_videoUiC, _rot]),
                  builder: (_, _) {
                    final uiO = _videoUiC.value.clamp(0.0, 1.0).toDouble();
                    final rotO = _smooth((_rotV - 0.65) / 0.35);
                    return Opacity(
                      opacity: rotO,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: edgeX,
                          right: edgeX,
                          bottom: safe.bottom + 18 + 98 * uiO,
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child:
                              Selector<
                                PlayerState,
                                ({
                                  List<Map<String, dynamic>> lines,
                                  bool synced,
                                })
                              >(
                                selector: (_, p) => (
                                  lines: p.lyricsLines,
                                  synced: p.lyricsSynced,
                                ),
                                builder: (_, data, _) =>
                                    VideoLyricsGlassCaption(
                                      rawLines: data.lines,
                                      isSynced: data.synced,
                                      position: player.positionNotifier,
                                      isPlaying: _playing,
                                      visible: _videoLyrics,
                                      offsetMs: _videoLyricsOffsetMs,
                                    ),
                              ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ui,
        ],
      ),
    );
  }

  String _qualityLabel(dynamic track) {
    if (track is Track) {
      final label = widget.audioQualityLabel?.call(track)?.trim();
      if (label != null && label.isNotEmpty) return label;
    }
    return 'Audio';
  }

  Widget _metaText(dynamic t, {bool compact = false, bool header = false, bool referencePortrait = false}) {
    final titleText = header
        ? (t is Track
              ? t.compactTitle
              : MediaNormalizer.cleanCompactTitle(t?.title?.toString()))
        : (t is Track
              ? t.title
              : MediaNormalizer.cleanTitle(t?.title?.toString()));
    final titleStyle = header
        ? const TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white,
            fontSize: 16.5,
            height: 21 / 16.5,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.25,
          )
        : TextStyle(
            fontFamily: 'SF Pro Display',
            color: Colors.white,
            fontSize: referencePortrait ? 20 : (compact ? 21 : 22),
            height: referencePortrait ? 24 / 20 : (compact ? 26 / 21 : 28 / 22),
            fontWeight: referencePortrait ? FontWeight.w500 : FontWeight.w700,
            letterSpacing: referencePortrait ? -0.35 : -0.45,
          );
    final artistStyle = header
        ? TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 14.5,
            height: 19 / 14.5,
            fontWeight: FontWeight.w400,
          )
        : TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white.withValues(alpha: referencePortrait ? 0.60 : 0.75),
            fontSize: referencePortrait ? 19 : (compact ? 17.5 : 17),
            height: referencePortrait ? 23 / 19 : (compact ? 22 / 17.5 : 22 / 17),
            fontWeight: referencePortrait ? FontWeight.w400 : FontWeight.w500,
          );

    final artistLabel = _artistsOf(t).map((a) => a.name).join(', ');
    final titleIdle = referencePortrait && t is Track &&
            (widget.isExplicitTrack?.call(t) ?? false)
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwapText(titleText, dir: _dir, style: titleStyle),
              const SizedBox(width: 6),
              const _ExplicitTrackBadge(),
            ],
          )
        : SwapText(titleText, dir: _dir, style: titleStyle);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showMediaNavigationSheet(t),
          child: MarqueeScroll(
            resetKey: _trackKey,
            animate: _playing,
            child: CrossfadeTypewriterText(
              text: titleText,
              outgoingText: (s) => header ? s.from.compactTitle : s.from.title,
              style: titleStyle,
              idleChild: titleIdle,
            ),
          ),
        ),
        MarqueeScroll(
          resetKey: _trackKey,
          animate: _playing,
          child: CrossfadeTypewriterText(
            text: artistLabel,
            outgoingText: (s) => s.from.displayArtists,
            style: artistStyle,
            idleChild: InteractiveArtistsText(
              artists: _artistsOf(t),
              style: artistStyle,
              onTapArtist: (_) => _showMediaNavigationSheet(t),
            ),
          ),
        ),
      ],
    );
  }

  Widget _compactHeader(PlayerState player, dynamic track) {
    final mqSize = MediaQuery.sizeOf(context);
    final mqSafe = MediaQuery.paddingOf(context);
    final isPortrait = mqSize.width <= mqSize.height;
    final headerInset =
        (isPortrait &&
            !_isVideo &&
            !SettingsState.instance.fullBleedArtworkPlayer)
        ? _PortraitAudioGeo(mqSize, mqSafe).controlInset
        : 24.0;
    return ValueListenableBuilder<double?>(
      valueListenable: player.videoAspectNotifier,
      builder: (_, aspect, _) {
        final targetAr = _isVideo ? _clampAr(aspect ?? (16 / 9)) : 1.0;
        final dockW = _dockSize(targetAr).w;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _dragStart(),
          onPanUpdate: (d) => _dragUpdate(d.delta.dy),
          onPanEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
          child: Padding(
            padding: EdgeInsets.fromLTRB(headerInset, 0, headerInset, 12),
            child: Row(
              children: [
                // placeholder: the overlay artwork docks exactly here
                SizedBox(width: dockW, height: 56),
                const SizedBox(width: 12),
                Expanded(
                  child: _metaText(track, header: true),
                ),
                const SizedBox(width: 8),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListenableBuilder(
                        listenable: LibraryStore.instance,
                        builder: (context, _) => PopLikeButton(
                          liked: LibraryStore.instance.isLikedId(
                            track?.id?.toString() ?? _trackKey,
                          ),
                          onToggle: () => _toggleLike(track),
                          size: 28,
                          hitSize: 44,
                          iconSize: 16,
                        ),
                      ),
                      PlayerMoreButton(
                        onTap: () => _showTrackMenu(track),
                        icon: CupertinoIcons.ellipsis_vertical,
                        size: 28,
                        hitSize: 44,
                        iconSize: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMediaModeSwitchTopIcon(PlayerState player) {
    return ValueListenableBuilder<Track?>(
      valueListenable: player.counterpartTrackNotifier,
      builder: (_, counterpart, _) {
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: counterpart == null
              ? const SizedBox.shrink(key: ValueKey('no_cp'))
              : ValueListenableBuilder<bool>(
                  key: const ValueKey('has_cp'),
                  valueListenable: player.isSwitchingMediaModeNotifier,
                  builder: (_, switching, _) {
                    final toVideo = !_isVideo;
                    return Semantics(
                      button: true,
                      label: toVideo ? 'Switch to Video' : 'Switch to Song',
                      child: PressableScale(
                        scale: 0.94,
                        onTap: switching
                            ? null
                            : () {
                                HapticFeedback.lightImpact();
                                player.toggleSongVideoMode();
                              },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: switching ? 0.16 : 0.10,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: switching
                                ? const SizedBox(
                                    key: ValueKey('switching'),
                                    width: 14,
                                    height: 14,
                                    child: CupertinoActivityIndicator(
                                      color: Colors.white,
                                      radius: 7,
                                    ),
                                  )
                                : Icon(
                                    toVideo
                                        ? CupertinoIcons.play_rectangle_fill
                                        : CupertinoIcons.music_note,
                                    key: ValueKey(toVideo),
                                    color: Colors.white.withValues(alpha: 0.92),
                                    size: 15,
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }

  Widget _metaRow(dynamic track, {bool compact = false, bool referencePortrait = false}) {
    final text = _metaText(
      track,
      compact: compact,
      referencePortrait: referencePortrait,
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: LibraryStore.instance,
          builder: (context, _) {
            final liked = LibraryStore.instance.isLikedId(
              track?.id?.toString() ?? _trackKey,
            );
            return PopLikeButton(
              liked: liked,
              onToggle: () => _toggleLike(track),
              size: referencePortrait ? 28 : 36,
              hitSize: referencePortrait ? 44 : null,
              iconSize: referencePortrait ? 16 : 18,
            );
          },
        ),
        if (!referencePortrait) const SizedBox(width: 8),
        PlayerMoreButton(
          onTap: () => _showTrackMenu(track),
          icon: CupertinoIcons.ellipsis_vertical,
          size: referencePortrait ? 28 : 36,
          hitSize: referencePortrait ? 44 : null,
          iconSize: referencePortrait ? 16 : 18,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Row(
        children: [
          Expanded(
            child: compact
                ? text
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: (_) => _dragStart(),
                    onVerticalDragUpdate: (d) => _dragUpdate(d.delta.dy),
                    onVerticalDragEnd: (d) =>
                        _dragEnd(d.velocity.pixelsPerSecond.dy),
                    onVerticalDragCancel: () => _dragEnd(0),
                    child: text,
                  ),
          ),
          const SizedBox(width: 12),
          // landscape: refined buttons matching title scale, right edge stays on seekbar end
          compact
              ? Transform.scale(
                  scale: 0.92,
                  alignment: Alignment.centerRight,
                  child: actions,
                )
              : referencePortrait
                  ? Transform.translate(offset: const Offset(8, 0), child: actions)
                  : actions,
        ],
      ),
    );
  }

  /// Landscape transport: bold Apple Music landscape controls.
  Widget _transportLandscape(PlayerState player, double w, double h) {
    final play = math.min(h, w * 0.32).clamp(68.0, 92.0).toDouble();
    final skip = play * 0.88;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _SpringButton(
          size: skip,
          label: 'Previous track',
          onTap: _prev,
          child: SpringPop(
            pulse: _prevPulse,
            dx: -10,
            scale: 0.12,
            child: Icon(
              CupertinoIcons.backward_fill,
              color: Colors.white,
              size: skip * 0.58,
            ),
          ),
        ),
        _SpringButton(
          size: play,
          label: _playing ? 'Pause' : 'Play',
          pressedScale: 0.9,
          onTap: player.togglePlay,
          child: _PlayGlyph(playing: _playing, size: play * 0.68),
        ),
        _SpringButton(
          size: skip,
          label: 'Next track',
          onTap: _next,
          child: SpringPop(
            pulse: _nextPulse,
            dx: 10,
            scale: 0.12,
            child: Icon(
              CupertinoIcons.forward_fill,
              color: Colors.white,
              size: skip * 0.58,
            ),
          ),
        ),
      ],
    );
  }

  /// Previous · Play/Pause · Next.
  Widget _transport(PlayerState player, {double? referenceWidth}) {
    if (referenceWidth != null) {
      Widget slot(Widget child) => Expanded(
        child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: child)),
      );
      return Center(
        child: SizedBox(
          width: referenceWidth,
          child: Row(
            children: [
              slot(_SpringButton(
                size: 78,
                label: 'Previous track',
                onTap: _prev,
                child: SpringPop(
                  pulse: _prevPulse,
                  dx: -10,
                  scale: 0.12,
                  child: const Icon(CupertinoIcons.backward_fill,
                    color: Colors.white, size: 44),
                ),
              )),
              slot(_SpringButton(
                size: 90,
                label: _playing ? 'Pause' : 'Play',
                pressedScale: 0.9,
                onTap: player.togglePlay,
                child: _PlayGlyph(playing: _playing, size: 58),
              )),
              slot(_SpringButton(
                size: 78,
                label: 'Next track',
                onTap: _next,
                child: SpringPop(
                  pulse: _nextPulse,
                  dx: 10,
                  scale: 0.12,
                  child: const Icon(CupertinoIcons.forward_fill,
                    color: Colors.white, size: 44),
                ),
              )),
            ],
          ),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 320,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SpringButton(
              size: 78,
              label: 'Previous track',
              onTap: _prev,
              child: SpringPop(
                pulse: _prevPulse,
                dx: -10,
                scale: 0.12,
                child: const Icon(
                  CupertinoIcons.backward_fill,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
            const SizedBox(width: 30),
            _SpringButton(
              size: 90,
              label: _playing ? 'Pause' : 'Play',
              pressedScale: 0.9,
              onTap: player.togglePlay,
              child: _PlayGlyph(playing: _playing, size: 60),
            ),
            const SizedBox(width: 30),
            _SpringButton(
              size: 78,
              label: 'Next track',
              onTap: _next,
              child: SpringPop(
                pulse: _nextPulse,
                dx: 10,
                scale: 0.12,
                child: const Icon(
                  CupertinoIcons.forward_fill,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Studio FX · Lyrics · Queue (order and position unchanged).
  Widget _tools(bool lyricsOpen, {bool hasLyrics = true, double maxWidth = 260}) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(
          width: double.infinity,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: PlateButton(
                  size: 44,
                  onTap: () => showStudioFxSheet(context),
                  child: const Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 22,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: PlateButton(
                  size: 44,
                  active: _panel == _Panel.queue,
                  onTap: () => _togglePanel(_Panel.queue),
                  child: SpringPop(
                    trigger: _panel == _Panel.queue,
                    scale: 0.3,
                    child: const Icon(CupertinoIcons.list_bullet, size: 24),
                  ),
                ),
              ),
              if (!_isVideo)
                PlateButton(
                  size: 44,
                  active: lyricsOpen,
                  onTap: hasLyrics ? () => _togglePanel(_Panel.lyrics) : null,
                  child: Opacity(
                    opacity: hasLyrics ? 1.0 : 0.28,
                    child: SpringPop(
                      trigger: lyricsOpen,
                      scale: 0.3,
                      child: Icon(
                        lyricsOpen
                            ? CupertinoIcons.quote_bubble_fill
                            : CupertinoIcons.quote_bubble,
                        size: 22,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Spring button: press-down spring, glass halo, bouncy release       */
/* ------------------------------------------------------------------ */
class _SpringButton extends StatefulWidget {
  const _SpringButton({
    required this.onTap,
    required this.child,
    required this.size,
    required this.label,
    this.pressedScale = 0.84,
  });

  final VoidCallback onTap;
  final Widget child;
  final double size;
  final String label;
  final double pressedScale;

  @override
  State<_SpringButton> createState() => _SpringButtonState();
}

class _SpringButtonState extends State<_SpringButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (_reduceMotion) {
      _c.value = 1;
      return;
    }
    _c.springTo(1, spring: _kPressSpring, velocity: _c.velocity);
  }

  void _release() {
    if (_reduceMotion) {
      _c.value = 0;
      return;
    }
    _c.springTo(0, spring: _kReleaseSpring, velocity: _c.velocity);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _down,
          onTapUp: (_) => _release(),
          onTapCancel: _release,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: AnimatedBuilder(
            animation: _c,
            child: widget.child,
            builder: (_, child) {
              final v = _c.value;
              final s = 1 - (1 - widget.pressedScale) * v;
              final halo = v.clamp(0.0, 1.0) * 0.16;
              return SizedBox(
                width: widget.size,
                height: widget.size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.scale(
                      scale: s,
                      child: Container(
                        width: widget.size * 0.9,
                        height: widget.size * 0.9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: halo),
                        ),
                      ),
                    ),
                    Transform.scale(scale: s, child: child),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Play / pause glyph: cross-morph + spring bounce on every toggle     */
/* ------------------------------------------------------------------ */
class _PlayGlyph extends StatelessWidget {
  const _PlayGlyph({
    required this.playing,
    required this.size,
    this.color = Colors.white,
  });
  final bool playing;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SpringPop(
        trigger: playing,
        scale: 0.16,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (c, a) => ScaleTransition(
            scale: Tween<double>(begin: 0.5, end: 1).animate(a),
            child: FadeTransition(opacity: a, child: c),
          ),
          child: Icon(
            playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
            key: ValueKey(playing),
            color: color,
            size: size,
          ),
        ),
      ),
    );
  }
}

/// Renders either album artwork or, when [isVideo] is true and native ExoPlayer
/// has bound a video [SurfaceTexture], streams the live video frames on top
/// with seamless poster fallback until the first decoded frame arrives.
class _TrackMediaView extends StatelessWidget {
  const _TrackMediaView({
    required this.player,
    required this.coverUrl,
    required this.isVideo,
    this.videoFit = BoxFit.contain,
    this.isMini = false,
  });

  final PlayerState player;
  final String coverUrl;
  final bool isVideo;
  final BoxFit videoFit;
  final bool isMini;

  @override
  Widget build(BuildContext context) {
    if (!isVideo) {
      return CoverImage(coverUrl);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: const Color(0xFF000000),
          child: CoverImage(
            coverUrl,
            fit: isMini ? BoxFit.cover : BoxFit.contain,
          ),
        ),
        ValueListenableBuilder<int?>(
          valueListenable: player.videoTextureIdNotifier,
          builder: (_, textureId, _) {
            if (textureId == null) return const SizedBox.shrink();
            return ValueListenableBuilder<Size>(
              valueListenable: player.videoSizeNotifier,
              builder: (_, vSize, _) {
                if (vSize.width <= 0 || vSize.height <= 0) {
                  return const SizedBox.shrink();
                }
                if (isMini) {
                  return FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vSize.width,
                      height: vSize.height,
                      child: Texture(
                        key: ValueKey('mini_tex_$textureId'),
                        textureId: textureId,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  );
                }
                return ColoredBox(
                  color: const Color(0xFF000000),
                  child: FittedBox(
                    fit: videoFit,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vSize.width,
                      height: vSize.height,
                      child: Texture(
                        key: ValueKey('full_tex_$textureId'),
                        textureId: textureId,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Landscape volume bar: Apple Music style + seekbar-matched motion  */
/* ------------------------------------------------------------------ */
class _LandscapeVolumeSlider extends StatefulWidget {
  const _LandscapeVolumeSlider({
    required this.player,
    required this.activeColor,
    required this.trackColor,
  });

  final PlayerState player;
  final Color activeColor;
  final Color trackColor;

  @override
  State<_LandscapeVolumeSlider> createState() => _LandscapeVolumeSliderState();
}

class _LandscapeVolumeSliderState extends State<_LandscapeVolumeSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expandC = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    reverseDuration: const Duration(milliseconds: 220),
  );
  bool _isDragging = false;
  double _dragVol = 0.6;

  void _setDrag(bool active, {double? initialVol}) {
    if (active) {
      if (initialVol != null) _dragVol = initialVol;
      if (!_isDragging) {
        setState(() => _isDragging = true);
        _expandC.forward();
        try {
          HapticFeedback.selectionClick();
        } catch (_) {}
      }
    } else if (_isDragging) {
      setState(() => _isDragging = false);
      _expandC.reverse();
    }
  }

  void _stepBy(double delta) {
    final next = (widget.player.systemVolumeNotifier.value + delta).clamp(
      0.0,
      1.0,
    );
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
    widget.player.setSystemVolume(next);
  }

  @override
  void dispose() {
    _expandC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: widget.player.systemVolumeNotifier,
      builder: (_, sysVol, _) {
        final targetVol = (_isDragging ? _dragVol : sysVol).clamp(0.0, 1.0);
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetVol),
          duration: _isDragging
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          builder: (_, animVol, _) {
            return AnimatedBuilder(
              animation: _expandC,
              builder: (_, _) {
                final e = Curves.easeOutCubic.transform(_expandC.value);
                final trackH = lerpDouble(7.5, 11.5, e)!;
                final iconScale = 1.0 + 0.14 * e;
                final iconAlpha = lerpDouble(0.62, 0.95, e)!;
                final active =
                    Color.lerp(
                      widget.activeColor,
                      Colors.white.withValues(alpha: 0.94),
                      e,
                    ) ??
                    widget.activeColor;
                final track =
                    Color.lerp(
                      widget.trackColor,
                      Colors.white.withValues(alpha: 0.28),
                      e * 0.6,
                    ) ??
                    widget.trackColor;

                return SizedBox(
                  height: 28,
                  child: Row(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _stepBy(-0.10),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              animVol <= 0.01
                                  ? CupertinoIcons.speaker_slash_fill
                                  : CupertinoIcons.speaker_1_fill,
                              size: 16,
                              color: Colors.white.withValues(alpha: iconAlpha),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, constraints) {
                            final trackW = math.max(1.0, constraints.maxWidth);
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                _dragVol = v;
                                _expandC.forward().then((_) {
                                  if (mounted && !_isDragging) {
                                    _expandC.reverse();
                                  }
                                });
                                try {
                                  HapticFeedback.selectionClick();
                                } catch (_) {}
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragStart: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                _setDrag(true, initialVol: v);
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragUpdate: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                setState(() => _dragVol = v);
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragEnd: (_) {
                                widget.player.setSystemVolume(_dragVol);
                                _setDrag(false);
                              },
                              onHorizontalDragCancel: () => _setDrag(false),
                              child: Container(
                                height: 28,
                                alignment: Alignment.center,
                                child: Stack(
                                  alignment: Alignment.centerLeft,
                                  clipBehavior: Clip.none,
                                  children: [
                                    CustomPaint(
                                      size: Size(trackW, trackH),
                                      painter: _VolumeTrackPainter(
                                        progress: animVol,
                                        trackColor: track,
                                        activeColor: active,
                                      ),
                                    ),
                                    if (e > 0.05)
                                      Positioned(
                                        left: ((trackW - 14) * animVol).clamp(
                                          0.0,
                                          math.max(0.0, trackW - 14),
                                        ),
                                        child: Opacity(
                                          opacity: e,
                                          child: Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(
                                                alpha: 0.96,
                                              ),
                                              shape: BoxShape.circle,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.35),
                                                  blurRadius: 6,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _stepBy(0.10),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              CupertinoIcons.speaker_3_fill,
                              size: 18,
                              color: Colors.white.withValues(alpha: iconAlpha),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _VolumeTrackPainter extends CustomPainter {
  const _VolumeTrackPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final radius = Radius.circular(size.height / 2);
    final trackRRect = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(
      trackRRect,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    if (progress > 0) {
      final activeW = (size.width * progress).clamp(0.0, size.width);
      if (activeW > 0) {
        final effectiveW = math.max(activeW, size.height);
        final activeRRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, effectiveW, size.height),
          radius,
        );
        canvas.save();
        canvas.clipRRect(trackRRect);
        canvas.drawRRect(
          activeRRect,
          Paint()
            ..color = activeColor
            ..style = PaintingStyle.fill
            ..isAntiAlias = true,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_VolumeTrackPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}

/* ------------------------------------------------------------------ */
/*  [ ] fullscreen brackets (expand) / inward brackets (collapse)       */
/* ------------------------------------------------------------------ */
class _BracketIcon extends StatelessWidget {
  const _BracketIcon({
    this.size = 18,
    this.color = Colors.white,
    this.collapse = false,
  });
  final double size;
  final Color color;
  final bool collapse;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _BracketPainter(color, collapse)),
  );
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter(this.color, this.collapse);
  final Color color;
  final bool collapse;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final sw = w * 0.11;
    final p = sw / 2;
    final len = w * 0.34;
    final q = w * 0.30;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final path = Path();
    for (final sx in const [1.0, -1.0]) {
      for (final sy in const [1.0, -1.0]) {
        final ox = sx > 0 ? 0.0 : w;
        final oy = sy > 0 ? 0.0 : s.height;
        double x(double v) => ox + sx * v;
        double y(double v) => oy + sy * v;
        if (!collapse) {
          path
            ..moveTo(x(p), y(p + len))
            ..lineTo(x(p), y(p))
            ..lineTo(x(p + len), y(p));
        } else {
          path
            ..moveTo(x(p), y(q))
            ..lineTo(x(q), y(q))
            ..lineTo(x(q), y(p));
        }
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BracketPainter o) =>
      o.color != color || o.collapse != collapse;
}

/* ------------------------------------------------------------------ */
/*  ±10s button: the arrow kicks round with a spring + a ripple ring    */
/* ------------------------------------------------------------------ */
class _SkipSpinButton extends StatefulWidget {
  const _SkipSpinButton({
    required this.forward,
    required this.pulse,
    required this.onTap,
    required this.label,
    required this.child,
    this.size = 72,
  });
  final bool forward;
  final Listenable pulse;
  final VoidCallback onTap;
  final String label;
  final Widget child; // the dark disc + glyph
  final double size;

  @override
  State<_SkipSpinButton> createState() => _SkipSpinButtonState();
}

class _SkipSpinButtonState extends State<_SkipSpinButton>
    with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  @override
  void initState() {
    super.initState();
    widget.pulse.addListener(_kick);
  }

  @override
  void didUpdateWidget(covariant _SkipSpinButton old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse) {
      old.pulse.removeListener(_kick);
      widget.pulse.addListener(_kick);
    }
  }

  @override
  void dispose() {
    widget.pulse.removeListener(_kick);
    _spin.dispose();
    _ring.dispose();
    super.dispose();
  }

  void _kick() {
    if (!mounted) return;
    _spin.value = 0;
    _spin.animateWith(SpringSimulation(_kSkipSpring, 0, 0, 22));
    _ring.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return _SpringButton(
      size: s,
      label: widget.label,
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _ring]),
        child: widget.child,
        builder: (_, c) {
          final v = _spin.value;
          final ring = Curves.easeOutCubic.transform(_ring.value);
          final ringA = _ring.isAnimating ? (1 - ring) * 0.4 : 0.0;
          final d = s * (0.9 + 0.45 * ring);
          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (ringA > 0.01)
                Container(
                  width: d,
                  height: d,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: ringA),
                      width: 2,
                    ),
                  ),
                ),
              Transform.rotate(
                angle: (widget.forward ? 1 : -1) * 0.9 * v,
                child: Transform.scale(
                  scale: 1 + 0.1 * v.clamp(-0.3, 1.0),
                  child: c,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Double-tap skip flash ("20 seconds" accumulates while tapping)      */
/* ------------------------------------------------------------------ */
class _SkipFlash {
  const _SkipFlash(this.side, this.secs, this.tick);
  final int side; // -1 left, 1 right
  final int secs;
  final int tick;
}

class _SkipFlashLayer extends StatefulWidget {
  const _SkipFlashLayer({required this.flash});
  final ValueListenable<_SkipFlash?> flash;

  @override
  State<_SkipFlashLayer> createState() => _SkipFlashLayerState();
}

class _SkipFlashLayerState extends State<_SkipFlashLayer>
    with TickerProviderStateMixin {
  late final AnimationController _pop = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  Timer? _hold;
  _SkipFlash? _cur;

  @override
  void initState() {
    super.initState();
    widget.flash.addListener(_on);
  }

  @override
  void dispose() {
    widget.flash.removeListener(_on);
    _hold?.cancel();
    _pop.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _on() {
    final f = widget.flash.value;
    if (f == null || !mounted) return;
    _hold?.cancel();
    setState(() => _cur = f);
    _fade.value = 0; // visible
    _pop.value = 0;
    _pop.animateWith(SpringSimulation(_kSkipSpring, 0, 0, 14));
    _hold = Timer(const Duration(milliseconds: 650), () {
      if (mounted) _fade.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _cur;
    if (f == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: Listenable.merge([_pop, _fade]),
      builder: (_, _) {
        final a = (1 - _fade.value).clamp(0.0, 1.0).toDouble();
        if (a < 0.01) return const SizedBox.shrink();
        final k = _pop.value.clamp(-0.3, 1.0).toDouble();
        final disc = Transform.scale(
          scale: 0.9 + 0.22 * k,
          child: Opacity(
            opacity: a,
            child: Container(
              width: 150,
              height: 150,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    f.side < 0
                        ? CupertinoIcons.backward_fill
                        : CupertinoIcons.forward_fill,
                    color: Colors.white,
                    size: 30,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${f.secs} seconds',
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return Row(
          children: [
            Expanded(
              child: Center(child: f.side < 0 ? disc : const SizedBox.shrink()),
            ),
            Expanded(
              child: Center(child: f.side > 0 ? disc : const SizedBox.shrink()),
            ),
          ],
        );
      },
    );
  }
}

class _ExplicitTrackBadge extends StatelessWidget {
  const _ExplicitTrackBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(3),
      ),
      child: const Text(
        'E',
        style: TextStyle(
          fontFamily: 'SF Pro',
          fontSize: 9.5,
          height: 1.0,
          fontWeight: FontWeight.w800,
          color: Colors.black,
        ),
      ),
    );
  }
}
```

