import 'package:flutter/material.dart';

import '../../services/settings_service.dart';

/// Shared artwork renderer displaying a flat dominant-colour placeholder until
/// the first decoded frame arrives, with zero shimmer, spinner, or layout shift.
class ZenArtwork extends StatelessWidget {
  const ZenArtwork({
    super.key,
    required this.imageProvider,
    required this.width,
    required this.height,
    required this.placeholderColor,
    this.radius = 6,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.circular = false,
    this.showBorder = true,
    this.fadeDuration = const Duration(milliseconds: 200),
    this.errorFallback,
    this.onFirstFrame,
  });

  final ImageProvider imageProvider;
  final double? width;
  final double? height;
  final Color placeholderColor;
  final double radius;
  final BoxFit fit;
  final Alignment alignment;
  final bool circular;
  final bool showBorder;
  final Duration fadeDuration;
  final Widget? errorFallback;
  final VoidCallback? onFirstFrame;

  @override
  Widget build(BuildContext context) {
    final resolvedRadius = circular && width != null && width!.isFinite
        ? width! / 2
        : radius;
    final borderRadius = BorderRadius.circular(resolvedRadius);
    final reduceMotion =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final effectiveFade = reduceMotion ? Duration.zero : fadeDuration;

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: placeholderColor),
            Image(
              image: imageProvider,
              width: width,
              height: height,
              fit: fit,
              alignment: alignment,
              gaplessPlayback: false,
              filterQuality: FilterQuality.medium,
              frameBuilder: (context, child, frame, synchronous) {
                if (frame != null || synchronous) {
                  onFirstFrame?.call();
                }
                if (synchronous || effectiveFade == Duration.zero) {
                  return child;
                }
                return AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: effectiveFade,
                  curve: Curves.easeOutCubic,
                  child: child,
                );
              },
              errorBuilder: (context, error, stackTrace) {
                return errorFallback ?? const SizedBox.expand();
              },
            ),
            if (showBorder)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: borderRadius,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                      width: 0.5,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
