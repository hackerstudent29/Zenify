diff --git a/mobile/lib/views/details/album_screen.dart b/mobile/lib/views/details/album_screen.dart
index 83d62d2..e6d6807 100644
--- a/mobile/lib/views/details/album_screen.dart
+++ b/mobile/lib/views/details/album_screen.dart
@@ -1,8 +1,6 @@
 import 'dart:async';
 import 'dart:math' as math;
-import 'dart:ui' as ui;
 
-import 'package:cached_network_image/cached_network_image.dart';
 import 'package:flutter/cupertino.dart';
 import 'package:flutter/material.dart';
 import 'package:flutter/physics.dart';
@@ -13,6 +11,8 @@ import 'package:video_player/video_player.dart';
 
 import '../../design_system/tokens/app_colors.dart';
 import '../../design_system/widgets/equalizer_bars.dart';
+import '../../design_system/widgets/apple_glass.dart';
+import '../../design_system/widgets/media_action_surface.dart';
 import '../../design_system/widgets/interactive_artists_text.dart';
 import '../../design_system/widgets/media_navigation_sheet.dart';
 import '../../design_system/widgets/zen_dropdown.dart';
@@ -35,7 +35,7 @@ import 'release_page_motion.dart';
 /* ------------------------------------------------------------------ */
 /*  Spring primitives                                                   */
 /* ------------------------------------------------------------------ */
-const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 36);
+const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 38);
 const _kReveal = SpringDescription(mass: 1, stiffness: 280, damping: 33);
 
 /// Curve driven by a real spring so implicit animations overshoot and settle.
@@ -71,7 +71,7 @@ class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
   );
   void _to(double v) {
     if (MediaQuery.disableAnimationsOf(context)) return;
-    _c.animateWith(SpringSimulation(_kPress, _c.value, v, 0));
+    _c.animateWith(SpringSimulation(_kPress, _c.value, v, _c.velocity));
   }
 
   @override
@@ -177,6 +177,7 @@ class _Img extends StatelessWidget {
       url: url,
       fallbackVideoId: fallbackVideoId,
       targetSize: targetSize,
+      memCacheWidth: targetSize,
       isBanner: widescreen,
       fit: BoxFit.cover,
       width: double.infinity,
@@ -203,13 +204,14 @@ class _SecHeader extends StatelessWidget {
 
   @override
   Widget build(BuildContext context) => Padding(
-    padding: const EdgeInsets.fromLTRB(17, 25, 17, 10),
+    padding: EdgeInsets.fromLTRB(releaseUnit(context, 17), releaseUnit(context, 25),
+        releaseUnit(context, 17), releaseUnit(context, 12)),
     child: _Press(onTap: onTap, scale: 0.98, child: Row(children: [
-      Flexible(child: Text(title, style: const TextStyle(color: Colors.white,
-        fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4))),
+      Flexible(child: Text(title, style: TextStyle(color: Colors.white,
+        fontSize: releaseUnit(context, 18), fontWeight: FontWeight.w700, letterSpacing: -0.4))),
       if (onTap != null) ...[
         const SizedBox(width: 4),
-        const Icon(CupertinoIcons.chevron_right, color: Colors.white54, size: 15),
+        Icon(CupertinoIcons.chevron_right, color: Colors.white70, size: releaseUnit(context, 14)),
       ],
     ])),
   );
@@ -227,22 +229,23 @@ class _ActionCircle extends StatelessWidget {
   final bool active;
 
   @override
-  Widget build(BuildContext context) => _Press(
-    scale: 0.86,
-    onTap: onTap,
-    child: AnimatedContainer(
-      duration: const Duration(milliseconds: 220),
-      curve: Curves.easeOutCubic,
-      width: 41,
-      height: 41,
-      decoration: BoxDecoration(
-        color: Colors.white.withValues(alpha: active ? 0.22 : 0.08),
-        shape: BoxShape.circle,
-      ),
-      alignment: Alignment.center,
-      child: child,
-    ),
-  );
+  Widget build(BuildContext context) {
+    final d = releaseUnit(context, 41);
+    return _Press(scale: .95, onTap: onTap,
+      child: SizedBox.square(dimension: math.max(44.0, d), child: Center(
+        child: AppleGlass(borderRadius: BorderRadius.circular(d / 2),
+          shadow: false, tint: const Color(0x55FFFFFF),
+          child: SizedBox.square(dimension: d, child: Center(child: AnimatedContainer(
+            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
+            width: d, height: d, alignment: Alignment.center,
+            decoration: BoxDecoration(shape: BoxShape.circle,
+              color: Colors.white.withValues(alpha: active ? .14 : .04)),
+            child: child,
+          ))),
+        ),
+      )),
+    );
+  }
 }
 
 /// A release grouped from search results or album discovery.
@@ -924,64 +927,12 @@ class _AlbumScreenState extends State<AlbumScreen>
     }
   }
 
-  Future<ui.Image?> _loadImage(ImageProvider provider) async {
-    try {
-      final stream = provider.resolve(ImageConfiguration.empty);
-      final done = Completer<ui.Image>();
-      late ImageStreamListener l;
-      l = ImageStreamListener(
-        (info, _) {
-          if (!done.isCompleted) done.complete(info.image.clone());
-          stream.removeListener(l);
-        },
-        onError: (e, _) {
-          if (!done.isCompleted) done.completeError(e);
-          stream.removeListener(l);
-        },
-      );
-      stream.addListener(l);
-      return await done.future.timeout(const Duration(seconds: 10));
-    } catch (_) {
-      return null;
-    }
-  }
-
-  /// Averages the cover into one colour (no extra packages needed).
   Future<void> _extractTint(String url) async {
-    try {
-      final img = await _loadImage(
-        ResizeImage(CachedNetworkImageProvider(url), width: 16, height: 16),
-      );
-      if (img == null) return;
-      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
-      img.dispose();
-      if (bd == null) return;
-
-      double r = 0, g = 0, b = 0, w = 0;
-      for (var i = 0; i + 3 < bd.lengthInBytes; i += 4) {
-        final pr = bd.getUint8(i).toDouble(),
-            pg = bd.getUint8(i + 1).toDouble(),
-            pb = bd.getUint8(i + 2).toDouble();
-        final mx = math.max(pr, math.max(pg, pb)),
-            mn = math.min(pr, math.min(pg, pb));
-        final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
-        final weight = 0.2 + sat * 2.0;
-        r += pr * weight;
-        g += pg * weight;
-        b += pb * weight;
-        w += weight;
-      }
-      if (w == 0) return;
-      final hsl = HSLColor.fromColor(
-        Color.fromARGB(255, (r / w).round(), (g / w).round(), (b / w).round()),
-      );
-      final tuned = hsl
-          .withSaturation(hsl.saturation.clamp(0.25, 0.7).toDouble())
-          .withLightness(hsl.lightness.clamp(0.30, 0.46).toDouble())
-          .toColor();
-      if (mounted && _coverKey == url) setState(() => _tint = tuned);
-    } catch (_) {
-      /* keep neutral tint */
+    final videoId = _isVideoAlbum ? _tracks.firstOrNull?.id : null;
+    final key = '$url|$videoId|$_isVideoAlbum';
+    final color = await ReleaseArtworkPalette.load(url, videoId: videoId, wide: _isVideoAlbum);
+    if (mounted && _coverKey == key && color != null) {
+      setState(() => _tint = color);
     }
   }
 
@@ -1292,9 +1243,11 @@ class _AlbumScreenState extends State<AlbumScreen>
   }
 
   String get _displayCoverUrl {
-    return _resolvedCover ??
-        widget.coverUrl ??
-        (_tracks.isNotEmpty ? _tracks.first.coverUrl : '');
+    for (final candidate in [_resolvedCover, widget.coverUrl,
+      ..._tracks.take(4).map((track) => track.coverUrl)]) {
+      if (candidate != null && candidate.trim().isNotEmpty) return candidate.trim();
+    }
+    return '';
   }
 
   String? get _resolvedBrowseId {
@@ -1348,11 +1301,11 @@ class _AlbumScreenState extends State<AlbumScreen>
     final width = MediaQuery.sizeOf(context).width;
     final isVideoRelease = _isVideoAlbum;
     final insetW = isVideoRelease
-        ? math.min(width * 0.90, 520.0)
-        : math.min(width * 0.68, 340.0);
+        ? math.min(width - releaseUnit(context, 34), 520.0)
+        : releaseUnit(context, 244);
     final insetH = isVideoRelease ? (insetW * 9 / 16) : insetW;
-    final artTop = math.max(top + 68, 96.0);
-    final heroH = artTop + insetH + 22;
+    final artTop = math.max(top + releaseUnit(context, 66), releaseUnit(context, 106));
+    final heroH = artTop + insetH + releaseUnit(context, 22);
     _heroH = heroH;
     final saved = LibraryStore.instance.isAlbumSaved(
       widget.albumTitle,
@@ -1368,9 +1321,12 @@ class _AlbumScreenState extends State<AlbumScreen>
       WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
     }
 
-    if (_coverKey != cover) {
-      _coverKey = cover;
-      if (cover.isNotEmpty) _extractTint(cover);
+    final paletteVideoId = isVideoRelease ? _tracks.firstOrNull?.id : null;
+    final paletteKey = '$cover|$paletteVideoId|$isVideoRelease';
+    if (_coverKey != paletteKey) {
+      _coverKey = paletteKey;
+      _tint = const Color(0xFF252527);
+      if (cover.isNotEmpty || paletteVideoId != null) _extractTint(cover);
     }
 
     final lower = _displayArtistName.toLowerCase();
@@ -1390,13 +1346,13 @@ class _AlbumScreenState extends State<AlbumScreen>
     final artists = _albumArtists.isNotEmpty
         ? _albumArtists
         : MediaNormalizer.splitArtistNames(_displayArtistName);
-    final heroSpace = artTop + insetH + 18;
+    final heroSpace = artTop + insetH + releaseUnit(context, 18);
 
     return Scaffold(
       backgroundColor: AppColors.bg,
       body: Stack(
             children: [
-              _backdrop(Color.lerp(_tint, Colors.black, 0.20)!, heroH),
+              _backdrop(_tint, heroH),
               _heroArt(artTop, heroH, insetW, insetH, cover),
               NotificationListener<ScrollNotification>(
                 onNotification: _onScrollNote,
@@ -1414,9 +1370,7 @@ class _AlbumScreenState extends State<AlbumScreen>
                           _Reveal(
                             delay: const Duration(milliseconds: 120),
                             child: Padding(
-                              padding: const EdgeInsets.symmetric(
-                                horizontal: 16,
-                              ),
+                              padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
                               child: Column(
                                 children: [
                                   if (_isSingleReleaseView && !_isVideoAlbum)
@@ -1430,10 +1384,10 @@ class _AlbumScreenState extends State<AlbumScreen>
                                         overflow: TextOverflow.ellipsis,
                                         style: TextStyle(
                                           color: Colors.white,
-                                          fontSize: 20,
+                                          fontSize: releaseUnit(context, 19),
                                           fontWeight: FontWeight.w700,
-                                          letterSpacing: -0.6,
-                                          height: 1.12,
+                                          letterSpacing: -0.35,
+                                          height: 1.23,
                                         ),
                                       ),
                                     )
@@ -1445,13 +1399,13 @@ class _AlbumScreenState extends State<AlbumScreen>
                                       overflow: TextOverflow.ellipsis,
                                       style: TextStyle(
                                         color: Colors.white,
-                                        fontSize: 20,
+                                        fontSize: releaseUnit(context, 19),
                                         fontWeight: FontWeight.w700,
-                                        letterSpacing: -0.6,
-                                        height: 1.12,
+                                        letterSpacing: -0.35,
+                                        height: 1.23,
                                       ),
                                     ),
-                                  const SizedBox(height: 5),
+                                  SizedBox(height: releaseUnit(context, 3)),
                                   _Press(
                                     scale: 0.95,
                                     onTap: () => _openArtist(),
@@ -1463,7 +1417,8 @@ class _AlbumScreenState extends State<AlbumScreen>
                                         color: Colors.white.withValues(
                                           alpha: 0.88,
                                         ),
-                                        fontSize: 16,
+                                        fontSize: releaseUnit(context, artists.length > 3 ? 14.5 : 16),
+                                        height: 1.25,
                                         fontWeight: FontWeight.w400,
                                         letterSpacing: -0.2,
                                       ),
@@ -1471,7 +1426,7 @@ class _AlbumScreenState extends State<AlbumScreen>
                                           _openArtist(artist),
                                     ),
                                   ),
-                                  const SizedBox(height: 5),
+                                  SizedBox(height: releaseUnit(context, 3)),
                                   AnimatedSwitcher(
                                     duration: const Duration(milliseconds: 400),
                                     child: Text(
@@ -1485,7 +1440,7 @@ class _AlbumScreenState extends State<AlbumScreen>
                                       key: ValueKey('$_loading-$_metaLine'),
                                       textAlign: TextAlign.center,
                                       style: TextStyle(
-                                        fontSize: 12,
+                                        fontSize: releaseUnit(context, 10.5),
                                         fontWeight: FontWeight.w500,
                                         color: Colors.white.withValues(
                                           alpha: 0.6,
@@ -1497,7 +1452,7 @@ class _AlbumScreenState extends State<AlbumScreen>
                               ),
                             ),
                           ),
-                          const SizedBox(height: 12),
+                          SizedBox(height: releaseUnit(context, 12)),
 
                           // Shuffle · Play · Add
                           _Reveal(
@@ -1507,48 +1462,52 @@ class _AlbumScreenState extends State<AlbumScreen>
                               children: [
                                 _ActionCircle(
                                   onTap: () => _play(0, shuffle: true),
-                                  child: const Icon(
+                                  child: Icon(
                                     CupertinoIcons.shuffle,
                                     color: Colors.white,
-                                    size: 20,
+                                    size: releaseUnit(context, 17),
                                   ),
                                 ),
-                                const SizedBox(width: 12),
+                                SizedBox(width: releaseUnit(context, 10.5)),
                                 SizedBox(
-                                  width: 136,
+                                  width: releaseUnit(context, 136),
                                   child: _Press(
                                     scale: 0.95,
                                     onTap: () => _play(0),
+                                    child: AppleGlass(
+                                    borderRadius: BorderRadius.circular(releaseUnit(context, 21)),
+                                    shadow: false, overrideBaseColor: 'white',
                                     child: Container(
-                                      height: 41,
+                                      height: releaseUnit(context, 41),
                                       decoration: BoxDecoration(
-                                        color: Colors.white,
-                                        borderRadius: BorderRadius.circular(24),
+                                        color: Colors.white.withValues(alpha: .9),
+                                        borderRadius: BorderRadius.circular(releaseUnit(context, 21)),
                                       ),
                                       alignment: Alignment.center,
-                                      child: const Row(
+                                      child: Row(
                                         mainAxisSize: MainAxisSize.min,
                                         children: [
                                           Icon(
                                             CupertinoIcons.play_fill,
-                                            color: Colors.black,
-                                            size: 15,
+                                            color: _tint,
+                                            size: releaseUnit(context, 14),
                                           ),
                                           SizedBox(width: 7),
                                           Text(
                                             'Play',
                                             style: TextStyle(
-                                              color: Colors.black,
-                                              fontSize: 15,
+                                              color: _tint,
+                                              fontSize: releaseUnit(context, 14),
                                               fontWeight: FontWeight.w600,
                                             ),
                                           ),
                                         ],
                                       ),
                                     ),
+                                    ),
                                   ),
                                 ),
-                                const SizedBox(width: 12),
+                                SizedBox(width: releaseUnit(context, 10.5)),
                                 _ActionCircle(
                                   active: saved,
                                   onTap: () => _toggleSaved(cover),
@@ -1562,7 +1521,7 @@ class _AlbumScreenState extends State<AlbumScreen>
                                           ? CupertinoIcons.checkmark
                                           : CupertinoIcons.plus,
                                       key: ValueKey(saved),
-                                      size: 20,
+                                      size: releaseUnit(context, 17),
                                       color: Colors.white,
                                     ),
                                   ),
@@ -1720,9 +1679,8 @@ class _AlbumScreenState extends State<AlbumScreen>
                                     child: _TrackRow(
                                       index: i,
                                       track: track,
-                                      showArtist: !track.artist
-                                          .toLowerCase()
-                                          .contains(lower),
+                                      showArtist: !_isSingleReleaseView && (artists.length > 1 ||
+                                          !track.artist.toLowerCase().contains(lower)),
                                       current:
                                           activeId ==
                                           track.id,
@@ -1774,13 +1732,12 @@ class _AlbumScreenState extends State<AlbumScreen>
                               const _Reveal(child: _SecHeader('Artists')),
                               _Reveal(
                                 child: SizedBox(
-                                  height: 118,
+                                  height: releaseShelfHeight(context, releaseUnit(context, 94), people: true),
                                   child: ListView.builder(
                                     scrollDirection: Axis.horizontal,
-                                    padding: const EdgeInsets.symmetric(
-                                      horizontal: 20,
-                                    ),
-                                    physics: const BouncingScrollPhysics(),
+                                    padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
+                                    physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: releaseUnit(context, 104)),
+                                    itemExtent: releaseUnit(context, 104),
                                     itemCount: artists.length,
                                     itemBuilder: (ctx, i) {
                                       final rawA = artists[i];
@@ -1794,10 +1751,8 @@ class _AlbumScreenState extends State<AlbumScreen>
                                               .toLowerCase()] ??
                                           '';
                                       return Container(
-                                        width: 92,
-                                        margin: const EdgeInsets.only(
-                                          right: 14,
-                                        ),
+                                        width: releaseUnit(context, 94),
+                                        margin: EdgeInsets.only(right: releaseUnit(context, 10)),
                                         child: _Press(
                                           onTap: () {
                                             Navigator.push(
@@ -1816,11 +1771,11 @@ class _AlbumScreenState extends State<AlbumScreen>
                                             mainAxisSize: MainAxisSize.min,
                                             children: [
                                               SizedBox(
-                                                width: 76,
-                                                height: 76,
+                                                width: releaseUnit(context, 94),
+                                                height: releaseUnit(context, 94),
                                                 child: ClipOval(
                                                   child: avatar.isNotEmpty
-                                                      ? _Img(avatar, radius: 0)
+                                                      ? _Img(avatar, radius: 0, targetSize: 256)
                                                       : DecoratedBox(
                                                           decoration:
                                                               BoxDecoration(
@@ -1845,16 +1800,14 @@ class _AlbumScreenState extends State<AlbumScreen>
                                                         ),
                                                 ),
                                               ),
-                                              const SizedBox(height: 8),
+                                              SizedBox(height: releaseUnit(context, 6)),
                                               Text(
                                                 dispA,
-                                                maxLines: 1,
+                                                maxLines: 2,
                                                 overflow: TextOverflow.ellipsis,
                                                 textAlign: TextAlign.center,
-                                                style: const TextStyle(
-                                                  color: Colors.white,
-                                                  fontSize: 13,
-                                                  fontWeight: FontWeight.w600,
+                                                style: TextStyle(
+ color: Colors.white, fontSize: releaseUnit(context, 12), fontWeight: FontWeight.w400,
                                                   letterSpacing: -0.1,
                                                 ),
                                               ),
@@ -1979,19 +1932,18 @@ class _AlbumScreenState extends State<AlbumScreen>
                                 ),
                                 _Reveal(
                                   child: SizedBox(
-                                    height: 118,
+                                    height: releaseShelfHeight(context, releaseUnit(context, 94), people: true),
                                     child: ListView.builder(
                                       scrollDirection: Axis.horizontal,
-                                      padding: const EdgeInsets.symmetric(
-                                        horizontal: 20,
-                                      ),
-                                      physics: const BouncingScrollPhysics(),
+                                      padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
+                                      physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: releaseUnit(context, 104)),
+                                      itemExtent: releaseUnit(context, 104),
                                       itemCount: _albumArtistRefs.length,
                                       itemBuilder: (ctx, i) {
                                         final ar = _albumArtistRefs[i];
                                         return Container(
-                                          width: 92,
-                                          margin: const EdgeInsets.only(right: 14),
+                                          width: releaseUnit(context, 94),
+                                          margin: EdgeInsets.only(right: releaseUnit(context, 10)),
                                           child: _Press(
                                             onTap: () => MediaRouter.openArtist(
                                               context,
@@ -2005,11 +1957,11 @@ class _AlbumScreenState extends State<AlbumScreen>
                                               mainAxisSize: MainAxisSize.min,
                                               children: [
                                                 SizedBox(
-                                                  width: 76,
-                                                  height: 76,
+                                                  width: releaseUnit(context, 94),
+                                                  height: releaseUnit(context, 94),
                                                   child: ClipOval(
                                                     child: ar.imageUrl.isNotEmpty
-                                                        ? _Img(ar.imageUrl, radius: 0)
+                                                        ? _Img(ar.imageUrl, radius: 0, targetSize: 256)
                                                         : DecoratedBox(
                                                             decoration: BoxDecoration(
                                                               color: Colors.white.withValues(
@@ -2027,16 +1979,14 @@ class _AlbumScreenState extends State<AlbumScreen>
                                                           ),
                                                   ),
                                                 ),
-                                                const SizedBox(height: 8),
+                                                SizedBox(height: releaseUnit(context, 6)),
                                                 Text(
                                                   ar.name,
-                                                  maxLines: 1,
+                                                  maxLines: 2,
                                                   overflow: TextOverflow.ellipsis,
                                                   textAlign: TextAlign.center,
-                                                  style: const TextStyle(
-                                                    color: Colors.white,
-                                                    fontSize: 13,
-                                                    fontWeight: FontWeight.w600,
+                                                  style: TextStyle(
+ color: Colors.white, fontSize: releaseUnit(context, 12), fontWeight: FontWeight.w400,
                                                     letterSpacing: -0.1,
                                                   ),
                                                 ),
@@ -2068,16 +2018,21 @@ class _AlbumScreenState extends State<AlbumScreen>
                   showBack: true,
                   scrollController: _sc,
                   revealOffset: heroSpace - 44,
-                  height: 36,
-                  horizontalMargin: 9,
+                  height: releaseUnit(context, 32),
+                  horizontalMargin: releaseUnit(context, 8.5),
+                  topPadding: math.max(top + 4, releaseUnit(context, 51)),
+                  backIcon: Icons.arrow_back_rounded, backIconSize: releaseUnit(context, 17),
+                  scrollBackdropTint: _tint,
                   showProfile: false,
                   onBack: () => Navigator.pop(context),
-                  onMore: () => _showMore(saved, cover),
+                  trailingWidth: releaseUnit(context, 74),
+                  trailing: MediaHeaderActions(scroll: _sc, revealOffset: heroSpace - 44,
+                    diameter: releaseUnit(context, 32), gap: releaseUnit(context, 10),
+                    glyphSize: releaseUnit(context, 17), verticalMenu: true,
+                    onMore: () => _showMore(saved, cover),
+                    onShare: () => SharePlus.instance.share(ShareParams(text: '$title – $_displayArtistName'))),
                 ),
               ),
-              ReleaseShareButton(scroll: _sc, onTap: () => SharePlus.instance.share(
-                ShareParams(text: '$title – $_displayArtistName'),
-              )),
             ],
       ),
     );
@@ -2087,10 +2042,7 @@ class _AlbumScreenState extends State<AlbumScreen>
 
   /// Tinted surface remains behind all scroll content.
   Widget _backdrop(Color base, double heroH) => Positioned.fill(
-    child: TweenAnimationBuilder<Color?>(
-      tween: ColorTween(end: base), duration: const Duration(milliseconds: 420),
-      builder: (_, color, __) => ReleasePageBackdrop(scroll: _sc, color: color ?? base, distance: heroH),
-    ),
+    child: ReleasePageBackdrop(scroll: _sc, color: base, distance: heroH),
   );
 
   /// Cover media: still image, with the optional video loop fading in over it.
@@ -2131,14 +2083,12 @@ class _AlbumScreenState extends State<AlbumScreen>
   ) => Positioned(
     top: 0, left: 0, right: 0, height: heroH,
     child: IgnorePointer(child: ClipRect(child: ReleaseScrollArt(
-      scroll: _sc, distance: artTop + insetH, parallax: 0.78,
+      scroll: _sc, distance: heroH,
       child: Align(alignment: Alignment.topCenter, child: Padding(
         padding: EdgeInsets.only(top: artTop),
         child: SizedBox(width: insetW, height: insetH,
-          child: DecoratedBox(
-            decoration: BoxDecoration(borderRadius: BorderRadius.circular(11),
-              boxShadow: const [BoxShadow(color: Color(0x25000000), blurRadius: 18, offset: Offset(0, 8))]),
-            child: ClipRRect(borderRadius: BorderRadius.circular(11),
+          child: ReleaseArtworkHalo(color: _tint,
+            child: ClipRRect(borderRadius: BorderRadius.circular(releaseUnit(context, 11)),
               child: AnimatedSwitcher(duration: const Duration(milliseconds: 240),
                 child: SizedBox.expand(key: ValueKey(url), child: _cover(url, 0))),
             ),
@@ -2173,15 +2123,16 @@ class _TrackRow extends StatelessWidget {
     scale: 0.985,
     onTap: onTap,
     child: SizedBox(
-      height: showArtist ? 53 : 43,
+      height: math.max(releaseUnit(context, showArtist ? 52 : 41),
+        releaseTextRoom(context, 14, 1) + (showArtist ? releaseTextRoom(context, 11.5, 1) : 0) + 8),
       child: Stack(
         children: [
           Padding(
-            padding: const EdgeInsets.only(left: 17, right: 8),
+            padding: EdgeInsets.only(left: releaseUnit(context, 17), right: releaseUnit(context, 8)),
             child: Row(
               children: [
                 SizedBox(
-                  width: 26,
+                  width: releaseUnit(context, 26),
                   child: AnimatedSwitcher(
                     duration: const Duration(milliseconds: 350),
                     switchInCurve: _spring,
@@ -2204,12 +2155,12 @@ class _TrackRow extends StatelessWidget {
                                   )
                                 : Text(
                                     '${index + 1}',
-                                    style: const TextStyle(
+                                    style: TextStyle(
                                       fontFamily: 'SF Pro',
                                       color: AppColors.textSecondary,
-                                      fontSize: 14,
+                                      fontSize: releaseUnit(context, 14),
                                       fontWeight: FontWeight.w400,
-                                      fontFeatures: [
+                                      fontFeatures: const [
                                         FontFeature.tabularFigures(),
                                       ],
                                     ),
@@ -2227,7 +2178,7 @@ class _TrackRow extends StatelessWidget {
                         style: TextStyle(
                           fontFamily: 'SF Pro',
                           color: current ? AppColors.accent : Colors.white,
-                          fontSize: 15,
+                          fontSize: releaseUnit(context, 14),
                           fontWeight: FontWeight.w400,
                           letterSpacing: -0.2,
                         ),
@@ -2250,10 +2201,10 @@ class _TrackRow extends StatelessWidget {
                             MediaNormalizer.formatArtists(track.artist),
                             maxLines: 1,
                             overflow: TextOverflow.ellipsis,
-                            style: const TextStyle(
+                            style: TextStyle(
                               fontFamily: 'SF Pro',
-                              color: AppColors.textSecondary,
-                              fontSize: 12,
+                              color: Colors.white70,
+                              fontSize: releaseUnit(context, 11.5),
                               fontWeight: FontWeight.w400,
                             ),
                           ),
@@ -2272,7 +2223,7 @@ class _TrackRow extends StatelessWidget {
                     child: Icon(
                       Icons.more_vert_rounded,
                       color: Colors.white.withValues(alpha: 0.6),
-                      size: 20,
+                      size: releaseUnit(context, 16),
                     ),
                   ),
                 ),
@@ -2280,10 +2231,10 @@ class _TrackRow extends StatelessWidget {
             ),
           ),
           Positioned(
-            left: 17,
-            right: 17,
+            left: releaseUnit(context, 17),
+            right: releaseUnit(context, 17),
             bottom: 0,
-            child: Container(height: 0.5, color: AppColors.hairline),
+            child: Container(height: 0.5, color: Colors.white.withValues(alpha: .13)),
           ),
         ],
       ),
@@ -2353,19 +2304,20 @@ class _VideoShelf extends StatelessWidget {
 
   @override
   Widget build(BuildContext context) {
-    final w = math.min(MediaQuery.sizeOf(context).width * 0.72, 320.0);
+    final w = releaseUnit(context, 302);
     return SizedBox(
-      height: (w * 9 / 16) + 54,
+      height: releaseShelfHeight(context, w * 9 / 16),
       child: ListView.builder(
         scrollDirection: Axis.horizontal,
-        padding: const EdgeInsets.symmetric(horizontal: 20),
-        physics: const BouncingScrollPhysics(),
+        padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
+        physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: w + releaseUnit(context, 10)),
+        itemExtent: w + releaseUnit(context, 10),
         itemCount: videos.length,
         itemBuilder: (ctx, i) {
           final t = videos[i];
           return Container(
             width: w,
-            margin: const EdgeInsets.only(right: 14),
+            margin: EdgeInsets.only(right: releaseUnit(context, 10)),
             child: _AlbumVideoCard(
               track: t,
               onTap: () => onTap(t),
@@ -2393,29 +2345,10 @@ class _AlbumVideoCard extends StatelessWidget {
         children: [
           AspectRatio(
             aspectRatio: 16 / 9,
-            child: DecoratedBox(
-              decoration: BoxDecoration(
-                borderRadius: BorderRadius.circular(10),
-                boxShadow: [
-                  BoxShadow(
-                    color: Colors.black.withValues(alpha: 0.35),
-                    blurRadius: 10,
-                    offset: const Offset(0, 4),
-                  ),
-                ],
-              ),
-              child: ClipRRect(
-                borderRadius: BorderRadius.circular(10),
-                child: _Img(
-                  track.coverUrl,
-                  radius: 0,
-                  fallbackVideoId: track.id,
-                  targetSize: 400,
-                ),
-              ),
-            ),
+            child: _Img(track.coverUrl, radius: releaseUnit(context, 4),
+              fallbackVideoId: track.id, targetSize: 720, widescreen: true),
           ),
-          const SizedBox(height: 7),
+          SizedBox(height: releaseUnit(context, 5)),
           Text(
             MediaNormalizer.cleanVideoTitle(
               track.title,
@@ -2423,10 +2356,10 @@ class _AlbumVideoCard extends StatelessWidget {
             ),
             maxLines: 1,
             overflow: TextOverflow.ellipsis,
-            style: const TextStyle(
+            style: TextStyle(
               color: Colors.white,
-              fontSize: 13.5,
-              fontWeight: FontWeight.w600,
+              fontSize: releaseUnit(context, 12.5),
+              fontWeight: FontWeight.w400,
               letterSpacing: -0.15,
             ),
           ),
@@ -2438,9 +2371,9 @@ class _AlbumVideoCard extends StatelessWidget {
               MediaNormalizer.formatArtists(track.artist),
               maxLines: 1,
               overflow: TextOverflow.ellipsis,
-              style: const TextStyle(
-                color: AppColors.textSecondary,
-                fontSize: 12.0,
+              style: TextStyle(
+                color: Colors.white70,
+                fontSize: releaseUnit(context, 11.5),
                 fontWeight: FontWeight.w400,
               ),
             ),
@@ -2462,14 +2395,15 @@ class _ReleaseShelf extends StatelessWidget {
   final String? label;
   @override
   Widget build(BuildContext context) {
-    final w = MediaQuery.sizeOf(context).width;
-    final ext = (w * 0.435).clamp(135.0, 210.0).toDouble() + 12;
-    return SizedBox(height: ext + 43, child: ListView.builder(
+    final width = releaseUnit(context, 146);
+    final gap = releaseUnit(context, 10);
+    final ext = width + gap;
+    return SizedBox(height: releaseShelfHeight(context, width), child: ListView.builder(
       scrollDirection: Axis.horizontal,
-      padding: const EdgeInsets.symmetric(horizontal: 17),
-      physics: const BouncingScrollPhysics(),
+      padding: EdgeInsets.only(left: releaseUnit(context, 17), right: releaseUnit(context, 7)),
+      physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: ext),
       itemExtent: ext, itemCount: items.length, addAutomaticKeepAlives: false,
-      itemBuilder: (_, i) => Padding(padding: const EdgeInsets.only(right: 12),
+      itemBuilder: (_, i) => Padding(padding: EdgeInsets.only(right: gap),
         child: _ReleaseCard(item: items[i], showArtist: showArtist, label: label,
           onTap: () => onTap(items[i]))),
     ));
@@ -2491,14 +2425,14 @@ class _ReleaseCard extends StatelessWidget {
     ].join(' · ');
     return _Press(onTap: onTap, scale: 0.97, child: Column(
       crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
-        AspectRatio(aspectRatio: 1, child: _Img(item.cover, radius: 7)),
-        const SizedBox(height: 6),
-        Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
-          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500, height: 1.15)),
+        AspectRatio(aspectRatio: 1, child: _Img(item.cover, radius: releaseUnit(context, 4), targetSize: 400)),
+        SizedBox(height: releaseUnit(context, 5)),
+        Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
+          style: TextStyle(color: Colors.white, fontSize: releaseUnit(context, 12.5), fontWeight: FontWeight.w400, height: 1.25)),
         if (metadata.isNotEmpty) ...[
           const SizedBox(height: 2),
           Text(metadata, maxLines: 1, overflow: TextOverflow.ellipsis,
-            style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
+            style: TextStyle(color: Colors.white70, fontSize: releaseUnit(context, 11.5), height: 1.25)),
         ],
       ],
     ));
@@ -2523,15 +2457,18 @@ class _ReleaseGridPageState extends State<_ReleaseGridPage> {
     backgroundColor: AppColors.bg,
     body: Stack(children: [
       GridView.builder(controller: _scroll, physics: const BouncingScrollPhysics(),
-        padding: EdgeInsets.fromLTRB(17, math.max(54.0, MediaQuery.paddingOf(context).top + 4) + 54, 17, 180 + MediaQuery.paddingOf(context).bottom),
-        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 225,
-          crossAxisSpacing: 13, mainAxisSpacing: 18, childAspectRatio: 0.69),
+        padding: EdgeInsets.fromLTRB(releaseUnit(context, 17), math.max(releaseUnit(context, 51), MediaQuery.paddingOf(context).top + 4) + releaseUnit(context, 44), releaseUnit(context, 17), 180 + MediaQuery.paddingOf(context).bottom),
+        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2,
+          crossAxisSpacing: releaseUnit(context, 10), mainAxisSpacing: releaseUnit(context, 14),
+          mainAxisExtent: releaseShelfHeight(context, (MediaQuery.sizeOf(context).width - releaseUnit(context, 44)) / 2)),
         itemCount: widget.items.length,
         itemBuilder: (ctx, i) => _ReleaseCard(item: widget.items[i], onTap: () => widget.onOpen(ctx, widget.items[i])),
       ),
       Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
         title: widget.title, showBack: true, showProfile: false, alwaysShowTitle: true,
-        scrollController: _scroll, height: 36, horizontalMargin: 9,
+        scrollController: _scroll, height: releaseUnit(context, 32), horizontalMargin: releaseUnit(context, 8.5),
+        topPadding: math.max(MediaQuery.paddingOf(context).top + 4, releaseUnit(context, 51)),
+        backIcon: Icons.arrow_back_rounded, backIconSize: releaseUnit(context, 17),
         onBack: () => Navigator.maybePop(context),
       )),
     ]),
diff --git a/mobile/lib/views/details/category_screen.dart b/mobile/lib/views/details/category_screen.dart
index 8552f1c..85a612e 100644
--- a/mobile/lib/views/details/category_screen.dart
+++ b/mobile/lib/views/details/category_screen.dart
@@ -1,3 +1,4 @@
+import 'dart:math' as math;
 import 'package:flutter/cupertino.dart' show CupertinoIcons;
 import 'package:flutter/material.dart';
 import 'package:flutter/physics.dart';
@@ -7,6 +8,8 @@ import 'package:share_plus/share_plus.dart';
 
 import '../../design_system/tokens/app_colors.dart';
 import '../../design_system/widgets/equalizer_bars.dart';
+import '../../design_system/widgets/apple_glass.dart';
+import '../../design_system/widgets/media_action_surface.dart';
 import '../../design_system/widgets/zen_dropdown.dart';
 import '../../design_system/zen.dart';
 import '../../models/playback_context.dart';
@@ -25,7 +28,7 @@ import 'release_page_motion.dart';
 // Primitives
 // ═════════════════════════════════════════════════════════════════════════════
 
-const _kPressSpring = SpringDescription(mass: 1, stiffness: 430, damping: 36);
+const _kPressSpring = SpringDescription(mass: 1, stiffness: 430, damping: 38);
 
 TextStyle _display({
   double size = 20,
@@ -38,6 +41,7 @@ TextStyle _display({
   fontWeight: weight,
   color: color,
   letterSpacing: spacing,
+  height: 1.25,
 );
 
 TextStyle _body({
@@ -50,6 +54,7 @@ TextStyle _body({
   fontWeight: weight,
   color: color,
   letterSpacing: -0.1,
+  height: 1.25,
 );
 
 /// Spring press feedback.
@@ -71,7 +76,7 @@ class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
 
   void _to(double v) {
     if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
-    _c.animateWith(SpringSimulation(_kPressSpring, _c.value, v, 0));
+    _c.animateWith(SpringSimulation(_kPressSpring, _c.value, v, _c.velocity));
   }
 
   @override
@@ -105,11 +110,15 @@ class _Img extends StatelessWidget {
     this.radius = 6,
     this.circular = false,
     this.cacheWidth = 240,
+    this.widescreen = false,
+    this.videoId,
   });
   final String url;
   final double radius;
   final bool circular;
   final int cacheWidth;
+  final bool widescreen;
+  final String? videoId;
 
   @override
   Widget build(BuildContext context) {
@@ -123,6 +132,8 @@ class _Img extends StatelessWidget {
     );
     final img = ZenCachedArtwork(
       url: url,
+      fallbackVideoId: videoId,
+      isBanner: widescreen,
       targetSize: cacheWidth,
       memCacheWidth: cacheWidth,
       isArtistAvatar: circular,
@@ -178,16 +189,35 @@ class _CategoryScreenState extends State<CategoryScreen> {
   bool _loading = true;
   bool _expanded = false;
   int _loadToken = 0;
-  late final Color _seedColor = _computeSeed();
+  Color _artColor = const Color(0xFF252527);
+  String? _paletteKey;
+
+  String get _heroArtwork => _tracks.map((t) => t.coverUrl.trim()).firstWhere(
+    (url) => url.isNotEmpty, orElse: () => '');
+
+  Future<void> _refreshPalette() async {
+    final url = _heroArtwork;
+    if (_paletteKey == url) return;
+    _paletteKey = url;
+    if (url.isEmpty) return;
+    final color = await ReleaseArtworkPalette.load(url);
+    if (mounted && _paletteKey == url && color != null) setState(() => _artColor = ReleaseArtworkPalette.categoryBody(color));
+  }
 
   @override
   void initState() {
     super.initState();
+    final colors = widget.colors;
+    if (colors != null && colors.isNotEmpty) {
+      final h = HSLColor.fromColor(colors.first);
+      _artColor = h.withLightness((h.lightness * .57).clamp(.105, .28).toDouble()).toColor();
+    }
 
     final init = widget.initialTracks;
     if (init != null && init.isNotEmpty) {
       _tracks = init;
       _loading = false;
+      _refreshPalette();
       _resolveArtistAvatars(init);
       _loadExtras();
     } else {
@@ -313,6 +343,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
         _tracks = r;
         _loading = false;
       });
+      _refreshPalette();
       _resolveArtistAvatars(r);
       _loadExtras();
     } catch (_) {
@@ -326,45 +357,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
     super.dispose();
   }
 
-  Color _computeSeed() {
-    if (widget.colors != null && widget.colors!.isNotEmpty) {
-      return widget.colors!.first;
-    }
-    final t = widget.title.toLowerCase();
-    if (t.contains('chill') || t.contains('relax') || t.contains('peace')) {
-      return const Color(0xFF0EA5E9);
-    }
-    if (t.contains('romantic') || t.contains('romance') || t.contains('love')) {
-      return const Color(0xFFF43F5E);
-    }
-    if (t.contains('party') || t.contains('dance') || t.contains('club')) {
-      return const Color(0xFFA855F7);
-    }
-    if (t.contains('focus') || t.contains('study') || t.contains('calm')) {
-      return const Color(0xFF3B82F6);
-    }
-    if (t.contains('workout') || t.contains('gym') || t.contains('energy')) {
-      return const Color(0xFFEA580C);
-    }
-    if (t.contains('feel good') || t.contains('happy')) {
-      return const Color(0xFFF59E0B);
-    }
-    if (t.contains('sad') || t.contains('heartbreak')) {
-      return const Color(0xFF64748B);
-    }
-    if (t.contains('rock') || t.contains('metal')) {
-      return const Color(0xFFE11D48);
-    }
-    if (t.contains('devotional') || t.contains('spiritual')) {
-      return const Color(0xFFFB923C);
-    }
-    return HSLColor.fromAHSL(
-      1,
-      (widget.title.hashCode.abs() % 360).toDouble(),
-      0.45,
-      0.50,
-    ).toColor();
-  }
+
 
   // ── Actions ────────────────────────────────────────────────────────────────
 
@@ -468,8 +461,8 @@ class _CategoryScreenState extends State<CategoryScreen> {
     final mq = MediaQuery.of(context);
     final w = mq.size.width;
     final top = mq.padding.top;
-    final art = (w * 0.86).clamp(230.0, 440.0);
-    final base = Color.lerp(_seedColor, Colors.black, 0.67)!;
+    final art = math.max(top + releaseUnit(context, 300), releaseUnit(context, 342));
+    final base = _artColor;
 
     final activeId = context.select<PlayerState, String?>(
       (p) => p.currentTrack?.id,
@@ -480,7 +473,13 @@ class _CategoryScreenState extends State<CategoryScreen> {
       backgroundColor: base,
       body: Stack(
         children: [
-          Positioned.fill(child: ReleasePageBackdrop(scroll: _scroll, color: base, distance: art + top)),
+          Positioned.fill(child: ReleasePageBackdrop(scroll: _scroll, color: base, distance: art)),
+          _essentialsSurface(art),
+          Positioned(top: 0, left: 0, right: 0, height: art,
+            child: IgnorePointer(child: ClipRect(child: ReleaseScrollArt(
+              scroll: _scroll, distance: art,
+              child: _buildHeroArtwork(top, art),
+            )))),
           // 1. Scroll content
           CustomScrollView(
             controller: _scroll,
@@ -488,14 +487,14 @@ class _CategoryScreenState extends State<CategoryScreen> {
               parent: AlwaysScrollableScrollPhysics(),
             ),
             slivers: [
-              SliverToBoxAdapter(child: _buildHead(w, top, art)),
+              SliverToBoxAdapter(child: _buildHead(art)),
               if (_loading)
                 const SliverToBoxAdapter(child: _ListSkeleton())
               else if (_tracks.isEmpty)
                 SliverToBoxAdapter(child: _buildEmpty())
               else ...[
                 SliverFixedExtentList(
-                  itemExtent: 52,
+                  itemExtent: math.max(releaseUnit(context, 48), releaseTextRoom(context, 14, 1) + releaseTextRoom(context, 11.5, 1) + 8),
                   delegate: SliverChildBuilderDelegate((context, i) {
                     final t = _tracks[i];
                     final cur = _isActive(t, activeId);
@@ -541,70 +540,104 @@ class _CategoryScreenState extends State<CategoryScreen> {
               showBack: true,
               showProfile: false,
               scrollController: _scroll,
-              revealOffset: top + art - 26,
-              height: 36,
-              horizontalMargin: 9,
+              revealOffset: art - releaseUnit(context, 44),
+              height: releaseUnit(context, 32),
+              horizontalMargin: releaseUnit(context, 8.5),
+              topPadding: math.max(top + 4, releaseUnit(context, 51)),
+              backIcon: Icons.arrow_back_rounded, backIconSize: releaseUnit(context, 17),
+              scrollBackdropTint: base,
               onBack: () => Navigator.maybePop(context),
-              onMore: _menu,
+              trailingWidth: releaseUnit(context, 74),
+              trailing: MediaHeaderActions(scroll: _scroll, revealOffset: art - releaseUnit(context, 44),
+                diameter: releaseUnit(context, 32), gap: releaseUnit(context, 10),
+                glyphSize: releaseUnit(context, 17), verticalMenu: true,
+                onMore: _menu, onShare: () => SharePlus.instance.share(ShareParams(text: widget.title))),
             ),
           ),
-          ReleaseShareButton(scroll: _scroll, onTap: () => SharePlus.instance.share(
-            ShareParams(text: widget.title),
-          )),
         ],
       ),
     );
   }
 
-  /// Full-width Essentials treatment. The actual category title remains below.
-  Widget _buildHead(double w, double top, double art) {
-    final desc = widget.description?.trim();
-    final base = Color.lerp(_seedColor, Colors.black, 0.67)!;
-    final bright = Color.lerp(_seedColor, Colors.white, 0.57)!;
-    final artwork = _tracks.map((t) => t.coverUrl.trim()).firstWhere(
-      (url) => url.isNotEmpty, orElse: () => '',
+  /// The warm gradient ends beneath the controls, not at the portrait edge.
+  /// Scroll it with the content; the portrait has its own delayed blur layer.
+  Widget _essentialsSurface(double art) {
+    final height = art + releaseUnit(context, 136);
+    return Positioned(top: 0, left: 0, right: 0, height: height,
+      child: IgnorePointer(child: AnimatedBuilder(animation: _scroll,
+        child: TweenAnimationBuilder<Color?>(
+          tween: ColorTween(end: _artColor),
+          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 360),
+          builder: (_, tint, __) {
+            final base = tint ?? _artColor;
+            final bright = ReleaseArtworkPalette.hero(base);
+            return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
+              begin: Alignment.topCenter, end: Alignment.bottomCenter,
+              colors: [Color.lerp(bright, base, .20)!, bright, bright, base],
+              stops: const [0, .20, .60, 1],
+            )));
+          },
+        ),
+        builder: (_, surface) {
+          final offset = _scroll.hasClients ? math.max(0.0, _scroll.offset) : 0.0;
+          if (offset >= height) return const SizedBox.shrink();
+          final fade = ((offset - art * .45) / (art * .37)).clamp(0.0, 1.0).toDouble();
+          return Transform.translate(offset: Offset(0, -offset), child: Opacity(
+            opacity: 1 - Curves.easeInOut.transform(fade), child: surface));
+        },
+      )),
     );
+  }
+
+  /// The reference uses a 297 x 219 inset portrait at y=81 (360-unit screen).
+  /// There is no editorial portrait in CategoryScreen's data, so use its
+  /// existing track artwork without manufacturing an artist image.
+  Widget _buildHeroArtwork(double top, double art) {
+    final artwork = _heroArtwork;
+    final artTop = math.max(top + releaseUnit(context, 41), releaseUnit(context, 81));
+    return TweenAnimationBuilder<Color?>(
+      tween: ColorTween(end: _artColor),
+      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 360),
+      builder: (_, tint, __) => Stack(fit: StackFit.expand, children: [
+        Positioned(top: artTop, left: releaseUnit(context, 31), right: releaseUnit(context, 31),
+          height: math.max(0.0, art - artTop - releaseUnit(context, 42)),
+          child: EssentialsArtwork(key: ValueKey(artwork), artworkUrl: artwork,
+            color: ReleaseArtworkPalette.hero(tint ?? _artColor))),
+      ]),
+    );
+  }
+
+  Widget _buildHead(double art) {
+    final desc = widget.description?.trim();
+    final base = _artColor;
     return Column(mainAxisSize: MainAxisSize.min, children: [
-      SizedBox(
-        height: top + art,
-        width: double.infinity,
-        child: ClipRect(child: ReleaseScrollArt(
-          scroll: _scroll, distance: art, parallax: -0.20,
-          child: Stack(fit: StackFit.expand, children: [
-            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
-              begin: Alignment.topCenter, end: Alignment.bottomCenter,
-              colors: [Color.lerp(bright, base, 0.22)!, bright, bright, base],
-              stops: const [0, 0.22, 0.68, 1],
-            ))),
-            Padding(padding: EdgeInsets.fromLTRB(30, top + 48, 30, art * 0.20),
-              child: EssentialsArtwork(artworkUrl: artwork, color: bright)),
-          ]),
-        )),
-      ),
-      Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 14), child: Column(
+      SizedBox(height: art),
+      Padding(padding: EdgeInsets.fromLTRB(releaseUnit(context, 14), releaseUnit(context, 4), releaseUnit(context, 14), releaseUnit(context, 14)), child: Column(
         children: [
           Text(widget.title, textAlign: TextAlign.center,
-            style: _display(size: 17, weight: FontWeight.w600, spacing: -0.25)),
+            style: _display(size: releaseUnit(context, 16), weight: FontWeight.w500, spacing: -0.15)),
           if (widget.subtitle.trim().isNotEmpty) ...[
             const SizedBox(height: 3),
             Text(widget.subtitle, textAlign: TextAlign.center,
-              style: _body(size: 16, weight: FontWeight.w400, color: Colors.white)),
+              style: _body(size: releaseUnit(context, 16), weight: FontWeight.w400, color: Colors.white)),
           ],
-          const SizedBox(height: 16),
+          SizedBox(height: releaseUnit(context, 16)),
           Row(mainAxisAlignment: MainAxisAlignment.center, children: [
             _categoryAction(CupertinoIcons.shuffle, 'Shuffle', () => _play(0, shuffle: true)),
-            const SizedBox(width: 13),
+            SizedBox(width: releaseUnit(context, 10.5)),
             _Press(onTap: _tracks.isEmpty ? null : () => _play(0), scale: 0.95,
-              child: Container(width: 136, height: 41,
-                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
+              child: AppleGlass(borderRadius: BorderRadius.circular(releaseUnit(context, 21)),
+                shadow: false, overrideBaseColor: 'white',
+                child: Container(width: releaseUnit(context, 136), height: releaseUnit(context, 41),
+                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .9), borderRadius: BorderRadius.circular(releaseUnit(context, 21))),
                 child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
-                  Icon(CupertinoIcons.play_fill, size: 15, color: base),
+                  Icon(CupertinoIcons.play_fill, size: releaseUnit(context, 14), color: base),
                   const SizedBox(width: 7),
-                  Text('Play', style: _body(size: 15, weight: FontWeight.w600, color: base)),
+                  Text('Play', style: _body(size: releaseUnit(context, 14), weight: FontWeight.w600, color: base)),
                 ]),
-              )),
-            const SizedBox(width: 13),
-            _categoryAction(CupertinoIcons.text_badge_plus, 'Add to Queue', _queueAll),
+              ))),
+            SizedBox(width: releaseUnit(context, 10.5)),
+            _categoryAction(CupertinoIcons.plus, 'Add to Queue', _queueAll),
           ]),
           if (desc != null && desc.isNotEmpty) ...[
             const SizedBox(height: 14),
@@ -625,14 +658,20 @@ class _CategoryScreenState extends State<CategoryScreen> {
     ]);
   }
 
-  Widget _categoryAction(IconData icon, String label, VoidCallback action) => Tooltip(
-    message: label, child: Semantics(button: true, label: label, child: _Press(
-      onTap: _tracks.isEmpty ? null : action, scale: 0.94,
-      child: Container(width: 41, height: 41, alignment: Alignment.center,
-        decoration: const BoxDecoration(color: Color(0x18FFFFFF), shape: BoxShape.circle),
-        child: Icon(icon, size: 17, color: Colors.white)),
-    )),
-  );
+  Widget _categoryAction(IconData icon, String label, VoidCallback action) {
+    final d = releaseUnit(context, 41);
+    return Tooltip(message: label, child: Semantics(button: true, label: label,
+      child: _Press(onTap: _tracks.isEmpty ? null : action, scale: .95,
+        child: SizedBox.square(dimension: math.max(44.0, d), child: Center(
+          child: AppleGlass(borderRadius: BorderRadius.circular(d / 2),
+            shadow: false, tint: const Color(0x55FFFFFF),
+            child: SizedBox.square(dimension: d, child: Center(
+              child: Icon(icon, size: releaseUnit(context, 17), color: Colors.white))),
+          ),
+        )),
+      ),
+    ));
+  }
 
   List<Widget> _buildFeatured(double w) {
     final seen = <String>{};
@@ -651,31 +690,26 @@ class _CategoryScreenState extends State<CategoryScreen> {
     }
     if (artists.length < 2) return const [];
 
-    final size = (w * 0.42).clamp(150.0, 190.0);
-    final itemExtent = size + 18.0;
+    final size = releaseUnit(context, 94);
+    final itemExtent = size + releaseUnit(context, 10);
 
     return [
       const SliverToBoxAdapter(child: SizedBox(height: 32)),
-      const SliverToBoxAdapter(
-        child: Padding(
-          padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
-          child: _FeaturedTitle(),
-        ),
-      ),
+      SliverToBoxAdapter(child: _sectionHeader('Featured Artists')),
       SliverToBoxAdapter(
         child: SizedBox(
-          height: size + 62,
+          height: releaseShelfHeight(context, size, people: true),
           child: ListView.builder(
             scrollDirection: Axis.horizontal,
-            physics: const BouncingScrollPhysics(),
-            padding: const EdgeInsets.symmetric(horizontal: 20),
+            physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: itemExtent),
+            padding: EdgeInsets.only(left: releaseUnit(context, 17), right: releaseUnit(context, 7)),
             itemCount: artists.length,
             itemExtent: itemExtent,
             addAutomaticKeepAlives: false,
             itemBuilder: (context, i) {
               final a = artists[i];
               return Padding(
-                padding: const EdgeInsets.only(right: 18),
+                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
                 child: _Press(
                   scale: 0.95,
                   onTap: () {
@@ -698,13 +732,6 @@ class _CategoryScreenState extends State<CategoryScreen> {
                         height: size,
                         decoration: BoxDecoration(
                           shape: BoxShape.circle,
-                          boxShadow: [
-                            BoxShadow(
-                              color: Colors.black.withValues(alpha: 0.30),
-                              blurRadius: 14,
-                              offset: const Offset(0, 5),
-                            ),
-                          ],
                         ),
                         child: DecoratedBox(
                           position: DecorationPosition.foreground,
@@ -716,7 +743,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
                             ),
                           ),
                           child: a.avatar.isNotEmpty
-                              ? _Img(a.avatar, circular: true, cacheWidth: 480)
+                              ? _Img(a.avatar, circular: true, cacheWidth: 256)
                               : ClipOval(
                                   child: DecoratedBox(
                                     decoration: const BoxDecoration(
@@ -740,23 +767,18 @@ class _CategoryScreenState extends State<CategoryScreen> {
                                 ),
                         ),
                       ),
-                      const SizedBox(height: 12),
+                      SizedBox(height: releaseUnit(context, 6)),
                       Text(
                         a.name,
-                        maxLines: 1,
+                        maxLines: 2,
                         overflow: TextOverflow.ellipsis,
                         textAlign: TextAlign.center,
                         style: _display(
-                          size: 15.5,
-                          weight: FontWeight.w600,
+                          size: releaseUnit(context, 12),
+                          weight: FontWeight.w400,
                           spacing: -0.2,
                         ),
                       ),
-                      const SizedBox(height: 2),
-                      Text(
-                        'Artist',
-                        style: _body(size: 13, color: AppColors.textTertiary),
-                      ),
                     ],
                   ),
                 ),
@@ -769,16 +791,16 @@ class _CategoryScreenState extends State<CategoryScreen> {
   }
 
   Widget _sectionHeader(String title) => Padding(
-    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
+    padding: EdgeInsets.fromLTRB(releaseUnit(context, 17), 0, releaseUnit(context, 17), releaseUnit(context, 12)),
     child: Text(
       title,
-      style: _display(size: 21, weight: FontWeight.w700, spacing: -0.3),
+      style: _display(size: releaseUnit(context, 18), weight: FontWeight.w700, spacing: -0.3),
     ),
   );
 
   List<Widget> _buildVideoSection(double w) {
     if (_videos.isEmpty) return const [];
-    final cardW = (w * 0.62).clamp(200.0, 260.0);
+    final cardW = releaseUnit(context, 302);
     final cardH = cardW * 9 / 16;
 
     return [
@@ -786,16 +808,17 @@ class _CategoryScreenState extends State<CategoryScreen> {
       SliverToBoxAdapter(child: _sectionHeader('Music Videos')),
       SliverToBoxAdapter(
         child: SizedBox(
-          height: cardH + 54,
+          height: releaseShelfHeight(context, cardH),
           child: ListView.builder(
             scrollDirection: Axis.horizontal,
-            physics: const BouncingScrollPhysics(),
-            padding: const EdgeInsets.symmetric(horizontal: 20),
+            physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: cardW + releaseUnit(context, 10)),
+            padding: EdgeInsets.only(left: releaseUnit(context, 17), right: releaseUnit(context, 7)),
             itemCount: _videos.length,
+            itemExtent: cardW + releaseUnit(context, 10),
             itemBuilder: (context, i) {
               final v = _videos[i];
               return Padding(
-                padding: const EdgeInsets.only(right: 14),
+                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
                 child: SizedBox(
                   width: cardW,
                   child: _Press(
@@ -824,23 +847,23 @@ class _CategoryScreenState extends State<CategoryScreen> {
                           child: DecoratedBox(
                             position: DecorationPosition.foreground,
                             decoration: BoxDecoration(
-                              borderRadius: BorderRadius.circular(12),
+                              borderRadius: BorderRadius.circular(releaseUnit(context, 4)),
                               border: Border.all(
                                 color: Colors.white.withValues(alpha: 0.12),
                                 width: 0.75,
                               ),
                             ),
-                            child: _Img(v.coverUrl, radius: 12, cacheWidth: 520),
+                            child: _Img(v.coverUrl, radius: releaseUnit(context, 4), cacheWidth: 720, widescreen: true, videoId: v.id),
                           ),
                         ),
-                        const SizedBox(height: 8),
+                        SizedBox(height: releaseUnit(context, 5)),
                         Text(
                           v.title,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
                           style: _display(
-                            size: 14.5,
-                            weight: FontWeight.w600,
+                            size: releaseUnit(context, 12.5),
+                            weight: FontWeight.w400,
                             spacing: -0.2,
                           ),
                         ),
@@ -849,7 +872,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
                           v.artist,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
-                          style: _body(size: 12.5, color: AppColors.textTertiary),
+                          style: _body(size: releaseUnit(context, 11.5), weight: FontWeight.w400, color: Colors.white70),
                         ),
                       ],
                     ),
@@ -865,23 +888,24 @@ class _CategoryScreenState extends State<CategoryScreen> {
 
   List<Widget> _buildRelatedSongsSection() {
     if (_relatedSongs.isEmpty) return const [];
-    const size = 148.0;
+    final size = releaseUnit(context, 146);
 
     return [
       const SliverToBoxAdapter(child: SizedBox(height: 28)),
       SliverToBoxAdapter(child: _sectionHeader('More in ${widget.title}')),
       SliverToBoxAdapter(
         child: SizedBox(
-          height: size + 54,
+          height: releaseShelfHeight(context, size),
           child: ListView.builder(
             scrollDirection: Axis.horizontal,
-            physics: const BouncingScrollPhysics(),
-            padding: const EdgeInsets.symmetric(horizontal: 20),
+            physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: size + releaseUnit(context, 10)),
+            padding: EdgeInsets.only(left: releaseUnit(context, 17), right: releaseUnit(context, 7)),
             itemCount: _relatedSongs.length,
+            itemExtent: size + releaseUnit(context, 10),
             itemBuilder: (context, i) {
               final t = _relatedSongs[i];
               return Padding(
-                padding: const EdgeInsets.only(right: 14),
+                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
                 child: SizedBox(
                   width: size,
                   child: _Press(
@@ -910,23 +934,23 @@ class _CategoryScreenState extends State<CategoryScreen> {
                           child: DecoratedBox(
                             position: DecorationPosition.foreground,
                             decoration: BoxDecoration(
-                              borderRadius: BorderRadius.circular(10),
+                              borderRadius: BorderRadius.circular(releaseUnit(context, 4)),
                               border: Border.all(
                                 color: Colors.white.withValues(alpha: 0.10),
                                 width: 0.75,
                               ),
                             ),
-                            child: _Img(t.coverUrl, radius: 10, cacheWidth: 420),
+                            child: _Img(t.coverUrl, radius: releaseUnit(context, 4), cacheWidth: 400),
                           ),
                         ),
-                        const SizedBox(height: 8),
+                        SizedBox(height: releaseUnit(context, 5)),
                         Text(
                           t.title,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
                           style: _display(
-                            size: 14.5,
-                            weight: FontWeight.w600,
+                            size: releaseUnit(context, 12.5),
+                            weight: FontWeight.w400,
                             spacing: -0.2,
                           ),
                         ),
@@ -935,7 +959,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
                           t.artist,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
-                          style: _body(size: 12.5, color: AppColors.textTertiary),
+                          style: _body(size: releaseUnit(context, 11.5), weight: FontWeight.w400, color: Colors.white70),
                         ),
                       ],
                     ),
@@ -951,23 +975,24 @@ class _CategoryScreenState extends State<CategoryScreen> {
 
   List<Widget> _buildAlbumsSection() {
     if (_albums.isEmpty) return const [];
-    const size = 152.0;
+    final size = releaseUnit(context, 146);
 
     return [
       const SliverToBoxAdapter(child: SizedBox(height: 28)),
       SliverToBoxAdapter(child: _sectionHeader('Related Albums')),
       SliverToBoxAdapter(
         child: SizedBox(
-          height: size + 54,
+          height: releaseShelfHeight(context, size),
           child: ListView.builder(
             scrollDirection: Axis.horizontal,
-            physics: const BouncingScrollPhysics(),
-            padding: const EdgeInsets.symmetric(horizontal: 20),
+            physics: ReleaseSnapPhysics(parent: const BouncingScrollPhysics(), itemExtent: size + releaseUnit(context, 10)),
+            padding: EdgeInsets.only(left: releaseUnit(context, 17), right: releaseUnit(context, 7)),
             itemCount: _albums.length,
+            itemExtent: size + releaseUnit(context, 10),
             itemBuilder: (context, i) {
               final alb = _albums[i];
               return Padding(
-                padding: const EdgeInsets.only(right: 14),
+                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
                 child: SizedBox(
                   width: size,
                   child: _Press(
@@ -995,7 +1020,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
                           child: DecoratedBox(
                             position: DecorationPosition.foreground,
                             decoration: BoxDecoration(
-                              borderRadius: BorderRadius.circular(10),
+                              borderRadius: BorderRadius.circular(releaseUnit(context, 4)),
                               border: Border.all(
                                 color: Colors.white.withValues(alpha: 0.10),
                                 width: 0.75,
@@ -1003,19 +1028,19 @@ class _CategoryScreenState extends State<CategoryScreen> {
                             ),
                             child: _Img(
                               alb.coverUrl,
-                              radius: 10,
-                              cacheWidth: 420,
+                              radius: releaseUnit(context, 4),
+                              cacheWidth: 400,
                             ),
                           ),
                         ),
-                        const SizedBox(height: 8),
+                        SizedBox(height: releaseUnit(context, 5)),
                         Text(
                           alb.title,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
                           style: _display(
-                            size: 14.5,
-                            weight: FontWeight.w600,
+                            size: releaseUnit(context, 12.5),
+                            weight: FontWeight.w400,
                             spacing: -0.2,
                           ),
                         ),
@@ -1024,7 +1049,7 @@ class _CategoryScreenState extends State<CategoryScreen> {
                           alb.artist,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
-                          style: _body(size: 12.5, color: AppColors.textTertiary),
+                          style: _body(size: releaseUnit(context, 11.5), weight: FontWeight.w400, color: Colors.white70),
                         ),
                       ],
                     ),
@@ -1086,15 +1111,6 @@ class _CategoryScreenState extends State<CategoryScreen> {
 // Sub-components
 // ═════════════════════════════════════════════════════════════════════════════
 
-class _FeaturedTitle extends StatelessWidget {
-  const _FeaturedTitle();
-  @override
-  Widget build(BuildContext context) => Text(
-    'Featured Artists',
-    style: _display(size: 22, weight: FontWeight.w700, spacing: -0.6),
-  );
-}
-
 class _Row extends StatelessWidget {
   const _Row({
     required this.track,
@@ -1116,21 +1132,21 @@ class _Row extends StatelessWidget {
       child: Stack(
         children: [
           Padding(
-            padding: const EdgeInsets.only(left: 14),
+            padding: EdgeInsets.only(left: releaseUnit(context, 14)),
             child: Row(
               children: [
                 SizedBox(
-                  width: 40,
-                  height: 40,
+                  width: releaseUnit(context, 40),
+                  height: releaseUnit(context, 40),
                   child: Stack(
                     fit: StackFit.expand,
                     children: [
-                      _Img(track.coverUrl, radius: 6),
+                      _Img(track.coverUrl, radius: releaseUnit(context, 4), cacheWidth: 160),
                       if (current)
                         Container(
                           decoration: BoxDecoration(
                             color: Colors.black.withValues(alpha: 0.5),
-                            borderRadius: BorderRadius.circular(6),
+                            borderRadius: BorderRadius.circular(releaseUnit(context, 4)),
                           ),
                           alignment: Alignment.center,
                           child: _EqBars(playing: playing),
@@ -1138,7 +1154,7 @@ class _Row extends StatelessWidget {
                     ],
                   ),
                 ),
-                const SizedBox(width: 10),
+                SizedBox(width: releaseUnit(context, 10.5)),
                 Expanded(
                   child: Column(
                     mainAxisAlignment: MainAxisAlignment.center,
@@ -1149,18 +1165,18 @@ class _Row extends StatelessWidget {
                         maxLines: 1,
                         overflow: TextOverflow.ellipsis,
                         style: _display(
-                          size: 14.5,
+                          size: releaseUnit(context, 14),
                           weight: FontWeight.w400,
                           spacing: -0.3,
                           color: current ? AppColors.accent : Colors.white,
                         ),
                       ),
-                      const SizedBox(height: 2),
+                      const SizedBox(height: 1),
                       Text(
                         MediaNormalizer.formatArtists(track.artist),
                         maxLines: 1,
                         overflow: TextOverflow.ellipsis,
-                        style: _body(size: 11.5, weight: FontWeight.w400, color: Colors.white60),
+                        style: _body(size: releaseUnit(context, 11.5), weight: FontWeight.w400, color: Colors.white70),
                       ),
                     ],
                   ),
@@ -1168,12 +1184,12 @@ class _Row extends StatelessWidget {
                 _Press(
                   scale: 0.88,
                   onTap: onMore,
-                  child: const Padding(
-                    padding: EdgeInsets.symmetric(horizontal: 13, vertical: 12),
+                  child: Padding(
+                    padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 13), vertical: releaseUnit(context, 10)),
                     child: Icon(
                       CupertinoIcons.ellipsis_vertical,
                       color: AppColors.textSecondary,
-                      size: 20,
+                      size: releaseUnit(context, 16),
                     ),
                   ),
                 ),
@@ -1182,10 +1198,10 @@ class _Row extends StatelessWidget {
           ),
           if (divider)
             Positioned(
-              left: 64,
-              right: 14,
+              left: releaseUnit(context, 64.5),
+              right: releaseUnit(context, 14),
               bottom: 0,
-              child: Container(height: 0.5, color: AppColors.hairline),
+              child: Container(height: 0.5, color: Colors.white.withValues(alpha: .13)),
             ),
         ],
       ),
diff --git a/mobile/lib/views/details/release_page_motion.dart b/mobile/lib/views/details/release_page_motion.dart
index 8b96d1c..10fcd83 100644
--- a/mobile/lib/views/details/release_page_motion.dart
+++ b/mobile/lib/views/details/release_page_motion.dart
@@ -1,11 +1,178 @@
 import 'dart:ui' as ui;
+import 'dart:async';
+import 'dart:io';
+import 'package:cached_network_image/cached_network_image.dart';
 import 'dart:math' as math;
 import 'package:flutter/services.dart';
+import 'package:flutter/physics.dart';
 import '../../design_system/widgets/apple_glass.dart';
 import 'package:flutter/material.dart';
 import '../../design_system/widgets/zen_cached_artwork.dart';
 
-/// Scroll-dependent page surface. Never moves out of the viewport.
+/// Shared artist/release geometry, normalized to the 360-unit reference.
+double releaseUnit(BuildContext context, double value) => value *
+    (MediaQuery.sizeOf(context).width / 360).clamp(.85, 1.25).toDouble();
+
+double releaseTextRoom(BuildContext context, double size, int lines) =>
+    MediaQuery.textScalerOf(context).scale(releaseUnit(context, size)) * 1.25 * lines;
+
+double releaseShelfHeight(BuildContext context, double imageHeight,
+    {bool people = false}) => imageHeight + (people
+      ? releaseTextRoom(context, 12, 2)
+      : releaseTextRoom(context, 12.5, 1) + releaseTextRoom(context, 11.5, 1))
+    + releaseUnit(context, 10);
+
+class ReleaseSnapPhysics extends ScrollPhysics {
+  const ReleaseSnapPhysics({super.parent, required this.itemExtent});
+  final double itemExtent;
+
+  @override
+  ReleaseSnapPhysics applyTo(ScrollPhysics? ancestor) =>
+      ReleaseSnapPhysics(parent: buildParent(ancestor), itemExtent: itemExtent);
+
+  @override
+  SpringDescription get spring => SpringDescription.withDampingRatio(
+    mass: 0.5,
+    stiffness: 120,
+    ratio: 1.05,
+  );
+
+  @override
+  Simulation? createBallisticSimulation(ScrollMetrics m, double velocity) {
+    if ((velocity <= 0 && m.pixels <= m.minScrollExtent) ||
+        (velocity >= 0 && m.pixels >= m.maxScrollExtent)) {
+      return super.createBallisticSimulation(m, velocity);
+    }
+    final page = m.pixels / itemExtent;
+    final tol = toleranceFor(m).velocity;
+    final t = velocity < -tol
+        ? page.floorToDouble()
+        : velocity > tol
+        ? page.ceilToDouble()
+        : page.roundToDouble();
+    final target = (t * itemExtent)
+        .clamp(m.minScrollExtent, m.maxScrollExtent)
+        .toDouble();
+    if ((target - m.pixels).abs() < 0.5) return null;
+    return ScrollSpringSimulation(
+      spring,
+      m.pixels,
+      target,
+      velocity,
+      tolerance: toleranceFor(m),
+    );
+  }
+
+  @override
+  bool get allowImplicitScrolling => false;
+}
+
+/// Artwork palette uses actual decoded pixels, not category names or mixed RGB.
+/// Cache successful results and share in-flight work across pages.
+class ReleaseArtworkPalette {
+  static final _cache = <String, Color>{};
+  static final _pending = <String, Future<Color?>>{};
+
+  static Future<Color?> load(String url, {String? videoId, bool wide = false}) {
+    final key = '$url|$videoId|$wide';
+    final cached = _cache[key];
+    if (cached != null) return Future.value(cached);
+    return _pending.putIfAbsent(key, () => Future<Color?>(() async {
+      try {
+        final candidates = ZenCachedArtwork.buildCandidates(url,
+          fallbackVideoId: videoId, targetSize: 128, isBanner: wide);
+        for (final candidate in candidates.take(4)) {
+          Color? color;
+          try { color = await _sample(candidate); } catch (_) {}
+          if (color != null) {
+            if (_cache.length >= 96) _cache.remove(_cache.keys.first);
+            _cache[key] = color;
+            return color;
+          }
+        }
+        return null;
+      } finally { _pending.remove(key); }
+    }));
+  }
+
+  static Future<Color?> _sample(String url) async {
+    final ImageProvider provider = url.startsWith('/') || url.startsWith('file://')
+        ? FileImage(File(url.replaceFirst('file://', '')))
+        : CachedNetworkImageProvider(url);
+    final stream = ResizeImage(provider, width: 32, height: 32).resolve(ImageConfiguration.empty);
+    final done = Completer<ui.Image?>();
+    final listener = ImageStreamListener((info, _) {
+      if (!done.isCompleted) done.complete(info.image.clone());
+    }, onError: (_, __) { if (!done.isCompleted) done.complete(null); });
+    ui.Image? image;
+    try {
+      stream.addListener(listener);
+      image = await done.future.timeout(const Duration(seconds: 4), onTimeout: () => null);
+      if (image == null) return null;
+      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
+      if (bytes == null) return null;
+      final weight = List<double>.filled(24, 0);
+      final sat = List<double>.filled(24, 0);
+      final light = List<double>.filled(24, 0);
+      final sinHue = List<double>.filled(24, 0);
+      final cosHue = List<double>.filled(24, 0);
+      double neutral = 0, neutralWeight = 0, chromaWeight = 0;
+      for (int i = 0; i < bytes.lengthInBytes; i += 4) {
+        if (bytes.getUint8(i + 3) < 160) continue;
+        final h = HSLColor.fromColor(Color.fromARGB(255, bytes.getUint8(i),
+          bytes.getUint8(i + 1), bytes.getUint8(i + 2)));
+        final l = h.lightness;
+        if (l < .035 || l > .96) continue;
+        neutral += l; neutralWeight++;
+        if (h.saturation < .14) continue;
+        // Keep deep reds and other dark chromatic backgrounds. Ignore
+        // white titles and neutral clothing instead of averaging into mud.
+        final w = math.pow(h.saturation, 1.6).toDouble() *
+          (l < .12 || l > .83 ? .40 : 1.0);
+        final k = (h.hue / 15).floor() % 24;
+        final rad = h.hue * math.pi / 180;
+        weight[k] += w; sat[k] += h.saturation * w; light[k] += l * w;
+        sinHue[k] += math.sin(rad) * w; cosHue[k] += math.cos(rad) * w;
+        chromaWeight += w;
+      }
+      if (neutralWeight == 0) return const Color(0xFF171719);
+      if (chromaWeight / neutralWeight < .055) {
+        final l = (neutral / neutralWeight * .52).clamp(.09, .23).toDouble();
+        return HSLColor.fromAHSL(1, 0, 0, l).toColor();
+      }
+      int best = 0;
+      double bestScore = -1;
+      for (int k = 0; k < 24; k++) {
+        final score = weight[(k + 23) % 24] + weight[k] * 2 + weight[(k + 1) % 24];
+        if (score > bestScore) { best = k; bestScore = score; }
+      }
+      final bins = [(best + 23) % 24, best, (best + 1) % 24];
+      double total = 0, ss = 0, ll = 0, x = 0, y = 0;
+      for (final k in bins) {
+        total += weight[k]; ss += sat[k]; ll += light[k];
+        x += cosHue[k]; y += sinHue[k];
+      }
+      if (total == 0) return null;
+      final hue = (math.atan2(y, x) * 180 / math.pi + 360) % 360;
+      return HSLColor.fromAHSL(1, hue, (ss / total * 1.12).clamp(0.0, .97).toDouble(),
+        (ll / total * .54).clamp(.115, .28).toDouble()).toColor();
+    } catch (_) { return null; }
+    finally { stream.removeListener(listener); image?.dispose(); }
+  }
+
+  static Color categoryBody(Color color) {
+    final h = HSLColor.fromColor(color);
+    return h.withLightness((h.lightness * .72).clamp(.09, .18).toDouble()).toColor();
+  }
+
+  /// Editorial hero and its body share one hue; no disconnected black gradient.
+  static Color hero(Color base) {
+    final h = HSLColor.fromColor(base);
+    return h.withLightness(.72).withSaturation((h.saturation * .72).clamp(0.0, .72).toDouble()).toColor();
+  }
+}
+
+/// Same continuous surface and late darkening used by the artist page.
 class ReleasePageBackdrop extends StatelessWidget {
   const ReleasePageBackdrop({super.key, required this.scroll,
     required this.color, required this.distance});
@@ -14,28 +181,39 @@ class ReleasePageBackdrop extends StatelessWidget {
   final double distance;
 
   @override
-  Widget build(BuildContext context) => AnimatedBuilder(
-    animation: scroll,
-    builder: (_, __) {
-      final offset = scroll.hasClients ? scroll.offset : 0.0;
-      final p = (offset / distance).clamp(0.0, 1.0).toDouble();
-      final e = Curves.easeInOut.transform(p);
-      final top = Color.lerp(color, Colors.black, 0.11 + e * 0.16)!;
-      final bottom = Color.lerp(color, Colors.black, 0.28 + e * 0.12)!;
-      return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
-        begin: Alignment.topCenter, end: Alignment.bottomCenter,
-        colors: [top, color, bottom], stops: const [0, 0.35, 1],
-      )));
-    },
+  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
+    tween: ColorTween(end: color), duration: MediaQuery.disableAnimationsOf(context)
+      ? Duration.zero : const Duration(milliseconds: 360),
+    builder: (_, tint, __) => AnimatedBuilder(animation: scroll, builder: (_, __) {
+      final o = scroll.hasClients ? scroll.offset : 0.0;
+      final p = ((o - distance * .82) / (distance * .65)).clamp(0.0, 1.0).toDouble();
+      return ColoredBox(color: Color.lerp(tint ?? color, Colors.black,
+        Curves.easeInOut.transform(p) * .24)!);
+    }),
+  );
+}
+
+/// A localized artwork-coloured bloom behind the square cover, not a
+/// viewport-wide gradient. It disappears with the cover and never darkens text.
+class ReleaseArtworkHalo extends StatelessWidget {
+  const ReleaseArtworkHalo({super.key, required this.color, required this.child});
+  final Color color;
+  final Widget child;
+  @override
+  Widget build(BuildContext context) => DecoratedBox(
+    decoration: BoxDecoration(boxShadow: [BoxShadow(
+      color: Color.lerp(color, Colors.white, .16)!.withValues(alpha: .40),
+      blurRadius: releaseUnit(context, 42), spreadRadius: releaseUnit(context, 12),
+    )], borderRadius: BorderRadius.circular(releaseUnit(context, 11))),
+    child: child,
   );
 }
 
-/// Direct scroll interpolation: no independent timed scroll animations.
-/// parallax is the visual displacement per unit of scroll in a fixed layer;
-/// a negative value compensates for the movement of an in-scroll child.
+/// Same delayed blur and drift as the artist hero. Keep the child mounted
+/// across scroll reversals and stop ticking/painting when it is offscreen.
 class ReleaseScrollArt extends StatelessWidget {
   const ReleaseScrollArt({super.key, required this.scroll,
-    required this.distance, required this.child, this.parallax = 0.78});
+    required this.distance, required this.child, this.parallax = .24});
   final ScrollController scroll;
   final double distance, parallax;
   final Widget child;
@@ -47,17 +225,16 @@ class ReleaseScrollArt extends StatelessWidget {
       builder: (_, art) {
         final o = scroll.hasClients ? scroll.offset : 0.0;
         final p = (o / distance).clamp(0.0, 1.0).toDouble();
-        final fade = Curves.easeInOut.transform(((p - 0.12) / 0.88).clamp(0.0, 1.0).toDouble());
-        final blur = reduce ? 0.0 : 15.0 * fade;
-        final stretch = reduce ? 1.0 : 1 + ((-o / distance).clamp(0.0, 0.18).toDouble() * 0.55);
-        // Keep a stable element tree across blur thresholds; offstage art does
-        // not paint or tick, so animated covers are not repeatedly recreated.
-        return Offstage(offstage: p >= 1, child: TickerMode(enabled: p < 1,
-          child: Opacity(opacity: 1 - fade, child: Transform.translate(
-            offset: Offset(0, o > 0 ? -o * parallax : 0),
-            child: Transform.scale(scale: stretch * (reduce ? 1 : 1 - p * 0.055),
+        final b = ((p - .31) / .43).clamp(0.0, 1.0).toDouble();
+        final f = ((p - .45) / .37).clamp(0.0, 1.0).toDouble();
+        final blur = reduce ? 0.0 : 28 * Curves.easeInOut.transform(b);
+        final stretch = reduce ? 1.0 : 1 + ((-o / (distance * 2)).clamp(0.0, .18).toDouble());
+        final drift = reduce ? 0.0 : math.max(0.0, o) * parallax;
+        return Offstage(offstage: p >= .82, child: TickerMode(enabled: p < .82,
+          child: Opacity(opacity: 1 - Curves.easeInOut.transform(f), child: Transform.translate(
+            offset: Offset(0, -drift), child: Transform.scale(scale: stretch,
               alignment: Alignment.topCenter, child: ImageFiltered(
-                enabled: blur > 0.45, imageFilter: ui.ImageFilter.blur(
+                enabled: blur > .5, imageFilter: ui.ImageFilter.blur(
                   sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp), child: art!),
             ),
           )),
@@ -79,7 +256,7 @@ class EssentialsArtwork extends StatefulWidget {
 
 class _EssentialsArtworkState extends State<EssentialsArtwork> with SingleTickerProviderStateMixin {
   late final AnimationController _transition = AnimationController(vsync: this,
-    duration: const Duration(milliseconds: 1250), value: 1);
+    duration: const Duration(milliseconds: 1800), value: 1);
   bool _played = false;
   @override
   void didChangeDependencies() {
@@ -101,7 +278,7 @@ class _EssentialsArtworkState extends State<EssentialsArtwork> with SingleTicker
 
   @override
   Widget build(BuildContext context) {
-    final foreground = widget.color.computeLuminance() > 0.45 ? const Color(0xFF17120E) : Colors.white;
+    final foreground = widget.color.computeLuminance() > 0.33 ? const Color(0xFF17120E) : Colors.white;
     return AnimatedBuilder(animation: _transition,
       child: widget.artworkUrl.isEmpty ? null : RepaintBoundary(child: ZenCachedArtwork(
         url: widget.artworkUrl, targetSize: 600, fit: BoxFit.cover,
@@ -109,7 +286,7 @@ class _EssentialsArtworkState extends State<EssentialsArtwork> with SingleTicker
       )),
       builder: (_, image) {
         final t = _transition.value;
-        final f = Curves.easeInOutCubic.transform(((t - 0.34) / 0.66).clamp(0.0, 1.0).toDouble());
+        final f = Curves.easeInOutCubic.transform(((t - 0.55) / 0.45).clamp(0.0, 1.0).toDouble());
         return Stack(fit: StackFit.expand, children: [
           if (image != null && f < 1) Opacity(opacity: 1 - f,
             child: Transform.scale(scale: 1 - f * 0.04,
@@ -118,7 +295,7 @@ class _EssentialsArtworkState extends State<EssentialsArtwork> with SingleTicker
           Center(child: Opacity(opacity: image == null ? 1 : f,
             child: Transform.translate(offset: Offset(0, (1 - f) * 9),
               child: Text('Essentials', textAlign: TextAlign.center,
-                style: TextStyle(color: foreground, fontSize: 32,
+                style: TextStyle(color: foreground, fontSize: releaseUnit(context, 32),
                   fontWeight: FontWeight.w700, letterSpacing: -1.5))))),
         ]);
       },
