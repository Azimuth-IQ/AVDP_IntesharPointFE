import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';

import '../../features/suppliers/rabiaa_kit.dart' show loadAppFonts;

/// PROD-210: the font of prices and serial numbers has no Arabic letters. In a browser «د.ع» beside a price was a row
/// of empty squares until a font arrived from Google's server; our own font, which the page already has, draws it now.
void main() {
  setUpAll(loadAppFonts);

  double wide(String text, TextStyle style) {
    final p = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.rtl)..layout();
    addTearDown(p.dispose);
    return p.width;
  }

  test('every Arabic letter beside a number is drawn by the font the page brings along', () {
    final ours = TextStyle(fontFamily: 'CodecPro', fontSize: 20, fontWeight: IntesharType.mono(20).fontWeight, letterSpacing: 0);
    for (final word in ['د.ع', 'الإجمالي', 'كرت', 'مستخدم', 'متاح']) {
      for (final letter in word.split('').where((l) => l != '.')) {
        expect(wide(letter, IntesharType.mono(20)), closeTo(wide(letter, ours), 0.01), reason: letter);
      }
    }
  });

  test('digits keep the font in which they stand under each other', () {
    final widths = {for (final d in '0123456789'.split('')) wide(d, IntesharType.mono(20))};
    expect(widths, hasLength(1));
  });
}
