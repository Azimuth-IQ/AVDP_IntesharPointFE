import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/reports/data/reports_repository.dart';
import 'package:inteshar/features/reports/domain/report_rows.dart';
import 'package:inteshar/features/reports/presentation/reports_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-045: the uploaded-cards report lists every upload with its date and time.
class _FakeApi extends ApiClient {
  _FakeApi({this.oldServer = false}) : super(Dio());

  /// A server from before PROD-045: no per-upload list.
  final bool oldServer;
  final calls = <String>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'status': 200, 'message': 'ok', 'data': data},
      );

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    calls.add(path);
    if (path == Endpoints.reportsUploadBatches) {
      if (oldServer) {
        // Thrown the way the real app sees it: a DioException wrapping the ApiException.
        final opts = RequestOptions(path: path);
        throw DioException(
          requestOptions: opts,
          response: Response(requestOptions: opts, statusCode: 404),
          error: const ApiException('Not Found', 404),
        );
      }
      return _ok(path, [
        {'batchId': 'b2', 'at': '2026-11-30T09:15:00Z', 'agentName': 'تجريبي', 'companyName': 'Asiacell',
         'category': 'آسيا 5000', 'sku': 'ASIA5', 'governorate': 'BAGHDAD', 'count': 100},
        {'batchId': 'b1', 'at': 1795941600.5, 'agentName': 'الانتشار', 'companyName': 'Zain',
         'category': 'زين 10000', 'sku': 'ZAIN10', 'governorate': null, 'count': 40},
      ]);
    }
    if (path == Endpoints.reportsUploads) {
      return _ok(path, [
        {'agentName': 'تجريبي', 'companyName': 'Asiacell', 'category': 'آسيا 5000', 'governorate': 'BAGHDAD', 'count': 140},
      ]);
    }
    throw UnsupportedError('unexpected GET $path');
  }
}

void main() {
  group('rows', () {
    test('an upload carries its id, date and time; a summed row has none', () {
      final up = UploadsRow.fromJson({'batchId': 'b1', 'at': '2026-11-30T09:15:00Z', 'count': 5});
      expect(up.batchId, 'b1');
      expect(up.at!.toUtc(), DateTime.utc(2026, 11, 30, 9, 15));
      final epoch = UploadsRow.fromJson({'at': 1795941600.5});
      expect(epoch.at!.toUtc().millisecondsSinceEpoch, 1795941600500);
      final summed = UploadsRow.fromJson({'agentName': 'x', 'count': 3});
      expect(summed.at, isNull);
    });
  });

  group('date and time', () {
    test('shown in Baghdad time, whatever zone the device is in — the day rolls over at Baghdad midnight', () {
      final late = UploadsRow.fromJson({'at': '2026-11-30T21:30:00Z'}).at; // 00:30 on 1 Dec in Baghdad
      expect(uploadDate(late), '2026-12-01');
      expect(uploadTime(late), '00:30');
      expect(uploadDate(DateTime.utc(2026, 11, 30, 7, 15)), '2026-11-30');
      expect(uploadTime(DateTime.utc(2026, 11, 30, 7, 15)), '10:15');
      expect(uploadDate(null), '');
      expect(uploadTime(null), '');
    });

    test('the Excel sheet has the date and the time as two columns; the counts stay numbers', () {
      final rows = [
        UploadsRow.fromJson({'batchId': 'b2', 'at': '2026-11-30T09:15:00Z', 'agentName': 'تجريبي',
          'companyName': 'Asiacell', 'category': 'آسيا 5000', 'governorate': 'BAGHDAD', 'count': 100}),
      ];
      final sheet = uploadsSheet(rows,
          date: 'التاريخ', time: 'الوقت (بغداد)', mainAgent: 'الوكيل', governorate: 'المحافظة',
          company: 'الشركة', category: 'الفئة', cards: 'العدد', gov: (g) => g == 'BAGHDAD' ? 'بغداد' : g);
      expect(sheet.headers, ['التاريخ', 'الوقت (بغداد)', 'الوكيل', 'المحافظة', 'الشركة', 'الفئة', 'العدد']);
      expect(sheet.rows.single, ['2026-11-30', '12:15', 'تجريبي', 'بغداد', 'Asiacell', 'آسيا 5000', 100]);
      expect(sheet.rows.single.last, isA<int>(), reason: 'sums in Excel');
    });

    test('a server from before (sums, no time) leaves the two columns out rather than leave them blank', () {
      final sheet = uploadsSheet([UploadsRow.fromJson({'agentName': 'x', 'count': 3})],
          date: 'D', time: 'T', mainAgent: 'A', governorate: 'G', company: 'C', category: 'K', cards: 'N', gov: (g) => g);
      expect(sheet.headers, ['A', 'G', 'C', 'K', 'N']);
    });
  });

  group('repository', () {
    test('reads one row per upload, newest first as the server sends them', () async {
      final api = _FakeApi();
      final rows = await ReportsRepository(api).uploads(from: '2026-11-01', to: '2026-11-30');
      expect(api.calls, [Endpoints.reportsUploadBatches]);
      expect(rows.map((r) => r.batchId), ['b2', 'b1']);
      expect(rows.first.at, isNotNull);
      expect(rows.last.governorate, '', reason: 'a region-free upload');
    });

    test('a server from before (no per-upload list) still answers with the sums', () async {
      final api = _FakeApi(oldServer: true);
      final rows = await ReportsRepository(api).uploads();
      expect(api.calls, [Endpoints.reportsUploadBatches, Endpoints.reportsUploads]);
      expect(rows.single.count, 140);
      expect(rows.single.at, isNull);
    });
  });

  group('table', () {
    testWidgets('each upload shows its date and time, and the total counts uploads', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildBrandThemes().light,
        locale: const Locale('ar'),
        localizationsDelegates: const [
          ...AppLocalizations.localizationsDelegates,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ReportsPreviewPage(),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Uploaded'));
      await tester.pumpAndSettle();

      expect(find.text('التاريخ'), findsOneWidget, reason: 'the date column');
      expect(find.text('الوقت (بغداد)'), findsOneWidget, reason: 'the time column, in Baghdad time');
      expect(find.text('2026-11-30'), findsOneWidget);
      expect(find.text('10:15'), findsOneWidget);
      expect(find.text('2026-11-29'), findsOneWidget);
      expect(find.text('18:40'), findsOneWidget);
      expect(find.text('عمليات الرفع'), findsOneWidget, reason: 'the total counts uploads, not categories');
      expect(find.text('6,200'), findsOneWidget, reason: 'total cards 5,000 + 1,200');
    });
  });
}
