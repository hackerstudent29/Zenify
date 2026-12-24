import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Local tokens sampled from the supplied Zenify Stitch artwork.
/// Kept local so the rest of the app retains its existing theme.
abstract final class AuthPalette {
  static const background = Color(0xFF100E13);
  static const field = Color(0xFF242129);
  static const secondary = Color(0xFF363638);
  static const primary = Color(0xFF006EE6);
  static const link = Color(0xFF359BFF);
  static const text = Color(0xFFF8F7F9);
  static const muted = Color(0xFFAAA5B1);
  static const divider = Color(0xFF2D2A32);
  static const error = Color(0xFFFF777D);

  static const title = TextStyle(
    fontFamily: 'SF Pro Display',
    fontSize: 32,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.9,
    height: 1.08,
    color: text,
  );
  static const body = TextStyle(
    fontFamily: 'SF Pro',
    fontSize: 15,
    height: 1.4,
    color: muted,
  );
  static const button = TextStyle(
    fontFamily: 'SF Pro',
    fontSize: 16,
    height: 1.2,
    fontWeight: FontWeight.w500,
    color: text,
  );
}

/// Finite, velocity-continuous press motion with native focus and semantics.
/// Only the transform is rebuilt per frame.
class AuthPress extends StatefulWidget {
  const AuthPress({
    super.key,
    required this.child,
    required this.onTap,
    this.radius = const BorderRadius.all(Radius.circular(28)),
    this.label,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius radius;
  final String? label;

  @override
  State<AuthPress> createState() => _AuthPressState();
}

class _AuthPressState extends State<AuthPress>
    with SingleTickerProviderStateMixin {
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 440,
    damping: 39,
  );
  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  void _settle(double target) {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scale.value = 1;
      return;
    }
    _scale.animateWith(
      SpringSimulation(_spring, _scale.value, target, _scale.velocity),
    );
  }

  @override
  void didUpdateWidget(covariant AuthPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onTap != null && widget.onTap == null) _settle(1);
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: widget.onTap != null,
      label: widget.label,
      child: AnimatedBuilder(
        animation: _scale,
        builder: (_, child) => Transform.scale(
          scale: _scale.value.clamp(0.96, 1.015).toDouble(),
          child: child,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: widget.radius,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            onHighlightChanged: widget.onTap == null
                ? null
                : (pressed) => _settle(pressed ? 0.965 : 1),
            onTap: widget.onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    widget.onTap?.call();
                  },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = true,
    this.loading = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool loading;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null || loading;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AuthPress(
      onTap: loading ? null : onTap,
      child: AnimatedContainer(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 56),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        decoration: BoxDecoration(
          color: (primary ? AuthPalette.primary : AuthPalette.secondary)
              .withValues(alpha: enabled ? 1 : 0.48),
          borderRadius: BorderRadius.circular(28),
        ),
        child: AnimatedSwitcher(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 150),
          child: loading
              ? Semantics(
                  label: 'Please wait',
                  child: const SizedBox(
                    key: ValueKey('loading'),
                    width: 20,
                    height: 20,
                    child: CupertinoActivityIndicator(color: AuthPalette.text),
                  ),
                )
              : Row(
                  key: ValueKey(label),
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[icon!, const SizedBox(width: 10)],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: AuthPalette.button.copyWith(
                          color: enabled ? AuthPalette.text : AuthPalette.muted,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class AuthLink extends StatelessWidget {
  const AuthLink(
    this.label, {
    super.key,
    required this.onTap,
    this.muted = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: muted ? AuthPalette.muted : AuthPalette.link,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontFamily: 'SF Pro', fontSize: 14),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}

class AuthBack extends StatelessWidget {
  const AuthBack({super.key, required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: AuthPress(
      label: 'Back',
      onTap: onTap,
      radius: BorderRadius.circular(24),
      child: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(
          color: AuthPalette.field,
          shape: BoxShape.circle,
        ),
        child: const Icon(
          CupertinoIcons.chevron_back,
          color: AuthPalette.text,
          size: 19,
        ),
      ),
    ),
  );
}

class AuthHeading extends StatelessWidget {
  const AuthHeading(this.title, this.subtitle, {super.key});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: AuthPalette.title),
      const SizedBox(height: 6),
      Text(subtitle, style: AuthPalette.body),
    ],
  );
}

/// Reference-style vertically centered form with footer pinned on tall screens.
/// The whole column becomes scrollable on compact devices/keyboard appearance.
class AuthLayout extends StatelessWidget {
  const AuthLayout({super.key, required this.content, this.back, this.footer});
  final Widget content;
  final Widget? back;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 440,
            minHeight: constraints.maxHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                back ?? const SizedBox(height: 44),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: content,
                ),
                footer ?? const SizedBox(height: 44),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class AuthField extends StatefulWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.placeholder,
    this.enabled = true,
    this.onChanged,
    this.onSubmitted,
  });
  final String label;
  final String placeholder;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 170),
    decoration: BoxDecoration(
      color: AuthPalette.field,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: _focus.hasFocus ? AuthPalette.link : Colors.transparent,
        width: 1,
      ),
    ),
    padding: const EdgeInsets.fromLTRB(15, 11, 15, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: AuthPalette.body.copyWith(fontSize: 12)),
        const SizedBox(height: 5),
        Semantics(
          label: widget.label,
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            enabled: widget.enabled,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            cursorColor: AuthPalette.link,
            style: AuthPalette.button.copyWith(fontWeight: FontWeight.w400),
            decoration: InputDecoration(
              hintText: widget.placeholder,
              hintStyle: AuthPalette.body.copyWith(fontSize: 15),
              isDense: true,
              filled: false,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
            ),
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
          ),
        ),
      ],
    ),
  );
}

/// Fast spring-like ease curve with zero per-frame SpringSimulation allocations.
class AuthPageSpringCurve extends Curve {
  const AuthPageSpringCurve();

  static const _curve = Cubic(0.22, 1.0, 0.36, 1.0);

  @override
  double transformInternal(double t) => _curve.transform(t);
}

/// The selector remains mounted when switching sign-in/sign-up, so a tap
/// during an existing animation retargets the same spring with its velocity.
class AuthSegment extends StatefulWidget {
  const AuthSegment({super.key, required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int>? onChanged;

  @override
  State<AuthSegment> createState() => _AuthSegmentState();
}

class _AuthSegmentState extends State<AuthSegment>
    with SingleTickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );

  @override
  void didUpdateWidget(covariant AuthSegment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    final target = widget.index.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
    } else {
      _position.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 300, damping: 32),
          _position.value,
          target,
          _position.velocity,
        ),
      );
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AuthPalette.field,
      borderRadius: BorderRadius.circular(24),
    ),
    padding: const EdgeInsets.all(4),
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _position,
            builder: (_, child) => Align(
              alignment: Alignment(
                -1 + 2 * _position.value.clamp(0.0, 1.0).toDouble(),
                0,
              ),
              child: FractionallySizedBox(widthFactor: 0.5, child: child),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AuthPalette.secondary,
                borderRadius: BorderRadius.circular(22),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Row(
          children: List.generate(
            2,
            (i) => Expanded(
              child: Semantics(
                selected: widget.index == i,
                child: TextButton(
                  onPressed: widget.onChanged == null
                      ? null
                      : () => widget.onChanged!(i),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 7,
                    ),
                    foregroundColor: widget.index == i
                        ? AuthPalette.text
                        : AuthPalette.muted,
                    textStyle: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 14,
                    ),
                  ),
                  child: Text(
                    i == 0 ? 'Sign In' : 'Create Account',
                    textAlign: TextAlign.center,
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
