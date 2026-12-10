import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'apple_glass.dart';

/// The same glass configuration as header buttons, with no private tint.
class MediaActionSurface extends StatelessWidget {
  const MediaActionSurface({super.key, required this.child,
    this.maxHeight, this.floating = false, this.radius = const BorderRadius.vertical(top: Radius.circular(20))});
  final Widget child;
  final double? maxHeight;
  final bool floating;
  final BorderRadius radius;

  static Color foregroundOf(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LiquidGlassController.instance,
    child: child,
    builder: (context, content) {
      final glass = LiquidGlassController.instance;
      final fg = glass.dropdownForeground;
      final scheme = Theme.of(context).colorScheme.copyWith(onSurface: fg,
          onSurfaceVariant: fg.withValues(alpha: .65));
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight ?? MediaQuery.sizeOf(context).height * .85),
        child: AppleGlass(borderRadius: radius, tint: glass.dropdownTint, overrideConfig: glass.dropdownConfig, shadow: false,
          child: Theme(
            data: Theme.of(context).copyWith(colorScheme: scheme,
              iconTheme: IconThemeData(color: fg),
              textTheme: Theme.of(context).textTheme.apply(fontFamily: 'SF Pro', bodyColor: fg, displayColor: fg)),
            child: Material(type: MaterialType.transparency, child: content!),
          ),
        ),
      );
    },
  );
}

/// Paired share and menu buttons keep their positions as the island expands.
class MediaHeaderActions extends StatelessWidget {
  const MediaHeaderActions({super.key, required this.onShare, this.onMore, this.onMoreAt,
    required this.scroll, required this.revealOffset, this.diameter = 36,
    this.gap = 7, this.glyphSize = 17, this.verticalMenu = false}) : assert(onMore != null || onMoreAt != null);
  final VoidCallback onShare;
  final VoidCallback? onMore;
  final ValueChanged<Offset?>? onMoreAt;
  final ScrollController scroll;
  final double revealOffset;
  final double diameter, gap, glyphSize;
  final bool verticalMenu;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LiquidGlassController.instance,
    builder: (context, _) {
      Widget button(IconData icon, String label, VoidCallback tap) {
        final fg = LiquidGlassController.instance.headerForeground;
        final body = SizedBox(width: diameter, height: diameter,
          child: Center(child: Icon(icon, size: glyphSize, color: fg)));
        return Semantics(button: true, label: label,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap,
            child: AppleGlass(
              borderRadius: BorderRadius.circular(diameter / 2),
              shadow: false,
              child: body,
            )));
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        button(verticalMenu ? Icons.share_rounded : CupertinoIcons.share, 'Share', onShare), SizedBox(width: gap),
        Builder(builder: (anchorContext) => button(
          verticalMenu ? CupertinoIcons.ellipsis_vertical : CupertinoIcons.ellipsis,
          'More',
          () {
            final box = anchorContext.findRenderObject();
            if (onMoreAt case final callback?) {
              callback(box is RenderBox && box.hasSize
                  ? box.localToGlobal(box.size.center(Offset.zero))
                  : null);
            } else {
              onMore?.call();
            }
          },
        )),
      ]);
    },
  );
}
