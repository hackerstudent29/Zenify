import 'dart:typed_data';
import 'atlas_relief.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/atlas_tokens.dart';
import '../models/atlas_models.dart';
import 'globe_controller.dart';

/// Vector Earth Globe Painter.
/// Renders realistic spherical Earth with Natural Earth country boundaries,
/// continent land fills, country highlights, progressive labels, and city markers.
class GlobePainter extends CustomPainter {
  GlobePainter({
    required this.controller,
    required this.countries,
    required this.isVisited,
    this.isDark = true,
    this.relief,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final GlobeController controller;
  final List<AtlasCountry> countries;
  final bool Function(String cityId) isVisited;
  final bool isDark;
  final AtlasRelief? relief;
  // Unit sphere coordinates remove per-point trig during camera motion.
  late final _vectors = [
    for (final country in countries)
      [for (final ring in country.rings) _unit(ring)],
  ];
  static Float32List _unit(Float32List ring) {
    final out = Float32List(ring.length ~/ 2 * 3);
    for (int i = 0, k = 0; i < ring.length - 1; i += 2) {
      final lat = ring[i] * _d2r, lon = ring[i + 1] * _d2r;
      out[k++] = math.cos(lat) * math.sin(lon);
      out[k++] = math.sin(lat);
      out[k++] = math.cos(lat) * math.cos(lon);
    }
    return out;
  }

  final _labels = <String, TextPainter>{};
  int _labelStep = -1;
  TextPainter _label(String key, TextSpan span) => _labels.putIfAbsent(
    key,
    () =>
        TextPainter(text: span, textDirection: TextDirection.ltr, maxLines: 1)
          ..layout(),
  );
  void releaseLabels() {
    for (final item in _labels.values) {
      item.dispose();
    }
    _labels.clear();
  }

  final _shade = Paint(),
      _rim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;

  // Reusable paints
  final Paint _fill = Paint()..isAntiAlias = true;
  final Paint _landFill = Paint()..isAntiAlias = true;
  final Paint _border = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  final Paint _highlightFill = Paint()..isAntiAlias = true;
  final Paint _highlightBorder = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  final Paint _glow = Paint();
  final Paint _ring = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;

  double _shaderRadius = -1;
  Offset _shaderCenter = Offset.zero;
  ui.Shader? _glowShader;
  ui.Shader? _oceanShader;

  static const _d2r = math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final c = controller;
    final r = c.radius;
    final o = c.center;
    if (r <= 0) return;

    // 1. Atmosphere and Ocean Shader Initialization
    if (r != _shaderRadius || o != _shaderCenter) {
      _shaderRadius = r;
      _shaderCenter = o;

      final glowColor = isDark
          ? const Color(0x2A3B6FD8)
          : const Color(0x22007AFF);

      _glowShader = ui.Gradient.radial(
        o,
        r * 1.07,
        [
          const Color(0x00000000),
          const Color(0x00000000),
          glowColor,
          const Color(0x00000000),
        ],
        const [0.0, 0.88, 0.94, 1.0],
      );

      final oceanLight = isDark
          ? const Color(0xFF0E294D)
          : const Color(0xFF1A3A63);
      final oceanDeep = isDark
          ? const Color(0xFF040D1E)
          : const Color(0xFF08172E);

      _shade.shader = ui.Gradient.radial(
        o + Offset(-r * .29, -r * .35),
        r * 1.4,
        const [Color(0x164D7AE0), Color(0x00000000), Color(0xB802050D)],
        [0, .52, 1],
      );
      _rim.shader = ui.Gradient.linear(
        o - Offset(r * .72, r * .72),
        o + Offset(r * .7, r * .7),
        const [Color(0x446095FF), Color(0x1E3A64B8), Color(0x08203866)],
        [0, .45, 1],
      );
      _oceanShader = ui.Gradient.radial(
        o + Offset(-r * 0.35, -r * 0.4),
        r * 1.45,
        [oceanLight, oceanDeep],
      );
    }

    // 2. Outer Atmospheric Glow
    _glow.shader = _glowShader;
    canvas.drawCircle(o, r * 1.06, _glow);

    // 3. Ocean Spherical Body
    _fill.shader = _oceanShader;
    canvas.drawCircle(o, r, _fill);
    _fill.shader = null;

    // 4. Clip canvas to Sphere boundary for crisp silhouette
    canvas.save();
    final globeClip = Path()..addOval(Rect.fromCircle(center: o, radius: r));
    canvas.clipPath(globeClip);

    // Camera parameters
    final lat0 = c.lat * _d2r;
    final lng0 = c.lng * _d2r;
    final sl0 = math.sin(lat0);
    final cl0 = math.cos(lat0);
    final zoom = c.zoom;

    // Styling configuration (Apple Earth rich dark emerald-slate continents)
    _landFill.color = const Color(0xFF183642);
    _border.color = Color.fromRGBO(
      76,
      152,
      188,
      (0.32 + 0.18 * (zoom - 1.0)).clamp(0.32, 0.65),
    );
    _border.strokeWidth = math.max(0.5, 0.75 * zoom);

    final selCountry = c.selectedCountry;
    final slng = math.sin(lng0), clng = math.cos(lng0);
    final labelStep = (zoom * 5).round();
    if (labelStep != _labelStep) {
      releaseLabels();
      _labelStep = labelStep;
    }

    _highlightFill.color = AtlasColors.accent.withValues(
      alpha: isDark ? 0.24 : 0.22,
    );
    _highlightBorder
      ..color = const Color(0xffc85e74)
      ..strokeWidth = math.max(1.4, 1.8 * zoom);

    // 5. Render Country Landmasses & Boundaries
    final lands = Path(), selected = Path();
    for (int k = 0; k < countries.length; k++) {
      final country = countries[k];
      final isSel =
          identical(selCountry, country) ||
          (c.selectedCity?.iso == country.iso);

      final path = isSel ? selected : lands;
      for (final ring in _vectors[k]) {
        bool started = false;
        for (int j = 0; j < ring.length; j += 3) {
          final a = ring[j], b = ring[j + 1], z = ring[j + 2];
          final forward = a * slng + z * clng;
          if (b * sl0 + forward * cl0 <= 0) {
            started = false;
            continue;
          }
          final x = o.dx + r * (a * clng - z * slng),
              y = o.dy - r * (cl0 * b - sl0 * forward);
          if (started) {
            path.lineTo(x, y);
          } else {
            path.moveTo(x, y);
            started = true;
          }
        }
      }
    }
    canvas.drawPath(lands, _landFill);
    canvas.drawPath(selected, _landFill);
    canvas.drawPath(lands, _border);
    canvas.drawPath(selected, _highlightFill);
    canvas.drawPath(selected, _highlightBorder..strokeWidth = .85 * zoom);
    if (isDark) canvas.drawCircle(o, r, _shade);
    // 6. Progressive Country Labels (only where zoomed in >= 1.45)
    final placedRects = <Rect>[];
    bool fits(Rect rect) {
      if (rect.left < 6 ||
          rect.top < 6 ||
          rect.right > size.width - 6 ||
          rect.bottom > size.height - 6) {
        return false;
      }
      for (final r0 in placedRects) {
        if (r0.overlaps(rect)) return false;
      }
      placedRects.add(rect);
      return true;
    }

    if (zoom >= 1.45) {
      final labelPaint = Paint()..isAntiAlias = true;
      for (final country in countries) {
        if (!country.hasCharts && zoom < 1.9 && country != selCountry) continue;
        final p = c.project(country.lat, country.lng);
        if (p == null) continue;
        if ((p - o).distance > r * 0.68) continue;

        final isSel = identical(selCountry, country);
        final textSpan = TextSpan(
          text: country.name.toUpperCase(),
          style: TextStyle(
            fontFamily: 'SF Pro',
            fontSize: (isSel ? 10.5 : 9.0) * math.pow(zoom, 0.18),
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: isSel ? AtlasColors.accent : const Color(0xCCFFFFFF),
          ),
        );
        final tp = _label('tp${country.name}:$isSel', textSpan);

        final bgRect = Rect.fromCenter(
          center: p,
          width: tp.width + 10,
          height: tp.height + 5,
        );
        if (!isSel && !fits(bgRect)) continue;
        labelPaint.color = const Color(0xB80E1522);
        canvas.drawRRect(
          RRect.fromRectAndRadius(bgRect, const Radius.circular(6)),
          labelPaint,
        );

        tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
      }
    }

    canvas.restore(); // Restore clip

    // 7. Spherical Horizon Rim Stroke
    _ring
      ..strokeWidth = 1.0
      ..color = isDark ? const Color(0x22FFFFFF) : const Color(0x22000000);
    canvas.drawCircle(o, r, isDark ? _rim : _ring);

    // 8. City Markers and Progressive Labels
    final zs = math.pow(zoom, 0.35).toDouble();
    final selCity = c.selectedCity;

    // Render the selected marker last so adjacent cities never cover its label.
    for (var index = 0; index <= c.cities.length; index++) {
      final last = index == c.cities.length;
      if (last && selCity == null) break;
      final city = last ? selCity! : c.cities[index];
      if (!last && identical(city, selCity)) continue;
      final p = c.projectCity(city);
      if (p == null) continue;

      final isSel = selCity != null && selCity.id == city.id;
      final visited = isVisited(city.id);
      final base = isSel ? 5.7 : (city.tier == 1 ? 2.55 : 1.85) * zs;
      if (isSel)
        canvas.drawCircle(p, base + 7, _fill..color = const Color(0x55ff567a));
      // Visited subtle ring
      if (visited && !isSel) {
        _ring
          ..strokeWidth = 1.2
          ..color = AtlasColors.accent.withValues(alpha: 0.45);
        canvas.drawCircle(p, base + 2.5, _ring);
      }

      // Outer contrast ring
      _fill.color = isSel ? const Color(0xffffffff) : const Color(0x33751328);
      canvas.drawCircle(p, base + 1.8, _fill);

      // Core Marker Dot
      _fill.color = (isSel || visited)
          ? AtlasColors.accent
          : (isDark ? const Color(0xffff819a) : const Color(0xFF1D1D20));
      canvas.drawCircle(p, isSel ? base + 1.0 : base, _fill);

      // Progressive City Labels (only where zoomed in >= 2.2 or selected)
      if ((zoom >= 2.2 && (p - o).distance <= r * 0.68) || isSel) {
        final showTier =
            isSel ||
            city.tier == 1 ||
            (city.tier == 2 && zoom >= 3.2) ||
            zoom >= 4.4;
        if (showTier) {
          final labelSpan = TextSpan(
            text: city.name,
            style: TextStyle(
              fontFamily: 'SF Pro',
              fontSize: isSel ? 13 : 10.5 * math.pow(zoom, 0.14),
              fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
              color: isSel ? const Color(0xffffffff) : const Color(0xEBFFFFFF),
              shadows: const [
                Shadow(
                  color: Color(0xD9050B16),
                  blurRadius: 5,
                ),
              ],
            ),
          );
          final ltp = _label('ltp${city.id}:$isSel', labelSpan);

          final x = isSel
              ? (p.dx + ltp.width + 38 < size.width
                    ? p.dx + 26
                    : p.dx - ltp.width - 26)
              : p.dx + base + 5;
          final origin = Offset(x, p.dy - ltp.height / 2);
          final rect = Rect.fromLTWH(
            x - 4,
            origin.dy - 2,
            ltp.width + 8,
            ltp.height + 4,
          );
          if (isSel || fits(rect)) {
            if (isSel) {
              canvas.drawRRect(
                RRect.fromRectAndRadius(
                  Rect.fromLTWH(
                    x - 10,
                    origin.dy - 6,
                    ltp.width + 20,
                    ltp.height + 12,
                  ),
                  const Radius.circular(10),
                ),
                _fill..color = const Color(0xE0141B29),
              );
            }
            ltp.paint(canvas, origin);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(GlobePainter old) =>
      old.controller != controller ||
      old.countries != countries ||
      old.isDark != isDark ||
      old.relief != relief;
}
