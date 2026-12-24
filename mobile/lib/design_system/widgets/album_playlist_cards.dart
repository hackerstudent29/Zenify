import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/settings_service.dart';

abstract final class AlbumPlaylistCards {
  static const gutter = 20.0;
  static const gap = 12.0;
  static const radius = 10.0;
  static const compactVideoRadius = 5.0;
  static const videoGap = 11.0;

  static bool classic(BuildContext context) =>
      context.select<SettingsState?, bool>((settings) =>
          settings?.classicAlbumPlaylistCards ?? false);

  static double square(double viewportWidth) =>
      ((viewportWidth - gutter - 2 * gap - 36) / 2)
          .clamp(140.0, 220.0)
          .toDouble();

  /// Shared compact 16:9 video card width (~41.5% of phone width so two full
  /// cards and a partial next card are visible across the row).
  static double videoWidth(double viewportWidth) =>
      (viewportWidth * 0.415).clamp(152.0, 210.0).toDouble();

  /// Shared corner radius for video cards respecting `classicAlbumPlaylistCards`.
  static double videoRadius(BuildContext context, {bool? isClassic}) =>
      (isClassic ?? classic(context)) ? radius : compactVideoRadius;

  /// Shared optional outline for video cards matching the selected card style.
  static Widget videoOutline(
    BuildContext context,
    Widget artwork, {
    bool? isClassic,
  }) {
    final classicMode = isClassic ?? classic(context);
    if (!classicMode) return artwork;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white12, width: 0.5),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: artwork,
    );
  }

  /// Use the same artwork size in a grid and center the available columns.
  static ({int columns, double inset, double width}) grid(double viewportWidth) {
    final available = math.max(1.0, viewportWidth - 2 * gutter);
    final width = math.min(square(viewportWidth), available);
    final columns = math.max(1, ((available + gap) / (width + gap)).floor());
    final inset = (viewportWidth - columns * width - (columns - 1) * gap) / 2;
    return (columns: columns, inset: inset, width: width);
  }

  static Widget outline(Widget artwork) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border.all(color: Colors.white12, width: .5),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: artwork,
  );
}
