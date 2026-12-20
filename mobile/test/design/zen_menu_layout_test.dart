import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/zen_menu_route.dart';

void main() {
  const safe = Rect.fromLTRB(8, 32, 382, 780);
  ZenFloatingMenuLayout layout(Offset? anchor, {double width = 150}) =>
      ZenFloatingMenuLayout(safe: safe, anchor: anchor, width: width,
          maxHeightFraction: .85);

  test('small menu opens below actual tap even when above has more space', () {
    final menu = layout(const Offset(340, 610));
    final pos = menu.getPositionForChild(const Size(390, 800), const Size(150, 120));
    expect(pos, const Offset(232, 622));
  });
  test('lower tap opens above when menu does not fit below', () {
    final menu = layout(const Offset(340, 744));
    final pos = menu.getPositionForChild(const Size(390, 800), const Size(150, 140));
    expect(pos, const Offset(232, 592));
  });
  test('left anchor is kept near the left edge', () {
    final menu = layout(const Offset(20, 200));
    expect(menu.getPositionForChild(const Size(390, 800), const Size(150, 100)),
        const Offset(8, 212));
  });
  test('no fake header anchor for programmatic menus', () {
    final menu = layout(null);
    expect(menu.getPositionForChild(const Size(390, 800), const Size(150, 100)),
        const Offset(120, 356));
  });
  test('long menus are constrained to the larger available region', () {
    final menu = layout(const Offset(180, 400), width: 600);
    final bounds = menu.getConstraintsForChild(const BoxConstraints.tightFor(width: 390, height: 800));
    expect(bounds.maxWidth, 374);
    expect(bounds.maxHeight, 368);
  });
}
