import 'package:flutter/services.dart' show rootBundle;
import 'dart:ui' as ui;
import 'atlas_relief.dart';
import 'package:flutter/widgets.dart';

import '../models/atlas_models.dart';
import '../services/passport_store.dart';
import 'globe_controller.dart';
import 'globe_painter.dart';

/// Gestures + painter. Drag rotates with inertia, pinch zooms, tap resolves
/// hits instantly. Double-tap is detected manually so a single tap is never
/// delayed waiting for a second one.
class GlobeView extends StatefulWidget {
  const GlobeView({
    super.key,
    required this.controller,
    required this.countries,
    required this.onTap,
    required this.onInteractionStart,
    this.isDark = true,
  });

  final GlobeController controller;
  final List<AtlasCountry> countries;
  final ValueChanged<Offset> onTap;
  final VoidCallback onInteractionStart;
  final bool isDark;

  @override
  State<GlobeView> createState() => _GlobeViewState();
}

class _GlobeViewState extends State<GlobeView> {
  double _startZoom = 1;
  bool _moved = false;
  int _lastTapMs = 0;
  Offset _lastTapPos = Offset.zero;

  AtlasRelief? _relief;
  late GlobePainter _painter = _build();
  @override
  void initState() {
    super.initState();
    _loadRelief();
  }

  Future<void> _loadRelief() async {
    try {
      final bytes = await rootBundle.load('assets/atlas/sa_relief.webp');
      if (!mounted) return;
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        targetWidth: 1536,
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          if (!mounted) return;
          _relief = AtlasRelief(image);
          _painter.releaseLabels();
          setState(() => _painter = _build());
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      /* Vector geometry stays usable when texture decoding fails. */
    }
  }

  @override
  void dispose() {
    _painter.releaseLabels();
    _relief?.dispose();
    super.dispose();
  }

  GlobePainter _build() => GlobePainter(
    relief: _relief,
    controller: widget.controller,
    countries: widget.countries,
    isVisited: PassportStore.instance.isStamped,
    isDark: widget.isDark,
    repaint: Listenable.merge([widget.controller, PassportStore.instance]),
  );

  @override
  void didUpdateWidget(GlobeView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller ||
        old.countries != widget.countries ||
        old.isDark != widget.isDark) {
      _painter.releaseLabels();
      _painter = _build();
    }
  }

  void _tap(Offset p) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastTapMs < 280 && (p - _lastTapPos).distance < 40) {
      _lastTapMs = 0;
      widget.controller.doubleTapZoom(p);
      return;
    }
    _lastTapMs = now;
    _lastTapPos = p;
    widget.onTap(p);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    c.reducedMotion = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        c.viewport = box.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tap(d.localPosition),
          onScaleStart: (d) {
            _moved = false;
            _startZoom = c.zoom;
            c.touchStart();
          },
          onScaleUpdate: (d) {
            if (!_moved) {
              _moved = true;
              widget.onInteractionStart();
            }
            c.dragBy(d.focalPointDelta);
            if (d.pointerCount > 1) c.pinchTo(_startZoom * d.scale);
          },
          onScaleEnd: (d) => c.touchEnd(d.velocity.pixelsPerSecond),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(painter: _painter, isComplex: true),
              ),
              IgnorePointer(
                child: RepaintBoundary(child: CustomPaint(painter: _Pulse(c))),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Pulse extends CustomPainter {
  _Pulse(this.c) : super(repaint: Listenable.merge([c, c.pulse]));
  final GlobeController c;
  final brush = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4;
  @override
  void paint(Canvas canvas, Size size) {
    final city = c.selectedCity;
    if (city == null || c.reducedMotion) return;
    final p = c.projectCity(city);
    if (p == null) return;
    final t = c.time % 1.6 / 1.6;
    brush.color = const Color(0xffff5277).withValues(alpha: (1 - t) * .65);
    canvas.drawCircle(p, 8 + 12 * Curves.easeOut.transform(t), brush);
  }

  @override
  bool shouldRepaint(_Pulse old) => old.c != c;
}
