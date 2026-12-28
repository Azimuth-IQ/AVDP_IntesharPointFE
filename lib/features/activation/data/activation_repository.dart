import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/activation/domain/activation.dart';

/// PROD-171: a card put on the customer's receiver, through our server.
class ActivationRepository {
  final ApiClient _api;

  /// Between two questions about the same try, and how long to go on asking.
  final Duration pause;
  final Duration patience;
  ActivationRepository(this._api, {this.pause = const Duration(seconds: 2), this.patience = const Duration(seconds: 60)});

  /// Whether this shop can do it. A server that has never heard of it says no by itself.
  Future<bool> on() async {
    try {
      return _api.unwrap(await _api.get(Endpoints.liveActivation), (d) => (d as Map)['on'] == true);
    } catch (_) {
      return false;
    }
  }

  /// Asks about a receiver; no card is involved.
  Future<ActivationAnswer> check(String receiver) async =>
      _api.unwrap(await _api.post(Endpoints.liveActivationReceiver, data: {'receiver': receiver}), _answer);

  /// Puts the card on the receiver. The try has an id: when its answer is lost on the way, or the server is still
  /// waiting for it, the same try is asked about again, and the server never sends one try twice. Throws only when the
  /// server refused to try at all.
  Future<ActivationAnswer> activate({required String receiver, required String code, String? saleId}) async {
    final body = {'ref': _newRef(), 'receiver': receiver, 'code': code, 'saleId': ?saleId};
    final since = Stopwatch()..start();
    var lost = false; // an answer went missing: the card may be on the receiver, whatever is said after that
    while (true) {
      try {
        final answer = _api.unwrap(await _api.post(Endpoints.liveActivation, data: body), _answer);
        if (answer.result != ActivationResult.working) return answer;
      } catch (e) {
        final status = ApiException.from(e)?.statusCode;
        if (status != null && status < 500) {
          if (lost) return const ActivationAnswer(ActivationResult.unsure);
          rethrow;
        }
        lost = true;
      }
      if (since.elapsed >= patience) return const ActivationAnswer(ActivationResult.unsure);
      await Future<void>.delayed(pause);
    }
  }

  static ActivationAnswer _answer(dynamic d) => ActivationAnswer.fromJson((d as Map).cast<String, dynamic>());

  static String _newRef() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32).toRadixString(16)}';
}

final activationRepositoryProvider = Provider<ActivationRepository>((ref) => ActivationRepository(ref.watch(apiClientProvider)));

/// Read once for each opening of the shop's home, and again when it is pulled down.
final activationOnProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(activationRepositoryProvider).on());
