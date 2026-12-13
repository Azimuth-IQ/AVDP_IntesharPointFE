import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-105 (13 Dec): every forced update signed every shop out. The update download went through the API client,
/// which put the session token on it; Google Cloud Storage (production's file host) answers any token it does not
/// know with 401, and the app read that 401 as "the session is over". After installing, the cashier met the
/// sign-in page and had to type a password many no longer knew — four wrong tries lock the account for 30 minutes.
const _base = 'https://inteshar.azimuth-iraq.com';
const _apk = '$_base/media/app-releases/0b1c/inteshar-226.apk';

/// Answers like production: Cloud Storage refuses a request that carries any Authorization header.
class _ProdLikeAdapter implements HttpClientAdapter {
  final seen = <String, Map<String, dynamic>>{};

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    seen[o.uri.path] = Map.of(o.headers);
    final json = {Headers.contentTypeHeader: ['application/json']};
    if (o.uri.path.startsWith('/media/')) {
      return o.headers.containsKey('Authorization')
          ? ResponseBody.fromString('{"error":"Invalid Credentials"}', 401, headers: json)
          : ResponseBody.fromString('apk-bytes', 200);
    }
    if (o.uri.path == '/api/entity/expired') return ResponseBody.fromString('{"data":"TOKEN_EXPIRED"}', 401, headers: json);
    return ResponseBody.fromString('{"status":200,"message":"ok","data":{}}', 200, headers: json);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PROD-105 which calls carry the session', () {
    test('the app\'s own API calls do', () {
      expect(carriesSession('$_base/api/entity/me'), isTrue);
      expect(carriesSession('$_base/api/auth/renew'), isTrue);
      expect(carriesSession('http://10.0.2.2:8080/api/inventory/product/sellable'), isTrue);
    });

    test('files (the update download, pictures) and the public sign-in calls do not', () {
      expect(carriesSession(_apk), isFalse);
      expect(carriesSession('$_base/media/products/x.png'), isFalse);
      expect(carriesSession('$_base/media/api/x.png'), isFalse);
      expect(carriesSession('$_base/api/auth/login'), isFalse);
      expect(carriesSession('$_base/api/auth/change-password'), isFalse);
    });
  });

  group('PROD-105 the update download keeps the shop signed in', () {
    late ProviderContainer c;
    late Dio dio;
    late _ProdLikeAdapter host;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'jwt_token': 'header.payload.sig',
        'current_entity_id': 'store-1',
        'current_entity_type': 'STORE',
        'current_phone': '07700000000',
      });
      c = ProviderContainer();
      dio = c.read(dioProvider);
      host = _ProdLikeAdapter();
      dio.httpClientAdapter = host;
    });
    tearDown(() => c.dispose());

    test('the download is sent without the token, so the file host serves it and the session stays', () async {
      final r = await dio.get<String>(_apk);
      expect(r.statusCode, 200);
      expect(host.seen['/media/app-releases/0b1c/inteshar-226.apk']!.containsKey('Authorization'), isFalse);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('jwt_token'), 'header.payload.sig');
      expect(p.getString('current_entity_id'), 'store-1');
    });

    test('API calls still carry it', () async {
      await dio.get<dynamic>('$_base/api/entity/me');
      expect(host.seen['/api/entity/me']!['Authorization'], 'Bearer header.payload.sig');
    });

    test('the server refusing the session on an API call still ends it', () async {
      await expectLater(dio.get<dynamic>('$_base/api/entity/expired'), throwsA(isA<DioException>()));
      final p = await SharedPreferences.getInstance();
      expect(p.getString('jwt_token'), isNull);
    });
  });
}
