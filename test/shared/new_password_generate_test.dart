import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/auth/password_rule.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/new_password_field.dart';

/// PROD-046: «توليد كلمة مرور» on the forms where a manager sets someone else's password (a POS, a user).
void main() {
  group('the generator', () {
    test('always meets every point of the rule, 8 characters (PROD-200), no look-alikes', () {
      final r = Random(46);
      for (var i = 0; i < 500; i++) {
        final pw = PasswordRule.generate(random: r);
        expect(pw.length, 8);
        expect(PasswordRule.isStrong(pw), isTrue, reason: pw);
        expect(RegExp(r'[Il1O0o]').hasMatch(pw), isFalse, reason: pw);
      }
      expect(PasswordRule.generate(length: 3).length, PasswordRule.minLength, reason: 'never below the minimum');
    });

    test('is not the same twice', () {
      expect(PasswordRule.generate(), isNot(PasswordRule.generate()));
    });
  });

  Future<TextEditingController> pump(WidgetTester tester, {required bool allowGenerate}) async {
    final c = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: NewPasswordField(controller: c, label: 'كلمة المرور', allowGenerate: allowGenerate),
        ),
      ),
    ));
    return c;
  }

  testWidgets('«توليد» fills a strong password and shows it once, with Copy; typing hides it', (tester) async {
    final c = await pump(tester, allowGenerate: true);
    await tester.tap(find.byKey(const ValueKey('password-generate')));
    await tester.pump();
    expect(PasswordRule.isStrong(c.text), isTrue);
    expect(find.byKey(const ValueKey('password-generated')), findsOneWidget);
    expect(find.text(c.text), findsWidgets, reason: 'shown in clear to hand to the shop');
    expect(find.byIcon(Icons.copy), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Typed#123');
    await tester.pump();
    expect(find.byKey(const ValueKey('password-generated')), findsNothing, reason: 'no longer the value');
  });

  testWidgets('a person choosing their own password gets no «توليد»', (tester) async {
    await pump(tester, allowGenerate: false);
    expect(find.byKey(const ValueKey('password-generate')), findsNothing);
  });
}
