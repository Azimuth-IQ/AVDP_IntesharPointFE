import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/image_decode.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:inteshar/core/images/net_picture.dart';

/// PROD-025 (the client's example, 22 Nov): a POS home tile is the picture, edge to edge, with only
/// the name under it — for a company and for a card type alike. The price, the "available" line and
/// the Sell button left the card-type tile: a tap opens the sale sheet, which shows the price and the
/// total before anything is sold (and PROD-013 already keeps stock counts off every screen).

/// The picture is never cut (23 Nov, the owner): it is drawn WHOLE in the 4:3 frame (contain, on white).
/// A 4:3 picture fills the frame edge to edge — the catalog's pictures are prepared at 4:3 (800×600);
/// any other shape shows whole with white above and below, or at the sides.

/// The picture's height is this share of the tile's width (4:3, as in the example).
const double kPosTilePictureRatio = 0.75;

/// Columns of both POS grids (companies, then a company's card types). Three on a phone-sized
/// terminal, as the client asked on 2026-09-28 and as in the example.
int posGridColumns(ScreenSize size) => switch (size) {
      ScreenSize.desktop => 4,
      ScreenSize.tablet => 3,
      ScreenSize.mobile => 3,
    };

/// The pictures of one page (the companies, or a company's cards) inside a scroll view: [width] wide, one tile per name.
class PosTileGrid extends StatelessWidget {
  final double width;
  final List<String> names;

  /// The tile of the name at this place; it hands [PosNameFit] on to its [PosPictureTile].
  final Widget Function(int index, PosNameFit fit, double tileWidth) tile;

  static const double spacing = 12;

  const PosTileGrid({super.key, required this.width, required this.names, required this.tile});

  @override
  Widget build(BuildContext context) {
    final columns = posGridColumns(context.screenSize);
    final tileWidth = (width - spacing * (columns - 1)) / columns;
    final fit = PosNameFit.of(context, names, tileWidth);
    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        mainAxisExtent: tileWidth * kPosTilePictureRatio + fit.band,
      ),
      delegate: SliverChildBuilderDelegate((_, i) => tile(i, fit, tileWidth), childCount: names.length),
    );
  }
}

/// PROD-197 (the client, 31 Dec: «ضهوره غير متناسق»): all the names of a page have one letter size and up to three lines,
/// and the band under every picture is the same. When a name of the page needs more (a narrow screen, the device's larger
/// text), the letters of all of them get smaller: the end of a name is what tells two cards apart («Nojoom Alrabiaa
/// 1 Month», «… 6 Month», PROD-133).
class PosNameFit {
  /// As drawn: the device's larger text is in it already.
  final double size;
  final Map<String, String> _broken;
  const PosNameFit._(this.size, this._broken);

  static const double _size = 13, _smallest = 9;
  static const int _lines = 3;
  static const double _lineHeight = 1.15;
  static const EdgeInsets _padding = EdgeInsets.symmetric(horizontal: 6, vertical: 4);

  /// The height under the picture: three lines of the name (each is drawn on whole pixels).
  double get band => _lines * (_lineHeight * size).ceilToDouble() + _padding.vertical;

  static TextStyle _style(double size, [Color? color]) => IntesharType.codec(
      color: color, size: size, height: _lineHeight, w: FontWeight.w700, letterSpacing: -0.2);

  factory PosNameFit.of(BuildContext context, Iterable<String> names, double tileWidth) {
    final base = DefaultTextStyle.of(context).style;
    final width = tileWidth - _padding.horizontal;
    var size = MediaQuery.textScalerOf(context).scale(_size);
    while (true) {
      final broken = _breaks(names, base.merge(_style(size)), width);
      if (broken != null || size <= _smallest) return PosNameFit._(size, broken ?? const {});
      size -= 0.5;
    }
  }

  /// The names that need a line break of ours at this size; null when one doesn't fit at all.
  static Map<String, String>? _breaks(Iterable<String> names, TextStyle style, double width) {
    ({bool words, bool lines}) fits(String text) {
      final p = TextPainter(text: TextSpan(text: text, style: style), maxLines: _lines, textDirection: TextDirection.ltr)
        ..layout(); // free of any width: laid out in the tile, a word that is cut in two counts as two
      final words = p.minIntrinsicWidth <= width;
      p.layout(maxWidth: width);
      final lines = !p.didExceedMaxLines;
      p.dispose();
      return (words: words, lines: lines);
    }

    final broken = <String, String>{};
    for (final name in names) {
      var fit = fits(name);
      if (!fit.words) {
        broken[name] = breakLongWords(name, (piece) => fits(piece).words);
        fit = fits(broken[name]!);
      }
      if (!fit.words || !fit.lines) return null;
    }
    return broken;
  }
}

/// [name] with a line break in each word that is wider than its tile, at a place where the eye breaks it too: after «_» or
/// «-», before a number, before a capital («KOREK_ | 10000IQD», «Google | 150000IQD», «Alkafeel | Omnnea»). Left alone,
/// the line ends in the middle of the number.
String breakLongWords(String name, bool Function(String piece) fits) {
  bool isIn(String c, String from, String to) => c.compareTo(from) >= 0 && c.compareTo(to) <= 0;
  bool small(String c) => isIn(c, 'a', 'z');
  bool capital(String c) => isIn(c, 'A', 'Z');
  bool digit(String c) => isIn(c, '0', '9');

  return name.split(' ').map((word) {
    if (word.isEmpty || fits(word)) return word;
    final lines = <String>[];
    var line = '', piece = word[0];
    void close() {
      if (line.isNotEmpty && !fits(line + piece)) {
        lines.add(line);
        line = '';
      }
      line += piece;
    }

    for (var i = 1; i < word.length; i++) {
      final before = word[i - 1], c = word[i];
      final joint = before == '_' ||
          before == '-' ||
          (small(before) && capital(c)) ||
          ((small(before) || capital(before)) && digit(c));
      if (joint) {
        close();
        piece = '';
      }
      piece += c;
    }
    close();
    return [...lines, line].join('\n');
  }).join(' ');
}

class PosPictureTile extends StatelessWidget {
  final String name;
  final PosNameFit fit;
  final String? imageUrl;

  /// Null = the tile cannot be tapped (the shop's balance does not cover one card).
  final VoidCallback? onTap;

  /// The most logical width the picture is drawn at — the decode size (see decodePx).
  final double decodeWidth;

  /// Drawn in the picture's place when there is no picture, or it fails to load.
  final Widget fallback;

  /// A short warning over the picture (e.g. «الرصيد لا يكفي»); the tile is washed out with it.
  final String? notice;

  const PosPictureTile({
    super.key,
    required this.name,
    required this.fit,
    required this.imageUrl,
    required this.onTap,
    required this.decodeWidth,
    required this.fallback,
    this.notice,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final url = (imageUrl ?? '').trim();
    final blocked = notice != null;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: blocked ? '$name — $notice' : name,
      excludeSemantics: true,
      child: PressableScale(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: blocked ? cs.surfaceContainerHighest : cs.surfaceContainer,
            borderRadius: BorderRadius.circular(IntesharRadii.lg),
            boxShadow: blocked ? const [] : IntesharShadows.elev1,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (url.isEmpty)
                      fallback
                    else
                      // White under the picture: company logos are drawn for a white page, and a
                      // transparent PNG must not pick up the dark theme's surface.
                      ColoredBox(
                        color: Colors.white,
                        child: NetPicture(
                          url,
                          fit: BoxFit.contain,
                          cacheWidth: decodePx(context, decodeWidth),
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) => fallback,
                          loadingBuilder: (ctx, child, progress) =>
                              progress == null ? child : ColoredBox(color: cs.surfaceContainerHighest),
                        ),
                      ),
                    if (blocked) ...[
                      // Washed out rather than an Opacity layer: the cashier must still read which
                      // card it is, and Opacity costs a saveLayer on the POS terminals' GPUs.
                      const ColoredBox(color: Color(0x80FFFFFF)),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: Center(child: _Notice(text: notice!)),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(
                height: fit.band,
                child: Padding(padding: PosNameFit._padding, child: Center(child: _Name(name, fit))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The name under the picture.
class _Name extends StatelessWidget {
  final String name;
  final PosNameFit fit;
  const _Name(this.name, this.fit);

  @override
  Widget build(BuildContext context) => Text(
        fit._broken[name] ?? name,
        maxLines: PosNameFit._lines,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        // An English name keeps its order on the Arabic page: «1 Month …», not «Month … 1».
        textDirection: readingDirection(name) ?? Directionality.of(context),
        textScaler: TextScaler.noScaling, // it is in the size already
        style: PosNameFit._style(fit.size, Theme.of(context).colorScheme.onSurface),
      );
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice({required this.text});

  @override
  Widget build(BuildContext context) {
    final warn = context.status.warn;
    // Two lines rather than an ellipsis: on a 100 dp tile «الرصيد لا يكفي» does not fit on one.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(IntesharRadii.sm),
        border: Border.all(color: warn),
      ),
      child: Text(
        text,
        maxLines: 2,
        textAlign: TextAlign.center,
        style: IntesharType.codec(size: 11, height: 1.15, w: FontWeight.w800, color: warn),
      ),
    );
  }
}

/// No company logo: the brand colour fills the picture area, with the company's first letter.
class PosLetterArt extends StatelessWidget {
  final String name;
  const PosLetterArt({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    return _BrandArt(
      builder: (ink) => Text(letter, style: IntesharType.display(36, color: ink, w: IntesharWeight.black)),
    );
  }
}

class _BrandArt extends StatelessWidget {
  final Widget Function(Color ink) builder;
  const _BrandArt({required this.builder});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mid = Color.lerp(cs.primary, cs.onPrimaryContainer, 0.5)!;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cs.primary, cs.onPrimaryContainer],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: builder(legibleOn(mid)),
    );
  }
}
