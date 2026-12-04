import 'package:flutter/widgets.dart';

import 'zen_components.dart';
import 'zen_glass.dart';
import 'zen_haptics.dart';
import 'zen_icons.dart';
import 'zen_inputs.dart';
import 'zen_motion.dart';
import 'zen_tokens.dart';

/// Opens a spring-physics bottom sheet: it rises on a real spring, follows the
/// finger, and on release either snaps back or flings away carrying the
/// finger's velocity. Dragging down from the grabber, or over-scrolling the
/// content at its top, both dismiss.
Future<T?> showZenSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double heightFraction = 0.62,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(_ZenSheetRoute<T>(builder, heightFraction));
}

/// Close the nearest [showZenSheet] with an animation, optionally returning a value.
abstract final class ZenSheet {
  static void close(BuildContext context, [Object? result]) {
    context.getInheritedWidgetOfExactType<_SheetScope>()?.close(result);
  }
}

class _SheetScope extends InheritedWidget {
  const _SheetScope({required this.close, required super.child});
  final void Function(Object? result) close;
  @override
  bool updateShouldNotify(_SheetScope old) => false;
}

class _ZenSheetRoute<T> extends PopupRoute<T> {
  _ZenSheetRoute(this.builder, this.fraction);
  final WidgetBuilder builder;
  final double fraction;

  @override
  Color? get barrierColor => null; // we draw a spring-driven scrim ourselves
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => 'Dismiss';
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) =>
      _SheetHost<T>(builder: builder, fraction: fraction);
}

class _SheetHost<T> extends StatefulWidget {
  const _SheetHost({required this.builder, required this.fraction});
  final WidgetBuilder builder;
  final double fraction;
  @override
  State<_SheetHost<T>> createState() => _SheetHostState<T>();
}

class _SheetHostState<T> extends State<_SheetHost<T>> with SingleTickerProviderStateMixin {
  // 0 = fully open, 1 = fully hidden (fraction of sheet height).
  late final ZenSpring _hide = ZenSpring(vsync: this, initial: 1, spring: ZenSprings.smooth);
  bool _closing = false;
  Object? _result;
  double _height = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ZenMotion.reduce(context) ? _hide.value = 0 : _hide.animateTo(0, using: ZenSprings.heavy);
    });
  }

  @override
  void dispose() {
    _hide.dispose();
    super.dispose();
  }

  Future<void> _close([Object? result, double velocity = 0]) async {
    if (_closing) return;
    setState(() {
      _closing = true;
      _result = result;
    });
    ZenHaptics.tick();
    if (!ZenMotion.reduce(context)) {
      await _hide.animateTo(1.05, velocity: velocity, using: ZenSprings.smooth);
    }
    if (mounted) Navigator.of(context).pop(_result as T?);
  }

  void _dragBy(double dy) {
    _hide.stop();
    _hide.value = (_hide.value + dy / _height).clamp(-0.02, 1.0);
  }

  void _release(double vy) {
    final v = vy / _height; // fraction/second
    if (_hide.value > 0.32 || v > 1.2) {
      _close(null, v);
    } else {
      _hide.animateTo(0, velocity: v, using: ZenSprings.bouncy);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    _height = size.height * widget.fraction;
    return PopScope(
      canPop: _closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: _SheetScope(
        close: _close,
        child: AnimatedBuilder(
          animation: _hide.animation,
          builder: (context, _) {
            final open = (1 - _hide.value).clamp(0.0, 1.0);
            return Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.62 * open)),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _height,
                child: Transform.translate(
                  offset: Offset(0, _hide.value * _height),
                  child: _surface(context),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _surface(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ZenGlass(
      radius: ZenRadius.xl,
      tint: ZenColors.surfaceHi,
      borderColor: ZenColors.strokeStrong,
      child: Column(children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (d) => _dragBy(d.delta.dy),
          onVerticalDragEnd: (d) => _release(d.primaryVelocity ?? 0),
          child: const SizedBox(
            height: 28,
            width: double.infinity,
            child: Center(
              child: SizedBox(
                width: 38,
                height: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0x40FFFFFF),
                    borderRadius: BorderRadius.all(Radius.circular(3)),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is OverscrollNotification && n.overscroll < 0 && n.dragDetails != null) {
                _dragBy(-n.overscroll);
              } else if (n is ScrollEndNotification && _hide.value > 0 && !_closing) {
                _release(n.dragDetails?.primaryVelocity ?? 0);
              }
              return false;
            },
            child: ZenMaterial(child: Padding(padding: EdgeInsets.only(bottom: bottom), child: widget.builder(context))),
          ),
        ),
      ]),
    );
  }
}

/// Standard sheet header: small title and a round close button.
class ZenSheetHeader extends StatelessWidget {
  const ZenSheetHeader({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 14, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: ZenType.title.copyWith(fontSize: 22)),
              if (subtitle != null) ...[const SizedBox(height: 3), Text(subtitle!, style: ZenType.caption)],
            ]),
          ),
          ZenPressable(
            semanticLabel: 'Close',
            onTap: () => ZenSheet.close(context),
            child: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(color: ZenColors.surfaceTop, shape: BoxShape.circle),
              child: const Center(child: ZenIconView(ZenIcon.close, size: 16, color: ZenColors.textDim, stroke: 2.2)),
            ),
          ),
        ]),
      );
}
