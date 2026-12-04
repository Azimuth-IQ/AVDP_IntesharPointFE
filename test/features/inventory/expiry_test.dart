// The "expired" rule the inventory screen applies to one card. It must agree with the
// server's sale guard (`expiryDate < today`, lexical on ISO dates): a card the screen
// calls expired is exactly a card every shop is refused. 2026-11-08: 2,000 Baghdad
// cards with a 2022 expiry were shown as available while no shop could sell them.

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/inventory/domain/expiry.dart';
import 'package:inteshar/features/inventory/domain/sku_summary.dart';
import 'package:inteshar/features/inventory/domain/voucher_batch.dart';

void main() {
  final now = DateTime(2026, 11, 8, 23, 59);

  group('isoToday', () {
    test('pads month and day so ISO dates compare as text', () {
      expect(isoToday(now: DateTime(2027, 3, 2)), '2027-03-02');
    });
  });

  group('isPastExpiry', () {
    test('the live case: a 2022 date is expired', () {
      expect(isPastExpiry('2022-03-02', now: now), isTrue);
    });

    test('yesterday is expired', () {
      expect(isPastExpiry('2026-11-07', now: now), isTrue);
    });

    test('a card can still be sold on its expiry date', () {
      expect(isPastExpiry('2026-11-08', now: now), isFalse);
    });

    test('a future date is not expired', () {
      expect(isPastExpiry('2027-06-23', now: now), isFalse);
    });

    test('no expiry never expires', () {
      expect(isPastExpiry(null, now: now), isFalse);
      expect(isPastExpiry('', now: now), isFalse);
      expect(isPastExpiry('   ', now: now), isFalse);
    });
  });

  group('expired counts from the server', () {
    test('summary and buckets parse expired, and the parts still add up to the total', () {
      final s = SkuSummary.fromJson({
        'sku': 'ASIACELL-5000',
        'total': 2001,
        'available': 0,
        'expired': 2000,
        'printed': 1,
        'governorates': [
          {'governorate': 'BAGHDAD', 'total': 2001, 'available': 0, 'expired': 2000, 'printed': 1, 'availableValue': 0},
        ],
      });
      expect(s.expired, 2000);
      expect(s.governorates.single.expired, 2000);
      expect(
        s.available + s.expired + s.printed + s.damaged + s.sentForPrinting + s.failedPrinting + s.retired,
        s.total,
      );
      expect(s.availableValue, 0, reason: 'expired cards have no sale value');
    });

    test('onShelf is what a withdraw or retire can move: in date plus expired', () {
      const s = SkuSummary(sku: 'X', available: 49, expired: 2000);
      expect(s.onShelf, 2049);
    });

    test('a server that does not send expired yet reads as zero', () {
      final s = SkuSummary.fromJson({'sku': 'X', 'available': 4, 'governorates': [{'available': 4}]});
      expect(s.expired, 0);
      expect(s.governorates.single.expired, 0);
      final b = VoucherBatch.fromJson({'id': 'b1', 'sku': 'X', 'ownerId': 'o', 'totalCount': 1, 'availableCount': 1, 'printedCount': 0});
      expect(b.expiredCount, 0);
    });

    test('a batch parses its expired count', () {
      final b = VoucherBatch.fromJson({
        'id': '1029d8cb', 'sku': 'ASIACELL-5000', 'ownerId': 'agent-1',
        'totalCount': 2000, 'availableCount': 0, 'expiredCount': 2000, 'printedCount': 0,
        'minExpiryDate': '2022-03-02', 'maxExpiryDate': '2022-03-02',
      });
      expect(b.expiredCount, 2000);
      expect(b.availableCount, 0);
      expect(b.canDelete, isTrue, reason: 'nothing sold, so the batch can still be deleted and re-uploaded');
    });
  });
}
