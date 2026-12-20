import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design_system/widgets/pressable_scale.dart';
import 'search_category_catalog.dart';

class DiscoveryCategoryCard extends StatelessWidget {
  const DiscoveryCategoryCard({
    super.key,
    required this.spec,
    required this.onTap,
    required this.reduceMotion,
  });

  final SearchCategorySpec spec;
  final VoidCallback onTap;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final card = LayoutBuilder(
      builder: (context, bounds) {
        // 307 × 173 source tile. Keep layout proportional on compact screens.
        final unit = bounds.maxWidth / 307;
        final radius = BorderRadius.circular((11 * unit).clamp(4.0, 11.0));
        final caption = Positioned(
          left: 17 * unit,
          bottom: 19 * unit,
          right: 14 * unit,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomLeft,
            child: Text(
              spec.title,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'SF Pro',
                color: Colors.white,
                fontSize: (28 * unit).clamp(13.0, 28.0),
                fontWeight: FontWeight.w500,
                letterSpacing: -.35 * unit,
                height: 1.12,
              ),
            ),
          ),
        );
        return ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: spec.tint),
              Image.asset(
                spec.artwork,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => spec.captured
                    ? Stack(children: [caption])
                    : const SizedBox.shrink(),
              ),
              if (!spec.captured) caption,
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: const Color(0x36FFFFFF),
                    width: 1 / MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    return Semantics(
      label: spec.title,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: reduceMotion
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                onTap();
              },
              child: card,
            )
          : PressableScale(scale: .975, onTap: onTap, child: card),
    );
  }
}
