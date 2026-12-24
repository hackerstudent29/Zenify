import 'package:flutter/material.dart';

/// Crisp vector-rendered Top 100 & City Top 25 chart artwork (sharp at any DPI).
class ChartArtworkTile extends StatelessWidget {
  const ChartArtworkTile({
    super.key,
    required this.title,
    required this.size,
    required this.radius,
  });

  final String title;
  final double size;
  final double radius;

  static bool isChartTitle(String title) {
    final t = title.toLowerCase();
    return t.contains('top 100') || t.contains('top 25');
  }

  @override
  Widget build(BuildContext context) {
    final lower = title.toLowerCase();
    final isTop25 = lower.contains('top 25');
    final region = _extractRegion(title);
    final colors = _paletteFor(lower);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: isTop25
                    ? _SkylinePainter(accent: colors.last)
                    : _VinylGroovesPainter(),
              ),
              Padding(
                padding: EdgeInsets.all(size * 0.10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isTop25 ? 'TOP 25' : 'TOP 100',
                          style: TextStyle(
                            fontFamily: 'SF Pro Display',
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: (size * 0.095).clamp(11.0, 16.0),
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        Icon(
                          isTop25
                              ? Icons.location_city_rounded
                              : Icons.public_rounded,
                          size: (size * 0.11).clamp(14.0, 20.0),
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isTop25 ? '25' : '100',
                          style: TextStyle(
                            fontFamily: 'SF Pro Display',
                            color: Colors.white,
                            fontSize: (size * 0.30).clamp(32.0, 56.0),
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.5,
                            height: 0.92,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          region.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            color: Colors.white.withValues(alpha: 0.90),
                            fontSize: (size * 0.088).clamp(10.5, 15.0),
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _extractRegion(String title) {
    final idx = title.indexOf(':');
    if (idx >= 0 && idx + 1 < title.length) {
      return title.substring(idx + 1).trim();
    }
    return title
        .replaceAll(RegExp(r'top\s*(?:100|25)', caseSensitive: false), '')
        .trim();
  }

  static List<Color> _paletteFor(String lower) {
    if (lower.contains('global')) {
      return const [Color(0xFFFF2D55), Color(0xFF9E1133)];
    }
    if (lower.contains('india')) {
      return const [Color(0xFFFF6B00), Color(0xFF15803D)];
    }
    if (lower.contains('mumbai')) {
      return const [Color(0xFF0A84FF), Color(0xFF1E3A8A)];
    }
    if (lower.contains('delhi')) {
      return const [Color(0xFFBF5AF2), Color(0xFF581C87)];
    }
    if (lower.contains('bengaluru') || lower.contains('bangalore')) {
      return const [Color(0xFF10B981), Color(0xFF065F46)];
    }
    if (lower.contains('top 25')) {
      return const [Color(0xFF5E5CE6), Color(0xFF312E81)];
    }
    return const [Color(0xFFE11D48), Color(0xFF881337)];
  }
}

class _VinylGroovesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.85, size.height * 0.42);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withValues(alpha: 0.14);
    for (final frac in const [0.22, 0.34, 0.46, 0.58, 0.70]) {
      canvas.drawCircle(center, size.width * frac, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SkylinePainter extends CustomPainter {
  const _SkylinePainter({required this.accent});
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.78)
      ..lineTo(size.width * 0.12, size.height * 0.78)
      ..lineTo(size.width * 0.12, size.height * 0.62)
      ..lineTo(size.width * 0.24, size.height * 0.62)
      ..lineTo(size.width * 0.24, size.height * 0.72)
      ..lineTo(size.width * 0.36, size.height * 0.72)
      ..lineTo(size.width * 0.36, size.height * 0.50)
      ..lineTo(size.width * 0.48, size.height * 0.50)
      ..lineTo(size.width * 0.48, size.height * 0.68)
      ..lineTo(size.width * 0.62, size.height * 0.68)
      ..lineTo(size.width * 0.62, size.height * 0.42)
      ..lineTo(size.width * 0.74, size.height * 0.42)
      ..lineTo(size.width * 0.74, size.height * 0.60)
      ..lineTo(size.width * 0.86, size.height * 0.60)
      ..lineTo(size.width * 0.86, size.height * 0.70)
      ..lineTo(size.width, size.height * 0.70)
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant _SkylinePainter oldDelegate) =>
      oldDelegate.accent != accent;
}
