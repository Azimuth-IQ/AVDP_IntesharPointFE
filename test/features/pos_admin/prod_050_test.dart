import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/entity_row_actions.dart';

/// PROD-050 (call with the client, 30 Nov): a main agent filters its POS by «مالتي» / a sub-agent and has the same
/// rights on its sub-agents' POS as on its own — unless HQ switched that off — never sending them balance.
void main() {
  String src(String path) => File(path).readAsStringSync();

  group('HQ\'s switch on the main agent', () {
    test('travels with the agent and is kept by any other edit', () {
      final m = EntityMeta.fromJson({'name': 'الانتشار', 'subPosManagementLocked': true});
      expect(m.subPosManagementLocked, isTrue);
      expect(m.toJson()['subPosManagementLocked'], isTrue);
      expect(EntityMeta.fromJson({'name': 'x'}).subPosManagementLocked, isFalse, reason: 'allowed by default');
      expect(m.copyWith(name: 'y').subPosManagementLocked, isTrue);
    });

    test('the agent form has the switch, and the sections card opens by itself when anything is hidden', () {
      final form = src('lib/features/agents/presentation/agent_form.dart');
      expect(form, contains("ValueKey('sub-pos-switch')"));
      expect(form, contains('subPosManagementLocked: _subPosLocked,'));
      expect(form, contains("ValueKey('sections-card')"));
      expect(form, contains('initiallyExpanded: _allowedSections.length != _sectionChoices.length || _hiddenOptions.isNotEmpty,'));
    });
  });

  group('«إدارة نقطة البيع» on a POS row of الهيكل التنظيمي', () {
    AuthAuthenticated who(EntityType type, Set<Capability> caps, {bool locked = false, String id = 'a1'}) =>
        AuthAuthenticated(
          entity: Entity(id: id, meta: EntityMeta(name: 'x', subPosManagementLocked: locked), type: type),
          role: UserRole.ADMIN,
          capabilities: caps,
          effectiveCapabilities: caps,
        );
    const own = EntitySummaryRow(id: 'p1', name: 'محل الوكيل', type: EntityType.STORE, parentId: 'a1');
    const subs = EntitySummaryRow(id: 'p2', name: 'مركز الغيث', type: EntityType.STORE, parentId: 's2');
    const agent = EntitySummaryRow(id: 's2', name: 'البطاقة الخضراء', type: EntityType.AGENT2, parentId: 'a1');

    test('a main agent with «إدارة نقاط البيع»: its own and its sub-agents\' POS', () {
      final main = who(EntityType.AGENT1, {Capability.MANAGE_POS});
      expect(canManagePosRowFor(main, own), isTrue);
      expect(canManagePosRowFor(main, subs), isTrue);
      expect(canManagePosRowFor(main, agent), isFalse, reason: 'only POS rows');
    });

    test('HQ switched it off: its own POS only', () {
      final main = who(EntityType.AGENT1, {Capability.MANAGE_POS}, locked: true);
      expect(canManagePosRowFor(main, own), isTrue);
      expect(canManagePosRowFor(main, subs), isFalse);
    });

    test('without «إدارة نقاط البيع», or a sub-agent, or nobody: none', () {
      expect(canManagePosRowFor(who(EntityType.AGENT1, {Capability.VIEW_REPORTS}), own), isFalse);
      expect(canManagePosRowFor(who(EntityType.AGENT2, {Capability.MANAGE_POS}, id: 's2'), subs), isFalse);
      expect(canManagePosRowFor(null, own), isFalse);
    });

    test('HQ: every POS', () {
      expect(canManagePosRowFor(who(EntityType.INTESHAR, {Capability.AGENT_ADMIN}, id: 'hq'), subs), isTrue);
    });
  });

  test('the POS page: «مالتي» / a sub-agent filter, its own grant button stays HQ\'s, the switch hides the filter', () {
    final page = src('lib/features/pos_admin/presentation/pos_admin_page.dart');
    expect(page, contains("ValueKey('pos-host-filter')"));
    expect(page, contains('String? get _effectiveId => widget.targetEntityId ?? _subAgentId ?? _myId;'));
    expect(page, contains('if (_isDrill || _signedInType != EntityType.AGENT1 || _subPosLocked) return;'));
    expect(page, contains("if (_isDrill && _signedInType == EntityType.INTESHAR && _shown('hq.pos.points'))"));
    // No balance action anywhere on this page: money still goes only to a direct child (server rule).
    expect(page.contains('/api/balance/grant') || page.contains('balanceGrant'), isFalse);
  });
}
