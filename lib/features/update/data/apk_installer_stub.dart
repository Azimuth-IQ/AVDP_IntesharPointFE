import 'package:dio/dio.dart';
import 'package:inteshar/features/update/domain/app_release.dart';

/// Non-Android (web / desktop) fallback: there is no in-app APK install.
Future<String?> installApk(
  Dio dio,
  AppRelease release, {
  void Function(double)? onProgress,
}) async {
  throw UnsupportedError('In-app APK install is only available on Android');
}

/// PROD-143: nothing to measure off Android.
Future<int?> updateFreeBytes() async => null;

/// PROD-143: nothing to delete off Android.
Future<int> removeUpdateFiles({int? keep, int? upTo}) async => 0;
