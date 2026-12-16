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
}
