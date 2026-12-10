import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// PROD-080 (9 Dec): «تذكّر رقم الهاتف وكلمة السر» — the installed app can keep the shop's password so signing
/// back in is one tap.
///
/// - Only in the installed Android app, in Android's encrypted storage (Keystore), on this device only. Never in
///   plain shared preferences, never on the website: there the browser's own password manager offers to save it.
/// - Kept with its phone, so another account typed on the same device never gets this password filled in.
/// - The 4-digit PIN is still asked after every sign-in and after 5 minutes away, so a saved password alone
///   never opens the till.
/// - Kept across «تسجيل الخروج» (Ammar, 10 Dec); forgotten on a password change, when a sign-in with it is refused,
///   and when the tick is cleared.
class PasswordVault {
  PasswordVault._();

  static const _key = 'remembered_login_v1';
  static FlutterSecureStorage _store = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @visibleForTesting
  static bool? supportedOverride;

  @visibleForTesting
  static set store(FlutterSecureStorage s) => _store = s;

  /// Whether this build may keep a password: the installed Android app only.
  static bool get supported => supportedOverride ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static Future<void> save(String phone, String password) async {
    if (!supported || phone.isEmpty || password.isEmpty) return;
    try {
      await _store.write(key: _key, value: jsonEncode({'phone': phone, 'password': password}));
    } catch (_) {
      // A device whose key store fails just doesn't remember — signing in still works.
    }
  }

  /// The saved password for [phone], or null (none saved, another phone, or not supported here).
  static Future<String?> passwordFor(String phone) async {
    if (!supported || phone.isEmpty) return null;
    try {
      final raw = await _store.read(key: _key);
      if (raw == null) return null;
      final m = jsonDecode(raw);
      if (m is Map && m['phone'] == phone && m['password'] is String) return m['password'] as String;
    } catch (_) {}
    return null;
  }

  static Future<void> forget() async {
    if (!supported) return;
    try {
      await _store.delete(key: _key);
    } catch (_) {}
  }
}
