import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart' show westernDigits;

/// A field for the shop's PIN: digits only (an Arabic keyboard's too), dots until the eye is pressed.
class PosPinField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? error;
  final IconData icon;
  final int maxLength;
  final bool autofocus;

  /// The keyboard's last key. Null = it goes on to the next field.
  final VoidCallback? onDone;

  const PosPinField({
    super.key,
    required this.controller,
    required this.label,
    this.error,
    this.icon = Icons.pin_outlined,
    this.maxLength = kPosPinLength,
    this.autofocus = false,
    this.onDone,
  });

  @override
  State<PosPinField> createState() => _PosPinFieldState();
}

class _PosPinFieldState extends State<PosPinField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      obscureText: _hidden,
      autofillHints: null, // a phone must not take the PIN for the account's password
      keyboardType: TextInputType.number,
      inputFormatters: [
        TextInputFormatter.withFunction((_, v) => v.copyWith(text: westernDigits(v.text))),
        FilteringTextInputFormatter.digitsOnly,
      ],
      maxLength: widget.maxLength,
      textInputAction: widget.onDone == null ? TextInputAction.next : TextInputAction.done,
      onSubmitted: (_) => widget.onDone?.call(),
      style: IntesharType.mono(18, color: Theme.of(context).colorScheme.onSurface, letterSpacing: 8),
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.error,
        errorMaxLines: 3,
        counterText: '',
        prefixIcon: Icon(widget.icon, size: 18),
        suffixIcon: IconButton(
          // UX-150: an icon-only control that toggles whether a secret is on screen has to say which way it will go.
          tooltip: _hidden ? (ar ? 'إظهار الرمز' : 'Show PIN') : (ar ? 'إخفاء الرمز' : 'Hide PIN'),
          icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
      ),
    );
  }
}
