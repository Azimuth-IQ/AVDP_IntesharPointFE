import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-189: a terminal that stays open all day kept the banners of the morning. It now reads them again by itself, at
/// most once in a quarter of an hour, and only a real difference changes the session.
String _jwt() {
  String b64(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final iat = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256'})}.${b64({'sub': '07700000000', 'iat': iat, 'exp': iat + 7 * 86400})}.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var banners = ['https://x/morning.jpg'];
  var up = true;
  final asked = <String>[];

  ApiClient client() {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      asked.add(o.path);
      if (!up) return h.reject(DioException(requestOptions: o, type: DioExceptionType.connectionError));
      final data = o.path.endsWith('/branding')
          ? {'agentPrimaryColor': '#018C07', 'sliderImagesUrl': banners}
          : {
              'id': 'store-1', 'type': 'STORE', 'meta': {'name': 'محل تجربة'},
              'users': [{'id': 'pos-1', 'phone': '07700000000', 'role': 'USER', 'isPos': true}],
            };
      h.resolve(Response(requestOptions: o, statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data}));
    }));
    return ApiClient(dio);
  }

  test('asked again after a quarter of an hour, not before; the same answer changes nothing', () async {
    SharedPreferences.setMockInitialValues({
      'jwt_token': _jwt(), 'current_entity_id': 'store-1', 'current_entity_type': 'STORE', 'current_phone': '07700000000',
    });
    final c = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(client())]);
    addTearDown(c.dispose);
    List<String> shown() => (c.read(authStateProvider).requireValue as AuthAuthenticated).brand.sliderUrls;
    int brandCalls() => asked.where((p) => p.endsWith('/branding')).length;

    await c.read(authStateProvider.future);
    expect(shown(), ['https://x/morning.jpg']);
    final ctrl = c.read(authStateProvider.notifier);
    final before = brandCalls();

    // HQ takes the banner down. The card list is read every minute; the banners are not.
    banners = [];
    await ctrl.refreshBrandIfOld();
    expect(brandCalls(), before);
    expect(shown(), ['https://x/morning.jpg']);

    // A quarter of an hour later the terminal notices by itself.
    ctrl.brandReadBefore(AuthController.brandMaxAge);
    await ctrl.refreshBrandIfOld();
    expect(brandCalls(), before + 1);
    expect(shown(), isEmpty);

    // Nothing new: the session (and with it the whole screen) is left alone.
    final same = c.read(authStateProvider).requireValue;
    ctrl.brandReadBefore(AuthController.brandMaxAge);
    await ctrl.refreshBrandIfOld();
    expect(identical(c.read(authStateProvider).requireValue, same), isTrue);

    // Without the network what is on screen stays, and the next try waits its quarter of an hour too.
    banners = ['https://x/evening.jpg'];
    up = false;
    ctrl.brandReadBefore(AuthController.brandMaxAge);
    await ctrl.refreshBrandIfOld();
    expect(shown(), isEmpty);
    expect((c.read(authStateProvider).requireValue as AuthAuthenticated).brand.primaryColor, '#018C07');
    final tried = brandCalls();
    await ctrl.refreshBrandIfOld();
    expect(brandCalls(), tried);
  });
}
