// replay_apple_kit.dart
// Apple Music / iOS design kit for Replay. Drop this next to replay_widgets.dart.
// Same constructor APIs as the Zen widgets it replaces, so call sites only rename.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../../design/zen/zen_artwork.dart';
import '../../../../design/zen/zen_components.dart' show ZenButtonPhase;
import '../../../../design/zen/zen_icons.dart';
import '../../../../design/zen/zen_motion.dart' show ZenMotion;

// ───────────────────────────── Tokens ─────────────────────────────

abstract final class AM {
  // Rose (Apple Music red)
  static const rose = Color(0xFFFA243C);
  static const roseHi = Color(0xFFFA586A);
  static const roseLo = Color(0xFFD40F28);
  static const roseGradient = LinearGradient(colors: [rose, rose]);

  // iOS dark system backgrounds (true black base, grouped elevation)
  static const ink = Color(0xFF000000);
  static const base = Color(0xFF000000);
  static const surface = Color(0x1FFFFFFF);
  static const surfaceHi = Color(0xFF2C2C2E);
  static const surfaceTop = Color(0xFF3A3A3C);

  // Grey button fill (iOS tertiary/gray5)
  static const gray = Color(0xFF2C2C2E);
  static const grayPressed = Color(0xFF3A3A3C);

  // Separators / strokes
  static const stroke = Color(0xFF38383A);
  static const strokeStrong = Color(0xFF48484A);
  static const hairline = Color(0x1FFFFFFF);

  // Labels
  static const text = Color(0xFFFFFFFF);
  static const textDim = Color(0x99EBEBF5); // secondaryLabel
  static const textFaint = Color(0x4DEBEBF5); // tertiaryLabel

  // Aliases so old accent/gold call sites keep working
  static const accent = rose;
  static const accentSoft = roseHi;
  static const accentGradient = roseGradient;
  static const success = Color(0xFF30D158);
  static const warning = Color(0xFFFF9F0A);

  /// Deep, saturated, Apple-Music-style backdrop colours from any seed.
  static List<Color> palette(String seed) {
    final h = (seed.hashCode.abs() % 360).toDouble();
    return [
      HSLColor.fromAHSL(1, h, 0.62, 0.36).toColor(),
      HSLColor.fromAHSL(1, (h + 32) % 360, 0.55, 0.20).toColor(),
    ];
  }
}

abstract final class AMRadius {
  static const double s = 8; // artwork
  static const double m = 18; // grouped lists
  static const double l = 24; // cards
  static const double xl = 36; // hero poster
}

/// iOS continuous-corner ("squircle") shape.
ShapeBorder amShape(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r * 2.0),
      side: side,
    );

const _sf = '.SF Pro Text';
const _sfDisplay = '.SF Pro Display';
const _sfRounded = '.SF Pro Rounded';
const _fallback = ['SF Pro Text', 'Inter', 'Roboto'];

abstract final class AMType {
  static const display = TextStyle(
    fontFamily: _sfDisplay,
    fontFamilyFallback: _fallback,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.37,
    height: 1.12,
    color: AM.text,
    decoration: TextDecoration.none,
  );
  static const title = TextStyle(
    fontFamily: _sfDisplay,
    fontFamilyFallback: _fallback,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.18,
    color: AM.text,
    decoration: TextDecoration.none,
  );
  static const headline = TextStyle(
    fontFamily: _sf,
    fontFamilyFallback: _fallback,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.41,
    height: 1.25,
    color: AM.text,
    decoration: TextDecoration.none,
  );
  static const body = TextStyle(
    fontFamily: _sf,
    fontFamilyFallback: _fallback,
    fontSize: 17,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.41,
    height: 1.3,
    color: AM.text,
    decoration: TextDecoration.none,
  );
  static const caption = TextStyle(
    fontFamily: _sf,
    fontFamilyFallback: _fallback,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.08,
    height: 1.25,
    color: AM.textDim,
    decoration: TextDecoration.none,
  );
  static const eyebrow = TextStyle(
    fontFamily: _sf,
    fontFamilyFallback: _fallback,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    height: 1.2,
    color: AM.textDim,
    decoration: TextDecoration.none,
  );
  // Numbers use SF Rounded + tabular figures, like Apple Music Replay.
  static const number = TextStyle(
    fontFamily: _sfRounded,
    fontFamilyFallback: _fallback,
    fontSize: 56,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.0,
    color: AM.text,
    decoration: TextDecoration.none,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const numberSmall = TextStyle(
    fontFamily: _sfRounded,
    fontFamilyFallback: _fallback,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    height: 1.1,
    color: AM.text,
    decoration: TextDecoration.none,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

// ───────────────────────────── Physics ─────────────────────────────

/// iOS spring presets (response/dampingFraction style).
abstract final class AMSprings {
  /// Default iOS interactive spring (~0.5s, no overshoot).
  static final smooth = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 500),
    bounce: 0.0,
  );

  /// Snappy (~0.35s, slight overshoot) for toggles and presses.
  static final snappy = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 350),
    bounce: 0.15,
  );

  /// Bouncy (~0.55s) for celebratory pops.
  static final bouncy = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 550),
    bounce: 0.35,
  );

  /// Press feedback: very quick, critically damped.
  static final press = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 260),
    bounce: 0.0,
  );
}

abstract final class AMDurations {
  static const fast = Duration(milliseconds: 220);
  static const base = Duration(milliseconds: 350);
}

/// Drop-in for ZenSpring: value / animation / animateTo / dispose.
class AMSpring {
  AMSpring({
    required TickerProvider vsync,
    double initial = 0,
    SpringDescription? spring,
  }) : _spring = spring ?? AMSprings.smooth,
       _c = AnimationController.unbounded(vsync: vsync, value: initial);

  final AnimationController _c;
  final SpringDescription _spring;

  Animation<double> get animation => _c;
  double get value => _c.value;
  set value(double v) {
    _c.stop();
    _c.value = v;
  }

  TickerFuture animateTo(double target) =>
      _c.animateWith(SpringSimulation(_spring, _c.value, target, _c.velocity));

  void dispose() => _c.dispose();
}

// ───────────────────────────── Pressable ─────────────────────────────

class AMPressable extends StatefulWidget {
  const AMPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.pressedScale = 0.97,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final double pressedScale;

  @override
  State<AMPressable> createState() => _AMPressableState();
}

class _AMPressableState extends State<AMPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  void _to(double t) {
    if (ZenMotion.reduce(context)) {
      _c.value = t;
      return;
    }
    _c.animateWith(SpringSimulation(AMSprings.press, _c.value, t, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _to(1) : null,
        onTapUp: enabled
            ? (_) => Future<void>.delayed(
                const Duration(milliseconds: 60),
                () => mounted ? _to(0) : null,
              )
            : null,
        onTapCancel: enabled ? () => _to(0) : null,
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                widget.onLongPress!();
              },
        child: AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, ch) {
            final v = _c.value;
            return Opacity(
              opacity: (1 - 0.16 * v).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 1 - (1 - widget.pressedScale) * v,
                child: ch,
              ),
            );
          },
        ),
      ),
    );
  }
}

// ───────────────────────────── Entrance ─────────────────────────────

/// Staggered fade + rise on a spring (iOS list/cell reveal).
class AMEntrance extends StatefulWidget {
  const AMEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.dy = 22,
  });
  final Widget child;
  final int index;
  final double dy;

  @override
  State<AMEntrance> createState() => _AMEntranceState();
}

class _AMEntranceState extends State<AMEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ZenMotion.reduce(context)) {
      _c.value = 1;
      return;
    }
    final delay = Duration(milliseconds: 40 * math.min(widget.index, 10));
    Future<void>.delayed(delay, () {
      if (!mounted) return;
      _c.animateWith(SpringSimulation(AMSprings.smooth, 0, 1, 0));
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (_, ch) {
      final v = _c.value;
      return Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, widget.dy * (1 - v)),
          child: ch,
        ),
      );
    },
  );
}

// ───────────────────────────── Material (blur) ─────────────────────────────

/// iOS "thin material": blur + saturation boost + tint + hairline.
class AMBlur extends StatelessWidget {
  const AMBlur({
    super.key,
    required this.child,
    this.radius = 0,
    this.tint = const Color(0xB31C1C1E),
    this.sigma = 28,
    this.hairlineBottom = false,
    this.padding,
  });
  final Widget child;
  final double radius;
  final Color tint;
  final double sigma;
  final bool hairlineBottom;
  final EdgeInsetsGeometry? padding;

  static const _saturate = ColorFilter.matrix(<double>[
    1.8,
    -0.4,
    -0.4,
    0,
    0,
    -0.4,
    1.8,
    -0.4,
    0,
    0,
    -0.4,
    -0.4,
    1.8,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  Widget build(BuildContext context) {
    final shape = amShape(radius);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: BackdropFilter(
        filter: ui.ImageFilter.compose(
          outer: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          inner: _saturate,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint,
            border: hairlineBottom
                ? const Border(
                    bottom: BorderSide(color: AM.hairline, width: 0.5),
                  )
                : null,
          ),
          child: padding == null
              ? child
              : Padding(padding: padding!, child: child),
        ),
      ),
    );
  }
}

// ───────────────────────────── Card / Pill / Chip ─────────────────────────────

class AMCard extends StatelessWidget {
  const AMCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.radius = AMRadius.l,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      clipBehavior: Clip.antiAlias,
      padding: padding,
      decoration: ShapeDecoration(color: AM.surface, shape: amShape(radius)),
      child: child,
    );
    return onTap == null
        ? box
        : AMPressable(onTap: onTap, pressedScale: 0.98, child: box);
  }
}

class AMPill extends StatelessWidget {
  const AMPill({
    super.key,
    required this.label,
    this.color = AM.rose,
    this.filled = false,
    this.icon,
  });
  final String label;
  final Color color;
  final bool filled;
  final ZenIcon? icon;

  @override
  Widget build(BuildContext context) {
    final onArtwork = color == AM.text; // chip floating on artwork
    final bg = onArtwork
        ? const Color(0x99000000)
        : filled
        ? color.withValues(alpha: 0.18)
        : AM.surfaceHi;
    final fg = onArtwork ? AM.text : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AMIcon(icon!, size: 12, color: fg, stroke: 2.2),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AMType.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AMChoiceChip extends StatelessWidget {
  const AMChoiceChip({
    super.key,
    required this.label,
    required this.onTap,
    required this.selected,
  });
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    child: AnimatedContainer(
      duration: AMDurations.fast,
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: ShapeDecoration(
        color: selected ? AM.rose : AM.surfaceHi,
        shape: const StadiumBorder(),
      ),
      child: Text(
        label,
        style: AMType.caption.copyWith(
          color: AM.text,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    ),
  );
}

// ───────────────────────────── Icons & Grouped UI ─────────────────────────────

class AMIcon extends StatelessWidget {
  const AMIcon(
    this.icon, {
    super.key,
    this.size = 17,
    this.color = AM.text,
    this.stroke,
  });
  final ZenIcon icon;
  final double size;
  final Color color;
  final double? stroke; // ignored, kept for call-site parity

  static final Map<ZenIcon, IconData> _m = {
    ZenIcon.play: CupertinoIcons.play_fill,
    ZenIcon.history: CupertinoIcons.clock,
    ZenIcon.clock: CupertinoIcons.clock,
    ZenIcon.calendar: CupertinoIcons.calendar,
    ZenIcon.lock: CupertinoIcons.lock_fill,
    ZenIcon.playlist: CupertinoIcons.music_note_list,
    ZenIcon.sparkle: CupertinoIcons.sparkles,
    ZenIcon.users: CupertinoIcons.person_2_fill,
    ZenIcon.gift: CupertinoIcons.gift_fill,
    ZenIcon.chevronLeft: CupertinoIcons.chevron_left,
    ZenIcon.chevronRight: CupertinoIcons.chevron_right,
    ZenIcon.close: CupertinoIcons.xmark,
    ZenIcon.info: CupertinoIcons.info_circle,
    ZenIcon.check: CupertinoIcons.checkmark,
    ZenIcon.trash: CupertinoIcons.trash,
    ZenIcon.repeat: CupertinoIcons.arrow_2_circlepath,
    ZenIcon.search: CupertinoIcons.search,
    ZenIcon.vinyl: CupertinoIcons.music_albums,
  };

  @override
  Widget build(BuildContext context) {
    final d = _m[icon];
    if (d == null)
      return ZenIconView(
        icon,
        size: size,
        color: color,
        stroke: stroke ?? 2.2,
      ); // fallback
    return Icon(d, size: size, color: color);
  }
}

/// iOS inset-grouped list card.
class AMGroup extends StatelessWidget {
  const AMGroup({super.key, required this.children, this.inset = 16});
  final List<Widget> children;
  final double inset; // separator left inset (16 plain, 76 with 48px artwork)
  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: ShapeDecoration(color: AM.surface, shape: amShape(AMRadius.m)),
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.only(left: inset),
              child: const SizedBox(
                height: 0.5,
                width: double.infinity,
                child: ColoredBox(color: AM.hairline),
              ),
            ),
          children[i],
        ],
      ],
    ),
  );
}

class AMRow extends StatelessWidget {
  const AMRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.value,
    this.rank,
    this.chevron = false,
    this.onTap,
    this.minHeight = 56,
    this.titleColor,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final String? value;
  final int? rank;
  final bool chevron;
  final VoidCallback? onTap;
  final double minHeight;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    pressedScale: 1,
    child: Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: const Color(0x00000000),
      child: Row(
        children: [
          if (rank != null)
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                style: AMType.numberSmall.copyWith(color: AM.textDim),
              ),
            ),
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleColor == null
                      ? AMType.body
                      : AMType.body.copyWith(color: titleColor),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AMType.caption.copyWith(fontSize: 15),
                  ),
              ],
            ),
          ),
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                value!,
                style: AMType.body.copyWith(color: AM.textDim),
              ),
            ),
          if (trailing != null)
            Padding(padding: const EdgeInsets.only(left: 8), child: trailing!),
          if (chevron)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: AMIcon(
                ZenIcon.chevronRight,
                size: 13,
                color: AM.textFaint,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Settings-style coloured icon tile (29x29, radius 7).
class AMIconSquare extends StatelessWidget {
  const AMIconSquare(this.icon, this.color, {super.key, this.size = 29});
  final ZenIcon icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: ShapeDecoration(color: color, shape: amShape(7)),
    child: Center(
      child: AMIcon(icon, size: size * 0.6, color: AM.text),
    ),
  );
}

class AMSearchField extends StatelessWidget {
  const AMSearchField({
    super.key,
    required this.controller,
    this.onChanged,
    this.placeholder = 'Search',
  });
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String placeholder;
  @override
  Widget build(BuildContext context) => CupertinoSearchTextField(
    controller: controller,
    onChanged: onChanged,
    placeholder: placeholder,
    style: AMType.body,
    placeholderStyle: AMType.body.copyWith(color: AM.textFaint),
    backgroundColor: const Color(0x3D767680),
    itemColor: AM.textDim,
    borderRadius: BorderRadius.circular(10),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
  );
}

/// Flat chart/stat container used by Time / Taste / Moments.
class AMChartCard extends StatelessWidget {
  const AMChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  @override
  Widget build(BuildContext context) => AMCard(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    radius: AMRadius.l,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: AMType.headline)),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 165),
                child: trailing!,
              ),
            ],
          ],
        ),
        if (subtitle != null) Text(subtitle!, style: AMType.caption),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

/// Label + trailing value + thin proportional bar (languages, genres, countries).
class AMBarRow extends StatelessWidget {
  const AMBarRow({
    super.key,
    required this.label,
    required this.value,
    required this.fraction,
  });
  final String label;
  final String value;
  final double fraction; // 0..1
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: AMType.body.copyWith(fontSize: 15)),
            ),
            Text(value, style: AMType.caption),
          ],
        ),
        const SizedBox(height: 6),
        Stack(
          children: [
            Container(
              height: 6,
              decoration: ShapeDecoration(
                color: AM.surfaceHi,
                shape: const StadiumBorder(),
              ),
            ),
            FractionallySizedBox(
              widthFactor: fraction.clamp(0.02, 1.0),
              child: Container(
                height: 6,
                decoration: ShapeDecoration(
                  color: AM.rose,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

// ───────────────────────────── Buttons ─────────────────────────────

/// rose = primary, white = inverse, gray = secondary, tinted = rose on rose-16%, plain = text only.
enum AMButtonStyle { rose, white, gray, tinted, plain }

class AMButton extends StatelessWidget {
  const AMButton({
    super.key,
    this.label,
    required this.onPressed,
    this.icon,
    this.style = AMButtonStyle.rose,
    this.expand = false,
    this.phase = ZenButtonPhase.idle,
  });
  final String? label;
  final VoidCallback? onPressed;
  final ZenIcon? icon;
  final AMButtonStyle style;
  final bool expand;
  final ZenButtonPhase phase;

  (Color bg, Color fg) get _colors => switch (style) {
    AMButtonStyle.rose => (AM.rose, AM.text),
    AMButtonStyle.white => (AM.text, AM.ink),
    AMButtonStyle.gray => (AM.gray, AM.rose),
    AMButtonStyle.tinted => (AM.rose.withValues(alpha: 0.16), AM.rose),
    AMButtonStyle.plain => (const Color(0x00000000), AM.rose),
  };

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _colors;
    final busy = phase == ZenButtonPhase.loading;
    final Widget content = switch (phase) {
      ZenButtonPhase.loading => CupertinoActivityIndicator(
        color: fg,
        radius: 10,
      ),
      ZenButtonPhase.done => AMIcon(
        ZenIcon.check,
        size: 20,
        color: fg,
        stroke: 2.6,
      ),
      _ => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AMIcon(icon!, size: 18, color: fg, stroke: 2.2),
            if (label != null) const SizedBox(width: 8),
          ],
          if (label != null)
            Text(
              label!,
              style: AMType.headline.copyWith(color: fg, fontSize: 17),
            ),
        ],
      ),
    };
    return Opacity(
      opacity: onPressed == null && !busy ? 0.4 : 1,
      child: AMPressable(
        onTap: busy ? null : onPressed,
        pressedScale: 0.97,
        child: AnimatedContainer(
          duration: AMDurations.fast,
          curve: Curves.easeOutCubic,
          height: style == AMButtonStyle.plain ? 36 : 50,
          width: expand ? double.infinity : null,
          padding: EdgeInsets.symmetric(
            horizontal: style == AMButtonStyle.plain ? 8 : 22,
          ),
          alignment: expand ? Alignment.center : null,
          decoration: ShapeDecoration(color: bg, shape: amShape(12)),
          child: Center(
            widthFactor: expand ? null : 1,
            child: AnimatedSwitcher(
              duration: AMDurations.fast,
              child: KeyedSubtree(key: ValueKey(phase), child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// 44pt-style round icon button (nav bar / sheet close). Rose-filled when [filled].
class AMCircleButton extends StatelessWidget {
  const AMCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 34,
    this.color = AM.text,
    this.semanticLabel,
    this.filled = false,
  });
  final ZenIcon icon;
  final VoidCallback? onTap;
  final double size;
  final Color color;
  final String? semanticLabel;
  final bool filled;

  @override
  Widget build(BuildContext context) => AMPressable(
    onTap: onTap,
    semanticLabel: semanticLabel,
    pressedScale: 0.92,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? AM.rose : const Color(0x3D767680),
      ),
      child: Center(
        child: AMIcon(
          icon,
          size: size * 0.46,
          color: filled ? AM.text : color,
          stroke: 2.3,
        ),
      ),
    ),
  );
}

// ───────────────────────────── Section header ─────────────────────────────

class AMSectionHeader extends StatelessWidget {
  const AMSectionHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.onSeeAll,
  });
  final String title;
  final String? eyebrow;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final t = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          child: Text(
            title,
            style: AMType.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (onSeeAll != null) ...[
          const SizedBox(width: 4),
          const Padding(
            padding: EdgeInsets.only(bottom: 3),
            child: AMIcon(
              ZenIcon.chevronRight,
              size: 14,
              color: AM.textFaint,
              stroke: 2.6,
            ),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        onSeeAll == null
            ? t
            : AMPressable(onTap: onSeeAll, pressedScale: 0.98, child: t),
        if (eyebrow != null) ...[
          const SizedBox(height: 2),
          Text(eyebrow!, style: AMType.caption),
        ],
      ],
    );
  }
}

// ───────────────────────────── Segmented control ─────────────────────────────

class AMSegmented extends StatelessWidget {
  const AMSegmented({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = labels.length;
      final w = box.maxWidth;
      final seg = (w - 4) / n;
      int at(double dx) => ((dx - 2) / seg).floor().clamp(0, n - 1);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _set(at(d.localPosition.dx)),
        onHorizontalDragUpdate: (d) => _set(at(d.localPosition.dx)),
        child: Container(
          height: 32,
          padding: const EdgeInsets.all(2),
          decoration: ShapeDecoration(
            color: const Color(0x3D767680),
            shape: amShape(9),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 380),
                curve: const Cubic(0.32, 0.94, 0.6, 1.0),
                left: seg * index,
                width: seg,
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: ShapeDecoration(
                    color: const Color(0xFF636366),
                    shape: amShape(7),
                    shadows: const [
                      BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < n; i++)
                    Expanded(
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: AMDurations.fast,
                          style: AMType.caption.copyWith(
                            fontSize: 13,
                            fontWeight: i == index
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: AM.text,
                          ),
                          child: Text(labels[i]),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  void _set(int i) {
    if (i == index) return;
    HapticFeedback.selectionClick();
    onChanged(i);
  }
}

// ───────────────────────────── Inputs ─────────────────────────────

class AMSwitch extends StatelessWidget {
  const AMSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => CupertinoSwitch(
    value: value,
    onChanged: (v) {
      HapticFeedback.selectionClick();
      onChanged(v);
    },
    activeTrackColor: AM.rose,
    inactiveTrackColor: const Color(0x52787880),
  );
}

class AMTextField extends StatelessWidget {
  const AMTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.error,
    this.maxLength,
    this.maxLines = 1,
    this.onChanged,
    this.prefix,
  });
  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? error;
  final int? maxLength;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final Widget? prefix;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (label != null) ...[
        Text(label!, style: AMType.caption),
        const SizedBox(height: 6),
      ],
      CupertinoTextField(
        controller: controller,
        placeholder: hint,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        onChanged: onChanged,
        cursorColor: AM.rose,
        style: AMType.body,
        placeholderStyle: AMType.body.copyWith(color: AM.textFaint),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        prefix: prefix == null
            ? null
            : Padding(padding: const EdgeInsets.only(left: 12), child: prefix),
        decoration: BoxDecoration(
          color: AM.surfaceHi,
          borderRadius: BorderRadius.circular(10),
          border: error == null ? null : Border.all(color: AM.rose, width: 1),
        ),
      ),
      if (error != null) ...[
        const SizedBox(height: 6),
        Text(error!, style: AMType.caption.copyWith(color: AM.rose)),
      ],
    ],
  );
}

// ───────────────────────────── Ring & skeleton ─────────────────────────────

class AMRing extends StatelessWidget {
  const AMRing({
    super.key,
    required this.progress,
    this.size = 64,
    this.stroke = 7,
    this.color = AM.rose,
    this.child,
  });
  final double progress;
  final double size;
  final double stroke;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
    duration: const Duration(milliseconds: 900),
    curve: const Cubic(0.2, 0.9, 0.2, 1.0),
    builder: (_, v, _) => SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AMRingPainter(v, stroke, color),
        child: Center(child: child),
      ),
    ),
  );
}

class _AMRingPainter extends CustomPainter {
  _AMRingPainter(this.p, this.stroke, this.color);
  final double p, stroke;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      s.width - stroke,
      s.height - stroke,
    );
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: 0.18);
    canvas.drawArc(r, 0, math.pi * 2, false, base);
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * p,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_AMRingPainter o) =>
      o.p != p || o.color != color || o.stroke != stroke;
}

class AMSkeleton extends StatefulWidget {
  const AMSkeleton({
    super.key,
    this.width,
    this.height,
    this.radius = AMRadius.m,
  });
  final double? width, height;
  final double radius;
  @override
  State<AMSkeleton> createState() => _AMSkeletonState();
}

class _AMSkeletonState extends State<AMSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Container(
      width: widget.width,
      height: widget.height,
      decoration: ShapeDecoration(
        shape: amShape(widget.radius),
        gradient: LinearGradient(
          begin: Alignment(-1.5 + 3 * _c.value, 0),
          end: Alignment(-0.5 + 3 * _c.value, 0),
          colors: const [AM.surface, AM.surfaceHi, AM.surface],
        ),
      ),
    ),
  );
}

// ───────────────────────────── Artwork ─────────────────────────────

/// Apple Music artwork: continuous corners, hairline, soft drop shadow, no coloured glow.
class AMArtwork extends StatelessWidget {
  const AMArtwork({
    super.key,
    required this.seed,
    this.url,
    this.shape = ArtworkShape.square,
    required this.width,
    this.glow = false,
  });
  final String seed;
  final String? url;
  final ArtworkShape shape;
  final double width;
  final bool glow; // kept for API parity; Apple uses a neutral shadow

  @override
  Widget build(BuildContext context) {
    final circle = shape == ArtworkShape.circle;
    final art = ZenArtwork(
      seed: seed,
      url: url,
      shape: shape,
      width: width,
      glow: false,
    );
    final deco = circle
        ? BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: glow
                ? const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ]
                : null,
          )
        : ShapeDecoration(
            shape: amShape(width * 0.055 + 3),
            shadows: glow
                ? const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ]
                : null,
          );
    return DecoratedBox(
      decoration: deco,
      position: DecorationPosition.background,
      child: Stack(
        children: [
          art,
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: circle
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AM.hairline, width: 0.5),
                      )
                    : ShapeDecoration(
                        shape: amShape(
                          width * 0.055 + 3,
                          side: const BorderSide(
                            color: AM.hairline,
                            width: 0.5,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Sheet ─────────────────────────────

abstract final class AMSheet {
  static void close(BuildContext c) => Navigator.of(c).maybePop();
}

/// iOS page-sheet: slides up on a spring, grabber, drag-to-dismiss with rubber band.
Future<T?> showAMSheet<T>(
  BuildContext context, {
  double heightFraction = 0.8,
  required WidgetBuilder builder,
}) => Navigator.of(
  context,
  rootNavigator: true,
).push<T>(_AMSheetRoute<T>(heightFraction: heightFraction, builder: builder));

class _AMSheetRoute<T> extends PopupRoute<T> {
  _AMSheetRoute({required this.heightFraction, required this.builder});

  final double heightFraction;
  final WidgetBuilder builder;

  @override
  Color? get barrierColor => const Color(0x66000000);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 460);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _AMSheetBody(heightFraction: heightFraction, builder: builder);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
      CurvedAnimation(
        parent: animation,
        curve: const Cubic(0.2, 0.9, 0.25, 1.0),
        reverseCurve: Curves.easeInCubic,
      ),
    ),
    child: child,
  );
}

class _AMSheetBody extends StatefulWidget {
  const _AMSheetBody({required this.heightFraction, required this.builder});
  final double heightFraction;
  final WidgetBuilder builder;
  @override
  State<_AMSheetBody> createState() => _AMSheetBodyState();
}

class _AMSheetBodyState extends State<_AMSheetBody> {
  double _drag = 0;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height * widget.heightFraction;
    return Align(
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onVerticalDragStart: (_) => setState(() => _dragging = true),
        onVerticalDragUpdate: (d) => setState(() {
          _drag = _drag + d.delta.dy;
          if (_drag < 0) _drag = _drag * 0.9; // rubber band upward
        }),
        onVerticalDragEnd: (d) {
          if (_drag > h * 0.25 ||
              d.primaryVelocity != null && d.primaryVelocity! > 900) {
            Navigator.of(context).maybePop();
          } else {
            setState(() {
              _drag = 0;
              _dragging = false;
            });
          }
        },
        child: AnimatedContainer(
          duration: _dragging && _drag != 0
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, math.max(_drag, -20), 0),
          height: h,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: const ShapeDecoration(
              color: Color(0xFF161618),
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(56),
                ),
              ),
            ),
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 36,
                  height: 5,
                  decoration: ShapeDecoration(
                    color: const Color(0x4DEBEBF5),
                    shape: const StadiumBorder(),
                  ),
                ),
                Expanded(child: widget.builder(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AMSheetHeader extends StatelessWidget {
  const AMSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showClose = true,
  });
  final String title;
  final String? subtitle;
  final bool showClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    child: SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: AMType.headline, textAlign: TextAlign.center),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: AMType.caption,
                  textAlign: TextAlign.center,
                ),
            ],
          ),
          if (showClose)
            Align(
              alignment: Alignment.centerRight,
              child: AMCircleButton(
                icon: ZenIcon.close,
                size: 30,
                semanticLabel: 'Close',
                onTap: () => AMSheet.close(context),
              ),
            ),
        ],
      ),
    ),
  );
}

// ───────────────────────────── Toast (HUD) ─────────────────────────────

abstract final class AMToast {
  static void show(
    BuildContext context,
    String message, {
    ZenIcon? icon,
    Color color = AM.text,
  }) {
    final overlay = Overlay.of(context, rootOverlay: true);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _AMToastView(
        message: message,
        icon: icon,
        color: color,
        onDone: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
    HapticFeedback.lightImpact();
  }
}

class _AMToastView extends StatefulWidget {
  const _AMToastView({
    required this.message,
    this.icon,
    required this.color,
    required this.onDone,
  });
  final String message;
  final ZenIcon? icon;
  final Color color;
  final VoidCallback onDone;
  @override
  State<_AMToastView> createState() => _AMToastViewState();
}

class _AMToastViewState extends State<_AMToastView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  @override
  void initState() {
    super.initState();
    _c.animateWith(SpringSimulation(AMSprings.bouncy, 0, 1, 0));
    Future<void>.delayed(const Duration(milliseconds: 2200), () async {
      if (!mounted) return;
      await _c.animateWith(SpringSimulation(AMSprings.smooth, _c.value, 0, 0));
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
    top: MediaQuery.paddingOf(context).top + 8,
    left: 0,
    right: 0,
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Opacity(
          opacity: _c.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, -28 * (1 - _c.value)),
            child: Transform.scale(
              scale: 0.9 + 0.1 * _c.value,
              child: Center(
                child: AMBlur(
                  radius: 22,
                  tint: const Color(0xCC2C2C2E),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        AMIcon(
                          widget.icon!,
                          size: 18,
                          color: widget.color,
                          stroke: 2.3,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Text(
                        widget.message,
                        style: AMType.headline.copyWith(fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
