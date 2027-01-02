import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/connectivity.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/api/keep_alive.dart';
import 'package:inteshar/core/api/session_invalidation.dart';
import 'package:inteshar/core/auth/jwt_expiry.dart';
import 'package:inteshar/core/auth/session_renewal.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/logging/device_context.dart';
import 'package:inteshar/core/storage/session_storage.dart';

/// Pure function — no I/O. Returns the delay before the next retry attempt,
/// or [null] if the request must NOT be retried.
///
/// Only idempotent GETs on transport-level failures (no server response) are
/// eligible — POSTs (login, transaction create, draw) are never retried
/// regardless of error type.
///
/// [method]      HTTP verb (case-insensitive).
/// [hasResponse] true when the server returned any HTTP status (4xx/5xx etc.).
/// [errorType]   Dio error classification.
/// [attempt]     1-based number of the attempt that just failed.
/// [maxAttempts] Total attempts allowed (first try + retries); defaults to 3.
Duration? retryDelay({
  required String method,
  required bool hasResponse,
  required DioExceptionType errorType,
  required int attempt,
  int maxAttempts = 3,
}) {
  if (method.toUpperCase() != 'GET') return null;
  if (hasResponse) return null;
  const retryableTypes = {
    DioExceptionType.connectionTimeout,
    DioExceptionType.receiveTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.connectionError,
  };
  if (!retryableTypes.contains(errorType)) return null;
  if (attempt >= maxAttempts) return null;
  // Exponential back-off: 500 ms → 1 000 ms → 2 000 ms …
  return Duration(milliseconds: 500 * (1 << (attempt - 1)));
}

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 15), sendTimeout: const Duration(seconds: 10)));
  keepConnectionsAlive(dio);
  dio.interceptors.add(_AuthInterceptor(ref));
  // _RetryInterceptor is added AFTER _AuthInterceptor so that in the reverse
  // error-processing order it fires FIRST: it retries GETs on transport errors
  // and only calls handler.next when retries are exhausted, letting
  // _AuthInterceptor.onError run exactly once for the final failure.
  dio.interceptors.add(_RetryInterceptor(dio));
  return dio;
});

/// PROD-081: the public sign-in calls never carry the session. They don't need it (the password is the
/// credential), and carrying it made a wrong CURRENT password on «تغيير كلمة السر» answer 401 — which the app
/// read as "session over" and signed the shop out. A stale token can no longer block a sign-in either.
bool isPublicAuthCall(String path) =>
    path.endsWith(Endpoints.login) || path.endsWith(Endpoints.changePassword) || path.endsWith(Endpoints.authForgotPassword);

/// PROD-105 (13 Dec): only the app's own `/api/` calls carry the session. The update download
/// (`/media/app-releases/…`, served by Google Cloud Storage on production) carried it too; Cloud Storage answers
/// any token it does not know with 401, the 401 read as "session over", and every forced update signed every
/// shop out — the cashier then had to type a password many did not remember, and four wrong tries lock the
/// account for 30 minutes.
bool carriesSession(String url) {
  if (isPublicAuthCall(url)) return false;
  final path = Uri.tryParse(url)?.path ?? url;
  return path.startsWith('/api/') || (path.contains('/api/') && !path.startsWith('/media/'));
}

class _AuthInterceptor extends Interceptor {
  final Ref _ref;
  _AuthInterceptor(this._ref);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final token = carriesSession(options.path) ? await sessionStorage.getToken() : null;
    if (token != null) {
      // B-151: a token past its 24h life is refused by the server anyway — end the session
      // here, without a network round trip, so the user lands on sign-in at once.
      if (isJwtExpired(token)) {
        await sessionStorage.clear();
        endSession(_ref.container, 'TOKEN_EXPIRED');
        handler.reject(DioException(
          requestOptions: options,
          error: ApiException('Session expired — sign in again', 401, const {'data': 'TOKEN_EXPIRED'}),
          type: DioExceptionType.cancel,
        ));
        return;
      }
      options.headers['Authorization'] = 'Bearer $token';
    }
    // Operational-logging context — recorded by the server request log.
    options.headers.addAll(DeviceContext.headers);
    // PROD-106: this app renews its session every few minutes, so the server may end it after 2 hours unused.
    options.headers[SessionRenewal.header] = '1';
    final entityId = await sessionStorage.getCurrentEntityId();
    if (entityId != null) options.headers['X-Entity-Id'] = entityId;
    final entityType = await sessionStorage.getCurrentEntityType();
    if (entityType != null) {
      options.headers['X-Client-Surface'] = surfaceForEntityType(entityType);
    }
    handler.next(options);
  }

  // UX-79: the connectivity signal is DERIVED here rather than read from a
  // platform plugin — a response of any status proves the server is reachable,
  // which is the only fact the offline strip claims. Runs once per logical
  // request: a retried GET resolves through this interceptor exactly once.
  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    _ref.read(connectivityProvider.notifier).recordReachedServer();
    // PROD-081: a session in use renews itself in the background once it is a few hours old.
    final sent = response.requestOptions.headers['Authorization'];
    if (sent is String && sent.startsWith('Bearer ') && !response.requestOptions.path.endsWith(Endpoints.authRenew)) {
      final token = sent.substring(7);
      if (SessionRenewal.due(token)) unawaited(SessionRenewal.maybeRenew(token, _renew));
    }
    handler.next(response);
  }

  Future<String?> _renew() async {
    final r = await _ref.read(apiClientProvider).post(Endpoints.authRenew);
    final body = r.data;
    return body is Map && body['token'] is String ? body['token'] as String : null;
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    // End the session on a 401 (expired / SESSION_SUPERSEDED) OR the working-hours
    // 403 (the account window closed mid-session): clear and tick the invalidation
    // signal so AuthController rebuilds and the router bounces to /login. A plain
    // 403 (forbidden action) does NOT end the session.
    // UX-79 — see onResponse. This is the "no response at all" half of the
    // signal, and it runs once per logical request: _RetryInterceptor only calls
    // handler.next once its attempts are exhausted, and rejects (skipping this)
    // for the intermediate ones.
    if (err.response != null) {
      _ref.read(connectivityProvider.notifier).recordReachedServer();
    } else {
      _ref.read(connectivityProvider.notifier).recordTransportFailure(err.type);
    }
    final code = err.response?.statusCode;
    final data = answered(err.response?.data);
    // B-151: the server now answers 401 to ANY call without a valid session. Only a call
    // that carried our token can mean "the session we had is over" — a pre-login call
    // getting 401 must not pop the session-ended dialog over the sign-in screen.
    // PROD-105: and only one of our own API calls — a file host's 401 says nothing about the session.
    final sentToken = err.requestOptions.headers.containsKey('Authorization') && carriesSession(err.requestOptions.path);
    final sessionEnded = (code == 401 && sentToken) ||
        (code == 403 && data is Map && data['data'] == 'OUTSIDE_WORKING_HOURS');
    if (sessionEnded) {
      await sessionStorage.clear();
      endSession(_ref.container, data is Map && data['data'] is String ? data['data'] as String : null);
    } else if (code == 401 && carriesSession(err.requestOptions.path)) {
      _ref.read(sessionMissingProvider.notifier).state++;
    }
    // A null response = the request never reached the server (timeout, refused,
    // offline). The server log can't see these, so report from the client.
    // Guard the log path so a failing report can't loop.
    final path = err.requestOptions.path;
    if (err.response == null && !path.contains('/api/logs/')) {
      // PROD-183: a call this app stopped itself in [onRequest], because its session was over, never left the phone. As
      // «Network error» these were more than half of all error reports. They still go out, under their own name.
      final sessionOver = err.type == DioExceptionType.cancel;
      unawaited(ClientLogReporter.report(
        level: sessionOver ? 'INFO' : 'ERROR',
        errorType: sessionOver ? 'SessionEnded' : err.type.toString(),
        message: sessionOver ? 'The session was over, so the call was not sent' : err.message ?? 'Network error',
        path: path,
        action: sessionOver ? 'sessionEnded' : 'networkFailure',
      ));
    }
    final msg = data is Map && data['message'] != null ? data['message'] as String : err.message ?? 'Unknown error';
    handler.reject(
      DioException(requestOptions: err.requestOptions, error: ApiException(msg, err.response?.statusCode, data), response: err.response, type: err.type),
    );
  }

  /// What the server answered. A file is asked for as bytes ([ApiClient.getBytes]), and then a refusal comes as bytes
  /// too: read as it is, its words never reached the page (PROD-212).
  static Object? answered(Object? data) {
    if (data is! List<int>) return data;
    try {
      return jsonDecode(utf8.decode(data));
    } catch (_) {
      return data;
    }
  }
}

/// Retries idempotent GET requests on transport errors with exponential
/// back-off. The retry/delay decision is delegated to [retryDelay].
///
/// On success the resolved response bypasses the rest of the interceptor chain.
/// On exhausted retries [handler.next] is called so [_AuthInterceptor.onError]
/// (the next interceptor in reverse order) runs exactly once for the final
/// failure — handling session-end and client-side transport-error reporting.
/// Intermediate failures caught from inner [_dio.fetch] calls use
/// [handler.reject] to skip re-running [_AuthInterceptor.onError] a second time.
class _RetryInterceptor extends Interceptor {
  final Dio _dio;
  static const String _attemptKey = '_retry_attempt';

  _RetryInterceptor(this._dio);

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final attempt = (err.requestOptions.extra[_attemptKey] as int?) ?? 1;
    final delay = retryDelay(
      method: err.requestOptions.method,
      hasResponse: err.response != null,
      errorType: err.type,
      attempt: attempt,
    );
    if (delay == null) {
      // Not retrying — let _AuthInterceptor.onError handle it.
      handler.next(err);
      return;
    }
    await Future<void>.delayed(delay);
    final opts = err.requestOptions;
    opts.extra[_attemptKey] = attempt + 1;
    try {
      // Re-issue through the full interceptor chain so _AuthInterceptor stamps
      // a fresh token. On success, resolve directly (skip remaining chain).
      handler.resolve(await _dio.fetch<dynamic>(opts));
    } on DioException catch (retryErr) {
      // The inner fetch already ran through the full error chain (including
      // _AuthInterceptor.onError which wrapped the error). Use reject — not
      // next — to propagate without running _AuthInterceptor.onError again.
      handler.reject(retryErr);
    }
  }
}

class ApiClient {
  final Dio _dio;

  ApiClient(this._dio);

  Future<String> get baseUrl async => sessionStorage.getBaseUrl();

  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    final base = await baseUrl;
    return _dio.get('$base$path', queryParameters: params);
  }

  /// PROD-130: the calls whose honest answer can take longer than the usual 15 seconds, and how long to wait for
  /// each. Applying a price sheet to every agent is ONE request for thousands of prices; the page used to give up on
  /// it and say «مشكلة في الاتصال» while the server went on and finished. (The load balancer waits 5 minutes.)
  static const Map<String, Duration> patientPosts = {
    Endpoints.pricingSetBulk: Duration(minutes: 3),
    // PROD-171: our server waits up to 23 seconds for Al-Rabiaa.
    Endpoints.liveActivation: Duration(seconds: 30),
    Endpoints.liveActivationReceiver: Duration(seconds: 30),
  };

  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    final base = await baseUrl;
    final wait = patientPosts[path];
    return _dio.post('$base$path',
        data: data, queryParameters: params, options: wait == null ? null : Options(receiveTimeout: wait));
  }

  Future<Response<dynamic>> put(String path, {dynamic data, Map<String, dynamic>? params}) async {
    final base = await baseUrl;
    return _dio.put('$base$path', data: data, queryParameters: params);
  }

  Future<Response<dynamic>> delete(String path, {Map<String, dynamic>? params, dynamic data}) async {
    final base = await baseUrl;
    return _dio.delete('$base$path', queryParameters: params, data: data);
  }

  /// Download raw bytes (e.g. a TXT batch export). Uses [ResponseType.bytes] so
  /// Dio does not attempt JSON decoding — returns the raw body as [Uint8List].
  Future<Uint8List> getBytes(String path,
      {Map<String, dynamic>? params}) async {
    final base = await baseUrl;
    final response = await _dio.get<List<int>>(
      '$base$path',
      queryParameters: params,
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? []);
  }

  T unwrap<T>(Response<dynamic> r, T Function(dynamic) parse) {
    final body = r.data;
    if (body is Map) {
      final bodyStatus = (body['status'] as num?)?.toInt();
      if (bodyStatus != null && (bodyStatus < 200 || bodyStatus >= 300)) {
        throw ApiException(body['message'] as String? ?? 'Request failed', r.statusCode);
      }
      if (body.containsKey('data') && body['data'] != null) {
        return parse(body['data']);
      }
    }
    return parse(body);
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(dioProvider));
});
