import 'package:flutter/widgets.dart';

import 'zen_tokens.dart';

/// Hand-drawn music-first icon set on a 24x24 grid. No font or package needed.
///
/// DSL: shapes separated by ';'. A leading 'f' fills the shape (otherwise it is
/// stroked). Commands (absolute): O cx cy r | M x y | L x y | H x | V y |
/// C x1 y1 x2 y2 x y | Q x1 y1 x y | Z.
enum ZenIcon {
  play('fM8 5.5L19 12L8 18.5Z'),
  pause('fM7 5H10V19H7Z;fM14 5H17V19H14Z'),
  next('fM6 5.5L15 12L6 18.5Z;M18 5V19'),
  prev('fM18 5.5L9 12L18 18.5Z;M6 5V19'),
  shuffle('M3 7H7C11 7 12 17 16 17H21M3 17H7C8.5 17 9.5 15.5 10.5 14M21 7H16C14.5 7 13.5 8 12.5 9.5M18.5 4.5L21 7L18.5 9.5M18.5 14.5L21 17L18.5 19.5'),
  repeat('M4 11V10C4 8.5 5 7.5 6.5 7.5H19M16.5 5L19 7.5L16.5 10M20 13V14C20 15.5 19 16.5 17.5 16.5H5M7.5 14L5 16.5L7.5 19'),
  heart('M12 20C12 20 4 15 4 9.2C4 6.8 5.8 5 8 5C9.7 5 11.2 5.9 12 7.3C12.8 5.9 14.3 5 16 5C18.2 5 20 6.8 20 9.2C20 15 12 20 12 20Z'),
  heartFill('fM12 20C12 20 4 15 4 9.2C4 6.8 5.8 5 8 5C9.7 5 11.2 5.9 12 7.3C12.8 5.9 14.3 5 16 5C18.2 5 20 6.8 20 9.2C20 15 12 20 12 20Z'),
  note('M9 18V6L19 4V16;O 6.5 18 2.5;O 16.5 16 2.5'),
  notes('fM10 4L19 2.5V15;O 7.5 17.5 3;fO 16.5 15 3;M10 4V17.5'),
  headphones('M4 15V12C4 7.6 7.6 4 12 4C16.4 4 20 7.6 20 12V15;fM3.5 14H7V20H5.5C4.4 20 3.5 19.1 3.5 18Z;fM17 14H20.5V18C20.5 19.1 19.6 20 18.5 20H17Z'),
  vinyl('O 12 12 9;O 12 12 3;fO 12 12 0.9;M5.5 8.5C7 5.8 9.5 4.5 12 4.5'),
  playlist('M4 6H16M4 11H16M4 16H11;M18 14V20;O 16 20 2'),
  plus('M12 5V19M5 12H19'),
  check('M5 12.5L10 17.5L19 7'),
  close('M6 6L18 18M18 6L6 18'),
  chevronRight('M9 5L16 12L9 19'),
  chevronLeft('M15 5L8 12L15 19'),
  chevronDown('M5 9L12 16L19 9'),
  share('M12 15V3M7.5 7.5L12 3L16.5 7.5M5 11V18C5 19.1 5.9 20 7 20H17C18.1 20 19 19.1 19 18V11'),
  gift('M4 9H20V13H4Z;M5 13V20H19V13;M12 9V20;M12 9C12 9 10.5 4 8 4.5C6 5 6.5 8 9 9M12 9C12 9 13.5 4 16 4.5C18 5 17.5 8 15 9'),
  crown('fM3.5 8L8 12.5L12 5L16 12.5L20.5 8L19 18H5Z;M6 21H18'),
  trophy('M7 4H17V10C17 12.8 14.8 15 12 15C9.2 15 7 12.8 7 10Z;M7 6H4C4 9 5.2 10.5 7.2 11M17 6H20C20 9 18.8 10.5 16.8 11;M12 15V18M8.5 20H15.5M9.5 18H14.5'),
  medal('O 12 14.5 5.5;M8.5 10L6 3.5H10L12 8M15.5 10L18 3.5H14L12 8;fM12 11.7L13 13.6L15 13.9L13.5 15.4L13.9 17.5L12 16.5L10.1 17.5L10.5 15.4L9 13.9L11 13.6Z'),
  star('fM12 3L14.6 9L21 9.7L16.2 14L17.6 20.5L12 17.2L6.4 20.5L7.8 14L3 9.7L9.4 9Z'),
  flame('fM12 3C12 3 13 7 15.5 9.5C18 12 18 14 18 15C18 18.3 15.3 21 12 21C8.7 21 6 18.3 6 15C6 13 7 11.5 8.5 10C8.5 12 9.5 13 10.5 13C10 10 10.5 6 12 3Z'),
  moon('M20 14.5C19 15 18 15.3 16.8 15.3C12.9 15.3 9.7 12.1 9.7 8.2C9.7 7 10 6 10.5 5C6.8 5.8 4 9.1 4 13C4 17.4 7.6 21 12 21C15.9 21 19.2 18.2 20 14.5Z'),
  sun('O 12 12 4;M12 2.5V5M12 19V21.5M2.5 12H5M19 12H21.5M5.3 5.3L7 7M17 17L18.7 18.7M18.7 5.3L17 7M7 17L5.3 18.7'),
  bolt('fM13 2.5L5 13.5H11L10 21.5L19 10H13Z'),
  globe('O 12 12 9;M3 12H21;M12 3C14.5 5.5 15.5 8.5 15.5 12C15.5 15.5 14.5 18.5 12 21C9.5 18.5 8.5 15.5 8.5 12C8.5 8.5 9.5 5.5 12 3Z'),
  lock('M6.5 11H17.5V19C17.5 19.6 17.1 20 16.5 20H7.5C6.9 20 6.5 19.6 6.5 19Z;M8.5 11V8C8.5 6.1 10 4.5 12 4.5C14 4.5 15.5 6.1 15.5 8V11'),
  user('O 12 8 3.8;M4.5 20C4.5 16.4 7.9 14 12 14C16.1 14 19.5 16.4 19.5 20'),
  users('O 9 8.5 3.2;M2.5 19.5C2.5 16.5 5.4 14.5 9 14.5C12.6 14.5 15.5 16.5 15.5 19.5;O 17 9 2.6;M17 14.2C19.6 14.2 21.5 15.8 21.5 18.5'),
  edit('M4 20H8L19 9L15 5L4 16Z;M13 7L17 11'),
  search('O 11 11 6.5;M16 16L20.5 20.5'),
  mic('M9 4.5C9 3.1 10.3 2 12 2C13.7 2 15 3.1 15 4.5V11C15 12.9 13.7 14 12 14C10.3 14 9 12.9 9 11Z;M5.5 10.5C5.5 14.2 8.4 17 12 17C15.6 17 18.5 14.2 18.5 10.5M12 17V21M8.5 21H15.5'),
  clock('O 12 12 9;M12 7V12L15.5 14'),
  calendar('M4.5 6H19.5V20H4.5Z;M4.5 10.5H19.5M8.5 3.5V7.5M15.5 3.5V7.5'),
  sparkle('fM12 2.5L14 9.5L21 12L14 14.5L12 21.5L10 14.5L3 12L10 9.5Z'),
  bars('fM4 12H7V20H4Z;fM9.5 6H12.5V20H9.5Z;fM15 9H18V20H15Z'),
  download('M12 4V15M7.5 11L12 15.5L16.5 11M5 19H19'),
  info('O 12 12 9;M12 11V17;fO 12 7.6 1.1'),
  gear('M4 7H20M4 17H20;O 9 7 2.6;O 15 17 2.6'),
  guitar('M14.5 9.5L20 4M17.5 3.5L20.5 6.5;M13 8.5C11 8 9 9 8.5 11C8 12.5 6.5 12.5 5.5 13.5C3.5 15.5 3.5 18.5 5.5 20C7.5 21.5 10.5 21 12.5 19C13.5 18 13.5 16.5 15 16C17 15.5 17.5 13 15.5 11'),
  disc('O 12 12 9;fO 12 12 2;M12 5V7M12 17V19'),
  eye('M2.5 12C4.5 7.5 8 5.5 12 5.5C16 5.5 19.5 7.5 21.5 12C19.5 16.5 16 18.5 12 18.5C8 18.5 4.5 16.5 2.5 12Z;O 12 12 3'),
  eyeOff('M3 3L21 21;M2.5 12C4.5 7.5 8 5.5 12 5.5C13.5 5.5 14.9 5.8 16.2 6.4M21.5 12C20.3 14.7 18.6 16.6 16.5 17.7M9.5 9.7C9.2 10.2 9 10.6 9 11.2C9 12.8 10.3 14 12 14C12.5 14 13 13.8 13.4 13.6'),
  history('M12 7V12L15.5 14;M4.5 12C4.5 7.9 7.9 4.5 12 4.5C16.1 4.5 19.5 7.9 19.5 12C19.5 16.1 16.1 19.5 12 19.5C9.2 19.5 6.8 18 5.5 15.7;M3 9L4.5 12.2L7.7 10.7'),
  compass('O 12 12 9;fM15.2 8.8L10.2 10.2L8.8 15.2L13.8 13.8Z'),
  trash('M4 7H20M9.5 7V4.5H14.5V7M6.5 7L7.5 19.5H16.5L17.5 7M10 11V16M14 11V16');

  const ZenIcon(this.dsl);
  final String dsl;
}

/// One parsed DSL shape (path + fill flag).
class ZenShape {
  ZenShape(this.path, this.fill);
  final Path path;
  final bool fill;
}

final Map<ZenIcon, List<ZenShape>> _cache = {};

/// Parses the shape DSL (see [ZenIcon]) into paths. Also used for badge plates.
List<ZenShape> parseZenDsl(String dsl) {
      final shapes = <ZenShape>[];
      for (var raw in dsl.split(';')) {
        raw = raw.trim();
        if (raw.isEmpty) continue;
        var fill = false;
        if (raw.startsWith('f')) {
          fill = true;
          raw = raw.substring(1);
        }
        final p = Path();
        final tokens = RegExp(r'[OMLHVCQZ]|-?\d*\.?\d+')
            .allMatches(raw)
            .map((m) => m.group(0)!)
            .toList();
        var i = 0;
        double n() => double.parse(tokens[i++]);
        var cx0 = 0.0, cy0 = 0.0; // current point (for H / V)
        String? cmd;
        while (i < tokens.length) {
          final t = tokens[i];
          if (RegExp(r'[A-Z]').hasMatch(t)) {
            cmd = t;
            i++;
            if (cmd == 'Z') {
              p.close();
              continue;
            }
          }
          switch (cmd) {
            case 'O':
              final cx = n(), cy = n(), r = n();
              p.addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
            case 'M':
              cx0 = n();
              cy0 = n();
              p.moveTo(cx0, cy0);
              cmd = 'L'; // implicit lineto after moveto
            case 'L':
              cx0 = n();
              cy0 = n();
              p.lineTo(cx0, cy0);
            case 'H':
              cx0 = n();
              p.lineTo(cx0, cy0);
            case 'V':
              cy0 = n();
              p.lineTo(cx0, cy0);
            case 'C':
              final a = n(), b = n(), c = n(), d = n();
              cx0 = n();
              cy0 = n();
              p.cubicTo(a, b, c, d, cx0, cy0);
            case 'Q':
              final a = n(), b = n();
              cx0 = n();
              cy0 = n();
              p.quadraticBezierTo(a, b, cx0, cy0);
            default:
              i++;
          }
        }
        shapes.add(ZenShape(p, fill));
      }
      return shapes;
}

List<ZenShape> _parse(ZenIcon icon) => _cache.putIfAbsent(icon, () => parseZenDsl(icon.dsl));

/// Paint [icon] into [rect] (used by badges so emblems share the icon set).
void paintZenIcon(Canvas canvas, ZenIcon icon, Rect rect, {Color color = const Color(0xFFFFFFFF), double stroke = 1.8, Gradient? gradient}) {
  canvas.save();
  canvas.translate(rect.left, rect.top);
  _IconPainter(icon, color, stroke, gradient).paint(canvas, rect.size);
  canvas.restore();
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.icon, this.color, this.stroke, this.gradient);
  final ZenIcon icon;
  final Color color;
  final double stroke;
  final Gradient? gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.save();
    canvas.scale(s);
    final paint = Paint()
      ..isAntiAlias = true
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    if (gradient != null) {
      paint.shader = gradient!.createShader(const Rect.fromLTWH(0, 0, 24, 24));
    }
    for (final sh in _parse(icon)) {
      paint
        ..style = sh.fill ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = stroke;
      canvas.drawPath(sh.path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter o) =>
      o.icon != icon || o.color != color || o.stroke != stroke || o.gradient != gradient;
}

/// Draws a [ZenIcon]. Pass [gradient] for the gold premium treatment.
class ZenIconView extends StatelessWidget {
  const ZenIconView(
    this.icon, {
    super.key,
    this.size = 22,
    this.color = ZenColors.text,
    this.stroke = 1.8,
    this.gradient,
  });

  final ZenIcon icon;
  final double size;
  final Color color;
  final double stroke;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _IconPainter(icon, color, stroke, gradient),
        ),
      );
}
