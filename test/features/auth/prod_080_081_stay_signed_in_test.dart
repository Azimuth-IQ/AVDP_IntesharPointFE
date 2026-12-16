import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/auth/jwt_expiry.dart';
import 'package:inteshar/core/auth/session_renewal.dart';
import 'package:inteshar/core/storage/password_vault.dart';
import 'package:inteshar/core/storage/session_storage.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-080 / PROD-081 (9 Dec): shops were sent back to the sign-in page — a network blip when the app opened
/// wiped the session, a session lasted only 24 hours, and a wrong current password on «تغيير كلمة السر» signed
/// the shop out. Now the session survives a blip, renews itself while used (7-day sessions on the server), and
/// the installed app can keep the password (encrypted) so signing back in is one tap.
String _jwt({required DateTime issued, Duration life = const Duration(days: 7)}) {
  String b64(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final iat = issued.millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256'})}.${b64({'sub': '07700000000', 'iat': iat, 'exp': iat + life.inSeconds})}.sig';
}

const _me = {
  'id': 'store-1',
  'type': 'STORE',
  'meta': {'name': 'محل تجربة'},
  'users': [
    {'id': 'pos-1', 'phone': '07700000000', 'role': 'USER', 'isPos': true},
  ],
};

/// An API client whose every call fails like the network does (no answer), or with [status] when given.
ApiClient _failingApi({int? status}) {
  final dio = Dio();
  dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
    h.reject(DioException(
      requestOptions: o,
      type: status == null ? DioExceptionType.connectionError : DioExceptionType.badResponse,
      response: status == null ? null : Response(requestOptions: o, statusCode: status),
      error: ApiException('fail', status),
    ));
  }));
  return ApiClient(dio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PROD-081 a network blip on opening keeps the session', () {
    Future<AuthState> open({int? status, bool cached = true}) async {
      SharedPreferences.setMockInitialValues({
        'jwt_token': _jwt(issued: DateTime.now()),
        'current_entity_id': 'store-1',
        'current_entity_type': 'STORE',
        'current_phone': '07700000000',
        if (cached) 'last_me_v1': jsonEncode(_me),
      });
      final c = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(_failingApi(status: status))]);
      addTearDown(c.dispose);
      return c.read(authStateProvider.future);
    }

    test('no network → opens signed in from the account as last read', () async {
      final s = await open();
      expect(s, isA<AuthAuthenticated>());
      expect((s as AuthAuthenticated).isPosUser, isTrue);
      expect(await sessionStorage.getToken(), isNotNull, reason: 'the session is kept');
    });

    test('no network and nothing saved yet → sign-in page, but the session is NOT wiped', () async {
      final s = await open(cached: false);
      expect(s, isA<AuthUnauthenticated>());
      expect(await sessionStorage.getToken(), isNotNull, reason: 'the next opening tries again');
    });

    test('a server error (5xx) is not a sign-out either', () async {
      expect(await open(status: 503), isA<AuthAuthenticated>());
    });

    test('the server refusing the session (4xx) still ends it', () async {
      final s = await open(status: 403);
      expect(s, isA<AuthUnauthenticated>());
      expect(await sessionStorage.getToken(), isNull);
      expect(await sessionStorage.getLastMe(), isNull, reason: 'the saved account goes with the session');
    });
  });

  group('PROD-081 the session renews itself while used', () {
    setUp(SessionRenewal.reset);

    test('the token\'s issue time is read', () {
      final t = DateTime.utc(2026, 12, 9, 10);
      expect(jwtIssuedAt(_jwt(issued: t)), t);
      expect(jwtIssuedAt('not-a-jwt'), isNull);
    });

    test('renewed once it is 20 minutes old, not before (PROD-106: sessions end after 2 hours unused)', () {
      final t = DateTime.utc(2026, 12, 9, 10);
      final token = _jwt(issued: t);
      expect(SessionRenewal.due(token, now: t.add(const Duration(minutes: 19))), isFalse);
      expect(SessionRenewal.due(token, now: t.add(const Duration(minutes: 20))), isTrue);
    });

    test('the fresh token replaces the old one; no second try within minutes', () async {
      final t = DateTime.utc(2026, 12, 9, 10);
      final old = _jwt(issued: t);
      SharedPreferences.setMockInitialValues({'jwt_token': old});
      var calls = 0;
      await SessionRenewal.maybeRenew(old, () async {
        calls++;
        return 'fresh';
      }, now: t.add(const Duration(hours: 7)));
      expect(await sessionStorage.getToken(), 'fresh');
      await SessionRenewal.maybeRenew(old, () async {
        calls++;
        return 'again';
      }, now: t.add(const Duration(hours: 7, minutes: 2)));
      expect(calls, 1);
    });

    test('a sign-out or new sign-in meanwhile wins over the renewal', () async {
      final t = DateTime.utc(2026, 12, 9, 10);
      final old = _jwt(issued: t);
      SharedPreferences.setMockInitialValues({'jwt_token': 'someone-else'});
      await SessionRenewal.maybeRenew(old, () async => 'fresh', now: t.add(const Duration(hours: 7)));
      expect(await sessionStorage.getToken(), 'someone-else');
    });

    test('a failed renewal changes nothing', () async {
      final t = DateTime.utc(2026, 12, 9, 10);
      final old = _jwt(issued: t);
      SharedPreferences.setMockInitialValues({'jwt_token': old});
      await SessionRenewal.maybeRenew(old, () async => throw Exception('offline'), now: t.add(const Duration(hours: 7)));
      expect(await sessionStorage.getToken(), old);
    });
  });

  group('PROD-081 a wrong current password no longer signs the shop out', () {
    test('the public sign-in calls never carry the session', () {
      const base = 'https://inteshar.azimuth-iraq.com';
      expect(isPublicAuthCall('$base/api/auth/login'), isTrue);
      expect(isPublicAuthCall('$base/api/auth/change-password'), isTrue);
      expect(isPublicAuthCall('$base/api/auth/forgot-password'), isTrue);
      expect(isPublicAuthCall('$base/api/auth/verify-pin'), isFalse);
      expect(isPublicAuthCall('$base/api/auth/renew'), isFalse);
      expect(isPublicAuthCall('$base/api/auth/logout'), isFalse);
    });
  });

  group('PROD-080 remember the phone and the password', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      PasswordVault.supportedOverride = true;
    });
    tearDown(() => PasswordVault.supportedOverride = null);

    test('kept for its own phone only', () async {
      await PasswordVault.save('07700000000', 'Abc12345!');
      expect(await PasswordVault.passwordFor('07700000000'), 'Abc12345!');
      expect(await PasswordVault.passwordFor('07800000000'), isNull);
    });

    test('forgotten', () async {
      await PasswordVault.save('07700000000', 'Abc12345!');
      await PasswordVault.forget();
      expect(await PasswordVault.passwordFor('07700000000'), isNull);
    });

    test('nothing is kept where it is not supported (the website)', () async {
      PasswordVault.supportedOverride = false;
      await PasswordVault.save('07700000000', 'Abc12345!');
      PasswordVault.supportedOverride = true;
      expect(await PasswordVault.passwordFor('07700000000'), isNull);
    });

    test('never in plain storage; kept across sign-out; forgotten on password change and a refused sign-in', () {
      final vault = File('lib/core/storage/password_vault.dart').readAsStringSync();
      expect(vault, contains('encryptedSharedPreferences: true'));
      expect(vault, isNot(contains('SharedPreferences.getInstance')));
      final controller = File('lib/features/auth/application/auth_controller.dart').readAsStringSync();
      expect(controller, isNot(contains('PasswordVault.forget()')), reason: 'sign-out keeps it (Ammar, 10 Dec)');
      final repo = File('lib/features/auth/data/auth_repository.dart').readAsStringSync();
      expect(repo, contains('PasswordVault.forget()'), reason: 'password changed');
      final page = File('lib/features/auth/presentation/login_page.dart').readAsStringSync();
      expect(page, contains('PasswordVault.save(phone, _passCtrl.text)'));
      expect(page, contains('outcome.statusCode == 401 || outcome.statusCode == 403'));
      expect(page, contains('AutofillGroup'), reason: 'the browser can save the pair on the website');
      expect(page, contains('TextInput.finishAutofillContext()'));
      expect(page, contains('تذكّر رقم الهاتف وكلمة السر'));
    });
  });
}
