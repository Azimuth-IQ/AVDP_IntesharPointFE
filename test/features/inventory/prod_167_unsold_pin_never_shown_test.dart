import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/inventory/domain/voucher_import.dart';

/// PROD-167 — the project rule on voucher PINs (the owner, 24 Dec 2026): the PIN of an UNSOLD card is never shown, on
/// any screen or in any file, HQ included. It is readable through the shop's sale only; afterwards the shop that sold it
/// may open it again from its own reports.
void main() {
  const pin = '020339743268988';

  test('the upload preview shows dots, one per character, never the PIN', () {
    expect(maskedPin(pin), '•' * 15);
    expect(maskedPin('1234'), '••••');
    expect(maskedPin('X' * 40), '•' * 16);
    expect(maskedPin(''), '');
  });

  test('the result file of an upload carries no PIN, not even from a row that could not be read', () {
    final parsed = parseVoucherFileDetailed(
      'SER-1,$pin,1/1/2030\n'
      '$pin\n' // the PIN alone
      ',$pin,1/1/2030\n' // no serial
      'SER-4,,1/1/2030\n', // no PIN
      ImportFormat.newSew,
    );
    final csv = buildReconciliationCsv(attempted: parsed.rows, duplicateSerials: const {}, rejected: parsed.rejected);
    expect(csv, isNot(contains(pin)));
    expect(csv, startsWith('line,serial,outcome,reason\n'));
    expect(csv, contains('SER-1'));
    expect(csv, contains('4,SER-4,unreadable,pin'));
    expect(csv, contains('2,,unreadable,columns'));
  });

  test("no other file of the app touches a card's PIN", () {
    // Where a PIN may be used, and why. Adding a file here needs the owner's word.
    const allowed = {
      'lib/features/pos/presentation/pos_home_page.dart': 'the sale itself: print, copy',
      'lib/features/pos/presentation/pos_sales_panel.dart': "the shop's own past sales: reprint, copy",
      'lib/features/inventory/domain/product.dart': 'the record the sale answer is read into',
      'lib/features/inventory/domain/voucher_import.dart': 'reading the uploaded file',
      'lib/features/inventory/data/product_repository.dart': 'sending the uploaded file',
      'lib/features/inventory/presentation/batch_add_page.dart': 'the upload preview, as dots',
    };
    final use = RegExp(r'(?<!Icons)\.pin\b');
    final found = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (use.hasMatch(f.readAsStringSync())) found.add(f.path);
    }
    expect(found.difference(allowed.keys.toSet()), isEmpty);
  });

  test('on the upload page the PIN is only ever drawn as dots', () {
    final lines = File('lib/features/inventory/presentation/batch_add_page.dart')
        .readAsLinesSync()
        .where((l) => RegExp(r'\bv\.pin\b').hasMatch(l))
        .toList();
    expect(lines, isNotEmpty);
    expect(lines.every((l) => l.contains('maskedPin(v.pin)')), isTrue);
  });
}
