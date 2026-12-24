import 'dart:math' as math;
import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Sample the background around the subject. Read a small thumbnail only
/// once per artwork change, never from the scroll or animation callbacks.
Color artistBackdropTint(ByteData rgba, int width, int height) {
  double r = 0, g = 0, b = 0, total = 0;
  double lightR = 0, lightG = 0, lightB = 0, lightWeight = 0;
  double edgeWeight = 0, darkWeight = 0, coverage = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = 4 * (y * width + x);
      final alpha = rgba.getUint8(i + 3) / 255;
      if (alpha < .25) continue;
      final red = rgba.getUint8(i);
      final green = rgba.getUint8(i + 1);
      final blue = rgba.getUint8(i + 2);
      final hi = math.max(red, math.max(green, blue));
      final lo = math.min(red, math.min(green, blue));
      final luma = .2126 * red + .7152 * green + .0722 * blue;
      final side = x < width * .22 || x >= width * .78;
      final edge = side || y < height * .12;
      coverage += alpha;
      if (luma < 64) darkWeight += alpha;
      if (edge) {
        edgeWeight += alpha;
        if (luma > 183 && hi - lo <= 31) {
          lightWeight += alpha;
          lightR += red * alpha;
          lightG += green * alpha;
          lightB += blue * alpha;
        }
      }
      final weight =
          alpha *
          (edge ? 2.0 : .6) *
          (y >= height * .64 ? 1.35 : 1.0) *
          (luma < 16 || luma > 236 ? .33 : 1.0);
      total += weight;
      r += red * weight;
      g += green * weight;
      b += blue * weight;
    }
  }
  if (total == 0) return const Color(0xff3a3a3c);
  final mean = Color.fromARGB(
    255,
    (r / total).round(),
    (g / total).round(),
    (b / total).round(),
  );
  final hsl = HSLColor.fromColor(mean);
  final normal = hsl
      .withLightness(hsl.lightness.clamp(.23, .42).toDouble())
      .withSaturation(math.min(.55, hsl.saturation))
      .toColor();
  if (lightWeight == 0) return normal;

  // For a pale studio background with a dark subject, preserve the
  // highlight's colour cast at a lightness suitable for white type.
  final floor = math.min(lightR, math.min(lightG, lightB));
  int channel(double v) =>
      106 + ((v - floor) / lightWeight).round().clamp(0, 12);
  final neutral = Color.fromARGB(
    255,
    channel(lightR),
    channel(lightG),
    channel(lightB),
  );
  final pale = ((lightWeight / edgeWeight - .20) / .37).clamp(0.0, 1.0);
  final contrast = (darkWeight / coverage / .16).clamp(0.0, 1.0);
  return Color.lerp(normal, neutral, pale * contrast)!;
}

/// A thin directional highlight on the perimeter. The tint and blur are
/// confined to the surface so text, artwork and icons stay sharp.
class ArtistGlass extends StatelessWidget {
  const ArtistGlass({
    super.key,
    required this.child,
    this.radius = 1000,
    this.dark = false,
    this.card = false,
  });
  final Widget child;
  final double radius;
  final bool dark, card;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    final fill = dark
        ? const [Color(0xb51f1c23), Color(0xbb201d24)]
        : card
        ? const [Color(0x12ffffff), Color(0x0dffffff)]
        : const [Color(0x23ffffff), Color(0x15ffffff)];
    return ClipRRect(
      borderRadius: corners,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: card ? 12 : 8,
          sigmaY: card ? 12 : 8,
          tileMode: TileMode.clamp,
        ),
        child: CustomPaint(
          foregroundPainter: _Rim(radius, card),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: fill,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Rim extends CustomPainter {
  const _Rim(this.radius, this.card);
  final double radius;
  final bool card;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final stroke = card ? .8 : 1.0;
    final border = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(radius),
    ).scaleRadii().deflate(stroke / 2);
    final shine = LinearGradient(
      begin: const Alignment(-.35, -1),
      end: const Alignment(.35, 1),
      colors: card
          ? const [Color(0x35ffffff), Color(0x0affffff), Color(0x1fffffff)]
          : const [Color(0x49ffffff), Color(0x0cffffff), Color(0x26ffffff)],
      stops: const [0, .49, 1],
    );
    canvas.drawRRect(
      border,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..shader = shine.createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.card != card;
}

/// Keep the portrait square on tall phones. Only extend the soft lower
/// layer behind the buttons. The sharp face stays at its native proportions.
class ArtistPortrait extends StatelessWidget {
  const ArtistPortrait({super.key, required this.art, required this.titleTop});
  final Widget art;
  final double titleTop;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final photo = math.min(w, h);
      final transition = math.min(titleTop, photo * .89);
      final join = transition * .92;
      final sigma = (photo * .029).clamp(6.0, 16.0).toDouble();
      // Align the diffuse layer to the same source scanline at the join.
      final scale = (h - join) / (photo - join);
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: transition * .79,
            bottom: 0,
            left: 0,
            right: 0,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.clamp,
              ),
              child: ClipRect(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: photo * scale,
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(width: w, height: photo, child: art),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photo,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [Colors.white, Colors.white, Colors.transparent],
                stops: [0, transition * .84 / photo, transition * 1.07 / photo],
              ).createShader(rect),
              child: art,
            ),
          ),
        ],
      );
    },
  );
}

/// Keep the fade inside the moving layer. Its last pixel must already
/// be transparent when the lower edge of the photo enters the viewport.
class ArtistScrollPortrait extends StatelessWidget {
  const ArtistScrollPortrait({
    super.key,
    required this.child,
    required this.offset,
    required this.heroHeight,
    required this.reduceMotion,
    this.fadeToMesh = false,
    this.biography = false,
  });
  final Widget child;
  final double offset, heroHeight;
  final bool reduceMotion, fadeToMesh, biography;

  static const _portrait = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.white, Colors.white, Color(0x80ffffff), Colors.transparent],
    stops: [0, .44, .735, 1],
  );
  static const _biography = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.white, Colors.white, Color(0x99ffffff), Colors.transparent],
    stops: [0, .48, .78, .98],
  );

  @override
  Widget build(BuildContext context) {
    final o = offset, heroH = heroHeight;
    final p = (o / heroH).clamp(0.0, 1.0).toDouble();
    if (p >= .82) return const SizedBox.shrink();
    // Delay the whole-portrait blur until the title is approaching
    // the floating header.
    final blurT = ((p - .31) / .43).clamp(0.0, 1.0).toDouble();
    final fadeT = ((p - .45) / .37).clamp(0.0, 1.0).toDouble();
    final rawSigma = reduceMotion
        ? 0.0
        : Curves.easeInOut.transform(blurT) * 28;
    final sigma = (rawSigma * 2).roundToDouble() / 2;
    final opacity = 1 - Curves.easeInOut.transform(fadeT);
    final drift = reduceMotion ? 0.0 : math.max(0.0, o) * .24;
    final over = math.max(0.0, -o);
    final scale =
        1 +
        (reduceMotion ? 0.0 : (over / (heroH * 2)).clamp(0.0, .18).toDouble());
    // Confine the lower diffusion before the second blur samples its edges.
    Widget art = ClipRect(child: child);
    if (sigma >= 1.0) {
      art = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
        child: art,
      );
    }

    art = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        // Mesh follows the content at full speed. The other backdrops
        // travel with the photo. Fade after blur so it cannot bleed out.
        final fadeDistance = fadeToMesh ? math.max(0.0, o) : drift;
        final height = math.max(1.0, bounds.height - fadeDistance);
        final rect = Rect.fromLTWH(0, drift, bounds.width, height);
        return (biography ? _biography : _portrait).createShader(rect);
      },
      child: ClipRect(child: art),
    );
    if (scale != 1) {
      art = Transform.scale(
        scale: scale,
        alignment: Alignment.topCenter,
        child: art,
      );
    }
    art = Transform.translate(offset: Offset(0, -drift), child: art);
    return opacity >= .999 ? art : Opacity(opacity: opacity, child: art);
  }
}
