import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/session_renewal.dart';
import 'package:inteshar/core/locale/locale_controller.dart';
import 'package:inteshar/core/storage/password_vault.dart';
import 'package:inteshar/features/auth/presentation/login_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-106 (16 Dec; agreed with the client 12–13 Dec): a session ends after 2 hours unused. The app renews every
/// 20 minutes while it is used and tells the server so; «تذكّر رقم الهاتف وكلمة السر» starts ticked in the
/// installed app, so signing back in after the 2 hours is one tap, never a forgotten password.
class _Recorder implements HttpClientAdapter {
  final seen = <String, Map<String, dynamic>>{};

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    seen[o.uri.path] = Map.of(o.headers);
    return ResponseBody.fromString('{"status":200,"message":"ok","data":{}}', 200,
        headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PROD-106 the app renews often and says so', () {
    test('renewal comes every 20 minutes — well inside the 2 hours', () {
      expect(SessionRenewal.every, const Duration(minutes: 20));
      expect(SessionRenewal.every < const Duration(hours: 1), isTrue);
    });

    test('every call carries X-Session-Idle: 1, the sign-in included', () async {
      SharedPreferences.setMockInitialValues({'jwt_token': 'header.payload.sig'});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final dio = c.read(dioProvider);
      final host = _Recorder();
      dio.httpClientAdapter = host;
      await dio.get<dynamic>('https://inteshar.azimuth-iraq.com/api/entity/me');
      await dio.post<dynamic>('https://inteshar.azimuth-iraq.com/api/auth/login', data: {});
      expect(host.seen['/api/entity/me']![SessionRenewal.header], '1');
      expect(host.seen['/api/auth/login']![SessionRenewal.header], '1');
    });
  });

  group('PROD-106 «تذكّر» starts ticked in the installed app', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(() => PasswordVault.supportedOverride = null);

    Future<bool> remembered(WidgetTester tester) async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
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
      return tester.widget<Checkbox>(find.byType(Checkbox)).value ?? false;
    }

    testWidgets('the shop app: ticked on a fresh install', (tester) async {
      PasswordVault.supportedOverride = true;
      expect(await remembered(tester), isTrue);
    });

    testWidgets('the website: not ticked (a shared computer must not keep a password)', (tester) async {
      PasswordVault.supportedOverride = false;
      expect(await remembered(tester), isFalse);
    });
  });
}
