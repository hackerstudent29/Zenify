import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Shared shader program, separate uniforms per surface. No snapshots, polling,
/// or continuous ticker. Requires Flutter's Impeller shader image-filter API.
class LiquidLensBackdrop extends StatefulWidget {
  const LiquidLensBackdrop({
    super.key,
    required this.borderRadius,
    required this.strength,
    required this.diffusion,
    required this.saturation,
    required this.fallback,
  });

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
        'shaders/zenify_liquid_lens.frag',
      );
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
    final radius = [
      rr.tlRadiusX,
      rr.tlRadiusY,
      rr.trRadiusX,
      rr.trRadiusY,
      rr.blRadiusX,
      rr.blRadiusY,
      rr.brRadiusX,
      rr.brRadiusY,
    ].reduce((a, b) => a < b ? a : b);
    final key = (
      size.width,
      size.height,
      radius,
      widget.strength,
      widget.diffusion,
      widget.saturation,
    );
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
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            if (!size.width.isFinite || !size.height.isFinite || size.isEmpty) {
              return widget.fallback;
            }
            final filter = _resolve(program, size);
            if (filter == null) return widget.fallback;
            return BackdropFilter(
              filter: filter,
              child: const SizedBox.expand(),
            );
          },
        );
      },
    );
  }
}
