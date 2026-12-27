import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/core/utils/image_decode.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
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

/// The band under the picture: room for two lines of the name, or three smaller ones, so
/// «آسياسيل ٥٠٠٠ دينار» never loses its denomination (UX-52).
const double kPosTileBandHeight = 50;


/// Columns of both POS grids (companies, then a company's card types). Three on a phone-sized
/// terminal, as the client asked on 2026-09-28 and as in the example.
int posGridColumns(ScreenSize size) => switch (size) {
      ScreenSize.desktop => 4,
      ScreenSize.tablet => 3,
      ScreenSize.mobile => 3,
    };

/// Row height for a POS grid [width] wide with [columns] columns and [spacing] between them.
double posTileExtent(double width, int columns, {double spacing = 12}) {
  final tileWidth = (width - spacing * (columns - 1)) / columns;
  return tileWidth * kPosTilePictureRatio + kPosTileBandHeight;
}

class PosPictureTile extends StatelessWidget {
  final String name;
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
                height: kPosTileBandHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Center(child: _Name(name)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The name under the picture. When two lines cannot hold it, it goes to three smaller ones: the end of a name is
/// what tells two cards apart («Nojoom Alrabiaa 1 Month», «… 6 Month», PROD-133).
class _Name extends StatelessWidget {
  final String name;
  const _Name(this.name);

  @override
  Widget build(BuildContext context) {
    TextStyle style(double size) => IntesharType.codec(
          color: Theme.of(context).colorScheme.onSurface,
          size: size,
          height: 1.15,
          w: FontWeight.w700,
          letterSpacing: -0.2,
        );
    // An English name keeps its order on the Arabic page: «1 Month …», not «Month … 1».
    final reads = readingDirection(name) ?? Directionality.of(context);
    return LayoutBuilder(builder: (context, box) {
      final two = TextPainter(
        text: TextSpan(text: name, style: DefaultTextStyle.of(context).style.merge(style(14))),
        maxLines: 2,
        textAlign: TextAlign.center,
        textDirection: reads,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final long = two.didExceedMaxLines;
      two.dispose();
      return Text(
        name,
        maxLines: long ? 3 : 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        textDirection: reads,
        // Three lines fill the band as they are: with the device's larger text the last one would be cut.
        textScaler: long ? TextScaler.noScaling : null,
        style: style(long ? 12 : 14),
      );
    });
  }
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

/// PROD-057: «بطاقات | تعبئة رصيد | باقات» under a company's name, the part on screen in the brand's colour.
class PosPartBar extends StatelessWidget {
  final List<PosPart> parts;
  final PosPart selected;
  final ValueChanged<PosPart> onSelected;
  const PosPartBar({super.key, required this.parts, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brand = context.tones.brand;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(IntesharRadii.lg)),
      child: Row(children: [
        for (final part in parts)
          Expanded(
            child: Semantics(
              button: true,
              selected: part == selected,
              child: InkWell(
                key: ValueKey('pos-part-${part.name}'),
                borderRadius: BorderRadius.circular(IntesharRadii.md),
                onTap: () => onSelected(part),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: part == selected ? brand : null,
                    borderRadius: BorderRadius.circular(IntesharRadii.md),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(part.label(ar),
                        maxLines: 1,
                        style: IntesharType.codec(
                            size: 16,
                            w: part == selected ? FontWeight.w900 : FontWeight.w700,
                            color: part == selected ? legibleOn(brand) : cs.onSurfaceVariant)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// PROD-057: a credit top-up without a picture shows its amount, which is all that tells one from another.
class PosAmountArt extends StatelessWidget {
  final num amount;
  const PosAmountArt({super.key, required this.amount});

  @override
  Widget build(BuildContext context) => _BrandArt(
        // It shrinks to fit: «100,000» on a small tile.
        builder: (ink) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(Formatters.money(amount),
                textDirection: TextDirection.ltr, style: IntesharType.display(30, color: ink, w: IntesharWeight.black)),
          ),
        ),
      );
}

/// PROD-057: a bundle or a family without a picture of its own has its words on the tile, as Asiacell's cards do:
/// «ماكس كارد», «50 GB شهرية». Never another one's picture: those carry an amount.
class PosWordsArt extends StatelessWidget {
  final String words;
  const PosWordsArt({super.key, required this.words});

  @override
  Widget build(BuildContext context) => _BrandArt(
        builder: (ink) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(inTwoLines(words),
                textAlign: TextAlign.center,
                textDirection: readingDirection(words) ?? Directionality.of(context),
                style: IntesharType.display(26, color: ink, w: IntesharWeight.black)),
          ),
        ),
      );
}

/// [words] broken at the space nearest their middle, once they are too long for one line of a tile.
String inTwoLines(String words) {
  final text = words.trim();
  if (text.length <= 7) return text;
  final middle = text.length / 2;
  var cut = -1;
  for (var i = text.indexOf(' '); i >= 0; i = text.indexOf(' ', i + 1)) {
    if (cut < 0 || (i - middle).abs() < (cut - middle).abs()) cut = i;
  }
  return cut < 0 ? text : '${text.substring(0, cut)}\n${text.substring(cut + 1)}';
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
