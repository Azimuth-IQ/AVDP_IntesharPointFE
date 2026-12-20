import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/balance_transfer/presentation/recipient_tile.dart';
import 'package:inteshar/features/chat/data/chat_repository.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-077 (the owner, 6 Dec): wherever a shop is listed, show its owner's name and phone
/// beside the shop's name.
void main() {
  group('the owner line', () {
    test('owner · phone, whichever are known', () {
      expect(shopOwnerText('أحمد علي حسن', '07701234567'), 'أحمد علي حسن · 07701234567');
      expect(shopOwnerText('أحمد علي حسن', ''), 'أحمد علي حسن');
      expect(shopOwnerText(' ', '07701234567'), '07701234567');
      expect(shopOwnerText('', ''), '');
    });

    test('the shared shop row reads both from the server', () {
      final r = EntitySummaryRow.fromJson(const {
        'id': 's1', 'name': 'مكتب سعد', 'type': 'STORE',
        'ownerName': 'أحمد علي حسن', 'ownerPhone': '07701234567',
      });
      expect(r.ownerLine, 'أحمد علي حسن · 07701234567');
      // An older server sends neither: no line, nothing breaks.
      expect(EntitySummaryRow.fromJson(const {'id': 'a1', 'type': 'AGENT1'}).ownerLine, '');
    });

    test('a chat thread with a shop reads them too', () {
      final t = ChatThread.fromJson(const {
        'withId': 's1', 'withName': 'مكتب سعد', 'withTier': 'STORE',
        'withOwnerName': 'أحمد علي حسن', 'withOwnerPhone': '07701234567',
      });
      expect(t.ownerLine, 'أحمد علي حسن · 07701234567');
    });

    test('a transfer to a shop reads them too', () {
      final g = GrantRow.fromJson(const {
        'destId': 's1', 'destName': 'مكتب سعد',
        'destOwnerName': 'أحمد علي حسن', 'destOwnerPhone': '07701234567',
      });
      expect(g.destOwnerName, 'أحمد علي حسن');
      expect(g.destOwnerPhone, '07701234567');
    });
  });

  testWidgets('sending balance: a shop row shows its owner and phone', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildBrandThemes().light,
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: RecipientTile(
          row: const EntitySummaryRow(
              id: 's1', name: 'مكتب سعد', type: EntityType.STORE,
              ownerName: 'أحمد علي حسن', ownerPhone: '07701234567'),
          selected: false,
          onTap: () {},
        ),
      ),
    ));
    expect(find.textContaining('أحمد علي حسن · 07701234567'), findsOneWidget);
  });

  test('every shop list shows the line', () {
    String src(String p) => File(p).readAsStringSync();
    expect(src('lib/features/entities/presentation/entity_directory_page.dart'), contains('entity.ownerLine'));
    expect(src('lib/shared/widgets/entity_search_picker.dart'), contains('e.ownerLine'));
    expect(src('lib/shared/widgets/entity_search_picker.dart'), contains('r.ownerLine'));
    expect(src('lib/features/system_activity/presentation/system_activity_page.dart'), contains('row.ownerLine'));
    expect(src('lib/features/agents/presentation/agent_detail_page.dart'), contains('row.ownerLine'));
    // PROD-137: the home page's rows now come from the server's credit summary, each with its own owner line.
    expect(src('lib/features/dashboard/presentation/dashboard_page.dart'), contains('shown[i].ownerLine'));
    expect(src('lib/features/chat/presentation/chat_threads_page.dart'), contains('t.ownerLine'));
    expect(src('lib/features/balance_transfer/presentation/transfers_page.dart'),
        contains('shopOwnerText(g.destOwnerName, g.destOwnerPhone)'));
  });
}
