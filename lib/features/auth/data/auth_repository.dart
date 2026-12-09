import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/storage/password_vault.dart';

/// Outcome of the (possibly two-step) login call. The backend returns a bare body
/// (no envelope): a token on success, or a TOTP challenge (enroll / code-required).
sealed class LoginResult {
  const LoginResult();
}

class LoginSuccess extends LoginResult {
  final String token;
  const LoginSuccess(this.token);
}

/// First TOTP enrollment: show the QR ([otpauthUri]) + [secret], collect a code.
class LoginEnrollResult extends LoginResult {
  final String otpauthUri;
  final String secret;
  final String? message; // e.g. "Invalid authentication code" on a retry
  const LoginEnrollResult(this.otpauthUri, this.secret, this.message);
}

/// Enrolled user: a 6-digit code is required to finish signing in.
class LoginTotpRequired extends LoginResult {
  final String? message;
  const LoginTotpRequired(this.message);
}

/// PROD-082: the account is open on another device — nothing was signed in; ask before closing it.
class LoginActiveElsewhere extends LoginResult {
  final String? device;
  final DateTime? since;
  const LoginActiveElsewhere(this.device, this.since);
}

/// Forced password rotation: the password must be changed before a token is issued.
class LoginMustChange extends LoginResult {
  const LoginMustChange();
}

class AuthRepository {
  final ApiClient _api;
  AuthRepository(this._api);

  Future<LoginResult> login(String phone, String password, {String? totp, bool takeOver = false}) async {
    try {
      final response = await _api.post(
        Endpoints.login,
        data: {
          'phone': phone,
          'password': password,
          if (totp != null && totp.isNotEmpty) 'totp': totp,
          if (takeOver) 'takeOver': true, // PROD-082: «ادخل هنا وأغلقه هناك»
        },
      );
      final body = response.data;
      if (body is Map) {
        if (body['token'] != null) return LoginSuccess(body['token'] as String);
        if (body['enroll'] == true) {
          return LoginEnrollResult(
            body['otpauthUri'] as String? ?? '',
            body['secret'] as String? ?? '',
            body['message'] as String?,
          );
        }
        if (body['totpRequired'] == true) {
          return LoginTotpRequired(body['message'] as String?);
        }
        if (body['mustChangePassword'] == true) {
          return const LoginMustChange();
        }
        if (body['activeElsewhere'] == true) {
          return LoginActiveElsewhere(
            body['activeDevice'] as String?,
            DateTime.tryParse(body['activeSince']?.toString() ?? ''),
          );
        }
      }
      throw const ApiException('Login failed: unexpected response');
    } on ApiException {
      rethrow;
    } catch (e) {
      // Unwrap the DioException so the user sees the real backend message
      // (e.g. the working-hours "Closed now …" reason), not a DioException string.
      throw ApiException.from(e) ?? ApiException(e.toString());
    }
  }

  /// Forced password change (auth Phase 4). Re-authenticates with [oldPassword],
  /// sets [newPassword], and returns a fresh JWT so the user is signed in straight
  /// after. The endpoint is public (callable with no token, after a login that
  /// returned mustChangePassword).
  /// Returns normally on success. SECURITY (B-011): the endpoint returns **no
  /// token** — it verifies only the password, so a token would bypass the second
  /// factor. The caller must send the user back through [login].
  Future<void> changePassword(String phone, String oldPassword, String newPassword) async {
    try {
      final response = await _api.post(
        Endpoints.changePassword,
        data: {'phone': phone, 'oldPassword': oldPassword, 'newPassword': newPassword},
      );
      final body = response.data;
      if (body is Map && body['passwordChanged'] == true) {
        await PasswordVault.forget(); // PROD-080: the saved one is the old password now
        return;
      }
      throw ApiException(
          (body is Map ? body['message'] as String? : null) ?? 'Password change failed');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException.from(e) ?? ApiException(e.toString());
    }
  }

  /// Best-effort server-side logout: bumps the user's tokenVersion so the current
  /// token is revoked server-side. Swallows errors — local sign-out proceeds
  /// regardless (the token expires in 24h even if this call fails offline).
  Future<void> logout() async {
    try {
      await _api.post(Endpoints.logout);
    } catch (_) {
      // ignore — local clear in AuthController still signs the user out
    }
  }
}
