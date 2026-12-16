import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/return_to.dart';

/// PROD-110 (Ahmed, 12 Dec): a refresh on the website returned to System Activity. The page is carried through
/// /splash and opened again — only for the same kind of account.
void main() {
  test('the page asked for is remembered through /splash', () {
    expect(splashFor('/hq/batch'), '/splash?from=%2Fhq%2Fbatch');
    expect(splashFor('/hq/entities?type=AGENT1'), '/splash?from=${Uri.encodeComponent('/hq/entities?type=AGENT1')}');
    expect(splashFor('/login'), '/splash');
    expect(splashFor('/'), '/splash');
  });

  test('HQ goes back to its page after the refresh', () {
    expect(returnTo('/hq/home', '/hq/batch'), '/hq/batch');
    expect(returnTo('/hq/home', '/hq/entities?type=AGENT1'), '/hq/entities?type=AGENT1');
  });

  test('a page of another account kind, or nothing, goes home', () {
    expect(returnTo('/agent1/home', '/hq/batch'), '/agent1/home');
    expect(returnTo('/pos/home', '/hq/home'), '/pos/home');
    expect(returnTo('/hq/home', null), '/hq/home');
    expect(returnTo('/hq/home', '/splash'), '/hq/home');
    expect(returnTo('/hq/home', 'https://evil.example/hq/x'), '/hq/home');
    expect(returnTo('/hq/home', '//evil.example/hq/x'), '/hq/home');
  });

  // PROD-110 follow-up (16 Dec): the router built after the sign-in check starts on a bare /splash (Flutter web resets
  // its opening address to "/"), so the page must be remembered without the ?from=.
  group('the page is remembered even when the new router starts on a bare /splash', () {
    setUp(resetRemembered);
    tearDown(resetRemembered);

    test('a new tab on /hq/entities lands there, not home', () {
      splashFor('/hq/entities'); // the first router, while the sign-in check runs
      expect(returnToRemembered('/hq/home', null), '/hq/entities');
    });

    test('the router and the splash page may both ask', () {
      splashFor('/hq/batch');
      expect(returnToRemembered('/hq/home', null), '/hq/batch');
      expect(returnToRemembered('/hq/home', null), '/hq/batch');
    });

    test('remembered for 2 minutes, then a later sign-in goes home', () {
      var now = DateTime(2026, 12, 16, 17);
      rememberClock = () => now;
      addTearDown(() => rememberClock = DateTime.now);
      splashFor('/hq/batch');
      now = now.add(const Duration(seconds: 90));
      expect(rememberedPage, '/hq/batch');
      now = now.add(const Duration(seconds: 31));
      expect(rememberedPage, isNull);
      expect(returnToRemembered('/hq/home', null), '/hq/home');
    });

    test('another account kind still goes home', () {
      splashFor('/hq/batch');
      expect(returnToRemembered('/agent1/home', null), '/agent1/home');
    });
  });
}
