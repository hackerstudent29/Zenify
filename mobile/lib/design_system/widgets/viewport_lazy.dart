import 'package:flutter/material.dart';

import '../../services/artwork_color_service.dart';

/// Mounts [builder] (and fires [onFirstVisible] once) only when this widget's
/// bounds actually intersect the visible screen viewport (both vertically and
/// horizontally).
///
/// Before activation, displays the cached dominant color for [imageUrl] from
/// [ArtworkColorService] (zero network requests), falling back to
/// [placeholderColor] / [ArtworkColorService.defaultPlaceholder].
///
/// Unlike `VisibilityDetector`, this performs an immediate post-frame check
/// (0ms delay for items already on screen) and detaches its scroll listeners
/// the instant it activates, keeping steady-state scrolling overhead at zero.
class ViewportLazy extends StatefulWidget {
  const ViewportLazy({
    super.key,
    required this.builder,
    this.placeholder,
    this.onFirstVisible,
    this.width,
    this.height,
    this.imageUrl,
    this.borderRadius = 10,
    this.placeholderColor,
  });

  final WidgetBuilder builder;
  final Widget? placeholder;
  final VoidCallback? onFirstVisible;
  final double? width;
  final double? height;
  final String? imageUrl;
  final double borderRadius;
  final Color? placeholderColor;

  @override
  State<ViewportLazy> createState() => _ViewportLazyState();
}

class _ViewportLazyState extends State<ViewportLazy> {
  bool _visible = false;
  bool _checkScheduled = false;
  final List<ScrollPosition> _positions = [];

  @override
  void initState() {
    super.initState();
    _scheduleCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_visible) return;
    _attachScrollListeners();
    _scheduleCheck();
  }

  @override
  void dispose() {
    _detachScrollListeners();
    super.dispose();
  }

  void _attachScrollListeners() {
    _detachScrollListeners();
    // Listen to all enclosing Scrollables (e.g. horizontal carousel + vertical page).
    Element? el = context as Element?;
    while (el != null) {
      final w = el.widget;
      if (w is Scrollable) {
        final state = (el as StatefulElement).state;
        if (state is ScrollableState) {
          final pos = state.position;
          pos.addListener(_scheduleCheck);
          _positions.add(pos);
        }
      }
      Element? parent;
      el.visitAncestorElements((ancestor) {
        parent = ancestor;
        return false;
      });
      el = parent;
    }
  }

  void _detachScrollListeners() {
    for (final pos in _positions) {
      pos.removeListener(_scheduleCheck);
    }
    _positions.clear();
  }

  void _scheduleCheck() {
    if (_visible || _checkScheduled || !mounted) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted || _visible) return;
      _checkVisibility();
    });
  }

  void _checkVisibility() {
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize || !ro.attached) return;

    final screenSize = MediaQuery.maybeSizeOf(context);
    if (screenSize == null || screenSize.isEmpty) return;

    // Respect Offstage/hidden tabs so offscreen tabs never eagerly load content.
    if (!TickerMode.valuesOf(context).enabled) return;

    final topLeft = ro.localToGlobal(Offset.zero);
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) return;
    final rect = topLeft & ro.size;
    final viewport = Offset.zero & screenSize;

    // Strictly load only when intersecting the visible screen.
    if (rect.overlaps(viewport)) {
      _activate();
    }
  }

  void _activate() {
    if (_visible) return;
    _visible = true;
    _detachScrollListeners();
    final cb = widget.onFirstVisible;
    if (cb != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) cb();
      });
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_visible) return widget.builder(context);
    if (widget.placeholder != null) return widget.placeholder!;
    final colorSeed = (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
        ? widget.imageUrl!
        : (widget.key?.toString() ?? '');
    final bg = widget.placeholderColor ??
        ArtworkColorService.instance.colorForKey(colorSeed);
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      ),
    );
  }
}

/// Convenience helper for wrapping a horizontal carousel card so its artwork
/// and subtree are only built/fetched once scrolled into the visible screen,
/// displaying its cached dominant artwork color before loading.
Widget lazyViewportItem({
  Key? key,
  required WidgetBuilder builder,
  double? width,
  double? height,
  String? imageUrl,
  double borderRadius = 10,
  Widget? placeholder,
  VoidCallback? onFirstVisible,
}) {
  return ViewportLazy(
    key: key,
    builder: builder,
    width: width,
    height: height,
    imageUrl: imageUrl,
    borderRadius: borderRadius,
    placeholder: placeholder,
    onFirstVisible: onFirstVisible,
  );
}
