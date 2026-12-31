import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/logging/device_context.dart';
import 'package:inteshar/core/storage/session_storage.dart';

/// Ships client-side events (crashes, uncaught errors, network failures the
/// server never saw) to `POST /api/logs/client`. Uses its OWN Dio with no
/// interceptors so it can never trigger the request-logging/error loop, and is
/// strictly best-effort — it must never throw or block the app.
class ClientLogReporter {
  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 5),
    sendTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 5),
  ));

  // PROD-142: a broken screen fails on every redraw, and each failure used to be one report. One phone sent 467 in
  // 2 seconds on 21 Dec, and two phones sent 478 on 22 Dec, which set off the firewall alarm. The same ERROR (its type,
  // first line and request path) now goes out at most once every [sameErrorEvery], and the next one says how many
  // times it repeated meanwhile. Other levels (print checks, print routes) are never merged. At most [perMinute]
  // reports of any level go out in a minute.
  static const sameErrorEvery = Duration(minutes: 5);
  static const perMinute = 20;

  @visibleForTesting
  static Dio get dio => _dio;

  @visibleForTesting
  static DateTime Function() now = DateTime.now;
  static final Map<String, _Seen> _seen = {};
  static final List<DateTime> _sentAt = [];

  @visibleForTesting
  static void resetLimits() {
    _seen.clear();
    _sentAt.clear();
    now = DateTime.now;
  }

  /// PROD-142: whether a report goes out now. Null means it is held back. Otherwise it is the number of reports of
  /// the same error held back since the last one went out.
  @visibleForTesting
  static int? admit({required String level, String? errorType, required String message, String? path}) {
    final t = now();
    _sentAt.removeWhere((s) => t.difference(s) >= const Duration(minutes: 1));
    final seen = level == 'ERROR' ? _seen.putIfAbsent('${errorType ?? ''}|${_firstLine(message)}|${path ?? ''}', _Seen.new) : null;
    final last = seen?.lastSent;
    if ((last != null && t.difference(last) < sameErrorEvery) || _sentAt.length >= perMinute) {
      seen?.held++;
      return null;
    }
    _sentAt.add(t);
    if (seen == null) return 0;
    final held = seen.held;
    seen
      ..lastSent = t
      ..held = 0;
    if (_seen.length > 200) {
      _seen.removeWhere((_, s) => s.lastSent == null || t.difference(s.lastSent!) >= sameErrorEvery);
    }
    return held;
  }

  /// The message as sent: with how many times it repeated since the last report, when it did (PROD-142).
  @visibleForTesting
  static String withRepeats(String message, int held) =>
      held > 0 ? '$message · repeated $held× since the last report' : message;

  static String _firstLine(String s) {
    final i = s.indexOf('\n');
    return i < 0 ? s : s.substring(0, i);
  }

  static Future<void> report({
    required String message,
    String level = 'ERROR',
    String? errorType,
    String? stack,
    String? path,
    String? action,
  }) async {
    final held = admit(level: level, errorType: errorType, message: message, path: path);
    if (held == null) return; // PROD-142: held back
    try {
      final base = await sessionStorage.getBaseUrl();
      final entityId = await sessionStorage.getCurrentEntityId();
      final phone = await sessionStorage.getCurrentPhone();
      final entityType = await sessionStorage.getCurrentEntityType();
      await _dio.post('$base${Endpoints.logClient}', data: {
        'level': level,
        'platform': DeviceContext.platform,
        'surface': surfaceForEntityType(entityType),
        'deviceModel': DeviceContext.deviceModel,
        'osVersion': DeviceContext.osVersion,
        'appVersion': DeviceContext.appVersion,
        'entityId': entityId,
        'userPhone': phone,
        'path': path,
        'action': action,
        'errorType': errorType,
        'message': withRepeats(message, held),
        'stack': stack,
      });
    } catch (_) {
      // swallow — telemetry must never crash or slow the app
    }
  }
}

/// PROD-142: when an error last went out, and how many of it were held back since.
class _Seen {
  DateTime? lastSent;
  int held = 0;
}
