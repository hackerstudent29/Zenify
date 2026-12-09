import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/settings_service.dart';

abstract final class AlbumPlaylistCards {
  static const gutter = 20.0;
  static const gap = 12.0;
  static const radius = 10.0;

  static bool classic(BuildContext context) =>
      context.select<SettingsState?, bool>((settings) =>
          settings?.classicAlbumPlaylistCards ?? false);

  static double square(double viewportWidth) =>
      ((viewportWidth - gutter - 2 * gap - 36) / 2)
          .clamp(140.0, 220.0)
          .toDouble();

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
