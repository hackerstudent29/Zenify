import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// An opaque, low-resolution colour field derived from the actual cover.
/// The artwork's spatial colour distribution survives the bake; no invented hues.
@immutable
class ArtMeshField {
  const ArtMeshField({required this.image, required this.colors,
    required this.weights, required this.average, required this.scrim});
  final ui.Image image;
  final List<Color> colors;
  final List<double> weights;
  final Color average;
  /// Suggested dimming already baked into [image]. Do not apply it again.
  final double scrim;

  static const int resolution = 48;

  static Future<ArtMeshField> fromArtwork(ui.Image source, Rect crop) async {
    const n = resolution;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const rect = Rect.fromLTWH(0, 0, 48.0, 48.0);
    canvas.drawRect(rect, Paint()..color = const Color(0xFF141518));
    canvas.drawImageRect(source, crop, rect,
        Paint()..filterQuality = FilterQuality.medium);
    final picture = recorder.endRecording();
    late final ui.Image small;
    try {
      small = await picture.toImage(n, n);
    } finally {
      picture.dispose();
    }
    late final Uint8List pixels;
    try {
      final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw StateError('Could not read artwork pixels');
      pixels = Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } finally {
      small.dispose();
    }
    // The worker contains no engine objects, only RGB samples and numbers.
    final result = await compute(_buildArtMesh, pixels, debugLabel: 'Zenify art mesh');
    final image = await _rgbaImage(result.pixels, n);
    return ArtMeshField(image: image,
        colors: List<Color>.unmodifiable(result.colors.map((value) => Color(value))),
        weights: List<double>.unmodifiable(result.weights), average: Color(result.average),
        scrim: result.scrim);
  }
}

Future<ui.Image> _rgbaImage(Uint8List bytes, int n) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = ui.ImageDescriptor.raw(buffer, width: n, height: n,
        pixelFormat: ui.PixelFormat.rgba8888);
    codec = await descriptor.instantiateCodec();
    return (await codec.getNextFrame()).image;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

class _RGB {
  const _RGB(this.r, this.g, this.b);
  final double r, g, b;
  double get max => math.max(r, math.max(g, b));
  double get min => math.min(r, math.min(g, b));
  double get chroma => max - min;
  double get saturation => max == 0 ? 0 : chroma / max;
  double get luminance => .2126 * r + .7152 * g + .0722 * b;
  double get hue {
    if (chroma < 1e-6) return 0;
    final h = max == r ? (g - b) / chroma : max == g
        ? 2 + (b - r) / chroma : 4 + (r - g) / chroma;
    return (h / 6 + 1) % 1;
  }
  int get argb => 0xFF000000 | (_byte(r) << 16) | (_byte(g) << 8) | _byte(b);
  static int _byte(double x) => (x * 255).round().clamp(0, 255).toInt();
}

class _Bucket {
  double r = 0, g = 0, b = 0;
  int count = 0;
  void add(_RGB c) { r += c.r; g += c.g; b += c.b; count++; }
  _RGB get color => _RGB(r / count, g / count, b / count);
}

// Hue-sensitive distance; dark/neutral pixels are not forced into chromatic bins.
double _distance(_RGB a, _RGB b) {
  final dr = a.r-b.r, dg = a.g-b.g, db = a.b-b.b;
  final hueDelta = (a.hue-b.hue).abs();
  final hue = math.min(hueDelta, 1-hueDelta);
  final huePenalty = hue * math.min(a.chroma, b.chroma) * 2.4;
  final chromaticA = a.chroma >= .055 && a.max >= .075;
  final chromaticB = b.chroma >= .055 && b.max >= .075;
  return dr*dr + dg*dg + db*db + huePenalty*huePenalty +
      (chromaticA != chromaticB ? .012 : 0);
}

// Smooth, artwork-adaptive chroma grade. Work in HSV-like coordinates so
// a saturated emerald does not become grey-green when its value is lowered.
// Neutral covers are protected: zero chroma never acquires a synthetic hue.
double _smooth(double lo, double hi, double x) {
  final t = ((x-lo)/(hi-lo)).clamp(0.0,1.0).toDouble();
  return t*t*(3-2*t);
}

_RGB _withValueSaturation(_RGB c, double value, double sat) {
  if (c.chroma < 1e-8) return _RGB(value,value,value);
  final scale = value*sat/c.chroma;
  final base = value*(1-sat);
  return _RGB(base+(c.r-c.min)*scale,base+(c.g-c.min)*scale,
      base+(c.b-c.min)*scale);
}

_RGB _tone(_RGB c, double scrim) {
  final gate = _smooth(.018,.13,c.chroma)*_smooth(.045,.18,c.max);
  final enhanced = 1-math.pow(1-c.saturation,3.15).toDouble();
  final sat = (c.saturation+(enhanced-c.saturation)*gate)
      .clamp(0.0,.96).toDouble();
  // Maintain depth without crushing luminous stone/beige or bright covers.
  final value = (.035+.68*math.pow(c.max,.88)+
      .028*gate*math.sin(math.pi*c.max)).clamp(.035,.74).toDouble();
  return _withValueSaturation(c,value*(1-scrim),sat);
}

// Recover chroma lost by RGB averaging of adjacent, compatible hue families.
// Opposing colours may still pass through a neutral transition; do not
// arbitrarily choose a hue when chroma cancels or a neutral region dominates.
_RGB _recoverChroma(_RGB mixed, double meanChroma, double meanSat) {
  if (mixed.chroma < .008 || meanChroma < .012) return mixed;
  final coherence = (mixed.chroma/meanChroma).clamp(0.0,1.0).toDouble();
  final confidence = _smooth(.28,.78,coherence)*
      _smooth(.012,.075,mixed.chroma);
  final target = math.max(mixed.saturation,meanSat*.98);
  final saturation = (mixed.saturation+(target-mixed.saturation)*confidence)
      .clamp(0.0,.96).toDouble();
  return _withValueSaturation(mixed,mixed.max,saturation);
}

typedef _BakeResult = ({Uint8List pixels, List<int> colors, List<double> weights,
  int average, double scrim});

_BakeResult _buildArtMesh(Uint8List bytes) {
  const n = ArtMeshField.resolution, count = n*n;
  final samples = <_RGB>[];
  final buckets = <int,_Bucket>{};
  final overall = _Bucket();
  for (var i=0; i<count; i++) {
    final c = _RGB(bytes[i*4]/255, bytes[i*4+1]/255, bytes[i*4+2]/255);
    samples.add(c); overall.add(c);
    // Hue sectors with brightness separation, plus a neutral/shadow family.
    // Reds wrap naturally at hue 0; no RGB-bucket duplication of nearby shades.
    final neutral = c.chroma < .055 || c.max < .075;
    final key = neutral ? (c.max*4).floor().clamp(0,3).toInt()
        : 4 + (((c.hue*12+.5).floor())%12)*2 + (c.max >= .48 ? 1:0);
    (buckets[key] ??= _Bucket()).add(c);
  }
  final ordered = buckets.values.toList()..sort((a,b) =>
      (b.count*(1+.65*b.color.saturation)).compareTo(a.count*(1+.65*a.color.saturation)));
  final centers = <_RGB>[];
  // First retain distinct hue families, then spend remaining slots on tonal
  // variation. Multiple olive/green shades must not crowd out a real red.
  final families = <int>{};
  int family(_RGB c) => c.chroma < .055 || c.max < .075
      ? -1 : ((c.hue*12+.5).floor())%12;
  for (final bucket in ordered) {
    if (bucket.count < count*.006) continue;
    if (families.add(family(bucket.color))) centers.add(bucket.color);
    if (centers.length == 8) break;
  }
  for (final bucket in ordered) {
    if (centers.length == 8) break;
    if (bucket.count < count*.006) continue;
    if (centers.any((p) => _distance(bucket.color,p) < .019)) continue;
    centers.add(bucket.color);
  }
  if (centers.isEmpty) centers.add(overall.color);

  final assignments = List<int>.filled(count, 0);
  List<_Bucket> groups = [];
  // Refine centres; keep true artwork colours and spatial membership.
  for (var pass=0; pass<4; pass++) {
    groups = List.generate(centers.length, (_) => _Bucket());
    for (var i=0; i<count; i++) {
      var best=0; var d=double.infinity;
      for (var j=0; j<centers.length; j++) {
        final v=_distance(samples[i],centers[j]);
        if (v<d) {d=v;best=j;}
      }
      assignments[i]=best; groups[best].add(samples[i]);
    }
    if (pass<3) {
      for (var j=0; j<centers.length; j++) {
        if (groups[j].count>0) centers[j]=groups[j].color;
      }
    }
  }
  final active = List<int>.generate(groups.length,(i)=>i)
      .where((i)=>groups[i].count>0).toList()
      ..sort((a,b)=>groups[b].count.compareTo(groups[a].count));
  final average=overall.color;
  final scrim=(.035+.08*average.luminance).clamp(.035,.115).toDouble();
  final colors=[for(final j in active) _tone(groups[j].color,scrim)];
  final weights=[for(final j in active) groups[j].count/count];

  // Blur each spatial membership map rather than averaging opposing RGB hues.
  // A broad Gaussian field plus modest competition keeps red/green regions distinct.
  final maps=<Float64List>[];
  for (var k=0;k<active.length;k++) {
    final j=active[k];
    final mask=Float64List(count);
    for(var i=0;i<count;i++) {if(assignments[i]==j) mask[i]=1;}
    final local=_gaussian(mask,n,7.2);
    final broad=_gaussian(mask,n,13.0);
    final rare=colors[k].chroma>.035
        ? (math.pow(.20/math.max(weights[k],.008),.58)).clamp(1.0,1.8).toDouble() : 1.0;
    for(var i=0;i<count;i++) {
      local[i]=math.pow((.52*local[i]+.48*broad[i])*rare,1.40).toDouble();
    }
    maps.add(local);
  }
  final out=Uint8List(count*4);
  for(var i=0;i<count;i++) {
    double sum=0,r=0,g=0,b=0,chroma=0,sat=0;
    for(var j=0;j<maps.length;j++) {
      final w=maps[j][i]; final c=colors[j];
      sum+=w;r+=w*c.r;g+=w*c.g;b+=w*c.b;
      chroma+=w*c.chroma;sat+=w*c.saturation;
    }
    final c=sum>1e-12
        ? _recoverChroma(_RGB(r/sum,g/sum,b/sum),chroma/sum,sat/sum)
        : _tone(samples[i],scrim);
    out[i*4]=_RGB._byte(c.r);out[i*4+1]=_RGB._byte(c.g);
    out[i*4+2]=_RGB._byte(c.b);out[i*4+3]=255;
  }
  return (pixels:out,colors:colors.map((c)=>c.argb).toList(),weights:weights,
      average:average.argb,scrim:scrim);
}

Float64List _gaussian(Float64List input,int n,double sigma) {
  final radius=(sigma*2.5).ceil();
  final kernel=List<double>.generate(radius*2+1,
      (i)=>math.exp(-math.pow(i-radius,2)/(2*sigma*sigma)));
  final total=kernel.fold<double>(0,(a,b)=>a+b);
  for(var i=0;i<kernel.length;i++) {kernel[i]/=total;}
  final tmp=Float64List(n*n),out=Float64List(n*n);
  int reflect(int x) { if(x<0)return -x-1; if(x>=n)return 2*n-x-1; return x; }
  for(var y=0;y<n;y++) {for(var x=0;x<n;x++) {
    double v=0; for(var k=-radius;k<=radius;k++) {v+=input[y*n+reflect(x+k)]*kernel[k+radius];}
    tmp[y*n+x]=v;
  }}
  for(var y=0;y<n;y++) {for(var x=0;x<n;x++) {
    double v=0; for(var k=-radius;k<=radius;k++) {v+=tmp[reflect(y+k)*n+x]*kernel[k+radius];}
    out[y*n+x]=v;
  }}
  return out;
}

/// Continuous phase; no mode changes, jumps on seek, or beat-driven pulses.
class ArtMeshMotion extends ChangeNotifier {
  ArtMeshMotion() : _cycleSeconds = 32, _nowPlaying = false;
  ArtMeshMotion.nowPlaying() : _cycleSeconds = 54, _nowPlaying = true;

  final double _cycleSeconds;
  final bool _nowPlaying;
  double _phase = 0;
  double _elapsedSeconds = 0;
  double get phase => _phase;
  double get elapsedSeconds => _elapsedSeconds;
  void advance(double dt) {
    if (!dt.isFinite || dt <= 0) return;
    _elapsedSeconds += dt;
    _phase = (_phase + dt * 2 * math.pi / _cycleSeconds) % (2 * math.pi);
    notifyListeners();
  }
}

@immutable
class ArtMeshLayer {
  const ArtMeshLayer(this.id,{this.image,this.colors=const [],this.paletteIsToned=false});
  final String id;
  final ui.Image? image;
  final List<Color> colors;
  final bool paletteIsToned;
  static const neutral=ArtMeshLayer('neutral',colors:[Color(0xFF1D2024)],paletteIsToned:true);
}

@immutable
class ArtMeshWeight {
  const ArtMeshWeight(this.layer,this.weight);
  final ArtMeshLayer layer;
  final double weight;
}

/// Captures the actual displayed mixture when a new song interrupts a fade.
List<ArtMeshWeight> artMeshBlend(List<ArtMeshWeight> from,ArtMeshLayer to,double progress) {
  final p=progress.clamp(0.0,1.0).toDouble();
  final byId=<String,ArtMeshWeight>{};
  void add(ArtMeshLayer layer,double weight) {
    if(weight<=0)return;
    byId[layer.id]=ArtMeshWeight(layer,(byId[layer.id]?.weight??0)+weight);
  }
  for(final item in from) {add(item.layer,item.weight*(1-p));}
  add(to,p);
  return byId.values.toList(growable:false);
}

/// A single screen-covering mesh; texture coordinates (not text/cover widgets) move.
/// No runtime shader asset, ImageFilter, backdrop capture or per-frame readback.
class ArtMeshPainter extends CustomPainter {
  ArtMeshPainter({required this.motion,required this.transition,required this.from,
    required this.to}):super(repaint:Listenable.merge([motion,transition]));
  final ArtMeshMotion motion;
  final Animation<double> transition;
  final List<ArtMeshWeight> from;
  final ArtMeshLayer to;
  static const int _cols=18,_rows=28;
  static final Uint16List _indices=Uint16List.fromList([
    for(var y=0;y<_rows;y++) for(var x=0;x<_cols;x++) ...[
      y*(_cols+1)+x,y*(_cols+1)+x+1,(y+1)*(_cols+1)+x,
      y*(_cols+1)+x+1,(y+1)*(_cols+1)+x+1,(y+1)*(_cols+1)+x,
    ],
  ]);
  static final Float64List _identity=Float64List.fromList([
    1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1,
  ]);
  Size? _cachedSize;
  Float32List? _positions;
  Float32List _screenPositions(Size size) {
    if(size==_cachedSize&&_positions!=null)return _positions!;
    final result=Float32List((_cols+1)*(_rows+1)*2);
    var i=0;
    for(var y=0;y<=_rows;y++) {for(var x=0;x<=_cols;x++) {
      result[i++]=size.width*x/_cols;result[i++]=size.height*y/_rows;
    }}
    _cachedSize=size;return _positions=result;
  }

  Float32List _uv(double phase) {
    final data=Float32List((_cols+1)*(_rows+1)*2);
    if (motion._nowPlaying) {
      _writeNowPlayingUv(data, phase);
      return data;
    }
    // Integer harmonics meet at the loop boundary.
    final angle=phase+.22*math.sin(2*phase);
    final cs=math.cos(angle),sn=math.sin(angle);
    final zoom=.83+.09*math.sin(2*phase+.9);
    final dx=.16*math.sin(phase+.4)+.075*math.cos(3*phase);
    final dy=.17*math.cos(phase-.7)+.07*math.sin(2*phase);
    var i=0;
    for(var y=0;y<=_rows;y++) {for(var x=0;x<=_cols;x++) {
      final u=x/_cols-.5,v=y/_rows-.5;
      final a=(u*cs-v*sn)*zoom,b=(u*sn+v*cs)*zoom;
      data[i++]=.5+a+dx+.10*math.sin(2*math.pi*v+2*phase+.5)
          +.065*math.sin(2*math.pi*(u+v)-phase);
      data[i++]=.5+b+dy+.105*math.sin(2*math.pi*u-phase+1.2)
          +.06*math.cos(2*math.pi*(u-v)+3*phase);
    }}
    return data;
  }

  void _writeNowPlayingUv(Float32List data, double phase) {
    // Keep the field mostly upright. Three travelling bends move different
    // areas of the palette while the broad diagonal drift changes its balance.
    const turn = 2 * math.pi;
    final zoom = .78 + .035 * math.cos(phase + .7);
    final roll = .19 * math.sin(phase + .3) +
        .07 * math.sin(2 * phase - .7);
    final cosine = math.cos(roll);
    final sine = math.sin(roll);
    final driftX = .095 * math.sin(phase - .8);
    final driftY = .115 * math.cos(phase + .15);
    var index = 0;
    for (var row = 0; row <= _rows; row++) {
      final y = row / _rows;
      final v = y - .5;
      final lower = .35 + .65 * y;
      for (var column = 0; column <= _cols; column++) {
        final x = column / _cols;
        final u = x - .5;
        final lowerFold = math.sin(turn * (.48 * x + .37 * y) - phase + .55);
        final shoulderFold = math.sin(turn * (.58 * y - .21 * x) + 2 * phase);
        final upperFold = math.sin(turn * (.53 * x - .28 * y) + phase - 1.4);
        final horizontal = .088 * lowerFold * lower + .052 * shoulderFold;
        final vertical = .118 * lowerFold * lower - .058 * upperFold;
        data[index++] = _softTextureEdge(
          .5 + zoom * (u * cosine - v * sine) + driftX + horizontal,
        );
        data[index++] = _softTextureEdge(
          .5 + zoom * (u * sine + v * cosine) + driftY + vertical,
        );
      }
    }
  }

  // Compress overshoot smoothly at the borders so a moving pool fills the
  // edge without bringing a reflected copy back into the visible canvas.
  static double _softTextureEdge(double value) {
    const knee = .14;
    if (value < knee) return knee * math.exp((value - knee) / knee);
    if (value > 1 - knee) {
      return 1 - knee * math.exp((1 - knee - value) / knee);
    }
    return value;
  }

  @override
  void paint(Canvas canvas,Size size) {
    if(size.isEmpty)return;
    final layers=artMeshBlend(from,to,Curves.easeInOutCubic.transform(transition.value));
    if(layers.isEmpty)return;
    final positions=_screenPositions(size),uv=_uv(motion.phase);
    double cumulative=0;
    for(final item in layers) {
      cumulative+=item.weight;
      // Sequential opaque-base compositing exactly reproduces normalized weights.
      final alpha=(item.weight/cumulative).clamp(0.0,1.0).toDouble();
      final layer=item.layer;final image=layer.image;
      // Composite the complete opaque field; do not depend on the backend's
      // shader/vertex paint-alpha interpretation. Layers are only used in fades.
      final composite = alpha < .99999;
      if (composite) {
        canvas.saveLayer(Offset.zero & size, Paint()..color=Colors.white.withValues(alpha:alpha));
      }
      try {
      if(image!=null) {
        final coords=Float32List(uv.length);
        for(var i=0;i<uv.length;i+=2) {
          coords[i]=uv[i]*image.width;coords[i+1]=uv[i+1]*image.height;
        }
        final vertices=ui.Vertices.raw(ui.VertexMode.triangles,positions,
            textureCoordinates:coords,indices:_indices);
        final shader=ui.ImageShader(image,TileMode.mirror,TileMode.mirror,_identity,
            filterQuality:FilterQuality.medium);
        try {
          canvas.drawVertices(vertices,BlendMode.src,
              Paint()..shader=shader..color=Colors.white
                ..filterQuality=FilterQuality.medium);
        } finally {
          shader.dispose();
        }
      } else {
        final phase = motion.phase;
        final angle = motion._nowPlaying
            ? 1.1 + .32 * math.sin(phase) + .12 * math.sin(2 * phase)
            : phase;
        _paintFallback(canvas,size,layer,1.0,angle);
      }
      } finally {
        if (composite) canvas.restore();
      }
    }
  }

  static void _paintFallback(Canvas canvas,Size size,ArtMeshLayer layer,double alpha,double angle) {
    final raw=layer.colors.isEmpty?ArtMeshLayer.neutral.colors:layer.colors;
    final colors=[for(final c in raw) layer.paletteIsToned?c:
      Color(_tone(_RGB(c.r,c.g,c.b),.06).argb)];
    final rect=Offset.zero&size;
    if(colors.length==1) {
      canvas.drawRect(rect,Paint()..color=colors.first.withValues(alpha:alpha));return;
    }
    final a=Offset(size.width*(.5-.55*math.cos(angle)),size.height*(.5-.55*math.sin(angle)));
    final b=Offset(size.width*(.5+.55*math.cos(angle)),size.height*(.5+.55*math.sin(angle)));
    final shader=ui.Gradient.linear(a,b,colors);
    try {
      canvas.drawRect(rect,Paint()..color=Colors.white.withValues(alpha:alpha)
        ..shader=shader);
    } finally {
      shader.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant ArtMeshPainter old)=>old.motion!=motion||
      old.transition!=transition||old.from!=from||old.to!=to;
}
