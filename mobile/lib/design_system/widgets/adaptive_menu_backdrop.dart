import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'apple_glass.dart';

/// A tiny, transient snapshot of the Flutter scene BEFORE a menu is pushed.
/// No disk writes, network calls, or ongoing frame sampling.
class MenuBackdropSample {
  const MenuBackdropSample(this.bounds, this.width, this.height, this.rgba);
  final Rect bounds;
  final int width, height;
  final ByteData rgba;

  static double _linear(int c) {
    final v = c / 255;
    return v <= .04045 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  }

  double luminance(Rect region, double fallback) {
    final r = bounds.intersect(region);
    if (r.isEmpty || bounds.isEmpty || width <= 0 || height <= 0) return fallback;
    final x0 = ((r.left - bounds.left) / bounds.width * width).floor().clamp(0, width - 1).toInt();
    final y0 = ((r.top - bounds.top) / bounds.height * height).floor().clamp(0, height - 1).toInt();
    final x1 = ((r.right - bounds.left) / bounds.width * width).ceil().clamp(x0 + 1, width).toInt();
    final y1 = ((r.bottom - bounds.top) / bounds.height * height).ceil().clamp(y0 + 1, height).toInt();
    double sum = 0;
    int count = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = (y * width + x) * 4;
        if (rgba.getUint8(i + 3) < 250) continue;
        sum += .2126 * _linear(rgba.getUint8(i)) +
            .7152 * _linear(rgba.getUint8(i + 1)) +
            .0722 * _linear(rgba.getUint8(i + 2));
        count++;
      }
    }
    return count == 0 ? fallback : sum / count;
  }
}

class AdaptiveMenuBackdrop extends InheritedWidget {
  const AdaptiveMenuBackdrop({super.key, required this.sample,
    required super.child, this.regionForSize});
  final MenuBackdropSample? sample;
  final Rect Function(Size)? regionForSize;
  static final sceneKey = GlobalKey(debugLabel: 'adaptive-menu-scene');

  static AdaptiveMenuBackdrop? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdaptiveMenuBackdrop>();

  /// Capture at most a 96px long edge. The original raster never leaves memory.
  static Future<MenuBackdropSample?> capture() async {
    if (!LiquidGlassController.instance.adaptiveDropdown) return null;
    final object = sceneKey.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary || !object.attached || !object.hasSize || object.size.isEmpty) return null;
    final bounds = object.localToGlobal(Offset.zero) & object.size;
    Future<MenuBackdropSample?> read() async {
      ui.Image? image;
      try {
        // Wait for the tap's pressed-state repaint to settle before sampling.
        await WidgetsBinding.instance.endOfFrame;
        if (!object.attached || !object.hasSize || object.size.isEmpty) return null;
        image = await object.toImage(pixelRatio: math.min(1.0, 96 / object.size.longestSide));
        final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bytes == null) return null;
        return MenuBackdropSample(bounds, image.width, image.height, bytes);
      } catch (_) {
        return null;
      } finally {
        image?.dispose();
      }
    }
    // Slow GPU or unsupported surfaces must not hold the menu open indefinitely.
    return read().timeout(const Duration(milliseconds: 75), onTimeout: () => null);
  }

  @override
  bool updateShouldNotify(AdaptiveMenuBackdrop oldWidget) =>
      sample != oldWidget.sample || regionForSize != oldWidget.regionForSize;
}
