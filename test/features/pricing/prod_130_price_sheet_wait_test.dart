import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pricing/presentation/pricing_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-130 (Ammar, 19 Dec): «رفعت أكسل للكل، 45 وكيل … طلعت مشكلة في الاتصال» — the page gave up on the price sheet after
/// 15 seconds while the server went on and finished it. The server now applies a sheet in bulk (seconds); the page
/// also waits for this one call, and when the answer is still late it says the prices are being applied, not that
/// the connection is broken.
class _Capture implements HttpClientAdapter {
  final seen = <String, Duration?>{};

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen[options.path.substring(options.path.indexOf('/api/'))] = options.receiveTimeout;
    return ResponseBody.fromString(jsonEncode({'status': 200, 'message': 'ok', 'data': {}}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the price sheet is waited for 3 minutes; an ordinary call keeps the usual 15 seconds', () async {
    SharedPreferences.setMockInitialValues({});
    final adapter = _Capture();
    final dio = Dio(BaseOptions(receiveTimeout: const Duration(seconds: 15)))..httpClientAdapter = adapter;
    final api = ApiClient(dio);

    await api.post(Endpoints.pricingSetBulk, data: {'prices': []});
    await api.post(Endpoints.balanceGrant, data: {'destId': 'x', 'amount': 1});

    expect(adapter.seen[Endpoints.pricingSetBulk], const Duration(minutes: 3));
    expect(adapter.seen[Endpoints.balanceGrant], const Duration(seconds: 15));
    // PROD-171: the other two wait for Al-Rabiaa through our server, which itself gives up after 23 seconds.
    expect(ApiClient.patientPosts.keys, [Endpoints.pricingSetBulk, Endpoints.liveActivation, Endpoints.liveActivationReceiver],
        reason: 'patience is for these calls only');
  });

  group('an answer that is late is not «مشكلة في الاتصال»', () {
    DioException err(DioExceptionType type, {int? status}) => DioException(
          requestOptions: RequestOptions(path: Endpoints.pricingSetBulk),
          type: type,
          response: status == null
              ? null
              : Response(requestOptions: RequestOptions(path: Endpoints.pricingSetBulk), statusCode: status),
        );

    test('the request went out and no answer came in time: the prices are still being applied', () {
      expect(sheetAnswerIsLate(err(DioExceptionType.receiveTimeout)), isTrue);
      expect(sheetAnswerIsLate(err(DioExceptionType.sendTimeout)), isTrue);
    });

    test('everything else keeps its own message', () {
      expect(sheetAnswerIsLate(err(DioExceptionType.connectionError)), isFalse, reason: 'really no connection');
      expect(sheetAnswerIsLate(err(DioExceptionType.connectionTimeout)), isFalse, reason: 'the request never left');
      expect(sheetAnswerIsLate(err(DioExceptionType.badResponse, status: 423)), isFalse, reason: 'prices are locked');
      expect(sheetAnswerIsLate(err(DioExceptionType.badResponse, status: 400)), isFalse);
      expect(sheetAnswerIsLate(Exception('x')), isFalse);
      expect(sheetAnswerIsLate(null), isFalse);
    });
  });
}
