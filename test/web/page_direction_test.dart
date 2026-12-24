import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = File('web/index.html').readAsStringSync();

  // UX-154: the document says it is Arabic, for screen readers and the browser's translate offer.
  test('the page is marked as Arabic', () => expect(page, contains('<html lang="ar" dir="rtl">')));

  // 24 Dec: with `dir="rtl"` alone, a picture Flutter shows as a web element landed one page-width to the right of its
  // place, so Nojoom's cards had an empty spot. Flutter places that layer from the left edge.
  test('the layer Flutter puts web elements in is left-to-right', () {
    expect(page, contains('flt-glass-pane { direction: ltr; }'));
  });
}
