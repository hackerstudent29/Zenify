import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'apple_glass.dart';
import 'adaptive_menu_backdrop.dart';

/// The same glass configuration as header buttons, with no private tint.
class MediaActionSurface extends StatefulWidget {
  const MediaActionSurface({super.key, required this.child,
    this.maxHeight, this.floating = false, this.allowAdaptive = true, this.radius = const BorderRadius.vertical(top: Radius.circular(20))});
  final Widget child;
  final double? maxHeight;
  final bool floating;
  final bool allowAdaptive;
  final BorderRadius radius;

  static Color foregroundOf(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  @override
  State<MediaActionSurface> createState() => _MediaActionSurfaceState();
}

class _MediaActionSurfaceState extends State<MediaActionSurface> {
  MenuBackdropSample? _sample;
  double? _luminance;
  bool _scheduled = false;

  @override
  Widget build(BuildContext context) {
    final scope = AdaptiveMenuBackdrop.maybeOf(context);
    final sample = scope?.sample;
    if (!identical(_sample, sample)) {
      _sample = sample;
      _luminance = null;
    }
    final fallback = Theme.of(context).scaffoldBackgroundColor.computeLuminance();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    Rect region(Size size) {
      if (scope?.regionForSize != null) return scope!.regionForSize!(size);
      final bounds = sample!.bounds;
      return Rect.fromLTWH(bounds.center.dx - size.width / 2,
        bounds.bottom - keyboard - size.height, size.width, size.height);
    }
    return ListenableBuilder(
      listenable: LiquidGlassController.instance,
      child: widget.child,
      builder: (context, content) {
        final glass = LiquidGlassController.instance;
        final adaptive = glass.adaptiveDropdown && widget.allowAdaptive;
        final fixedPanel = glass.adaptiveDropdown && !widget.allowAdaptive;
        // Measure the final menu rectangle, independent of its entry animation.
        // Recompute once if the keyboard or menu dimensions change.
        if (adaptive && sample != null && !_scheduled) {
          _scheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scheduled = false;
            if (!mounted || !identical(_sample, sample)) return;
            final box = this.context.findRenderObject();
            if (box is! RenderBox || !box.hasSize) return;
            final value = sample.luminance(region(box.size), fallback);
            if (_luminance != value) setState(() => _luminance = value);
          });
        }
        final initial = !adaptive || sample == null || _luminance != null ? fallback : sample.luminance(
          region(Size(widget.floating ? 250 : sample.bounds.width, 200)), fallback);
        final cfg = adaptive
            ? glass.adaptiveDropdownConfig(_luminance ?? initial)
            : fixedPanel
                ? glass.adaptiveDropdownConfig(1.0)
                : glass.dropdownConfig;
        final fg = adaptive || fixedPanel ? cfg.foreground : glass.dropdownForeground;
        // Adaptive uses neutral glass, not a forced tint which could erase contrast.
        final tint = adaptive || fixedPanel ? null : glass.dropdownTint;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme.copyWith(onSurface: fg,
          onSurfaceVariant: fg.withValues(alpha: .65));
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight ?? MediaQuery.sizeOf(context).height * .85),
          child: AppleGlass(borderRadius: widget.radius, tint: tint,
            overrideConfig: cfg, shadow: widget.floating,
            child: Theme(
              data: theme.copyWith(colorScheme: scheme,
                iconTheme: IconThemeData(color: fg),
                dividerColor: fg.withValues(alpha: .15),
                textTheme: theme.textTheme.apply(fontFamily: 'SF Pro', bodyColor: fg, displayColor: fg)),
              child: Material(type: MaterialType.transparency, child: content!),
            ),
          ),
        );
      },
    );
  }
}

/// Paired share and menu buttons keep their positions as the island expands.
class MediaHeaderActions extends StatelessWidget {
  const MediaHeaderActions({super.key, this.onShare, this.onMore, this.onMoreAt,
    required this.scroll, required this.revealOffset, this.diameter = 36,
    this.gap = 7, this.glyphSize = 17, this.verticalMenu = false,
    this.showShare = false}) : assert(onMore != null || onMoreAt != null);
  final VoidCallback? onShare;
  final VoidCallback? onMore;
  final ValueChanged<Offset?>? onMoreAt;
  final ScrollController scroll;
  final double revealOffset;
  final double diameter, gap, glyphSize;
  final bool verticalMenu;
  final bool showShare;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LiquidGlassController.instance,
    builder: (context, _) {
      Widget button(IconData icon, String label, VoidCallback tap) {
        final fg = LiquidGlassController.instance.headerForeground;
        final body = SizedBox(width: diameter, height: diameter,
          child: Center(child: Icon(icon, size: glyphSize, color: fg)));
        return Semantics(button: true, label: label,
          child: IconPressRipple(
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap,
              child: AppleGlass(
                borderRadius: BorderRadius.circular(diameter / 2),
                shadow: false,
                child: body,
              )),
          ));
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Builder(builder: (anchorContext) => button(
          verticalMenu ? CupertinoIcons.ellipsis_vertical : CupertinoIcons.ellipsis,
          'More',
          () {
            final box = anchorContext.findRenderObject();
            if (onMoreAt case final callback?) {
              callback(box is RenderBox && box.hasSize
                  ? box.localToGlobal(box.size.center(Offset.zero))
                  : null);
            } else {
              onMore?.call();
            }
          },
        )),
      ]);
    },
  );
}
