import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:inteshar/core/web/web_build.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Resolves the platform / device / app-version once and exposes them as request
/// headers (for the server operation log) and for client crash reports. Uses
/// [defaultTargetPlatform] (not dart:io) so it compiles cleanly for web.
class DeviceContext {
  static String platform = 'unknown';
  static String deviceModel = '';
  static String osVersion = '';
  static String appVersion = '';
  /// PROD-082: a random id for this install (or browser), kept across sign-outs, so the server can tell «this
  /// device again» from «another device» when an account is already open.
  static String installId = '';
  static bool _ready = false;

  static Map<String, String> get headers => {
        if (platform.isNotEmpty) 'X-Client-Platform': platform,
        if (deviceModel.isNotEmpty) 'X-Device-Model': deviceModel,
        if (osVersion.isNotEmpty) 'X-OS-Version': osVersion,
        if (appVersion.isNotEmpty) 'X-App-Version': appVersion,
        if (installId.isNotEmpty) 'X-Install-Id': installId,
      };

  static Future<void> init() async {
    if (_ready) return;
    try {
      final info = DeviceInfoPlugin();
      if (kIsWeb) {
        platform = 'web';
        final w = await info.webBrowserInfo;
        deviceModel = '${w.browserName.name} ${w.platform ?? ''}'.trim();
        osVersion = (w.userAgent ?? '').trim();
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        platform = 'android';
        final a = await info.androidInfo;
        deviceModel = '${a.manufacturer} ${a.model}'.trim();
        osVersion = 'Android ${a.version.release} (SDK ${a.version.sdkInt})';
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        platform = 'ios';
        final i = await info.iosInfo;
        deviceModel = i.utsname.machine;
        osVersion = '${i.systemName} ${i.systemVersion}';
      } else {
        platform = defaultTargetPlatform.name;
      }
      final pkg = await PackageInfo.fromPlatform();
      appVersion = '${pkg.version}+${pkg.buildNumber}';
      // PROD-139: the website's version text is the same for every build («1.0.0+1»), so the request log could
      // not tell an old page from a new one. The build number goes after it: «1.0.0+1 web.412».
      if (kIsWeb && kWebBuild > 0) appVersion = '$appVersion web.$kWebBuild';
    } catch (_) {
      // best-effort; leave whatever defaults resolved
    }
    try {
      installId = await _loadInstallId();
    } catch (_) {}
    _ready = true;
  }
}

/// PROD-082: this install's id — created once (16 random bytes, hex) and kept.
Future<String> _loadInstallId() async {
  const key = 'install_id_v1';
  final p = await SharedPreferences.getInstance();
  final have = p.getString(key);
  if (have != null && have.length >= 16) return have;
  final r = Random.secure();
  final id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  await p.setString(key, id);
  return id;
}

/// Maps a stored EntityType name to the UI surface used in logs.
String surfaceForEntityType(String? entityType) {
  switch (entityType) {
    case 'INTESHAR':
      return 'hq';
    case 'AGENT1':
      return 'agent1';
    case 'AGENT2':
      return 'agent2';
    case 'STORE':
      return 'store';
    default:
      return entityType?.toLowerCase() ?? 'unknown';
  }
}
