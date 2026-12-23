import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// Harness copied from prod_131_shop_without_the_mark_test.dart.
/// PROD-131 (Ammar, 19 Dec): the card of «عمار فنجان» said «لا يوجد مستخدم نقطة بيع لهذا المتجر — إجراءات المستخدم غير
/// متاحة» with «إعادة تعيين الرمز», «تغيير كلمة المرور», «إعادة تعيين المصادقة» and «أرشفة» greyed — while the shop signed
/// in and sold. It was made as an account with its user, so its login has no «POS» mark; the card looked for the
/// mark only. The card now asks the one rule the sign-in and the server use.
class _FakeApi extends ApiClient {
  _FakeApi(this.shops) : super(Dio());
  final List<Map<String, dynamic>> shops;
  final posted = <String>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == '/api/pos-quota') return _ok(path, {'entityId': 'me', 'tier': 'AGENT1', 'total': 10, 'used': 2, 'available': 8});
    if (path == '/api/pos-users/list/page') return _ok(path, {'items': shops, 'hasMore': false});
    return _ok(path, {'items': [], 'hasMore': false});
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    posted.add('$path ${params ?? ''}');
    if (path == '/api/balance/bulk') return _ok(path, {for (final s in shops) s['id'] as String: 100000});
    if (path.endsWith('/reset-pin')) return _ok(path, '4821');
    return _ok(path, null);
  }
}

class _Auth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: const Entity(id: 'me', meta: EntityMeta(name: 'الانتشار'), type: EntityType.AGENT1),
        role: UserRole.ADMIN,
        effectiveCapabilities: const {Capability.MANAGE_POS},
      );
}

Map<String, dynamic> _shop(String id, String name, List<Map<String, dynamic>> users) => {
      'id': id,
      'meta': {'name': name, 'governorates': ['BAGHDAD']},
      'type': 'STORE',
      'parent': 'me',
      'users': users,
    };

Future<_FakeApi> _open(WidgetTester tester, List<Map<String, dynamic>> shops, {Widget page = const PosAdminPage()}) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi(shops);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api), authStateProvider.overrideWith(_Auth.new)],
    child: MaterialApp(
      locale: const Locale('ar'),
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


/// PROD-122 (Ammar, 17 Dec, picture of the card of «علوش»): «اريد هنا ينضاف اسم الوكيل … لان هاي نقطة البيع عندي مبهمة».
/// Only a search across the agents named it («تحت …», PROD-107); every card now says «الوكيل: …».
void main() {
  testWidgets('the agent\'s own list: each card names the agent', (tester) async {
    await _open(tester, [
      _shop('s1', 'علوش', [{'id': 'u1', 'phone': '07700000122', 'role': 'USER', 'isPos': true}]),
      _shop('s2', 'مكتب الرافدين', [{'id': 'u2', 'phone': '07700000123', 'role': 'USER', 'isPos': true}]),
    ]);
    expect(find.text('الوكيل: الانتشار'), findsNWidgets(2));
  });

  testWidgets('HQ opening an agent\'s shops: the cards name that agent, not HQ', (tester) async {
    final shops = [
      {..._shop('s1', 'علوش', [{'id': 'u1', 'phone': '07700000122', 'role': 'USER', 'isPos': true}]), 'parent': 'a7'},
    ];
    await _open(tester, shops, page: const PosAdminPage(targetEntityId: 'a7', targetName: 'وكيل الكرادة'));
    expect(find.text('الوكيل: وكيل الكرادة'), findsOneWidget);
    expect(find.text('الوكيل: الانتشار'), findsNothing);
  });

  testWidgets('a search across the agents keeps each shop\'s own agent', (tester) async {
    await _open(tester, [
      {..._shop('s9', 'علوش', [{'id': 'u9', 'phone': '07700000129', 'role': 'USER', 'isPos': true}]), 'parent': 'sub1', 'hostName': 'وكيل فرعي ١'},
    ]);
    expect(find.text('الوكيل: وكيل فرعي ١'), findsOneWidget);
  });

  testWidgets('a shop that is not under the agent shown gets no name rather than a wrong one', (tester) async {
    await _open(tester, [
      {..._shop('s5', 'علوش', [{'id': 'u5', 'phone': '07700000125', 'role': 'USER', 'isPos': true}]), 'parent': 'other'},
    ]);
    expect(find.textContaining('الوكيل:'), findsNothing);
  });
}
