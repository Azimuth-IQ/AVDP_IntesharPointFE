import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/chat/presentation/chat_thread_screen.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';

/// PROD-188: under a message stood the server's time (UTC), three hours behind the clock on the wall.
class _FakeApi extends ApiClient {
  _FakeApi(this.messages) : super(Dio());
  List<Map<String, dynamic>> messages; // newest first, as the server sends them

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    expect(path, Endpoints.chatMessages);
    return _ok(path, {'items': messages.take(50).toList(), 'page': 0, 'size': 50, 'hasMore': messages.length > 50});
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params, Duration? receiveTimeout}) async =>
      _ok(path, null);
}

class _Auth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
      entity: const Entity(id: 'shop', meta: EntityMeta(name: 'متجر'), type: EntityType.STORE), role: UserRole.USER);
}

Map<String, dynamic> _message(String id, String at) =>
    {'id': id, 'fromEntityId': 'agent', 'fromName': 'الوكيل', 'toEntityId': 'shop', 'text': 'رسالة $id', 'createdAt': at};

Future<void> _open(WidgetTester tester, _FakeApi api) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api), authStateProvider.overrideWith(_Auth.new)],
    child: const MaterialApp(
        locale: Locale('ar'), home: ChatThreadScreen(withId: 'agent', withName: 'الوكيل')),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the time under a message is the clock on the wall, also after midnight', (tester) async {
    await _open(tester, _FakeApi([_message('2', '2026-12-30T21:30:12.123Z'), _message('1', '2026-12-30T20:28:00Z')]));
    expect(find.text('00:30'), findsOneWidget);
    expect(find.text('23:28'), findsOneWidget);
    expect(find.text('21:30'), findsNothing);
  });

  testWidgets('a new message shows by itself in a conversation of more than 50', (tester) async {
    final api = _FakeApi([for (var i = 60; i > 0; i--) _message('$i', '2026-12-30T10:00:00Z')]);
    await _open(tester, api);
    expect(find.text('رسالة 61', skipOffstage: false), findsNothing);
    api.messages = [_message('61', '2026-12-30T10:05:00Z'), ...api.messages];
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -9000));
    await tester.pumpAndSettle();
    expect(find.text('رسالة 61'), findsOneWidget);
  });

  test('a time that is none leaves the place empty', () {
    expect(Formatters.baghdadHour(''), '');
    expect(Formatters.baghdadHour('soon'), '');
    expect(Formatters.baghdadHour('2026-12-30T21:30:00'), '00:30', reason: 'without a zone it is the server\'s, UTC');
  });

  test('no page cuts the hour out of a server time by itself', () {
    final cut = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && f.readAsStringSync().contains('substring(11')) f.path,
    ];
    expect(cut, isEmpty);
  });
}
