import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:inteshar/features/update/domain/app_release.dart';
import 'package:inteshar/features/update/domain/update_errors.dart';

/// Android implementation: grant install permission → download → verify → open
/// the system package installer. Selected via conditional import in
/// `apk_installer.dart` so the dart:io reference never reaches a web build.
Future<String?> installApk(
  Dio dio,
  AppRelease release, {
  void Function(double)? onProgress,
}) async {
  if (!Platform.isAndroid) {
    throw UnsupportedError('In-app APK install is Android-only');
  }

  // 1. "Install unknown apps" permission (REQUEST_INSTALL_PACKAGES).
  final status = await Permission.requestInstallPackages.request();
  if (!status.isGranted) {
    throw const InstallPermissionDenied();
  }

  // PROD-143: before anything else, the update files earlier releases left behind (≈50 MB each).
  await removeUpdateFiles(keep: release.versionCode);

  // 2. Save it where the package installer can read it.
  final (:file, :refused) = await saveUpdate(dio, release, await _updateFolders(), onProgress: onProgress);
  final expected = release.sha256;

  // 3. Integrity: refuse to install unless the bytes match the published hash. A release
  //    without a hash is refused too (audit G02) — skipping the check when it was missing
  //    meant anyone able to tamper with the release record could ship any APK.
  if (expected == null || expected.isEmpty) {
    await file.delete();
    throw Exception('APK integrity check failed (the release has no sha256)');
  }
  final digest = await sha256.bind(file.openRead()).first;
  if (digest.toString().toLowerCase() != expected.toLowerCase()) {
    await file.delete();
    throw Exception('APK integrity check failed (sha256 mismatch)');
  }

  // 4. Hand the APK to the system installer.
  final result = await OpenFilex.open(
    file.path,
    type: 'application/vnd.android.package-archive',
  );
  if (result.type != ResultType.done) {
    throw Exception('Could not open installer: ${result.message}');
  }
  return refused;
}

/// Where an update may be saved, in this order: the app's shared folder, then its own. Neither needs a permission, and
/// the package installer reads both through open_filex's FileProvider.
///
/// PROD-143 §3c (30 Dec): nine Sunmi V2 (Android 7.1.1) refused the file in the shared folder, with room to spare, until
/// they were switched off and on. They could not update, and the update was mandatory.
Future<List<Directory>> _updateFolders() async => [
      ?await getExternalStorageDirectory(),
      await getApplicationSupportDirectory(),
    ];

/// The update as a file in the first of [folders] that takes it. `refused` says what the ones before it answered.
@visibleForTesting
Future<({File file, String? refused})> saveUpdate(
  Dio dio,
  AppRelease release,
  List<Directory> folders, {
  void Function(double)? onProgress,
}) async {
  final refusals = <String>[];
  for (final folder in folders) {
    final file = File('${folder.path}/inteshar-${release.versionCode}.apk');
    try {
      await _save(dio, release, file, onProgress);
      return (file: file, refused: refusals.isEmpty ? null : refusals.join(' | '));
    } catch (e) {
      final no = switch (e) {
        FileSystemException() => e,
        DioException(error: final FileSystemException inner) => inner,
        _ => null,
      };
      const noSpaceLeft = 28; // both folders are on the same storage: the next one would only download it again
      if (no == null || no.osError?.errorCode == noSpaceLeft) rethrow;
      refusals.add('${no.message}: ${no.osError?.message ?? 'no reason'} (${no.osError?.errorCode ?? '-'})');
    }
  }
  throw UpdateNotSaved(refusals.join(' | '));
}

Future<void> _save(Dio dio, AppRelease release, File file, void Function(double)? onProgress) async {
  final expected = release.sha256?.toLowerCase() ?? '';
  if (await file.exists()) {
    // PROD-018: the cashier may cancel the installer and tap "Update now" again. A file that
    // already matches the published hash is reused instead of downloading ~50 MB again.
    if (expected.isNotEmpty && (await sha256.bind(file.openRead()).first).toString() == expected) {
      onProgress?.call(1);
      return;
    }
    await file.delete();
  }
  await file.create(recursive: true); // a refusal shows here, not after megabytes of download
  await dio.download(
    release.apkUrl,
    file.path,
    onReceiveProgress: (received, total) {
      if (total > 0) onProgress?.call(received / total);
    },
  );
}

const _deviceInfo = MethodChannel('inteshar/device_info');

/// PROD-143: the free space an update can use (`MainActivity` `freeBytes`), or null when it cannot be read.
Future<int?> updateFreeBytes() async {
  if (!Platform.isAndroid) return null;
  try {
    return (await _deviceInfo.invokeMethod<num>('freeBytes'))?.toInt();
  } catch (_) {
    return null;
  }
}

final _updateFileName = RegExp(r'^inteshar-(\d+)\.apk$');

/// PROD-143: deletes the update files the app left behind. Every release kept its own ≈50 MB
/// `inteshar-<versionCode>.apk` and nothing ever deleted one — up to ≈1.3 GB on a phone that updated since
/// November, on devices whose full storage then made Android answer «App not installed».
///
/// Deletes every update file except [keep]'s; with [upTo], only those of that build or older (at start-up a newer
/// file the cashier has not installed yet stays for the next tap, PROD-018). Returns the bytes freed; never throws.
Future<int> removeUpdateFiles({int? keep, int? upTo}) async {
  if (!Platform.isAndroid) return 0;
  var freed = 0;
  try {
    for (final folder in await _updateFolders()) {
      freed += await removeUpdateFilesIn(folder, keep: keep, upTo: upTo);
    }
  } catch (_) {}
  return freed;
}

/// [removeUpdateFiles] on a given folder — the rule itself, tested on a temporary folder.
@visibleForTesting
Future<int> removeUpdateFilesIn(Directory dir, {int? keep, int? upTo}) async {
  var freed = 0;
  try {
    if (!await dir.exists()) return 0;
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is! File) continue;
      final match = _updateFileName.firstMatch(entry.uri.pathSegments.last);
      if (match == null) continue;
      final code = int.parse(match.group(1)!);
      if (code == keep || (upTo != null && code > upTo)) continue;
      try {
        final size = await entry.length();
        await entry.delete();
        freed += size;
      } catch (_) {}
    }
  } catch (_) {}
  return freed;
}
