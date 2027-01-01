import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/update/application/update_controller.dart';
import 'package:inteshar/features/update/application/update_report.dart';
import 'package:inteshar/features/update/data/apk_installer_io.dart';
import 'package:inteshar/features/update/domain/app_release.dart';
import 'package:inteshar/features/update/domain/update_errors.dart';
import 'package:inteshar/features/update/presentation/update_gate.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-143 §3c (30 Dec): nine Sunmi V2 refused the update file in the shared folder; the download started again and
/// again, and the page and our report said nothing of it.
final _apk = List<int>.generate(4000, (i) => i % 251);

class _Downloads implements HttpClientAdapter {
  int asked = 0;
  Object? breaksWith; // the first download ends with this after half of the file

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    asked++;
    final broken = breaksWith;
    breaksWith = null;
    Stream<Uint8List> bytes() async* {
      yield Uint8List.fromList(_apk.sublist(0, 2000));
      if (broken != null) throw broken;
      yield Uint8List.fromList(_apk.sublist(2000));
    }

    return ResponseBody(bytes(), 200, headers: {
      Headers.contentLengthHeader: ['${_apk.length}'],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _Updates extends UpdateController {
  _Updates(this.initial);
  final UpdateState initial;
  @override
  UpdateState build() => initial;
  @override
  Future<void> check() async {}
}

void main() {
  final release = AppRelease(
    channel: 'prod',
    platform: 'android',
    versionName: '1.0.260',
    versionCode: 260,
    apkUrl: 'https://example.invalid/inteshar-260.apk',
    sizeBytes: _apk.length,
    sha256: sha256.convert(_apk).toString().toUpperCase(),
    mandatory: true,
    minSupportedVersionCode: 1,
    changelog: '',
  );

  group('the file', () {
    late Directory root, shared, own;
    late _Downloads net;
    late Dio dio;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('prod143c');
      shared = await Directory('${root.path}/shared').create();
      own = await Directory('${root.path}/own').create();
      dio = Dio()..httpClientAdapter = net = _Downloads();
    });
    tearDown(() async {
      await Process.run('chmod', ['-R', '755', root.path]);
      await root.delete(recursive: true);
    });

    Future<void> refuses(Directory d) => Process.run('chmod', ['555', d.path]);
    String nameIn(File f) => f.parent.path.split('/').last;

    test('goes to the shared folder, and a second tap does not download it again', () async {
      final progress = <double>[];
      final a = await saveUpdate(dio, release, [shared, own], onProgress: progress.add);
      expect((nameIn(a.file), a.refused), ('shared', null));
      expect(await a.file.readAsBytes(), _apk);
      expect(progress.last, 1);
      await saveUpdate(dio, release, [shared, own]);
      expect(net.asked, 1);
    });

    test('goes to the own folder when the phone refuses the shared one: no byte is downloaded for nothing', () async {
      await refuses(shared);
      final a = await saveUpdate(dio, release, [shared, own]);
      expect(nameIn(a.file), 'own');
      expect(a.refused, 'Cannot create file: Permission denied (13)');
      expect(net.asked, 1);
      final again = await saveUpdate(dio, release, [shared, own]);
      expect(nameIn(again.file), 'own');
      expect(net.asked, 1, reason: 'the second tap finds it there');
    });

    test('goes to the own folder when the phone stops writing in the middle', () async {
      net.breaksWith = const FileSystemException('writeFrom failed', '/x', OSError('I/O error', 5));
      final a = await saveUpdate(dio, release, [shared, own]);
      expect((nameIn(a.file), a.refused), ('own', 'writeFrom failed: I/O error (5)'));
      expect(await a.file.readAsBytes(), _apk);
      expect(shared.listSync(), isEmpty, reason: 'the half file is gone');
    });

    test('refused in both folders: the reason is kept, nothing is downloaded', () async {
      await refuses(shared);
      await refuses(own);
      final e = await saveUpdate(dio, release, [shared, own]).then<Object?>((_) => null, onError: (Object e) => e);
      expect(e, isA<UpdateNotSaved>());
      expect((e! as UpdateNotSaved).reason, contains('Permission denied (13) | Cannot create file'));
      expect(net.asked, 0);
      expect(UpdateReport.failure(e), 'not-saved');
      expect(obstacleOf(e), UpdateObstacle.saving);
    });

    test('a full storage and a lost connection are not tried twice', () async {
      for (final (broken, result, why) in [
        (
          const FileSystemException('writeFrom failed', '/x', OSError('No space left on device', 28)),
          'download-failed (storage full)',
          UpdateObstacle.other
        ),
        (const SocketException('Connection reset by peer'), 'download-failed (unknown)', UpdateObstacle.connection),
      ]) {
        net
          ..asked = 0
          ..breaksWith = broken;
        final e = await saveUpdate(dio, release, [shared, own]).then<Object?>((_) => null, onError: (Object e) => e);
        expect(net.asked, 1);
        expect(UpdateReport.failure(e!), result);
        expect(obstacleOf(e), why);
      }
    });
  });

  test('our report carries the phone\'s own words, never a file path twice as long', () {
    expect(
      UpdateReport.line(from: 259, to: 260, result: 'not-saved', note: UpdateReport.words(const UpdateNotSaved('Cannot create file: Permission denied (13)'))),
      'App update 259 → 260: not-saved · free unknown · Cannot create file: Permission denied (13)',
    );
    expect(UpdateReport.words(StateError('x\nsecond line')), 'Bad state: x');
    expect(UpdateReport.words(Exception('y' * 400))!.length, 161);
    expect(UpdateReport.words(Exception('APK integrity check failed (sha256 mismatch)')), isNull, reason: 'its kind says it');
  });

  testWidgets('the shop reads why, in both languages, on the forced page and on the sheet', (t) async {
    for (final mandatory in [true, false]) {
      for (final (why, ar, en) in [
        (UpdateObstacle.saving, 'الجهاز لم يسمح بحفظ ملف التحديث. أطفئ الجهاز وشغّله', 'Switch it off and on, then tap Retry.'),
        (UpdateObstacle.connection, 'انقطع التنزيل. تأكد من الإنترنت', 'The download broke off. Check the internet'),
        (UpdateObstacle.other, 'لم يكتمل التحديث.', 'The update did not go through.'),
      ]) {
        for (final (lang, words, retry) in [('ar', ar, 'إعادة المحاولة'), ('en', en, 'Retry')]) {
          await t.pumpWidget(ProviderScope(
            key: UniqueKey(),
            overrides: [updateControllerProvider.overrideWith(() => _Updates(UpdateFailed(release, mandatory, 'x', why: why)))],
            child: MaterialApp(
              locale: Locale(lang),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (_, child) => UpdateGate(child: child!),
              home: const Scaffold(),
            ),
          ));
          await t.pump();
          expect(find.textContaining(words), findsOneWidget);
          expect(find.text(retry), findsOneWidget);
        }
      }
    }
  });
}
