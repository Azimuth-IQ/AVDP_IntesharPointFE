import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';

/// PROD-142 (21 and 22 Dec): a broken map failed on every redraw and the app reported each failure — 467 reports in
/// 2 seconds from one phone, 478 from two — which set off the firewall alarm. The reporter now merges repeats of the
/// same error and caps the reports a minute.
void main() {
  late DateTime t;

  setUp(() {
    ClientLogReporter.resetLimits();
    t = DateTime(2026, 12, 22, 19, 40);
    ClientLogReporter.now = () => t;
  });
  tearDown(ClientLogReporter.resetLimits);

  int? nan() => ClientLogReporter.admit(
      level: 'ERROR', errorType: 'UnsupportedError', message: 'Unsupported operation: Infinity or NaN toInt');

  test('the same error goes out once every 5 minutes, and the next one says how many times it repeated', () {
    expect(nan(), 0, reason: 'the first one goes out');
    for (var i = 0; i < 477; i++) {
      t = t.add(const Duration(milliseconds: 100));
      expect(nan(), isNull, reason: 'a repeat within 5 minutes is held back');
    }
    t = DateTime(2026, 12, 22, 19, 45);
    expect(nan(), 477);
    expect(nan(), isNull);
  });

  test('another error, or the same failure on another request, is a report of its own', () {
    expect(nan(), 0);
    expect(ClientLogReporter.admit(level: 'ERROR', errorType: 'StateError', message: 'Bad state'), 0);
    int? timeout(String path) => ClientLogReporter.admit(
        level: 'ERROR', errorType: 'DioExceptionType.receiveTimeout', message: 'took longer than 15 s', path: path);
    expect(timeout('/api/balance'), 0);
    expect(timeout('/api/inventory/product/sellable'), 0);
    expect(timeout('/api/balance'), isNull);
  });

  test('only the first line counts: details that differ below it are still the same error', () {
    expect(ClientLogReporter.admit(level: 'ERROR', errorType: 'E', message: 'boom\nframe 1'), 0);
    expect(ClientLogReporter.admit(level: 'ERROR', errorType: 'E', message: 'boom\nframe 2'), isNull);
  });

  test('at most 20 reports a minute in all; print checks are never merged but count toward it', () {
    for (var i = 0; i < 20; i++) {
      expect(ClientLogReporter.admit(level: 'WARN', errorType: 'PrintCheck', message: 'Print check: ok'), 0);
    }
    expect(ClientLogReporter.admit(level: 'ERROR', errorType: 'E', message: 'new'), isNull, reason: 'the 21st in a minute');
    t = t.add(const Duration(minutes: 1));
    expect(ClientLogReporter.admit(level: 'ERROR', errorType: 'E', message: 'new'), 1,
        reason: 'it goes out once the minute has passed, and says one was held back');
  });

  test('the message carries the repeats only when there were some', () {
    expect(ClientLogReporter.withRepeats('boom', 0), 'boom');
    expect(ClientLogReporter.withRepeats('boom', 477), 'boom · repeated 477× since the last report');
  });
}
