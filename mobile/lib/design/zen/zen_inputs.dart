import 'package:flutter/material.dart' show Material, MaterialType, TextField, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'zen_components.dart';
import 'zen_haptics.dart';
import 'zen_motion.dart';
import 'zen_tokens.dart';

/// Gives descendants a Material ancestor (needed by text fields) without
/// painting anything.
class ZenMaterial extends StatelessWidget {
  const ZenMaterial({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(type: MaterialType.transparency, child: child);
}

/// Glass text field with a tiny label, live counter and error line.
class ZenTextField extends StatefulWidget {
  const ZenTextField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.maxLength,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
    this.error,
    this.onChanged,
    this.prefix,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final int? maxLength;
  final int maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? error;
  final ValueChanged<String>? onChanged;
  final Widget? prefix;
  final bool autofocus;

  @override
  State<ZenTextField> createState() => _ZenTextFieldState();
}

class _ZenTextFieldState extends State<ZenTextField> {
  late final TextEditingController _c = widget.controller ?? TextEditingController();
  final FocusNode _f = FocusNode();

  @override
  void initState() {
    super.initState();
    _f.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _f.dispose();
    if (widget.controller == null) _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _f.hasFocus;
    final hasError = widget.error != null;
    final border = hasError ? ZenColors.accent : (focused ? ZenColors.gold : ZenColors.stroke);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AnimatedContainer(
        duration: ZenDurations.base,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: ZenColors.surface,
          borderRadius: BorderRadius.circular(ZenRadius.m),
          border: Border.all(color: border, width: focused || hasError ? 1.4 : 0.8),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.prefix != null) ...[Padding(padding: const EdgeInsets.only(top: 14), child: widget.prefix), const SizedBox(width: 10)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.label.toUpperCase(), style: ZenType.eyebrow.copyWith(color: focused ? ZenColors.gold : ZenColors.textFaint, fontSize: 10)),
              TextField(
                controller: _c,
                focusNode: _f,
                autofocus: widget.autofocus,
                maxLines: widget.maxLines,
                minLines: 1,
                maxLength: widget.maxLength,
                keyboardType: widget.keyboardType,
                inputFormatters: widget.inputFormatters,
                onChanged: (v) {
                  widget.onChanged?.call(v);
                  setState(() {});
                },
                cursorColor: ZenColors.gold,
                style: ZenType.headline.copyWith(fontSize: 17),
                decoration: InputDecoration.collapsed(
                  hintText: widget.hint,
                  hintStyle: ZenType.headline.copyWith(fontSize: 17, color: ZenColors.textFaint),
                ).copyWith(counterText: ''),
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              ),
            ]),
          ),
          if (widget.maxLength != null && widget.maxLines > 1)
            Padding(
              padding: const EdgeInsets.only(top: 14, left: 8),
              child: Text('${_c.text.length}/${widget.maxLength}', style: ZenType.caption),
            ),
        ]),
      ),
      AnimatedSize(
        duration: ZenDurations.fast,
        child: hasError
            ? Padding(padding: const EdgeInsets.fromLTRB(6, 6, 0, 0), child: Text(widget.error!, style: ZenType.caption.copyWith(color: ZenColors.accentSoft)))
            : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

/// Switch whose thumb travels on a real spring.
class ZenSwitch extends StatefulWidget {
  const ZenSwitch({super.key, required this.value, required this.onChanged, this.activeColor = ZenColors.accent});
  final bool value;
  final Color activeColor;
  final ValueChanged<bool>? onChanged;
  @override
  State<ZenSwitch> createState() => _ZenSwitchState();
}

class _ZenSwitchState extends State<ZenSwitch> with SingleTickerProviderStateMixin {
  late final ZenSpring _t = ZenSpring(vsync: this, initial: widget.value ? 1 : 0, spring: ZenSprings.snappy);

  @override
  void didUpdateWidget(ZenSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _t.animateTo(widget.value ? 1 : 0);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: widget.value,
        enabled: widget.onChanged != null,
        child: GestureDetector(
          onTap: widget.onChanged == null ? null : () {
            ZenHaptics.tick();
            widget.onChanged?.call(!widget.value);
          },
          child: AnimatedBuilder(
            animation: _t.animation,
            builder: (_, _) {
              final v = _t.value.clamp(0.0, 1.0);
              return Container(
                width: 52,
                height: 30,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: Color.lerp(ZenColors.surfaceTop, widget.activeColor, v),
                ),
                child: Align(
                  alignment: Alignment(-1 + 2 * _t.value, 0),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFFFFFFFF),
                      boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 2))],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
}

/// Selectable chip with animated fill.
class ZenChoiceChip extends StatelessWidget {
  const ZenChoiceChip({super.key, required this.label, required this.selected, required this.onTap, this.leading});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? leading;

  @override
  Widget build(BuildContext context) => ZenPressable(
        onTap: onTap,
        pressedScale: 0.94,
        child: AnimatedContainer(
          duration: ZenDurations.base,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZenRadius.pill),
            gradient: selected ? ZenColors.goldGradient : null,
            color: selected ? null : ZenColors.surface,
            border: Border.all(color: selected ? ZenColors.goldHi.withValues(alpha: 0.5) : ZenColors.stroke, width: 0.8),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (leading != null) ...[Text(leading!, style: const TextStyle(fontSize: 15)), const SizedBox(width: 6)],
            Text(label, style: ZenType.headline.copyWith(fontSize: 14, color: selected ? const Color(0xFF2A1B00) : ZenColors.textDim)),
          ]),
        ),
      );
}
