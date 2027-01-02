import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart' show westernDigits;

/// Asks for the operator's six-digit authenticator code before an irreversible
/// delete, and explains what is about to disappear.
///
/// One implementation on purpose: the hierarchy delete and the clear-out sheet
/// both use it, and a second copy is how one of them ends up without the prompt.
/// Returns the six digits, or null when the operator backs out.
Future<String?> showConfirmCodeDialog(
  BuildContext context, {
  required String title,
  required String warning,
  /// Overrides the confirm button's wording. Defaults to "Delete" because that is
  /// what this prompt guards most often; a restore is not a deletion and must not
  /// say so.
  String? confirmLabel,
  /// Restores are not destructive, so they do not get the alarm colouring.
  bool destructive = true,
  // PROD-073 (F13): false keeps the dialog on the page's own navigator, so leaving the page (the side menu, the
  // browser's back) takes the dialog with it. On the root it stayed over the next pages.
  bool useRootNavigator = true,

  /// PROD-212: whose app shows the code, when it isn't the signed-in user's own.
  String? from,
}) {
  final isAr = Localizations.localeOf(context).languageCode == 'ar';
  final controller = TextEditingController();
  final formKey = GlobalKey<FormState>();
  // «That code isn't right» stands for nine seconds: without this it was still there after the next try had worked.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();

  return showDialog<String>(
    useRootNavigator: useRootNavigator,
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        icon: Icon(Icons.gpp_maybe_outlined,
            color: destructive ? cs.error : cs.primary),
        title: Text(title),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(warning, style: Theme.of(ctx).textTheme.bodyMedium),
              const SizedBox(height: IntesharSpacing.lg),
              TextFormField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                // An Arabic keyboard types ١٢٣, and an authenticator app shows «123 456».
                inputFormatters: [
                  TextInputFormatter.withFunction((_, v) {
                    final digits = westernDigits(v.text).replaceAll(RegExp(r'[^0-9]'), '');
                    return digits == v.text
                        ? v
                        : TextEditingValue(text: digits, selection: TextSelection.collapsed(offset: digits.length));
                  }),
                ],
                decoration: InputDecoration(
                  labelText: isAr ? 'رمز المصادقة' : 'Authentication code',
                  helperText: from ?? (isAr
                      ? 'من تطبيق المصادقة الخاص بك'
                      : 'From your authenticator app'),
                  helperMaxLines: 2,
                  counterText: '',
                ),
                validator: (v) {
                  final t = v ?? '';
                  if (t.isEmpty) {
                    return isAr ? 'أدخل الرمز' : 'Enter the code';
                  }
                  if (t.length != 6) {
                    return isAr ? 'الرمز 6 أرقام' : 'The code is 6 digits';
                  }
                  return null;
                },
                onFieldSubmitted: (_) {
                  if (formKey.currentState?.validate() ?? false) {
                    Navigator.pop(ctx, controller.text);
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: destructive ? cs.error : cs.primary),
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(ctx, controller.text);
              }
            },
            child: Text(confirmLabel ?? (isAr ? 'حذف' : 'Delete')),
          ),
        ],
      );
    },
  );
}
