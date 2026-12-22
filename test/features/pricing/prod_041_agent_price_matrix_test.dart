import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pricing/domain/agent_price_matrix.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';

/// PROD-041: one price sheet for every agent (a column each), exported and uploaded back.
const _labels = MatrixLabels(
  sku: 'SKU',
  name: 'Name',
  official: 'Official price',
  idRow: 'Agent ID — do not edit this row',
  sheet: 'Prices',
  notesSheet: 'Notes',
  notes: ['one', 'two'],
);

CategoryPriceRow _row(String sku, {num official = 5000, num? own, num? inherited, bool floored = false}) =>
    CategoryPriceRow(
      sku: sku,
      name: 'name $sku',
      officialPrice: official,
      agentPrice: own,
      effectivePrice: own ?? inherited ?? official,
      parentPrice: inherited ?? official,
      priceFloor: floored,
    );

MatrixAgent _agent(String id, String name, List<CategoryPriceRow> rows) =>
    MatrixAgent(id: id, name: name, catalog: PricingCatalog(rows: rows));

final _green = _agent('s1', 'البطاقة الخضراء', [
  _row('ASIA-5', own: 5100, inherited: 5050, floored: true),
  _row('ZAIN-5', inherited: 5050, floored: true), // no price of its own: inherits 5,050
  _row('PS-100', own: 110000),
]);
final _roots = _agent('s2', 'جذور اسيا', [
  _row('ASIA-5', inherited: 5050, floored: true),
  _row('ZAIN-5', own: 5200, inherited: 5050, floored: true),
  // PS-100 hidden for this agent: no row
]);

Sheet _firstSheet(Uint8List bytes) => Excel.decodeBytes(bytes).tables['Prices']!;

String _text(Sheet s, int col, int row) =>
    s.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row)).value?.toString() ?? '';

/// Rewrites one cell of an exported sheet, as the operator would in Excel.
Uint8List _edit(Uint8List bytes, Map<(int, int), CellValue?> cells) {
  final book = Excel.decodeBytes(bytes);
  final s = book.tables['Prices']!;
  cells.forEach((at, v) {
    final (col, row) = at;
    s.updateCell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row), v ?? TextCellValue(''));
  });
  return Uint8List.fromList(book.encode()!);
}

void main() {
  final rows = matrixRows([_green.catalog.rows[0], _green.catalog.rows[1]], [_green, _roots]);
  final bytes = buildAgentPriceMatrixXlsx(rows: rows, agents: [_green, _roots], labels: _labels)!;

  group('the export', () {
    test('a row per category, the official price, then a column per agent with its id under the name', () {
      final s = _firstSheet(bytes);
      expect([for (var c = 0; c < 5; c++) _text(s, c, 0)],
          ['SKU', 'Name', 'Official price', 'البطاقة الخضراء', 'جذور اسيا']);
      expect(_text(s, 0, 1), matrixIdMarker);
      expect(_text(s, 3, 1), 's1');
      expect(_text(s, 4, 1), 's2');
      expect([for (var r = 2; r < 5; r++) _text(s, 0, r)], ['ASIA-5', 'ZAIN-5', 'PS-100'],
          reason: 'the categories on screen first, then one only another agent has');
    });

    test('its own price, else what it inherits in grey italics, blank where the category is hidden', () {
      final s = _firstSheet(bytes);
      expect(_text(s, 3, 2), '5100');
      final inherited = s.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 3));
      expect(inherited.value.toString(), '5050');
      expect(inherited.cellStyle?.isItalic, isTrue, reason: 'marked as inherited');
      expect(s.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2)).cellStyle?.isItalic, isFalse);
      expect(_text(s, 4, 4), '', reason: 'PS-100 is hidden for جذور اسيا');
    });

    test('a notes sheet explains the file', () {
      expect(Excel.decodeBytes(bytes).tables.keys, containsAll(['Prices', 'Notes']));
    });
  });

  group('reading it back', () {
    test('an untouched export changes nothing', () {
      final sheet = parseAgentPriceMatrix(bytes)!;
      final plan = planAgentPriceMatrix(
          sheet: sheet, agents: {'s1': _green, 's2': _roots}, enforceFloor: true);
      expect(plan.changes, isEmpty);
      expect(plan.unchanged, 5, reason: 'own prices and inherited ones both count as "as it is"');
      expect(plan.belowFloor, isEmpty);
    });

    test('an ordinary one-account sheet is not mistaken for it', () {
      final book = Excel.createExcel();
      book['Sheet1'].appendRow([TextCellValue('sku'), TextCellValue('name')]);
      book['Sheet1'].appendRow([TextCellValue('ASIA-5'), TextCellValue('x')]);
      expect(parseAgentPriceMatrix(Uint8List.fromList(book.encode()!)), isNull);
    });

    test('edits become per-agent changes; an emptied cell is no change', () {
      final edited = _edit(bytes, {
        (3, 2): IntCellValue(5300), // البطاقة الخضراء ASIA-5: 5,100 → 5,300
        (4, 3): null, // جذور اسيا ZAIN-5 emptied: no change
        (3, 4): IntCellValue(120000), // البطاقة الخضراء PS-100: 110,000 → 120,000
      });
      final plan = planAgentPriceMatrix(
          sheet: parseAgentPriceMatrix(edited)!, agents: {'s1': _green, 's2': _roots}, enforceFloor: true);
      expect(plan.changes.map((c) => '${c.agentId} ${c.sku} ${c.before}→${c.after}'),
          ['s1 ASIA-5 5100→5300', 's1 PS-100 110000→120000']);
      expect(plan.pricesByAgent['s1'], [
        {'sku': 'ASIA-5', 'governorate': '', 'price': 5300},
        {'sku': 'PS-100', 'governorate': '', 'price': 120000},
      ]);
      expect(plan.pricesByAgent.containsKey('s2'), isFalse);
    });

    test('a price under the Asiacell / Zain floor is never sent, and is listed with its floor', () {
      final edited = _edit(bytes, {(4, 2): IntCellValue(4900), (4, 3): IntCellValue(5000)});
      final plan = planAgentPriceMatrix(
          sheet: parseAgentPriceMatrix(edited)!, agents: {'s1': _green, 's2': _roots}, enforceFloor: true);
      expect(plan.changes, isEmpty);
      expect(plan.pricesByAgent, isEmpty);
      expect(plan.belowFloor.map((e) => '${e.agentName} ${e.sku} ${e.price}<${e.floor}'),
          ['جذور اسيا ASIA-5 4900<5050', 'جذور اسيا ZAIN-5 5000<5050']);
    });

    test('HQ is not held to the floor (PROD-038)', () {
      final edited = _edit(bytes, {(4, 2): IntCellValue(4900)});
      final plan = planAgentPriceMatrix(
          sheet: parseAgentPriceMatrix(edited)!, agents: {'s1': _green, 's2': _roots}, enforceFloor: false);
      expect(plan.belowFloor, isEmpty);
      expect(plan.pricesByAgent['s2'], [
        {'sku': 'ASIA-5', 'governorate': '', 'price': 4900},
      ]);
    });

    test('columns are matched by the id row: a renamed header cannot send prices to the wrong agent', () {
      final edited = _edit(bytes, {
        (3, 0): TextCellValue('جذور اسيا'), // the operator swapped the two headers by mistake
        (4, 0): TextCellValue('البطاقة الخضراء'),
        (3, 2): IntCellValue(5300),
      });
      final plan = planAgentPriceMatrix(
          sheet: parseAgentPriceMatrix(edited)!, agents: {'s1': _green, 's2': _roots}, enforceFloor: true);
      expect(plan.pricesByAgent.keys, ['s1'], reason: 'the column whose id row says s1');
    });

    test('a column for an account this caller may not price is ignored and named', () {
      final edited = _edit(bytes, {(4, 2): IntCellValue(5500)});
      final plan =
          planAgentPriceMatrix(sheet: parseAgentPriceMatrix(edited)!, agents: {'s1': _green}, enforceFloor: true);
      expect(plan.foreignAgents, ['جذور اسيا']);
      expect(plan.pricesByAgent, isEmpty);
    });

    test('PROD-147: a calculated cell\'s binary tail is read as whole dinars', () {
      // 7000 × 1.1 is 7700.000000000001 in binary numbers; Excel shows 7700 and keeps the tail.
      final edited = _edit(bytes, {(3, 2): DoubleCellValue(7000 * 1.1)});
      final plan = planAgentPriceMatrix(
          sheet: parseAgentPriceMatrix(edited)!, agents: {'s1': _green, 's2': _roots}, enforceFloor: true);
      expect(plan.changes.map((c) => '${c.agentId} ${c.sku} ${c.before}→${c.after}'), ['s1 ASIA-5 5100→7700']);
      expect(plan.pricesByAgent['s1'], [
        {'sku': 'ASIA-5', 'governorate': '', 'price': 7700},
      ]);
    });

    test('zero, words and a category the agent does not have are skipped, not sent', () {
      final edited = _edit(bytes, {
        (3, 2): IntCellValue(0),
        (3, 3): TextCellValue('غالي'),
        (4, 4): IntCellValue(90000), // PS-100 is hidden for جذور اسيا
      });
      final sheet = parseAgentPriceMatrix(edited)!;
      expect(sheet.unreadable, 1);
      final plan = planAgentPriceMatrix(sheet: sheet, agents: {'s1': _green, 's2': _roots}, enforceFloor: true);
      expect(plan.skipped, 2);
      expect(plan.pricesByAgent, isEmpty);
    });
  });

  group('PROD-147: a price read from a sheet cell', () {
    test('is whole dinars, with thousands commas and spaces allowed', () {
      expect(sheetPrice('${7000 * 1.1}'), 7700); // '7700.000000000001'
      expect(sheetPrice('3850.0000000000005'), 3850);
      expect(sheetPrice('7,700'), 7700);
      expect(sheetPrice(' 67375 '), 67375);
      expect(sheetPrice('7699.6'), 7700);
    });

    test('is null when the cell is not a number', () {
      expect(sheetPrice(''), isNull);
      expect(sheetPrice('غالي'), isNull);
      expect(sheetPrice('NaN'), isNull);
      expect(sheetPrice('Infinity'), isNull);
    });
  });
}
