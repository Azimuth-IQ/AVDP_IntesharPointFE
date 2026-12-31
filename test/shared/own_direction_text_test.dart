// PROD-133: Al-Rabiaa names its cards in English, some with the number first («1 Month Qamar Alnawaris»). On the Arabic
// page the shop read «Month Qamar Alnawaris 1»: a paragraph drawn right-to-left puts a leading number at the far end.
// The same happened to an Arabic notice on the English page, whose closing « » jumped to the other side.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pos/presentation/pos_tiles.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

/// Where the characters [from]–[to] of [text] stand on the screen.
Rect _place(WidgetTester tester, String text, int from, int to) {
  final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(text), matching: find.byType(RichText)));
  return MatrixUtils.transformRect(
      p.getTransformTo(null), p.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to)).first.toRect());
}

Future<void> _pump(WidgetTester tester, TextDirection page, Widget child) => tester.pumpWidget(MaterialApp(
      home: Directionality(textDirection: page, child: Center(child: SizedBox(width: 200, height: 220, child: child))),
    ));

void main() {
  test('a text reads the way of its first letter; a number has no way of its own', () {
    expect(readingDirection('1 Month Qamar Alnawaris'), TextDirection.ltr);
    expect(readingDirection('ZAIN زين 5000'), TextDirection.ltr);
    expect(readingDirection('5000 زين'), TextDirection.rtl);
    expect(readingDirection('«الانتشار»'), TextDirection.rtl);
    expect(readingDirection('5,000'), isNull);
    expect(readingDirection(''), isNull);
  });

  testWidgets('the shop\'s tile keeps the number in front of an English name on the Arabic page', (tester) async {
    const name = '1 Month Qamar';
    await _pump(
        tester,
        TextDirection.rtl,
        Builder(
            builder: (context) => PosPictureTile(
                name: name,
                fit: PosNameFit.of(context, const [name], 200),
                imageUrl: null,
                decodeWidth: 120,
                fallback: const ColoredBox(color: Colors.red),
                onTap: () {})));
    expect(_place(tester, name, 0, 1).right, lessThanOrEqualTo(_place(tester, name, 2, 3).left));
  });

  testWidgets('an English name of two lines still starts on the Arabic page\'s side', (tester) async {
    const name = '3 Months Qamar Alnawaris';
    await _pump(tester, TextDirection.rtl, const Align(alignment: Alignment.topRight, child: OwnDirectionText(name)));
    final page = tester.getRect(find.byType(Align).last);
    expect(_place(tester, name, 0, 1).left, greaterThan(page.left), reason: 'the first line is shorter than the page');
    expect(_place(tester, name, 0, name.indexOf(' Qamar')).right, moreOrLessEquals(page.right, epsilon: 15));
    expect(_place(tester, name, 0, 1).right, lessThanOrEqualTo(_place(tester, name, 2, 3).left));
  });
}
