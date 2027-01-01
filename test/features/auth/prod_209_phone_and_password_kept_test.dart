import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/locale/locale_controller.dart';
import 'package:inteshar/core/storage/password_vault.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/auth/presentation/login_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-209: an iPhone keeps the phone number and the password and gives both back.
///
/// Whether Safari asks is only seen in an iPhone (simulated, iOS 26.5, 1 Jan 2027). What was measured there and stands
/// here: it asks when the pair is handed over once the sign-in is complete; it forgets a pair that was handed over before
/// something else was typed (the six digits); it fills both only when both fields have a size.
class _Auth extends AuthController {
  _Auth(this.answers);
  final List<LoginOutcome> answers;
  @override
  Future<AuthState> build() async => AuthUnauthenticated();
  @override
  Future<LoginOutcome> login(String phone, String password, {String? totp, bool takeOver = false}) async =>
      answers.removeAt(0);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PasswordVault.supportedOverride = false; // the website
  });
  tearDown(() => PasswordVault.supportedOverride = null);

  Future<void> open(WidgetTester tester, List<LoginOutcome> answers) async {
    tester.view.physicalSize = const Size(402, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [authStateProvider.overrideWith(() => _Auth(answers))],
      child: const MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: appSupportedLocales,
        home: LoginPage(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Finder phone() => find.byType(TextFormField).at(0);
  Finder password() => find.byType(TextFormField).at(1);

  /// What was handed to the browser so far: true = "keep it", false = "forget it".
  List<Object?> handed(WidgetTester tester) => [
        for (final c in tester.testTextInput.log)
          if (c.method == 'TextInput.finishAutofillContext') c.arguments,
      ];

  /// How the field that is being typed in was described to the browser.
  Map<String, dynamic> described(WidgetTester tester) =>
      ((tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient').arguments as List)[1] as Map)
          .cast<String, dynamic>();

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(phone(), '07700000001');
    await tester.enterText(password(), 'Made-up-1');
    await tester.tap(find.byType(BrandCTAButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> sixDigits(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('phone and password are one pair, each with its name', (tester) async {
    await open(tester, []);
    await tester.tap(phone());
    await tester.pump();
    final fields = [
      for (final f in described(tester)['fields'] as List) ((f as Map)['autofill'] as Map)['hints'],
    ];
    expect(fields, [
      [AutofillHints.username, AutofillHints.telephoneNumber],
      [AutofillHints.password],
    ]);
  });

  testWidgets('a shop (no six digits): handed over when signed in', (tester) async {
    await open(tester, [const LoginDone()]);
    await signIn(tester);
    expect(handed(tester), [true]);
  });

  testWidgets('with six digits: not before they were right', (tester) async {
    await open(tester, [const LoginNeedsCode(null), const LoginFailed('wrong', 401), const LoginDone()]);
    await signIn(tester);
    expect(find.text('Verify'), findsOneWidget, reason: 'the second step is there');
    expect(handed(tester), isEmpty, reason: 'an iPhone forgets it while the digits are typed');
    await sixDigits(tester);
    expect(handed(tester), isEmpty, reason: 'the digits were wrong');
    await sixDigits(tester);
    expect(handed(tester), [true]);
  });

  testWidgets('the first time, with the picture to scan: the same', (tester) async {
    await open(tester, [const LoginEnroll('otpauth://totp/x?secret=ABC', 'ABC', null), const LoginDone()]);
    await signIn(tester);
    expect(find.text('Confirm & bind'), findsOneWidget);
    expect(handed(tester), isEmpty);
    await sixDigits(tester);
    expect(handed(tester), [true]);
  });

  testWidgets('the six digits are nothing to keep or to suggest', (tester) async {
    await open(tester, [const LoginNeedsCode(null)]);
    await signIn(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(described(tester)['autofill'], isNull);
    expect(described(tester)['fields'], isNull);
  });

  testWidgets('back from the six digits: what was typed is forgotten', (tester) async {
    await open(tester, [const LoginNeedsCode(null)]);
    await signIn(tester);
    await tester.tap(find.text('Back'));
    await tester.pump();
    expect(handed(tester), [false], reason: 'another account may come now');
    expect(phone(), findsOneWidget);
  });

  testWidgets('a wrong password is not handed over', (tester) async {
    await open(tester, [const LoginFailed('wrong', 401)]);
    await signIn(tester);
    expect(handed(tester), isEmpty);
  });

  testWidgets('a new password has to be chosen: its two fields are no pair with the phone number', (tester) async {
    await open(tester, [const LoginNeedsPasswordChange()]);
    await signIn(tester);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.tap(fields.first);
    await tester.pump();
    expect(described(tester)['fields'], isNull, reason: 'one field at a time, as before');
  });

  group('the start file', () {
    final start = File('web/flutter_bootstrap.js').readAsStringSync();

    test('gives the field that is not typed in a size, in an iPhone only, and no tap reaches it', () {
      expect(start, contains('@supports (-webkit-touch-callout: none)'));
      expect(start, contains('flt-text-editing-host form > input[autocomplete]:not(.flt-text-editing)'));
      expect(start, contains('width: 60px !important; height: 20px !important; pointer-events: none;'));
      expect(start.trimRight(), endsWith('_flutter.loader.load();'), reason: 'the site still starts after it');
    });

    // The engine must still build the form this way, or the rule does nothing.
    test("the engine still names its parts that way and still hides the other field", () {
      final root = Platform.environment['FLUTTER_ROOT'];
      final sdk = '$root/bin/cache/flutter_web_sdk/lib/_engine/engine';
      if (root == null || !File('$sdk/text_editing/text_editing.dart').existsSync()) {
        return markTestSkipped("Flutter's website engine is not on this computer");
      }
      final editing = File('$sdk/text_editing/text_editing.dart').readAsStringSync();
      expect(editing, contains("textEditingClass = 'flt-text-editing'"));
      expect(editing, contains("..width = '0'"));
      expect(editing, contains('element.autocomplete = autofillHint'));
      expect(File('$sdk/view_embedder/dom_manager.dart').readAsStringSync(), contains("'flt-text-editing-host'"));
    });
  });
}
