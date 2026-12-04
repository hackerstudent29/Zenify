/// Largest-remainder rounding: integer percentages that always sum to 100.
///
/// [values] are non-negative weights (ms, counts...). Returns one int per
/// input in the same order. An all-zero input returns all zeros.
List<int> roundPercentsTo100(List<num> values) {
  final total = values.fold<double>(0, (s, v) => s + (v < 0 ? 0 : v.toDouble()));
  if (values.isEmpty || total <= 0) return List<int>.filled(values.length, 0);

  final raw = [for (final v in values) (v < 0 ? 0 : v.toDouble()) / total * 100];
  final floors = [for (final r in raw) r.floor()];
  var remaining = 100 - floors.fold<int>(0, (s, v) => s + v);

  final order = List<int>.generate(values.length, (i) => i)
    ..sort((a, b) {
      final byRem = (raw[b] - floors[b]).compareTo(raw[a] - floors[a]);
      return byRem != 0 ? byRem : a.compareTo(b); // stable tie-break
    });

  for (final i in order) {
    if (remaining <= 0) break;
    if (raw[i] > 0) {
      floors[i]++;
      remaining--;
    }
  }
  return floors;
}
