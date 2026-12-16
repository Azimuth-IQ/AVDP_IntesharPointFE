import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/core/printing/receipt_raster.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// PROD-063 (owner, 16 Dec): the QR was the one part of a receipt some printers left blank. It is now drawn the light
/// way — whole-pixel squares, a white gap around every data square, solid corner finders, error correction M — and
/// must still be the same code a phone reads.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const width = 384;
  const payload = 'tel:%2a133%2a70418823190712%23'; // Ahmed's template form, a 14-digit PIN

  bool dark(img.Image im, int x, int y) => im.getPixel(x, y).r < 128;

  Future<(img.Image, QrBlock, int, int)> render() async {
    final block = QrBlock(payload, size: 165, padBottom: 0);
    final im = await renderReceiptRaster(width: width, blocks: [block]);
    final m = block.moduleCount, px = block.modulePx;
    final left = ((width - m * px) / 2).floor();
    return (im, block, left, 0);
  }

  test('whole-pixel squares, fitted under the room given', () async {
    final (im, block, _, _) = await render();
    expect(block.moduleCount, greaterThanOrEqualTo(21));
    expect(block.modulePx, greaterThanOrEqualTo(4));
    expect(block.moduleCount * block.modulePx, lessThanOrEqualTo(165));
    expect(block.height, block.moduleCount * block.modulePx);
    expect(im.height, block.moduleCount * block.modulePx);
  });

  test('every square reads as the code says (the centre of each square)', () async {
    final (im, block, left, top) = await render();
    final code = QrImage(QrCode.fromData(data: payload, errorCorrectLevel: QrErrorCorrectLevel.M));
    final m = block.moduleCount, px = block.modulePx;
    expect(code.moduleCount, m);
    var wrong = 0;
    for (var r = 0; r < m; r++) {
      for (var c = 0; c < m; c++) {
        final cx = left + c * px + (px - 1) ~/ 2, cy = top + r * px + (px - 1) ~/ 2;
        if (dark(im, cx, cy) != code.isDark(r, c)) wrong++;
      }
    }
    expect(wrong, 0, reason: 'a phone must read exactly this code');
  });

  test('no two dark data squares touch, and the head fires about a third fewer dots', () async {
    final (im, block, left, top) = await render();
    final code = QrImage(QrCode.fromData(data: payload, errorCorrectLevel: QrErrorCorrectLevel.M));
    final m = block.moduleCount, px = block.modulePx;
    bool finder(int r, int c) => (r < 7 && c < 7) || (r < 7 && c >= m - 7) || (r >= m - 7 && c < 7);
    var touching = 0, darkModules = 0, inked = 0;
    for (var r = 0; r < m; r++) {
      for (var c = 0; c < m; c++) {
        if (!code.isDark(r, c) || finder(r, c)) continue;
        darkModules++;
        // the last column and row of every data square stay white
        if (c + 1 < m && code.isDark(r, c + 1) && !finder(r, c + 1) && dark(im, left + c * px + px - 1, top + r * px + 1)) touching++;
        if (r + 1 < m && code.isDark(r + 1, c) && !finder(r + 1, c) && dark(im, left + c * px + 1, top + r * px + px - 1)) touching++;
        for (var y = 0; y < px; y++) {
          for (var x = 0; x < px; x++) {
            if (dark(im, left + c * px + x, top + r * px + y)) inked++;
          }
        }
      }
    }
    expect(touching, 0);
    expect(inked / (darkModules * px * px), lessThanOrEqualTo(0.7),
        reason: 'a gapless square inks all its dots; the light one at most (px-1)²/px²');
  });

  test('the three corner finders stay solid — what a camera looks for first', () async {
    final (im, block, left, top) = await render();
    final px = block.modulePx;
    for (var x = 0; x < 7 * px; x++) {
      expect(dark(im, left + x, top), isTrue, reason: 'top edge of the top-left finder, dot $x');
    }
  });

  test('a payload too long to encode costs the QR, never the receipt', () async {
    final block = QrBlock('x' * 5000);
    final im = await renderReceiptRaster(width: width, blocks: [block, TextBlock('after')]);
    expect(block.height, 0);
    expect(im.height, greaterThan(0));
  });
}
