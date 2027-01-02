import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/inventory/presentation/batch_add_page.dart';
import 'package:inteshar/shared/widgets/multi_select.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-212 (the client, 2 Jan: «المرز مال الotp مالتي بالنسبة للتصيدر والسحب والحذف فقط الايقاف ميحتاج»): on the uploads
/// "Export TXT", "Withdraw" and "Delete" ask for the code of the HQ user who locked them, whoever is signed in; "Pause"
/// doesn't. The server decides (`Prod212BatchLockIntegrationTest`); here: what the page asks, sends and shows.
class _Server extends FakeServer {
  _Server({this.lock = const {'on': false, 'mine': false, 'ending': ''}, this.onLock, this.refuse})
      : super(data: {
          Endpoints.companyReadAll: (_) => const [],
          Endpoints.definitionReadAll: (_) => const [],
          Endpoints.productBatches: (_) => [
                for (final n in [1, 2, 3])
                  {
                    'id': 'b$n', 'sku': 'ZAIN-5000', 'productName': 'Zain $n', 'ownerId': 'a1', 'ownerName': 'الانتشار',
                    'totalCount': 5, 'availableCount': 5, 'createdAt': '2027-01-0$n 01:00:00',
                  },
              ],
        });

  Map<String, Object?> lock;

  /// What the lock is after a write to it.
  final Map<String, Object?> Function(Map<String, dynamic> body)? onLock;

  /// The answer to an export, a withdraw or a delete; null = it goes through.
  Object? Function(_Server server)? refuse;
  final asked = <String>[]; // the three requests, as «withdraw b1 123456»

  Object? _locked(String what, Map<String, dynamic>? params) {
    asked.add([what, params?['batchId'], params?['totp']].nonNulls.join(' '));
    final no = refuse?.call(this);
    if (no != null) throw no;
    return null;
  }

  Response<dynamic> _ok(Object? data) => Response(
      requestOptions: RequestOptions(), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async =>
      path == Endpoints.productBatchLock ? _ok(lock) : super.get(path, params: params);

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    if (path == Endpoints.productBatchWithdraw) {
      _locked('withdraw', params);
      return _ok({'reclaimed': 5, 'used': 0});
    }
    if (path == Endpoints.productBatchLock) {
      final body = (data as Map).cast<String, dynamic>();
      posted.add((path: path, body: body));
      return _ok(lock = onLock!(body));
    }
    return super.post(path, data: data, params: params);
  }

  @override
  Future<Response<dynamic>> delete(String path, {Map<String, dynamic>? params, dynamic data}) async {
    _locked('delete', params);
    return _ok(null);
  }

  @override
  Future<Uint8List> getBytes(String path, {Map<String, dynamic>? params}) async {
    _locked('export', params);
    return Uint8List.fromList(utf8.encode('S-1'));
  }
}

const _mine = {'on': true, 'mine': true, 'ending': '7978'};
const _theirs = {'on': true, 'mine': false, 'ending': '7978'};

Future<void> _batches(WidgetTester t, _Server server, {String lang = 'en', FakeSession Function()? session, double width = 360}) async {
  await open(t, server, const BatchAddPage(), lang: lang, session: session, width: width);
  // Without "Upload cards" the page is this list, without tabs.
  final tab = find.text(lang == 'ar' ? 'الدفعات' : 'Batches');
  if (tab.evaluate().isNotEmpty) await tap(t, tab.first);
}

/// A button of the first upload in the list.
Finder _button(String label) => find.text(label).first;

Finder get _field => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
Finder _inDialog(String text) => find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

Future<void> _type(WidgetTester t, String code, String button) async {
  await t.enterText(_field, code);
  await tap(t, _inDialog(button));
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('nobody locked them: the buttons work as before, and a full user can lock', (t) async {
    final server = _Server();
    await _batches(t, server);
    expect(find.textContaining("aren't locked", findRichText: true), findsOneWidget);
    expect(find.text('Lock with my code'), findsOneWidget);

    await tap(t, _button('Withdraw'));
    expect(_field, findsNothing); // the usual question, without a code
    await confirm(t);
    await tap(t, _button('Delete'));
    await confirm(t);
    expect(server.asked, ['withdraw b3', 'delete b3']);
  });

  testWidgets('locking: with the own code, and the line says so', (t) async {
    final server = _Server(onLock: (b) => b['on'] == true ? _mine : const {'on': false, 'mine': false, 'ending': ''});
    await _batches(t, server);
    await tap(t, find.text('Lock with my code'));
    expect(_inDialog('From your authenticator app'), findsOneWidget);
    await _type(t, '123456', 'Lock');
    expect(server.posted.single, sent(Endpoints.productBatchLock, {'on': true, 'totp': '123456'}));
    expect(find.textContaining('are locked with your code', findRichText: true), findsOneWidget);
    expect(find.text('Lock with my code'), findsNothing);

    await tap(t, find.text('Remove lock'));
    await _type(t, '654321', 'Remove lock');
    expect(server.posted.last, sent(Endpoints.productBatchLock, {'on': false, 'totp': '654321'}));
    expect(find.textContaining("aren't locked", findRichText: true), findsOneWidget);
  });

  testWidgets('a refused lock leaves the line as it is and says why', (t) async {
    final server = _Server(onLock: (_) => throw ApiException('لا يوجد تطبيق مصادقة على حسابك بعد · Your account has no authenticator app yet', 400));
    await _batches(t, server);
    await tap(t, find.text('Lock with my code'));
    await _type(t, '123456', 'Lock');
    expect(find.text('Your account has no authenticator app yet'), findsOneWidget);
    expect(find.text('Lock with my code'), findsOneWidget);
  });

  testWidgets('locked by somebody else: one window with the question and the code, and it says whose', (t) async {
    final server = _Server(lock: _theirs);
    await _batches(t, server);
    expect(find.textContaining('are locked with the code of the user whose number ends in 7978', findRichText: true), findsOneWidget);
    expect(find.text('Remove lock'), findsNothing); // only that user can
    expect(find.text('Lock with my code'), findsNothing);

    for (final (button, yes, words) in [
      ('Export TXT', 'Export', 'The list of the unused vouchers in this batch.'),
      ('Withdraw', 'Withdraw', 'All UNUSED vouchers in this batch will be reclaimed to HQ. Used vouchers cannot be recovered.'),
      ('Delete', 'Delete', 'All vouchers in this batch will be permanently deleted. This cannot be undone.'),
    ]) {
      await tap(t, _button(button));
      expect(_inDialog(words), findsOneWidget);
      expect(_inDialog('From the authenticator app of the user whose number ends in 7978'), findsOneWidget);
      await _type(t, '123456', yes);
      expect(find.byType(AlertDialog), findsNothing);
    }
    // The export's file goes to the computer's own save window, which a test doesn't have; the request went out.
    expect(server.asked, ['export b3 123456', 'withdraw b3 123456', 'delete b3 123456']);
  });

  testWidgets('"Pause" never asks', (t) async {
    final server = _Server(lock: _theirs);
    await _batches(t, server);
    await tap(t, _button('Pause'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(server.posted.map((p) => p.path), [Endpoints.productBatchPause]);
  });

  testWidgets('backing out sends nothing, and a short code is refused on the spot', (t) async {
    final server = _Server(lock: _mine);
    await _batches(t, server);
    await tap(t, _button('Withdraw'));
    await _type(t, '123', 'Withdraw');
    expect(_inDialog('The code is 6 digits'), findsOneWidget);
    await tap(t, _inDialog('Cancel'));
    expect(server.asked, isEmpty);
  });

  testWidgets('digits from an Arabic keyboard, and a code pasted with its space', (t) async {
    final server = _Server(lock: _mine);
    await _batches(t, server, lang: 'ar');
    for (final typed in ['١٢٣٤٥٦', '123 456', '۱۲۳۴۵۶']) {
      await tap(t, _button('سحب'));
      await _type(t, typed, 'سحب');
    }
    expect(server.asked, List.filled(3, 'withdraw b3 123456'));
  });

  testWidgets('a refusal is shown in the page\'s language, and the lock is read again', (t) async {
    final server = _Server(lock: _theirs, refuse: (_) => ApiException('الرمز غير صحيح (المحاولات المتبقية: 3) · That code isn\'t right (tries left: 3)', 403));
    await _batches(t, server, lang: 'ar');
    await tap(t, _button('حذف'));
    server.lock = _mine;
    await _type(t, '111111', 'حذف');
    expect(find.text('الرمز غير صحيح (المحاولات المتبقية: 3)'), findsOneWidget);
    expect(find.textContaining('مقفلة برمزك', findRichText: true), findsOneWidget);

    await tap(t, _button('حذف'));
    expect(find.text('الرمز غير صحيح (المحاولات المتبقية: 3)'), findsNothing, reason: 'the next try starts without it');
  });

  testWidgets('locked since this page was read: the server asks, the next press has the field', (t) async {
    final server = _Server(refuse: (s) {
      if (s.lock['on'] == true) return null;
      s.lock = _theirs;
      return ApiException('يحتاج رمز تطبيق المصادقة للمستخدم المنتهي رقمه بـ 7978 · This needs the authenticator code of the user whose number ends in 7978', 403);
    });
    await _batches(t, server);
    await tap(t, _button('Withdraw'));
    await confirm(t);
    expect(find.text('This needs the authenticator code of the user whose number ends in 7978'), findsOneWidget);
    await tap(t, _button('Withdraw'));
    await _type(t, '123456', 'Withdraw');
    expect(server.asked, ['withdraw b3', 'withdraw b3 123456']);
  });

  group('several uploads', () {
    Future<void> withdrawAll(WidgetTester t, {required String code}) async {
      await tap(t, find.byTooltip('Select several'));
      await tap(t, find.byKey(const Key('selection-select-all')));
      await tap(t, find.descendant(of: find.byType(SelectionBar), matching: find.text('Withdraw')));
      expect(_inDialog('Withdraw 3 batches?'), findsOneWidget);
      await _type(t, code, 'Withdraw');
    }

    testWidgets('one code for all of them', (t) async {
      final server = _Server(lock: _mine);
      await _batches(t, server);
      await withdrawAll(t, code: '123456');
      expect(server.asked, ['withdraw b3 123456', 'withdraw b2 123456', 'withdraw b1 123456']);
    });

    testWidgets('a wrong code costs one try, not three, and all stay selected', (t) async {
      final server = _Server(lock: _mine, refuse: (_) => ApiException('الرمز غير صحيح (المحاولات المتبقية: 3) · That code isn\'t right (tries left: 3)', 403));
      await _batches(t, server);
      await withdrawAll(t, code: '111111');
      expect(server.asked, ['withdraw b3 111111']);
      expect(find.text('3 selected'), findsOneWidget);
      expect(find.textContaining("That code isn't right (tries left: 3)"), findsOneWidget);
    });
  });

  testWidgets('a user with some sections only: no lock to press, and a word about it only once there is one', (t) async {
    FakeSession limited() => FakeSession(lines: const ['hq.batch', 'hq.batch.export'], only: const {Capability.MANAGE_CATALOG});
    await _batches(t, _Server(), session: limited);
    expect(find.textContaining('locked', findRichText: true), findsNothing);
    expect(find.text('Lock with my code'), findsNothing);

    await _batches(t, _Server(lock: _theirs), session: limited);
    expect(find.textContaining('are locked with the code of the user', findRichText: true), findsOneWidget);

    // Without the buttons there is nothing to say.
    FakeSession looks() => FakeSession(lines: const ['hq.batch'], only: const {Capability.MANAGE_CATALOG});
    await _batches(t, _Server(lock: _theirs), session: looks);
    expect(find.textContaining('locked', findRichText: true), findsNothing);
  });

  testWidgets('the line fits a small phone and a computer, in both languages', (t) async {
    for (final lang in ['ar', 'en']) {
      for (final width in [320.0, 360.0, 1280.0]) {
        for (final lock in [_mine, _theirs, const {'on': false, 'mine': false, 'ending': ''}]) {
          await _batches(t, _Server(lock: lock), lang: lang, width: width);
          expect(t.takeException(), isNull, reason: '$lang $width $lock');
        }
      }
    }
  });

  group('a file the server refuses', () {
    Future<Object> refused(Map<String, Object?> body) async {
      SharedPreferences.setMockInitialValues({'base_url': 'https://x'});
      final app = ProviderContainer();
      addTearDown(app.dispose);
      app.read(dioProvider).httpClientAdapter = _Host(ResponseBody.fromString(jsonEncode(body), 403,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]}));
      try {
        await app.read(apiClientProvider).getBytes(Endpoints.productBatchExport, params: const {'batchId': 'b1'});
      } catch (e) {
        return e;
      }
      fail('it went through');
    }

    test('its words reach the page although a file was asked for', () async {
      final e = ApiException.from(await refused({'status': 403, 'message': 'الرمز غير صحيح · That code isn\'t right', 'data': null}))!;
      expect([e.statusCode, e.message], [403, 'الرمز غير صحيح · That code isn\'t right']);
    });
  });
}

class _Host implements HttpClientAdapter {
  _Host(this.answer);
  final ResponseBody answer;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async => answer;

  @override
  void close({bool force = false}) {}
}
