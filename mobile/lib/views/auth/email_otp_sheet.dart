import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth_ui.dart';

/// Six visual cells backed by one genuine editable field. This keeps platform
/// autofill, hardware keyboard editing, paste and accessibility intact.
class AuthOtpInput extends StatefulWidget {
  const AuthOtpInput({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  State<AuthOtpInput> createState() => _AuthOtpInputState();
}

class _AuthOtpInputState extends State<AuthOtpInput> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([widget.controller, _focusNode]),
      builder: (context, _) {
        final code = widget.controller.text;
        final selected = widget.controller.selection.baseOffset;
        final active = (selected < 0 ? code.length : selected)
            .clamp(0, 5).toInt();
        return Stack(
          children: [
            ExcludeSemantics(
              child: IgnorePointer(
                child: Row(
                  children: List.generate(6, (index) {
                    final focused = _focusNode.hasFocus && index == active;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: index == 5 ? 0 : 8),
                        child: AnimatedContainer(
                          duration: reduceMotion
                              ? Duration.zero : const Duration(milliseconds: 150),
                          height: 56,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AuthPalette.field,
                            borderRadius: BorderRadius.circular(19),
                            border: Border.all(
                              color: focused ? AuthPalette.link : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            index < code.length ? code[index] : '·',
                            style: AuthPalette.button.copyWith(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: index < code.length
                                  ? AuthPalette.text : AuthPalette.muted,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
            Positioned.fill(
              child: Semantics(
                label: 'Six-digit verification code',
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focusNode,
                  enabled: widget.enabled,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  textAlign: TextAlign.center,
                  textAlignVertical: TextAlignVertical.center,
                  maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  autocorrect: false,
                  enableSuggestions: false,
                  showCursor: false,
                  cursorColor: Colors.transparent,
                  style: const TextStyle(color: Colors.transparent, fontSize: 20),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    counterText: '',
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onTap: () {
                    // The visual cells display a continuous code rather than
                    // six independently selectable text fields.
                    widget.controller.selection = TextSelection.collapsed(
                      offset: widget.controller.text.length,
                    );
                  },
                  onChanged: widget.onChanged,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
