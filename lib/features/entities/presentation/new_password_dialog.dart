import 'package:flutter/material.dart';
import 'package:inteshar/shared/widgets/new_password_field.dart';

/// Asks for a new password for the user with this [phone]. PROD-008: the strong rule with its checklist; «حفظ» leaves the
/// window only once every point is met. Null = cancelled.
Future<String?> askNewPassword(BuildContext context, String phone) {
  final typed = TextEditingController();
  final form = GlobalKey<FormState>();
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ar ? 'كلمة مرور جديدة لـ $phone' : 'New password for $phone'),
      content: Form(
        key: form,
        child: NewPasswordField(
          allowGenerate: true,
          controller: typed,
          autofocus: true,
          label: ar ? 'كلمة المرور' : 'Password',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ar ? 'إلغاء' : 'Cancel')),
        FilledButton(
          onPressed: () {
            if (form.currentState?.validate() ?? false) Navigator.pop(ctx, typed.text.trim());
          },
          child: Text(ar ? 'حفظ' : 'Save'),
        ),
      ],
    ),
  );
}
