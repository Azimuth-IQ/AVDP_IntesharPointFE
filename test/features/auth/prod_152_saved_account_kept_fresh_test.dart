import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/storage/session_storage.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-152 (23 Dec 2026): the shop-location screen came back after the location was confirmed.
///
/// The app opens from its saved copy of the account when the network is down at start-up (PROD-081). That copy
/// was written only at sign-in and at start-up, so a shop that confirmed its location after signing in kept a copy
/// without it — and the next start without the network showed the location screen again (4 shops on 22–23 Dec).
/// Now every re-read of the account renews the saved copy, the re-read right after the confirm included.
String _jwt() {
  String b64(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final iat = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256'})}.${b64({'sub': '07700000000', 'iat': iat, 'exp': iat + 7 * 86400})}.sig';
}

const _confirmedAt = '2026-12-23T05:40:14Z';

Map<String, dynamic> _me({bool located = false}) => {
      'id': 'store-1',
      'type': 'STORE',
      'meta': {'name': 'محل تجربة'},
      if (located)
        'profile': {'confirmedLatitude': 33.3152, 'confirmedLongitude': 44.3661, 'locationConfirmedAt': _confirmedAt},
      'users': [
        {'id': 'pos-1', 'phone': '07700000000', 'role': 'USER', 'isPos': true},
      ],
    };

/// The network as a switch: off → every call fails like no network; on → `/api/entity/me` answers [me].
class _Network {
  bool up = false;
  Map<String, dynamic> me = _me();

  ApiClient client() {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      if (up && o.path.endsWith('/api/entity/me')) {
        h.resolve(Response(requestOptions: o, statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': me}));
        return;
      }
      h.reject(DioException(
        requestOptions: o,
        type: DioExceptionType.connectionError,
        error: ApiException('no network', null),
      ));
    }));
    return ApiClient(dio);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'jwt_token': _jwt(),
      'current_entity_id': 'store-1',
      'current_entity_type': 'STORE',
      'current_phone': '07700000000',
      // The copy saved at sign-in — before the shop confirmed its location.
      'last_me_v1': jsonEncode(_me()),
    });
  });

  ProviderContainer appWith(_Network net) {
    final c = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(net.client())]);
    addTearDown(c.dispose);
    return c;
  }

  String? locationOf(AuthState? s) => s is AuthAuthenticated ? s.entity.profile?.locationConfirmedAt : null;

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('the re-read after the confirm renews the saved copy: a restart without the network keeps the location',
      () async {
    // Opened without the network, from the sign-in copy: no location → the location screen.
    final net = _Network();
    final app = appWith(net);
    expect(locationOf(await app.read(authStateProvider.future)), isNull);

    // The network comes back, the shop confirms its location, and the app re-reads the account.
    net
      ..up = true
      ..me = _me(located: true);
    await app.read(authStateProvider.notifier).refresh();
    await settle();
    expect(locationOf(app.read(authStateProvider).valueOrNull), _confirmedAt);

    final saved = await sessionStorage.getLastMe();
    expect((saved?['profile'] as Map?)?['locationConfirmedAt'], _confirmedAt);

    // The app restarts and the network is down again: it opens from the renewed copy.
    final restarted = appWith(_Network());
    expect(locationOf(await restarted.read(authStateProvider.future)), _confirmedAt,
        reason: 'before PROD-152 the sign-in copy came back, and the location screen with it');
  });

  test('a re-read that fails keeps the session and the saved copy as they were', () async {
    final app = appWith(_Network());
    await app.read(authStateProvider.future);

    await app.read(authStateProvider.notifier).refresh();
    await settle();

    expect(app.read(authStateProvider).valueOrNull, isA<AuthAuthenticated>());
    expect(await sessionStorage.getLastMe(), equals(_me()));
  });
}
