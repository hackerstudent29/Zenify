import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/icon_press_ripple.dart';

void main() {
  Widget host(VoidCallback tap, {bool enabled = true, bool reduce = false}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Center(
            child: IconPressRipple(
              enabled: enabled,
              radius: 37,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? tap : null,
                child: const SizedBox.square(dimension: 44),
              ),
            ),
          ),
        ),
      );

  final target = find.byType(IconPressRipple);
  final disc = find.byKey(const ValueKey('zenify.press.disc'));

  testWidgets('a fast tap expands beyond the hit area and fades once', (t) async {
    var taps = 0;
    await t.pumpWidget(host(() => taps++));
    expect(t.getSize(target), const Size.square(44));
    expect(disc, findsNothing);
    await t.tapAt(t.getCenter(target) + const Offset(30, 0));
    expect(taps, 0);
    await t.tap(target);
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    expect(t.getSize(disc), const Size.square(56));
    expect(disc, paints..circle(radius: 28));
    await t.pumpAndSettle();
    expect(disc, findsNothing);
    expect(taps, 1);
  });

  testWidgets('cancellation, scroll and disabled controls leave no ripple', (t) async {
    var taps = 0;
    await t.pumpWidget(host(() => taps++));
    final touch = await t.startGesture(t.getCenter(target));
    await t.pumpAndSettle();
    expect(t.getSize(disc), const Size.square(56));
    expect(disc, paints..circle(radius: 28));
    await touch.cancel();
    await t.pump();
    expect(disc, findsNothing);
    await t.drag(target, const Offset(0, 90));
    await t.pump();
    expect(disc, findsNothing);
    await t.pumpWidget(host(() => taps++, enabled: false));
    await t.tap(target, warnIfMissed: false);
    await t.pump();
    expect(disc, findsNothing);
    expect(taps, 0);
  });

  testWidgets('reduced motion gives a stationary pressed state', (t) async {
    await t.pumpWidget(host(() {}, reduce: true));
    final touch = await t.startGesture(t.getCenter(target));
    await t.pump();
    expect(disc, paints..circle(radius: 28));
    await touch.up();
    await t.pump();
    expect(disc, findsNothing);
  });

  testWidgets('the circle extends past a clipped parent without blocking taps', (t) async {
    var taps = 0;
    await t.pumpWidget(MaterialApp(
      home: Center(
        child: ClipRect(
          child: IconPressRipple(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox.square(dimension: 40),
            ),
          ),
        ),
      ),
    ));
    await t.tap(target);
    await t.pump();
    expect(taps, 1);
    expect(t.getCenter(disc), t.getCenter(target));
    expect(t.getSize(disc), const Size.square(52));
    expect(find.descendant(of: target, matching: disc), findsNothing);
    await t.tap(target);
    await t.pump();
    expect(taps, 2);
    expect(disc, findsOneWidget);
    await t.pumpAndSettle();
    expect(disc, findsNothing);
  });

  testWidgets('removing a pressed button clears the overlay', (t) async {
    await t.pumpWidget(host(() {}));
    final touch = await t.startGesture(t.getCenter(target));
    await t.pump();
    expect(disc, findsOneWidget);
    await t.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await t.pumpAndSettle();
    expect(disc, findsNothing);
    await touch.cancel();
    expect(t.takeException(), isNull);
  });
}
