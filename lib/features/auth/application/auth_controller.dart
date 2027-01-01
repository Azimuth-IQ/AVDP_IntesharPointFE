import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/features/auth/data/login_brand.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/session_invalidation.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/auth/hideable_options.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/core/storage/session_storage.dart';
import 'package:inteshar/features/auth/data/auth_repository.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/branding.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';

sealed class AuthState {}

class AuthLoading extends AuthState {}

class AuthUnauthenticated extends AuthState {
  /// The session ended by itself, not by «تسجيل الخروج»: the sign-in page says why (`sessionEndReasonProvider`).
  final bool ended;
  AuthUnauthenticated({this.ended = false});
}

class AuthAuthenticated extends AuthState {
  final Entity entity;
  final UserRole role;
  final bool isPosUser;
  final Set<Capability> capabilities;

  /// B-055: the server-resolved capability set from `GET /entity/me` (own caps ∩
  /// the HQ-set section ceiling on the parent chain, wildcards expanded to an
  /// explicit list). Authoritative when present — see [can].
  final Set<Capability>? effectiveCapabilities;

  /// Resolved white-label brand (Main-Agent logo/colours + HQ slider) for this
  /// session. Empty when unresolved or for HQ.
  final BrandInfo brand;

  /// PROD-193: the shop switched its PIN off, so the app opens without asking.
  final bool posLockOff;

  AuthAuthenticated({required this.entity, required this.role, this.isPosUser = false, this.capabilities = const {}, this.effectiveCapabilities, this.brand = const BrandInfo(), this.posLockOff = false});

  /// The same session with another look (PROD-189), or with the PIN switched off or on (PROD-193).
  AuthAuthenticated copyWith({BrandInfo? brand, bool? posLockOff}) => AuthAuthenticated(
      entity: entity, role: role, isPosUser: isPosUser, capabilities: capabilities,
      effectiveCapabilities: effectiveCapabilities, brand: brand ?? this.brand, posLockOff: posLockOff ?? this.posLockOff);

  String get homeRoute {
    if (isPosUser) return '/pos/home';
    return hqStartPage(entity) ?? entity.type.homeRoute; // PROD-204: the first page open to this user of HQ
  }

  /// Whether the signed-in user may perform an action requiring any of [required].
  /// When the server provided a resolved effective set (B-055) it is authoritative —
  /// the ADMIN-role bypass must not resurrect sections HQ hid for this subtree.
  /// Otherwise the legacy rule applies. UI gating only — the backend re-checks
  /// every protected request.
  bool can(Set<Capability> required) {
    final eff = effectiveCapabilities;
    if (eff != null) {
      if (eff.contains(Capability.AGENT_ADMIN)) return true;
      return required.any(eff.contains);
    }
    return hasAnyCapability(role, capabilities, required);
  }
}

/// Result of a login attempt — drives the login screen's TOTP step.
sealed class LoginOutcome {
  const LoginOutcome();
}

class LoginDone extends LoginOutcome {
  const LoginDone();
}

class LoginEnroll extends LoginOutcome {
  final String otpauthUri;
  final String secret;
  final String? message;
  const LoginEnroll(this.otpauthUri, this.secret, this.message);
}

class LoginNeedsCode extends LoginOutcome {
  final String? message;
  const LoginNeedsCode(this.message);
}

class LoginFailed extends LoginOutcome {
  final String message;
  final int? statusCode;
  const LoginFailed(this.message, [this.statusCode]);
}

class LoginNeedsPasswordChange extends LoginOutcome {
  const LoginNeedsPasswordChange();
}

/// PROD-082: the account is open on [device] (last seen [since]); signing in here would close it.
class LoginElsewhere extends LoginOutcome {
  final String? device;
  final DateTime? since;
  const LoginElsewhere(this.device, this.since);
}

/// The password was changed, but no session was created (B-011: change-password
/// issues no token). The client must send the user back to sign in.
class LoginPasswordChanged extends LoginOutcome {
  const LoginPasswordChanged();
}

final authStateProvider = AsyncNotifierProvider<AuthController, AuthState>(AuthController.new);

/// The signed-in session, or null in any other state.
///
/// Use this, never `valueOrNull as AuthAuthenticated?`: that cast THROWS once the
/// state is [AuthUnauthenticated] — it is a different subtype, not null — so every
/// page still open at sign-out crashed the web app as it rebuilt (field test
/// 2026-10-29: the POS-users page, the reports page).
extension SignedInSession on AsyncValue<AuthState> {
  AuthAuthenticated? get signedIn {
    final s = valueOrNull;
    return s is AuthAuthenticated ? s : null;
  }
}

/// PROD-204: whether the section or the button [key] is open to whoever is signed in (`kHqSections`, `kHideableOptions`).
/// Everybody HQ hasn't limited gets yes; the server asks the same before it does anything.
extension OpenOptions on WidgetRef {
  bool shows(String key) => optionVisible(read(authStateProvider).signedIn?.entity, key);
}

class AuthController extends AsyncNotifier<AuthState> {
  bool _signingOut = false;
  int _endsSeen = 0;

  @override
  Future<AuthState> build() async {
    // Rebuild when the API layer signals the session was invalidated (a 401 /
    // SESSION_SUPERSEDED): the token will have been cleared, so we resolve to
    // unauthenticated and the router redirects to /login.
    final ends = ref.watch(sessionInvalidationProvider);
    final ended = ends != _endsSeen;
    _endsSeen = ends;
    ref.listen(sessionMissingProvider, (_, _) => _endLostSession());
    debugPrint('[AUTH] build() started');
    final token = await sessionStorage.getToken();
    debugPrint('[AUTH] token=${token != null ? "found" : "null"}');
    if (token == null) return AuthUnauthenticated(ended: ended);

    final entityId = await sessionStorage.getCurrentEntityId();
    final entityType = await sessionStorage.getCurrentEntityType();
    debugPrint('[AUTH] entityId=$entityId entityType=$entityType');
    if (entityId == null || entityType == null) {
      await sessionStorage.clear();
      return AuthUnauthenticated();
    }

    final baseUrl = await sessionStorage.getBaseUrl();
    debugPrint('[AUTH] baseUrl=$baseUrl');

    final api = ref.read(apiClientProvider);
    Entity entity;
    var offline = false;
    try {
      debugPrint('[AUTH] fetching entity...');
      // /me also carries the B-055 resolved effectiveCapabilities for this user.
      final json = await EntityRepository(api).meJson();
      entity = Entity.fromJson(json);
      unawaited(sessionStorage.setLastMe(json).catchError((_) {}));
      debugPrint('[AUTH] entity fetched: ${entity.id}');
    } catch (e) {
      debugPrint('[AUTH] error: $e');
      // PROD-081 (9 Dec): only the SERVER saying no ends the session here. A slow or missing network on start-up
      // used to wipe the session — the shop was sent to the sign-in page for a network blip (10+ times since
      // 6 Dec, on POS, iPhones and PCs). Now the app opens from the account as last read and keeps the session;
      // the next answered request refreshes it, and a real 401 still ends it (the API layer does that).
      final code = ApiException.from(e)?.statusCode;
      final cached = (code == null || code >= 500) ? await sessionStorage.getLastMe() : null;
      if (cached == null) {
        if (code != null && code < 500) await sessionStorage.clear();
        return AuthUnauthenticated();
      }
      try {
        entity = Entity.fromJson(cached);
        offline = true;
      } catch (_) {
        return AuthUnauthenticated();
      }
    }
    try {
      final user = _userOf(entity, await sessionStorage.getCurrentPhone());
      final role = user?.role ?? UserRole.ADMIN;
      // POS-user quota model: a POS is any USER flagged isPos (on any entity). Backward-compatible
      // with the legacy rule (a USER on a STORE) so existing store logins still route to /pos.
      final isPosUser = (user?.isPos ?? false) || (role == UserRole.USER && entity.type == EntityType.STORE);
      final brand = offline ? await _rememberedBrand() : await _loadBrand(api);
      return AuthAuthenticated(entity: entity, role: role, isPosUser: isPosUser, capabilities: user?.capabilities ?? const {}, effectiveCapabilities: entity.effectiveCapabilities, brand: brand, posLockOff: user?.posLockOff ?? false);
    } catch (e) {
      debugPrint('[AUTH] error: $e');
      await sessionStorage.clear();
      return AuthUnauthenticated();
    }
  }

  /// PROD-182: the server refused a call that had no session to carry, while the app shows an account as signed in.
  /// Whatever led there, no press works from then on, the right PIN included: on to the sign-in page.
  Future<void> _endLostSession() async {
    if (_signingOut || state.signedIn == null || await sessionStorage.getToken() != null) return;
    if (state.signedIn != null) endSession(ref.container);
  }

  /// UX-156: liveUsers — an archived account must never resolve a session.
  static EntityUser? _userOf(Entity entity, String? phone) => entity.liveUsers.where((u) => u.phone == phone).firstOrNull;

  /// PROD-081: the brand this device last showed, for an offline start (no request that would only time out).
  Future<BrandInfo> _rememberedBrand() async {
    try {
      final b = await LoginBrandStore.load();
      if (b == null) return const BrandInfo();
      return BrandInfo(agentLogoUrl: b.logoUrl, primaryColor: b.primaryColor, secondaryColor: b.secondaryColor);
    } catch (_) {
      return const BrandInfo();
    }
  }

  Future<LoginOutcome> login(String phone, String password, {String? totp, bool takeOver = false}) async {
    // Do NOT flip global auth state to loading/unauthenticated here. The router
    // redirects to /splash while auth isLoading (and to /login on unauthenticated),
    // which REMOUNTS the login page and discards its in-progress TOTP step — so the
    // enrollment QR / code screen would never appear (it'd snap back to credentials).
    // Keep the state stable; the login page renders its own spinner via _loading.
    // Only _completeWithToken transitions to authenticated, on real success.
    try {
      final api = ref.read(apiClientProvider);
      final result = await AuthRepository(api).login(phone, password, totp: totp, takeOver: takeOver);
      switch (result) {
        case LoginSuccess(:final token):
          return await _completeWithToken(api, phone, token);
        case LoginEnrollResult(:final otpauthUri, :final secret, :final message):
          return LoginEnroll(otpauthUri, secret, message);
        case LoginTotpRequired(:final message):
          return LoginNeedsCode(message);
        case LoginMustChange():
          return const LoginNeedsPasswordChange();
        case LoginActiveElsewhere(:final device, :final since):
          return LoginElsewhere(device, since);
      }
    } on ApiException catch (e) {
      return LoginFailed(e.message, e.statusCode);
    } catch (e) {
      return LoginFailed(e.toString());
    }
  }

  /// Stores [token], resolves the signed-in entity/role, and sets authenticated state.
  Future<LoginOutcome> _completeWithToken(ApiClient api, String phone, String token) async {
    await sessionStorage.setToken(token);
    await sessionStorage.setCurrentPhone(phone);
    final entityRepo = EntityRepository(api);
    // B-023: fetch only the caller's OWN entity (O(1)) instead of readAll-then-find,
    // which downloaded every entity in the system on each login.
    final Entity found;
    try {
      final json = await entityRepo.meJson();
      found = Entity.fromJson(json);
      unawaited(sessionStorage.setLastMe(json).catchError((_) {})); // PROD-081
    } catch (_) {
      state = AsyncValue.data(AuthUnauthenticated());
      return const LoginFailed('Could not find entity for this user');
    }
    final user = _userOf(found, phone);
    if (user == null) {
      state = AsyncValue.data(AuthUnauthenticated());
      return const LoginFailed('Could not find entity for this user');
    }
    final foundRole = user.role;
    final foundCaps = user.capabilities;
    final foundIsPos = user.isPos;
    await sessionStorage.setCurrentEntityId(found.id);
    await sessionStorage.setCurrentEntityType(found.type.name);
    // isPos (any entity) OR the legacy USER-on-STORE rule → POS session.
    final isPosUser = foundIsPos || (foundRole == UserRole.USER && found.type == EntityType.STORE);
    final brand = await _loadBrand(api);
    // PROD-182: ended while these answers were on their way. 0 = no answer to quote, the page says "try again".
    if (await sessionStorage.getToken() == null) return const LoginFailed('', 0);
    state = AsyncValue.data(AuthAuthenticated(
        entity: found, role: foundRole, isPosUser: isPosUser, capabilities: foundCaps,
        effectiveCapabilities: found.effectiveCapabilities, brand: brand, posLockOff: user.posLockOff));
    return const LoginDone();
  }

  /// Best-effort branding fetch — a failure must never block login, so it falls
  /// back to [fallback] (empty at login: the app then uses the entity's own
  /// theme).
  ///
  /// On a REFRESH the fallback is the brand already on screen, never an empty
  /// [BrandInfo]: a transient network blip must not repaint a branded account
  /// back to the default Inteshar lockup.
  Future<BrandInfo> _loadBrand(ApiClient api,
      {BrandInfo fallback = const BrandInfo()}) async {
    _brandReadAt = DateTime.now();
    try {
      final brand = await EntityRepository(api).branding();
      // PROD-006: the sign-in screen shows this device's agent from now on. Only a successful
      // fetch reaches here, so a network blip never wipes a shop's remembered brand.
      unawaited(LoginBrandStore.remember(brand).catchError((_) {}));
      return brand;
    } catch (_) {
      return fallback;
    }
  }

  /// Forced password change (auth Phase 4): sets the new password and signs in.
  Future<LoginOutcome> changePassword(String phone, String oldPassword, String newPassword) async {
    // Same rule as login(): no loading/unauthenticated churn — it would remount the
    // login page and lose the change-password step (and its error message).
    // _completeWithToken sets the authenticated state on success.
    try {
      final api = ref.read(apiClientProvider);
      // B-011: change-password returns no token; the user re-authenticates via
      // login() so the second factor (TOTP/SMS OTP) is enforced.
      await AuthRepository(api).changePassword(phone, oldPassword, newPassword);
      return const LoginPasswordChanged();
    } on ApiException catch (e) {
      return LoginFailed(e.message, e.statusCode);
    } catch (e) {
      return LoginFailed(e.toString());
    }
  }

  Future<void> logout() async {
    _signingOut = true;
    try {
      // Revoke the token server-side first (best-effort), then clear locally.
      final api = ref.read(apiClientProvider);
      await AuthRepository(api).logout();
      await sessionStorage.clear();
      // PROD-080 (Ammar's UAT check, 10 Dec): a saved password STAYS after «تسجيل الخروج» — the next sign-in is one tap.
      // It is forgotten only when the tick is cleared, the password changes, or a sign-in with it is refused.
      state = AsyncValue.data(AuthUnauthenticated());
    } finally {
      _signingOut = false;
    }
  }

  /// Re-resolve the signed-in entity from `/entity/me` in place, keeping the
  /// session (B-054: the POS location gate lifts once the shop confirms). A
  /// failure leaves the current state untouched.
  ///
  /// This also re-resolves the white-label BRAND. Branding used to be fetched
  /// only in [build] (session restore) and [login], and this method carried the
  /// old [BrandInfo] forward verbatim — so when HQ changed a Main Agent's logo or
  /// colours, every signed-in session kept the old one until a full sign-out and
  /// sign-in. On the resident Android app that is indefinite: the 2026-09-24
  /// report ("الشعار الرئيسي لم يتغير عند الوكيل") was a POS that had not
  /// re-read branding for eight hours while happily polling everything else.
  /// Pull-to-refresh is the gesture users already reach for, so it resolves both.
  ///
  /// PROD-152: it also renews the saved copy of the account (`last_me_v1`) that the app opens from when the
  /// network is down at start-up. That copy used to be written only at sign-in and at start-up, so a shop that
  /// confirmed its location after signing in kept a copy without it: the next start without the network showed
  /// the location screen again (4 shops on 22–23 Dec).
  Future<void> refresh() async {
    final auth = state.valueOrNull;
    if (auth is! AuthAuthenticated) return;
    try {
      final api = ref.read(apiClientProvider);
      final json = await EntityRepository(api).meJson();
      final entity = Entity.fromJson(json);
      unawaited(sessionStorage.setLastMe(json).catchError((_) {}));
      final user = _userOf(entity, await sessionStorage.getCurrentPhone());
      final brand = await _loadBrand(api, fallback: auth.brand);
      state = AsyncValue.data(AuthAuthenticated(
        entity: entity,
        role: auth.role,
        isPosUser: auth.isPosUser,
        capabilities: auth.capabilities,
        effectiveCapabilities: entity.effectiveCapabilities,
        brand: brand,
        posLockOff: user?.posLockOff ?? auth.posLockOff,
      ));
    } catch (_) {
      // Keep the current session on a transient failure.
    }
  }

  /// PROD-193: the shop switched its PIN off or on. The app goes by it at once; [refresh] renews the saved account.
  Future<void> posLockChanged({required bool off}) async {
    final auth = state.valueOrNull;
    if (auth is! AuthAuthenticated) return;
    state = AsyncValue.data(auth.copyWith(posLockOff: off));
    await refresh();
  }

  /// When the look and the banners were last asked for; null after a start without the network.
  DateTime? _brandReadAt;

  /// PROD-189: how old they may get while the app stays open.
  static const brandMaxAge = Duration(minutes: 15);

  /// PROD-189: reads HQ's banners (with the agent's logo and colours) again when they are older than [brandMaxAge].
  /// They were read only at sign-in, at a fresh start and on pull-to-refresh, so a terminal that stays open kept the
  /// banners of the morning: one meant for other shops since then, or taken down, still showed. One light call a
  /// quarter of an hour, and the session changes only when something is really different.
  Future<void> refreshBrandIfOld() async {
    final auth = state.valueOrNull;
    final at = _brandReadAt;
    if (auth is! AuthAuthenticated) return;
    if (at != null && DateTime.now().difference(at) < brandMaxAge) return;
    final brand = await _loadBrand(ref.read(apiClientProvider), fallback: auth.brand);
    final now = state.valueOrNull;
    if (now is! AuthAuthenticated || now.entity.id != auth.entity.id || brand.sameAs(now.brand)) return;
    state = AsyncValue.data(now.copyWith(brand: brand));
  }

  /// For tests: as if the banners had been read [age] ago.
  @visibleForTesting
  void brandReadBefore(Duration age) => _brandReadAt = DateTime.now().subtract(age);

  AuthAuthenticated? get current {
    final v = state.valueOrNull;
    return v is AuthAuthenticated ? v : null;
  }
}
