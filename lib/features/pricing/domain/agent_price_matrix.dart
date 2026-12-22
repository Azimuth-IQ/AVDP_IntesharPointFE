import 'dart:typed_data';

import 'package:excel/excel.dart' hide Border;
import 'package:inteshar/features/pricing/domain/pricing_models.dart';

/// PROD-041 (client, 29 Nov; the owner, 30 Nov): ONE price sheet for every agent — a row per category, then the
/// official price and a column per agent — that can be edited and uploaded back.
///
/// The sheet:
///
/// | row | col 0 | col 1 | col 2 | col 3… |
/// |---|---|---|---|---|
/// | 0 | الرمز | الاسم | السعر الرسمي | each agent's name |
/// | 1 | [matrixIdMarker] | "do not edit" | | each agent's id |
/// | 2… | sku | name | official | that agent's price |
///
/// PROD-058 (client, 2 Dec): for a Main / Sub Agent's own sheet, col 2 is that account's OWN current price (what HQ
/// priced it at — what its agents inherit), headed with its name, not HQ's official price. HQ's sheet keeps official.
///
/// The id row is what the upload matches columns by, so renaming or moving a column can never send prices to
/// the wrong agent. A cell is the agent's own price, or — in grey italics — what it inherits (no price of its
/// own yet); blank when the category is hidden for that agent. On the way back an empty cell, or a price equal
/// to what the agent already sells at, changes nothing.

/// The first cell of the id row; how an uploaded file is recognised as this sheet.
const String matrixIdMarker = 'agent-id';

/// An agent (a column) and its prices as `/api/pricing/catalog?entityId=` returned them.
class MatrixAgent {
  final String id;
  final String name;
  final PricingCatalog catalog;
  const MatrixAgent({required this.id, required this.name, required this.catalog});

  CategoryPriceRow? row(String sku) {
    for (final r in catalog.rows) {
      if (r.sku == sku) return r;
    }
    return null;
  }
}

/// The wording the sheet carries.
class MatrixLabels {
  final String sku, name, official, idRow, sheet, notesSheet;
  final List<String> notes;
  const MatrixLabels({
    required this.sku,
    required this.name,
    required this.official,
    required this.idRow,
    required this.sheet,
    required this.notesSheet,
    required this.notes,
  });
}

/// The categories, in order: [primary] first (the list on screen, already filtered), then any category only
/// another agent has, so no agent's price is left out.
List<CategoryPriceRow> matrixRows(List<CategoryPriceRow> primary, List<MatrixAgent> agents,
    {bool Function(CategoryPriceRow)? keep}) {
  final seen = <String>{};
  final out = <CategoryPriceRow>[];
  for (final r in primary) {
    if (seen.add(r.sku)) out.add(r);
  }
  for (final a in agents) {
    for (final r in a.catalog.rows) {
      if ((keep == null || keep(r)) && seen.add(r.sku)) out.add(r);
    }
  }
  return out;
}

/// The cell for [agent] × [sku]: its own price, else what it inherits (`inherited: true`), or null when the
/// category is hidden for it.
({num price, bool inherited})? matrixCell(MatrixAgent agent, String sku) {
  final r = agent.row(sku);
  if (r == null) return null;
  final own = r.agentPrice;
  return own != null ? (price: own, inherited: false) : (price: r.effectivePrice, inherited: true);
}

/// The workbook: the price sheet, then a short notes sheet. Null when there is nothing to write.
Uint8List? buildAgentPriceMatrixXlsx({
  required List<CategoryPriceRow> rows,
  required List<MatrixAgent> agents,
  required MatrixLabels labels,
  Map<String, num>? basePrices,
}) {
  if (rows.isEmpty || agents.isEmpty) return null;
  final excel = Excel.createExcel();
  final sheetName = _sheetName(labels.sheet, 'Prices');
  final sheet = excel[sheetName];
  excel.setDefaultSheet(sheetName);
  if (excel.tables.containsKey('Sheet1') && sheetName != 'Sheet1') excel.delete('Sheet1');

  // PROD-058 follow-up (client, 3 Dec): «#,##0» showed 1375 as «1.375» in an Excel whose thousands separator is a
  // dot, and it was read as one dinar. Plain numbers read the same in every locale.
  final number = CellStyle();
  final inherited = CellStyle(italic: true, fontColorHex: ExcelColor.fromHexString('#8A8A8A'));
  final idStyle = CellStyle(italic: true, fontColorHex: ExcelColor.fromHexString('#8A8A8A'));
  final head = CellStyle(bold: true);
  void put(int col, int row, CellValue v, [CellStyle? style]) =>
      sheet.updateCell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row), v, cellStyle: style);

  put(0, 0, TextCellValue(labels.sku), head);
  put(1, 0, TextCellValue(labels.name), head);
  put(2, 0, TextCellValue(labels.official), head);
  put(0, 1, TextCellValue(matrixIdMarker), idStyle);
  put(1, 1, TextCellValue(labels.idRow), idStyle);
  for (var a = 0; a < agents.length; a++) {
    put(3 + a, 0, TextCellValue(agents[a].name), head);
    put(3 + a, 1, TextCellValue(agents[a].id), idStyle);
  }
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    final y = 2 + i;
    put(0, y, TextCellValue(r.sku));
    put(1, y, TextCellValue(r.name));
    put(2, y, _num(basePrices?[r.sku] ?? r.officialPrice), number);
    for (var a = 0; a < agents.length; a++) {
      final c = matrixCell(agents[a], r.sku);
      if (c != null) put(3 + a, y, _num(c.price), c.inherited ? inherited : number);
    }
  }
  sheet.setColumnWidth(1, 28);
  for (var a = 0; a < agents.length; a++) {
    sheet.setColumnWidth(3 + a, 18);
  }

  final notes = excel[_sheetName(labels.notesSheet, 'Notes')];
  for (var i = 0; i < labels.notes.length; i++) {
    notes.updateCell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: i), TextCellValue(labels.notes[i]));
  }
  notes.setColumnWidth(0, 90);

  final encoded = excel.encode();
  return encoded == null ? null : Uint8List.fromList(encoded);
}

CellValue _num(num v) => v == v.roundToDouble() ? IntCellValue(v.round()) : DoubleCellValue(v.toDouble());

String _sheetName(String name, String fallback) {
  final safe = name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  if (safe.isEmpty) return fallback;
  return safe.length > 31 ? safe.substring(0, 31) : safe;
}

/// PROD-147 (Ammar, 22 Dec): a price read from a sheet cell, in whole dinars; null when it is not a number. A
/// calculated cell (7000 × 1.1) arrives as the binary number 7700.000000000001: Excel shows 7700 but keeps and exports
/// the whole number, and the price box showed it.
int? sheetPrice(String raw) {
  final v = num.tryParse(raw.replaceAll(',', '').trim());
  return v == null || !v.isFinite ? null : v.round();
}

/// One price read back from the sheet.
class MatrixPrice {
  final String agentId;
  final String agentName;
  final String sku;
  final num price;
  const MatrixPrice(this.agentId, this.agentName, this.sku, this.price);
}

/// An uploaded sheet read back: every non-empty agent cell, and the agent columns found (id → header).
class ParsedMatrix {
  final List<MatrixPrice> prices;
  final Map<String, String> agents;

  /// Non-empty agent cells that are not a number.
  final int unreadable;
  const ParsedMatrix({required this.prices, required this.agents, required this.unreadable});
}

/// Reads [bytes] as the all-agents sheet, or null when the file is not one (an ordinary one-account sheet).
ParsedMatrix? parseAgentPriceMatrix(Uint8List bytes) {
  final Excel book;
  try {
    book = Excel.decodeBytes(bytes);
  } catch (_) {
    return null;
  }
  for (final table in book.tables.values) {
    if (table.rows.length < 2) continue;
    String cell(List<Data?> row, int i) => (i < row.length ? row[i]?.value?.toString().trim() : null) ?? '';
    final ids = table.rows[1];
    if (cell(ids, 0) != matrixIdMarker) continue;
    final header = table.rows[0];
    final columns = <int, String>{}; // column → agent id
    final agents = <String, String>{};
    for (var c = 3; c < ids.length; c++) {
      final id = cell(ids, c);
      if (id.isEmpty) continue;
      columns[c] = id;
      agents[id] = cell(header, c).isEmpty ? id : cell(header, c);
    }
    final prices = <MatrixPrice>[];
    var unreadable = 0;
    for (var y = 2; y < table.rows.length; y++) {
      final row = table.rows[y];
      final sku = cell(row, 0);
      if (sku.isEmpty) continue;
      for (final e in columns.entries) {
        final raw = cell(row, e.key).replaceAll(',', '');
        if (raw.isEmpty) continue; // empty = no change
        final v = sheetPrice(raw); // PROD-147: whole dinars
        if (v == null) {
          unreadable++;
          continue;
        }
        prices.add(MatrixPrice(e.value, agents[e.value]!, sku, v));
      }
    }
    return ParsedMatrix(prices: prices, agents: agents, unreadable: unreadable);
  }
  return null;
}

/// A price the sheet changes.
class MatrixChange {
  final String agentId, agentName, sku, name;
  final num before;
  final num after;
  const MatrixChange(this.agentId, this.agentName, this.sku, this.name, this.before, this.after);
}

/// A price under its floor (Asiacell / Zain may not go below what the agent inherits): never sent.
class MatrixFloorError {
  final String agentId, agentName, sku, name;
  final num price;
  final num floor;
  const MatrixFloorError(this.agentId, this.agentName, this.sku, this.name, this.price, this.floor);
}

/// What an uploaded sheet would do, worked out before anything is saved.
class MatrixPlan {
  /// Per agent, in the sheet's column order: the prices to send (`{sku, governorate: '', price}`).
  final Map<String, List<Map<String, dynamic>>> pricesByAgent;
  final List<MatrixChange> changes;
  final List<MatrixFloorError> belowFloor;

  /// Prices equal to what the agent already sells at.
  final int unchanged;

  /// Zero or negative prices (a card is never free) and categories the agent does not have.
  final int skipped;

  /// Agent columns this account may not price (not one of its agents), by header.
  final List<String> foreignAgents;

  const MatrixPlan({
    required this.pricesByAgent,
    required this.changes,
    required this.belowFloor,
    required this.unchanged,
    required this.skipped,
    required this.foreignAgents,
  });

  int changesFor(String agentId) => pricesByAgent[agentId]?.length ?? 0;
}

/// Compares [sheet] with each agent's current prices ([agents], the accounts this caller may price).
/// [enforceFloor] is false for HQ, which is not held to the floor (PROD-038).
MatrixPlan planAgentPriceMatrix({
  required ParsedMatrix sheet,
  required Map<String, MatrixAgent> agents,
  required bool enforceFloor,
}) {
  final byAgent = <String, List<Map<String, dynamic>>>{};
  final changes = <MatrixChange>[];
  final belowFloor = <MatrixFloorError>[];
  final foreign = <String>[];
  var unchanged = 0;
  var skipped = 0;
  for (final e in sheet.agents.entries) {
    if (!agents.containsKey(e.key)) foreign.add(e.value);
  }
  for (final p in sheet.prices) {
    final agent = agents[p.agentId];
    if (agent == null) continue;
    final row = agent.row(p.sku);
    if (row == null || p.price <= 0) {
      skipped++;
      continue;
    }
    final current = row.agentPrice ?? row.effectivePrice;
    if (p.price == current) {
      unchanged++;
      continue;
    }
    final floor = enforceFloor ? row.floor : null;
    if (floor != null && p.price < floor) {
      belowFloor.add(MatrixFloorError(p.agentId, agent.name, p.sku, row.name, p.price, floor));
      continue;
    }
    changes.add(MatrixChange(p.agentId, agent.name, p.sku, row.name, current, p.price));
    byAgent.putIfAbsent(p.agentId, () => []).add({'sku': p.sku, 'governorate': '', 'price': p.price});
  }
  return MatrixPlan(
    pricesByAgent: byAgent,
    changes: changes,
    belowFloor: belowFloor,
    unchanged: unchanged,
    skipped: skipped,
    foreignAgents: foreign,
  );
}
