import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // The page without its comments: they explain what must not be written here.
  final page = File('web/index.html').readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

  // UX-154: the document says it is Arabic, for screen readers and the browser's translate offer.
  test('the page is marked as Arabic', () => expect(page, contains('<html lang="ar">')));

  // Flutter expects a left-to-right page and draws Arabic from the right by itself. `dir="rtl"` put pictures from other
  // sites (Al-Rabiaa's cards) one page-width to the right (24 Dec); a rule that turned only Flutter's own layer back
  // left the whole page white on every iPhone (29 Dec, PROD-180).
  test('the page sets no direction', () {
    expect(page, isNot(contains(RegExp(r'\bdir\s*=', caseSensitive: false))));
    expect(page, isNot(contains(RegExp(r'direction\s*:', caseSensitive: false))));
  });

  test('the page has no rule about the layers Flutter makes', () => expect(page, isNot(contains('flt-'))));
}
