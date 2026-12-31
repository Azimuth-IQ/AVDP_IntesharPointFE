import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart' show westernDigits;

/// Confirmations for the operator-credential resets, in ONE place because the
/// same two actions are offered from two screens (the shop admin page and the
/// store view) and a confirmation added to only one of them is the bug this
/// file exists to prevent.
///
/// Both resets take effect the instant they are confirmed and land on someone
/// who is usually mid-shift, so each prompt says what stops working and how the
/// operator gets back in — the recovery is the part the admin has to act on.
///
/// PROD-200 (the client, 31 Dec: «إعادة تعيين الرمز لنقطة البيع تكون يدويا وليس تلقائي»): the manager types the shop's
/// new code; a random one is a button. Returns its four digits, or null when the manager backed out.
Future<String?> askNewPin(BuildContext context, {String? posName}) =>
    showDialog<String>(context: context, builder: (_) => _NewPinDialog(posName: posName));

class _NewPinDialog extends StatefulWidget {
  final String? posName;
  const _NewPinDialog({this.posName});

  @override
  State<_NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<_NewPinDialog> {
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  bool get _complete => _pin.text.length == 4;

  void _save() {
    if (_complete) Navigator.pop(context, _pin.text);
  }

  void _random() => setState(() => _pin.text = '${Random.secure().nextInt(10000)}'.padLeft(4, '0'));

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final cs = Theme.of(context).colorScheme;
    final name = widget.posName;
    return AlertDialog(
      icon: Icon(Icons.password_outlined, color: cs.primary),
      title: Text(ar ? 'رمز جديد لنقطة البيع' : 'New PIN for the shop'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(ar
              ? 'سيتوقف رمز الدخول الحالي فوراً${name == null ? '' : ' لـ $name'}، '
                  'ولن يتمكن الكاشير من البيع حتى تُبلغه بالرمز الجديد.'
              : 'The current PIN stops working immediately${name == null ? '' : ' for $name'}, '
                  'and the cashier cannot sell until you read them the new one.'),
          const SizedBox(height: IntesharSpacing.lg),
          TextField(
            key: const ValueKey('new-pin'),
            controller: _pin,
            autofocus: true,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: IntesharType.codec(size: 32, w: FontWeight.w900, letterSpacing: 8),
            decoration: InputDecoration(labelText: ar ? 'الرمز (4 أرقام)' : 'PIN (4 digits)'),
            inputFormatters: [
              TextInputFormatter.withFunction((_, v) => v.copyWith(text: westernDigits(v.text))),
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: IntesharSpacing.xs),
          TextButton.icon(
            key: const ValueKey('new-pin-random'),
            onPressed: _random,
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: Text(ar ? 'رمز عشوائي' : 'Random PIN'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(ar ? 'إلغاء' : 'Cancel')),
        FilledButton(
          key: const Key('confirm-operator-reset'),
          onPressed: _complete ? _save : null,
          child: Text(ar ? 'حفظ الرمز' : 'Save PIN'),
        ),
      ],
    );
  }
}

/// Returns true when the manager confirmed.
Future<bool> confirmResetTotp(BuildContext context, {String? posName}) async {
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  return _ask(
    context,
    icon: Icons.shield_outlined,
    title: ar ? 'إعادة تعيين المصادقة الثنائية؟' : 'Reset two-factor?',
    body: ar
        ? 'سيفقد${posName == null ? '' : ' $posName'} إمكانية الدخول حتى يسجّل '
            'تطبيق المصادقة من جديد. يظهر رمز التسجيل مرة واحدة فقط عند دخوله التالي.'
        : '${posName ?? 'They'} cannot sign in until they enrol an authenticator '
            'app again. The enrolment code is shown once, on their next sign-in.',
    confirm: ar ? 'إعادة التعيين' : 'Reset',
  );
}

Future<bool> _ask(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String body,
  required String confirm,
}) async {
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        icon: Icon(icon, color: cs.primary),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-operator-reset'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirm),
          ),
        ],
      );
    },
  );
  return ok == true;
}
