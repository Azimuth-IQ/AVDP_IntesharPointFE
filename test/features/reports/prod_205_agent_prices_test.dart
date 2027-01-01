import 'dart:async';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';

import '../suppliers/rabiaa_kit.dart' show loadAppFonts;
import 'reports_kit.dart';

/// PROD-205 (the client, 31 Dec: «التقارير سحب اكسل بكل أسعار الوكلاء في صفحة الوكيل الرئيسي»): on the Prices report a main
/// agent gets one Excel file, a line for each card and a column for each of its sub-agents.
class _Picker extends FilePicker {
  String? name;
  Uint8List? bytes;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    name = fileName;
    this.bytes = bytes;
    return fileName;
  }

  /// The saved sheet, line by line.
  List<List<Object?>> get lines => [
        for (final row in Excel.decodeBytes(bytes!).tables.values.single.rows)
          [
            for (final c in row)
              switch (c?.value) {
                IntCellValue(:final value) => value,
                TextCellValue(:final value) => '$value',
                null => null,
                final other => '$other',
              },
          ],
      ];

  /// How its numbers are written.
  Set<String> get formats => {
        for (final row in Excel.decodeBytes(bytes!).tables.values.single.rows)
          for (final c in row)
            if (c?.value is IntCellValue) c!.cellStyle!.numberFormat.formatCode,
      };
}

const _sheet = {
  'cards': [
    {'sku': 'PUBG60', 'name': 'PUBG 60', 'companyId': 'pubg', 'companyName': 'PUBG'},
    {'sku': 'ZAIN10', 'name': 'Zain 10', 'companyId': 'zain', 'companyName': 'Zain'},
    {'sku': 'ZAIN5', 'name': 'Zain 5', 'companyId': 'zain', 'companyName': 'Zain'},
    {'sku': 'LOOSE', 'name': 'Loose', 'companyId': null, 'companyName': null},
  ],
  'accounts': [
    {'id': 'me', 'name': 'الانتشار', 'prices': {'ZAIN5': 5100.0, 'ZAIN10': 10000.0, 'PUBG60': 1375.0, 'LOOSE': 0.0}},
    {'id': 'a', 'name': 'وكيل الكرادة', 'prices': {'ZAIN5': 5250.0, 'ZAIN10': 10000.0, 'LOOSE': 0.0}},
    {'id': 'b', 'name': 'وكيل البصرة', 'prices': {'ZAIN5': 5100.0, 'ZAIN10': 10400.0, 'PUBG60': 1375.0, 'LOOSE': 0.0}},
  ],
};

ReportsServer _server({dynamic sheet = _sheet}) => ReportsServer((path, q) => switch (path) {
      '/api/reports/prices/agents' => sheet,
      '/api/reports/prices' => {
          'inventoryWorth': 0,
          'rows': [
            {'sku': 'ZAIN5', 'name': 'Zain 5', 'companyId': 'zain', 'companyName': 'Zain', 'officialPrice': 5000, 'effectivePrice': 5100},
          ],
        },
      // HQ's order of the companies and cards: Zain first, and its 5 before its 10.
      '/api/company/readall' => [
          {'id': 'zain', 'name': 'Zain', 'displayOrder': 1},
          {'id': 'pubg', 'name': 'PUBG', 'displayOrder': 2},
        ],
      '/api/inventory/definition/readall' => [
          {'id': '1', 'sku': 'ZAIN5', 'name': 'Zain 5', 'companyId': 'zain', 'displayOrder': 1},
          {'id': '2', 'sku': 'ZAIN10', 'name': 'Zain 10', 'companyId': 'zain', 'displayOrder': 2},
          {'id': '3', 'sku': 'PUBG60', 'name': 'PUBG 60', 'companyId': 'pubg', 'displayOrder': 1},
        ],
      '/api/entity/children' => pageOf([
          {'id': 'a', 'name': 'وكيل الكرادة', 'type': 'AGENT2', 'parentId': 'me'},
          {'id': 'b', 'name': 'وكيل البصرة', 'type': 'AGENT2', 'parentId': 'me'},
        ]),
      '/api/entity/summary' => pageOf([
          if (q['type'] == 'AGENT1') {'id': 'main', 'name': 'الانتشار', 'type': 'AGENT1', 'parentId': 'me'},
          if (q['type'] == 'AGENT2') {'id': 'a', 'name': 'وكيل الكرادة', 'type': 'AGENT2', 'parentId': 'main'},
        ]),
      _ => pageOf(const []),
    });

final _all = find.byKey(const Key('export-all-agents'));

Future<void> _pick(WidgetTester t, String account) async {
  await t.tap(find.byType(DropdownButtonFormField<String>).first);
  await t.pumpAndSettle();
  await t.tap(find.text(account).last);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);
  late _Picker picker;
  setUp(() => FilePicker.platform = picker = _Picker());

  testWidgets('a main agent gets one file with the price of every card for each of its sub-agents', (t) async {
    final server = _server();
    await openReports(t, server);
    await openTab(t, 'Stock', 'Prices');
    expect(_all, findsOneWidget);
    await t.tap(_all);
    await t.pumpAndSettle();
    expect(server.asked('/api/reports/prices/agents'), [{'entityId': 'me'}]);
    expect(find.text('Report exported'), findsOneWidget);

    expect(picker.name, allOf(startsWith('prices-all-agents-'), endsWith('.xlsx')));
    final lines = picker.lines;
    final head = lines.indexWhere((l) => l.first == 'Company');
    expect([for (final l in lines.take(3)) l.take(2)], [
      ['Reports', 'Export all agents'],
      ['Report for', 'الانتشار'],
      ['Price', "What each agent's shops pay"],
    ]);
    expect(lines.sublist(head), [
      ['Company', 'Category', 'الانتشار', 'وكيل الكرادة', 'وكيل البصرة'],
      ['Zain', 'Zain 5', 5100, 5250, 5100],
      ['Zain', 'Zain 10', 10000, 10000, 10400],
      ['PUBG', 'PUBG 60', 1375, 'Hidden', 1375],
      ['Uncategorized', 'Loose', 'No price', 'No price', 'No price'],
    ], reason: 'in the order HQ gave the cards; a card hidden for an agent, and one without a price, say so');
    expect(picker.formats, {'0'}, reason: 'PROD-058: 1375, never «1,375», which an Arabic Excel shows as «1.375»');
  });

  testWidgets('it stays the main agent’s own file while it reads the prices of one sub-agent', (t) async {
    final server = _server();
    await openReports(t, server);
    await openTab(t, 'Stock', 'Prices');
    await _pick(t, 'وكيل الكرادة');
    expect(server.asked('/api/reports/prices').last, {'entityId': 'a'});
    await t.tap(_all);
    await t.pumpAndSettle();
    expect(server.asked('/api/reports/prices/agents').single, {'entityId': 'me'});
  });

  testWidgets('only on the Prices report, and not for a sub-agent or a shop', (t) async {
    await openReports(t, _server());
    for (final tab in ['Stock', 'Detailed']) {
      await openTab(t, 'Stock', tab);
      expect(_all, findsNothing, reason: tab);
      expect(find.text('Export'), findsOneWidget, reason: tab);
    }
    await openTab(t, 'Activity', 'Total sold');
    expect(_all, findsNothing);
    for (final type in [EntityType.AGENT2, EntityType.STORE]) {
      await t.pumpWidget(const SizedBox());
      await openReports(t, _server(), type: type, name: 'x');
      await t.tap(find.text('Stock').first);
      await t.pumpAndSettle();
      expect(find.text('Export'), findsOneWidget);
      expect(_all, findsNothing, reason: type.name);
    }
  });

  testWidgets('HQ: its main agents, or the sub-agents of the main agent it reads', (t) async {
    final server = _server();
    await openReports(t, server, type: EntityType.INTESHAR, name: 'HQ');
    await openTab(t, 'Stock', 'Prices');
    await t.tap(_all);
    await t.pumpAndSettle();
    expect(server.asked('/api/reports/prices/agents').single, {'entityId': 'me'});
    final head = picker.lines.firstWhere((l) => l.first == 'Company');
    expect(head.sublist(2), ['Base', 'وكيل الكرادة', 'وكيل البصرة'], reason: 'HQ’s own column is the price on the card');

    await _pick(t, 'الانتشار');
    await t.tap(_all);
    await t.pumpAndSettle();
    expect(server.asked('/api/reports/prices/agents').last, {'entityId': 'main'});

    await _pick(t, 'وكيل الكرادة');
    expect(_all, findsNothing, reason: 'a sub-agent has no agents');
  });

  testWidgets('while it is being made both buttons wait; a failure is said and it can be pressed again', (t) async {
    final server = _server();
    await openReports(t, server);
    await openTab(t, 'Stock', 'Prices');
    server.hold = Completer<void>();
    await t.tap(_all);
    await t.pump();
    expect(find.descendant(of: _all, matching: find.text('Exporting…')), findsOneWidget);
    expect(find.text('Export'), findsOneWidget, reason: 'the other button keeps its name');
    expect(t.widget<OutlinedButton>(_all).onPressed, isNull);
    server.answer = (p, q) => ApiException('الخادم مشغول · The server is busy', 503);
    server.hold!.complete();
    await t.pumpAndSettle();
    expect(picker.bytes, isNull);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(t.widget<OutlinedButton>(_all).onPressed, isNotNull);
  });

  testWidgets('with no card at all it says so instead of saving an empty file', (t) async {
    await openReports(t, _server(sheet: {'cards': const [], 'accounts': const []}));
    await openTab(t, 'Stock', 'Prices');
    await t.tap(_all);
    await t.pumpAndSettle();
    expect(find.text('Nothing to export'), findsOneWidget);
    expect(picker.bytes, isNull);
  });

  for (final lang in ['en', 'ar']) {
    testWidgets('both buttons stand whole beside each other on a phone ($lang)', (t) async {
      await openReports(t, _server(), size: const Size(360, 740), lang: lang);
      await t.tap(find.text(lang == 'ar' ? 'المخزون' : 'Stock').first);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      for (final words in lang == 'ar' ? ['تصدير كل الوكلاء', 'تصدير'] : ['Export all agents', 'Export']) {
        final text = find.text(words);
        expect(text, findsOneWidget);
        final p = t.renderObject<RenderParagraph>(find.descendant(of: text, matching: find.byType(RichText)));
        expect(p.didExceedMaxLines, isFalse, reason: words);
      }
      final a = t.getRect(_all), b = t.getRect(find.ancestor(of: find.text(lang == 'ar' ? 'تصدير' : 'Export'), matching: find.byType(OutlinedButton)));
      expect((a.center.dy - b.center.dy).abs(), lessThan(1), reason: 'one line');
      expect(a.overlaps(b), isFalse);
    });
  }
}
