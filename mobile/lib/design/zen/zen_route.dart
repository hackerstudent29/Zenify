import 'package:flutter/widgets.dart';

import 'zen_motion.dart';
import 'zen_tokens.dart';

/// Page route: the new page glides in with a fade + short slide + settle scale
/// while the page underneath recedes (scale + dim), like iOS.
class ZenPageRoute<T> extends PageRouteBuilder<T> {
  ZenPageRoute({required WidgetBuilder builder, super.settings})
      : super(
          opaque: true,
          barrierColor: ZenColors.ink,
          transitionDuration: const Duration(milliseconds: 460),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (context, _, _) => builder(context),
          transitionsBuilder: (context, anim, secondary, child) {
            if (ZenMotion.reduce(context)) return FadeTransition(opacity: anim, child: child);
            final inCurve = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
            final recede = CurvedAnimation(parent: secondary, curve: Curves.easeOutCubic);
            return AnimatedBuilder(
              animation: recede,
              builder: (_, c) => Transform.scale(
                scale: 1 - 0.05 * recede.value,
                child: Opacity(opacity: 1 - 0.35 * recede.value, child: c),
              ),
              child: FadeTransition(
                opacity: inCurve,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0.08, 0), end: Offset.zero).animate(inCurve),
                  child: child,
                ),
              ),
            );
          },
        );
}

/// Shared-element helper. Wrap the same artwork on both pages with the same tag.
class ZenHero extends StatelessWidget {
  const ZenHero({super.key, required this.tag, required this.child});
  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) => Hero(
        tag: tag,
        flightShuttleBuilder: (_, anim, _, _, toContext) => ScaleTransition(
          scale: Tween<double>(begin: 0.98, end: 1).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
          child: (toContext.widget as Hero).child,
        ),
        child: child,
      );
}
