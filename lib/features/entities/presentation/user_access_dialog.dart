import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/auth/hideable_options.dart';
import 'package:inteshar/features/entities/domain/entity.dart';

/// What HQ chose for one user: its sections (empty = all, as before) and the options hidden for it.
typedef UserAccess = ({Set<Capability> capabilities, List<String> hidden});

/// The four sections an agent's user can be given — the same switches as the agent's own «الوصول المتقدم».
const List<Capability> kUserSectionChoices = [
  Capability.VIEW_REPORTS,
  Capability.MANAGE_PRICING,
  Capability.MANAGE_POS,
  Capability.CREATE_TRANSACTIONS,
];

/// PROD-111 (Ammar, 14 Dec): «اريد مثل هاي الصلاحيات على اليوزر داخل الوكيل». HQ shows or hides, for ONE user of an
/// agent, the same sections, menu items and shop buttons it can hide for the whole agent. What HQ hid for the agent
/// itself stays hidden for every user. Returns the choice, or null when cancelled.
Future<UserAccess?> showUserAccessDialog(BuildContext context, {required EntityUser user, required bool mainAgent}) {
  return showDialog<UserAccess>(
    context: context,
    builder: (_) => _UserAccessDialog(user: user, mainAgent: mainAgent),
  );
}

/// The capabilities to save for [ticked] sections: none (= every section, the way every user started) when all are
/// ticked, else exactly the ticked ones.
Set<Capability> capabilitiesFor(Set<Capability> ticked, {required bool mainAgent}) {
  final offered = kUserSectionChoices.where((c) => mainAgent || c != Capability.MANAGE_PRICING).toSet();
  return offered.every(ticked.contains) ? <Capability>{} : ticked.intersection(offered);
}

class _UserAccessDialog extends StatefulWidget {
  final EntityUser user;
  final bool mainAgent;
  const _UserAccessDialog({required this.user, required this.mainAgent});

  @override
  State<_UserAccessDialog> createState() => _UserAccessDialogState();
}

class _UserAccessDialogState extends State<_UserAccessDialog> {
  late final Set<Capability> _sections;
  late final Set<String> _hidden = {...?widget.user.hiddenFeatures};

  List<Capability> get _offered =>
      kUserSectionChoices.where((c) => widget.mainAgent || c != Capability.MANAGE_PRICING).toList();

  @override
  void initState() {
    super.initState();
    final caps = widget.user.capabilities;
    // No capabilities (or the full-admin flag) = every section, the way every user started.
    _sections = (caps.isEmpty || caps.contains(Capability.AGENT_ADMIN)) ? _offered.toSet() : caps.intersection(_offered.toSet());
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final ar = lang == 'ar';
    final cs = Theme.of(context).colorScheme;
    Widget chip(String label, bool on, ValueChanged<bool> set) =>
        FilterChip(label: Text(label), selected: on, onSelected: set);
    Widget group(String title, List<Widget> chips) => Padding(
          padding: const EdgeInsets.only(top: IntesharSpacing.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: IntesharType.sans(13, color: cs.onSurface, w: IntesharWeight.semibold)),
            const SizedBox(height: IntesharSpacing.sm),
            Wrap(spacing: IntesharSpacing.sm, runSpacing: IntesharSpacing.sm, children: chips),
          ]),
        );
    return AlertDialog(
      title: Text(ar ? 'أقسام وأزرار ${widget.user.phone}' : 'Sections and buttons for ${widget.user.phone}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              ar
                  ? 'لهذا المستخدم فقط. ما أخفيته عن الوكيل نفسه يبقى مخفياً عن كل مستخدميه.'
                  : 'For this user only. What you hid for the agent itself stays hidden for all its users.',
              style: IntesharType.sans(12, color: cs.onSurfaceVariant),
            ),
            group(ar ? 'الأقسام' : 'Sections', [
              for (final c in _offered)
                chip(c.label(lang), _sections.contains(c), (v) => setState(() => v ? _sections.add(c) : _sections.remove(c))),
            ]),
            group(ar ? 'أقسام القائمة' : 'Menu sections', [
              for (final o in kHideableOptions.where((o) => o.menu))
                chip(o.label(lang), !_hidden.contains(o.key), (v) => setState(() => v ? _hidden.remove(o.key) : _hidden.add(o.key))),
            ]),
            group(ar ? 'أزرار كل نقطة بيع' : 'Buttons on each shop', [
              for (final o in kHideableOptions.where((o) => !o.menu))
                chip(o.label(lang), !_hidden.contains(o.key), (v) => setState(() => v ? _hidden.remove(o.key) : _hidden.add(o.key))),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(ar ? 'إلغاء' : 'Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop<UserAccess>((
            capabilities: capabilitiesFor(_sections, mainAgent: widget.mainAgent),
            hidden: [for (final o in kHideableOptions) if (_hidden.contains(o.key)) o.key],
          )),
          child: Text(ar ? 'حفظ' : 'Save'),
        ),
      ],
    );
  }
}
