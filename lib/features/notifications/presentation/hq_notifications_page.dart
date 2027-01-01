import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/notifications/application/notification_provider.dart';
import 'package:inteshar/features/notifications/presentation/notifications_compose_page.dart';
import 'package:inteshar/features/notifications/presentation/notifications_inbox_page.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/pill_tabs.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// HQ's notifications in two parts (PROD-206): «الواردة», what the system tells the head office (a card that runs low, an
/// agent without a price, somebody who forgot the password), and «إرسال», a notice of its own to agents and shops.
class HqNotificationsPage extends ConsumerStatefulWidget {
  const HqNotificationsPage({super.key});

  @override
  ConsumerState<HqNotificationsPage> createState() => _HqNotificationsPageState();
}

class _HqNotificationsPageState extends ConsumerState<HqNotificationsPage> with SingleTickerProviderStateMixin {
  /// PROD-204: without «إرسال إشعار» a user of HQ only reads what arrives.
  late final bool _sends = ref.shows('hq.notifications.send');
  late final _tabs = TabController(length: _sends ? 2 : 1, vsync: this);
  final _inbox = GlobalKey<NotificationsInboxState>();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final unread = ref.watch(notificationsUnreadCountProvider).valueOrNull ?? 0;
    final received = ar ? 'الواردة' : 'Received';
    return MaxWidthBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            eyebrow: ar ? 'الرسائل' : 'Messages',
            title: ar ? 'الإشعارات' : 'Notifications',
            subtitle: !_sends
                ? (ar ? 'ما يصل الإدارة' : 'What reaches headquarters')
                : (ar ? 'ما يصل الإدارة وما ترسله' : 'What reaches headquarters, and what it sends'),
            trailing: AnimatedBuilder(
              animation: _tabs,
              builder: (_, _) => _tabs.index != 0
                  ? const SizedBox.shrink()
                  : IconButton.filledTonal(
                      tooltip: ar ? 'تحديث' : 'Refresh',
                      onPressed: () => _inbox.currentState?.reload(),
                      icon: const Icon(Icons.refresh, size: 20),
                    ),
            ),
          ),
          if (_sends)
            PillTabs(controller: _tabs, labels: [
              unread == 0 ? received : '$received ($unread)',
              ar ? 'إرسال' : 'Send',
            ]),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [NotificationsInbox(key: _inbox), if (_sends) const SendNotificationTab()],
            ),
          ),
        ],
      ),
    );
  }
}
