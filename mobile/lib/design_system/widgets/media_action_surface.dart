import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'apple_glass.dart';

/// One clipped optical backdrop per sheet, not one per action row.
/// The neutral inner coating keeps white menu labels readable over bright art.
class MediaActionSurface extends StatelessWidget {
  const MediaActionSurface({super.key, required this.child,
    this.maxHeight, this.radius = const BorderRadius.vertical(top: Radius.circular(20))});
  final Widget child;
  final double? maxHeight;
  final BorderRadius radius;
  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight ?? MediaQuery.sizeOf(context).height * .85),
      child: ClipRRect(
        borderRadius: radius,
        child: AppleGlass(
          borderRadius: radius,
          shadow: false,
          child: ColoredBox(
            color: const Color(0xB81C1C1E),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

/// Paired share and menu buttons keep their positions as the island expands.
class MediaHeaderActions extends StatelessWidget {
  const MediaHeaderActions({super.key, required this.onShare, required this.onMore,
    required this.scroll, required this.revealOffset, this.diameter = 36,
    this.gap = 7, this.glyphSize = 17, this.verticalMenu = false});
  final VoidCallback onShare, onMore;
  final ScrollController scroll;
  final double revealOffset;
  final double diameter, gap, glyphSize;
  final bool verticalMenu;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LiquidGlassController.instance,
      LiquidGlassController.instance.musicDock,
    ]),
    builder: (context, _) {
      Widget button(IconData icon, String label, VoidCallback tap) {
        final fg = LiquidGlassController.instance.chromeForeground;
        final body = SizedBox(width: diameter, height: diameter,
          child: Center(child: Icon(icon, size: glyphSize, color: fg)));
        return Semantics(button: true, label: label,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap,
            child: AppleGlass(
              borderRadius: BorderRadius.circular(diameter / 2),
              musicChrome: true,
              shadow: false,
              child: body,
            )));
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        button(verticalMenu ? Icons.share_rounded : CupertinoIcons.share, 'Share', onShare), SizedBox(width: gap),
        button(verticalMenu ? CupertinoIcons.ellipsis_vertical : CupertinoIcons.ellipsis, 'More', onMore),
      ]);
    },
  );
}
