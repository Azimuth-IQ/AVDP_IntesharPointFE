import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/reports/data/reports_repository.dart';

/// PROD-053 (client, 1 Dec): a Main Agent's «الأسعار» and «مفصل» reports failed with «قُفلت الأسعار … أدخل رمز
/// المصادقة», because they read the pricing page's catalog, which PROD-026 locks behind the code (and locks again
/// when the pricing page is left). The reports now read their own endpoint, with no code; an older server falls back.
class _FakeApi extends ApiClient {
  _FakeApi({this.oldServer = false}) : super(Dio());

  final bool oldServer;
  final calls = <String>[];
  final params = <Map<String, dynamic>?>[];

  Never _refuse(String path, int status, String message) => throw DioException(
        requestOptions: RequestOptions(path: path),
        error: ApiException(message, status),
        response: Response(requestOptions: RequestOptions(path: path), statusCode: status),
      );

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    calls.add(path);
    this.params.add(params);
    if (path == Endpoints.reportsPrices) {
      if (oldServer) _refuse(path, 404, 'Not Found');
      return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {
        'status': 200,
        'message': 'Prices',
        'data': {
          'inventoryWorth': 500000,
          'rows': [
            {'sku': 'ASIA-5', 'name': 'اسيا 5,000', 'officialPrice': 5000, 'effectivePrice': 5000, 'available': 100},
          ],
        },
      });
    }
    if (path == Endpoints.pricingCatalog) {
      return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {
        'status': 200,
        'message': 'Pricing Catalog',
        'data': {'rows': []},
      });
    }
    throw UnsupportedError('unexpected GET $path');
  }
}

void main() {
  test('the reports read the prices from their own endpoint, never the locked pricing catalog', () async {
    final api = _FakeApi();
    final catalog = await ReportsRepository(api).priceCatalog(entityId: 'p1');
    expect(api.calls, [Endpoints.reportsPrices]);
    expect(api.params.single, {'entityId': 'p1'});
    expect(catalog.rows.single.sku, 'ASIA-5');
    expect(catalog.inventoryWorth, 500000);
  });

  test('a server from before (no /api/reports/prices) falls back to the old call', () async {
    final api = _FakeApi(oldServer: true);
    await ReportsRepository(api).priceCatalog(entityId: 'p1');
    expect(api.calls, [Endpoints.reportsPrices, Endpoints.pricingCatalog]);
  });
}
