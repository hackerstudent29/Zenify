import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'artmesh_background.dart';

/// Keep the cover's spatial color detail for the full player backdrop.
Future<ui.Image> preparePlayerBackdrop(ui.Image artwork, Rect crop) async {
  const extent = 96;
  const bounds = Rect.fromLTWH(0, 0, extent * 1.0, extent * 1.0);
  final recorder = ui.PictureRecorder();
  Canvas(recorder, bounds).drawImageRect(
    artwork,
    crop,
    bounds,
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(extent, extent);
  } finally {
    picture.dispose();
  }
}

class PlayerArtworkBackdropPainter extends CustomPainter {
  PlayerArtworkBackdropPainter({
    required this.motion,
    required this.transition,
    required this.from,
    required this.to,
  }) : super(repaint: Listenable.merge([motion, transition]));

  final ArtMeshMotion motion;
  final Animation<double> transition;
  final List<ArtMeshWeight> from;
  final ArtMeshLayer to;

  static const _overscan = 1.3;
  static const _pixelSize = 8.0;
  static const _neutral = Color(0xFF424242);
  // 2.5× saturation with luminance weights of .213, .715 and .072.
  static const _saturation = ColorFilter.matrix([
    2.1805,
    -1.0725,
    -.108,
    0,
    0,
    -.3195,
    1.4275,
    -.108,
    0,
    0,
    -.3195,
    -1.0725,
    2.392,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);
  static final _blur = ui.ImageFilter.blur(
    sigmaX: 8.5,
    sigmaY: 8.5,
    tileMode: TileMode.clamp,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final layers = artMeshBlend(
      from,
      to,
      Curves.easeInOutCubic.transform(transition.value),
    );
    final screen = Offset.zero & size;
    if (layers.length == 1 && layers.single.layer.image == null) {
      _paintFallback(canvas, screen, layers.single.layer);
      return;
    }

    // Compose and blur a small overscanned frame before scaling it to the
    // shell. The blur spans the artwork layer boundaries and the visible edges.
    final width = math.max(8, (size.width * _overscan / _pixelSize).round());
    final height = math.max(8, (size.height * _overscan / _pixelSize).round());
    final bounds = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final recorder = ui.PictureRecorder();
    final frame = Canvas(recorder, bounds);
    frame.saveLayer(bounds, Paint()..imageFilter = _blur);
    double total = 0;
    for (final item in layers) {
      total += item.weight;
      final alpha = item.weight / total;
      if (alpha < 1) {
        frame.saveLayer(
          bounds,
          Paint()..color = Colors.white.withValues(alpha: alpha),
        );
      }
      final artwork = item.layer.image;
      if (artwork == null) {
        _paintFallback(frame, bounds, item.layer);
      } else {
        _paintArtwork(frame, bounds, artwork);
      }
      if (alpha < 1) frame.restore();
    }
    frame.restore();

    final picture = recorder.endRecording();
    try {
      final image = picture.toImageSync(width, height);
      try {
        final target = Rect.fromCenter(
          center: screen.center,
          width: size.width * _overscan,
          height: size.height * _overscan,
        );
        canvas.save();
        canvas.clipRect(screen);
        canvas.drawImageRect(
          image,
          bounds,
          target,
          Paint()..filterQuality = FilterQuality.low,
        );
        canvas.restore();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  void _paintArtwork(Canvas canvas, Rect bounds, ui.Image artwork) {
    final width = bounds.width;
    final height = bounds.height;
    final side = (math.max(width, height) * _overscan).roundToDouble();
    final square = Rect.fromCenter(
      center: bounds.center,
      width: side,
      height: side,
    );
    final source = Rect.fromLTWH(
      0,
      0,
      artwork.width.toDouble(),
      artwork.height.toDouble(),
    );
    final paint = Paint()
      ..filterQuality = FilterQuality.low
      ..colorFilter = _saturation;

    double turn(double period) =>
        (motion.elapsedSeconds % period) / period * 2 * math.pi;

    void drawCover(Offset offset, double rotation, {double orbit = 0}) {
      final center = bounds.center;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(orbit);
      canvas.translate(offset.dx, offset.dy);
      canvas.rotate(rotation);
      canvas.translate(-center.dx, -center.dy);
      canvas.drawImageRect(artwork, source, square, paint);
      canvas.restore();
    }

    canvas.drawRect(bounds, Paint()..color = Colors.black);
    drawCover(Offset.zero, -turn(120));
    drawCover(Offset(-.95 * width, -.7 * height), turn(90));
    final orbit = turn(70);
    drawCover(Offset(-.5 * width, .7 * height), orbit, orbit: orbit);
    canvas.drawRect(bounds, Paint()..color = const Color(0x4D000000));
    canvas.drawRect(bounds, Paint()..color = const Color(0x08FFFFFF));
  }

  void _paintFallback(Canvas canvas, Rect bounds, ArtMeshLayer layer) {
    final colors = layer.colors;
    final paint = Paint();
    if (layer == ArtMeshLayer.neutral || colors.isEmpty) {
      paint.color = _neutral;
    } else if (colors.length == 1) {
      paint.color = colors.first;
    } else {
      paint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(bounds);
    }
    canvas.drawRect(bounds, paint);
    paint.shader?.dispose();
  }

  @override
  bool shouldRepaint(covariant PlayerArtworkBackdropPainter oldDelegate) =>
      oldDelegate.motion != motion ||
      oldDelegate.transition != transition ||
      oldDelegate.from != from ||
      oldDelegate.to != to;
}
