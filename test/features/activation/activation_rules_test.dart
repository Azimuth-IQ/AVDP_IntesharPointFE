import 'package:dio/dio.dart' show DioException, DioExceptionType, RequestOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/activation/data/activation_repository.dart';
import 'package:inteshar/features/activation/domain/activation.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-171: telling a receiver from a card, and a try whose answer gets lost on the way.
const receiverQr = 'q7V2mZ0rT1xYb8KdLw5sNf3hJc9uPa6gEi4oRt2vQy7zWx1mBn8lKj5hGf3dSaC6d=';

void main() {
  group('what was typed or scanned', () {
    test('a User ID, however it is typed', () {
      for (final typed in ['63AC86150000EC39', '63ac86150000ec39', ' 63AC 8615 0000 EC39 ', '63:AC:86:15:00:00:EC:39', '٦٣AC٨٦١٥٠٠٠٠EC٣٩']) {
        expect(userIdIn(typed), '63AC86150000EC39', reason: typed);
      }
      for (final typed in ['', '63AC86150000EC3', '63AC86150000EC390', '63AC86150000EC3G', '4821759036']) {
        expect(userIdIn(typed), isNull, reason: typed);
      }
    });

    test('a receiver\'s QR is one long sealed word, or the User ID', () {
      expect(isReceiverQr(receiverQr), isTrue);
      expect(isReceiverQr('63AC86150000EC39'), isTrue);
      for (final other in ['4821759036', '*133*4821759036#', 'https://nojoomalrabiaa.com/some/long/address', 'two words that are quite long', '']) {
        expect(isReceiverQr(other), isFalse, reason: other);
      }
    });

    test('a card\'s code as it is typed', () {
      expect(typedCode('4821759036'), '4821759036');
      expect(typedCode(' 4821 759-036 '), '4821759036');
      expect(typedCode('٤٨٢١٧٥٩٠٣٦'), '4821759036');
      for (final no in ['', '4821759', '48217590364821759', '48217A9036']) {
        expect(typedCode(no), isNull, reason: no);
      }
    });

    test('a card\'s code in its QR: alone, or inside what the template puts around it', () {
      expect(codeInQr('4821759036'), '4821759036');
      expect(codeInQr('*133*4821759036#'), '4821759036');
      expect(codeInQr('https://example.com/activate?code=4821759036'), '4821759036');
      expect(codeInQr('4821759036 5930174628'), isNull, reason: 'two numbers: which one is not ours to guess');
      expect(codeInQr('WIFI:S:shop;;'), isNull);
      expect(codeInQr(receiverQr), isNull);
    });
  });

  test('every answer of the server has its words, in both languages', () {
    const wire = ['ACTIVATED', 'RECEIVER_KNOWN', 'RECEIVER_UNKNOWN', 'RECEIVER_UNREADABLE', 'CODE_REFUSED', 'REFUSED', 'NOT_SENT', 'UNSURE', 'CODE_UNREADABLE', 'WORKING'];
    expect(ActivationResult.values.map((r) => r.wire), unorderedEquals(wire));
    for (final r in ActivationResult.values) {
      expect(ActivationResult.of(r.wire), r);
      for (final ar in [true, false]) {
        for (final w in [cardWords(r, ar: ar), receiverWords(r, ar: ar)]) {
          expect(w.title, isNotEmpty);
          expect(w.text, isNotEmpty);
          expect(RegExp(r'[\u0600-\u06FF]').hasMatch(w.title + w.text), ar, reason: '$r');
        }
      }
    }
    expect(ActivationResult.of('SOMETHING_NEW'), ActivationResult.unsure);
  });

  group('one try, one question to Al-Rabiaa', () {
    /// The server's answers to one try after another, the last one again and again.
    (FakeServer, ActivationRepository) server(List<Object? Function()> answers, {Duration patience = const Duration(seconds: 5)}) {
      var asked = 0;
      final s = FakeServer(answer: {
        Endpoints.liveActivation: (_) => answers[asked < answers.length ? asked++ : answers.length - 1](),
      });
      return (s, ActivationRepository(s, pause: Duration.zero, patience: patience));
    }

    Object? lost() => throw DioException(requestOptions: RequestOptions(), type: DioExceptionType.receiveTimeout);
    Object? refused(int status) => throw ApiException('TOO_MANY — too many tries', status);
    Map<String, Object?> says(String result) => {'result': result, 'said': null, 'details': null};

    Future<ActivationAnswer> activate(ActivationRepository repo) => repo.activate(receiver: receiverQr, code: '4821759036');

    test('an answer that was lost is asked for again, with the same id', () async {
      final (s, repo) = server([lost, () => says('WORKING'), () => says('ACTIVATED')]);
      expect((await activate(repo)).result, ActivationResult.activated);
      expect(s.posted, hasLength(3));
      expect(s.posted.map((p) => p.body['ref']).toSet(), hasLength(1));
      expect(s.posted.first.body['ref'], matches(RegExp(r'^[A-Za-z0-9-]{8,64}$')));
      await activate(repo);
      expect(s.posted.last.body['ref'], isNot(s.posted.first.body['ref']), reason: 'the next try is another one');
    });

    test('a refusal is thrown when nothing was sent, and says nothing about a try that was', () async {
      expect(activate(server([() => refused(429)]).$2), throwsA(isA<ApiException>()));
      expect((await activate(server([lost, () => refused(429)]).$2)).result, ActivationResult.unsure);
    });

    test('it does not ask for ever', () async {
      final (s, repo) = server([lost], patience: Duration.zero);
      expect((await activate(repo)).result, ActivationResult.unsure);
      expect(s.posted, hasLength(1));
    });

    test('a server that has never heard of it gives no button', () async {
      final s = FakeServer(data: {Endpoints.liveActivation: (_) => throw const ApiException('not found', 404)});
      expect(await ActivationRepository(s).on(), isFalse);
      expect(await ActivationRepository(FakeServer(data: {Endpoints.liveActivation: (_) => {'on': true}})).on(), isTrue);
      expect(await ActivationRepository(FakeServer(data: {Endpoints.liveActivation: (_) => {'on': false}})).on(), isFalse);
    });
  });
}
