import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pos_admin/domain/pos_export.dart';
import 'package:inteshar/features/pos_admin/domain/shop_details.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-200 (the client, 31 Dec), the shops page: a shop's details can be copied, its code is typed by hand, «المندوب»
/// may be filled in, and the lists show how many POS points each sub-agent has left.
class _Call {
  final String path;
  final Map<String, dynamic> params;
  final dynamic data;
  _Call(this.path, this.params, this.data);
}

class _FakeApi extends ApiClient {
  _FakeApi({required this.shops, required this.own, this.free, this.subs = const [], this.setPin, this.where = const {}})
      : super(Dio());
  final List<Map<String, dynamic>> shops;
  final int own;
  final Map<String, int>? free; // null = the server doesn't know the question
  final List<Map<String, dynamic>> subs;
  final String? setPin;
  final Map<String, List<String>> where; // PROD-203: account id → its governorates
  final posted = <_Call>[];
  final asked = <String>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    asked.add('$path ${params?['entityId'] ?? params?['parentId'] ?? ''}'.trim());
    if (path == '/api/pos-quota') {
      final id = params?['entityId'] as String? ?? 'me';
      final left = id == 'me' ? own : (free?[id] ?? 0);
      return _ok(path, {'entityId': id, 'tier': 'AGENT1', 'total': left + 2, 'used': 2, 'available': left});
    }
    if (path == '/api/pos-quota/children') {
      final f = free;
      if (f == null) throw const ApiException('Not found', 404);
      return _ok(path, [for (final e in f.entries) {'entityId': e.key, 'available': e.value, 'governorates': where[e.key]}]);
    }
    if (path == '/api/entity/children') return _ok(path, {'items': subs, 'hasMore': false});
    if (path == '/api/pos-users/list/page') return _ok(path, {'items': shops, 'hasMore': false});
    return _ok(path, {'items': [], 'hasMore': false});
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    posted.add(_Call(path, params ?? const {}, data));
    if (path == '/api/balance/bulk') return _ok(path, {for (final s in shops) s['id'] as String: 100000});
    if (path.endsWith('/reset-pin')) return _ok(path, setPin ?? (data as Map)['pin']);
    return _ok(path, null);
  }

  _Call call(String path) => posted.singleWhere((c) => c.path == path);
}

class _Auth extends AuthController {
  final bool locked;
  final EntityType type;
  final List<String> governorates;
  _Auth(this.locked, {this.type = EntityType.AGENT1, this.governorates = const []});
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(
            id: 'me',
            meta: EntityMeta(name: 'الانتشار', subPosManagementLocked: locked, governorates: governorates),
            type: type),
        role: UserRole.ADMIN,
        effectiveCapabilities: const {Capability.MANAGE_POS},
      );
}

Map<String, dynamic> _shop({String representative = '', List<String> governorates = const ['BAGHDAD']}) => {
      'id': 's1',
      'meta': {'name': 'متجر النور', 'governorates': governorates},
      'profile': {'ownerName': 'علي حسن كاظم', 'address': 'الكرادة', if (representative.isNotEmpty) 'representative': representative},
      'type': 'STORE',
      'parent': 'me',
      'users': [
        {'id': 'u1', 'phone': '07701234567', 'password': 'hash-that-must-not-travel', 'role': 'USER', 'isPos': true},
      ],
    };

final _subs = [
  {'id': 'hazim', 'type': 'AGENT2', 'name': 'حازم', 'active': true},
  {'id': 'nihad', 'type': 'AGENT2', 'name': 'نهاد', 'active': true},
];

Future<_FakeApi> _open(WidgetTester tester, _FakeApi api,
    {bool locked = false,
    String lang = 'ar',
    EntityType type = EntityType.AGENT1,
    List<String> governorates = const [],
    Widget page = const PosAdminPage()}) async {
  tester.view.physicalSize = const Size(1200, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      authStateProvider.overrideWith(() => _Auth(locked, type: type, governorates: governorates)),
    ],
    child: MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? Scaffold(body: page) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

/// What the page put on the clipboard.
List<String> _clipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}

final _belongsTo = find.byKey(const ValueKey('onboard-belongs-to'));
final _add = find.ancestor(
    of: find.text('إضافة نقطة بيع'), matching: find.byWidgetPredicate((w) => w is FilledButton));
bool _enabled(WidgetTester t, Finder f) => t.widget<ButtonStyleButton>(f).onPressed != null;

/// Types [pin] as the shop's new code and saves it. The row's button keeps turning until the shown code is closed.
Future<void> _newPin(WidgetTester tester, String pin) async {
  await tester.tap(find.text('إعادة تعيين الرمز'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('new-pin')), pin);
  await tester.pump();
  await tester.tap(find.text('حفظ الرمز'));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

final _governorates = find.widgetWithText(DropdownButtonFormField<String>, 'المحافظة');
final _governorate = find.byKey(const ValueKey('shop-governorate')); // the one it is, with nothing to choose
Finder _in(Finder field, String text) => find.descendant(of: field, matching: find.text(text));

/// What the open list of governorates offers.
Future<List<String>> _offered(WidgetTester tester) async {
  final items = tester.widget<DropdownButton<String>>(
      find.descendant(of: _governorates, matching: find.byType(DropdownButton<String>))).items!;
  return [for (final i in items) i.value!];
}

Future<void> _fill(WidgetTester tester, {String? representative, String? governorate = 'بغداد'}) async {
  Finder field(String label) => find.widgetWithText(TextFormField, label);
  await tester.enterText(field('الهاتف (الدخول)'), '07709999999');
  await tester.enterText(field('كلمة المرور'), 'Secret1!');
  await tester.enterText(field('اسم نقطة البيع'), 'متجر جديد');
  await tester.enterText(field('اسم المالك الثلاثي'), 'مالك المتجر');
  if (representative != null) await tester.enterText(field('المندوب (اختياري)'), representative);
  if (governorate != null) {
    await tester.tap(_governorates);
    await tester.pumpAndSettle();
    await tester.tap(find.text(governorate).last);
    await tester.pumpAndSettle();
  }
  await tester.enterText(field('العنوان / أقرب نقطة دالة'), 'الكرادة');
  await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
  await tester.pumpAndSettle();
}

void main() {
  group('«نسخ المعلومات»', () {
    testWidgets('puts what is known about the shop on the clipboard, never the password or the code', (tester) async {
      final copied = _clipboard(tester);
      await _open(tester, _FakeApi(shops: [_shop(representative: 'سيف')], own: 8, free: {'me': 8}));

      await tester.tap(find.text('نسخ المعلومات'));
      await tester.pumpAndSettle();

      expect(copied.single, 'نقطة البيع: متجر النور\nالمالك: علي حسن كاظم\nرقم الدخول: 07701234567\nالوكيل: الانتشار\n'
          'المحافظة: بغداد\nالعنوان: الكرادة\nالمندوب: سيف');
      expect(find.text('نُسخت المعلومات'), findsOneWidget);
    });

    testWidgets("also from the shop's own sheet, in the page's language", (tester) async {
      final copied = _clipboard(tester);
      await _open(tester, _FakeApi(shops: [_shop()], own: 8, free: {'me': 8}), lang: 'en');
      await tester.tap(find.text('متجر النور'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sheet-copy-details')));
      await tester.pumpAndSettle();

      expect(copied.single, 'Point of sale: متجر النور\nOwner: علي حسن كاظم\nLogin phone: 07701234567\nAgent: الانتشار\n'
          'Governorate: Baghdad\nAddress: الكرادة');
    });

    test('what is not known is left out', () {
      const bare = Entity(id: 's', meta: EntityMeta(name: 'متجر'), type: EntityType.STORE);
      expect(shopDetailsText(bare, agent: '', ar: true), 'نقطة البيع: متجر');
    });
  });

  testWidgets('the new code is the typed one: in the body, never in the address, and then shown once', (tester) async {
    final api = await _open(tester, _FakeApi(shops: [_shop()], own: 8, free: {'me': 8}));

    await _newPin(tester, '4821');

    final sent = api.call('/api/pos-users/reset-pin');
    expect(sent.data, {'pin': '4821'});
    expect(sent.params, {'phone': '07701234567'});
    expect(find.text('4821'), findsOneWidget);
  });

  testWidgets('a server that still makes its own code: the page shows that one', (tester) async {
    await _open(tester, _FakeApi(shops: [_shop()], own: 8, free: {'me': 8}, setPin: '7777'));
    await _newPin(tester, '4821');
    expect(find.text('7777'), findsOneWidget);
  });

  group('adding a shop', () {
    testWidgets('the list names the free points; an account without any can not be chosen', (tester) async {
      final api = await _open(
          tester, _FakeApi(shops: [], own: 3, free: {'me': 3, 'hazim': 0, 'nihad': 12}, subs: _subs));
      await tester.tap(_add);
      await tester.pumpAndSettle();

      expect(find.descendant(of: _belongsTo, matching: find.text('3 نقاط متاحة')), findsOneWidget);
      await tester.tap(_belongsTo);
      await tester.pumpAndSettle();
      expect(find.text('لا توجد نقاط متاحة'), findsOneWidget);
      expect(find.text('12 نقطة متاحة'), findsOneWidget);
      await tester.tap(find.text('حازم').last);
      await tester.pumpAndSettle();
      expect(find.text('12 نقطة متاحة'), findsOneWidget, reason: 'still open: «حازم» has no point left');
      await tester.tap(find.text('نهاد').last);
      await tester.pumpAndSettle();
      await _fill(tester, representative: ' سيف ');

      final sent = api.call('/api/pos-users/onboard');
      expect(sent.params, {'entityId': 'nihad'});
      expect((sent.data as Map)['posRepresentative'], 'سيف');
      expect(find.text('انضافت على نهاد'), findsOneWidget);
    });

    testWidgets('«المندوب» may stay empty', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3, free: {'me': 3}));
      await tester.tap(_add);
      await tester.pumpAndSettle();
      await _fill(tester);
      final sent = api.call('/api/pos-users/onboard');
      expect(sent.params, {'entityId': 'me'});
      expect((sent.data as Map).containsKey('posRepresentative'), isFalse);
    });

    testWidgets('it starts on the sub-agent the page is filtered to, and the shop goes there', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3, free: {'me': 3, 'hazim': 5, 'nihad': 0}, subs: _subs));
      await tester.tap(find.byKey(const ValueKey('pos-host-filter')));
      await tester.pumpAndSettle();
      expect(find.text('5 نقاط متاحة'), findsOneWidget);
      await tester.tap(find.text('حازم').last);
      await tester.pumpAndSettle();

      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(find.descendant(of: _belongsTo, matching: find.text('حازم')), findsOneWidget,
          reason: 'it said «الانتشار (مباشرة)» and still added the shop under «حازم»');
      await _fill(tester);
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'hazim'});
    });

    testWidgets('filtered to a sub-agent, a shop can still be added for the main agent itself', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3, free: {'me': 3, 'hazim': 5, 'nihad': 0}, subs: _subs));
      await tester.tap(find.byKey(const ValueKey('pos-host-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حازم').last);
      await tester.pumpAndSettle();
      await tester.tap(_add);
      await tester.pumpAndSettle();
      await tester.tap(_belongsTo);
      await tester.pumpAndSettle();
      await tester.tap(find.text('الانتشار (مباشرة)').last);
      await tester.pumpAndSettle();
      await _fill(tester);
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'me'});
    });

    testWidgets('no point of its own but one at a sub-agent: adding is open, and the account must be chosen', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 0, free: {'me': 0, 'hazim': 1, 'nihad': 0}, subs: _subs));
      expect(_enabled(tester, _add), isTrue);
      expect(find.textContaining('ما زال بإمكانك الإضافة لوكيل فرعي'), findsOneWidget);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      await _fill(tester);
      expect(api.posted.where((c) => c.path.endsWith('/onboard')), isEmpty);
      expect(find.text('اختر الحساب الذي تتبعه'), findsOneWidget);

      await tester.tap(_belongsTo);
      await tester.pumpAndSettle();
      expect(find.text('نقطة واحدة متاحة'), findsOneWidget);
      await tester.tap(find.text('حازم').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
      await tester.pumpAndSettle();
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'hazim'});
    });

    testWidgets('no point anywhere: closed, with the words to ask headquarters', (tester) async {
      await _open(tester, _FakeApi(shops: [], own: 0, free: {'me': 0, 'hazim': 0, 'nihad': 0}, subs: _subs));
      expect(_enabled(tester, _add), isFalse);
      expect(find.textContaining('اطلب من الإدارة'), findsOneWidget);
    });

    testWidgets("the points can't be read: names only, and everybody can be chosen", (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3, subs: _subs));
      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(find.textContaining('متاحة'), findsNothing);
      await tester.tap(_belongsTo);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حازم').last);
      await tester.pumpAndSettle();
      await _fill(tester);
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'hazim'});
    });

    testWidgets('a main agent that may not manage its sub-agents\' shops is not offered them', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3, free: {'me': 3, 'hazim': 5}, subs: _subs), locked: true);
      expect(api.asked.where((a) => a.startsWith('/api/pos-quota/children')), isEmpty);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(_belongsTo, findsNothing);
      await _fill(tester);
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'me'});
    });
  });

  group('the governorate of a shop (PROD-203)', () {
    String? sentGovernorate(_FakeApi api) => (api.call('/api/pos-users/onboard').data as Map)['posGovernorate'] as String?;

    testWidgets("a sub-agent's new shop has its governorate, with nothing to choose", (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3), type: EntityType.AGENT2, governorates: ['BASRA']);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(_governorates, findsNothing);
      expect(_in(_governorate, 'البصرة'), findsOneWidget);
      expect(_in(_governorate, 'محافظة الوكيل'), findsOneWidget);
      await _fill(tester, governorate: null);
      expect(sentGovernorate(api), 'BASRA');
    });

    testWidgets('a main agent with several chooses among its own', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [], own: 3, free: {'me': 3}), governorates: ['BASRA', 'BAGHDAD', 'WASIT']);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(await _offered(tester), ['BAGHDAD', 'BASRA', 'WASIT']);
      await _fill(tester, governorate: 'واسط');
      expect(sentGovernorate(api), 'WASIT');
    });

    testWidgets('the chosen account decides: its governorate, or the choice among its own', (tester) async {
      final api = await _open(
          tester,
          _FakeApi(shops: [], own: 3, free: {'me': 3, 'hazim': 5, 'nihad': 5}, subs: _subs, where: {
            'me': ['BAGHDAD', 'BASRA'],
            'hazim': ['BASRA'],
            // «نهاد» has none of its own: those of the main agent
          }),
          governorates: ['BAGHDAD', 'BASRA']);
      Future<void> choose(String account) async {
        await tester.tap(_belongsTo);
        await tester.pumpAndSettle();
        await tester.tap(find.text(account).last);
        await tester.pumpAndSettle();
      }

      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(await _offered(tester), ['BAGHDAD', 'BASRA']);
      await choose('حازم');
      expect(_in(_governorate, 'البصرة'), findsOneWidget);
      await choose('نهاد');
      expect(await _offered(tester), ['BAGHDAD', 'BASRA']);
      expect(_in(_governorates, 'البصرة'), findsOneWidget, reason: 'still one of the choices, so it stays');
      await choose('حازم');
      await _fill(tester, governorate: null);
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'hazim'});
      expect(sentGovernorate(api), 'BASRA');
    });

    testWidgets("HQ finds the agent's own there and may choose any other", (tester) async {
      final api = await _open(
          tester, _FakeApi(shops: [], own: 3, free: {'hazim': 5}, where: {'hazim': ['BASRA']}),
          type: EntityType.INTESHAR, page: const PosAdminPage(targetEntityId: 'hazim', targetName: 'حازم'));
      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(_in(_governorates, 'البصرة'), findsOneWidget);
      expect(await _offered(tester), hasLength(18));
      await _fill(tester, governorate: 'أربيل');
      expect(api.call('/api/pos-users/onboard').params, {'entityId': 'hazim'});
      expect(sentGovernorate(api), 'ERBIL');
    });

    Future<void> edit(WidgetTester tester) async {
      await tester.tap(find.text('تعديل'));
      await tester.pumpAndSettle();
    }

    testWidgets('an agent sees it in «تعديل» but can not change it', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [_shop()], own: 3, free: {'me': 3}), governorates: ['BAGHDAD', 'BASRA']);
      await edit(tester);
      expect(_governorates, findsNothing);
      expect(_in(_governorate, 'بغداد'), findsOneWidget);
      expect(_in(_governorate, 'تغيّرها الإدارة فقط'), findsOneWidget);
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect((api.call('/api/pos-users/update').data as Map)['posGovernorate'], 'BAGHDAD');
    });

    testWidgets('HQ changes it', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [_shop()], own: 3, free: {'me': 3}),
          type: EntityType.INTESHAR, page: const PosAdminPage(targetEntityId: 'me2', targetName: 'الانتشار'));
      await edit(tester);
      expect(await _offered(tester), hasLength(18));
      await tester.tap(_governorates);
      await tester.pumpAndSettle();
      await tester.tap(find.text('الأنبار').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect((api.call('/api/pos-users/update').data as Map)['posGovernorate'], 'ANBAR');
    });

    testWidgets("an old shop without one gets one of its agent's", (tester) async {
      await _open(tester, _FakeApi(shops: [_shop(governorates: const [])], own: 3, free: {'me': 3}), governorates: ['BAGHDAD', 'BASRA']);
      await edit(tester);
      expect(await _offered(tester), ['BAGHDAD', 'BASRA']);
    });
  });

  testWidgets('typing in the search box does not ask for the points again', (tester) async {
    final api = await _open(tester, _FakeApi(shops: [_shop()], own: 3, free: {'me': 3}, subs: _subs));
    int points() => api.asked.where((a) => a.startsWith('/api/pos-quota/children')).length;
    expect(points(), 1);
    await tester.enterText(find.widgetWithText(TextField, 'ابحث باسم المتجر أو الهاتف…'), 'نور');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(points(), 1);
  });

  group('«المندوب» on a shop', () {
    testWidgets('stands on its card and is changed or removed in «تعديل»', (tester) async {
      final api = await _open(tester, _FakeApi(shops: [_shop(representative: 'سيف')], own: 3, free: {'me': 3}));
      expect(find.text('المندوب: سيف'), findsOneWidget);
      await tester.tap(find.text('تعديل'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'المندوب (اختياري)'), '');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect((api.call('/api/pos-users/update').data as Map)['posRepresentative'], '', reason: 'empty = remove it');
    });

    test('goes with a full save of an account and comes back', () {
      final p = EntityProfile.fromJson(const {'ownerName': 'علي', 'representative': 'سيف'});
      expect(p.representative, 'سيف');
      expect(p.toJson()['representative'], 'سيف');
      expect(p.copyWith(ownerName: 'حسن').representative, 'سيف');
      expect(const EntityProfile().toJson()['representative'], '', reason: 'cleared, not forgotten');
    });

    test("has its column in HQ's Excel", () {
      final row = PosExportRow.fromJson(jsonDecode('{"shopId":"s1","shopName":"متجر","ownerName":"علي","representative":"سيف"}'));
      for (final ar in [true, false]) {
        final at = posExportHeaders(ar: ar).indexOf(ar ? 'المندوب' : 'Representative');
        expect(at, greaterThan(0));
        expect(posExportCells(row, ar: ar)[at], 'سيف');
        expect(posExportCells(row, ar: ar).length, posExportHeaders(ar: ar).length);
      }
    });
  });
}
