import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../services/artwork_color_service.dart';
import '../../services/artwork_memory.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../models/track.dart';
import '../../services/dock_visibility.dart';

/* ------------------------------------------------------------------ */
/*  Springs                                                             */
/* ------------------------------------------------------------------ */
const kSheetSpring = SpringDescription(mass: 1, stiffness: 320, damping: 34);
const kSoftSpring = SpringDescription(mass: 1, stiffness: 240, damping: 28);
const kPauseSpring = SpringDescription(mass: 0.6, stiffness: 300, damping: 22);
const kSnappySpring = SpringDescription(mass: 0.8, stiffness: 420, damping: 30);

extension SpringDrive on AnimationController {
  /// Inherits the current velocity when interrupted mid-flight, so tapping
  /// during an animation reverses it smoothly instead of restarting.
  TickerFuture springTo(
    double target, {
    SpringDescription spring = kSheetSpring,
    double? velocity,
  }) => animateWith(
    SpringSimulation(
      spring,
      value,
      target,
      velocity ?? (isAnimating ? this.velocity : 0),
    ),
  );
}

/// A [Curve] backed by a real spring simulation (0 → 1). Lets route / implicit
/// animations use spring motion. May overshoot slightly above 1.
class SpringCurve extends Curve {
  const SpringCurve([this.spring = kSheetSpring, this.seconds = 0.5]);
  final SpringDescription spring;
  final double seconds;

  @override
  double transformInternal(double t) =>
      SpringSimulation(spring, 0, 1, 0).x(t * seconds);
}

/* ------------------------------------------------------------------ */
/*  SpringPop: a springy "kick" for any widget                          */
/* ------------------------------------------------------------------ */
/// Wraps [child] and, whenever [trigger] changes value or [pulse] notifies,
/// kicks it with a real spring: scale up/down by [scale] and nudge by
/// ([dx], [dy]) pixels, then settles back with a little overshoot.
///
///  • play / pause glyph      → trigger: isPlaying
///  • previous / next buttons → pulse: a ValueNotifier bumped on every skip,
///                              dx = ∓12 so the icon nudges in its direction
///  • lyrics / queue toggles  → trigger: panel open state
class SpringPop extends StatefulWidget {
  const SpringPop({
    super.key,
    required this.child,
    this.trigger,
    this.pulse,
    this.scale = 0.25,
    this.dx = 0,
    this.dy = 0,
    this.strength = 40,
  });

  final Widget child;
  final Object? trigger;
  final Listenable? pulse;
  final double scale;
  final double dx;
  final double dy;

  /// Initial spring velocity (40 ≈ a peak displacement of 0.75).
  final double strength;

  @override
  State<SpringPop> createState() => _SpringPopState();
}

class _SpringPopState extends State<SpringPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  @override
  void initState() {
    super.initState();
    widget.pulse?.addListener(_kick);
  }

  @override
  void didUpdateWidget(covariant SpringPop old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse) {
      old.pulse?.removeListener(_kick);
      widget.pulse?.addListener(_kick);
    }
    if (old.trigger != widget.trigger) _kick();
  }

  @override
  void dispose() {
    widget.pulse?.removeListener(_kick);
    _c.dispose();
    super.dispose();
  }

  void _kick() {
    if (!mounted) return;
    _c.value = 0;
    _c.animateWith(SpringSimulation(kPauseSpring, 0, 0, widget.strength));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) {
        final v = _c.value;
        return Transform.translate(
          offset: Offset(widget.dx * v, widget.dy * v),
          child: Transform.scale(scale: 1 + widget.scale * v, child: child),
        );
      },
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Direction-aware text swap (title / artist change)                   */
/* ------------------------------------------------------------------ */
/// Slides + fades old text out and new text in. [dir] = 1 when going to the
/// next track (new text arrives from the right), -1 for previous.
class SwapText extends StatelessWidget {
  const SwapText(
    this.text, {
    super.key,
    required this.style,
    this.dir = 1,
    this.delay = 0,
    this.maxLines = 1,
  });

  final String text;
  final TextStyle style;
  final int dir;
  final double delay;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final current = ValueKey<String>(text);
    return AnimatedSwitcher(
      duration: Duration(
        milliseconds: 360 + (delay.clamp(0.0, 0.9) * 200).round(),
      ),
      reverseDuration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) {
        final incoming = child.key == current;
        return FadeTransition(
          opacity: anim,
          child: AnimatedBuilder(
            animation: anim,
            child: child,
            builder: (_, c) {
              // incoming: slides in from dir side; outgoing: leaves to the opposite side
              final v = anim.value;
              final dx = incoming
                  ? (1 - v) * 28.0 * dir
                  : (1 - v) * -28.0 * dir;
              return Transform.translate(offset: Offset(dx, 0), child: c);
            },
          ),
        );
      },
      layoutBuilder: (cur, prev) =>
          Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
      child: Text(
        text,
        key: current,
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Staggered fade + rise on first appearance                           */
/* ------------------------------------------------------------------ */
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.dy = 16,
  });
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.springTo(1, spring: kSoftSpring);
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) _c.springTo(1, spring: kSoftSpring);
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: _c.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - _c.value) * widget.dy),
          child: child,
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Cover image                                                         */
/* ------------------------------------------------------------------ */
class CoverImage extends StatelessWidget {
  const CoverImage(this.url, {super.key, this.fit = BoxFit.cover});
  final String url;
  final BoxFit fit;

  static Widget _empty(double size) => Container(
    color: const Color(0xFF18181B),
    child: Center(
      child: Icon(
        CupertinoIcons.music_note,
        color: AppColors.textTertiary,
        size: size,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.startsWith('file://') ||
        trimmed.startsWith('/') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed)) {
      final path = trimmed.startsWith('file://')
          ? Uri.parse(trimmed).toFilePath()
          : trimmed;
      return Image.file(
        File(path),
        key: ValueKey(path),
        cacheWidth: ArtworkMemory.coverWidth,
        fit: fit,
        errorBuilder: (_, _, _) => _empty(34),
      );
    }
    final cleanUrl = upgradeArtworkUrl(url);
    if (cleanUrl.isEmpty) return _empty(34);
    final colorService = ArtworkColorService.instance;
    final stableKey = ArtworkColorService.stableKey(cleanUrl);
    Widget placeholderBox() => ValueListenableBuilder<Color?>(
      valueListenable: colorService.listenableFor(stableKey),
      builder: (_, resolved, _) =>
          ColoredBox(color: resolved ?? ArtworkColorService.defaultPlaceholder),
    );
    return CachedNetworkImage(
      key: ValueKey(cleanUrl),
      imageUrl: cleanUrl,
      memCacheWidth: ArtworkMemory.coverWidth,
      fit: fit,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => placeholderBox(),
      imageBuilder: (_, imageProvider) {
        if (colorService.get(stableKey) == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            colorService.resolveFromCachedUrl(stableKey, cleanUrl);
          });
        }
        return Image(
          image: imageProvider,
          fit: fit,
          gaplessPlayback: false,
          filterQuality: FilterQuality.medium,
        );
      },
      errorWidget: (_, _, _) {
        if (cleanUrl.contains('maxresdefault.jpg')) {
          final sdUrl = cleanUrl.replaceAll(
            'maxresdefault.jpg',
            'sddefault.jpg',
          );
          return CachedNetworkImage(
            key: ValueKey(sdUrl),
            imageUrl: sdUrl,
            memCacheWidth: ArtworkMemory.coverWidth,
            fit: fit,
            fadeInDuration: Duration.zero,
            placeholder: (_, _) => Container(color: const Color(0xFF18181B)),
            errorWidget: (_, _, _) {
              final hqUrl = cleanUrl.replaceAll(
                'maxresdefault.jpg',
                'hqdefault.jpg',
              );
              return CachedNetworkImage(
                key: ValueKey(hqUrl),
                imageUrl: hqUrl,
                memCacheWidth: ArtworkMemory.coverWidth,
                fit: fit,
                fadeInDuration: Duration.zero,
                placeholder: (_, _) =>
                    Container(color: const Color(0xFF18181B)),
                errorWidget: (_, _, _) => _empty(30),
              );
            },
          );
        }
        return _empty(34);
      },
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Glass circle (like / more): same liquid glass as the dock           */
/* ------------------------------------------------------------------ */
class GlassCircle extends StatelessWidget {
  const GlassCircle({
    super.key,
    required this.child,
    this.onTap,
    this.size = 36,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap ?? () {},
      child: AppleGlass(
        borderRadius: BorderRadius.circular(size / 2),
        blur: 4,
        saturation: 1.5,
        shadow: false,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: child),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Plate button (shuffle / repeat / tools)                             */
/* ------------------------------------------------------------------ */
class PlateButton extends StatelessWidget {
  const PlateButton({
    super.key,
    required this.child,
    this.onTap,
    this.active = false,
    this.size = 42,
    this.referenceStyle = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool active;
  final double size;
  final bool referenceStyle;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active && !referenceStyle
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.transparent,
        ),
        child: TweenAnimationBuilder<Color?>(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          tween: ColorTween(
            end: active ? Colors.white : Colors.white.withValues(alpha: 0.62),
          ),
          builder: (_, color, ch) => IconTheme(
            data: IconThemeData(color: color),
            child: referenceStyle && active
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: IconTheme(
                        data: const IconThemeData(color: Color(0xFF303030)),
                        child: ch!,
                      ),
                    ),
                  )
                : ch!,
          ),
          child: child,
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Like button with star pop (consistent with Queue buttons)         */
/* ------------------------------------------------------------------ */
// The selected star is a cutout, so it inherits the live artwork colour.
class _FavouriteDisc extends CustomPainter {
  _FavouriteDisc(
    this.mix,
    this.extent,
    this.pop,
  ) : super(repaint: pop);

  final double mix;
  final double extent;
  final Animation<double> pop;

  // Geometry reconstructed from the reference star.
  // Normalised against a 26 x 26 coordinate system.
  static final Path _star = Path()
    ..moveTo(13.0, 1.11)
    ..lineTo(16.00, 9.37)
    ..lineTo(24.64, 9.45)
    ..lineTo(17.81, 14.92)
    ..lineTo(20.17, 23.21)
    ..lineTo(13.00, 18.32)
    ..lineTo(5.83, 23.21)
    ..lineTo(8.19, 14.92)
    ..lineTo(1.36, 9.45)
    ..lineTo(10.00, 9.37)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final progress = mix.clamp(0.0, 1.0).toDouble();
    final bounce = pop.value.clamp(-.25, 1.0).toDouble();
    final starSize = extent *
        .88 *
        (1.0 + .065 * progress) *
        (1.0 + .18 * bounce);
    final scale = starSize / 26.0;

    final background = Paint()
      ..isAntiAlias = true
      ..color = Colors.white.withValues(
        alpha: .17 + .83 * progress,
      );

    // Fast path for the normal unselected state.
    if (progress == 0.0) {
      canvas.drawCircle(
        center,
        size.shortestSide / 2,
        background,
      );
    } else {
      // Preserve Zenify's existing selected-star cutout.
      final matrix = Matrix4.identity()
        ..translateByDouble(
          center.dx - starSize / 2,
          center.dy - starSize / 2,
          0.0,
          1.0,
        )
        ..scaleByDouble(scale, scale, 1.0, 1.0);

      final cutout = _star.transform(matrix.storage);

      final disc = Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Offset.zero & size)
        ..addPath(cutout, Offset.zero);

      canvas.drawPath(disc, background);
    }

    if (progress < 1.0) {
      canvas.save();
      canvas.translate(
        center.dx - starSize / 2,
        center.dy - starSize / 2,
      );
      canvas.scale(scale);

      final outline = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.70
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(
          alpha: .94 * (1.0 - progress),
        );

      canvas.drawPath(_star, outline);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FavouriteDisc old) {
    return old.mix != mix || old.extent != extent || old.pop != pop;
  }
}

class PopLikeButton extends StatefulWidget {
  const PopLikeButton({
    super.key,
    required this.liked,
    required this.onToggle,
    this.size = 36.0,
    this.hitSize,
    this.iconSize = 18,
  });
  final bool liked;
  final VoidCallback onToggle;
  final double size;
  final double? hitSize;
  final double iconSize;

  @override
  State<PopLikeButton> createState() => _PopLikeButtonState();
}

class _PopLikeButtonState extends State<PopLikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  @override
  void didUpdateWidget(covariant PopLikeButton old) {
    super.didUpdateWidget(old);
    if (widget.liked && !old.liked && !MediaQuery.disableAnimationsOf(context)) {
      // spring "pop": a strong kick (peak ≈ 0.75) that settles back with overshoot
      _c.value = 0;
      _c.animateWith(SpringSimulation(kPauseSpring, 0, 0, 40));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disc = TweenAnimationBuilder<double>(
      tween: Tween(end: widget.liked ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 190),
      curve: Curves.easeOut,
      builder: (_, mix, _) => CustomPaint(
        key: const ValueKey('player.favourite.disc'),
        size: Size.square(widget.size),
        painter: _FavouriteDisc(mix, widget.iconSize, _c),
      ),
    );
    final target = SizedBox(
      width: math.max(widget.size, widget.hitSize ?? widget.size),
      height: math.max(widget.size, widget.hitSize ?? widget.size),
      child: Center(child: disc),
    );
    return Semantics(
      button: true,
      label: widget.liked ? 'Remove from favourites' : 'Add to favourites',
      child: IconPressRipple(
        radius: 37,
        child: widget.hitSize != null
            ? PressableScale(scale: 0.90, onTap: widget.onToggle, child: target)
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.onToggle();
                },
                child: target,
              ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  More options (three-dot) button consistent with Queue buttons      */
/* ------------------------------------------------------------------ */
class PlayerMoreButton extends StatelessWidget {
  const PlayerMoreButton({
    super.key,
    this.onTap,
    this.onTapAt,
    this.size = 36.0,
    this.icon = CupertinoIcons.ellipsis_vertical,
    this.hitSize,
    this.iconSize = 18,
  }) : assert(onTap != null || onTapAt != null);

  final VoidCallback? onTap;
  final ValueChanged<Offset?>? onTapAt;
  final double size;
  final IconData icon;
  final double? hitSize;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    void open() {
      final box = context.findRenderObject();
      if (onTapAt case final callback?) {
        callback(
          box is RenderBox && box.hasSize
              ? box.localToGlobal(box.size.center(Offset.zero))
              : null,
        );
      } else {
        onTap?.call();
      }
    }

    final target = SizedBox(
      width: math.max(size, hitSize ?? size),
      height: math.max(size, hitSize ?? size),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.14),
          ),
          child: Center(
            child: icon == CupertinoIcons.ellipsis_vertical
                ? Column(
                    key: const ValueKey('player.more.dots'),
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: iconSize * .055),
                          child: Container(
                            width: iconSize * .21,
                            height: iconSize * .21,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  )
                : Icon(icon, size: iconSize, color: Colors.white),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: 'More options',
      child: IconPressRipple(
        radius: 37,
        child: hitSize != null
            ? PressableScale(scale: 0.90, onTap: open, child: target)
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  open();
                },
                child: target,
              ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Palette extraction (no extra package)                               */
/* ------------------------------------------------------------------ */
final Map<String, List<Color>> _paletteCache = {};

List<Color>? peekPalette(String url) {
  if (url.isEmpty) return null;
  return _paletteCache[url];
}

Color _vivid(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withSaturation((hsl.saturation * 1.35 + 0.08).clamp(0.0, 1.0).toDouble())
      .withLightness(hsl.lightness.clamp(0.26, 0.5).toDouble())
      .toColor();
}

/// Averages the four quadrants of a 32x32 downscale → 4 mesh colours.
Future<List<Color>?> extractPalette(String url) async {
  if (url.isEmpty) return null;
  final cached = _paletteCache[url];
  if (cached != null) return cached;
  try {
    final provider = ResizeImage(
      CachedNetworkImageProvider(url),
      width: 32,
      height: 32,
    );
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) completer.complete(info.image);
        stream.removeListener(listener);
      },
      onError: (Object e, StackTrace? s) {
        if (!completer.isCompleted) completer.completeError(e);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);

    final img = await completer.future.timeout(const Duration(seconds: 6));
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;

    final w = img.width, h = img.height;
    final sums = List.generate(4, (_) => <double>[0, 0, 0, 0]);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final q = (y < h / 2 ? 0 : 2) + (x < w / 2 ? 0 : 1);
        sums[q][0] += data.getUint8(i);
        sums[q][1] += data.getUint8(i + 1);
        sums[q][2] += data.getUint8(i + 2);
        sums[q][3] += 1;
      }
    }
    final colors = sums.map((s) {
      final n = math.max(1, s[3]);
      return _vivid(
        Color.fromARGB(
          255,
          (s[0] / n).round(),
          (s[1] / n).round(),
          (s[2] / n).round(),
        ),
      );
    }).toList();
    _paletteCache[url] = colors;
    final clean = upgradeArtworkUrl(url);
    if (clean.isNotEmpty && clean != url) {
      _paletteCache[clean] = colors;
    }
    return colors;
  } catch (_) {
    return null;
  }
}

/* ------------------------------------------------------------------ */
/*  Ambient fluid mesh background                                       */
/* ------------------------------------------------------------------ */
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({
    super.key,
    required this.colors,
    required this.animate,
  });
  final List<Color> colors;
  final bool animate;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 36),
  );
  late final AnimationController _blend = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );
  late List<Color> _from = widget.colors;
  late List<Color> _to = widget.colors;
  bool _appActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.animate) _drift.repeat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appActive == active) return;
    _appActive = active;
    if (active && widget.animate) {
      if (!_drift.isAnimating) _drift.repeat();
    } else {
      if (_drift.isAnimating) _drift.stop();
    }
  }

  List<Color> _current() {
    final t = Curves.easeInOut.transform(_blend.value);
    return List.generate(4, (i) => Color.lerp(_from[i], _to[i], t)!);
  }

  @override
  void didUpdateWidget(covariant AmbientBackground old) {
    super.didUpdateWidget(old);
    if (widget.colors != old.colors) {
      _from = _current();
      _to = widget.colors;
      _blend.forward(from: 0);
    }
    if (_appActive && widget.animate && !_drift.isAnimating) _drift.repeat();
    if ((!_appActive || !widget.animate) && _drift.isAnimating) _drift.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _drift.dispose();
    _blend.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _MeshPainter(this, Listenable.merge([_drift, _blend])),
        size: Size.infinite,
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.s, Listenable repaint) : super(repaint: repaint);
  final _AmbientBackgroundState s;

  static const _bases = [
    Offset(0.2, 0.18),
    Offset(0.85, 0.3),
    Offset(0.2, 0.75),
    Offset(0.8, 0.88),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF121214),
    );
    final colors = s._current();
    final p = s._drift.value * 2 * math.pi;
    final maxSide = math.max(size.width, size.height);

    for (var i = 0; i < 4; i++) {
      final a = p + i * math.pi / 2;
      final base = _bases[i];
      final center = Offset(
        size.width * (base.dx + 0.12 * math.sin(a + i)),
        size.height * (base.dy + 0.1 * math.cos(a * 1.3 - i)),
      );
      final r = maxSide * 0.75;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          r,
          [colors[i].withValues(alpha: 0.85), colors[i].withValues(alpha: 0.0)],
          const [0.0, 1.0],
        );
      canvas.drawRect(Offset.zero & size, paint);
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.45),
          Offset(0, size.height),
          [Colors.transparent, Colors.black.withValues(alpha: 0.35)],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _MeshPainter old) => true;
}

/* ------------------------------------------------------------------ */
/*  Marquee: one seamless right→left loop, repeated every [interval]    */
/* ------------------------------------------------------------------ */
/// Text that fits stays still. Text that overflows waits [interval], then
/// scrolls right→left ONCE around a full loop: it leaves on the left while a
/// copy of itself enters from the right, finishing exactly where it began.
/// It never scrolls back. Then it rests for [interval] and repeats.
class MarqueeScroll extends StatefulWidget {
  const MarqueeScroll({
    super.key,
    required this.child,
    this.resetKey,
    this.animate = true,
    this.interval = const Duration(seconds: 7),
    this.firstDelay = const Duration(milliseconds: 2500),
    this.speed = 42, // px / second
    this.gap = 48, // space between the end of the text and its repeat
  });
  final Widget child;
  final Object? resetKey; // change → restart from the beginning
  final bool animate;
  final Duration interval;
  final Duration firstDelay;
  final double speed;
  final double gap;

  @override
  State<MarqueeScroll> createState() => _MarqueeScrollState();
}

class _MarqueeScrollState extends State<MarqueeScroll> {
  final ScrollController _ctrl = ScrollController();
  final GlobalKey _childKey = GlobalKey();
  int _run = 0;
  bool _loop = false; // second copy is mounted only while looping
  bool _overflow = false;

  bool _alive(int id) => mounted && id == _run && widget.animate;

  @override
  void initState() {
    super.initState();
    if (widget.animate) _start();
  }

  @override
  void didUpdateWidget(covariant MarqueeScroll old) {
    super.didUpdateWidget(old);
    if (old.resetKey != widget.resetKey || old.animate != widget.animate) {
      _run++;
      _loop = false;
      if (_ctrl.hasClients) _ctrl.jumpTo(0);
      if (widget.animate) _start();
    }
  }

  @override
  void dispose() {
    _run++;
    _ctrl.dispose();
    super.dispose();
  }

  double? _contentWidth() {
    final ro = _childKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) return ro.size.width;
    return null;
  }

  void _measure() {
    if (!mounted || !_ctrl.hasClients) return;
    final w = _contentWidth();
    if (w == null) return;
    final over = w > _ctrl.position.viewportDimension + 1;
    if (over != _overflow) setState(() => _overflow = over);
  }

  Future<void> _start() async {
    final id = ++_run;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_alive(id)) _measure();
    });
    var wait = widget.firstDelay;
    while (_alive(id)) {
      await Future<void>.delayed(wait);
      wait = widget.interval;
      if (!_alive(id) || !_ctrl.hasClients) continue;
      _measure();
      final w = _contentWidth();
      if (!_overflow || w == null) continue; // fits on screen → stay still

      setState(() => _loop = true); // mount the second copy
      await WidgetsBinding.instance.endOfFrame;
      if (!_alive(id) || !_ctrl.hasClients) return;

      final dist =
          w + widget.gap; // after this, copy #2 sits exactly where #1 began
      await _ctrl.animateTo(
        dist,
        duration: Duration(milliseconds: (dist / widget.speed * 1000).round()),
        curve: Curves.linear,
      );
      if (!_alive(id)) return;
      if (_ctrl.hasClients) _ctrl.jumpTo(0); // identical picture → invisible
      setState(() => _loop = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final left = _ctrl.hasClients
            ? _ctrl.offset.clamp(0.0, 14.0).toDouble()
            : 0.0;
        final right = _overflow ? 16.0 : 0.0;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) {
            final w = r.width <= 0 ? 1.0 : r.width;
            return LinearGradient(
              colors: const [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [
                0.0,
                (left / w).clamp(0.0, 0.5).toDouble(),
                (1 - right / w).clamp(0.5, 1.0).toDouble(),
                1.0,
              ],
            ).createShader(r);
          },
          child: SingleChildScrollView(
            controller: _ctrl,
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeyedSubtree(key: _childKey, child: widget.child),
                if (_loop) ...[SizedBox(width: widget.gap), widget.child],
              ],
            ),
          ),
        );
      },
    );
  }
}

/* ---------------- spring bottom sheet (Studio FX etc.) ---------------- */
Future<T?> showSpringSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return DockVisibility.runModal(
    () => Navigator.of(context, rootNavigator: true).push<T>(
      _SpringSheetRoute<T>(
        builder: builder,
        barrierDismissible: barrierDismissible,
      ),
    ),
  );
}

class _SpringSheetRoute<T> extends PopupRoute<T> {
  _SpringSheetRoute({required this.builder, this.barrierDismissible = true});
  final WidgetBuilder builder;

  @override
  final bool barrierDismissible;
  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.45);
  @override
  String? get barrierLabel => 'Dismiss';
  @override
  Duration get transitionDuration => const Duration(milliseconds: 620);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 340);

  static const _in = SpringCurve(kSheetSpring, 0.62);

  @override
  Widget buildPage(BuildContext c, Animation<double> a, Animation<double> s) =>
      builder(c);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, c) {
        final closing = animation.status == AnimationStatus.reverse;
        final v = closing
            ? Curves.easeOutCubic.transform(animation.value)
            : _in.transform(animation.value);
        return Align(
          alignment: Alignment.bottomCenter,
          child: FractionalTranslation(
            translation: Offset(0, (1 - v).clamp(0.0, 1.0)),
            child: Opacity(
              opacity: (animation.value * 2.5).clamp(0.0, 1.0),
              child: c,
            ),
          ),
        );
      },
    );
  }
}
