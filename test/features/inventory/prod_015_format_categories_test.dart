import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/domain/voucher_import.dart';

/// PROD-015 part 3 (client, 19 Nov): on HQ's upload screen, NEW lists only the categories of the companies whose
/// files come in the NEW format (Asiacell, Zain), and OTHER lists the rest.
ProductDefinition _def(String sku, String companyId) =>
    ProductDefinition(id: 'd-$sku', name: sku, sku: sku, companyId: companyId, defaultPrice: '5000');

void main() {
  final asia = _def('ASIA-5', 'co-asia');
  final zain = _def('ZAIN-5', 'co-zain');
  final ps = _def('PS-100', 'co-sony');
  final loose = _def('GIFT', ''); // no company
  final all = [asia, zain, ps, loose];

  group('the categories each format offers', () {
    test('NEW: only the NEW-format companies; OTHER: everything else, a category with no company included', () {
      const marked = {'co-asia', 'co-zain'};
      expect(categoriesForFormat(all, marked, ImportFormat.newSew), [asia, zain]);
      expect(categoriesForFormat(all, marked, ImportFormat.other), [ps, loose]);
    });

    test('while no company is marked, both formats list every category (nothing disappears)', () {
      expect(categoriesForFormat(all, const {}, ImportFormat.newSew), all);
      expect(categoriesForFormat(all, const {}, ImportFormat.other), all);
    });

    test('a supplier\'s card is in neither: no file of it is ever uploaded (PROD-133)', () {
      const bought = ProductDefinition(
          id: 'd-nj', name: 'Nojoom 1 Month', sku: 'NJ-1', companyId: 'co-asia', defaultPrice: '0', fulfilment: 'LIVE', supplierId: 'NOJOOM');
      for (final marked in [const <String>{}, const {'co-asia'}]) {
        for (final format in ImportFormat.values) {
          expect(categoriesForFormat([bought, ...all], marked, format), isNot(contains(bought)));
        }
      }
      expect(orderDefinitions([bought, ps, asia]), [asia, ps, bought], reason: 'and the catalog lists it after the uploaded cards');
    });
  });

  group('the company switch', () {
    test('travels with the company; an older server (no field) means OTHER', () {
      final c = Company.fromJson({'id': 'co-asia', 'name': 'Asiacell', 'newUploadFormat': true});
      expect(c.newUploadFormat, isTrue);
      expect(c.toJson()['newUploadFormat'], isTrue);
      expect(c.copyWith(name: 'Asia').newUploadFormat, isTrue);
      expect(Company.fromJson({'id': 'x', 'name': 'Sony'}).newUploadFormat, isFalse);
    });

    test('the company form has it', () {
      final form = File('lib/features/companies/presentation/companies_page.dart').readAsStringSync();
      expect(form, contains("ValueKey('company-new-format')"));
      expect(form, contains('newUploadFormat: _newFormat,'));
    });
  });

  test('the upload page lists the format\'s categories and drops one of the other format', () {
    final page = File('lib/features/inventory/presentation/batch_add_page.dart').readAsStringSync();
    expect(page, contains('items: _cardChoices'));
    expect(page, contains('for (final d in _defsFor(_format)) if (companyOfCard(d, _companies) == _company) d'));
    expect(page, contains('setState(() => _applyFormat(s.first));'), reason: 'the NEW / OTHER buttons');
    expect(page, contains('if (detected != null) _applyFormat(detected);'), reason: 'pasted rows pick the format');
    expect(page, contains('if (_selectedDef == null || !offered.contains(_selectedDef))'),
        reason: 'a category of the other format is never kept');
    expect(RegExp(r'(?<!ImportFormat )_format = ').allMatches(page).length, 1,
        reason: 'past its declaration, the format changes only inside _applyFormat');
  });
}
