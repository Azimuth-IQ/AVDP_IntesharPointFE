import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pricing/domain/agent_price_matrix.dart';
import 'package:inteshar/features/pricing/presentation/pricing_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-041 on the page: a Main Agent exports one sheet with a column per sub-agent, edits it and uploads it
/// back. The preview counts the changes per agent; each agent's prices are saved on their own; a price under the
/// Asiacell / Zain floor is never sent and ends in an error alert that names it.
Map<String, dynamic> _row(String sku, {num? own, required num inherited, bool floored = false}) => {
      'sku': sku,
      'name': 'name $sku',
      'companyName': floored ? 'اسياسيل' : 'سوني',
      'officialPrice': 5000,
      'agentPrice': own,
      'effectivePrice': own ?? inherited,
      'parentPrice': inherited,
      'priceFloor': floored,
    };

class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  final setBulkBodies = <Map<String, dynamic>>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'status': 200, 'message': 'ok', 'data': data},
      );

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.pricingCatalog) {
      return _ok(path, {
        'rows': switch (params?['entityId']) {
          's1' => [_row('ASIA-5', own: 5100, inherited: 5050, floored: true), _row('PS-100', own: 110000, inherited: 100000)],
          's2' => [_row('ASIA-5', inherited: 5050, floored: true), _row('PS-100', own: 105000, inherited: 100000)],
          _ => [_row('ASIA-5', own: 5050, inherited: 5000, floored: true), _row('PS-100', own: 100000, inherited: 95000)],
        },
      });
    }
    if (path == Endpoints.entityChildren) {
      return _ok(path, {
        'items': [
          {'id': 's1', 'name': 'البطاقة الخضراء', 'type': 'AGENT2'},
          {'id': 's2', 'name': 'جذور اسيا', 'type': 'AGENT2'},
        ],
        'hasMore': false,
      });
    }
    throw UnsupportedError('_FakeApi: unexpected GET $path');
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    if (path == Endpoints.pricingUnlock) return _ok(path, {'required': true, 'minutes': 15});
    if (path == Endpoints.pricingLock) return _ok(path, true);
    if (path == Endpoints.pricingSetBulk) {
      final body = Map<String, dynamic>.from(data as Map);
      setBulkBodies.add(body);
      return _ok(path, {for (final id in body['entityIds'] as List) id as String: (body['prices'] as List).length});
    }
    throw UnsupportedError('_FakeApi: unexpected POST $path');
  }
}

/// Hands the page a file to upload, and keeps what the page saves.
class _FakePicker extends FilePicker {
  Uint8List? toUpload;
  Uint8List? saved;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([PlatformFile(name: 'prices.xlsx', size: toUpload!.length, bytes: toUpload)]);

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saved = bytes;
    return fileName;
  }
}

class _StubAuth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'me', meta: const EntityMeta(name: 'الانتشار'), type: EntityType.AGENT1),
        role: UserRole.ADMIN,
        effectiveCapabilities: {Capability.MANAGE_PRICING},
      );
}

Future<_FakeApi> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      authStateProvider.overrideWith(_StubAuth.new),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: PricingPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  // PROD-026: a main agent opens pricing with its authenticator code.
  await tester.enterText(find.byType(TextFormField), '123456');
  await tester.tap(find.widgetWithText(FilledButton, 'Open prices'));
  await tester.pumpAndSettle();
  return api;
}

String _text(Sheet s, int col, int row) =>
    s.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row)).value?.toString() ?? '';

void main() {
  late _FakePicker picker;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    picker = _FakePicker();
    FilePicker.platform = picker;
  });

  testWidgets('«Export all» saves one sheet with a column per sub-agent', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('pricing-export-all')));
    await tester.pumpAndSettle();

    final sheet = Excel.decodeBytes(picker.saved!).tables['Prices']!;
    expect(_text(sheet, 3, 0), 'البطاقة الخضراء');
    expect(_text(sheet, 4, 0), 'جذور اسيا');
    expect(_text(sheet, 3, 1), 's1');
    expect(_text(sheet, 4, 1), 's2');
    expect(_text(sheet, 3, 2), '5100', reason: 'its own price');
    expect(_text(sheet, 4, 2), '5050', reason: 'what it inherits');
  });

  testWidgets('PROD-058: a main agent\'s sheet shows ITS current price, not HQ\'s official, headed with its name',
      (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('pricing-export-all')));
    await tester.pumpAndSettle();

    final sheet = Excel.decodeBytes(picker.saved!).tables['Prices']!;
    expect(_text(sheet, 2, 0), contains('الانتشار'), reason: 'the column is named for the account');
    final row = {for (var y = 2; y < 4; y++) _text(sheet, 0, y): _text(sheet, 2, y)};
    expect(row['ASIA-5'], '5050', reason: 'its own price (official is 5000)');
    expect(row['PS-100'], '100000');
  });

  testWidgets('the sheet comes back: a preview per agent, one save per agent, an error alert for the floor',
      (tester) async {
    final api = await _open(tester);
    await tester.tap(find.byKey(const ValueKey('pricing-export-all')));
    await tester.pumpAndSettle();

    // The operator edits three cells.
    final book = Excel.decodeBytes(picker.saved!);
    final s = book.tables['Prices']!;
    void set(int col, int row, int v) =>
        s.updateCell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row), IntCellValue(v));
    set(3, 2, 5300); // البطاقة الخضراء ASIA-5: 5,100 → 5,300
    set(4, 2, 4900); // جذور اسيا ASIA-5 under its floor (5,050): never sent
    set(4, 3, 107000); // جذور اسيا PS-100: 105,000 → 107,000
    picker.toUpload = Uint8List.fromList(book.encode()!);
    expect(parseAgentPriceMatrix(picker.toUpload!), isNotNull);

    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('matrix-preview'));
    expect(preview, findsOneWidget);
    expect(find.descendant(of: preview, matching: find.text('البطاقة الخضراء')), findsOneWidget);
    expect(find.descendant(of: preview, matching: find.text('جذور اسيا')), findsOneWidget);
    expect(find.descendant(of: preview, matching: find.textContaining('lowest allowed 5,050')), findsOneWidget);
    expect(api.setBulkBodies, isEmpty, reason: 'nothing is saved before Apply');

    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();

    expect(api.setBulkBodies.map((b) => '${b['entityIds']} ${b['prices']}'), [
      '[s1] [{sku: ASIA-5, governorate: , price: 5300}]',
      '[s2] [{sku: PS-100, governorate: , price: 107000}]',
    ]);
    expect(api.setBulkBodies.every((b) => b['source'] == 'SHEET'), isTrue, reason: 'logged as an Excel sheet');

    final alert = find.byKey(const ValueKey('matrix-floor-alert'));
    expect(alert, findsOneWidget, reason: 'what was NOT saved, as an error alert');
    expect(find.descendant(of: alert, matching: find.textContaining('جذور اسيا · name ASIA-5')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await tester.pumpAndSettle();
    expect(alert, findsNothing);
  });

  testWidgets('an ordinary one-account sheet still goes the old way', (tester) async {
    await _open(tester);
    final book = Excel.createExcel();
    final s = book['Sheet1'];
    s.appendRow([TextCellValue('sku'), TextCellValue('name'), TextCellValue('governorate'), TextCellValue('official'),
        TextCellValue('price')]);
    s.appendRow([TextCellValue('PS-100'), TextCellValue('x'), TextCellValue(''), IntCellValue(100000),
        IntCellValue(101000)]);
    picker.toUpload = Uint8List.fromList(book.encode()!);

    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('matrix-preview')), findsNothing);
    expect(find.text('Apply to my account'), findsOneWidget, reason: 'the one-account dialog');
  });
}
