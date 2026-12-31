import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pos_admin/presentation/confirm_operator_reset.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// Both resets take effect immediately on someone who is usually mid-shift, so
/// the answer these return is what gates the call. Asserted on the returned
/// value rather than on the dialog's internals, because the returned value is
/// what the caller actually obeys.
void main() {
  late Object? answer;

  Widget harness(Future<Object?> Function(BuildContext) ask,
      {Locale locale = const Locale('en')}) {
    answer = null;
    return MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        ...AppLocalizations.localizationsDelegates,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () async => answer = await ask(ctx),
            child: const Text('go'),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  // PROD-200 (the client, 31 Dec: «تكون يدويا وليس تلقائي»): the manager types the new code; a random one is a button.
  group('new PIN', () {
    final confirm = find.byKey(const Key('confirm-operator-reset'));
    final field = find.byKey(const ValueKey('new-pin'));
    bool canSave(WidgetTester t) => t.widget<FilledButton>(confirm).onPressed != null;
    String typed(WidgetTester t) => t.widget<TextField>(field).controller!.text;

    testWidgets('nothing happens when dismissed', (tester) async {
      await tester.pumpWidget(harness((c) => askNewPin(c)));
      await open(tester);
      await tester.enterText(field, '4821');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answer, isNull);
    });

    testWidgets('it is the code that was typed, once it has four digits', (tester) async {
      await tester.pumpWidget(harness((c) => askNewPin(c)));
      await open(tester);
      expect(canSave(tester), isFalse, reason: 'empty at first: no code is chosen by itself');
      await tester.enterText(field, '482');
      await tester.pump();
      expect(canSave(tester), isFalse);
      await tester.enterText(field, '0482');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(answer, '0482');
    });

    testWidgets('only digits, only four, and Arabic digits are the same digits', (tester) async {
      await tester.pumpWidget(harness((c) => askNewPin(c), locale: const Locale('ar')));
      await open(tester);
      await tester.enterText(field, '٠٤٨٢');
      await tester.pump();
      expect(typed(tester), '0482');
      expect(canSave(tester), isTrue);
      await tester.enterText(field, '');
      await tester.enterText(field, '12a4567');
      await tester.pump();
      expect(typed(tester), '1245');
    });

    testWidgets('«رمز عشوائي» fills one in, still to be saved', (tester) async {
      await tester.pumpWidget(harness((c) => askNewPin(c), locale: const Locale('ar')));
      await open(tester);
      await tester.tap(find.text('رمز عشوائي'));
      await tester.pump();
      final given = typed(tester);
      expect(RegExp(r'^[0-9]{4}$').hasMatch(given), isTrue, reason: given);
      expect(answer, isNull);
      await tester.tap(find.text('حفظ الرمز'));
      await tester.pumpAndSettle();
      expect(answer, given);
    });

    testWidgets('names the shop and says selling stops', (tester) async {
      await tester
          .pumpWidget(harness((c) => askNewPin(c, posName: 'Al Noor')));
      await open(tester);
      // The admin has to know WHOSE PIN and that someone is now blocked from
      // selling — that is the whole reason for the prompt.
      expect(find.textContaining('Al Noor'), findsOneWidget);
      expect(find.textContaining('cannot sell'), findsOneWidget);
    });
  });

  group('two-factor reset', () {
    testWidgets('refuses by default when dismissed', (tester) async {
      await tester.pumpWidget(harness((c) => confirmResetTotp(c)));
      await open(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });

    testWidgets('warns the enrolment code is shown once', (tester) async {
      await tester.pumpWidget(harness((c) => confirmResetTotp(c)));
      await open(tester);
      // The once-only enrolment code is the part that strands people: miss it
      // and the account needs another reset to get back in.
      expect(find.textContaining('once'), findsOneWidget);
    });

    testWidgets('asks in Arabic under an Arabic locale', (tester) async {
      await tester.pumpWidget(
          harness((c) => confirmResetTotp(c), locale: const Locale('ar')));
      await open(tester);
      expect(find.text('إلغاء'), findsOneWidget);
      expect(find.textContaining('المصادقة الثنائية'), findsWidgets);
    });
  });
}
