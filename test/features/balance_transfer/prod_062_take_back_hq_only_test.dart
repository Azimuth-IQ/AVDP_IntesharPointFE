import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/balance_transfer/presentation/transfers_page.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-062 (client, 3 Dec): «استرجاع الرصيد صلاحية ادمن». HQ — which had no transfers page at all — comes to
/// /hq/transfers only to take balance back (no «New transfer», no children roster loaded); an agent keeps sending
/// balance and no longer sees «Take back balance».
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  final paths = <String>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    paths.add(path);
    if (path.endsWith('/api/balance')) {
      return _ok(path, {'entityId': 'me', 'available': 1000000, 'tier': 'AGENT1'});
    }
    if (path.endsWith('/api/balance/grants')) return _ok(path, []);
    return _ok(path, {'items': [], 'hasMore': false});
  }
}

class _Auth extends AuthController {
  _Auth(this.type);
  final EntityType type;
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'me', meta: const EntityMeta(name: 'me'), type: type),
        role: UserRole.ADMIN,
        effectiveCapabilities: {Capability.CREATE_TRANSACTIONS},
      );
}

Future<_FakeApi> _open(WidgetTester tester, EntityType type) async {
  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      authStateProvider.overrideWith(() => _Auth(type)),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: TransfersPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('HQ: take back only — no «New transfer», no roster of every account', (tester) async {
    final api = await _open(tester, EntityType.INTESHAR);
    expect(find.byKey(const Key('takeback-button')), findsOneWidget);
    expect(find.byKey(const Key('transfer-new')), findsNothing);
    expect(api.paths.where((p) => p.contains('/reports/balances')), isEmpty,
        reason: 'HQ would load every account in the system');
  });

  testWidgets('a main agent: sends balance, cannot take it back', (tester) async {
    await _open(tester, EntityType.AGENT1);
    expect(find.byKey(const Key('transfer-new')), findsOneWidget);
    expect(find.byKey(const Key('takeback-button')), findsNothing);
  });
}
