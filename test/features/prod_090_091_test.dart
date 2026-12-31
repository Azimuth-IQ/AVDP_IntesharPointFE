import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/auth/hideable_options.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pos_admin/domain/pos_export.dart';

/// PROD-090 (HQ shows/hides each option on an agent's pages) and PROD-091 (HQ's Excel of every shop), client 9 Dec.
void main() {
  group('PROD-090 options HQ can hide', () {
    test('the options match the client\'s photo; the dashboard always stays', () {
      final keys = kHideableOptions.map((o) => o.key).toList();
      expect(keys, containsAll(['nav.hierarchy', 'nav.chat', 'nav.notifications', 'pos.edit', 'pos.activity',
          'pos.resetPin', 'pos.password', 'pos.resetTotp', 'pos.stop', 'pos.archive']));
      expect(keys.any((k) => k.contains('dashboard')), isFalse);
    });

    test('hidden for the account → not shown; nothing hidden → everything shown', () {
      final me = Entity.fromJson({'id': 'a2', 'type': 'AGENT2', 'meta': <String, dynamic>{}, 'effectiveHiddenFeatures': ['pos.stop']});
      expect(optionVisible(me, 'pos.stop'), isFalse);
      expect(optionVisible(me, 'pos.edit'), isTrue);
      expect(optionVisible(null, 'pos.stop'), isTrue);
    });

    test('HQ\'s choice round-trips; an agent form that never loaded it sends nothing', () {
      const e = Entity(id: 'a1', meta: EntityMeta(name: 'x'), type: EntityType.AGENT1, hiddenFeatures: ['nav.chat']);
      expect(Entity.fromJson(e.toJson()).hiddenFeatures, ['nav.chat']);
      const plain = Entity(id: 'a1', meta: EntityMeta(name: 'x'), type: EntityType.AGENT1);
      expect(plain.toJson().containsKey('hiddenFeatures'), isFalse, reason: 'null = unchanged on the server');
    });

    test('the menu, the shop buttons and HQ\'s form are wired', () {
      expect(File('lib/shared/widgets/app_scaffold.dart').readAsStringSync(), contains("'nav.chat'"));
      final pos = File('lib/features/pos_admin/presentation/pos_admin_page.dart').readAsStringSync();
      for (final k in ['pos.edit', 'pos.activity', 'pos.resetPin', 'pos.password', 'pos.resetTotp', 'pos.stop', 'pos.archive']) {
        expect(pos, contains("_shown('$k')"), reason: k);
      }
      expect(File('lib/features/agents/presentation/agent_form.dart').readAsStringSync(),
          contains('hiddenFeatures: _hiddenOptions.toList()'));
    });
  });

  group('PROD-091 every shop to Excel', () {
    final row = PosExportRow.fromJson({
      'shopId': 's1', 'shopName': 'ركن الجوال', 'ownerName': 'زين العابدين علي قاسم', 'phone': '07770577185',
      'address': 'الكريعات', 'governorate': 'BAGHDAD', 'agentName': 'صب الكريعات', 'agentType': 'AGENT2',
      'mainAgentName': 'الانتشار', 'status': 'STOPPED', 'locationPinned': true, 'latitude': 33.4, 'longitude': 44.3,
      'createdAt': '2026-12-09T22:45:00Z', 'balance': 25000, 'cardsSold': 12, 'lastSaleAt': '2026-12-10T07:05:00Z',
    });

    test('one row per shop, matching the headers, numbers kept as numbers, Baghdad times', () {
      final cells = posExportCells(row, ar: true);
      expect(cells.length, posExportHeaders(ar: true).length);
      expect(cells[0], 'ركن الجوال');
      // PROD-200 put «المندوب» after the owner.
      expect(cells[2], '');
      expect(cells[7], 'فرعي');
      expect(cells[9], 'موقوفة');
      expect(cells[10], 'نعم');
      expect(cells[13], '2026-12-10 01:45');
      expect(cells[14], 25000);
      expect(cells[15], 12);
      expect(cells[16], '2026-12-10 10:05');
    });

    test('HQ\'s page has the all-shops and the per-agent export', () {
      final page = File('lib/features/pos_admin/presentation/pos_network_view.dart').readAsStringSync();
      expect(page, contains('_export(null'));
      expect(page, contains('_export(r.entityId'));
    });
  });
}
