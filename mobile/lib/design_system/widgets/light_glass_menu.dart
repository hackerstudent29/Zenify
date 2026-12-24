import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'media_action_surface.dart';

class _AppleSpringCurve extends Curve {
  const _AppleSpringCurve();

  static final _sim = SpringSimulation(
    const SpringDescription(mass: 1.0, stiffness: 380.0, damping: 38.0),
    0.0,
    1.0,
    0.0,
  );

  @override
  double transformInternal(double t) => _sim.x(t * 0.40).clamp(0.0, 1.0);
}

class DropdownSubMenuController {
  DropdownSubMenuController._(this._push, this._pop, this._canPop);
  final void Function(String title, WidgetBuilder builder) _push;
  final VoidCallback _pop;
  final bool Function() _canPop;

  void push({required String title, required WidgetBuilder builder}) =>
      _push(title, builder);
  void pop() => _pop();
  bool get canPop => _canPop();
}

class DropdownSubMenuScope extends InheritedWidget {
  const DropdownSubMenuScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final DropdownSubMenuController controller;

  static DropdownSubMenuController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DropdownSubMenuScope>()?.controller;

  @override
  bool updateShouldNotify(DropdownSubMenuScope oldWidget) =>
      controller != oldWidget.controller;
}

class DropdownMorphHost extends StatefulWidget {
  const DropdownMorphHost({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  State<DropdownMorphHost> createState() => _DropdownMorphHostState();
}

class _DropdownMorphHostState extends State<DropdownMorphHost> {
  final List<({String title, WidgetBuilder builder})> _stack = [];

  late final DropdownSubMenuController _controller = DropdownSubMenuController._(
    (title, builder) {
      if (!mounted) return;
      HapticFeedback.selectionClick();
      setState(() => _stack.add((title: title, builder: builder)));
    },
    () {
      if (!mounted || _stack.isEmpty) return;
      HapticFeedback.selectionClick();
      setState(() => _stack.removeLast());
    },
    () => _stack.isNotEmpty,
  );

  @override
  Widget build(BuildContext context) {
    final active = _stack.isEmpty ? null : _stack.last;
    final fg = Theme.of(context).colorScheme.onSurface;
    return DropdownSubMenuScope(
      controller: _controller,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 340),
        curve: const _AppleSpringCurve(),
        alignment: Alignment.topCenter,
        clipBehavior: Clip.hardEdge,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          reverseDuration: const Duration(milliseconds: 180),
          switchInCurve: const _AppleSpringCurve(),
          switchOutCurve: Curves.easeOutCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [
              ...previousChildren,
              ?currentChild,
            ],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(animation),
              alignment: Alignment.topCenter,
              child: child,
            ),
          ),
          child: active == null
              ? KeyedSubtree(
                  key: const ValueKey('root'),
                  child: widget.builder(context),
                )
              : KeyedSubtree(
                  key: ValueKey('sub_${_stack.length}_${active.title}'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: _controller.pop,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.chevron_back,
                                size: 17,
                                color: fg.withValues(alpha: 0.8),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  active.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: fg,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const GlassMenuDivider(),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 248),
                          child: active.builder(context),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Two independent surfaces. Only the actions scroll, never the preview.
class LightGlassMenu extends StatelessWidget {
  const LightGlassMenu({
    super.key,
    required this.child,
    this.preview,
    this.light = true,
  });
  final Widget child;
  final Widget? preview;
  final bool light;
  static double widthFor(MediaQueryData mq) =>
      (mq.textScaler.scale(16) * 15.625).clamp(250.0, 340.0).toDouble();

  static const ink = Color(0xff101012);
  static const divider = Color(0x22000000);

  Widget frost(Widget content, {bool header = false}) {
    final radius = BorderRadius.circular(header ? 14 : 13);
    if (!light)
      return MediaActionSurface(floating: true, radius: radius, child: content);
    if (header)
      return Material(
        color: const Color(0xfffefefe),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x17000000),
            blurRadius: 25,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Material(color: const Color(0xebf8f8fb), child: content),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget body = LayoutBuilder(
      builder: (ctx, box) {
        if (preview == null) return frost(IntrinsicWidth(child: child));
        final mq = MediaQuery.of(ctx);
        final width = box.maxWidth;
        final compact = box.maxHeight < 410;
        final height = math.min(
          width * .36,
          math.max(46.0, box.maxHeight * (compact ? .30 : .32)),
        );
        final gap = compact ? 8.0 : 16.0;
        if (height < 42 || box.maxHeight - height - gap < 60)
          return frost(child);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: width,
              height: height,
              child: frost(preview!, header: true),
            ),
            SizedBox(height: gap),
            Flexible(
              child: SizedBox(
                width: math.min(width, widthFor(mq)),
                child: frost(child),
              ),
            ),
          ],
        );
      },
    );
    if (!light) return body;
    return Theme(
      data: theme.copyWith(
        colorScheme: const ColorScheme.light(
          primary: ink,
          onSurface: ink,
          onSurfaceVariant: Color(0xff6c6c70),
        ),
        iconTheme: const IconThemeData(color: ink),
        dividerColor: divider,
        highlightColor: const Color(0x18000000),
        splashFactory: NoSplash.splashFactory,
        textTheme: theme.textTheme.apply(
          fontFamily: 'SF Pro',
          bodyColor: ink,
          displayColor: ink,
        ),
      ),
      child: body,
    );
  }
}

/// The preview is separate from the scrolling list, so its height can adapt
/// to short landscape viewports, split-screen and large text.
class LightMenuPreview extends StatelessWidget {
  const LightMenuPreview({
    super.key,
    required this.title,
    required this.artwork,
    this.subtitle,
    this.detail,
    this.onTap,
  });
  final String title;
  final String? subtitle, detail;
  final Widget Function(double size) artwork;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, b) {
      final fg = Theme.of(ctx).colorScheme.onSurface;
      final padding = math.min(17.0, b.maxHeight * .132);
      final artSize = math.min(b.maxWidth * .265, b.maxHeight - 2 * padding);
      final scale = MediaQuery.textScalerOf(ctx);
      final lines = b.maxHeight - 2 * padding;
      final showSubtitle = lines > scale.scale(32);
      final showDetail = lines > scale.scale(48);
      Widget line(String value, double size, Color color, FontWeight weight) =>
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro',
              fontSize: size,
              fontWeight: weight,
              color: color,
              height: 1.2,
              letterSpacing: -.25,
            ),
          );
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(padding),
          child: Row(
            children: [
              if (artSize >= 24) ...[
                artwork(artSize),
                SizedBox(width: padding),
              ],
              Expanded(
                child: ClipRect(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(child: line(title, 16, fg, FontWeight.w600)),
                      if (showSubtitle && subtitle?.isNotEmpty == true)
                        line(
                          subtitle!,
                          13,
                          fg.withValues(alpha: .63),
                          FontWeight.w500,
                        ),
                      if (showDetail && detail?.isNotEmpty == true)
                        line(
                          detail!,
                          12.5,
                          fg.withValues(alpha: .47),
                          FontWeight.w400,
                        ),
                    ],
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 17,
                  color: fg.withValues(alpha: .48),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class GlassMenuDivider extends StatelessWidget {
  const GlassMenuDivider({super.key, this.group = false});
  final bool group;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: group ? .075 : .13),
    child: SizedBox(
      height: group ? 8 : 1 / MediaQuery.devicePixelRatioOf(context),
      width: double.infinity,
    ),
  );
}

/// One row for pickers, options, actions and nested information buttons.
class GlassMenuAction extends StatelessWidget {
  const GlassMenuAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.subtitle,
    this.selected = false,
    this.destructive = false,
    this.onInfo,
    this.leading,
    this.contentName = false,
    this.progress,
    this.badge = false,
  });
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;
  final ValueChanged<BuildContext>? onInfo;
  final Widget? leading;
  final IconData? icon;
  final bool selected, destructive, contentName, badge;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    final color = destructive
        ? (Theme.of(context).colorScheme.onSurface.computeLuminance() < .4
              ? const Color(0xffdc2524)
              : const Color(0xffff625c))
        : onTap == null
        ? fg.withValues(alpha: .62)
        : fg;
    final mark = selected
        ? CupertinoIcons.checkmark
        : onInfo != null
        ? null
        : icon;
    final hasSub = subtitle?.trim().isNotEmpty == true;
    final name = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'SF Pro',
        fontSize: 15.75,
        height: 1.21,
        fontWeight: FontWeight.w500,
        letterSpacing: -.27,
        color: color,
      ),
    );
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, onInfo != null ? 4 : 16, 0),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 10)],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (contentName)
                        name
                      else
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: name,
                        ),
                      if (hasSub)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 12.5,
                            height: 1.28,
                            color: fg.withValues(alpha: .65),
                          ),
                        ),
                      if (progress != null) ...[
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: SizedBox(
                            height: 3.5,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: fg.withValues(alpha: 0.14)),
                                FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: progress!.clamp(0.0, 1.0),
                                  child: const ColoredBox(
                                    color: Color(0xFFE11D48),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (badge) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE11D48),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                if (mark != null) ...[
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 21,
                    child: Icon(
                      mark,
                      size: selected ? 17 : 19,
                      color: selected ? const Color(0xFFE11D48) : color,
                    ),
                  ),
                ],
                if (onInfo != null)
                  Builder(
                    builder: (ctx) => IconButton(
                      tooltip: 'About $label',
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      icon: Icon(
                        CupertinoIcons.info_circle,
                        size: 19,
                        color: fg,
                      ),
                      onPressed: () => onInfo!(ctx),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
