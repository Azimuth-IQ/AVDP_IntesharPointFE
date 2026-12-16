import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' show Generator;
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/app/theme.dart' show kMonoFamily, kMonoFallback;
import 'package:qr_flutter/qr_flutter.dart';

/// Renders a voucher receipt to a 1-bit-friendly raster.
///
/// **Why a raster and not ESC/POS text.** `Generator.text()` encodes with
/// Latin-1, so a single Arabic character throws
/// `Invalid argument (string): Contains invalid characters` — the receipt could
/// not be BUILT, let alone printed, for any real Iraqi content. Code pages
/// (CP864 / Windows-1256) would not save it either: they need every printer model
/// in the fleet to support the page AND the app to do Arabic shaping itself.
///
/// Flutter's text engine already does the hard parts — contextual letter forms,
/// RTL ordering, bidi runs mixing Arabic with Latin digits — so the receipt is
/// laid out here and shipped as pixels. That also makes CR-06's promise literal:
/// every printer receives the same bitmap, so the paper cannot differ by device.
///
/// The QR is drawn into the same bitmap rather than sent as an ESC/POS command,
/// so its size and position are ours too.
Future<img.Image> renderReceiptRaster({
  required int width,
  required List<ReceiptBlock> blocks,
}) async {
  // Pass 1: measure. Every block knows its own height at this width.
  for (final b in blocks) {
    b.measure(width);
  }
  final totalHeight = blocks.fold<double>(0, (sum, b) => sum + b.height);

  // Pass 2: paint onto white.
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final h = totalHeight.ceil().clamp(1, 20000);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  var y = 0.0;
  for (final b in blocks) {
    b.paint(canvas, width, y);
    y += b.height;
  }

  final picture = recorder.endRecording();
  final uiImage = await picture.toImage(width, h);
  // Perf (POS lag, 2026-10): read the pixels RAW. This used to have the engine
  // encode a PNG only to decode it again in pure Dart, and that decode plus the
  // grayscale pass ran on the UI isolate — which since Flutter 3.29 IS the Android
  // main thread, so the till froze for as long as they took, on every print. The
  // pixels are identical: the receipt is painted opaque, so rawRgba's premultiplied
  // alpha is a no-op.
  final rgba = await uiImage.toByteData(format: ui.ImageByteFormat.rawRgba);
  picture.dispose();
  uiImage.dispose();
  if (rgba == null) {
    throw StateError('Could not rasterize the receipt');
  }
  return compute(_grayscaleRaster, (
    rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
    width,
    h,
  ));
}

/// Off the UI isolate (see [renderReceiptRaster]). Grayscale keeps imageRaster's
/// luminance threshold predictable.
img.Image _grayscaleRaster((Uint8List, int, int) job) {
  final (rgba, width, height) = job;
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    // A received view may not start at 0 — hand the decoder exactly its bytes.
    bytes: Uint8List.fromList(rgba).buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.grayscale(image);
}

/// The ESC/POS raster command for [raster], built off the UI isolate.
///
/// `Generator.imageRaster` walks every pixel of the receipt in pure Dart (copy,
/// grayscale, invert, then bit-packing ~400k pixels into a growable list) — tens
/// to hundreds of milliseconds on a POS handheld, which used to be a frozen till
/// right after every sale. The generator is copied into the worker; the only state
/// it mutates there is its current style, and nothing after the raster in a
/// receipt depends on it (feed/cut carry no style).
Future<List<int>> escPosRaster(Generator g, img.Image raster) =>
    compute(_escPosRasterJob, (g, raster));

/// PROD-100 (11 Dec, a shop's printer fed metres of random characters): the receipt used to go out as ONE picture
/// command (`GS v 0`) of 20–47 KB. A printer that loses a few of those bytes — a dropped Bluetooth link, a full buffer —
/// stays inside the picture, swallows what follows as picture data and then prints the rest as text. Sent as strips of
/// [rasterStripRows] rows, a loss spoils one strip and the next strip's command puts the printer back in step. The
/// native Bluetooth resync (`SppPrinterChannel.RESYNC`, 6400 blank bytes) is sized to finish one strip.
const rasterStripRows = 128;

List<int> _escPosRasterJob((Generator, img.Image) job) => escPosRasterStrips(job.$1, job.$2);

/// [image] as consecutive `GS v 0` strips of at most [rasterStripRows] rows (see [rasterStripRows]).
@visibleForTesting
List<int> escPosRasterStrips(Generator g, img.Image image, {int rows = rasterStripRows}) {
  if (image.height <= rows) return g.imageRaster(image);
  final out = <int>[];
  for (var y = 0; y < image.height; y += rows) {
    final h = y + rows > image.height ? image.height - y : rows;
    out.addAll(g.imageRaster(img.copyCrop(image, x: 0, y: y, width: image.width, height: h)));
  }
  return out;
}

/// One vertical element of the receipt.
abstract class ReceiptBlock {
  double _height = 0;
  double get height => _height;

  void measure(int width);
  void paint(ui.Canvas canvas, int width, double y);
}

/// True when [s] carries Arabic — used to pick the paragraph direction so a
/// mixed line ("PIN: ١٢٣" / "اسيا سيل 5000") orders correctly.
bool containsArabic(String s) =>
    RegExp(r'[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]')
        .hasMatch(s);

/// The face used for a PIN or a serial on paper (UX-152).
///
/// Same family as the on-screen voucher (`IntesharType.mono`), so a customer
/// comparing the screen the operator just showed them with the slip in their
/// hand sees the same letterforms. [kMonoFallback] stays attached: if a
/// terminal somehow cannot load the bundled face, a platform MONOSPACE is a far
/// better substitute than the proportional default, and it also supplies any
/// glyph JetBrains Mono lacks.
///
/// `slashedZero` asks the face for the unambiguous zero; JetBrains Mono's
/// default zero is already dotted, so a subset without the feature table simply
/// keeps that — either way `0` cannot be read as `O`.
TextStyle monoReceiptStyle({
  required double size,
  FontWeight weight = FontWeight.normal,
  double letterSpacing = 0,
}) =>
    TextStyle(
      color: const ui.Color(0xFF000000),
      fontFamily: kMonoFamily,
      fontFamilyFallback: kMonoFallback,
      fontFeatures: const [ui.FontFeature.slashedZero()],
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: 1.35,
    );

class TextBlock extends ReceiptBlock {
  final String text;
  final double fontSize;
  final FontWeight weight;
  final TextAlign align;
  final double padTop;
  final double padBottom;
  final double letterSpacing;

  /// Never wrap: shrink the type until the text fits on ONE line.
  ///
  /// For the PIN this is correctness, not neatness. A code broken across two
  /// lines is read back wrong — the customer keys in half of it, or reads the
  /// wrap as a space or a dash. Denominations differ per operator, so the PIN
  /// length is not fixed and any single font size that fits the longest code
  /// would waste the paper for every shorter one.
  final bool singleLine;

  /// Floor for [singleLine] shrinking. Below this thermal output stops being
  /// legible, so the block stays on one line and accepts the smaller type
  /// rather than wrapping — one line is the invariant.
  final double minFontSize;

  /// UX-152: render this block in the bundled monospace instead of the platform
  /// sans. ONLY for blocks that are ASCII by construction — a PIN or a serial.
  ///
  /// The rest of the receipt deliberately pins no family (see [_paint]) so the
  /// platform stack can supply Arabic. But that also meant the PIN printed in
  /// whatever proportional sans the terminal happened to ship, while the SAME
  /// code on screen was set in JetBrains Mono: paper and screen disagreed on the
  /// glyph shapes of the one string a customer keys into a phone. At 203 dpi a
  /// proportional `0`/`O` or `1`/`l` is a genuine misread, and by then the card
  /// is sold and cannot be re-issued. JetBrains Mono draws them apart (dotted
  /// zero, seriffed one) and is bundled, so it needs no network.
  final bool mono;

  /// PROD-086: wrap to at most this many lines and end with «…» (null = no limit). For a name of any length —
  /// a long shop name must never push the product name down the paper.
  final int? maxLines;

  TextPainter? _painter;

  TextBlock(
    this.text, {
    this.fontSize = 22,
    this.weight = FontWeight.normal,
    this.align = TextAlign.center,
    this.padTop = 0,
    this.padBottom = 3,
    this.letterSpacing = 0,
    this.singleLine = false,
    this.minFontSize = 14,
    this.mono = false,
    this.maxLines,
  });

  /// The size [text] was actually painted at — equals [fontSize] unless
  /// [singleLine] had to shrink it. Exposed so a test can prove the fit.
  double get renderedFontSize => _rendered;
  double _rendered = 0;

  @override
  void measure(int width) {
    final avail = width.toDouble() - 8;
    var size = fontSize;
    var spacing = letterSpacing;

    if (singleLine) {
      // Measure unconstrained, then scale once — a search loop would cost
      // several layout passes per block for the same answer.
      final probe = _paint(text, size, spacing, maxLines: 1)
        ..layout(maxWidth: double.infinity);
      final natural = probe.width;
      if (natural > avail && natural > 0) {
        final scale = avail / natural;
        size = (size * scale).clamp(minFontSize, fontSize);
        // Tracking has to shrink with the type or it eats the space just freed.
        spacing = spacing * scale;
      }
    }

    // Deliberately NOT pinned to the brand font: a receipt has to render Arabic
    // above all, so the platform font stack is allowed to supply glyphs the
    // bundled face lacks. The ONE exception is [mono] — a PIN or serial, ASCII
    // by construction, where ambiguous glyphs cost the customer their code.
    // PROD-027: laid out at the FULL width (min = max). With only a maxWidth a one-line text
    // shrinks to its own width, so "centre" has nothing to centre in and every line printed at
    // the left edge (the client's receipt, 25 Nov), while the on-screen preview centred it.
    final tp = _paint(text, size, spacing, maxLines: singleLine ? 1 : maxLines)
      ..layout(minWidth: avail, maxWidth: avail);
    _painter = tp;
    _rendered = size;
    _height = tp.height + padTop + padBottom;
  }

  TextPainter _paint(String s, double size, double spacing, {int? maxLines}) =>
      TextPainter(
        text: TextSpan(
          text: s,
          style: mono
              ? monoReceiptStyle(size: size, weight: weight, letterSpacing: spacing)
              : TextStyle(
                  color: const ui.Color(0xFF000000),
                  fontSize: size,
                  fontWeight: weight,
                  letterSpacing: spacing,
                  // Thermal paper is unforgiving: leading that is fine on a
                  // screen reads as cramped once printed at 203 dpi.
                  height: 1.35,
                ),
        ),
        textAlign: align,
        textDirection:
            containsArabic(s) ? TextDirection.rtl : TextDirection.ltr,
        maxLines: maxLines,
        ellipsis: (!singleLine && this.maxLines != null) ? '…' : null,
      );

  @override
  void paint(ui.Canvas canvas, int width, double y) {
    final tp = _painter;
    if (tp == null) return;
    // TextPainter aligns inside the width it was laid out with, so a single
    // offset places every alignment correctly.
    tp.paint(canvas, ui.Offset(4, y + padTop));
  }
}

class RuleBlock extends ReceiptBlock {
  final double padTop;
  final double padBottom;
  RuleBlock({this.padTop = 3, this.padBottom = 4});

  @override
  void measure(int width) => _height = 2 + padTop + padBottom;

  @override
  void paint(ui.Canvas canvas, int width, double y) {
    canvas.drawRect(
      ui.Rect.fromLTWH(8, y + padTop, width.toDouble() - 16, 2),
      ui.Paint()..color = const ui.Color(0xFF000000),
    );
  }
}

class GapBlock extends ReceiptBlock {
  final double size;
  GapBlock(this.size);

  @override
  void measure(int width) => _height = size;

  @override
  void paint(ui.Canvas canvas, int width, double y) {}
}

/// A pre-decoded logo, scaled to at most [maxWidth] dots and centred.
class ImageBlock extends ReceiptBlock {
  final img.Image image;
  final int maxWidth;
  final double padBottom;
  ui.Image? _ui;
  late double _drawW;
  late double _drawH;

  ImageBlock(this.image, {this.maxWidth = 200, this.padBottom = 4});

  /// Decoding to a `ui.Image` is async, so it happens before layout.
  Future<void> prepare() async {
    final png = img.encodePng(image);
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    _ui = frame.image;
  }

  @override
  void measure(int width) {
    final u = _ui;
    if (u == null) {
      _height = 0;
      return;
    }
    final cap = maxWidth.clamp(1, width).toDouble();
    final scale = u.width > cap ? cap / u.width : 1.0;
    _drawW = u.width * scale;
    _drawH = u.height * scale;
    _height = _drawH + padBottom;
  }

  @override
  void paint(ui.Canvas canvas, int width, double y) {
    final u = _ui;
    if (u == null) return;
    final dx = (width - _drawW) / 2;
    canvas.drawImageRect(
      u,
      ui.Rect.fromLTWH(0, 0, u.width.toDouble(), u.height.toDouble()),
      ui.Rect.fromLTWH(dx, y, _drawW, _drawH),
      ui.Paint(),
    );
  }
}

/// The redeem QR, drawn into the receipt bitmap so its size and placement are
/// ours rather than the printer's interpretation of `GS ( k`.
///
/// PROD-063 (owner, 16 Dec: «the QR only is the broken part — the empty space on the voucher, everything else is
/// fine»): the QR was the one part of a receipt some printers left blank or cut short. It was painted gapless, so
/// neighbouring dark squares merged into large solid black blocks — the heaviest load a thermal head gets, row after
/// row on the same dots; the plain-text test slip printed fine on the same printers (PROD-104 checks: «انقطع بالنص»
/// with pictures, clear as text). It is now drawn the light way:
/// - whole-pixel squares (crisp edges, no grey that thresholds unpredictably);
/// - a 1-pixel white gap around every data square, so no two dark squares touch — about a third fewer dots, and the
///   head gets a white row and column every few dots;
/// - the three corner finder squares stay solid (that is what a phone camera looks for first);
/// - error correction M instead of L, so a few faded dots still scan; same size for a voucher's code.
class QrBlock extends ReceiptBlock {
  final String data;
  /// The most room the code may take, in dots (it is fitted to whole-pixel squares at or under this).
  final double size;
  final double padBottom;
  QrImage? _image;
  int _px = 0;
  int _gap = 0;

  QrBlock(this.data, {this.size = 150, this.padBottom = 4});

  /// Squares per side once measured (0 when the data cannot be encoded).
  @visibleForTesting
  int get moduleCount => _image?.moduleCount ?? 0;

  /// Dots per square once measured.
  @visibleForTesting
  int get modulePx => _px;

  @override
  void measure(int width) {
    try {
      final image = QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M));
      final m = image.moduleCount;
      var px = (size / m).floor();
      if (px < 3) px = 3; // smaller squares stop scanning reliably on 203-dpi paper
      if (m * px > width) px = width ~/ m;
      _image = image;
      _px = px;
      _gap = px >= 4 ? 1 : 0;
      _height = (m * px).toDouble() + padBottom;
    } catch (_) {
      // An unencodable payload must not cost the customer their receipt.
      _image = null;
      _height = 0;
    }
  }

  /// Whether square ([row], [col]) belongs to one of the three corner finder patterns (7×7).
  static bool _inFinder(int row, int col, int m) =>
      (row < 7 && col < 7) || (row < 7 && col >= m - 7) || (row >= m - 7 && col < 7);

  @override
  void paint(ui.Canvas canvas, int width, double y) {
    final image = _image;
    if (image == null || _px == 0) return;
    final m = image.moduleCount;
    final px = _px.toDouble();
    final left = ((width - m * _px) / 2).floorToDouble();
    final top = y.floorToDouble();
    final ink = ui.Paint()
      ..color = const ui.Color(0xFF000000)
      ..isAntiAlias = false;
    try {
      for (var r = 0; r < m; r++) {
        for (var c = 0; c < m; c++) {
          if (!image.isDark(r, c)) continue;
          final g = _inFinder(r, c, m) ? 0.0 : _gap.toDouble();
          canvas.drawRect(ui.Rect.fromLTWH(left + c * px, top + r * px, px - g, px - g), ink);
        }
      }
    } catch (_) {
      // Ditto: skip the QR rather than fail the print.
    }
  }
}

/// A label above its value, centred — the print counterpart of the on-screen
/// `_ReceiptRow`, so the paper carries the same wording and hierarchy as the
/// voucher the operator just looked at (`الرقم السري` / `الرقم التسلسلي`, not a
/// hardcoded English "PIN:").
class LabelValueBlock extends ReceiptBlock {
  final String label;
  final String value;
  final double labelSize;
  final double valueSize;
  final FontWeight valueWeight;
  final double valueSpacing;
  final double padBottom;

  late TextBlock _label;
  late ReceiptBlock _value;
  late TextBlock _valueText;

  /// PROD-030: a box drawn around the value — the client asked for the PIN to stand out.
  final bool framed;

  /// Keep [value] on one line, shrinking it to fit (see [TextBlock.singleLine]).
  final bool singleLineValue;

  /// Floor for that shrinking.
  final double minValueSize;

  /// UX-152: set the VALUE in the bundled monospace (see [TextBlock.mono]).
  /// The label keeps the platform stack, because it is the half that is Arabic
  /// (`الرقم السري`) — this block already separates the two, so the code can get
  /// unambiguous glyphs without costing the label its shaping.
  final bool valueMono;

  LabelValueBlock(
    this.label,
    this.value, {
    this.labelSize = 22,
    this.valueSize = 30,
    this.valueWeight = FontWeight.w700,
    this.valueSpacing = 0,
    this.padBottom = 8,
    this.singleLineValue = false,
    this.minValueSize = 14,
    this.valueMono = false,
    this.framed = false,
  });

  /// What the value was actually painted at, for tests.
  double get renderedValueSize => _valueText.renderedFontSize;

  @override
  void measure(int width) {
    _label = TextBlock(label, fontSize: labelSize, padBottom: 1);
    _valueText = TextBlock(
      value,
      fontSize: valueSize,
      weight: valueWeight,
      letterSpacing: valueSpacing,
      padBottom: 0,
      singleLine: singleLineValue,
      minFontSize: minValueSize,
      mono: valueMono,
    );
    _value = framed ? FramedBlock(_valueText) : _valueText;
    _label.measure(width);
    _value.measure(width);
    _height = _label.height + _value.height + padBottom;
  }

  @override
  void paint(ui.Canvas canvas, int width, double y) {
    _label.paint(canvas, width, y);
    _value.paint(canvas, width, y + _label.height);
  }
}

/// PROD-030: [child] inside a plain rectangle. The child is measured [inset] narrower on each
/// side and drawn shifted in by the same amount, so a single-line PIN shrinks to fit inside the
/// box instead of running into it.
class FramedBlock extends ReceiptBlock {
  final ReceiptBlock child;
  final double inset;
  final double stroke;
  FramedBlock(this.child, {this.inset = 10, this.stroke = 2});

  @override
  void measure(int width) {
    child.measure((width - 2 * inset).floor());
    _height = child.height + 2 * inset;
  }

  @override
  void paint(ui.Canvas canvas, int width, double y) {
    final half = stroke / 2;
    canvas.drawRect(
      ui.Rect.fromLTWH(4 + half, y + half, width - 8 - stroke, _height - stroke),
      ui.Paint()
        ..color = const ui.Color(0xFF000000)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    canvas.save();
    canvas.translate(inset, 0);
    child.paint(canvas, (width - 2 * inset).floor(), y + inset);
    canvas.restore();
  }
}

/// One detail line — `الرقم التسلسلي: 10317061784` — as TWO runs on a single
/// line: the label in the platform stack, the value in the receipt monospace.
///
/// UX-152: the serial is the reference a shop quotes back to its agent when a
/// card is disputed, so it has to survive being read off thermal paper — but it
/// shares its line with an Arabic label, and setting the whole string in a
/// Latin-only mono would hand the label's shaping to a fallback face. Splitting
/// the runs keeps each half in the face it needs. Bidi ordering is unaffected:
/// style does not participate in the bidi algorithm, so the line orders exactly
/// as the single-span version did.
class FieldLineBlock extends ReceiptBlock {
  final String label;
  final String value;
  final double fontSize;
  final TextAlign align;
  final double padBottom;

  TextPainter? _painter;

  FieldLineBlock(
    this.label,
    this.value, {
    this.fontSize = 26,
    this.align = TextAlign.start,
    this.padBottom = 5,
  });

  @override
  void measure(int width) {
    final avail = width.toDouble() - 8;
    final base = TextStyle(
      color: const ui.Color(0xFF000000),
      fontSize: fontSize,
      height: 1.35,
    );
    final tp = TextPainter(
      text: TextSpan(
        style: base,
        children: [
          TextSpan(text: '$label: '),
          TextSpan(
            text: value,
            style: monoReceiptStyle(size: fontSize, weight: FontWeight.w700),
          ),
        ],
      ),
      textAlign: align,
      // The LABEL decides the reading direction of the line, exactly as the
      // combined string used to.
      textDirection:
          containsArabic(label) ? TextDirection.rtl : TextDirection.ltr,
    )..layout(minWidth: avail, maxWidth: avail); // PROD-027: see TextBlock.measure
    _painter = tp;
    _height = tp.height + padBottom;
  }

  @override
  void paint(ui.Canvas canvas, int width, double y) =>
      _painter?.paint(canvas, ui.Offset(4, y));
}
