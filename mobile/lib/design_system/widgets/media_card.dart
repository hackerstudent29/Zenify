import 'package:flutter/material.dart';
import '../../utils/media_normalizer.dart';
import '../tokens/app_colors.dart';
import '../tokens/app_spacing.dart';
import '../tokens/app_typography.dart';
import 'album_playlist_cards.dart';
import 'equalizer_bars.dart';
import 'marquee_text.dart';
import 'monogram_avatar.dart';
import 'pressable_scale.dart';
import 'zen_cached_artwork.dart';

/// Reusable Apple Music-style Media Card (albums, playlists, tracks, artists)
class MediaCard extends StatelessWidget {
  const MediaCard({
    super.key,
    required this.title,
    this.subtitle,
    this.imageUrl,
    this.fallbackVideoId,
    this.isCircular = false,
    this.width = 170.0,
    this.twoLineTitle = false,
    this.borderRadius,
    this.classicArtwork,
    this.isPlaying = false,
    this.formatSubtitleAsArtist = true,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? imageUrl;
  final String? fallbackVideoId;
  final bool isCircular;
  final double width;
  final bool twoLineTitle;
  final double? borderRadius;
  final bool? classicArtwork;
  final bool isPlaying;
  final bool formatSubtitleAsArtist;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fallback = MonogramAvatar(
      name: title,
      size: width,
      isCircle: isCircular,
    );
    final imageWidget = ZenCachedArtwork(
      url: imageUrl,
      fallbackVideoId: fallbackVideoId,
      targetSize: (width * 3).round().clamp(360, 800),
      memCacheWidth: (width * 3).round().clamp(360, 900),
      isArtistAvatar: isCircular,
      fit: BoxFit.cover,
      width: width,
      height: width,
      placeholder: Container(
        color: AppColors.surface2,
        child: const Center(
          child: Icon(Icons.music_note, color: AppColors.textTertiary, size: 32),
        ),
      ),
      errorWidget: fallback,
    );

    final isClassic = classicArtwork ?? AlbumPlaylistCards.classic(context);
    final double effectiveRadius = borderRadius ??
        (isClassic && !isCircular ? AlbumPlaylistCards.radius : AppSpacing.rCard);

    return PressableScale(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: isCircular ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Artwork with deep shadow and fullview player-style artwork curve
            Container(
              width: width,
              height: width,
              decoration: BoxDecoration(
                color: const Color(0xFF18181B),
                shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: isCircular ? null : BorderRadius.circular(effectiveRadius),
                boxShadow: [
                  if (!isClassic) BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              foregroundDecoration: isClassic && !isCircular
                  ? BoxDecoration(
                      border: Border.all(color: Colors.white12, width: .5),
                      borderRadius: BorderRadius.circular(effectiveRadius),
                    )
                  : null,
              child: ClipRRect(
                borderRadius: isCircular
                    ? BorderRadius.circular(width / 2)
                    : BorderRadius.circular(effectiveRadius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    imageWidget,
                    if (isPlaying)
                      ColoredBox(
                        color: Colors.black.withValues(alpha: 0.44),
                        child: Center(
                          child: Container(
                            width: (width * 0.36).clamp(48.0, 56.0),
                            height: (width * 0.36).clamp(48.0, 56.0),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.52),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: EqualizerBars(
                                isPlaying: isPlaying,
                                size: (width * 0.20).clamp(28.0, 32.0),
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s8),

            // Title
            twoLineTitle
                ? Text(
                    title,
                    textAlign: isCircular ? TextAlign.center : TextAlign.left,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.cardTitle,
                  )
                : MarqueeText(
                    isCircular ? title : MediaNormalizer.cleanCompactTitle(title),
                    textAlign: isCircular ? TextAlign.center : TextAlign.left,
                    style: AppTypography.cardTitle,
                  ),

            // Subtitle
            if (subtitle != null || isCircular)
              MarqueeText(
                (isCircular && (subtitle == null || subtitle!.trim().isEmpty || subtitle!.trim().toLowerCase() == 'unknown artist'))
                    ? 'Artist'
                    : (formatSubtitleAsArtist
                        ? MediaNormalizer.formatArtists(subtitle ?? '')
                        : (subtitle ?? '')),
                textAlign: isCircular ? TextAlign.center : TextAlign.left,
                style: AppTypography.subtitle,
              ),
          ],
        ),
      ),
    );
  }
}
