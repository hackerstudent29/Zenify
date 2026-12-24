import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design/zen/zen_inputs.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';
import '../widgets/dynamic_island_header.dart';
import '../widgets/glass_surface.dart';
import '../widgets/zen_dropdown.dart';
import '../widgets/zen_menu_route.dart';
import '../widgets/media_action_surface.dart';
import '../widgets/adaptive_menu_backdrop.dart';

export '../widgets/dynamic_island_header.dart' show DynamicIslandActionButton, IslandTitleFade;

// ═════════════════════════════════════════════════════════════════════════════
// TOKENS
// ═════════════════════════════════════════════════════════════════════════════
abstract final class AM {
  static const bg = Color(0xFF000000);
  static const card = Color(0xFF1C1C1E);
  static const cardHi = Color(0xFF2C2C2E);
  static const sep = Color(0xFF414143);
  static const label = Colors.white;
  static const label2 = Color(0x99EBEBF5);
  static const label3 = Color(0x4DEBEBF5);

  /// The one accent used for every button, switch, slider and link.
  static const rose = Color(0xFFFA2D48);

  static const radius = 15.0;

  static const font = 'SF Pro';
  static const fontDisplay = 'SF Pro Display';

  static const navTitle = TextStyle(fontFamily: font, color: label, fontSize: 17, fontWeight: FontWeight.w600);
  static const rowTitle = TextStyle(fontFamily: font, color: label, fontSize: 17, fontWeight: FontWeight.w400, letterSpacing: -0.41, height: 1.2);
  static const sub = TextStyle(fontFamily: font, color: Color(0xFF9A999E), fontSize: 14, letterSpacing: -0.15, height: 1.29);
  static const value = TextStyle(
    fontFamily: font,
    color: label2,
    fontSize: 15,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const header = TextStyle(fontFamily: font, color: Color(0xFF8F8E94), fontSize: 14, fontWeight: FontWeight.w400, letterSpacing: 0.25);
  static const footer = TextStyle(fontFamily: font, color: Color(0xFF8F8E93), fontSize: 14, height: 1.3);

  static bool get reduceMotion => SettingsState.instance.reduceMotion;
  static Duration dur(int ms) => reduceMotion ? Duration.zero : Duration(milliseconds: ms);

  static void tick() {
    if (SettingsState.instance.hapticsEnabled) HapticFeedback.selectionClick();
  }

  static void impact() {
    if (SettingsState.instance.hapticsEnabled) HapticFeedback.lightImpact();
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// PRESS FEEDBACK
// ═════════════════════════════════════════════════════════════════════════════

/// Spring-like press: shrinks on touch, overshoots slightly on release.
class AMTap extends StatefulWidget {
  const AMTap({super.key, required this.child, this.onTap, this.scale = 0.94});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<AMTap> createState() => _AMTapState();
}

class _AMTapState extends State<AMTap> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down && !AM.reduceMotion ? widget.scale : 1,
        duration: AM.dur(_down ? 110 : 280),
        curve: _down ? Curves.easeOutCubic : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

class _Highlight extends StatefulWidget {
  const _Highlight({required this.child, this.onTap, this.onTapAt});
  final ValueChanged<Offset>? onTapAt;
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_Highlight> createState() => _HighlightState();
}

class _HighlightState extends State<_Highlight> {
  bool _down = false;
  Offset? _tapPoint;

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null && widget.onTapAt == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (details) {
        _tapPoint = details.globalPosition;
        setState(() => _down = false);
      },
      onTapCancel: () {
        _tapPoint = null;
        setState(() => _down = false);
      },
      onTap: () {
        final point = _tapPoint;
        _tapPoint = null;
        if (point != null && widget.onTapAt != null) {
          widget.onTapAt!(point);
        } else {
          widget.onTap?.call();
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        color: _down ? (AdaptiveMenuBackdrop.maybeOf(context) != null
            ? MediaActionSurface.foregroundOf(context).withValues(alpha: .10) : AM.cardHi) : Colors.transparent,
        child: widget.child,
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// PAGE (circular glass back button, centred title, blur bar on scroll)
// ═════════════════════════════════════════════════════════════════════════════
class AMPage extends StatefulWidget {
  const AMPage({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.onBack,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final VoidCallback? onBack;

  @override
  State<AMPage> createState() => _AMPageState();
}

class _AMPageState extends State<AMPage> with HideDocksMixin<AMPage> {
  @override
  bool get hideMiniPlayerWhileActive => true;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: AM.bg,
      body: Stack(
        children: [
          ListView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            padding: EdgeInsets.fromLTRB(
              20,
              math.max(pad.top + 4, rootPageUnit(context, 51)) +
                  rootPageUnit(context, 32) +
                  12,
              20,
              pad.bottom + 32,
            ),
            children: [
              for (var i = 0; i < widget.children.length; i++)
                AMReveal(index: i, child: widget.children[i]),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: pad.bottom + 44,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black,
                      Color(0xD9000000),
                      Color(0x66000000),
                      Colors.transparent,
                    ],
                    stops: [0.0, 0.35, 0.72, 1.0],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: widget.title,
              showBack: true,
              isDockPage: false,
              showProfile: false,
              alwaysShowTitle: true,
              height: rootPageUnit(context, 32),
              horizontalMargin: rootPageUnit(context, 8.5),
              topPadding: math.max(pad.top + 4, rootPageUnit(context, 51)),
              backIcon: Icons.arrow_back_rounded,
              backIconSize: rootPageUnit(context, 17),
              scrollController: _scroll,
              onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
              trailing: widget.trailing,
            ),
          ),
        ],
      ),
    );
  }
}

/// Staggered fade + rise the first time a block is built. Kept alive so it
/// never replays while scrolling.
class AMReveal extends StatefulWidget {
  const AMReveal({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<AMReveal> createState() => _AMRevealState();
}

class _AMRevealState extends State<AMReveal>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (AM.reduceMotion) {
      _c.value = 1;
    } else {
      final delay = widget.index < 8 ? widget.index * 55 : 0;
      Future<void>.delayed(Duration(milliseconds: delay), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FadeTransition(
      opacity: _a,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(_a),
        child: widget.child,
      ),
    );
  }
}

class AMNavButton extends StatelessWidget {
  const AMNavButton({super.key, required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = rootPageUnit(context, 32);
    return AMTap(
      onTap: () {
        AM.impact();
        onTap();
      },
      child: GlassSurface(
        borderRadius: BorderRadius.circular(d / 2),
        child: SizedBox(
          width: d,
          height: d,
          child: Icon(icon, size: rootPageUnit(context, 17), color: Colors.white),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// SECTIONS & ROWS
// ═════════════════════════════════════════════════════════════════════════════
class _Hairline extends StatelessWidget {
  const _Hairline();
  @override
  Widget build(BuildContext context) =>
      Container(height: 0.5, margin: const EdgeInsets.only(left: 20),
        color: AdaptiveMenuBackdrop.maybeOf(context) != null
          ? MediaActionSurface.foregroundOf(context).withValues(alpha: .15) : AM.sep);
}

/// Rounded dark card with inset dividers, a small header above and an
/// explanatory footer below. `bare` skips the card for custom content.
class AMSection extends StatelessWidget {
  const AMSection({
    super.key,
    this.header,
    this.footer,
    this.bare = false,
    required this.children,
  });

  final String? header;
  final String? footer;
  final bool bare;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final inMenu = AdaptiveMenuBackdrop.maybeOf(context) != null;
    final fg = MediaActionSurface.foregroundOf(context);
    final body = bare
        ? children
        : <Widget>[
            for (var i = 0; i < children.length; i++)
              if (i == 0)
                children[i]
              else if (children[i] is AMCollapse)
                (children[i] as AMCollapse).withDivider()
              else
                Column(mainAxisSize: MainAxisSize.min, children: [const _Hairline(), children[i]]),
          ];

    return Padding(
      padding: EdgeInsets.only(bottom: header == null ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(header!.toUpperCase(), style: inMenu ? AM.header.copyWith(color: fg.withValues(alpha: .65)) : AM.header),
            ),
          if (bare)
            Column(mainAxisSize: MainAxisSize.min, children: body)
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(AM.radius),
              child: ColoredBox(
                color: inMenu ? fg.withValues(alpha: .07) : AM.card,
                child: Column(mainAxisSize: MainAxisSize.min, children: body),
              ),
            ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 9, 16, 0),
              child: Text(footer!, style: inMenu ? AM.footer.copyWith(color: fg.withValues(alpha: .65)) : AM.footer),
            ),
        ],
      ),
    );
  }
}

/// Animates a row in and out (height + fade). Never use as the first child.
class AMCollapse extends StatelessWidget {
  const AMCollapse({super.key, required this.show, required this.child, this.divider = false});
  final bool show;
  final Widget child;
  final bool divider;

  AMCollapse withDivider() => AMCollapse(key: key, show: show, divider: true, child: child);

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: AM.dur(300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: show
          ? AnimatedOpacity(
              opacity: 1,
              duration: AM.dur(300),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [if (divider) const _Hairline(), child],
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class AMRow extends StatelessWidget {
  const AMRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.trailing,
    this.chevron = false,
    this.onTap,
    this.onMenuTap,
    this.minHeight,
    this.titleColor,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final bool chevron;
  final VoidCallback? onTap;
  final ValueChanged<Offset?>? onMenuTap;
  final double? minHeight;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final inMenu = AdaptiveMenuBackdrop.maybeOf(context) != null;
    final fg = inMenu ? MediaActionSurface.foregroundOf(context) : AM.label;
    final row = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: minHeight ?? (subtitle == null ? 62 : 70),
      ),
      child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 20, vertical: subtitle == null ? 12 : 10),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 16)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: AM.rowTitle.copyWith(color: titleColor ?? fg)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(subtitle!, style: inMenu ? AM.sub.copyWith(color: fg.withValues(alpha: .65)) : AM.sub, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(value!, style: inMenu ? AM.value.copyWith(color: fg.withValues(alpha: .65)) : AM.value, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          if (chevron) ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.chevron_forward, size: 15, color: inMenu ? fg.withValues(alpha: .5) : AM.label3),
          ],
        ],
      ),
      ),
    );
    return _Highlight(
      onTapAt: onMenuTap == null ? null : (point) {
        AM.tick();
        onMenuTap!(point);
      },
      onTap: onTap == null && onMenuTap == null
          ? null
          : () {
              AM.tick();
              if (onMenuTap != null) {
                onMenuTap!(ZenDropdown.anchorOf(context));
              } else {
                onTap?.call();
              }
            },
      child: row,
    );
  }
}

class AMSwitchRow extends StatelessWidget {
  const AMSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return AMRow(
      title: title,
      subtitle: subtitle,
      minHeight: 72,
      trailing: ZenSwitch(value: value, onChanged: onChanged, activeColor: AM.rose),
    );
  }
}

class AMSliderRow extends StatelessWidget {
  const AMSliderRow({
    super.key,
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.subtitle,
  });

  final String title;
  final String valueLabel;
  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final int? divisions;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: AM.rowTitle)),
              Text(valueLabel, style: AM.value),
            ],
          ),
          if (subtitle != null)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(subtitle!, style: AM.sub)),
          const SizedBox(height: 6),
          CupertinoSlider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: AM.rose,
            thumbColor: Colors.white,
            onChanged: onChanged,
            onChangeEnd: (_) => AM.tick(),
          ),
        ],
      ),
    );
  }
}

/// Segmented control with a springy rose thumb.
class AMSegmented<T> extends StatelessWidget {
  const AMSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.trackColor = AM.card,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = (box.maxWidth - 4) / options.length;
        final idx = math.max(0, options.indexWhere((o) => o.$1 == value));
        return Container(
          height: 38,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: trackColor, borderRadius: BorderRadius.circular(11)),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: AM.dur(340),
                curve: Curves.easeOutBack,
                left: idx * w,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: AM.rose, borderRadius: BorderRadius.circular(9)),
                ),
              ),
              Row(
                children: [
                  for (final o in options)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (o.$1 == value) return;
                          AM.tick();
                          onChanged(o.$1);
                        },
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: AM.dur(200),
                            style: TextStyle(
                              fontFamily: AM.font,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: o.$1 == value ? Colors.white : AM.label2,
                            ),
                            child: Text(o.$2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class AMChip extends StatelessWidget {
  const AMChip({super.key, required this.label, required this.selected, required this.onTap, this.hint});
  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AMTap(
      onTap: () {
        AM.tick();
        onTap();
      },
      child: AnimatedContainer(
        duration: AM.dur(220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AM.rose : AM.card,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedSize(
          duration: AM.dur(200),
          curve: Curves.easeOutCubic,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(CupertinoIcons.checkmark_alt, size: 15, color: Colors.white),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: AM.font,
                  color: selected ? Colors.white : AM.label,
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Text(
                  hint!,
                  style: TextStyle(
                    fontFamily: AM.font,
                    color: selected ? Colors.white.withValues(alpha: 0.85) : AM.label3,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// SHEETS & PICKERS
// ═════════════════════════════════════════════════════════════════════════════
Future<T?> showAMSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  Offset? anchor,
  bool allowAdaptive = true,
}) {
  AM.impact();
  return ZenMenuRoute.show<T>(
    context: context,
    builder: builder,
    anchor: anchor,
    width: 360,
    allowAdaptive: allowAdaptive,
    autoFloating: false,
  );
}

/// Apple Music style sheet: grabber, Cancel / title / action, scrollable body.
class AMSheetFrame extends StatefulWidget {
  const AMSheetFrame({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.leadingLabel,
    this.actionLabel = 'Done',
    this.onAction,
    this.actionEnabled = true,
    this.actionLoading = false,
    this.heightFactor = 0.78,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final String? leadingLabel;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool actionEnabled;
  final bool actionLoading;
  final double heightFactor;

  @override
  State<AMSheetFrame> createState() => _AMSheetFrameState();
}

class _AMSheetFrameState extends State<AMSheetFrame> {
  @override
  Widget build(BuildContext context) {
    final foreground = MediaActionSurface.foregroundOf(context);
    void close() => Navigator.of(context).pop();
    return LayoutBuilder(builder: (context, constraints) {
      final height = math.min(constraints.maxHeight,
          MediaQuery.sizeOf(context).height * widget.heightFactor);
      final side = math.min(86.0, math.max(0.0, (constraints.maxWidth - 24) * .24));
      Widget action(String label, VoidCallback? callback, {bool primary = false}) =>
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: callback,
            child: Opacity(
              opacity: callback == null ? 0.38 : 1.0,
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: primary ? 0.12 : 0.075),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: foreground.withValues(alpha: 0.08),
                    width: 0.6,
                  ),
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AM.rowTitle.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: primary ? AM.rose : foreground,
                  ),
                ),
              ),
            ),
          );
      return SizedBox(height: height, child: Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height * .65),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                SizedBox(width: side, child: widget.leadingLabel == null
                    ? null : action(widget.leadingLabel!, close)),
                Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(widget.title, textAlign: TextAlign.center,
                    style: AM.navTitle.copyWith(color: foreground)),
                  if (widget.subtitle?.isNotEmpty == true)
                    Padding(padding: const EdgeInsets.only(top: 3), child:
                      Text(widget.subtitle!, textAlign: TextAlign.center,
                        style: AM.sub.copyWith(fontSize: 12.5,
                          color: foreground.withValues(alpha: .65)))),
                ])),
                SizedBox(width: side, child: widget.actionLoading
                    ? const Center(child: CupertinoActivityIndicator())
                    : action(
                        widget.actionLabel,
                        widget.actionEnabled ? (widget.onAction ?? close) : null,
                        primary: true,
                      )),
              ]),
            ),
          ),
          Divider(height: .5, thickness: .5, color: foreground.withValues(alpha: .12)),
          Expanded(child: widget.body),
        ],
      ));
    });
  }
}

/// Read-only list of facts in a sheet (diagnostics, update status…).
Future<void> showAMInfo(
  BuildContext context, {
  required String title,
  String? subtitle,
  required Map<String, String> rows,
}) {
  return showAMSheet<void>(
    context,
    (_) => AMSheetFrame(
      title: title,
      subtitle: subtitle,
      heightFactor: 0.5,
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          AMSection(
            children: [for (final e in rows.entries) AMRow(title: e.key, value: e.value)],
          ),
        ],
      ),
    ),
  );
}

/// Unified liquid-glass dropdown sheet for choosing one value across all pages.
Future<T?> showAMOptions<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<(T, String)> options,
  required T current,
}) async {
  T? selected;
  await ZenDropdown.show(
    context: context,
    title: title,
    subtitle: message,
    items: [
      for (final o in options)
        ZenDropdownItem(
          title: o.$2,
          icon: o.$1 == current
              ? CupertinoIcons.checkmark_alt
              : CupertinoIcons.circle,
          isSelected: o.$1 == current,
          onTap: () {
            selected = o.$1;
          },
        ),
    ],
  );
  return selected;
}
