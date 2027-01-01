import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/features/update/domain/update_errors.dart';

/// PROD-143: below this much free space the update screen says how to free some. Android needs room for a second
/// copy of the ≈50 MB file plus the unpacked app, and refuses with a bare «App not installed» when it is short.
const updateLowStorageBytes = 200 * 1024 * 1024;

/// PROD-143 (21 Dec): the update flow sent nothing to the server, so a shop held at the update screen by Android's
/// «App not installed» was invisible. Each attempt is now an `AppUpdate` row in the client log — from → to, the free
/// space, how it ended — and at the next start, whether the new version actually arrived.
class UpdateReport {
  UpdateReport._();

  static const _pendingKey = 'update_attempt_v1';

  /// Tests see each report here (level, action, message) — it goes to the server as well.
  @visibleForTesting
  static void Function(String level, String action, String message)? sent;

  /// [bytes] as whole megabytes, for the report and the screen.
  static String mb(int? bytes) => bytes == null ? 'unknown' : '${(bytes / (1024 * 1024)).round()} MB';

  /// One report line (pure, so it is tested).
  static String line({
    required int from,
    required int to,
    required String result,
    int? freeBytes,
    int freedBytes = 0,
    String? note,
  }) =>
      'App update $from → $to: $result · free ${mb(freeBytes)}'
      '${freedBytes > 0 ? ' · old update files removed: ${mb(freedBytes)}' : ''}'
      '${note != null ? ' · $note' : ''}';

  static Future<void> send({
    required int from,
    required int to,
    required String result,
    int? freeBytes,
    int freedBytes = 0,
    String? note,
    String level = 'INFO',
  }) {
    final message = line(from: from, to: to, result: result, freeBytes: freeBytes, freedBytes: freedBytes, note: note);
    sent?.call(level, 'update:$result', message);
    return ClientLogReporter.report(level: level, errorType: 'AppUpdate', action: 'update:$result', message: message);
  }

  /// The installer was handed the file: whether it installed shows at the next start ([settle]).
  static Future<void> installerOpened(int from, int to) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_pendingKey, jsonEncode({'from': from, 'to': to}));
    } catch (_) {}
  }

  /// When the installer was opened earlier: reports `installed` if this is the new version, `not-installed` if the app
  /// still runs the old one (Android refused, or the cashier cancelled). Once per attempt.
  static Future<void> settle(int running, {int? freeBytes}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingKey);
      if (raw == null) return;
      await prefs.remove(_pendingKey);
      final j = jsonDecode(raw) as Map;
      final from = (j['from'] as num).toInt();
      final to = (j['to'] as num).toInt();
      final arrived = running >= to;
      await send(
        from: from,
        to: to,
        result: arrived ? 'installed' : 'not-installed',
        freeBytes: freeBytes,
        level: arrived ? 'INFO' : 'WARN',
      );
    } catch (_) {}
  }

  /// How an attempt failed, for the report (no personal data — the error kind only).
  static String failure(Object e) {
    final text = e.toString();
    if (text.contains('integrity')) return 'integrity-failed';
    if (e is UpdateNotSaved) return 'not-saved';
    // Before the network errors: a write that fails during the download arrives wrapped in one.
    if (text.contains('No space left') || text.contains('ENOSPC')) return 'download-failed (storage full)';
    if (text.contains('DioException')) {
      final kind = RegExp(r'\[([a-z ]+)\]').firstMatch(text)?.group(1);
      return 'download-failed${kind != null ? ' ($kind)' : ''}';
    }
    return 'failed';
  }

  /// PROD-143 §3c: nine terminals reported nothing but "failed" 304 times. What the phone itself said, for a failure
  /// whose kind doesn't tell it.
  static String? words(Object e) {
    if (e is UpdateNotSaved) return e.reason;
    if (failure(e) != 'failed') return null;
    final first = e.toString().split('\n').first;
    return first.length > 160 ? '${first.substring(0, 160)}…' : first;
  }
}
