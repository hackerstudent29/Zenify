import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../design_system/apple/apple_kit.dart';
import '../../../design_system/apple/apple_tokens.dart';
import '../../../design_system/widgets/apple_glass.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_typography.dart';
import '../../../services/dock_visibility.dart';

/// Room-only presentation primitives. No per-button backdrop filters.
TextStyle roomText(double size, {Color color = AT.label, FontWeight weight = FontWeight.w500}) =>
    TextStyle(fontFamily: AppTypography.fontPro,
      fontFamilyFallback: const ['Tamil Sangam MN', ...AppTypography.fontFamilyFallback],
      color: color, fontSize: size, fontWeight: weight, letterSpacing: -.25);

Duration roomMotion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

class RoomRoundButton extends StatelessWidget {
  const RoomRoundButton({super.key, required this.icon, this.onTap, this.size = 38,
    this.iconSize = 19, this.color, this.filled = false, this.tooltip, this.hitSize});
  final IconData icon;
  final VoidCallback? onTap;
  final double size, iconSize;
  final double? hitSize;
  final Color? color;
  final bool filled;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final fg = filled
        ? (color ?? AppColors.accent)
        : (color ?? LiquidGlassController.instance.headerForeground);
    final button = Semantics(
      button: true,
      enabled: onTap != null,
      label: tooltip,
      child: SpringPressable(
        onTap: onTap,
        pressedScale: reduce ? 1 : .91,
        child: SizedBox.square(
          dimension: hitSize ?? size,
          child: Center(
            child: Opacity(
              opacity: onTap == null ? .4 : 1,
              child: SizedBox.square(
                dimension: size,
                child: AppleGlass(
                  borderRadius: BorderRadius.circular(size / 2),
                  shadow: false,
                  tint: filled ? (color ?? AppColors.accent).withValues(alpha: .22) : null,
                  child: Center(
                    child: Icon(icon, size: iconSize, color: fg),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Apple HIG capsule button: flat gray bezel, no border/edge line, accent text.
class RoomPillButton extends StatelessWidget {
  const RoomPillButton({super.key, required this.label, this.icon, this.onTap,
    this.style = PillStyle.filled, this.compact = false, this.expand = false,
    this.loading = false, this.color});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final PillStyle style;
  final bool compact, expand, loading;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.accent;
    final fg = switch (style) {
      PillStyle.filled || PillStyle.tinted => accent,
      PillStyle.glass => Colors.white,
      PillStyle.plain => AT.label2,
      PillStyle.destructive => AT.red,
    };
    final bg = switch (style) {
      PillStyle.plain => Colors.transparent,
      PillStyle.filled ||
      PillStyle.tinted ||
      PillStyle.glass ||
      PillStyle.destructive => const Color(0xFF2C2C2E),
    };
    final h = compact ? 36.0 : 44.0;
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading) ...[
            CupertinoActivityIndicator(
              radius: compact ? 7 : 8.5,
              color: fg,
            ),
            const SizedBox(width: 7),
          ] else if (icon != null) ...[
            Icon(icon, size: compact ? 15 : 17, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: roomText(
                compact ? 14 : 16,
                color: fg,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      enabled: onTap != null && !loading,
      label: label,
      child: Opacity(
        opacity: onTap == null && !loading ? .4 : 1,
        child: SpringPressable(
          onTap: loading ? null : onTap,
          pressedScale: MediaQuery.disableAnimationsOf(context) ? 1 : .95,
          child: Container(
            height: h,
            width: expand ? double.infinity : null,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: bg,
              shape: const StadiumBorder(),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

abstract final class RoomSheet {
  static Future<T?> show<T>(BuildContext context, {
    required Widget Function(BuildContext, ScrollController) builder,
    double initial = .62, double max = .94,
  }) {
    HapticFeedback.selectionClick();
    final reduced = MediaQuery.disableAnimationsOf(context);
    return DockVisibility.runModal(() => showModalBottomSheet<T>(
      context: context, useRootNavigator: true, isScrollControlled: true,
      backgroundColor: Colors.transparent, barrierColor: Colors.black54, useSafeArea: false,
      sheetAnimationStyle: AnimationStyle(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 360),
        reverseDuration: reduced ? Duration.zero : const Duration(milliseconds: 250),
      ),
      builder: (ctx) => AnimatedPadding(
        duration: roomMotion(ctx, 220), curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          top: MediaQuery.paddingOf(ctx).top + 8),
        child: DraggableScrollableSheet(
          initialChildSize: initial, minChildSize: 0, maxChildSize: max,
          snap: true, snapSizes: initial < max ? [initial] : null, expand: false,
          builder: (c, scroll) => AppleBlur(
            sigma: 24, tint: const Color(0xED1C1C21),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: Column(children: [
              const SizedBox(height: 8),
              Container(width: 34, height: 4, decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3), color: AT.label3)),
              Expanded(child: builder(c, scroll)),
            ]),
          ),
        ),
      ),
    ));
  }
}

class RoomSheetHeader extends StatelessWidget {
  const RoomSheetHeader({super.key, required this.title, this.subtitle,
    this.leading, this.trailing, this.onClose});
  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      if (leading != null) ...[leading!, const SizedBox(width: 10)],
      Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        RoomMarquee(title, style: roomText(20, weight: FontWeight.w700)),
        if (subtitle != null && subtitle!.isNotEmpty)
          Text(subtitle!, style: roomText(12, color: AT.label2), maxLines: 1, overflow: TextOverflow.ellipsis),
      ])),
      if (trailing != null) ...[const SizedBox(width: 6), trailing!],
      if (onClose != null) RoomRoundButton(icon: CupertinoIcons.xmark, tooltip: 'Close',
        iconSize: 15, size: 34, hitSize: 44, onTap: onClose),
    ]),
  );
}

class RoomProfile extends StatelessWidget {
  const RoomProfile({super.key, required this.name, this.url, this.size = 44,
    this.speaking = false, this.micOff = false});
  final String name;
  final String? url;
  final double size;
  final bool speaking, micOff;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url ?? '');
    final hasAvatar = uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty;
    final inner = size - 6;
    final fallback = Avatar(name: name, size: inner);
    return Stack(clipBehavior: Clip.none, children: [
      AnimatedContainer(
        duration: roomMotion(context, 220), curve: Curves.easeOutCubic,
        width: size, height: size, padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(
          color: speaking ? AT.green : Colors.white.withValues(alpha: .12), width: 1.5)),
        child: ClipOval(child: hasAvatar
          ? Image.network(url!, width: inner, height: inner, fit: BoxFit.cover,
              cacheWidth: (inner * MediaQuery.devicePixelRatioOf(context)).round(),
              gaplessPlayback: true, errorBuilder: (_, _, _) => fallback)
          : fallback),
      ),
      if (speaking || micOff) Positioned(bottom: -1, right: -2,
        child: Container(width: 17, height: 17, decoration: BoxDecoration(
          color: speaking ? AT.green : AT.surfaceHi, shape: BoxShape.circle,
          border: Border.all(color: AT.bg, width: 1.5)),
          child: Icon(speaking ? CupertinoIcons.waveform : CupertinoIcons.mic_slash,
            color: speaking ? Colors.black : AT.label2, size: 10))),
    ]);
  }
}

/// Measures the actual SF/Tamil text; no ticker at all when it fits.
/// Stable controller even when the room changes title or the keyboard opens.
class RoomMarquee extends StatelessWidget {
  const RoomMarquee(this.text, {super.key, this.style, this.velocity = 30,
    this.gap = 32, this.fadeEdge = 9});
  final String text;
  final TextStyle? style;
  final double velocity, gap, fadeEdge;

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    final direction = Directionality.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final staticText = Text(text, style: resolved, overflow: TextOverflow.ellipsis, maxLines: 1, softWrap: false);
    return LayoutBuilder(builder: (ctx, c) {
      if (!c.maxWidth.isFinite || c.maxWidth <= 0 || MediaQuery.disableAnimationsOf(ctx) || !TickerMode.valuesOf(ctx).enabled) {
        return staticText;
      }
      final painter = TextPainter(text: TextSpan(text: text, style: resolved),
        textDirection: direction, textScaler: scale, maxLines: 1)..layout();
      final width = painter.width;
      final height = painter.height;
      painter.dispose();
      if (width <= c.maxWidth) return staticText;
      return Semantics(label: text, excludeSemantics: true,
        child: _RoomMarqueeLoop(key: ValueKey((text, width, c.maxWidth)), text: text,
          style: resolved, width: width, height: height, gap: gap,
          velocity: velocity, fadeEdge: fadeEdge, direction: direction));
    });
  }
}

class _RoomMarqueeLoop extends StatefulWidget {
  const _RoomMarqueeLoop({super.key, required this.text, required this.style,
    required this.width, required this.height, required this.gap,
    required this.velocity, required this.fadeEdge, required this.direction});
  final String text;
  final TextStyle style;
  final double width, height, gap, velocity, fadeEdge;
  final TextDirection direction;
  @override
  State<_RoomMarqueeLoop> createState() => _RoomMarqueeLoopState();
}

class _RoomMarqueeLoopState extends State<_RoomMarqueeLoop> with SingleTickerProviderStateMixin {
  late final double _travel = widget.width + widget.gap;
  late final double _scrollMs = 1000 * _travel / widget.velocity;
  late final AnimationController _c = AnimationController(vsync: this,
    duration: Duration(milliseconds: (1200 + _scrollMs).round()))..repeat();
  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(height: widget.height, child: ClipRect(
      child: ShaderMask(blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          final f = (widget.fadeEdge / rect.width).clamp(.01, .2);
          return LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: const [Colors.white, Colors.white, Colors.transparent],
            stops: [0, 1 - f, 1]).createShader(rect);
        },
        child: AnimatedBuilder(animation: _c,
          child: Row(mainAxisSize: MainAxisSize.min, textDirection: widget.direction, children: [
            Text(widget.text, style: widget.style, maxLines: 1, softWrap: false),
            SizedBox(width: widget.gap),
            Text(widget.text, style: widget.style, maxLines: 1, softWrap: false),
          ]),
          builder: (_, child) {
            final progress = ((_c.value * (1200 + _scrollMs) - 1200) / _scrollMs).clamp(0.0, 1.0);
            final rtl = widget.direction == TextDirection.rtl;
            return OverflowBox(
              alignment: rtl ? Alignment.centerRight : Alignment.centerLeft,
              maxWidth: double.infinity,
              child: Transform.translate(offset: Offset((rtl ? 1 : -1) * _travel * progress, 0), child: child),
            );
          },
        ),
      ),
    )),
  );
}

/// All tabs share a single animated selection pill; no page-sized opacity layers.
class RoomTabs extends StatelessWidget {
  const RoomTabs({super.key, required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    height: 38, padding: const EdgeInsets.all(3),
    decoration: const ShapeDecoration(color: AT.fill, shape: StadiumBorder()),
    child: LayoutBuilder(builder: (ctx, c) {
      final w = c.maxWidth / labels.length;
      return Stack(children: [
        AnimatedPositioned(
          duration: roomMotion(context, 390),
          curve: MediaQuery.disableAnimationsOf(context) ? Curves.linear : SpringCurve(),
          left: index * w, width: w, top: 0, bottom: 0,
          child: const DecoratedBox(decoration: ShapeDecoration(
            color: Color(0x33FFFFFF), shape: StadiumBorder())),
        ),
        Row(children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(child: Semantics(button: true, selected: i == index,
              child: GestureDetector(behavior: HitTestBehavior.opaque,
                onTap: () { if (i != index) { HapticFeedback.selectionClick(); onChanged(i); } },
                child: Center(child: AnimatedDefaultTextStyle(
                  duration: roomMotion(context, 180),
                  style: roomText(13, weight: FontWeight.w600, color: i == index ? AT.label : AT.label2),
                  child: Text(labels[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                )),
              ),
            )),
        ]),
      ]);
    }),
  );
}
