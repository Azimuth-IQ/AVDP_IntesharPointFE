import 'package:flutter/widgets.dart';

final _firstLetter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]');

/// The way [text] reads by itself: the way of its first letter. Null when it has none (a number reads as the page does).
TextDirection? readingDirection(String text) {
  final letter = _firstLetter.stringMatch(text);
  if (letter == null) return null;
  return _rightToLeft.hasMatch(letter) ? TextDirection.rtl : TextDirection.ltr;
}

/// A card's name or a notice, which may be written in the other language than the page.
///
/// Drawn the page's way, a number or a mark at its ends lands on the wrong side: the shop read «Month Qamar Alnawaris 1»
/// for «1 Month Qamar Alnawaris» on the Arabic page, and an Arabic notice lost its « » on the English one (PROD-133).
/// Here the text keeps its own order and still starts on the page's side.
class OwnDirectionText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Null = from the page's side.
  final TextAlign? textAlign;
  final TextScaler? textScaler;

  const OwnDirectionText(this.text, {super.key, this.style, this.maxLines, this.overflow, this.textAlign, this.textScaler});

  @override
  Widget build(BuildContext context) {
    final page = Directionality.of(context);
    return Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textScaler: textScaler,
      textDirection: readingDirection(text) ?? page,
      textAlign: textAlign ?? (page == TextDirection.rtl ? TextAlign.right : TextAlign.left),
    );
  }
}
