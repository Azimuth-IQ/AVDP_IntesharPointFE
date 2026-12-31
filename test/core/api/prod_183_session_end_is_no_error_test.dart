import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-183: opened after two hours unused, the app stops its first call itself (its session is over) and reported that
/// as a lost connection: 5,599 of 10,214 error reports in two days. The owner, 31 Dec: keep reporting, so it goes out
/// under its true name and as information. Everything else stays an error.
class _Host implements HttpClientAdapter {
  _Host(this.answer);
  final ResponseBody Function(RequestOptions o) answer;
  final seen = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    seen.add(o);
    return answer(o);
  }

  @override
  void close({bool force = false}) {}
}

String _token(DateTime ends) {
  String part(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'exp': ends.millisecondsSinceEpoch ~/ 1000})}.x';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer app;
  late _Host server, log;

  void start(String token, ResponseBody Function(RequestOptions o) answer) {
    SharedPreferences.setMockInitialValues({'jwt_token': token, 'current_entity_id': 'store-1', 'current_entity_type': 'STORE'});
    ClientLogReporter.resetLimits();
    app = ProviderContainer();
    addTearDown(app.dispose);
    app.read(dioProvider).httpClientAdapter = server = _Host(answer);
    ClientLogReporter.dio.httpClientAdapter = log = _Host((_) => ResponseBody.fromString('{}', 200));
  }

  Future<Map<String, dynamic>> reported() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return (log.seen.single.data as Map).cast<String, dynamic>();
  }

  test('a session that is over: the call stays on the phone and is reported as that, not as an error', () async {
    start(_token(DateTime.now().subtract(const Duration(hours: 3))), (_) => ResponseBody.fromString('{}', 200));
    await expectLater(app.read(dioProvider).get<dynamic>('https://x/api/entity/me'), throwsA(isA<DioException>()));
    expect(server.seen, isEmpty);
    final r = await reported();
    expect([r['level'], r['errorType'], r['path']], ['INFO', 'SessionEnded', 'https://x/api/entity/me']);
  });

  test('a lost connection is still an error, as before', () async {
    start(_token(DateTime.now().add(const Duration(hours: 1))),
        (o) => throw DioException.connectionError(requestOptions: o, reason: 'no internet'));
    await expectLater(app.read(dioProvider).post<dynamic>('https://x/api/balance/grant'), throwsA(isA<DioException>()));
    final r = await reported();
    expect([r['level'], r['errorType'], r['action']], ['ERROR', 'DioExceptionType.connectionError', 'networkFailure']);
  });

  test('nothing else in the app stops a call: a second place must bring its own name', () {
    final stops = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      if (text.contains('type: DioExceptionType.cancel') || text.contains('CancelToken(')) stops.add(f.path);
    }
    // push_subscriber has a connection of its own, which never reports.
    expect(stops..sort(), ['lib/core/api/api_client.dart', 'lib/core/push/push_subscriber.dart']);
  });
}
