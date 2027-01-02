import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// PROD-213: what stands on the picture of a sold card that a shop sends its customer.
///
/// Texts only: the two pages that may hold a sold card's code fill them in (PROD-167). What HQ's template keeps off the
/// receipt is null here and stays off the picture.
@immutable
class CardPicture {
  const CardPicture({
    required this.brand,
    required this.direction,
    required this.shop,
    required this.name,
    this.header,
    this.logoUrl,
    this.cardUrl,
    this.companyLogoUrl,
    this.company,
    this.price,
    this.codeLabel = '',
    this.code,
    this.qr,
    this.howTo,
    this.details = const [],
    this.footer,
  });

  /// The main agent's colour, and the logo nearest to the shop.
  final Color brand;
  final String? logoUrl;

  /// The way of the page: the shop's language.
  final TextDirection direction;

  /// HQ's own line above the shop's name, as on the receipt.
  final String? header;
  final String shop;

  /// The card type's own picture; the company's logo stands in for it.
  final String? cardUrl;
  final String? companyLogoUrl;
  final String? company;
  final String? name;
  final String? price;
  final String codeLabel;
  final String? code;
  final String? qr;
  final String? howTo;

  /// Serial number, expiry, receipt number.
  final List<({String label, String value})> details;
  final String? footer;
}

/// The picture as a JPEG. Nothing of it goes to our server: the shop's own device draws it from what it shows already.
typedef DrawCardPicture = Future<Uint8List> Function(CardPicture card);

final drawCardPictureProvider = Provider<DrawCardPicture>((_) => drawCardPicture);

/// 900 dots wide: sharp on a phone, and small enough to go out over a shop's own line.
const _scale = 2.5;

Future<Uint8List> drawCardPicture(CardPicture card) async {
  final (logo, art) = await (_load(card.logoUrl, 160), _load(card.cardUrl, CardPictureView.artBox.width)).wait;
  final company = art == null ? await _load(card.companyLogoUrl, 160) : null;

  // Laid out and painted off the screen, in a tree of its own.
  final boundary = RenderRepaintBoundary();
  final view = RenderView(
    view: WidgetsBinding.instance.platformDispatcher.views.first,
    configuration: const ViewConfiguration(
        logicalConstraints: BoxConstraints(maxWidth: CardPictureView.width, maxHeight: 4000)),
    child: RenderPositionedBox(alignment: Alignment.topLeft, child: boundary),
  );
  final pipeline = PipelineOwner()..rootNode = view;
  view.prepareInitialFrame();
  final focus = FocusManager();
  final tree = BuildOwner(focusManager: focus);
  final ui.Image drawn;
  final int height;
  try {
    final root = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: CardPictureView(card, logo: logo, art: art, companyLogo: company),
    ).attachToRenderTree(tree);
    tree
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    drawn = await boundary.toImage(pixelRatio: _scale);
    height = (boundary.size.height * _scale).floor(); // its last row may be half empty: a grey line in a JPEG
  } finally {
    focus.dispose();
    for (final picture in [logo, art, company]) {
      picture?.dispose();
    }
  }
  final width = drawn.width;
  final dots = await drawn.toByteData();
  drawn.dispose();
  return compute(_jpeg, (Uint8List.sublistView(dots!), width, height));
}

/// Off the UI isolate: a terminal needs a moment for it.
Uint8List _jpeg((Uint8List, int, int) job) {
  final (dots, width, height) = job;
  return img.encodeJpg(
    img.Image.fromBytes(
      width: width,
      height: height,
      bytes: dots.buffer,
      bytesOffset: dots.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    ),
    quality: 85,
    chroma: img.JpegChroma.yuv420,
  );
}

/// Null when there is none, when it doesn't come in time, or when a browser may not read it: another site's picture can be
/// shown there, not drawn into ours (Al-Rabiaa's).
Future<ui.Image?> _load(String? url, double width) async {
  if (url == null || url.trim().isEmpty) return null;
  final done = Completer<ui.Image?>();
  void finish(ui.Image? Function() picture) {
    if (done.isCompleted) return;
    ui.Image? got;
    try {
      got = picture();
    } catch (_) {}
    done.complete(got);
  }

  final stream = ResizeImage(netPictureProvider(url.trim()), width: (width * _scale).round())
      .resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((info, _) {
    finish(() => info.image.clone());
    info.dispose();
  }, onError: (_, _) => finish(() => null));
  stream.addListener(listener);
  final late = Timer(const Duration(seconds: 3), () => finish(() => null));
  try {
    return await done.future;
  } finally {
    late.cancel();
    stream.removeListener(listener);
  }
}

/// The picture itself, [width] wide and as high as it needs: the main agent's colour and logo with the shop's name, the
/// card, its code in a frame, and how to use it beside the QR.
class CardPictureView extends StatelessWidget {
  const CardPictureView(this.card, {super.key, this.logo, this.art, this.companyLogo});

  static const width = 360.0;

  /// The most room the card's picture takes.
  static const artBox = Size(244, 183);

  final CardPicture card;
  final ui.Image? logo;
  final ui.Image? art;
  final ui.Image? companyLogo;

  @override
  Widget build(BuildContext context) {
    final qr = _qr();
    final name = card.name ?? '';
    return Directionality(
      textDirection: card.direction,
      child: DefaultTextStyle(
        style: IntesharType.codec(size: 13, color: IntesharColors.ink, height: 1.35),
        textAlign: TextAlign.center,
        child: ColoredBox(
          color: Colors.white,
          child: SizedBox(
            width: width,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _top(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (card.company case final company?)
                    Text(company,
                        textDirection: readingDirection(company),
                        style: const TextStyle(fontWeight: IntesharWeight.bold, color: IntesharColors.inkSoft)),
                  if (name.isNotEmpty)
                    Text(name,
                        textDirection: readingDirection(name),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: name.length > 34 ? 18 : 23, fontWeight: FontWeight.w900, height: 1.25)),
                  if (card.price case final price?)
                    Text(price, style: IntesharType.mono(15, color: contrastAdjusted(card.brand, Colors.white), w: kMonoHeaviest)),
                  if (card.code case final code?) ...[const SizedBox(height: 12), _code(code)],
                  if (qr != null || card.howTo != null || card.details.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _use(qr),
                  ],
                  if (card.footer case final footer?) ...[
                    const SizedBox(height: 14),
                    const SizedBox(height: 1, child: ColoredBox(color: IntesharColors.hairline)),
                    const SizedBox(height: 10),
                    Text(footer,
                        textDirection: readingDirection(footer),
                        style: const TextStyle(fontSize: 11.5, color: IntesharColors.inkSoft)),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// The agent's colour reaches down behind the upper part of the card.
  Widget _top() {
    final picture = art ?? companyLogo;
    final Size? size = picture == null
        ? null
        : applyBoxFit(BoxFit.contain, Size(picture.width.toDouble(), picture.height.toDouble()),
                art != null ? artBox : const Size(150, 84))
            .destination;
    final frame = art != null ? 4.0 : 16.0;
    return Stack(children: [
      Positioned.fill(
        bottom: size == null ? 0 : (size.height + 2 * frame) * 0.55,
        child: ColoredBox(color: card.brand),
      ),
      SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, size == null ? 14 : 0),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (logo != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(IntesharRadii.md)),
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: RawImage(image: logo, height: 38, fit: BoxFit.contain),
                ),
                const SizedBox(width: 12),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: logo == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    for (final (line, big) in [(card.header ?? '', true), (card.shop, card.header == null)])
                      if (line.isNotEmpty)
                        Text(line,
                            textAlign: logo == null ? null : TextAlign.start,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: big ? 16 : 13,
                                fontWeight: big ? FontWeight.w900 : IntesharWeight.bold,
                                height: 1.25,
                                color: legibleOn(card.brand))),
                  ],
                ),
              ),
            ]),
            if (size != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: EdgeInsets.all(frame),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(IntesharRadii.lg),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(art != null ? IntesharRadii.lg - frame : 0),
                  child: RawImage(image: picture, width: size.width, height: size.height, fit: BoxFit.fill),
                ),
              ),
            ],
          ]),
        ),
      ),
    ]);
  }

  /// On one line, whatever its length: a broken code is read back wrong. Only a code as long as a link is broken.
  Widget _code(String code) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: Color.alphaBlend(card.brand.withValues(alpha: 0.10), Colors.white),
          border: Border.all(color: IntesharColors.ink, width: 1.5),
          borderRadius: BorderRadius.circular(IntesharRadii.md),
        ),
        child: Column(children: [
          if (card.codeLabel.isNotEmpty)
            Text(card.codeLabel, style: const TextStyle(fontSize: 12, color: IntesharColors.inkSoft)),
          const SizedBox(height: 2),
          if (code.length > 32)
            Text(code, textDirection: TextDirection.ltr, style: IntesharType.mono(14, w: kMonoHeaviest))
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(code,
                  maxLines: 1,
                  textDirection: TextDirection.ltr,
                  style: IntesharType.mono(30, w: kMonoHeaviest, letterSpacing: 2)),
            ),
        ]),
      );

  /// How to use the card and its numbers, with the QR beside them.
  Widget _use(Widget? qr) {
    final numbers = [
      for (final line in card.details)
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(line.label, style: const TextStyle(fontSize: 11.5, color: IntesharColors.inkSoft)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(line.value,
                maxLines: 1, textDirection: TextDirection.ltr, style: IntesharType.mono(14, w: FontWeight.w700)),
          ),
        ]),
    ];
    final words = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (card.howTo case final howTo?) ...[
        Text(howTo,
            textAlign: card.direction == TextDirection.rtl ? TextAlign.right : TextAlign.left,
            textDirection: readingDirection(howTo),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        if (numbers.isNotEmpty) const SizedBox(height: 8),
      ],
      if (qr == null)
        Wrap(spacing: 24, runSpacing: 8, children: numbers)
      else
        // One under the other, each squeezed into the room beside the QR: a long serial number ran over the edge.
        for (final (i, number) in numbers.indexed) ...[if (i > 0) const SizedBox(height: 8), number],
    ]);
    if (qr == null) return words;
    if (card.howTo == null && numbers.isEmpty) return Center(child: qr);
    return Row(children: [Expanded(child: words), const SizedBox(width: 16), qr]);
  }

  /// Dark on white whatever the agent's colour: it is there to be scanned. None when its text doesn't fit one.
  Widget? _qr() {
    final data = card.qr ?? '';
    if (data.isEmpty) return null;
    try {
      final code = QrPainter(
          data: data, version: QrVersions.auto, errorCorrectionLevel: QrErrorCorrectLevel.M, gapless: true);
      return CustomPaint(size: const Size.square(128), painter: code);
    } catch (_) {
      return null;
    }
  }
}
