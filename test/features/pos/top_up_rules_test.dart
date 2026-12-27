import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
import 'package:inteshar/features/pos/presentation/pos_tiles.dart' show inTwoLines;

/// PROD-057: Asiacell's top-ups and bundles at the shop — the number, how the list is laid out, and what a shop is told.
SellableSku _item(String sku, String? kind, {String? group, int order = 0, String? groupName}) => SellableSku(
    sku: sku, name: sku, price: 1, available: 1, affordable: 1, kind: kind, groupKey: group, groupName: groupName ?? group,
    groupOrder: order);

void main() {
  group('the number', () {
    test('is taken in every way a shop types it', () {
      for (final typed in ['07700000000', '0770 000 0000', '7700000000', '+964 770 000 0000', '00964-770-000-0000', '٠٧٧٠٠٠٠٠٠٠٠']) {
        expect(asiacellNumber(typed), '+9647700000000', reason: typed);
        expect(numberProblem(typed, ar: false), isNull, reason: typed);
      }
    });

    test('of another company, or not a number, is refused with the reason', () {
      for (final (typed, said) in [
        ('07800000000', 'starts with 077'), ('07500000000', 'starts with 077'), ('078', 'starts with 077'),
        ('+15551234567', 'starts with 077'), ('077000000001', 'more than 11 digits'), ('0770 abc', 'Digits only'),
      ]) {
        expect(asiacellNumber(typed), isNull, reason: typed);
        expect(numberProblem(typed, ar: false), contains(said), reason: typed);
      }
    });

    test('that is not finished yet is not called wrong', () {
      for (final typed in ['', '0', '07', '077', '0770000', '+', '+9', '+964', '+9647', '00964', '964', '0770000000']) {
        expect(asiacellNumber(typed), isNull, reason: typed);
        expect(numberProblem(typed, ar: false), isNull, reason: typed);
      }
    });

    test('is shown as people read it out; a masked one stays as it came', () {
      expect(spokenNumber('+9647701234567'), '0770 123 4567');
      expect(spokenNumber('+9647•••••4567'), '+9647•••••4567');
      expect(shortReference('c48d8591bf99d70205a1f3dfb2912f'), 'c48d…912f');
      expect(shortReference('M-1'), 'M-1');
    });
  });

  group('a company\'s list', () {
    test('is in parts only when it sells more than cards', () {
      final cards = [_item('A', null), _item('B', null)];
      expect(posParts(cards), [PosPart.cards]);
      expect(posParts([_item('C', 'bundle'), ...cards, _item('D', 'recharge')]), PosPart.values);
      expect(posParts([_item('C', 'bundle'), _item('D', 'recharge')]), [PosPart.topUps, PosPart.bundles]);
      expect(posParts(const []), isEmpty);
    });

    test('has its bundles by family, in HQ\'s order; the ones without a family last', () {
      final families = bundleFamilies([
        _item('T', 'recharge'), _item('X', 'bundle'), _item('M1', 'bundle', group: 'max', order: 2), _item('Y', 'bundle', group: 'yooz', order: 1),
        _item('M2', 'bundle', group: 'max', order: 2, groupName: 'ماكس كارد'),
      ]);
      expect(families.map((f) => f.key), ['yooz', 'max', '']);
      expect(families[1].bundles.map((s) => s.sku), ['M1', 'M2']);
      expect(families.last.title(false), 'Other bundles');
    });

    test('a bundle without a picture is known by what its family\'s name leaves', () {
      String words(String name, String family, {String? hq}) =>
          bundleWords(SellableSku(sku: 'x', name: name, price: 1, available: 1, affordable: 1, kind: 'bundle', groupKey: family, groupName: hq ?? family));
      expect(words('فري سوشيال 50 GB شهرية', 'فري سوشيال'), '50 GB شهرية');
      expect(words('ماكس كارد 60,000 الشهرية', 'ماكس كارد', hq: 'ماكس'), '60,000 الشهرية', reason: 'HQ renamed the family');
      expect(words('باقة قطر 5 GB', 'التجوال'), 'باقة قطر 5 GB');
      expect(words('يوز', 'يوز'), 'يوز');
      expect(words('يوزر', 'يوز'), 'يوزر');
    });

    test('its words stand in two lines once they are long', () {
      expect(inTwoLines('التجوال'), 'التجوال');
      expect(inTwoLines('50 GB شهرية'), '50 GB\nشهرية');
      expect(inTwoLines('ماكس كارد'), 'ماكس\nكارد');
      expect(inTwoLines('60,000 الشهرية'), '60,000\nالشهرية');
      expect(inTwoLines('إنترنت 4G غير محدود'), 'إنترنت 4G\nغير محدود');
      expect(inTwoLines('  '), '');
    });
  });

  group('what the shop is told', () {
    String said(Object e, {bool ar = false, bool bundle = false}) {
      final f = topUpFailure(e, ar: ar, friendly: 'Something', bundle: bundle);
      return '${f.outcomeUnknown ? 'WAIT ' : ''}${f.headline} ${f.detail}';
    }

    test('nobody has answered for the sale: wait, never sell it again', () {
      for (final e in [
        ApiException('SALE_PROCESSING — not confirmed yet', 202),
        ApiException('timeout', null),
        ApiException('Bad gateway', 502),
      ]) {
        expect(said(e), allOf(startsWith('WAIT'), contains('Do not sell it again')), reason: '$e');
      }
    });

    test('a refusal says that nothing was charged, and never speaks of a card', () {
      for (final code in [
        'NUMBER_REJECTED', 'NUMBER_INVALID', 'AGENT_STOCK_EMPTY', 'NOT_ON_SALE', 'OUT_OF_STOCK', 'LIST_CHANGED', 'SUPPLIER_BUSY',
        'SUPPLIER_OFF', 'SUPPLIER_FAILED', 'SALE_FAILED',
      ]) {
        final en = said(ApiException('$code — english words of the server', 409));
        final ar = said(ApiException('$code — english words of the server', 409), ar: true);
        expect(en, contains('nothing was charged'), reason: code);
        expect(ar, contains('لم يُخصم أي مبلغ'), reason: code);
        expect(en.toLowerCase(), isNot(contains('card')), reason: code);
        expect(ar, isNot(contains('بطاق')), reason: code);
        expect(en, isNot(contains('english words')), reason: code);
      }
      expect(said(ApiException('Payment required', 402)), contains('balance is not enough'));
      expect(said(ApiException('NUMBER_REJECTED — x', 409), bundle: true), contains('this bundle'));
    });

    test('a check that could not be made is only that: nothing was sold', () {
      for (final e in [ApiException('CHECK_FAILED — x', 503), ApiException('timeout', null), ApiException('x', 502)]) {
        expect(checkFailure(e, ar: false, friendly: 'Something'), 'The number could not be checked now.', reason: '$e');
      }
      expect(checkFailure(ApiException('OUT_OF_STOCK — x', 409), ar: false, friendly: 'Something', bundle: true),
          'Asiacell has stopped this bundle for now.');
    });
  });
}
