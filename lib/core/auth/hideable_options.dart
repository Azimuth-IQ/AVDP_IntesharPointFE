import 'package:inteshar/features/entities/domain/entity.dart';

/// PROD-090 (client, 9 Dec): the options HQ can show or hide on an agent's pages — beyond the three section switches
/// («عرض التقارير», «إدارة نقاط البيع», «إرسال الكروت»). Hidden for the agent and its whole subtree (a main agent's
/// hidden options are hidden for its sub-agents too). The server refuses a hidden shop action; the app hides it.
/// The keys match the backend's `FeatureGuard.KEYS`. The dashboard always stays.
class HideableOption {
  final String key;
  final String ar;
  final String en;
  final bool menu; // a menu section (true) or a button on each shop (false)
  const HideableOption(this.key, this.ar, this.en, {this.menu = false});

  String label(String lang) => lang == 'ar' ? ar : en;
}

const List<HideableOption> kHideableOptions = [
  HideableOption('nav.hierarchy', 'الهيكل التنظيمي', 'Hierarchy', menu: true),
  HideableOption('nav.chat', 'المحادثات', 'Conversations', menu: true),
  HideableOption('nav.notifications', 'الإشعارات', 'Notifications', menu: true),
  HideableOption('pos.edit', 'تعديل', 'Edit'),
  HideableOption('pos.activity', 'سجل الحركة', 'Activity log'),
  HideableOption('pos.resetPin', 'إعادة تعيين الرمز', 'Reset PIN'),
  HideableOption('pos.password', 'تغيير كلمة المرور', 'Change password'),
  HideableOption('pos.resetTotp', 'إعادة تعيين المصادقة', 'Reset 2FA'),
  HideableOption('pos.stop', 'إيقاف / تفعيل', 'Stop / start'),
  HideableOption('pos.archive', 'أرشفة', 'Archive'),
];

/// Whether [key] is shown to the signed-in account [me]. An agent sees everything HQ didn't hide; one of HQ's own users
/// with chosen sections only what was chosen for it (PROD-204, keys of `kHqSections`); everybody else everything.
bool optionVisible(Entity? me, String key) {
  final open = me?.effectiveHqOptions;
  if (open != null) return open.contains(key);
  return !(me?.effectiveHiddenFeatures.contains(key) ?? false);
}
