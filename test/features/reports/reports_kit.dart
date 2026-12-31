import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/reports/presentation/reports_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server for the reports page: [answer] gives the `data` of a call, [calls] holds what was asked, in order.
class ReportsServer extends ApiClient {
  ReportsServer(this.answer) : super(Dio());

  dynamic Function(String path, Map<String, dynamic> params) answer;
  final calls = <(String, Map<String, dynamic>)>[];

  /// While set, answers wait for it.
  Completer<void>? hold;

  List<Map<String, dynamic>> asked(String path) => [for (final (p, q) in calls) if (p == path) q];

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    final q = Map<String, dynamic>.from(params ?? const {});
    calls.add((path, q));
    await hold?.future;
    final data = answer(path, q);
    if (data is Exception) throw data;
    return Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'status': 200, 'message': 'ok', 'data': data},
    );
  }
}

Map<String, dynamic> pageOf(List<dynamic> items, {bool more = false}) =>
    {'items': items, 'page': 0, 'size': 100, 'hasMore': more};

/// Today in Baghdad, [back] days ago, as the reports ask for it.
String day([int back = 0]) {
  final b = Formatters.baghdad(DateTime.now());
  final d = DateTime(b.year, b.month, b.day - back);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _Auth extends AuthController {
  _Auth(this.type, this.name);
  final EntityType type;
  final String name;

  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'me', meta: EntityMeta(name: name), type: type),
        role: UserRole.ADMIN,
        effectiveCapabilities: {Capability.VIEW_REPORTS},
      );
}

Future<void> openReports(
  WidgetTester tester,
  ReportsServer server, {
  EntityType type = EntityType.AGENT1,
  String name = 'الانتشار',
  Size size = const Size(1400, 1000),
  String lang = 'en',
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(server),
      authStateProvider.overrideWith(() => _Auth(type, name)),
    ],
    child: MaterialApp(
      theme: buildBrandThemes().light,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: ReportsPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Goes to the report [tab] of [family].
Future<void> openTab(WidgetTester tester, String family, String tab) async {
  await tester.tap(find.text(family).first);
  await tester.pumpAndSettle();
  final chip = find.widgetWithText(ChoiceChip, tab);
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

/// The value the account list stands on.
String? accountShown(WidgetTester tester) =>
    tester.state<FormFieldState<String>>(find.byType(DropdownButtonFormField<String>).first).value;
