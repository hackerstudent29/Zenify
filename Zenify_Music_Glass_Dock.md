# Zenify Music Glass dock, mini-player and top controls

This revision replaces the earlier Music Glass patch. In **Settings → Navigation Dock → Music Glass**, select **Rose** or **Blue** for the active tab. Rose is the default. The layout and accent preferences persist after restart.

## What changed

| Element | Music Glass behaviour |
|---|---|
| Dock | One stationary, four-tab floating pill. In the clip the pill occupies about 91% of the screen width and measures about 14.7% of that width in height. At 390 dp screen width, the patch uses a 57 dp dock with about 18 dp side insets. The proportional dimensions are capped for very narrow or wide screens. |
| Mini-player | Uses the same side insets and glass as the dock. The clip's mini-player measures about 11.4% of screen width in height. The patch uses about 44 dp at 390 dp wide, with a 7 dp gap above the dock. The cover flight uses the same updated geometry as the mini-player. |
| Tap feedback | Each tab highlights in place. The icon and label animate to the selected colour, and the pressed tab has a brief local highlight. Music Glass has no draggable or sliding selection lens. Zenify Classic retains its existing compact layout and gesture. |
| Shared glass | Dock, mini-player and top navigation glass buttons use a single neutral material in Music Glass. It uses blur sigma 18, a charcoal tint, and a thin translucent rim. Dark portions of the reference are about RGB 33/33/35. Exact blur cannot be inferred from a recording. The shared material uses fixed values and respects the Glass Effects toggle. |

The existing Home, Offline, Library and Search destinations and playback actions are used.

## Apply

Save this Markdown in the directory containing `mobile/`. Run the command below from that directory. Keep the original line endings of this file.

- **From the Offline and Search ZIP:** Run the command as shown.
- **Already applied the earlier four-file Music Glass patch:** Change the first line to `python - --from-previous-dock <<'PYTHON'` to apply only the upgrade.

```bash
python - <<'PYTHON'
from pathlib import Path
import re
import subprocess
import sys

document = Path("Zenify_Music_Glass_Dock.md").read_bytes()
tag = b"incremental-diff" if "--from-previous-dock" in sys.argv else b"diff"
patch = b"".join(re.findall(rb"^```"+tag+rb"\r?\n(.*?)^```", document, re.M|re.S))
assert patch, "No patch found in the Markdown"
subprocess.run(["git", "-c", "core.whitespace=cr-at-eol", "apply", "--check", "-"], input=patch, check=True)
subprocess.run(["git", "-c", "core.whitespace=cr-at-eol", "apply", "-"], input=patch, check=True)
PYTHON
```

The full patch and incremental upgrade were checked against their respective baselines. Flutter compilation and device visuals remain unverified.

## Full patch

### `mobile/lib/design_system/widgets/apple_glass.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/apple_glass.dart b/mobile/lib/design_system/widgets/apple_glass.dart
index 3c09bf3..4d8a2bf 100644
--- a/mobile/lib/design_system/widgets/apple_glass.dart
+++ b/mobile/lib/design_system/widgets/apple_glass.dart
@@ -171,4 +171,13 @@ class LiquidGlassConfig {
 }
 
+enum MusicDockAccent {
+  rose(kAppleRed, 'Rose'),
+  blue(Color(0xFF0D9BFA), 'Blue');
+
+  const MusicDockAccent(this.color, this.label);
+  final Color color;
+  final String label;
+}
+
 class LiquidGlassController extends ChangeNotifier {
   LiquidGlassController._() {
@@ -179,9 +188,14 @@ class LiquidGlassController extends ChangeNotifier {
   static const _key = 'liquid_glass_config_v3';
   static const _dockKey = 'zenify_reference_music_dock';
+  static const _dockAccentKey = 'zenify_music_dock_accent';
   final ValueNotifier<bool> musicDock = ValueNotifier(false);
+  Color get chromeForeground => musicDock.value ? Colors.white : c.foreground;
+  final ValueNotifier<MusicDockAccent> musicDockAccent =
+      ValueNotifier(MusicDockAccent.rose);
   LiquidGlassConfig c = LiquidGlassConfig();
   Timer? _debounce;
   bool _edited = false;
   bool _dockEdited = false;
+  bool _dockAccentEdited = false;
 
   Future<void> _load() async {
@@ -189,4 +203,9 @@ class LiquidGlassController extends ChangeNotifier {
       final p = await SharedPreferences.getInstance();
       if (!_dockEdited) musicDock.value = p.getBool(_dockKey) ?? false;
+      if (!_dockAccentEdited) {
+        musicDockAccent.value = p.getString(_dockAccentKey) == 'blue'
+            ? MusicDockAccent.blue
+            : MusicDockAccent.rose;
+      }
       final raw = p.getString(_key);
       if (!_edited && raw != null) {
@@ -207,4 +226,13 @@ class LiquidGlassController extends ChangeNotifier {
   }
 
+  Future<void> setMusicDockAccent(MusicDockAccent accent) async {
+    _dockAccentEdited = true;
+    musicDockAccent.value = accent;
+    try {
+      final prefs = await SharedPreferences.getInstance();
+      await prefs.setString(_dockAccentKey, musicDockAccent.value.name);
+    } catch (_) {}
+  }
+
   void _save() {
     _debounce?.cancel();
@@ -332,4 +360,42 @@ void lgHaptic({bool tick = false, int level = 1}) {
 //  solid : flat color. No blur, no rim, no sheen.
 // ═════════════════════════════════════════════════════════════════════════════
+/// Width-based proportions sampled from the recorded floating chrome.
+abstract final class MusicChromeMetrics {
+  static double side(double width) => (width * .047).clamp(14.0, 24.0).toDouble();
+  static double dockHeight(double width) => (width * .147).clamp(48.0, 66.0).toDouble();
+  static double miniHeight(double width) => (width * .114).clamp(42.0, 50.0).toDouble();
+  static double stackGap(double width) => (width * .017).clamp(5.0, 8.0).toDouble();
+  static const double bottomGap = 5;
+}
+
+class _MusicChromeSurface extends StatelessWidget {
+  const _MusicChromeSurface({required this.radius, required this.child});
+
+  final BorderRadius radius;
+  final Widget child;
+
+  @override
+  Widget build(BuildContext context) {
+    final glass = SettingsState.instance.glassEffects;
+    final surface = DecoratedBox(
+      decoration: BoxDecoration(
+        color: glass ? const Color(0xCC29292C) : const Color(0xFF222224),
+        borderRadius: radius,
+        border: Border.all(color: const Color(0x1AFFFFFF), width: .7),
+      ),
+      child: child,
+    );
+    return ClipRRect(
+      borderRadius: radius,
+      child: glass
+          ? BackdropFilter(
+              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
+              child: surface,
+            )
+          : surface,
+    );
+  }
+}
+
 class LiquidGlass extends StatefulWidget {
   const LiquidGlass({
@@ -343,4 +409,5 @@ class LiquidGlass extends StatefulWidget {
     this.onTap,
     this.interactive = true,
+    this.musicChrome = false,
   });
 
@@ -353,4 +420,5 @@ class LiquidGlass extends StatefulWidget {
   final VoidCallback? onTap;
   final bool interactive;
+  final bool musicChrome;
 
   @override
@@ -389,10 +457,9 @@ class _LiquidGlassState extends State<LiquidGlass>
   Widget build(BuildContext context) {
     return ListenableBuilder(
-      listenable: widget.config == null
-          ? Listenable.merge([
-              LiquidGlassController.instance,
-              SettingsState.instance,
-            ])
-          : SettingsState.instance,
+      listenable: Listenable.merge([
+        if (widget.config == null) LiquidGlassController.instance,
+        if (widget.musicChrome) LiquidGlassController.instance.musicDock,
+        SettingsState.instance,
+      ]),
       builder: (context, _) {
         var c = widget.config ?? LiquidGlassController.instance.c;
@@ -406,5 +473,7 @@ class _LiquidGlassState extends State<LiquidGlass>
 
         Widget body;
-        if (c.isSolid) {
+        if (widget.musicChrome && LiquidGlassController.instance.musicDock.value) {
+          body = _MusicChromeSurface(radius: br, child: widget.child);
+        } else if (c.isSolid) {
           body = CustomPaint(
             painter: widget.shadow ? _ShadowPainter(c, br) : null,
@@ -695,4 +764,5 @@ class AppleGlass extends StatelessWidget {
     this.overrideSpecularRim,
     this.interactive = false,
+    this.musicChrome = false,
     this.onTap,
   });
@@ -709,4 +779,5 @@ class AppleGlass extends StatelessWidget {
   final bool? overrideSpecularRim;
   final bool interactive;
+  final bool musicChrome;
   final VoidCallback? onTap;
 
@@ -745,4 +816,5 @@ class AppleGlass extends StatelessWidget {
           shadow: shadow,
           interactive: interactive,
+          musicChrome: musicChrome,
           onTap: onTap,
           child: child ?? const SizedBox.shrink(),
```

### `mobile/lib/design_system/widgets/dynamic_island_header.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/dynamic_island_header.dart b/mobile/lib/design_system/widgets/dynamic_island_header.dart
index 7226746..bc8fac4 100644
--- a/mobile/lib/design_system/widgets/dynamic_island_header.dart
+++ b/mobile/lib/design_system/widgets/dynamic_island_header.dart
@@ -684,5 +684,8 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             height: h,
             child: ListenableBuilder(
-              listenable: LiquidGlassController.instance,
+              listenable: Listenable.merge([
+                LiquidGlassController.instance,
+                LiquidGlassController.instance.musicDock,
+              ]),
               builder: (context, _) => _buildMainPill(
                 context,
@@ -721,8 +724,10 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
           ? widget.trailing!
           : (widget.showProfile || widget.onMore != null)
-          ? (widget.profileGlass
+          ? (widget.profileGlass ||
+                (widget.onMore != null && LiquidGlassController.instance.musicDock.value)
                 ? SizedBox.square(
                     dimension: h,
                     child: AppleGlass(
+                      musicChrome: true,
                       borderRadius: BorderRadius.circular(h / 2),
                       shadow: false,
@@ -765,4 +770,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: IgnorePointer(
               child: AppleGlass(
+                musicChrome: true,
                 borderRadius: BorderRadius.circular(h / 2),
                 child: const SizedBox.expand(),
@@ -778,4 +784,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: IgnorePointer(
               child: AppleGlass(
+                musicChrome: true,
                 borderRadius: BorderRadius.circular(h / 2),
                 child: const SizedBox.expand(),
@@ -881,5 +888,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
           child: Icon(
             widget.backIcon,
-            color: LiquidGlassController.instance.c.foreground,
+            color: LiquidGlassController.instance.chromeForeground,
             size: widget.backIconSize,
           ),
@@ -906,5 +913,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: Icon(
               CupertinoIcons.ellipsis_vertical,
-              color: LiquidGlassController.instance.c.foreground,
+              color: LiquidGlassController.instance.chromeForeground,
               size: 20,
             ),
@@ -992,4 +999,5 @@ class DynamicIslandActionButton extends StatelessWidget {
       },
       child: AppleGlass(
+        musicChrome: true,
         borderRadius: BorderRadius.circular(size / 2),
         child: SizedBox(
@@ -997,8 +1005,11 @@ class DynamicIslandActionButton extends StatelessWidget {
           height: size,
           child: Center(
-            child: Icon(
-              icon,
-              color: LiquidGlassController.instance.c.foreground,
-              size: iconSize,
+            child: ValueListenableBuilder<bool>(
+              valueListenable: LiquidGlassController.instance.musicDock,
+              builder: (_, _, _) => Icon(
+                icon,
+                color: LiquidGlassController.instance.chromeForeground,
+                size: iconSize,
+              ),
             ),
           ),
```

### `mobile/lib/design_system/widgets/media_action_surface.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/media_action_surface.dart b/mobile/lib/design_system/widgets/media_action_surface.dart
index bda7837..a243a6d 100644
--- a/mobile/lib/design_system/widgets/media_action_surface.dart
+++ b/mobile/lib/design_system/widgets/media_action_surface.dart
@@ -42,13 +42,21 @@ class MediaHeaderActions extends StatelessWidget {
   @override
   Widget build(BuildContext context) => ListenableBuilder(
-    listenable: LiquidGlassController.instance,
+    listenable: Listenable.merge([
+      LiquidGlassController.instance,
+      LiquidGlassController.instance.musicDock,
+    ]),
     builder: (context, _) {
       Widget button(IconData icon, String label, VoidCallback tap) {
-        final fg = LiquidGlassController.instance.c.foreground;
+        final fg = LiquidGlassController.instance.chromeForeground;
         final body = SizedBox(width: diameter, height: diameter,
           child: Center(child: Icon(icon, size: glyphSize, color: fg)));
         return Semantics(button: true, label: label,
           child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap,
-            child: AppleGlass(borderRadius: BorderRadius.circular(diameter / 2), shadow: false, child: body)));
+            child: AppleGlass(
+              borderRadius: BorderRadius.circular(diameter / 2),
+              musicChrome: true,
+              shadow: false,
+              child: body,
+            )));
       }
       return Row(mainAxisSize: MainAxisSize.min, children: [
```

### `mobile/lib/design_system/widgets/reference_music_dock.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/reference_music_dock.dart b/mobile/lib/design_system/widgets/reference_music_dock.dart
index 1fae385..153403b 100644
--- a/mobile/lib/design_system/widgets/reference_music_dock.dart
+++ b/mobile/lib/design_system/widgets/reference_music_dock.dart
@@ -1,7 +1,10 @@
+import 'package:flutter/cupertino.dart' show CupertinoIcons;
 import 'package:flutter/material.dart';
+import 'package:flutter/services.dart';
+
+import '../../services/settings_service.dart';
 import 'apple_glass.dart';
 
-/// Music Glass keeps its unified four-tab resting appearance, but uses the
-/// same draggable lens and compact geometry as the split-search Classic dock.
+/// The stationary Music Glass bar. Each destination owns its tap feedback.
 class ReferenceMusicDock extends StatelessWidget {
   const ReferenceMusicDock({
@@ -10,19 +13,119 @@ class ReferenceMusicDock extends StatelessWidget {
     required this.index,
     required this.onSelect,
-    this.dockProgress = 1,
-    this.onRestoreDockTap,
   });
-  final double height, dockProgress;
+
+  final double height;
   final int index;
   final ValueChanged<int> onSelect;
-  final VoidCallback? onRestoreDockTap;
+
+  static const _destinations = [
+    (label: 'Home', icon: CupertinoIcons.house_fill),
+    (label: 'Offline', icon: CupertinoIcons.arrow_down_circle_fill),
+    (label: 'Library', icon: CupertinoIcons.music_albums_fill),
+    (label: 'Search', icon: CupertinoIcons.search),
+  ];
+
   @override
-  Widget build(BuildContext context) => AppleDock(
+  Widget build(BuildContext context) => SizedBox(
     height: height,
-    index: index,
-    onSelect: onSelect,
-    unified: true,
-    dockProgress: dockProgress,
-    onRestoreDockTap: onRestoreDockTap,
+    child: AppleGlass(
+      musicChrome: true,
+      interactive: false,
+      shadow: false,
+      borderRadius: BorderRadius.circular(height / 2),
+      child: ValueListenableBuilder<MusicDockAccent>(
+        valueListenable: LiquidGlassController.instance.musicDockAccent,
+        builder: (context, accent, _) {
+          final reduce = SettingsState.instance.reduceMotion ||
+              MediaQuery.disableAnimationsOf(context);
+          return Padding(
+            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
+            child: Row(
+              children: [
+                for (var i = 0; i < _destinations.length; i++)
+                  Expanded(
+                    child: _MusicDockTab(
+                      label: _destinations[i].label,
+                      icon: _destinations[i].icon,
+                      accent: accent.color,
+                      selected: i == index,
+                      duration: reduce
+                          ? Duration.zero
+                          : const Duration(milliseconds: 135),
+                      onTap: () {
+                        if (i != index) HapticFeedback.selectionClick();
+                        onSelect(i);
+                      },
+                    ),
+                  ),
+              ],
+            ),
+          );
+        },
+      ),
+    ),
   );
 }
+
+class _MusicDockTab extends StatelessWidget {
+  const _MusicDockTab({
+    required this.label,
+    required this.icon,
+    required this.accent,
+    required this.selected,
+    required this.duration,
+    required this.onTap,
+  });
+
+  final String label;
+  final IconData icon;
+  final Color accent;
+  final bool selected;
+  final Duration duration;
+  final VoidCallback onTap;
+
+  @override
+  Widget build(BuildContext context) {
+    final target = selected ? accent : const Color(0xFFF7F7F8);
+    final radius = BorderRadius.circular(22);
+    return Semantics(
+      button: true,
+      selected: selected,
+      child: Material(
+        type: MaterialType.transparency,
+        child: InkWell(
+          borderRadius: radius,
+          splashFactory: NoSplash.splashFactory,
+          highlightColor: accent.withValues(alpha: .12),
+          focusColor: accent.withValues(alpha: .15),
+          onTap: onTap,
+          child: TweenAnimationBuilder<Color?>(
+            tween: ColorTween(end: target),
+            duration: duration,
+            builder: (_, color, _) => Column(
+              mainAxisAlignment: MainAxisAlignment.center,
+              children: [
+                Icon(icon, size: 23, color: color),
+                const SizedBox(height: 2),
+                Flexible(
+                  child: Text(
+                    label,
+                    maxLines: 1,
+                    overflow: TextOverflow.ellipsis,
+                    style: TextStyle(
+                      fontFamily: 'SF Pro',
+                      fontSize: 11.5,
+                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
+                      height: 1.1,
+                      color: color,
+                    ),
+                  ),
+                ),
+              ],
+            ),
+          ),
+        ),
+      ),
+    );
+  }
+}
```

### `mobile/lib/views/player/player_shell.dart`

```diff
diff --git a/mobile/lib/views/player/player_shell.dart b/mobile/lib/views/player/player_shell.dart
index 2e601a1..d5c100f 100644
--- a/mobile/lib/views/player/player_shell.dart
+++ b/mobile/lib/views/player/player_shell.dart
@@ -55,8 +55,14 @@ const double _kMiniBtn = 44; // play / next hit area
 /// read these numbers, so the cover always lands exactly in the pill's art slot.
 class _MiniGeo {
-  _MiniGeo(this.dp, this.bottom)
-    : side = lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!,
-      h = lerpDouble(_kMiniHCompact, _kMiniH, dp)!,
-      art = lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!;
+  _MiniGeo(this.dp, this.bottom, {double? musicWidth})
+    : side = musicWidth == null
+          ? lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!
+          : MusicChromeMetrics.side(musicWidth),
+      h = musicWidth == null
+          ? lerpDouble(_kMiniHCompact, _kMiniH, dp)!
+          : MusicChromeMetrics.miniHeight(musicWidth),
+      art = musicWidth == null
+          ? lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!
+          : MusicChromeMetrics.miniHeight(musicWidth) - 12;
   final double dp;
   final double bottom; // distance from screen bottom to the pill bottom
@@ -2521,4 +2527,7 @@ class PlayerShellState extends State<PlayerShell>
     widget.dockProgress.clamp(0.0, 1.0),
     widget.miniBottomOffset + safe.bottom,
+    musicWidth: LiquidGlassController.instance.musicDock.value
+        ? MediaQuery.sizeOf(context).width
+        : null,
   );
 
@@ -2526,5 +2535,7 @@ class PlayerShellState extends State<PlayerShell>
     final g = _miniGeo(safe);
     final dp = g.dp;
-    final glyph = lerpDouble(22.0, 24.0, dp)!;
+    final glyph = LiquidGlassController.instance.musicDock.value
+        ? 21.0
+        : lerpDouble(22.0, 24.0, dp)!;
 
     final pill = GestureDetector(
@@ -2537,8 +2548,12 @@ class PlayerShellState extends State<PlayerShell>
       child: AppleGlass(
         borderRadius: BorderRadius.circular(g.h / 2),
+        musicChrome: true,
         child: ListenableBuilder(
-          listenable: LiquidGlassController.instance,
+          listenable: Listenable.merge([
+            LiquidGlassController.instance,
+            LiquidGlassController.instance.musicDock,
+          ]),
           builder: (context, _) {
-            final fg = LiquidGlassController.instance.c.foreground;
+            final fg = LiquidGlassController.instance.chromeForeground;
             return Padding(
               // Balanced left inset for the capsule curve, perfectly aligned with artRect
```

### `mobile/lib/views/settings/glass_customizer_screen.dart`

```diff
diff --git a/mobile/lib/views/settings/glass_customizer_screen.dart b/mobile/lib/views/settings/glass_customizer_screen.dart
index 126eb93..413c91d 100644
--- a/mobile/lib/views/settings/glass_customizer_screen.dart
+++ b/mobile/lib/views/settings/glass_customizer_screen.dart
@@ -50,9 +50,4 @@ Future<void> showDockAppearance(BuildContext context) =>
                   ),
                 ),
-                const SizedBox(height: 8),
-                const Text(
-                  'Same destinations. Two different layouts.',
-                  style: TextStyle(color: Colors.white60, fontSize: 14),
-                ),
                 const SizedBox(height: 18),
                 const DockAppearanceChoices(),
@@ -67,28 +62,65 @@ class DockAppearanceChoices extends StatelessWidget {
   const DockAppearanceChoices({super.key});
   @override
-  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
-    valueListenable: LiquidGlassController.instance.musicDock,
-    builder: (_, music, _) => _Group(
-      children: [
-        for (final style in [false, true])
-          _ChoiceRow(
-            title: style ? 'Music Glass' : 'Zenify Classic',
-            subtitle: style
-                ? 'Unified floating bar · scroll-responsive morph'
-                : 'Split search · scroll-responsive morph',
-            selected: music == style,
-            leading: Icon(
-              style ? Icons.view_week_rounded : Icons.grid_view_rounded,
-              color: Colors.white70,
-              size: 21,
-            ),
-            onTap: () {
-              lgHaptic(tick: true);
-              LiquidGlassController.instance.setMusicDock(style);
-            },
+  Widget build(BuildContext context) {
+    final controller = LiquidGlassController.instance;
+    return ValueListenableBuilder<bool>(
+      valueListenable: controller.musicDock,
+      builder: (_, music, _) => Column(
+        crossAxisAlignment: CrossAxisAlignment.start,
+        children: [
+          _Group(
+            children: [
+              for (final style in [false, true])
+                _ChoiceRow(
+                  title: style ? 'Music Glass' : 'Zenify Classic',
+                  subtitle: style
+                      ? 'Floating bar with all tabs visible'
+                      : 'Split search with a compact scroll layout',
+                  selected: music == style,
+                  leading: Icon(
+                    style ? Icons.view_week_rounded : Icons.grid_view_rounded,
+                    color: Colors.white70,
+                    size: 21,
+                  ),
+                  onTap: () {
+                    lgHaptic(tick: true);
+                    controller.setMusicDock(style);
+                  },
+                ),
+            ],
           ),
-      ],
-    ),
-  );
+          if (music) ...[
+            const SizedBox(height: 16),
+            const Text(
+              'Selected tab colour',
+              style: TextStyle(
+                color: Colors.white70,
+                fontSize: 13,
+                fontWeight: FontWeight.w600,
+              ),
+            ),
+            const SizedBox(height: 8),
+            ValueListenableBuilder<MusicDockAccent>(
+              valueListenable: controller.musicDockAccent,
+              builder: (_, selected, _) => _Group(
+                children: [
+                  for (final accent in MusicDockAccent.values)
+                    _ChoiceRow(
+                      title: accent.label,
+                      selected: selected == accent,
+                      leading: Icon(Icons.circle, color: accent.color, size: 18),
+                      onTap: () {
+                        lgHaptic(tick: true);
+                        controller.setMusicDockAccent(accent);
+                      },
+                    ),
+                ],
+              ),
+            ),
+          ],
+        ],
+      ),
+    );
+  }
 }
 
@@ -539,18 +571,19 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                   ),
                 ),
-                IconButton(
-                  tooltip: _compactPreview
-                      ? 'Preview expanded dock'
-                      : 'Preview compact dock',
-                  visualDensity: VisualDensity.compact,
-                  onPressed: canExpand && _previewExpanded
-                      ? () => setState(() => _compactPreview = !_compactPreview)
-                      : null,
-                  icon: Icon(
-                    _compactPreview ? Icons.unfold_more : Icons.unfold_less,
-                    color: Colors.white70,
-                    size: 19,
+                if (!_ctl.musicDock.value)
+                  IconButton(
+                    tooltip: _compactPreview
+                        ? 'Preview expanded dock'
+                        : 'Preview compact dock',
+                    visualDensity: VisualDensity.compact,
+                    onPressed: canExpand && _previewExpanded
+                        ? () => setState(() => _compactPreview = !_compactPreview)
+                        : null,
+                    icon: Icon(
+                      _compactPreview ? Icons.unfold_more : Icons.unfold_less,
+                      color: Colors.white70,
+                      size: 19,
+                    ),
                   ),
-                ),
                 IconButton(
                   tooltip: _previewExpanded
@@ -619,5 +652,8 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
     double height,
   ) => TweenAnimationBuilder<double>(
-    tween: Tween<double>(begin: 1, end: _compactPreview ? 0 : 1),
+    tween: Tween<double>(
+      begin: 1,
+      end: _compactPreview && !_ctl.musicDock.value ? 0 : 1,
+    ),
     duration: _settings.reduceMotion || MediaQuery.disableAnimationsOf(context)
         ? Duration.zero
@@ -640,4 +676,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                 top: 8,
                 child: AppleGlass(
+                  musicChrome: true,
                   borderRadius: BorderRadius.circular(24),
                   child: Padding(
@@ -651,5 +688,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                           CupertinoIcons.waveform,
                           size: 20,
-                          color: c.foreground,
+                          color: _ctl.chromeForeground,
                         ),
                         const SizedBox(width: 10),
@@ -658,10 +695,10 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                             'Preview',
                             style: TextStyle(
-                              color: c.foreground,
+                              color: _ctl.chromeForeground,
                               fontWeight: FontWeight.w600,
                             ),
                           ),
                         ),
-                        Icon(CupertinoIcons.ellipsis, color: c.foreground),
+                        Icon(CupertinoIcons.ellipsis, color: _ctl.chromeForeground),
                       ],
                     ),
@@ -672,9 +709,10 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
               left: 72 - 60 * progress,
               right: 72 - 60 * progress,
-              bottom: 10 + 62 * progress,
+              bottom: _ctl.musicDock.value ? 73 : 10 + 62 * progress,
               child: AppleGlass(
+                musicChrome: true,
                 borderRadius: BorderRadius.circular(28),
                 child: SizedBox(
-                  height: 48,
+                  height: _ctl.musicDock.value ? 44 : 48,
                   child: Padding(
                     padding: const EdgeInsets.symmetric(horizontal: 10),
@@ -707,5 +745,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 overflow: TextOverflow.ellipsis,
                                 style: TextStyle(
-                                  color: c.foreground,
+                                  color: _ctl.chromeForeground,
                                   fontSize: 13,
                                   fontWeight: FontWeight.w600,
@@ -717,5 +755,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 overflow: TextOverflow.ellipsis,
                                 style: TextStyle(
-                                  color: c.foreground.withValues(alpha: .65),
+                                  color: _ctl.chromeForeground.withValues(alpha: .65),
                                   fontSize: 11,
                                 ),
@@ -732,5 +770,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 ? CupertinoIcons.pause_fill
                                 : CupertinoIcons.play_fill,
-                            color: c.foreground,
+                            color: _ctl.chromeForeground,
                             size: 22,
                           ),
@@ -740,5 +778,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                             CupertinoIcons.forward_fill,
                             size: 24,
-                            color: c.foreground,
+                            color: _ctl.chromeForeground,
                           ),
                           const SizedBox(width: 4),
@@ -756,9 +794,6 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
               child: _ctl.musicDock.value
                   ? ReferenceMusicDock(
-                      height: 54,
+                      height: 56,
                       index: _tab,
-                      dockProgress: progress,
-                      onRestoreDockTap: () =>
-                          setState(() => _compactPreview = false),
                       onSelect: (i) => setState(() {
                         _tab = i;
```

### `mobile/lib/views/shell_screen.dart`

```diff
diff --git a/mobile/lib/views/shell_screen.dart b/mobile/lib/views/shell_screen.dart
index 46df137..5ff9773 100644
--- a/mobile/lib/views/shell_screen.dart
+++ b/mobile/lib/views/shell_screen.dart
@@ -146,4 +146,5 @@ class _ShellScreenState extends State<ShellScreen>
   // permits a change of scroll direction to reverse an in-flight morph.
   void _moveDock(double target, {bool immediate = false}) {
+    if (_referenceDock && target < 1) return;
     if (immediate ||
         SettingsState.instance.reduceMotion ||
@@ -536,7 +537,13 @@ class _ShellScreenState extends State<ShellScreen>
       final hasTrack = context.read<PlayerState>().currentTrack != null;
       // Position snackbar cleanly above the MiniPlayer + bottom dock clearance without overlapping
-      final bottomMargin = hasTrack
-          ? (safeBottom + _navHeight + _navMargin + _miniGap + 60.0 + 14.0)
-          : (safeBottom + _navHeight + _navMargin + 16.0);
+      final width = MediaQuery.sizeOf(context).width;
+      final dockTop = _referenceDock
+          ? MusicChromeMetrics.dockHeight(width) + MusicChromeMetrics.bottomGap
+          : _navHeight + _navMargin;
+      final miniClearance = _referenceDock
+          ? MusicChromeMetrics.stackGap(width) + MusicChromeMetrics.miniHeight(width)
+          : _miniGap + 60.0;
+      final bottomMargin = safeBottom + dockTop +
+          (hasTrack ? miniClearance + 14.0 : 16.0);
 
       scaffoldMessenger.showSnackBar(
@@ -707,4 +714,9 @@ class _ShellScreenState extends State<ShellScreen>
   Widget build(BuildContext context) {
     final safeBottom = MediaQuery.paddingOf(context).bottom;
+    final width = MediaQuery.sizeOf(context).width;
+    final navHeight = _referenceDock ? MusicChromeMetrics.dockHeight(width) : _navHeight;
+    final navMargin = _referenceDock ? MusicChromeMetrics.bottomGap : _navMargin;
+    final miniGap = _referenceDock ? MusicChromeMetrics.stackGap(width) : _miniGap;
+    final dockInset = _referenceDock ? MusicChromeMetrics.side(width) : 16.0;
     final hasTrack = context.select<PlayerState, bool>(
       (p) => p.currentTrack != null,
@@ -736,10 +748,7 @@ class _ShellScreenState extends State<ShellScreen>
                 builder: (context, _) {
                   final dockProgress = hasTrack ? _dockController.value : 1.0;
-                  // Interpolate mini player bottom:
-                  // At dockProgress == 1.0 (resting): _navHeight + _navMargin + _miniGap
-                  // At dockProgress == 0.0 (three-dock): _navMargin (flush with left and right docks)
                   final miniBottom = ui.lerpDouble(
-                    _navMargin,
-                    _navHeight + _navMargin + _miniGap,
+                    navMargin,
+                    navHeight + navMargin + miniGap,
                     dockProgress,
                   )!;
@@ -807,7 +816,7 @@ class _ShellScreenState extends State<ShellScreen>
                       // 2. Apple Music style glass dock (morphs between full tabs and squircle explore + search buttons).
                       Positioned(
-                        left: 16,
-                        right: 16,
-                        bottom: safeBottom + _navMargin,
+                        left: dockInset,
+                        right: dockInset,
+                        bottom: safeBottom + navMargin,
                         child: AnimatedSlide(
                           offset: hideDocks
@@ -829,13 +838,10 @@ class _ShellScreenState extends State<ShellScreen>
                                         builder: (_, phase, _) => _referenceDock
                                             ? ReferenceMusicDock(
-                                                height: _navHeight,
+                                                height: navHeight,
                                                 index: tabIdx,
                                                 onSelect: _onDockSelect,
-                                                dockProgress: dockProgress,
-                                                onRestoreDockTap: () =>
-                                                    _moveDock(1.0),
                                               )
                                             : AppleDock(
-                                                height: _navHeight,
+                                                height: navHeight,
                                                 index: tabIdx,
                                                 searchExpanded: false,
```

## Upgrade from the previous dock patch

### `mobile/lib/design_system/widgets/apple_glass.dart`

```incremental-diff
diff --git a/mobile/lib/design_system/widgets/apple_glass.dart b/mobile/lib/design_system/widgets/apple_glass.dart
index 8104f6b..4d8a2bf 100644
--- a/mobile/lib/design_system/widgets/apple_glass.dart
+++ b/mobile/lib/design_system/widgets/apple_glass.dart
@@ -190,4 +190,5 @@ class LiquidGlassController extends ChangeNotifier {
   static const _dockAccentKey = 'zenify_music_dock_accent';
   final ValueNotifier<bool> musicDock = ValueNotifier(false);
+  Color get chromeForeground => musicDock.value ? Colors.white : c.foreground;
   final ValueNotifier<MusicDockAccent> musicDockAccent =
       ValueNotifier(MusicDockAccent.rose);
@@ -359,4 +360,42 @@ void lgHaptic({bool tick = false, int level = 1}) {
 //  solid : flat color. No blur, no rim, no sheen.
 // ═════════════════════════════════════════════════════════════════════════════
+/// Width-based proportions sampled from the recorded floating chrome.
+abstract final class MusicChromeMetrics {
+  static double side(double width) => (width * .047).clamp(14.0, 24.0).toDouble();
+  static double dockHeight(double width) => (width * .147).clamp(48.0, 66.0).toDouble();
+  static double miniHeight(double width) => (width * .114).clamp(42.0, 50.0).toDouble();
+  static double stackGap(double width) => (width * .017).clamp(5.0, 8.0).toDouble();
+  static const double bottomGap = 5;
+}
+
+class _MusicChromeSurface extends StatelessWidget {
+  const _MusicChromeSurface({required this.radius, required this.child});
+
+  final BorderRadius radius;
+  final Widget child;
+
+  @override
+  Widget build(BuildContext context) {
+    final glass = SettingsState.instance.glassEffects;
+    final surface = DecoratedBox(
+      decoration: BoxDecoration(
+        color: glass ? const Color(0xCC29292C) : const Color(0xFF222224),
+        borderRadius: radius,
+        border: Border.all(color: const Color(0x1AFFFFFF), width: .7),
+      ),
+      child: child,
+    );
+    return ClipRRect(
+      borderRadius: radius,
+      child: glass
+          ? BackdropFilter(
+              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
+              child: surface,
+            )
+          : surface,
+    );
+  }
+}
+
 class LiquidGlass extends StatefulWidget {
   const LiquidGlass({
@@ -370,4 +409,5 @@ class LiquidGlass extends StatefulWidget {
     this.onTap,
     this.interactive = true,
+    this.musicChrome = false,
   });
 
@@ -380,4 +420,5 @@ class LiquidGlass extends StatefulWidget {
   final VoidCallback? onTap;
   final bool interactive;
+  final bool musicChrome;
 
   @override
@@ -416,10 +457,9 @@ class _LiquidGlassState extends State<LiquidGlass>
   Widget build(BuildContext context) {
     return ListenableBuilder(
-      listenable: widget.config == null
-          ? Listenable.merge([
-              LiquidGlassController.instance,
-              SettingsState.instance,
-            ])
-          : SettingsState.instance,
+      listenable: Listenable.merge([
+        if (widget.config == null) LiquidGlassController.instance,
+        if (widget.musicChrome) LiquidGlassController.instance.musicDock,
+        SettingsState.instance,
+      ]),
       builder: (context, _) {
         var c = widget.config ?? LiquidGlassController.instance.c;
@@ -433,5 +473,7 @@ class _LiquidGlassState extends State<LiquidGlass>
 
         Widget body;
-        if (c.isSolid) {
+        if (widget.musicChrome && LiquidGlassController.instance.musicDock.value) {
+          body = _MusicChromeSurface(radius: br, child: widget.child);
+        } else if (c.isSolid) {
           body = CustomPaint(
             painter: widget.shadow ? _ShadowPainter(c, br) : null,
@@ -722,4 +764,5 @@ class AppleGlass extends StatelessWidget {
     this.overrideSpecularRim,
     this.interactive = false,
+    this.musicChrome = false,
     this.onTap,
   });
@@ -736,4 +779,5 @@ class AppleGlass extends StatelessWidget {
   final bool? overrideSpecularRim;
   final bool interactive;
+  final bool musicChrome;
   final VoidCallback? onTap;
 
@@ -772,4 +816,5 @@ class AppleGlass extends StatelessWidget {
           shadow: shadow,
           interactive: interactive,
+          musicChrome: musicChrome,
           onTap: onTap,
           child: child ?? const SizedBox.shrink(),
@@ -842,5 +887,4 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
     _raised,
     LiquidGlassController.instance,
-    LiquidGlassController.instance.musicDockAccent,
     SettingsState.instance,
   ]);
@@ -849,9 +893,4 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
   int _near = -1;
   int? _targetIndex;
-  int? _pressedTab;
-
-  Color get _accent => widget.unified
-      ? LiquidGlassController.instance.musicDockAccent.value.color
-      : kAppleRed;
 
   void _spring(
@@ -924,10 +963,5 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
   }
 
-  void _clearPressedTab() {
-    if (_pressedTab != null) setState(() => _pressedTab = null);
-  }
-
   void _start(DragStartDetails d) {
-    _clearPressedTab();
     _dragging = true;
     _targetIndex = null;
@@ -1035,12 +1069,9 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
       fit: StackFit.expand,
       children: [
-        if (widget.unified)
-          Positioned.fill(child: _MusicDockSurface(radius: h / 2))
-        else
-          AppleGlass(
-            borderRadius: BorderRadius.circular(h / 2),
-            interactive: false,
-            child: const SizedBox.expand(),
-          ),
+        AppleGlass(
+          borderRadius: BorderRadius.circular(h / 2),
+          interactive: false,
+          child: const SizedBox.expand(),
+        ),
         if (dp > .05 && rawE < .95)
           IgnorePointer(
@@ -1129,19 +1160,11 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
         dragStartBehavior: DragStartBehavior.down,
         onTapDown: (d) {
-          final index = _index(d.localPosition.dx);
-          if (widget.unified) {
-            setState(() => _pressedTab = index);
-          } else if (index == widget.index) {
+          if (_index(d.localPosition.dx) == widget.index)
             _spring(_raised, 1, spring: _lift);
-          }
         },
         onTapCancel: () {
-          _clearPressedTab();
           if (!_dragging) _spring(_raised, 0, spring: _lift);
         },
-        onTapUp: (d) {
-          _clearPressedTab();
-          _tap(_index(d.localPosition.dx));
-        },
+        onTapUp: (d) => _tap(_index(d.localPosition.dx)),
         onHorizontalDragStart: _start,
         onHorizontalDragUpdate: _update,
@@ -1152,5 +1175,5 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
           builder: (_, _) {
             final c = LiquidGlassController.instance.c;
-            final fg = widget.unified ? Colors.white : c.foreground;
+            final fg = c.foreground;
             final pos = _position.value
                 .clamp(0.0, (_count - 1).toDouble())
@@ -1177,7 +1200,7 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
                         decoration: BoxDecoration(
                           borderRadius: lensRadius,
-                          color: widget.unified
-                              ? _accent.withValues(alpha: (.095 + .075 * lift) * vis)
-                              : fg.withValues(alpha: (.105 + .025 * lift) * vis),
+                          color: fg.withValues(
+                            alpha: (.105 + .025 * lift) * vis,
+                          ),
                         ),
                       ),
@@ -1260,47 +1283,24 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
   Widget _item(int i, double pos, double vis, Color fg) {
     final proximity = (1 - (pos - i).abs()).clamp(0.0, 1.0).toDouble() * vis;
-    final color = Color.lerp(fg.withValues(alpha: .91), _accent, proximity)!;
-    final content = Column(
+    final color = Color.lerp(fg.withValues(alpha: .91), kAppleRed, proximity)!;
+    return Column(
       mainAxisAlignment: MainAxisAlignment.center,
       children: [
-        _DockGlyph(i, size: widget.unified ? 22 : 24, color: color),
+        _DockGlyph(i, size: 24, color: color),
         const SizedBox(height: 2),
-        Flexible(
-          child: Text(
-            _labels[i],
-            maxLines: 1,
-            overflow: TextOverflow.ellipsis,
-            style: TextStyle(
-              fontFamily: 'SF Pro',
-              fontSize: 10.5,
-              height: 1.15,
-              fontWeight: FontWeight.w600,
-              color: color,
-            ),
+        Text(
+          _labels[i],
+          maxLines: 1,
+          overflow: TextOverflow.ellipsis,
+          style: TextStyle(
+            fontFamily: 'SF Pro',
+            fontSize: 10.5,
+            height: 1.15,
+            fontWeight: FontWeight.w600,
+            color: color,
           ),
         ),
       ],
     );
-    if (!widget.unified) return content;
-
-    final pressed = _pressedTab == i;
-    final duration = _reduce ? Duration.zero : const Duration(milliseconds: 155);
-    return Padding(
-      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
-      child: AnimatedContainer(
-        duration: duration,
-        curve: Curves.easeOutCubic,
-        decoration: BoxDecoration(
-          color: pressed ? _accent.withValues(alpha: .15) : Colors.transparent,
-          borderRadius: BorderRadius.circular(18),
-        ),
-        child: AnimatedScale(
-          duration: duration,
-          curve: Curves.easeOutCubic,
-          scale: pressed && !_reduce ? .94 : 1,
-          child: content,
-        ),
-      ),
-    );
   }
 
@@ -1324,5 +1324,5 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
             final fg = LiquidGlassController.instance.c.foreground;
             final color = widget.index == 3 || widget.searchExpanded
-                ? _accent
+                ? kAppleRed
                 : fg;
             return SizedBox(
@@ -1375,38 +1375,4 @@ class _AppleDockState extends State<AppleDock> with TickerProviderStateMixin {
 }
 
-/// A single backdrop sample keeps the dock readable over both dark pages
-/// and bright artwork. The neutral tint does not change with the tab accent.
-class _MusicDockSurface extends StatelessWidget {
-  const _MusicDockSurface({required this.radius});
-
-  final double radius;
-
-  @override
-  Widget build(BuildContext context) => ListenableBuilder(
-    listenable: SettingsState.instance,
-    builder: (_, _) {
-      final glass = SettingsState.instance.glassEffects;
-      final radius = BorderRadius.circular(this.radius);
-      final tint = DecoratedBox(
-        decoration: BoxDecoration(
-          color: glass ? const Color(0xCC29292C) : const Color(0xFF222224),
-          borderRadius: radius,
-          border: Border.all(color: const Color(0x1AFFFFFF), width: .7),
-        ),
-        child: const SizedBox.expand(),
-      );
-      return ClipRRect(
-        borderRadius: radius,
-        child: glass
-            ? BackdropFilter(
-                filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
-                child: tint,
-              )
-            : tint,
-      );
-    },
-  );
-}
-
 /// A thin optical contour. The tiny spectral streak is limited to the raised
 /// lens, not a rainbow outline around every glass surface.
```

### `mobile/lib/design_system/widgets/dynamic_island_header.dart`

```incremental-diff
diff --git a/mobile/lib/design_system/widgets/dynamic_island_header.dart b/mobile/lib/design_system/widgets/dynamic_island_header.dart
index 7226746..bc8fac4 100644
--- a/mobile/lib/design_system/widgets/dynamic_island_header.dart
+++ b/mobile/lib/design_system/widgets/dynamic_island_header.dart
@@ -684,5 +684,8 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             height: h,
             child: ListenableBuilder(
-              listenable: LiquidGlassController.instance,
+              listenable: Listenable.merge([
+                LiquidGlassController.instance,
+                LiquidGlassController.instance.musicDock,
+              ]),
               builder: (context, _) => _buildMainPill(
                 context,
@@ -721,8 +724,10 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
           ? widget.trailing!
           : (widget.showProfile || widget.onMore != null)
-          ? (widget.profileGlass
+          ? (widget.profileGlass ||
+                (widget.onMore != null && LiquidGlassController.instance.musicDock.value)
                 ? SizedBox.square(
                     dimension: h,
                     child: AppleGlass(
+                      musicChrome: true,
                       borderRadius: BorderRadius.circular(h / 2),
                       shadow: false,
@@ -765,4 +770,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: IgnorePointer(
               child: AppleGlass(
+                musicChrome: true,
                 borderRadius: BorderRadius.circular(h / 2),
                 child: const SizedBox.expand(),
@@ -778,4 +784,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: IgnorePointer(
               child: AppleGlass(
+                musicChrome: true,
                 borderRadius: BorderRadius.circular(h / 2),
                 child: const SizedBox.expand(),
@@ -881,5 +888,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
           child: Icon(
             widget.backIcon,
-            color: LiquidGlassController.instance.c.foreground,
+            color: LiquidGlassController.instance.chromeForeground,
             size: widget.backIconSize,
           ),
@@ -906,5 +913,5 @@ class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
             child: Icon(
               CupertinoIcons.ellipsis_vertical,
-              color: LiquidGlassController.instance.c.foreground,
+              color: LiquidGlassController.instance.chromeForeground,
               size: 20,
             ),
@@ -992,4 +999,5 @@ class DynamicIslandActionButton extends StatelessWidget {
       },
       child: AppleGlass(
+        musicChrome: true,
         borderRadius: BorderRadius.circular(size / 2),
         child: SizedBox(
@@ -997,8 +1005,11 @@ class DynamicIslandActionButton extends StatelessWidget {
           height: size,
           child: Center(
-            child: Icon(
-              icon,
-              color: LiquidGlassController.instance.c.foreground,
-              size: iconSize,
+            child: ValueListenableBuilder<bool>(
+              valueListenable: LiquidGlassController.instance.musicDock,
+              builder: (_, _, _) => Icon(
+                icon,
+                color: LiquidGlassController.instance.chromeForeground,
+                size: iconSize,
+              ),
             ),
           ),
```

### `mobile/lib/design_system/widgets/media_action_surface.dart`

```incremental-diff
diff --git a/mobile/lib/design_system/widgets/media_action_surface.dart b/mobile/lib/design_system/widgets/media_action_surface.dart
index bda7837..a243a6d 100644
--- a/mobile/lib/design_system/widgets/media_action_surface.dart
+++ b/mobile/lib/design_system/widgets/media_action_surface.dart
@@ -42,13 +42,21 @@ class MediaHeaderActions extends StatelessWidget {
   @override
   Widget build(BuildContext context) => ListenableBuilder(
-    listenable: LiquidGlassController.instance,
+    listenable: Listenable.merge([
+      LiquidGlassController.instance,
+      LiquidGlassController.instance.musicDock,
+    ]),
     builder: (context, _) {
       Widget button(IconData icon, String label, VoidCallback tap) {
-        final fg = LiquidGlassController.instance.c.foreground;
+        final fg = LiquidGlassController.instance.chromeForeground;
         final body = SizedBox(width: diameter, height: diameter,
           child: Center(child: Icon(icon, size: glyphSize, color: fg)));
         return Semantics(button: true, label: label,
           child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap,
-            child: AppleGlass(borderRadius: BorderRadius.circular(diameter / 2), shadow: false, child: body)));
+            child: AppleGlass(
+              borderRadius: BorderRadius.circular(diameter / 2),
+              musicChrome: true,
+              shadow: false,
+              child: body,
+            )));
       }
       return Row(mainAxisSize: MainAxisSize.min, children: [
```

### `mobile/lib/design_system/widgets/reference_music_dock.dart`

```incremental-diff
diff --git a/mobile/lib/design_system/widgets/reference_music_dock.dart b/mobile/lib/design_system/widgets/reference_music_dock.dart
index 52c7e63..153403b 100644
--- a/mobile/lib/design_system/widgets/reference_music_dock.dart
+++ b/mobile/lib/design_system/widgets/reference_music_dock.dart
@@ -1,6 +1,10 @@
+import 'package:flutter/cupertino.dart' show CupertinoIcons;
 import 'package:flutter/material.dart';
+import 'package:flutter/services.dart';
+
+import '../../services/settings_service.dart';
 import 'apple_glass.dart';
 
-/// Full-width Music Glass tabs with shared tap and drag selection.
+/// The stationary Music Glass bar. Each destination owns its tap feedback.
 class ReferenceMusicDock extends StatelessWidget {
   const ReferenceMusicDock({
@@ -10,13 +14,118 @@ class ReferenceMusicDock extends StatelessWidget {
     required this.onSelect,
   });
+
   final double height;
   final int index;
   final ValueChanged<int> onSelect;
+
+  static const _destinations = [
+    (label: 'Home', icon: CupertinoIcons.house_fill),
+    (label: 'Offline', icon: CupertinoIcons.arrow_down_circle_fill),
+    (label: 'Library', icon: CupertinoIcons.music_albums_fill),
+    (label: 'Search', icon: CupertinoIcons.search),
+  ];
+
   @override
-  Widget build(BuildContext context) => AppleDock(
+  Widget build(BuildContext context) => SizedBox(
     height: height,
-    index: index,
-    onSelect: onSelect,
-    unified: true,
+    child: AppleGlass(
+      musicChrome: true,
+      interactive: false,
+      shadow: false,
+      borderRadius: BorderRadius.circular(height / 2),
+      child: ValueListenableBuilder<MusicDockAccent>(
+        valueListenable: LiquidGlassController.instance.musicDockAccent,
+        builder: (context, accent, _) {
+          final reduce = SettingsState.instance.reduceMotion ||
+              MediaQuery.disableAnimationsOf(context);
+          return Padding(
+            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
+            child: Row(
+              children: [
+                for (var i = 0; i < _destinations.length; i++)
+                  Expanded(
+                    child: _MusicDockTab(
+                      label: _destinations[i].label,
+                      icon: _destinations[i].icon,
+                      accent: accent.color,
+                      selected: i == index,
+                      duration: reduce
+                          ? Duration.zero
+                          : const Duration(milliseconds: 135),
+                      onTap: () {
+                        if (i != index) HapticFeedback.selectionClick();
+                        onSelect(i);
+                      },
+                    ),
+                  ),
+              ],
+            ),
+          );
+        },
+      ),
+    ),
   );
 }
+
+class _MusicDockTab extends StatelessWidget {
+  const _MusicDockTab({
+    required this.label,
+    required this.icon,
+    required this.accent,
+    required this.selected,
+    required this.duration,
+    required this.onTap,
+  });
+
+  final String label;
+  final IconData icon;
+  final Color accent;
+  final bool selected;
+  final Duration duration;
+  final VoidCallback onTap;
+
+  @override
+  Widget build(BuildContext context) {
+    final target = selected ? accent : const Color(0xFFF7F7F8);
+    final radius = BorderRadius.circular(22);
+    return Semantics(
+      button: true,
+      selected: selected,
+      child: Material(
+        type: MaterialType.transparency,
+        child: InkWell(
+          borderRadius: radius,
+          splashFactory: NoSplash.splashFactory,
+          highlightColor: accent.withValues(alpha: .12),
+          focusColor: accent.withValues(alpha: .15),
+          onTap: onTap,
+          child: TweenAnimationBuilder<Color?>(
+            tween: ColorTween(end: target),
+            duration: duration,
+            builder: (_, color, _) => Column(
+              mainAxisAlignment: MainAxisAlignment.center,
+              children: [
+                Icon(icon, size: 23, color: color),
+                const SizedBox(height: 2),
+                Flexible(
+                  child: Text(
+                    label,
+                    maxLines: 1,
+                    overflow: TextOverflow.ellipsis,
+                    style: TextStyle(
+                      fontFamily: 'SF Pro',
+                      fontSize: 11.5,
+                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
+                      height: 1.1,
+                      color: color,
+                    ),
+                  ),
+                ),
+              ],
+            ),
+          ),
+        ),
+      ),
+    );
+  }
+}
```

### `mobile/lib/views/player/player_shell.dart`

```incremental-diff
diff --git a/mobile/lib/views/player/player_shell.dart b/mobile/lib/views/player/player_shell.dart
index 2e601a1..d5c100f 100644
--- a/mobile/lib/views/player/player_shell.dart
+++ b/mobile/lib/views/player/player_shell.dart
@@ -55,8 +55,14 @@ const double _kMiniBtn = 44; // play / next hit area
 /// read these numbers, so the cover always lands exactly in the pill's art slot.
 class _MiniGeo {
-  _MiniGeo(this.dp, this.bottom)
-    : side = lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!,
-      h = lerpDouble(_kMiniHCompact, _kMiniH, dp)!,
-      art = lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!;
+  _MiniGeo(this.dp, this.bottom, {double? musicWidth})
+    : side = musicWidth == null
+          ? lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!
+          : MusicChromeMetrics.side(musicWidth),
+      h = musicWidth == null
+          ? lerpDouble(_kMiniHCompact, _kMiniH, dp)!
+          : MusicChromeMetrics.miniHeight(musicWidth),
+      art = musicWidth == null
+          ? lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!
+          : MusicChromeMetrics.miniHeight(musicWidth) - 12;
   final double dp;
   final double bottom; // distance from screen bottom to the pill bottom
@@ -2521,4 +2527,7 @@ class PlayerShellState extends State<PlayerShell>
     widget.dockProgress.clamp(0.0, 1.0),
     widget.miniBottomOffset + safe.bottom,
+    musicWidth: LiquidGlassController.instance.musicDock.value
+        ? MediaQuery.sizeOf(context).width
+        : null,
   );
 
@@ -2526,5 +2535,7 @@ class PlayerShellState extends State<PlayerShell>
     final g = _miniGeo(safe);
     final dp = g.dp;
-    final glyph = lerpDouble(22.0, 24.0, dp)!;
+    final glyph = LiquidGlassController.instance.musicDock.value
+        ? 21.0
+        : lerpDouble(22.0, 24.0, dp)!;
 
     final pill = GestureDetector(
@@ -2537,8 +2548,12 @@ class PlayerShellState extends State<PlayerShell>
       child: AppleGlass(
         borderRadius: BorderRadius.circular(g.h / 2),
+        musicChrome: true,
         child: ListenableBuilder(
-          listenable: LiquidGlassController.instance,
+          listenable: Listenable.merge([
+            LiquidGlassController.instance,
+            LiquidGlassController.instance.musicDock,
+          ]),
           builder: (context, _) {
-            final fg = LiquidGlassController.instance.c.foreground;
+            final fg = LiquidGlassController.instance.chromeForeground;
             return Padding(
               // Balanced left inset for the capsule curve, perfectly aligned with artRect
```

### `mobile/lib/views/settings/glass_customizer_screen.dart`

```incremental-diff
diff --git a/mobile/lib/views/settings/glass_customizer_screen.dart b/mobile/lib/views/settings/glass_customizer_screen.dart
index 02e86d1..413c91d 100644
--- a/mobile/lib/views/settings/glass_customizer_screen.dart
+++ b/mobile/lib/views/settings/glass_customizer_screen.dart
@@ -676,4 +676,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                 top: 8,
                 child: AppleGlass(
+                  musicChrome: true,
                   borderRadius: BorderRadius.circular(24),
                   child: Padding(
@@ -687,5 +688,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                           CupertinoIcons.waveform,
                           size: 20,
-                          color: c.foreground,
+                          color: _ctl.chromeForeground,
                         ),
                         const SizedBox(width: 10),
@@ -694,10 +695,10 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                             'Preview',
                             style: TextStyle(
-                              color: c.foreground,
+                              color: _ctl.chromeForeground,
                               fontWeight: FontWeight.w600,
                             ),
                           ),
                         ),
-                        Icon(CupertinoIcons.ellipsis, color: c.foreground),
+                        Icon(CupertinoIcons.ellipsis, color: _ctl.chromeForeground),
                       ],
                     ),
@@ -708,9 +709,10 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
               left: 72 - 60 * progress,
               right: 72 - 60 * progress,
-              bottom: 10 + 62 * progress,
+              bottom: _ctl.musicDock.value ? 73 : 10 + 62 * progress,
               child: AppleGlass(
+                musicChrome: true,
                 borderRadius: BorderRadius.circular(28),
                 child: SizedBox(
-                  height: 48,
+                  height: _ctl.musicDock.value ? 44 : 48,
                   child: Padding(
                     padding: const EdgeInsets.symmetric(horizontal: 10),
@@ -743,5 +745,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 overflow: TextOverflow.ellipsis,
                                 style: TextStyle(
-                                  color: c.foreground,
+                                  color: _ctl.chromeForeground,
                                   fontSize: 13,
                                   fontWeight: FontWeight.w600,
@@ -753,5 +755,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 overflow: TextOverflow.ellipsis,
                                 style: TextStyle(
-                                  color: c.foreground.withValues(alpha: .65),
+                                  color: _ctl.chromeForeground.withValues(alpha: .65),
                                   fontSize: 11,
                                 ),
@@ -768,5 +770,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                                 ? CupertinoIcons.pause_fill
                                 : CupertinoIcons.play_fill,
-                            color: c.foreground,
+                            color: _ctl.chromeForeground,
                             size: 22,
                           ),
@@ -776,5 +778,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
                             CupertinoIcons.forward_fill,
                             size: 24,
-                            color: c.foreground,
+                            color: _ctl.chromeForeground,
                           ),
                           const SizedBox(width: 4),
@@ -792,5 +794,5 @@ class _LiquidGlassStudioState extends State<LiquidGlassStudio>
               child: _ctl.musicDock.value
                   ? ReferenceMusicDock(
-                      height: 54,
+                      height: 56,
                       index: _tab,
                       onSelect: (i) => setState(() {
```

### `mobile/lib/views/shell_screen.dart`

```incremental-diff
diff --git a/mobile/lib/views/shell_screen.dart b/mobile/lib/views/shell_screen.dart
index 49d758f..5ff9773 100644
--- a/mobile/lib/views/shell_screen.dart
+++ b/mobile/lib/views/shell_screen.dart
@@ -537,7 +537,13 @@ class _ShellScreenState extends State<ShellScreen>
       final hasTrack = context.read<PlayerState>().currentTrack != null;
       // Position snackbar cleanly above the MiniPlayer + bottom dock clearance without overlapping
-      final bottomMargin = hasTrack
-          ? (safeBottom + _navHeight + _navMargin + _miniGap + 60.0 + 14.0)
-          : (safeBottom + _navHeight + _navMargin + 16.0);
+      final width = MediaQuery.sizeOf(context).width;
+      final dockTop = _referenceDock
+          ? MusicChromeMetrics.dockHeight(width) + MusicChromeMetrics.bottomGap
+          : _navHeight + _navMargin;
+      final miniClearance = _referenceDock
+          ? MusicChromeMetrics.stackGap(width) + MusicChromeMetrics.miniHeight(width)
+          : _miniGap + 60.0;
+      final bottomMargin = safeBottom + dockTop +
+          (hasTrack ? miniClearance + 14.0 : 16.0);
 
       scaffoldMessenger.showSnackBar(
@@ -708,4 +714,9 @@ class _ShellScreenState extends State<ShellScreen>
   Widget build(BuildContext context) {
     final safeBottom = MediaQuery.paddingOf(context).bottom;
+    final width = MediaQuery.sizeOf(context).width;
+    final navHeight = _referenceDock ? MusicChromeMetrics.dockHeight(width) : _navHeight;
+    final navMargin = _referenceDock ? MusicChromeMetrics.bottomGap : _navMargin;
+    final miniGap = _referenceDock ? MusicChromeMetrics.stackGap(width) : _miniGap;
+    final dockInset = _referenceDock ? MusicChromeMetrics.side(width) : 16.0;
     final hasTrack = context.select<PlayerState, bool>(
       (p) => p.currentTrack != null,
@@ -737,10 +748,7 @@ class _ShellScreenState extends State<ShellScreen>
                 builder: (context, _) {
                   final dockProgress = hasTrack ? _dockController.value : 1.0;
-                  // Interpolate mini player bottom:
-                  // At dockProgress == 1.0 (resting): _navHeight + _navMargin + _miniGap
-                  // At dockProgress == 0.0 (three-dock): _navMargin (flush with left and right docks)
                   final miniBottom = ui.lerpDouble(
-                    _navMargin,
-                    _navHeight + _navMargin + _miniGap,
+                    navMargin,
+                    navHeight + navMargin + miniGap,
                     dockProgress,
                   )!;
@@ -808,7 +816,7 @@ class _ShellScreenState extends State<ShellScreen>
                       // 2. Apple Music style glass dock (morphs between full tabs and squircle explore + search buttons).
                       Positioned(
-                        left: 16,
-                        right: 16,
-                        bottom: safeBottom + _navMargin,
+                        left: dockInset,
+                        right: dockInset,
+                        bottom: safeBottom + navMargin,
                         child: AnimatedSlide(
                           offset: hideDocks
@@ -830,10 +838,10 @@ class _ShellScreenState extends State<ShellScreen>
                                         builder: (_, phase, _) => _referenceDock
                                             ? ReferenceMusicDock(
-                                                height: _navHeight,
+                                                height: navHeight,
                                                 index: tabIdx,
                                                 onSelect: _onDockSelect,
                                               )
                                             : AppleDock(
-                                                height: _navHeight,
+                                                height: navHeight,
                                                 index: tabIdx,
                                                 searchExpanded: false,
```

