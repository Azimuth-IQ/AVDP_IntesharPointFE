import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/inventory/domain/print_operation.dart';
import 'package:inteshar/features/pos/domain/sold_codes_text.dart';

/// PROD-074 (client, 5 Dec 2026): some shops sell only by copying — pick 10 or 20 cards,
/// «بيع ونسخ», and paste every PIN into WhatsApp as one message. Also: after a print the
/// sale sheet closes by itself (reverses PROD-020), and Copy / Share are back on it.
void main() {
  group('the copied text', () {
    test('a header line (category × count), then one PIN per line', () {
      expect(
        soldCodesText(name: 'Asiacell 5000', pins: ['11112222333344', '55556666777788', '99990000111122']),
        'Asiacell 5000 × 3\n11112222333344\n55556666777788\n99990000111122',
      );
    });

    test('one card reads the same way', () {
      expect(soldCodesText(name: 'Zain 10000', pins: ['123456789012']), 'Zain 10000 × 1\n123456789012');
    });

    test('PINs exactly as sold — trimmed, blanks skipped, no spaces added', () {
      expect(soldCodesText(name: ' Asiacell 5000 ', pins: [' 1234 ', '', '  ', '5678']), 'Asiacell 5000 × 2\n1234\n5678');
    });

    test('no category name still says how many', () {
      expect(soldCodesText(name: '', pins: ['1', '2']), '× 2\n1\n2');
    });
  });

  group('the sale record', () {
    test('a sale confirmed as COPY reads «نُسخ», not «لم تتم الطباعة»', () {
      final op = PrintOperation.fromJson({'id': 'o1', 'printed': true, 'deliveredVia': 'COPY'});
      expect(op.printed, isTrue);
      expect(op.copied, isTrue);
    });

    test('a printed sale and an old sale are not «copied»', () {
      expect(PrintOperation.fromJson({'id': 'o1', 'printed': true, 'deliveredVia': 'PRINT'}).copied, isFalse);
      expect(PrintOperation.fromJson({'id': 'o1', 'printed': true}).copied, isFalse);
      expect(PrintOperation.fromJson({'id': 'o1', 'printed': false, 'deliveredVia': 'COPY'}).copied, isFalse);
    });
  });

  group('the sale sheet', () {
    final src = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();

    String body(String signature) {
      final start = src.indexOf(signature);
      expect(start, isNonNegative, reason: 'missing $signature');
      final next = src.indexOf('\n  Future<void> ', start + signature.length);
      return src.substring(start, next < 0 ? src.length : next);
    }

    test('«بيع ونسخ» exists next to «بيع وطباعة» and starts a copy-mode sale', () {
      expect(src, contains("ValueKey('pos-sell-and-copy')"));
      expect(src, contains("'بيع ونسخ'"));
      expect(src, contains('_startSale(copy: true)'));
    });

    test('a copy-mode sale copies and never prints by itself — one card and a batch', () {
      final single = body('Future<void> _reveal() async {');
      expect(single, contains('if (_copyMode) {\n          unawaited(_copyCodes());\n        } else if (autoPrintAfterSale'));
      final bulk = body('Future<void> _sellBulk() async {');
      expect(bulk, contains('if (_copyMode) {\n        unawaited(_copyCodes());\n      } else if (autoPrintAfterSale'));
    });

    test('a copy is confirmed as COPY, and never re-labels a printed card', () {
      final copy = body('Future<void> _copyCodes({bool share = false}) async {');
      expect(copy, contains("via: 'COPY'"));
      expect(copy, contains('if (!_deliveredIds.contains(id))'));
      expect(copy, contains('Clipboard.setData(ClipboardData(text: text))'));
      expect(copy, contains('SharePlus.instance.share(ShareParams(text: text))'));
    });

    test('a successful print closes the sheet; a failed one does not', () {
      final print = body('Future<void> _print() async {');
      final ok = print.indexOf('_closeAfterPrint(');
      final failed = print.indexOf('} catch (e) {');
      expect(ok, isNonNegative);
      expect(ok, lessThan(failed), reason: 'the close belongs to the success path only');
      final all = body('Future<void> _printAll(BulkDrawResult bulk) async {');
      expect(all, contains('if (failed == 0 && bulk.cards.isNotEmpty) {\n      _closeAfterPrint('));
      expect(src, contains('widget.onPrinted();'));
      expect(src, contains('messenger.showSnackBar(printedSnack('), reason: 'PROD-094: «ما طلع الوصل؟» on the closing note');
    });

    test('Copy and Share are on the sold sheet and the batch list', () {
      expect(src, contains('_copyActions(ar, cs, all: false)'));
      expect(src, contains('_copyActions(ar, cs, all: true)'));
      expect(src, contains("'نسخ الكل'"));
      expect(src, contains("'مشاركة'"));
    });
  });
}
