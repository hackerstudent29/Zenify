import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design/zen/zen_adaptive_glass.dart';
import 'package:mobile/design/zen/zen_glass.dart';

void main() {
  test('smooth device keeps its glass', () {
    final g = GlassGovernor();
    var s = GlassStrength.high;
    for (var i = 0; i < 300; i++) {
      s = g.record(8, s);
    }
    expect(s, GlassStrength.high);
  });

  test('sustained jank steps down one level per window and ends at off', () {
    final g = GlassGovernor();
    var s = GlassStrength.high;
    for (var i = 0; i < 90; i++) {
      s = g.record(i.isEven ? 40 : 10, s);
    }
    expect(s, GlassStrength.medium);
    for (var i = 0; i < 90 * 3; i++) {
      s = g.record(45, s);
    }
    expect(s, GlassStrength.off);
  });

  test('never steps back up and waits for a full window', () {
    final g = GlassGovernor();
    var s = GlassStrength.low;
    for (var i = 0; i < 90; i++) {
      s = g.record(5, s);
    }
    expect(s, GlassStrength.low);
    final h = GlassGovernor();
    var m = GlassStrength.medium;
    for (var i = 0; i < 89; i++) {
      m = h.record(50, m);
    }
    expect(m, GlassStrength.medium);
  });
}
