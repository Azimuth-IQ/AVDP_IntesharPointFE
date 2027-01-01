import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/inventory/presentation/batch_add_page.dart';

/// PROD-128 (the client's video, 22 Dec) — HQ «إضافة قسائم»:
/// 1. «نطاق البيع» starts on «كل المحافظات»; he picks a governorate only for a one-governorate batch.
/// 2. After a good upload he stays on the upload page, ready for the next file. «الدفعات» opens only when
///    something needs his eye: expired cards, duplicates, invalid or unreadable rows, rows not accounted for.
void main() {
  group('the sale scope starts answered', () {
    test('a new upload starts on all governorates', () {
      expect(initialSaleScopeRegionLocked, isFalse);
    });

    test('so nothing about the scope blocks the first upload', () {
      final missing = batchImportMissing(
        hasCategory: true,
        hasWarehouse: true,
        hasVouchers: true,
        regionLockedScope: initialSaleScopeRegionLocked,
        hasGovernorate: false,
      );
      expect(missing, isEmpty);
    });

    test('a one-governorate choice still has to name the governorate', () {
      final missing = batchImportMissing(
        hasCategory: true,
        hasWarehouse: true,
        hasVouchers: true,
        regionLockedScope: true,
        hasGovernorate: false,
      );
      expect(missing, [BatchImportRequirement.governorate]);
    });
  });

  group('after the upload', () {
    bool review({int rows = 1000, int? imported, int duplicates = 0, int invalid = 0, int unreadable = 0, int expired = 0}) =>
        uploadNeedsReview(
          rows: rows,
          imported: imported ?? rows - duplicates - invalid,
          duplicates: duplicates,
          invalid: invalid,
          unreadable: unreadable,
          expired: expired,
        );

    test('a clean upload stays on the upload page', () {
      expect(review(), isFalse);
    });

    test('duplicates open «الدفعات»', () => expect(review(duplicates: 3), isTrue));
    test('invalid rows open «الدفعات»', () => expect(review(invalid: 1), isTrue));
    test('unreadable rows open «الدفعات»', () => expect(review(unreadable: 2), isTrue));
    test('expired cards open «الدفعات»', () => expect(review(expired: 5), isTrue));
    test('rows not accounted for open «الدفعات»', () => expect(review(imported: 998), isTrue));
  });

  test('the page wires it: the Batches tab opens only when asked, a clean upload clears the paste box', () {
    final src = File('lib/features/inventory/presentation/batch_add_page.dart').readAsStringSync();
    expect(src, contains('bool? _regionLockedScope = initialSaleScopeRegionLocked;'));
    expect(src, contains('if (next != null && next.open && next.batchIds.isNotEmpty) _tabs.animateTo(_parts.length - 1);'));
    expect(src, contains('open: needsReview);'));
    expect(src, contains('if (!needsReview) _pasteCtrl.clear();'));
    expect(src, contains('if (!focus.open) {'), reason: 'the Batches tab reloads without pinning');
  });
}
