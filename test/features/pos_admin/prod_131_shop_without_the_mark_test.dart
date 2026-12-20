import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pos_admin/domain/pos_roles.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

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

Future<_FakeApi> _open(WidgetTester tester, List<Map<String, dynamic>> shops) async {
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
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: PosAdminPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

const _noOperator = 'لا يوجد مستخدم نقطة بيع لهذا المتجر — إجراءات المستخدم غير متاحة';

void main() {
  testWidgets('a shop whose login has no «POS» mark: its phone shows and nothing says it has no POS user',
      (tester) async {
    await _open(tester, [
      _shop('s1', 'عمار فنجان', [
        {'id': 'u1', 'phone': '07700000131', 'role': 'USER'}, // a shop user, no mark
      ]),
    ]);

    expect(find.text('عمار فنجان'), findsOneWidget);
    expect(find.textContaining('07700000131'), findsWidgets);
    expect(find.text(_noOperator), findsNothing);
  });

  testWidgets('its buttons are on, and a press reaches the server', (tester) async {
    final api = await _open(tester, [
      _shop('s1', 'عمار فنجان', [
        {'id': 'u1', 'phone': '07700000131', 'role': 'USER'},
      ]),
    ]);

    // The four the picture showed greyed.
    for (final label in ['إعادة تعيين الرمز', 'تغيير كلمة المرور', 'إعادة تعيين المصادقة', 'أرشفة']) {
      final button = find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());
      expect(button, findsWidgets, reason: label);
      expect(tester.widget<ButtonStyleButton>(button.first).onPressed, isNotNull, reason: '«$label» is on');
    }
    expect(api.posted.where((p) => p.contains('/api/balance/bulk')), hasLength(1));
  });

  testWidgets('a shop that only has its owner\'s account still says it has no POS user', (tester) async {
    await _open(tester, [
      _shop('s2', 'محل بلا مشغّل', [
        {'id': 'u2', 'phone': '07700000132', 'role': 'ADMIN'},
      ]),
    ]);

    expect(find.text(_noOperator), findsOneWidget, reason: 'B-130: never offer the owner\'s account as the operator');
  });

  test('the rule itself: the mark first, else the shop\'s user login, never the owner or a retired login', () {
    Entity shop(List<EntityUser> users) =>
        Entity(id: 's', meta: const EntityMeta(name: 's'), type: EntityType.STORE, users: users);
    const marked = EntityUser(id: 'p', phone: '1', role: UserRole.USER, isPos: true);
    const user = EntityUser(id: 'u', phone: '2', role: UserRole.USER);
    const owner = EntityUser(id: 'o', phone: '3', role: UserRole.ADMIN);

    expect(counterUserOf(shop([owner, user, marked]))?.phone, '1');
    expect(counterUserOf(shop([owner, user]))?.phone, '2');
    expect(counterUserOf(shop([owner])), isNull);
    expect(counterUserOf(shop([])), isNull);
  });
}
