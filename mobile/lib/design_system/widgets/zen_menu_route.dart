import 'dart:math' as math;
import 'dart:ui' as ui;
import 'light_glass_menu.dart';
import 'package:flutter/material.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';
import 'apple_glass.dart';
import 'adaptive_menu_backdrop.dart';
import 'media_action_surface.dart';

/// Common route for contextual menus. A presentation is independent of content.
class ZenMenuRoute {
  ZenMenuRoute._();

  static Offset? anchorOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final screen = MediaQuery.maybeSizeOf(context);
    if (screen != null &&
        box.size.width >= screen.width * 0.85 &&
        box.size.height >= screen.height * 0.85) {
      return null;
    }
    final point = box.localToGlobal(box.size.center(Offset.zero));
    return point.isFinite ? point : null;
  }

  static bool prefersFloating(bool autoFloating) =>
      switch (LiquidGlassController.instance.menuPresentation.value) {
        GlassMenuPresentation.floating => true,
        GlassMenuPresentation.normal => false,
        GlassMenuPresentation.auto => autoFloating,
      };

  static bool get lightDropdown =>
      LiquidGlassController.instance.dropdownMaterialId == 'light_menu' &&
      !LiquidGlassController.instance.adaptiveDropdown;

  // Captures the real pointer for callers with only a page-level context,
  // including long presses and actions opening another menu after pop().
  static final _clock = Stopwatch()..start();
  static Offset? _lastTap;
  static int _lastTime = -2000;
  static void _mark(PointerEvent e) {
    _lastTap = e.position;
    _lastTime = _clock.elapsedMilliseconds;
  }

  static Widget trackTaps(Widget child) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _mark,
    onPointerUp: _mark,
    onPointerCancel: (_) => _lastTap = null,
    child: child,
  );

  static Offset? _resolveAnchor(BuildContext context, Offset? supplied) {
    if (_clock.elapsedMilliseconds - _lastTime < 1150 && _lastTap != null) {
      return _lastTap;
    }
    if (supplied != null && supplied.isFinite) return supplied;
    final focus = FocusManager.instance.primaryFocus?.context;
    return anchorOf(context) ??
        (focus != null && focus.mounted ? anchorOf(focus) : null);
  }

  /// Every contextual list uses the same anchored geometry. Presentation
  /// preferences still apply to full panels and editors via show().
  static Future<T?> dropdown<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    WidgetBuilder? preview,
    Offset? anchor,
    bool autoFloating = false,
    bool compactWidth = false,
    double maxHeightFraction = .88,
  }) async {
    final point = _resolveAnchor(context, anchor);
    final sample = LiquidGlassController.instance.adaptiveDropdown
        ? await AdaptiveMenuBackdrop.capture()
        : null;
    if (!context.mounted) return null;
    final reduce =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    final box = overlay != null && overlay.mounted
        ? overlay.context.findRenderObject()
        : null;
    final local = point != null && box is RenderBox && box.attached
        ? box.globalToLocal(point)
        : point;
    final origin = box is RenderBox && box.attached
        ? box.localToGlobal(Offset.zero)
        : Offset.zero;
    final light = lightDropdown;
    Future<T?> open() => showGeneralDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 235),
      transitionBuilder: (_, _, _, child) => child,
      pageBuilder: (ctx, animation, _) {
        final mq = MediaQuery.of(ctx);
        final eased = animation.drive(CurveTween(curve: Curves.easeOutCubic));
        return LayoutBuilder(
          builder: (_, constraints) {
            final size = constraints.biggest;
            final left = mq.padding.left + 8, top = mq.padding.top + 8;
            final safe = Rect.fromLTRB(
              left,
              top,
              math.max(left + 1, size.width - mq.padding.right - 8),
              math.max(
                top + 1,
                size.height -
                    math.max(mq.viewInsets.bottom, mq.padding.bottom) -
                    8,
              ),
            );
            final valid =
                local != null &&
                    local.isFinite &&
                    (Offset.zero & size).inflate(1).contains(local)
                ? Offset(
                    local.dx.clamp(safe.left, safe.right).toDouble(),
                    local.dy.clamp(safe.top, safe.bottom).toDouble(),
                  )
                : null;
            final paired = preview != null;
            final base = LightGlassMenu.widthFor(mq);
            final layout = ZenFloatingMenuLayout(
              safe: safe,
              anchor: valid,
              width: paired
                  ? math.max(base, math.min(412.0, size.width * .90))
                  : base,
              compactWidth: compactWidth,
              maxHeightFraction: maxHeightFraction,
            );
            final panel = AdaptiveMenuBackdrop(
              sample: sample,
              regionForSize: (actual) {
                final measured = Size(
                  layout.menuWidth,
                  math.min(actual.height, layout.heightLimit),
                );
                final offset =
                    origin + layout.getPositionForChild(size, measured);
                return (offset +
                        Offset((measured.width - actual.width) / 2, 0)) &
                    actual;
              },
              child: LightGlassMenu(
                light: light,
                preview: preview == null ? null : Builder(builder: preview),
                child: DropdownMorphHost(builder: builder),
              ),
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                if (paired)
                  IgnorePointer(
                    child: AnimatedBuilder(
                      animation: eased,
                      builder: (_, _) {
                        final sigma = 12 * eased.value;
                        return BackdropFilter(
                          filter: ui.ImageFilter.blur(
                            sigmaX: sigma,
                            sigmaY: sigma,
                          ),
                          child: ColoredBox(
                            color: Color.lerp(
                              Colors.transparent,
                              light
                                  ? const Color(0x40e4e4ea)
                                  : const Color(0x26000000),
                              eased.value,
                            )!,
                          ),
                        );
                      },
                    ),
                  ),
                CustomSingleChildLayout(
                  delegate: layout,
                  child: FadeTransition(
                    opacity: eased,
                    child: ScaleTransition(
                      alignment: layout.animationAlignment,
                      scale: Tween<double>(
                        begin: reduce ? 1 : .955,
                        end: 1,
                      ).animate(eased),
                      child: panel,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    return prefersFloating(autoFloating)
        ? open()
        : DockVisibility.runModal(open);
  }

  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    Offset? anchor,
    bool autoFloating = false,
    double width = 310,
    double maxHeightFraction = .85,
    bool allowAdaptive = true,
  }) async {
    final floating = prefersFloating(autoFloating);
    final reduce =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final globalPoint = anchor ?? anchorOf(context);
    final sample = allowAdaptive ? await AdaptiveMenuBackdrop.capture() : null;
    if (!context.mounted) return null;
    if (!floating) {
      return DockVisibility.runModal(
        () => showModalBottomSheet<T>(
          context: context,
          useRootNavigator: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          barrierColor: const Color(0x55000000),
          isScrollControlled: true,
          enableDrag: true,
          sheetAnimationStyle: AnimationStyle(
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 300),
            reverseDuration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 200),
          ),
          builder: (ctx) {
            final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
            return Padding(
              padding: EdgeInsets.only(bottom: keyboard),
              child: AdaptiveMenuBackdrop(
                sample: sample,
                child: MediaActionSurface(
                  allowAdaptive: allowAdaptive,
                  maxHeight:
                      math.max(0, MediaQuery.sizeOf(ctx).height - keyboard) *
                      maxHeightFraction,
                  child: SizedBox(
                    width: double.infinity,
                    child: SafeArea(
                      top: false,
                      child: Builder(builder: builder),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    // Anchors are global coordinates; the root overlay may have its own origin.
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    final box = (overlay != null && overlay.mounted)
        ? overlay.context.findRenderObject()
        : null;
    final point = globalPoint != null && globalPoint.isFinite
        ? (box is RenderBox && box.attached
              ? box.globalToLocal(globalPoint)
              : globalPoint)
        : null;
    return showGeneralDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 260),
      transitionBuilder: (_, _, _, child) => child,
      pageBuilder: (ctx, animation, _) {
        final mq = MediaQuery.of(ctx);
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final left = mq.padding.left + 8;
            final top = mq.padding.top + 8;
            final right = math.max(left + 1, size.width - mq.padding.right - 8);
            final bottom = math.max(
              top + 1,
              size.height -
                  math.max(mq.padding.bottom, mq.viewInsets.bottom) -
                  8,
            );
            final safe = Rect.fromLTRB(left, top, right, bottom);
            // Unanchored/programmatic menus have no real button. Centre them
            // instead of inventing a top-right anchor.
            final validPoint = point != null && safe.inflate(24).contains(point)
                ? Offset(
                    point.dx.clamp(left, right).toDouble(),
                    point.dy.clamp(top, bottom).toDouble(),
                  )
                : null;
            final layout = ZenFloatingMenuLayout(
              safe: safe,
              anchor: validPoint,
              width: width,
              maxHeightFraction: maxHeightFraction,
            );
            final origin = box is RenderBox && box.attached
                ? box.localToGlobal(Offset.zero)
                : Offset.zero;
            final child = AdaptiveMenuBackdrop(
              sample: sample,
              regionForSize: (childSize) {
                final measured = Size(
                  layout.menuWidth,
                  math.min(childSize.height, layout.heightLimit),
                );
                return (origin + layout.getPositionForChild(size, measured)) &
                    measured;
              },
              child: MediaActionSurface(
                allowAdaptive: allowAdaptive,
                floating: true,
                radius: BorderRadius.circular(20),
                maxHeight: layout.heightLimit,
                child: Builder(builder: builder),
              ),
            );
            final eased = animation.drive(
              CurveTween(curve: Curves.easeOutCubic),
            );
            return CustomSingleChildLayout(
              delegate: layout,
              child: FadeTransition(
                opacity: eased,
                child: ScaleTransition(
                  scale: Tween<double>(
                    begin: reduce ? 1.0 : .94,
                    end: 1.0,
                  ).animate(eased),
                  alignment: layout.animationAlignment,
                  child: child,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Measures the actual menu before placing it; never reserves a guessed height.
@visibleForTesting
class ZenFloatingMenuLayout extends SingleChildLayoutDelegate {
  const ZenFloatingMenuLayout({
    required this.safe,
    required this.anchor,
    required this.width,
    required this.maxHeightFraction,
    this.compactWidth = false,
  });
  final Rect safe;
  final Offset? anchor;
  final double width, maxHeightFraction;
  final bool compactWidth;
  static const gap = 12.0;
  double get menuWidth => math.min(width, safe.width);
  double get below =>
      anchor == null ? 0 : math.max(0.0, safe.bottom - anchor!.dy - gap);
  double get above =>
      anchor == null ? 0 : math.max(0.0, anchor!.dy - safe.top - gap);
  bool get centered => anchor == null || math.max(above, below) < 96;
  double get heightLimit => math.max(
    1.0,
    safe.height * maxHeightFraction.clamp(.1, 1.0),
  );
  double get left => centered
      ? safe.center.dx - menuWidth / 2
      : (anchor!.dx - menuWidth / 2)
            .clamp(safe.left, safe.right - menuWidth)
            .toDouble();
  Alignment get animationAlignment => centered
      ? Alignment.center
      : Alignment(
          ((anchor!.dx - left) / menuWidth * 2 - 1).clamp(-1.0, 1.0).toDouble(),
          below >= above ? -1 : 1,
        );
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: compactWidth
            ? math.min(132.0, menuWidth)
            : math.min(248.0, menuWidth),
        maxWidth: compactWidth ? math.min(184.0, menuWidth) : menuWidth,
        maxHeight: heightLimit,
      );
  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final w = math.min(childSize.width, safe.width);
    final x = centered
        ? safe.center.dx - w / 2
        : (anchor!.dx - w / 2).clamp(safe.left, safe.right - w).toDouble();
    final openBelow = below >= above;
    final y = centered
        ? safe.center.dy - childSize.height / 2
        : openBelow
        ? anchor!.dy + gap
        : anchor!.dy - gap - childSize.height;
    return Offset(
      x,
      y.clamp(safe.top, safe.bottom - childSize.height).toDouble(),
    );
  }

  @override
  bool shouldRelayout(covariant ZenFloatingMenuLayout oldDelegate) =>
      safe != oldDelegate.safe ||
      anchor != oldDelegate.anchor ||
      width != oldDelegate.width ||
      compactWidth != oldDelegate.compactWidth ||
      maxHeightFraction != oldDelegate.maxHeightFraction;
}
