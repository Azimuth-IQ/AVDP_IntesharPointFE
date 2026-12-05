import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The POS sale sheet and home are private widgets fed by the API, the printer service and the session; like
/// one_tap_sale_test.dart, these guard the wiring at the source so a refactor cannot silently undo it.
void main() {
  final src = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();

  String body(String signature) {
    final start = src.indexOf(signature);
    expect(start, isNonNegative, reason: 'missing $signature');
    final next = src.indexOf('\n  Future<void> ', start + signature.length);
    return src.substring(start, next < 0 ? src.length : next);
  }

  group('PROD-052: a shop without enough balance may open a category but never sell it', () {
    test('the card tile opens even when the balance does not cover it (it still says so)', () {
      final tile = src.substring(src.indexOf('class _SkuCard'), src.indexOf('Widget _artFallback'));
      expect(tile, contains("notice: unaffordable ? (ar ? 'الرصيد لا يكفي' : 'Balance too low') : null,"));
      expect(tile, contains('onTap: onTap,'));
      expect(tile, isNot(contains('onTap: unaffordable ? null')), reason: 'the tap is no longer refused');
    });

    test('the sale itself refuses first thing — one card and several (the bulk path starts in _reveal)', () {
      final reveal = body('Future<void> _reveal() async {');
      final guard = reveal.indexOf('if (_noBalance) return;');
      expect(guard, isNonNegative);
      expect(guard, lessThan(reveal.indexOf('_sellBulk()')), reason: 'before the bulk branch');
      // _sellBulk() appears twice in the file: its definition and the one call, inside _reveal.
      expect('_sellBulk()'.allMatches(src).length, 2, reason: '_sellBulk is reached only through _reveal');
      expect(reveal, contains('return _sellBulk();'));
    });

    test('the sell button is off and says why; a red line explains it', () {
      expect(src, contains('onPressed: (_revealing || _noBalance)\n                      ? null\n                      : () => _startSale(copy: _saleError != null && _copyMode),'));
      // PROD-074: «بيع ونسخ» is off too.
      expect(src, contains('onPressed: (_revealing || _noBalance) ? null : () => _startSale(copy: true),'));
      expect(src, contains("label: _noBalance\n                      ? (ar ? 'الرصيد لا يكفي' : 'Balance too low')"));
      expect(src, contains("key: const ValueKey('pos-no-balance')"));
      expect(src, contains('bool get _noBalance => widget.sku.affordable <= 0;'));
    });
  });

  group('PROD-047: no sign-out button in the POS top bar', () {
    test('the POS home has no sign-out icon of its own (sign-out lives in «الحساب»)', () {
      expect(src.contains('Icons.logout_outlined'), isFalse);
      expect(src, contains('PosAccountPanel(onOpenPrinter: _openPrinterPicker, onSignOut: _signOut)'));
    });
  });
}
