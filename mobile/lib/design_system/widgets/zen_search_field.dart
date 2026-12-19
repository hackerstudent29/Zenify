import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
    this.discoveryStyle = false,
    this.transparent = false,
  }) : onActivate = null;

  const ZenSearchField.launcher({
    super.key,
    required VoidCallback this.onActivate,
    this.placeholder = defaultPlaceholder,
    this.discoveryStyle = false,
    this.transparent = false,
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
  /// Opt-in presentation for the discovery tab only.
  final bool discoveryStyle;
  final bool transparent;

  @override
  State<ZenSearchField> createState() => _ZenSearchFieldState();
}

class _ZenSearchFieldState extends State<ZenSearchField> {
  FocusNode? _ownedFocus;

  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  Color get _hintColor => widget.discoveryStyle
      ? const Color(0xFFB9B9BF)
      : const Color(0xFF8E8E93);

  static const _textStyle = TextStyle(
    fontFamily: 'SF Pro',
    fontSize: 17,
    fontWeight: FontWeight.w400,
    letterSpacing: -.1,
    color: Colors.white,
  );

  @override
  void dispose() {
    _ownedFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activate = widget.onActivate;
    final launcher = activate != null;
    final controller = widget.controller;

    final field = Container(
      height: ZenSearchField.height,
      decoration: BoxDecoration(
        color: widget.transparent ? Colors.transparent : const Color(0xFF242426),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            if (launcher && widget.discoveryStyle)
              const SizedBox(width: 15)
            else
            SizedBox(
              width: 46,
              height: 46,
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: widget.onBack != null ? 'Back' : 'Search',
                onPressed: launcher
                    ? activate
                    : widget.onBack ??
                          () {
                            _focus.requestFocus();
                          },
                icon: Icon(
                  widget.onBack != null
                      ? Icons.arrow_back_rounded
                      : CupertinoIcons.search,
                  size: 22,
                  color: widget.onBack != null ? Colors.white : _hintColor,
                ),
              ),
            ),
            if (launcher)
              Expanded(
                child: Text(
                  widget.placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _textStyle.copyWith(color: _hintColor),
                ),
              )
            else ...[
              Expanded(
                child: TextField(
                  controller: controller!,
                  focusNode: _focus,
                  autofocus: widget.autofocus,
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  cursorColor: const Color(0xFF0A84FF),
                  maxLines: 1,
                  style: _textStyle,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: widget.placeholder,
                    hintMaxLines: 1,
                    hintStyle: _textStyle.copyWith(color: _hintColor),
                  ),
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, _) {
                  if (value.text.isEmpty) {
                    return const SizedBox(width: 8);
                  }
                  return SizedBox(
                    width: 46,
                    height: 46,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: 'Clear search',
                      icon: Icon(
                        Icons.close_rounded,
                        size: 22,
                        color: _hintColor,
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        if (widget.onClear != null) {
                          widget.onClear!();
                        } else {
                          controller.clear();
                          widget.onChanged?.call('');
                        }
                        _focus.requestFocus();
                      },
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );

    return launcher
        ? Semantics(
            button: true,
            label: 'Search music',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: activate,
              child: field,
            ),
          )
        : field;
  }
}

class ZenSearchSliver extends StatelessWidget {
  const ZenSearchSliver({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;

  static const double extent = ZenSearchField.height + 12;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _ZenSearchSliverDelegate(
        controller: controller,
        hint: hint,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    );
  }
}

class _ZenSearchSliverDelegate extends SliverPersistentHeaderDelegate {
  const _ZenSearchSliverDelegate({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;

  @override
  double get minExtent => ZenSearchSliver.extent;

  @override
  double get maxExtent => ZenSearchSliver.extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return SizedBox.expand(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
        child: ZenSearchField(
          controller: controller,
          placeholder: hint,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _ZenSearchSliverDelegate oldDelegate) {
    return oldDelegate.controller != controller ||
        oldDelegate.hint != hint ||
        oldDelegate.focusNode != focusNode;
  }
}
