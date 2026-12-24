import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Natural Earth 1:50m Manual Shaded Relief, equirectangular.
/// A reusable grid projects the texture with the same orthographic camera
/// as the country vectors. No platform view, depth buffer or offscreen layer.
class AtlasRelief {
  AtlasRelief(ui.Image image) {
    _paint.shader = ui.ImageShader(
      image,
      ui.TileMode.repeated,
      ui.TileMode.clamp,
      Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
      filterQuality: ui.FilterQuality.low,
    );
    for (int j = 0; j <= rows; j++) {
      final lat = math.pi * (.5 - j / rows);
      for (int i = 0; i <= cols; i++) {
        final lon = math.pi * (2 * i / cols - 1);
        final k = j * (cols + 1) + i;
        _xyz[3 * k] = math.cos(lat) * math.sin(lon);
        _xyz[3 * k + 1] = math.sin(lat);
        _xyz[3 * k + 2] = math.cos(lat) * math.cos(lon);
        _uv[2 * k] = image.width * i / cols;
        _uv[2 * k + 1] = image.height * j / rows;
      }
    }
  }
  static const rows = 40, cols = 80, n = (cols + 1) * (rows + 1);
  final _xyz = Float32List(n * 3),
      _uv = Float32List(n * 2),
      _points = Float32List(n * 2),
      _depth = Float32List(n);
  final _indices = Uint16List(rows * cols * 6);
  final _paint = ui.Paint()
    ..colorFilter = const ui.ColorFilter.matrix([
      0.55,
      0,
      0,
      0,
      -115,
      0,
      0.58,
      0,
      0,
      -112,
      0,
      0,
      0.68,
      0,
      -96,
      0,
      0,
      0,
      .22,
      0,
    ]);
  void paint(
    ui.Canvas canvas,
    ui.Offset o,
    double r,
    double sl,
    double cl,
    double sn,
    double cn,
  ) {
    for (int k = 0; k < n; k++) {
      final a = _xyz[3 * k], b = _xyz[3 * k + 1], c = _xyz[3 * k + 2];
      final z = a * sn + c * cn;
      _points[2 * k] = o.dx + r * (a * cn - c * sn);
      _points[2 * k + 1] = o.dy - r * (b * cl - z * sl);
      _depth[k] = b * sl + z * cl;
    }
    var count = 0;
    for (int j = 0; j < rows; j++) {
      for (int i = 0; i < cols; i++) {
        final a = j * (cols + 1) + i, b = a + cols + 1;
        if (_depth[a] + _depth[b] + _depth[a + 1] + _depth[b + 1] < 0) continue;
        _indices[count++] = a;
        _indices[count++] = b;
        _indices[count++] = a + 1;
        _indices[count++] = b;
        _indices[count++] = b + 1;
        _indices[count++] = a + 1;
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _points,
      textureCoordinates: _uv,
      indices: Uint16List.sublistView(_indices, 0, count),
    );
    canvas.drawVertices(mesh, ui.BlendMode.softLight, _paint);
    mesh.dispose();
  }

  void dispose() {
    (_paint.shader as ui.ImageShader?)?.dispose();
  }
}
