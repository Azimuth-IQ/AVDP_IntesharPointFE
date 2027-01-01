import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/core/auth/password_rule.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/new_password_field.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// PROD-204 (the client, 31 Dec: «عند إضافة مستخدم جديد ادمن - اتاحة الأقسام وتفاصيلها للاضهار او الاخفاء»): a new user of
/// HQ, or the sections and buttons of an [existing] one. True once it is saved.
Future<bool> showHqUserForm(BuildContext context, {required String entityId, EntityUser? existing}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _HqUserForm(entityId: entityId, existing: existing),
  );
  return saved ?? false;
}

class _HqUserForm extends ConsumerStatefulWidget {
  final String entityId;
  final EntityUser? existing;
  const _HqUserForm({required this.entityId, this.existing});

  @override
  ConsumerState<_HqUserForm> createState() => _HqUserFormState();
}

class _HqUserFormState extends ConsumerState<_HqUserForm> {
  late final _phone = TextEditingController(text: widget.existing?.phone ?? '');
  final _password = TextEditingController();

  /// Whoever is giving: a user with chosen sections of its own gives no more than those, and never everything.
  late final Entity? _me = ref.read(authStateProvider).signedIn?.entity;
  late final List<HqSection> _offered = hqOffered(_me, {...?widget.existing?.hqOptions});

  late final bool _hadEverything = widget.existing?.opensEverything ?? false;
  late bool _everything = _hadEverything;

  /// What is ticked. Somebody who had everything starts with everything ticked once «وصول كامل» is switched off. (It asks
  /// what the user HAD: this is worked out when the list is first drawn, and the switch is off by then.)
  late final Set<String> _open =
      _hadEverything ? {for (final s in _offered) s.key} : {...?widget.existing?.hqOptions};

  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.existing != null;
  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  List<HqSection> _buttonsOf(HqSection s) => [for (final b in _offered) if (b.page == s.key) b];

  /// A section opens with all its buttons, and takes them along when it goes.
  void _tickSection(HqSection s, bool on) => setState(() {
        final lines = [s.key, for (final b in _buttonsOf(s)) b.key];
        on ? _open.addAll(lines) : _open.removeAll(lines);
      });

  void _tickButton(HqSection b, bool on) => setState(() {
        on ? _open.add(b.key) : _open.remove(b.key);
        // The reports are nothing but their three groups; every other section can still be read without a button.
        if (b.page == 'hq.reports' && !hqButtonsOf('hq.reports').any((x) => _open.contains(x.key))) {
          _open.remove('hq.reports');
        }
      });

  String? _problem(List<String> lines) {
    if (_phone.text.trim().isEmpty) return _ar ? 'أدخل رقم الهاتف' : 'Enter a phone';
    if (!_isEdit) {
      if (_password.text.trim().isEmpty) return _ar ? 'أدخل كلمة مرور' : 'Enter a password';
      // PROD-008: the strong rule (the checklist under the field shows what is missing).
      final weak = PasswordRule.validate(_password.text, ar: _ar);
      if (weak != null) return weak;
    }
    if (_everything || lines.isNotEmpty) return null;
    return _ar ? 'اختر قسماً واحداً على الأقل، أو «وصول كامل».' : 'Choose at least one section, or full access.';
  }

  Future<void> _save() async {
    final lines = [for (final s in kHqSections) if (_open.contains(s.key)) s.key];
    final problem = _problem(lines);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    // The server works out the permissions of chosen sections itself. One goes along all the same: to a server that
    // doesn't know the sections, none at all would mean everything.
    final capabilities = {_everything ? Capability.AGENT_ADMIN : Capability.VIEW_PRICE_LOG};
    final hqOptions = _everything ? null : lines;
    try {
      final repo = EntityRepository(ref.read(apiClientProvider));
      if (_isEdit) {
        await repo.updateUser(
            phone: widget.existing!.phone, role: UserRole.ADMIN, capabilities: capabilities, hqOptions: hqOptions);
      } else {
        await repo.addUser(
          entityId: widget.entityId,
          phone: _phone.text.trim(),
          password: _password.text.trim(),
          role: UserRole.ADMIN,
          capabilities: capabilities,
          hqOptions: hqOptions,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(e, context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = _ar;
    return SheetFrame(
      title: _isEdit ? (ar ? 'الأقسام والأزرار' : 'Sections and buttons') : (ar ? 'مشرف جديد' : 'New supervisor'),
      // The list is long: what is missing is said beside «حفظ», where the press was.
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: IntesharSpacing.sm),
              child: Text(_error!, key: const ValueKey('hq-user-error'), style: IntesharText.body(color: cs.error)),
            ),
          FilledButton(
            key: const ValueKey('hq-user-save'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(ar ? 'حفظ' : 'Save'),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._signIn(cs),
          const SizedBox(height: IntesharSpacing.sm),
          if (_me?.effectiveHqOptions == null)
            SwitchListTile(
              key: const ValueKey('hq-user-everything'),
              contentPadding: EdgeInsets.zero,
              title: Text(ar ? 'وصول كامل' : 'Full access',
                  style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
              subtitle: Text(
                  ar ? 'كل الأقسام والأزرار، وما يُضاف لاحقاً أيضاً' : 'Every section and button, also those added later',
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
              value: _everything,
              onChanged: _saving ? null : (v) => setState(() => _everything = v),
            ),
          if (!_everything) ..._choice(cs),
        ],
      ),
    );
  }

  List<Widget> _signIn(ColorScheme cs) => [
        TextField(
          controller: _phone,
          enabled: !_isEdit,
          keyboardType: TextInputType.phone,
          // UX-12: Enter moves to the password; not a submit, the sections come after this pair.
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: _ar ? 'رقم الهاتف' : 'Phone',
            hintText: '07700000000',
            // A greyed-out field with no reason reads as a bug.
            helperText: _isEdit
                ? (_ar ? 'رقم الهاتف هو اسم الدخول ولا يمكن تغييره.' : 'The phone is the login and cannot be changed.')
                : null,
            helperMaxLines: 2,
          ),
        ),
        if (!_isEdit) ...[
          const SizedBox(height: IntesharSpacing.md),
          // Masked: typed in an office, often with the new supervisor looking on.
          NewPasswordField(
            allowGenerate: true,
            controller: _password,
            label: _ar ? 'كلمة المرور المبدئية' : 'Initial password',
          ),
          const SizedBox(height: IntesharSpacing.xs),
          Text(_ar ? 'سيُطلب منه تغييرها عند أول تسجيل دخول' : 'They will be asked to change it on first login',
              style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        ],
      ];

  List<Widget> _choice(ColorScheme cs) {
    final ar = _ar;
    final all = _offered.every((s) => _open.contains(s.key));
    return [
      const SizedBox(height: IntesharSpacing.sm),
      Row(children: [
        Expanded(
          child: Text(ar ? 'الأقسام المفتوحة لهذا المستخدم' : 'Sections open to this user',
              style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
        ),
        TextButton(
          key: const ValueKey('hq-user-all'),
          onPressed: _saving
              ? null
              : () => setState(() => all ? _open.clear() : _open.addAll([for (final s in _offered) s.key])),
          child: Text(all ? (ar ? 'إلغاء الكل' : 'Clear') : (ar ? 'تحديد الكل' : 'Select all')),
        ),
      ]),
      Text(ar ? 'علّم القسم ليُفتح له، ثم اختر أزراره.' : 'Tick a section to open it, then choose its buttons.',
          style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
      for (final MapEntry(:key, :value) in kNavGroups.entries)
        if (_offered.any((s) => s.group == key)) ...[
          SectionLabel(ar ? value.$1 : value.$2,
              padding: const EdgeInsets.only(top: IntesharSpacing.lg, bottom: IntesharSpacing.xs)),
          for (final s in _offered)
            if (s.group == key) _section(s, cs),
        ],
    ];
  }

  Widget _section(HqSection s, ColorScheme cs) {
    final lang = Localizations.localeOf(context).languageCode;
    final on = _open.contains(s.key);
    final buttons = on ? _buttonsOf(s) : const <HqSection>[];
    final note = on ? hqSectionNote(s, _open, ar: _ar) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CheckboxListTile(
        key: ValueKey('hq-section-${s.key}'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: on,
        title: Text(s.label(lang), style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
        secondary: note == null ? null : Text(note, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        onChanged: _saving ? null : (v) => _tickSection(s, v ?? false),
      ),
      if (buttons.isNotEmpty)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 40, bottom: IntesharSpacing.sm),
          child: Wrap(spacing: IntesharSpacing.sm, runSpacing: IntesharSpacing.xs, children: [
            for (final b in buttons)
              FilterChip(
                key: ValueKey('hq-button-${b.key}'),
                label: Text(b.label(lang)),
                selected: _open.contains(b.key),
                onSelected: _saving ? null : (v) => _tickButton(b, v),
              ),
          ]),
        ),
    ]);
  }
}
