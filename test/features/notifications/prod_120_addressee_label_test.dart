import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/notifications/domain/app_notification.dart';

/// PROD-120 (Ahmed, 17 Dec): HQ → الإشعارات showed a chip «inteshar-root» on the «وكلاء بدون تسعير» alerts, and he read
/// it as an agent he had never created: «هذا الوكيل ما موجود ضمن النظام». It is the head office's own internal id —
/// the notice was addressed to HQ. The chip now says who, in words.
void main() {
  AppNotification notice(Map<String, dynamic> extra) => AppNotification.fromJson({
        'id': 'n1',
        'title': 'وكلاء بدون تسعير',
        'audience': 'ENTITY',
        ...extra,
      });

  test('a notice to the head office says «المقر الرئيسي», never its id', () {
    final n = notice({'entityId': 'inteshar-root', 'audienceEntityName': 'Inteshar Point', 'audienceEntityType': 'INTESHAR'});
    expect(n.audienceEntityLabel(arabic: true), 'المقر الرئيسي');
    expect(n.audienceEntityLabel(arabic: false), 'Head office');
  });

  test('also from a server that does not send names yet', () {
    final n = notice({'entityId': 'inteshar-root'});
    expect(n.audienceEntityLabel(arabic: true), 'المقر الرئيسي');
  });

  test('a notice to an agent or a shop says its name', () {
    final n = notice({'entityId': 'agent-1795', 'audienceEntityName': 'الانتشار', 'audienceEntityType': 'AGENT1'});
    expect(n.audienceEntityLabel(arabic: true), 'الانتشار');
    expect(n.audienceEntityLabel(arabic: false), 'الانتشار');
  });

  test('with no name at all the id is the last resort', () {
    final n = notice({'entityId': 'agent-1795'});
    expect(n.audienceEntityLabel(arabic: true), 'agent-1795');
  });

  test('the new fields survive a copy', () {
    final n = notice({'entityId': 'a', 'audienceEntityName': 'x', 'audienceEntityType': 'AGENT2'}).copyWith(isRead: true);
    expect(n.audienceEntityName, 'x');
    expect(n.audienceEntityType, 'AGENT2');
  });
}
