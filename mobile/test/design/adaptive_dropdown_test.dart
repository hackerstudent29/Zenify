import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/apple_glass.dart';
import 'package:mobile/design_system/widgets/adaptive_menu_backdrop.dart';

void main() {
  test('dark and light areas of the same screen are sampled separately', () {
    final data = ByteData.sublistView(
      Uint8List.fromList([0, 0, 0, 255, 255, 255, 255, 255]),
    );
    final sample = MenuBackdropSample(
      const Rect.fromLTWH(0, 0, 200, 100),
      2,
      1,
      data,
    );
    expect(
      sample.luminance(const Rect.fromLTWH(0, 0, 100, 100), .3),
      closeTo(0, .001),
    );
    expect(
      sample.luminance(const Rect.fromLTWH(100, 0, 100, 100), .3),
      closeTo(1, .001),
    );
    expect(
      sample.luminance(const Rect.fromLTWH(0, 0, 200, 100), .3),
      closeTo(.5, .001),
    );
    expect(sample.luminance(const Rect.fromLTWH(220, 0, 20, 20), .3), .3);
  });
  test('adaptive light glass over a dark background has dark text', () {
    final base = LiquidGlassConfig()
      ..tone = GlassTone.clear
      ..opacity = .1;
    final adaptive = LiquidGlassController.contrastingDropdownConfig(base, .05);
    expect(adaptive.tone, GlassTone.light);
    expect(adaptive.foreground.computeLuminance(), lessThan(.1));
    expect(adaptive.blur, base.blur);
    expect(adaptive.rim, base.rim);
    expect(base.tone, GlassTone.clear);
    expect(base.opacity, .1);
  });
  test('adaptive dark glass over a bright background has white text', () {
    final base = LiquidGlassConfig()..tintId = 'rose';
    final adaptive = LiquidGlassController.contrastingDropdownConfig(base, .8);
    expect(adaptive.tone, GlassTone.dark);
    expect(adaptive.foreground, Colors.white);
    expect(adaptive.tintId, 'none');
    expect(base.tintId, 'rose');
  });
  test('minimum glass fill maintains text contrast on extreme backgrounds', () {
    for (final backdrop in [Colors.black, Colors.white]) {
      for (final sampled in [0.0, 1.0]) {
        final cfg = LiquidGlassController.contrastingDropdownConfig(
          LiquidGlassConfig(),
          sampled,
        );
        final bg = Color.alphaBlend(cfg.glassFill, backdrop).computeLuminance();
        final fg = cfg.foreground.computeLuminance();
        final contrast = bg > fg
            ? (bg + .05) / (fg + .05)
            : (fg + .05) / (bg + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
    }
  });
  test('solid presets adapt without turning glass effects back on', () {
    final base = LiquidGlassConfig()..mode = GlassMode.solid;
    expect(
      LiquidGlassController.contrastingDropdownConfig(base, 0).solidId,
      'white',
    );
    final bright = LiquidGlassController.contrastingDropdownConfig(base, 1);
    expect(bright.solidId, 'black');
    expect(bright.isSolid, isTrue);
  });
}
