import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens/app_colors.dart';
import 'pressable_scale.dart';
import 'spring_kit.dart';

/// The Search tab's field, shared by pages and sheets with their own queries.
class ZenSearchField extends StatefulWidget {
  const ZenSearchField({
    super.key,
    required TextEditingController this.controller,
    this.placeholder = defaultPlaceholder,
    this.focusNode,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.onBack,
  }) : onActivate = null;

  const ZenSearchField.launcher({
    super.key,
    required VoidCallback this.onActivate,
    this.placeholder = defaultPlaceholder,
  }) : controller = null,
       focusNode = null,
       autofocus = false,
       onChanged = null,
       onSubmitted = null,
       onClear = null,
       onBack = null;

  static const double height = 46;
  static const String defaultPlaceholder = 'Artists, Songs, Lyrics and more';

  final TextEditingController? controller;
  final String placeholder;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final VoidCallback? onBack;
  final VoidCallback? onActivate;

  @override
  State<ZenSearchField> createState() => _ZenSearchFieldState();
}

class _ZenSearchFieldState extends State<ZenSearchField> {
  static const _searchIcon = Icon(
    CupertinoIcons.search,
    size: 19,
    color: AppColors.textTertiary,
  );

  static const _hintStyle = TextStyle(
    fontFamily: 'SF Pro',
    fontWeight: FontWeight.w500,
    color: AppColors.textTertiary,
    letterSpacing: -0.1,
  );

  FocusNode? _ownedFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void dispose() {
    _ownedFocus?.dispose();
    super.dispose();
  }

  Widget _surface(Widget child) => Container(
    height: ZenSearchField.height,
    decoration: BoxDecoration(
      color: const Color(0xFF1C1C1E),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final activate = widget.onActivate;
    if (activate != null) {
      return PressableScale(
        scale: 0.98,
        onTap: activate,
        child: _surface(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                _searchIcon,
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.placeholder,
                    style: _hintStyle.copyWith(fontSize: 15.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final controller = widget.controller!;
    final onBack = widget.onBack;
    return _surface(
      Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            if (onBack != null)
              _action(
                label: 'Back',
                icon: Icons.arrow_back_rounded,
                size: 24,
                color: AppColors.textPrimary,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onBack();
                },
              )
            else ...[
              const SizedBox(width: 14),
              _searchIcon,
              const SizedBox(width: 10),
            ],
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: _focus,
                autofocus: widget.autofocus,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.search,
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                cursorColor: const Color(0xFF0A84FF),
                maxLines: 1,
                style: const TextStyle(
                  fontFamily: 'SF Pro',
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.2,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: widget.placeholder,
                  hintMaxLines: 1,
                  hintStyle: _hintStyle.copyWith(fontSize: 16),
                ),
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => SpringPop(
                visible: value.text.isNotEmpty,
                child: _action(
                  label: 'Clear search',
                  icon: Icons.close_rounded,
                  size: 22,
                  color: AppColors.textSecondary,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    final onClear = widget.onClear;
                    if (onClear != null) {
                      onClear();
                    } else {
                      controller.clear();
                      widget.onChanged?.call('');
                    }
                    _focus.requestFocus();
                  },
                ),
              ),
            ),
            const SizedBox(width: 2),
          ],
        ),
      ),
    );
  }

  Widget _action({
    required String label,
    required IconData icon,
    required double size,
    required Color color,
    required VoidCallback onTap,
  }) => Semantics(
    label: label,
    button: true,
    onTap: onTap,
    excludeSemantics: true,
    child: PressableScale(
      scale: 0.85,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Icon(icon, size: size, color: color),
      ),
    ),
  );
}
