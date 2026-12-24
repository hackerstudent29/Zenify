import 'package:flutter/widgets.dart';

import '../../design_system/widgets/zen_cached_artwork.dart';
import 'zen_icons.dart';
import 'zen_motion.dart';
import 'zen_tokens.dart';

/// Card geometry per content category:
/// artists are round, songs/albums square, videos wide (16:9), posters portrait.
enum ArtworkShape { circle, square, wide, portrait }

extension ArtworkShapeX on ArtworkShape {
  double get aspect => switch (this) {
        ArtworkShape.circle || ArtworkShape.square => 1,
        ArtworkShape.wide => 16 / 9,
        ArtworkShape.portrait => 3 / 4,
      };
  ZenIcon get glyph => switch (this) {
        ArtworkShape.circle => ZenIcon.user,
        ArtworkShape.square => ZenIcon.note,
        ArtworkShape.wide => ZenIcon.play,
        ArtworkShape.portrait => ZenIcon.disc,
      };
}

abstract final class ZenImages {
  static final RegExp _yt = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// Only https is allowed (Android blocks cleartext, and it keeps tracking
  /// pixels / mixed content out). Returns null for anything else.
  static String? safeUrl(String? url) {
    if (url == null) return null;
    final u = Uri.tryParse(url.trim());
    if (u == null || u.scheme != 'https' || u.host.isEmpty) return null;
    return u.toString();
  }

  /// Best artwork URL for a track: explicit cover, else the YouTube still
  /// when the id looks like a video id (with or without `yt-` prefix).
  static String? forTrack(String trackId, String? coverUrl) {
    final c = safeUrl(coverUrl);
    if (c != null) return c;
    final rawYt = trackId.startsWith('yt-') ? trackId.substring(3) : trackId;
    if (_yt.hasMatch(rawYt)) return 'https://i.ytimg.com/vi/$rawYt/hqdefault.jpg';
    return null;
  }
}

/// Network artwork with decode-size capping, fade-in and a generated
/// gradient fallback (so a missing image still looks designed).
class ZenArtwork extends StatelessWidget {
  const ZenArtwork({
    super.key,
    required this.seed,
    this.url,
    this.shape = ArtworkShape.square,
    this.width = 96,
    this.glow = false,
  });

  final String seed;
  final String? url;
  final ArtworkShape shape;
  final double width;

  /// Soft colored shadow under the artwork.
  final bool glow;

  double get height => width / shape.aspect;

  BorderRadius get _radius => shape == ArtworkShape.circle
      ? BorderRadius.circular(width)
      : BorderRadius.circular(width * (shape == ArtworkShape.wide ? 0.07 : 0.13));

  @override
  Widget build(BuildContext context) {
    final pal = ZenColors.palette(seed);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final safe = ZenImages.safeUrl(url);

    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: pal),
      ),
      child: Center(
        child: Opacity(
          opacity: 0.5,
          child: ZenIconView(shape.glyph, size: width * 0.34, color: ZenColors.text, stroke: 1.6),
        ),
      ),
    );

    final Widget image = ZenCachedArtwork(
      url: safe,
      fallbackVideoId: seed,
      targetSize: (width * dpr).round().clamp(96, 600),
      memCacheWidth: (width * dpr).round().clamp(32, 900),
      isArtistAvatar: shape == ArtworkShape.circle,
      isBanner: shape == ArtworkShape.wide,
      fit: BoxFit.cover,
      fadeInDuration: ZenDurations.base,
      placeholder: fallback,
      errorWidget: fallback,
    );

    return RepaintBoundary(
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: _radius,
          boxShadow: glow
              ? [BoxShadow(color: pal.first.withValues(alpha: 0.55), blurRadius: 28, offset: const Offset(0, 14))]
              : null,
        ),
        child: ClipRRect(
          borderRadius: _radius,
          child: Stack(fit: StackFit.expand, children: [
            fallback, // shows under the fading-in image
            image,
            // hairline + soft top light for a physical feel
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: _radius,
                border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x1AFFFFFF), Color(0x00FFFFFF), Color(0x33000000)],
                  stops: [0, 0.45, 1],
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
