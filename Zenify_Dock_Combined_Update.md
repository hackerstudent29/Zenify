# Zenify dock update from fixed glass

This single patch includes the editable glass presets, the shared glass for the Zenify logo, dock, mini-player and top buttons, the Rose or Blue press halo, and the latest Home, Offline and Library symbols and dock sizing.

Apply this once on top of the **fixed-glass Music Glass version**. It includes every dock change from the editable-glass update through the latest symbols update.

Save this Markdown next to `mobile/`. From the directory containing both, run:

```bash
python - <<'PYTHON'
from pathlib import Path
import re
import subprocess

document = Path("Zenify_Dock_Combined_Update.md").read_bytes()
patch = b"".join(re.findall(rb"^```diff\r?\n(.*?)^```", document, re.M | re.S))
assert patch.count(b"diff --git ") == 6
for args in (["--check"], []):
    subprocess.run(["git", "-c", "core.whitespace=cr-at-eol", "apply", *args, "-"], input=patch, check=True)
PYTHON
```

The combined patch was verified against the fixed-glass baseline. Flutter compilation and on-device visuals remain unverified.

## `mobile/lib/design_system/widgets/apple_glass.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/apple_glass.dart b/mobile/lib/design_system/widgets/apple_glass.dart
index 4d8a2bf..edfd08f 100644
--- a/mobile/lib/design_system/widgets/apple_glass.dart
+++ b/mobile/lib/design_system/widgets/apple_glass.dart
@@ -69,4 +69,16 @@ class LiquidGlassConfig {
   }
 
+  factory LiquidGlassConfig.musicFrost() => LiquidGlassConfig()
+    ..applyStyle(.12)
+    ..tone = GlassTone.dark
+    ..blur = 18
+    ..opacity = .59
+    ..saturation = 1.12
+    ..refraction = 0
+    ..rim = .32
+    ..depth = .10;
+
+  bool get isMusicFrost => sameMaterial(LiquidGlassConfig.musicFrost());
+
   /// Moves the whole look along frosted → liquid.
   void applyStyle(double v) {
@@ -105,4 +117,6 @@ class LiquidGlassConfig {
   String get materialName => isSolid
       ? 'Solid ${GlassSolids.ids[solidId]?.$1 ?? 'Black'}'
+      : isMusicFrost
+      ? 'Music Frost'
       : style < .30
       ? 'Frosted'
@@ -190,5 +204,4 @@ class LiquidGlassController extends ChangeNotifier {
   static const _dockAccentKey = 'zenify_music_dock_accent';
   final ValueNotifier<bool> musicDock = ValueNotifier(false);
-  Color get chromeForeground => musicDock.value ? Colors.white : c.foreground;
   final ValueNotifier<MusicDockAccent> musicDockAccent =
       ValueNotifier(MusicDockAccent.rose);
@@ -300,6 +313,10 @@ class LiquidGlassController extends ChangeNotifier {
 
   void preset(String id) {
-    final n = LiquidGlassConfig();
+    final n = id == 'music_frost'
+        ? LiquidGlassConfig.musicFrost()
+        : LiquidGlassConfig();
     switch (id) {
+      case 'music_frost':
+        break;
       case 'frosted':
         n.applyStyle(.12);
@@ -369,33 +386,4 @@ abstract final class MusicChromeMetrics {
 }
 
-class _MusicChromeSurface extends StatelessWidget {
-  const _MusicChromeSurface({required this.radius, required this.child});
-
-  final BorderRadius radius;
-  final Widget child;
-
-  @override
-  Widget build(BuildContext context) {
-    final glass = SettingsState.instance.glassEffects;
-    final surface = DecoratedBox(
-      decoration: BoxDecoration(
-        color: glass ? const Color(0xCC29292C) : const Color(0xFF222224),
-        borderRadius: radius,
-        border: Border.all(color: const Color(0x1AFFFFFF), width: .7),
-      ),
-      child: child,
-    );
-    return ClipRRect(
-      borderRadius: radius,
-      child: glass
-          ? BackdropFilter(
-              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
-              child: surface,
-            )
-          : surface,
-    );
-  }
-}
-
 class LiquidGlass extends StatefulWidget {
   const LiquidGlass({
@@ -409,5 +397,4 @@ class LiquidGlass extends StatefulWidget {
     this.onTap,
     this.interactive = true,
-    this.musicChrome = false,
   });
 
@@ -420,5 +407,4 @@ class LiquidGlass extends StatefulWidget {
   final VoidCallback? onTap;
   final bool interactive;
-  final bool musicChrome;
 
   @override
@@ -459,5 +445,4 @@ class _LiquidGlassState extends State<LiquidGlass>
       listenable: Listenable.merge([
         if (widget.config == null) LiquidGlassController.instance,
-        if (widget.musicChrome) LiquidGlassController.instance.musicDock,
         SettingsState.instance,
       ]),
@@ -473,7 +458,5 @@ class _LiquidGlassState extends State<LiquidGlass>
 
         Widget body;
-        if (widget.musicChrome && LiquidGlassController.instance.musicDock.value) {
-          body = _MusicChromeSurface(radius: br, child: widget.child);
-        } else if (c.isSolid) {
+        if (c.isSolid) {
           body = CustomPaint(
             painter: widget.shadow ? _ShadowPainter(c, br) : null,
@@ -764,5 +747,4 @@ class AppleGlass extends StatelessWidget {
     this.overrideSpecularRim,
     this.interactive = false,
-    this.musicChrome = false,
     this.onTap,
   });
@@ -779,5 +761,4 @@ class AppleGlass extends StatelessWidget {
   final bool? overrideSpecularRim;
   final bool interactive;
-  final bool musicChrome;
   final VoidCallback? onTap;
 
@@ -816,5 +797,4 @@ class AppleGlass extends StatelessWidget {
           shadow: shadow,
           interactive: interactive,
-          musicChrome: musicChrome,
           onTap: onTap,
           child: child ?? const SizedBox.shrink(),
```

## `mobile/lib/design_system/widgets/dynamic_island_header.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/dynamic_island_header.dart b/mobile/lib/design_system/widgets/dynamic_island_header.dart
index bc8fac4..178f3c0 100644
--- a/mobile/lib/design_system/widgets/dynamic_island_header.dart
+++ b/mobile/lib/design_system/widgets/dynamic_island_header.dart
@@ -729,5 +729,4 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
                     dimension: h,
                     child: AppleGlass(
-                      musicChrome: true,
                       borderRadius: BorderRadius.circular(h / 2),
                       shadow: false,
@@ -770,5 +769,4 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: IgnorePointer(
               child: AppleGlass(
-                musicChrome: true,
                 borderRadius: BorderRadius.circular(h / 2),
                 child: const SizedBox.expand(),
@@ -784,5 +782,4 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: IgnorePointer(
               child: AppleGlass(
-                musicChrome: true,
                 borderRadius: BorderRadius.circular(h / 2),
                 child: const SizedBox.expand(),
@@ -844,18 +841,16 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
         },
         child: widget.brandedRoot
-            ? Container(
-                height: pillH,
-                padding: EdgeInsets.symmetric(
-                  horizontal: rootPageUnit(context, 12),
-                ),
-                decoration: BoxDecoration(
-                  color: const Color(0xE60B0B0D),
-                  borderRadius: BorderRadius.circular(pillH / 2),
-                  border: Border.all(
-                    color: Colors.white.withValues(alpha: 0.12),
-                    width: 0.75,
+            ? AppleGlass(
+                borderRadius: BorderRadius.circular(pillH / 2),
+                shadow: false,
+                child: SizedBox(
+                  height: pillH,
+                  child: Padding(
+                    padding: EdgeInsets.symmetric(
+                      horizontal: rootPageUnit(context, 12),
+                    ),
+                    child: Center(widthFactor: 1, child: logo),
                   ),
                 ),
-                child: Center(widthFactor: 1, child: logo),
               )
             : SizedBox(
@@ -888,5 +883,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
           child: Icon(
             widget.backIcon,
-            color: LiquidGlassController.instance.chromeForeground,
+            color: LiquidGlassController.instance.c.foreground,
             size: widget.backIconSize,
           ),
@@ -913,5 +908,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: Icon(
               CupertinoIcons.ellipsis_vertical,
-              color: LiquidGlassController.instance.chromeForeground,
+              color: LiquidGlassController.instance.c.foreground,
               size: 20,
             ),
@@ -999,5 +994,4 @@ class DynamicIslandActionButton extends StatelessWidget {
       },
       child: AppleGlass(
-        musicChrome: true,
         borderRadius: BorderRadius.circular(size / 2),
         child: SizedBox(
@@ -1005,9 +999,9 @@ class DynamicIslandActionButton extends StatelessWidget {
           height: size,
           child: Center(
-            child: ValueListenableBuilder<bool>(
-              valueListenable: LiquidGlassController.instance.musicDock,
-              builder: (_, _, _) => Icon(
+            child: ListenableBuilder(
+              listenable: LiquidGlassController.instance,
+              builder: (_, _) => Icon(
                 icon,
-                color: LiquidGlassController.instance.chromeForeground,
+                color: LiquidGlassController.instance.c.foreground,
                 size: iconSize,
               ),
```

## `mobile/lib/design_system/widgets/media_action_surface.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/media_action_surface.dart b/mobile/lib/design_system/widgets/media_action_surface.dart
index a243a6d..00c7828 100644
--- a/mobile/lib/design_system/widgets/media_action_surface.dart
+++ b/mobile/lib/design_system/widgets/media_action_surface.dart
@@ -42,11 +42,8 @@ class MediaHeaderActions extends StatelessWidget {
   @override
   Widget build(BuildContext context) => ListenableBuilder(
-    listenable: Listenable.merge([
-      LiquidGlassController.instance,
-      LiquidGlassController.instance.musicDock,
-    ]),
+    listenable: LiquidGlassController.instance,
     builder: (context, _) {
       Widget button(IconData icon, String label, VoidCallback tap) {
-        final fg = LiquidGlassController.instance.chromeForeground;
+        final fg = LiquidGlassController.instance.c.foreground;
         final body = SizedBox(width: diameter, height: diameter,
           child: Center(child: Icon(icon, size: glyphSize, color: fg)));
@@ -55,5 +52,4 @@ class MediaHeaderActions extends StatelessWidget {
             child: AppleGlass(
               borderRadius: BorderRadius.circular(diameter / 2),
-              musicChrome: true,
               shadow: false,
               child: body,
```

## `mobile/lib/design_system/widgets/reference_music_dock.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/reference_music_dock.dart b/mobile/lib/design_system/widgets/reference_music_dock.dart
index 153403b..2f289f4 100644
--- a/mobile/lib/design_system/widgets/reference_music_dock.dart
+++ b/mobile/lib/design_system/widgets/reference_music_dock.dart
@@ -1,2 +1,4 @@
+import 'dart:async';
+
 import 'package:flutter/cupertino.dart' show CupertinoIcons;
 import 'package:flutter/material.dart';
@@ -19,22 +21,23 @@ class ReferenceMusicDock extends StatelessWidget {
   final ValueChanged<int> onSelect;
 
-  static const _destinations = [
-    (label: 'Home', icon: CupertinoIcons.house_fill),
-    (label: 'Offline', icon: CupertinoIcons.arrow_down_circle_fill),
-    (label: 'Library', icon: CupertinoIcons.music_albums_fill),
-    (label: 'Search', icon: CupertinoIcons.search),
-  ];
-
   @override
   Widget build(BuildContext context) => SizedBox(
     height: height,
     child: AppleGlass(
-      musicChrome: true,
       interactive: false,
       shadow: false,
       borderRadius: BorderRadius.circular(height / 2),
-      child: ValueListenableBuilder<MusicDockAccent>(
-        valueListenable: LiquidGlassController.instance.musicDockAccent,
-        builder: (context, accent, _) {
+      child: ListenableBuilder(
+        listenable: Listenable.merge([
+          LiquidGlassController.instance,
+          LiquidGlassController.instance.musicDockAccent,
+          SettingsState.instance,
+        ]),
+        builder: (context, _) {
+          final glass = LiquidGlassController.instance;
+          final accent = glass.musicDockAccent.value.color;
+          final selectedColour = glass.c.lightSurface
+              ? Color.lerp(accent, Colors.black, .30)!
+              : accent;
           final reduce = SettingsState.instance.reduceMotion ||
               MediaQuery.disableAnimationsOf(context);
@@ -43,17 +46,20 @@ class ReferenceMusicDock extends StatelessWidget {
             child: Row(
               children: [
-                for (var i = 0; i < _destinations.length; i++)
+                for (final destination in _DockDestination.values)
                   Expanded(
                     child: _MusicDockTab(
-                      label: _destinations[i].label,
-                      icon: _destinations[i].icon,
-                      accent: accent.color,
-                      selected: i == index,
+                      destination: destination,
+                      dockHeight: height,
+                      accent: selectedColour,
+                      foreground: glass.c.foreground,
+                      selected: destination.index == index,
                       duration: reduce
                           ? Duration.zero
                           : const Duration(milliseconds: 135),
                       onTap: () {
-                        if (i != index) HapticFeedback.selectionClick();
-                        onSelect(i);
+                        if (destination.index != index) {
+                          HapticFeedback.selectionClick();
+                        }
+                        onSelect(destination.index);
                       },
                     ),
@@ -68,9 +74,20 @@ class ReferenceMusicDock extends StatelessWidget {
 }
 
-class _MusicDockTab extends StatelessWidget {
+enum _DockDestination {
+  home('Home'),
+  offline('Offline'),
+  library('Library'),
+  search('Search');
+
+  const _DockDestination(this.label);
+  final String label;
+}
+
+class _MusicDockTab extends StatefulWidget {
   const _MusicDockTab({
-    required this.label,
-    required this.icon,
+    required this.destination,
+    required this.dockHeight,
     required this.accent,
+    required this.foreground,
     required this.selected,
     required this.duration,
@@ -78,18 +95,54 @@ class _MusicDockTab extends StatelessWidget {
   });
 
-  final String label;
-  final IconData icon;
+  final _DockDestination destination;
+  final double dockHeight;
   final Color accent;
+  final Color foreground;
   final bool selected;
   final Duration duration;
   final VoidCallback onTap;
 
+  @override
+  State<_MusicDockTab> createState() => _MusicDockTabState();
+}
+
+class _MusicDockTabState extends State<_MusicDockTab> {
+  bool _pressed = false;
+  Timer? _tapHold;
+
+  void _highlight(bool pressed) {
+    _tapHold?.cancel();
+    if (_pressed != pressed) setState(() => _pressed = pressed);
+  }
+
+  void _activate() {
+    // Let a fast tap show the halo for at least a few frames.
+    _highlight(true);
+    _tapHold = Timer(const Duration(milliseconds: 90), () {
+      if (mounted) _highlight(false);
+    });
+    widget.onTap();
+  }
+
+  @override
+  void dispose() {
+    _tapHold?.cancel();
+    super.dispose();
+  }
+
   @override
   Widget build(BuildContext context) {
-    final target = selected ? accent : const Color(0xFFF7F7F8);
+    final target = widget.selected ? widget.accent : widget.foreground;
     final radius = BorderRadius.circular(22);
+    final iconSize = (widget.dockHeight * .418).clamp(20.0, 26.0).toDouble();
+    final labelSize = (widget.dockHeight * .20).clamp(10.0, 12.0).toDouble();
+    final labelGap = (widget.dockHeight * .064).clamp(2.5, 4.0).toDouble();
+    final glowDuration = widget.duration == Duration.zero
+        ? Duration.zero
+        : Duration(milliseconds: _pressed ? 60 : 190);
+
     return Semantics(
       button: true,
-      selected: selected,
+      selected: widget.selected,
       child: Material(
         type: MaterialType.transparency,
@@ -97,31 +150,72 @@ class _MusicDockTab extends StatelessWidget {
           borderRadius: radius,
           splashFactory: NoSplash.splashFactory,
-          highlightColor: accent.withValues(alpha: .12),
-          focusColor: accent.withValues(alpha: .15),
-          onTap: onTap,
-          child: TweenAnimationBuilder<Color?>(
-            tween: ColorTween(end: target),
-            duration: duration,
-            builder: (_, color, _) => Column(
-              mainAxisAlignment: MainAxisAlignment.center,
-              children: [
-                Icon(icon, size: 23, color: color),
-                const SizedBox(height: 2),
-                Flexible(
-                  child: Text(
-                    label,
-                    maxLines: 1,
-                    overflow: TextOverflow.ellipsis,
-                    style: TextStyle(
-                      fontFamily: 'SF Pro',
-                      fontSize: 11.5,
-                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
-                      height: 1.1,
-                      color: color,
+          highlightColor: Colors.transparent,
+          focusColor: widget.accent.withValues(alpha: .15),
+          onHighlightChanged: _highlight,
+          onTap: _activate,
+          child: Stack(
+            fit: StackFit.expand,
+            children: [
+              Positioned.fill(
+                left: 4,
+                right: 4,
+                child: IgnorePointer(
+                  child: AnimatedOpacity(
+                    opacity: _pressed ? 1 : 0,
+                    duration: glowDuration,
+                    curve: Curves.easeOut,
+                    child: DecoratedBox(
+                      decoration: BoxDecoration(
+                        borderRadius: radius,
+                        border: Border.all(
+                          color: widget.accent.withValues(alpha: .28),
+                          width: .75,
+                        ),
+                        gradient: RadialGradient(
+                          radius: .68,
+                          colors: [
+                            widget.accent.withValues(alpha: .27),
+                            widget.accent.withValues(alpha: .11),
+                            widget.accent.withValues(alpha: .035),
+                          ],
+                          stops: const [0, .63, 1],
+                        ),
+                      ),
                     ),
                   ),
                 ),
-              ],
-            ),
+              ),
+              TweenAnimationBuilder<Color?>(
+                tween: ColorTween(end: target),
+                duration: widget.duration,
+                builder: (_, color, _) => Column(
+                  mainAxisAlignment: MainAxisAlignment.center,
+                  children: [
+                    _DockSymbol(
+                      destination: widget.destination,
+                      extent: iconSize,
+                      color: color ?? target,
+                    ),
+                    SizedBox(height: labelGap),
+                    Flexible(
+                      child: Text(
+                        widget.destination.label,
+                        maxLines: 1,
+                        overflow: TextOverflow.ellipsis,
+                        style: TextStyle(
+                          fontFamily: 'SF Pro',
+                          fontSize: labelSize,
+                          fontWeight: widget.selected
+                              ? FontWeight.w700
+                              : FontWeight.w500,
+                          height: 1.1,
+                          color: color,
+                        ),
+                      ),
+                    ),
+                  ],
+                ),
+              ),
+            ],
           ),
         ),
@@ -130,2 +224,128 @@ class _MusicDockTab extends StatelessWidget {
   }
 }
+
+/// The three primary destinations share a rounded, 24-unit symbol grid.
+class _DockSymbol extends StatelessWidget {
+  const _DockSymbol({
+    required this.destination,
+    required this.extent,
+    required this.color,
+  });
+
+  final _DockDestination destination;
+  final double extent;
+  final Color color;
+
+  @override
+  Widget build(BuildContext context) => SizedBox.square(
+    dimension: extent,
+    child: destination == _DockDestination.search
+        ? Icon(CupertinoIcons.search, size: extent * .91, color: color)
+        : CustomPaint(painter: _DockSymbolPainter(destination, color)),
+  );
+}
+
+class _DockSymbolPainter extends CustomPainter {
+  const _DockSymbolPainter(this.destination, this.color);
+
+  final _DockDestination destination;
+  final Color color;
+
+  @override
+  void paint(Canvas canvas, Size size) {
+    canvas.save();
+    canvas.scale(size.width / 24, size.height / 24);
+    final fill = Paint()..color = color;
+    final stroke = Paint()
+      ..color = color
+      ..strokeWidth = 1.9
+      ..strokeCap = StrokeCap.round
+      ..strokeJoin = StrokeJoin.round
+      ..style = PaintingStyle.stroke;
+    switch (destination) {
+      case _DockDestination.home:
+        final house = Path()
+          ..moveTo(2.8, 10.1)
+          ..lineTo(10.55, 3.15)
+          ..quadraticBezierTo(12, 1.9, 13.45, 3.15)
+          ..lineTo(21.2, 10.1)
+          ..quadraticBezierTo(22, 10.8, 22, 11.9)
+          ..lineTo(22, 20)
+          ..quadraticBezierTo(22, 21.8, 20.2, 21.8)
+          ..lineTo(14.9, 21.8)
+          ..lineTo(14.9, 16.25)
+          ..quadraticBezierTo(14.9, 15.1, 13.75, 15.1)
+          ..lineTo(10.25, 15.1)
+          ..quadraticBezierTo(9.1, 15.1, 9.1, 16.25)
+          ..lineTo(9.1, 21.8)
+          ..lineTo(3.8, 21.8)
+          ..quadraticBezierTo(2, 21.8, 2, 20)
+          ..lineTo(2, 11.9)
+          ..quadraticBezierTo(2, 10.8, 2.8, 10.1)
+          ..close();
+        canvas.drawPath(house, fill);
+        break;
+      case _DockDestination.offline:
+        canvas.drawPath(
+          Path()
+            ..moveTo(12, 2.5)
+            ..lineTo(12, 13.5)
+            ..moveTo(7.8, 9.5)
+            ..lineTo(12, 13.7)
+            ..lineTo(16.2, 9.5),
+          stroke,
+        );
+        canvas.drawPath(
+          Path()
+            ..moveTo(6.5, 13.5)
+            ..lineTo(4.6, 13.5)
+            ..lineTo(2.4, 17.4)
+            ..lineTo(2.4, 19.8)
+            ..quadraticBezierTo(2.4, 21.6, 4.2, 21.6)
+            ..lineTo(19.8, 21.6)
+            ..quadraticBezierTo(21.6, 21.6, 21.6, 19.8)
+            ..lineTo(21.6, 17.4)
+            ..lineTo(19.4, 13.5)
+            ..lineTo(17.5, 13.5)
+            ..moveTo(2.6, 17.4)
+            ..lineTo(8.8, 17.4)
+            ..quadraticBezierTo(9.9, 19.05, 12, 19.05)
+            ..quadraticBezierTo(14.1, 19.05, 15.2, 17.4)
+            ..lineTo(21.4, 17.4),
+          stroke,
+        );
+        break;
+      case _DockDestination.library:
+        for (final (left, top, right) in [(7.5, 2.0, 16.5), (6.0, 4.4, 18.0)]) {
+          canvas.drawRRect(
+            RRect.fromLTRBR(left, top, right, top + 1.35, const Radius.circular(.65)),
+            fill,
+          );
+        }
+        final card = Path()
+          ..addRRect(RRect.fromLTRBR(4, 7, 20, 22, const Radius.circular(3)));
+        final note = Path()
+          ..addOval(const Rect.fromLTWH(7.0, 15.95, 4.55, 3.45))
+          ..addOval(const Rect.fromLTWH(12.65, 14.85, 4.4, 3.45))
+          ..addPolygon(const [
+            Offset(10.1, 17.55),
+            Offset(10.1, 11.25),
+            Offset(17.02, 9.65),
+            Offset(17.02, 16.45),
+            Offset(15.65, 16.45),
+            Offset(15.65, 12.1),
+            Offset(11.5, 13.05),
+            Offset(11.5, 17.55),
+          ], true);
+        canvas.drawPath(Path.combine(PathOperation.difference, card, note), fill);
+        break;
+      case _DockDestination.search:
+        break;
+    }
+    canvas.restore();
+  }
+
+  @override
+  bool shouldRepaint(covariant _DockSymbolPainter oldDelegate) =>
+      oldDelegate.destination != destination || oldDelegate.color != color;
+}
```

## `mobile/lib/views/player/player_shell.dart`

```diff
diff --git a/mobile/lib/views/player/player_shell.dart b/mobile/lib/views/player/player_shell.dart
index d5c100f..36a4111 100644
--- a/mobile/lib/views/player/player_shell.dart
+++ b/mobile/lib/views/player/player_shell.dart
@@ -2548,12 +2548,8 @@ class PlayerShellState extends State<PlayerShell>
       child: AppleGlass(
         borderRadius: BorderRadius.circular(g.h / 2),
-        musicChrome: true,
         child: ListenableBuilder(
-          listenable: Listenable.merge([
-            LiquidGlassController.instance,
-            LiquidGlassController.instance.musicDock,
-          ]),
+          listenable: LiquidGlassController.instance,
           builder: (context, _) {
-            final fg = LiquidGlassController.instance.chromeForeground;
+            final fg = LiquidGlassController.instance.c.foreground;
             return Padding(
               // Balanced left inset for the capsule curve, perfectly aligned with artRect
```

## `mobile/lib/views/settings/glass_customizer_screen.dart`

```diff
diff --git a/mobile/lib/views/settings/glass_customizer_screen.dart b/mobile/lib/views/settings/glass_customizer_screen.dart
index 413c91d..60decba 100644
--- a/mobile/lib/views/settings/glass_customizer_screen.dart
+++ b/mobile/lib/views/settings/glass_customizer_screen.dart
@@ -91,4 +91,15 @@ class DockAppearanceChoices extends StatelessWidget {
           ),
           if (music) ...[
+            const SizedBox(height: 16),
+            const Text(
+              'Shared glass preset',
+              style: TextStyle(
+                color: Colors.white70,
+                fontSize: 13,
+                fontWeight: FontWeight.w600,
+              ),
+            ),
+            const SizedBox(height: 8),
+            const _GlassMaterialChoices(),
             const SizedBox(height: 16),
             const Text(
@@ -192,60 +203,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                       ),
                       _heading('Material'),
-                      _Group(
-                        children: [
-                          _ChoiceRow(
-                            title: 'Liquid Glass',
-                            subtitle:
-                                'Clear transmission and spatial refraction',
-                            selected: !c.isSolid && c.style >= .70,
-                            leading: const Icon(
-                              Icons.water_drop_outlined,
-                              color: Colors.white70,
-                            ),
-                            onTap: () {
-                              _settings.setGlassEffects(true);
-                              _ctl.preset('liquid');
-                            },
-                          ),
-                          _ChoiceRow(
-                            title: 'Soft Glass',
-                            subtitle: 'Balanced diffusion and contrast',
-                            selected:
-                                !c.isSolid && c.style >= .30 && c.style < .70,
-                            leading: const Icon(
-                              Icons.tonality_rounded,
-                              color: Colors.white70,
-                            ),
-                            onTap: () {
-                              _settings.setGlassEffects(true);
-                              _ctl.preset('soft');
-                            },
-                          ),
-                          _ChoiceRow(
-                            title: 'Frosted',
-                            subtitle: 'More privacy and less visible detail',
-                            selected: !c.isSolid && c.style < .30,
-                            leading: const Icon(
-                              Icons.ac_unit_rounded,
-                              color: Colors.white70,
-                            ),
-                            onTap: () {
-                              _settings.setGlassEffects(true);
-                              _ctl.preset('frosted');
-                            },
-                          ),
-                          _ChoiceRow(
-                            title: 'Solid',
-                            subtitle: 'No backdrop filter',
-                            selected: c.isSolid,
-                            leading: const Icon(
-                              CupertinoIcons.square_fill,
-                              color: Colors.white70,
-                            ),
-                            onTap: () =>
-                                _ctl.edit((v) => v.mode = GlassMode.solid),
-                          ),
-                        ],
-                      ),
+                      const _GlassMaterialChoices(),
                       if (c.isSolid) ...[
                         _heading('Colour'),
@@ -676,5 +632,4 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                 top: 8,
                 child: AppleGlass(
-                  musicChrome: true,
                   borderRadius: BorderRadius.circular(24),
                   child: Padding(
@@ -688,5 +643,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                           CupertinoIcons.waveform,
                           size: 20,
-                          color: _ctl.chromeForeground,
+                          color: c.foreground,
                         ),
                         const SizedBox(width: 10),
@@ -695,10 +650,10 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                             'Preview',
                             style: TextStyle(
-                              color: _ctl.chromeForeground,
+                              color: c.foreground,
                               fontWeight: FontWeight.w600,
                             ),
                           ),
                         ),
-                        Icon(CupertinoIcons.ellipsis, color: _ctl.chromeForeground),
+                        Icon(CupertinoIcons.ellipsis, color: c.foreground),
                       ],
                     ),
@@ -711,5 +666,4 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
               bottom: _ctl.musicDock.value ? 73 : 10 + 62 * progress,
               child: AppleGlass(
-                musicChrome: true,
                 borderRadius: BorderRadius.circular(28),
                 child: SizedBox(
@@ -745,5 +699,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 overflow: TextOverflow.ellipsis,
                                 style: TextStyle(
-                                  color: _ctl.chromeForeground,
+                                  color: c.foreground,
                                   fontSize: 13,
                                   fontWeight: FontWeight.w600,
@@ -755,5 +709,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 overflow: TextOverflow.ellipsis,
                                 style: TextStyle(
-                                  color: _ctl.chromeForeground.withValues(alpha: .65),
+                                  color: c.foreground.withValues(alpha: .65),
                                   fontSize: 11,
                                 ),
@@ -770,5 +724,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 ? CupertinoIcons.pause_fill
                                 : CupertinoIcons.play_fill,
-                            color: _ctl.chromeForeground,
+                            color: c.foreground,
                             size: 22,
                           ),
@@ -778,5 +732,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                             CupertinoIcons.forward_fill,
                             size: 24,
-                            color: _ctl.chromeForeground,
+                            color: c.foreground,
                           ),
                           const SizedBox(width: 4),
@@ -890,4 +844,56 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
 }
 
+class _GlassMaterialChoices extends StatelessWidget {
+  const _GlassMaterialChoices();
+
+  @override
+  Widget build(BuildContext context) {
+    final controller = LiquidGlassController.instance;
+    return ListenableBuilder(
+      listenable: controller,
+      builder: (_, _) {
+        final c = controller.c;
+        final musicFrost = c.isMusicFrost;
+        final current = c.isSolid
+            ? 'solid'
+            : musicFrost
+            ? 'music_frost'
+            : c.style < .30
+            ? 'frosted'
+            : c.style < .70
+            ? 'soft'
+            : 'liquid';
+        const choices = [
+          ('music_frost', 'Music Frost', 'Dark charcoal with a soft blur', Icons.album_outlined),
+          ('liquid', 'Liquid Glass', 'Clear glass with refraction', Icons.water_drop_outlined),
+          ('soft', 'Soft Glass', 'Balanced blur and contrast', Icons.tonality_rounded),
+          ('frosted', 'Frosted', 'More blur and less visible detail', Icons.ac_unit_rounded),
+          ('solid', 'Solid', 'Flat colour', CupertinoIcons.square_fill),
+        ];
+        return _Group(
+          children: [
+            for (final (id, title, description, icon) in choices)
+              _ChoiceRow(
+                title: title,
+                subtitle: description,
+                selected: current == id,
+                leading: Icon(icon, color: Colors.white70),
+                onTap: () {
+                  lgHaptic(tick: true);
+                  if (id == 'solid') {
+                    controller.edit((value) => value.mode = GlassMode.solid);
+                  } else {
+                    SettingsState.instance.setGlassEffects(true);
+                    controller.preset(id);
+                  }
+                },
+              ),
+          ],
+        );
+      },
+    );
+  }
+}
+
 class _Group extends StatelessWidget {
   const _Group({required this.children});
```

