import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SessionStorage {
  static const _tokenKey = 'jwt_token';
  static const _baseUrlKey = 'base_url';
  static const _entityIdKey = 'current_entity_id';
  static const _entityTypeKey = 'current_entity_type';
  static const _phoneKey = 'current_phone';
  static const _localeKey = 'app_locale';
  // G17 "remember me": the phone to pre-fill on the login screen. Kept SEPARATE
  // from `_phoneKey` (the active-session phone) so it survives logout/`clear()`.
  static const _rememberedPhoneKey = 'remembered_phone';
  // PROD-081: the signed-in account as last read from the server (`/api/entity/me`). Lets the app open signed
  // in when the network is down at start-up instead of signing the shop out. Holds no secret (the server never
  // returns passwords or PINs); cleared with the session.
  static const _lastMeKey = 'last_me_v1';
  // B-064: POS quick-sell — recently sold SKUs (most-recent first), as compound
  // "sku+SEP+governorate" keys, so a busy shop re-sells its regulars in one tap.
  static const _recentPosSkusKey = 'recent_pos_skus';
  static const int _recentPosSkusMax = 8;
  /// Separator joining sku + governorate in a recent-SKU key — a control char that
  /// cannot appear in a SKU or governorate name, so the pair is unambiguous.
  static final String recentPosSkuSep = String.fromCharCode(1);

  // static const defaultBaseUrl = 'http://localhost:8080';
  // Override at launch with --dart-define=API_BASE=http://<host>:8080 for local
  // testing; defaults to the hosted dev backend when unset.
  static const defaultBaseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://inteshar-be-dev.azimuth-iraq.com',
    // defaultValue: 'http://localhost:8080',
  );

  Future<void> setToken(String token) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_tokenKey, token);
  }

  Future<String?> getToken() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_tokenKey);
  }

  Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_tokenKey);
    await p.remove(_entityIdKey);
    await p.remove(_entityTypeKey);
    await p.remove(_phoneKey);
    await p.remove(_lastMeKey);
  }

  /// PROD-081: keep a copy of the signed-in account (see [_lastMeKey]).
  Future<void> setLastMe(Map<String, dynamic> me) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_lastMeKey, jsonEncode(me));
  }

  Future<Map<String, dynamic>?> getLastMe() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_lastMeKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      return m is Map ? m.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setBaseUrl(String url) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_baseUrlKey, url);
  }

  Future<String> getBaseUrl() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_baseUrlKey) ?? defaultBaseUrl;
  }

  Future<void> setCurrentEntityId(String id) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_entityIdKey, id);
  }

  Future<String?> getCurrentEntityId() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_entityIdKey);
  }

  Future<void> setCurrentEntityType(String type) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_entityTypeKey, type);
  }

  Future<String?> getCurrentEntityType() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_entityTypeKey);
  }

  Future<void> setCurrentPhone(String phone) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_phoneKey, phone);
  }

  Future<String?> getCurrentPhone() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_phoneKey);
  }

  /// G17: remember the phone for login pre-fill (empty string = forget it).
  Future<void> setRememberedPhone(String phone) async {
    final p = await SharedPreferences.getInstance();
    if (phone.isEmpty) {
      await p.remove(_rememberedPhoneKey);
    } else {
      await p.setString(_rememberedPhoneKey, phone);
    }
  }

  Future<String?> getRememberedPhone() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_rememberedPhoneKey);
  }

  /// B-064: the compound "sku+SEP+gov" keys of recently sold vouchers, most-recent
  /// first. Empty when nothing has been sold on this device yet.
  Future<List<String>> getRecentPosSkus() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_recentPosSkusKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List).cast<String>();
    } catch (_) {
      return const [];
    }
  }

  /// Records a sold voucher's SKU as the most recent, de-duplicated and capped.
  Future<void> pushRecentPosSku(String sku, String governorate) async {
    if (sku.isEmpty) return;
    final key = '$sku$recentPosSkuSep$governorate';
    final list = [...await getRecentPosSkus()]
      ..remove(key)
      ..insert(0, key);
    if (list.length > _recentPosSkusMax) list.removeRange(_recentPosSkusMax, list.length);
    final p = await SharedPreferences.getInstance();
    await p.setString(_recentPosSkusKey, jsonEncode(list));
  }

  Future<void> setLocale(String languageCode) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_localeKey, languageCode);
  }

  Future<String?> getLocale() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_localeKey);
  }
}

final sessionStorage = SessionStorage();
