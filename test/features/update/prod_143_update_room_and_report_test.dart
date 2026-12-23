import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/features/update/application/update_report.dart';
import 'package:inteshar/features/update/data/apk_installer_io.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-143 (21 Dec): shops could not install the forced update — Android answered «App not installed», most likely
/// for want of storage: every release left its own ≈50 MB update file behind (up to ≈1.3 GB), and the update flow
/// told the server nothing, so the failures could not be counted.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the update files earlier releases left behind are deleted', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('prod143');
      for (final code in [161, 220, 236, 240, 241]) {
        await File('${dir.path}/inteshar-$code.apk').writeAsBytes(List.filled(1000, 1));
      }
      await File('${dir.path}/receipt-logo.png').writeAsBytes(List.filled(10, 1)); // not an update file
    });
    tearDown(() => dir.delete(recursive: true));

    List<String> left() => dir.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

    test('before a download: every update file but the one being installed', () async {
      final freed = await removeUpdateFilesIn(dir, keep: 241);
      expect(left(), ['inteshar-241.apk', 'receipt-logo.png']);
      expect(freed, 4000);
    });

    test('at start-up: this build and older go; a newer one waits for the next tap (PROD-018)', () async {
      final freed = await removeUpdateFilesIn(dir, upTo: 240);
      expect(left(), ['inteshar-241.apk', 'receipt-logo.png']);
      expect(freed, 4000);
    });

    test('a missing folder is not an error', () async {
      expect(await removeUpdateFilesIn(Directory('${dir.path}/nope')), 0);
    });
  });

  group('each attempt is reported', () {
    final sent = <String>[];

    setUp(() {
      sent.clear();
      UpdateReport.sent = (level, action, message) => sent.add('$level $action | $message');
      ClientLogReporter.resetLimits();
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => UpdateReport.sent = null);

    test('the line: from → to, how it ended, the free space and what was removed', () {
      expect(
        UpdateReport.line(from: 236, to: 240, result: 'installer-opened', freeBytes: 150 * 1048576, freedBytes: 1300 * 1048576),
        'App update 236 → 240: installer-opened · free 150 MB · old update files removed: 1300 MB',
      );
      expect(UpdateReport.line(from: 236, to: 240, result: 'permission-refused'),
          'App update 236 → 240: permission-refused · free unknown');
    });

    test('at the next start: the new version arrived → installed', () async {
      await UpdateReport.installerOpened(236, 240);
      await UpdateReport.settle(240, freeBytes: 900 * 1048576);
      expect(sent, ['INFO update:installed | App update 236 → 240: installed · free 900 MB']);
    });

    test('at the next start: still the old version → not-installed (what Android refused shows up now)', () async {
      await UpdateReport.installerOpened(236, 240);
      await UpdateReport.settle(236, freeBytes: 80 * 1048576);
      expect(sent, ['WARN update:not-installed | App update 236 → 240: not-installed · free 80 MB']);
    });

    test('once per attempt, and nothing when no installer was opened', () async {
      await UpdateReport.settle(240);
      await UpdateReport.installerOpened(236, 240);
      await UpdateReport.settle(240);
      await UpdateReport.settle(240);
      expect(sent.length, 1);
    });

    test('a failure names its kind only', () {
      expect(UpdateReport.failure(Exception('APK integrity check failed (sha256 mismatch)')), 'integrity-failed');
      expect(UpdateReport.failure('DioException [connection error]: The connection errored'),
          'download-failed (connection error)');
      expect(UpdateReport.failure(const FileSystemException('write failed', '/x', OSError('No space left on device', 28))),
          'download-failed (storage full)');
      expect(UpdateReport.failure(StateError('x')), 'failed');
    });

    test('under 200 MB free the screen explains; the update is never held back', () {
      expect(updateLowStorageBytes, 200 * 1024 * 1024);
    });
  });
}
