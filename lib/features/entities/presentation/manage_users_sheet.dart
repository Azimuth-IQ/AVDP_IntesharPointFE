import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/user_access_dialog.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/new_password_field.dart';
import 'package:inteshar/core/auth/password_rule.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// "Archive N users" in Arabic, which does not simply take a number and a
/// plural: two is its own dual form, 3–10 take the plural, and 11+ go back to
/// the singular accusative. Getting this wrong is small but reads as machine
/// output in a confirmation people are meant to trust.
///
/// UX-156 changed the verb from حذف (delete) to أرشفة (archive), because the
/// action changed: the account is retired and restorable, not destroyed.
String arArchiveUsersCount(int n) {
  if (n == 1) return 'أرشفة مستخدم';
  if (n == 2) return 'أرشفة مستخدمين';
  if (n <= 10) return 'أرشفة $n مستخدمين';
  return 'أرشفة $n مستخدماً';
}

class ManageUsersSheet extends StatefulWidget {
  final Entity entity;
  final Future<void> Function(List<EntityUser> users) onSave;
  // Manage EXISTING users in place (the tree is the single management surface):
  final Future<void> Function(String phone, String newPassword) onResetPassword;
  final Future<void> Function(String phone) onResetTotp;
  /// PROD-111: HQ sets one user's sections and hidden options (null = not offered — only HQ, only on agents).
  final Future<void> Function(EntityUser user, UserAccess access)? onEditAccess;

  const ManageUsersSheet({
    super.key,
    required this.entity,
    required this.onSave,
    required this.onResetPassword,
    required this.onResetTotp,
    this.onEditAccess,
  });

  @override
  State<ManageUsersSheet> createState() => _ManageUsersSheetState();
}

class _ManageUsersSheetState extends State<ManageUsersSheet> {
  late List<EntityUser> _users;
  /// Phones of existing users marked for deletion, committed only on save.
  final Set<String> _pendingRemoval = {};
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  UserRole _selectedRole = UserRole.ADMIN;
  bool _obscurePass = true;
  bool _saving = false;
  String? _addError;

  @override
  void initState() {
    super.initState();
    // UX-156: the sheet manages users in SERVICE. Archived ones are invisible
    // here, and must stay out of the list the save diffs against — diffing them
    // as "removed" would re-archive an already-archived account (409).
    _users = List.of(widget.entity.liveUsers);
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  /// UX-96: **ADMIN only, on every tier.**
  ///
  /// A shop used to offer `USER` here as well, and it was the closest thing in
  /// the app to a "create the shop's operator" button. But a POS operator is a
  /// user with `isPos == true`, and only the quota-gated POS onboarding flow can
  /// set that flag — so the account this produced could not sell, and the POS
  /// admin screen went on reporting "This shop has no POS user". The one flow
  /// that looked like POS onboarding was the one that wasn't.
  List<UserRole> get _allowedRoles => const [UserRole.ADMIN];

  /// Says where the operator account actually comes from, on the tier where
  /// someone would look for it here.
  bool get _isStore => widget.entity.type == EntityType.STORE;

  /// True when the new-user sub-form has been typed into but not committed.
  /// Creating a login is why people open this sheet, so a draft this far along
  /// is an intention, not leftovers.
  bool get _hasDraft =>
      _phoneCtrl.text.trim().isNotEmpty || _passCtrl.text.trim().isNotEmpty;

  /// Validates the sub-form and appends the user to [_users]. Returns false and
  /// leaves [_addError] set when the draft cannot be accepted, so a caller can
  /// stop rather than carry on past a half-typed login.
  bool _tryAddUser() {
    final l = AppLocalizations.of(context)!;
    final phone = _phoneCtrl.text.trim();
    final pass = _passCtrl.text.trim();

    if (phone.isEmpty) {
      setState(() => _addError = l.manageUsersPhoneRequired);
      return false;
    }
    if (pass.isEmpty) {
      setState(() => _addError = l.manageUsersPasswordRequired);
      return false;
    }
    if (!RegExp(r'^07\d{9}$').hasMatch(phone)) {
      setState(() => _addError = l.invalidPhone);
      return false;
    }
    // PROD-008: the strong rule (the checklist under the field shows what is missing).
    final weak = PasswordRule.validate(pass, ar: _ar);
    if (weak != null) {
      setState(() => _addError = weak);
      return false;
    }
    if (_users.any((u) => u.phone == phone)) {
      setState(() => _addError = l.manageUsersPhoneDuplicate);
      return false;
    }

    final id = 'u-$phone-${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      _users.add(
        EntityUser(id: id, phone: phone, password: pass, role: _selectedRole),
      );
      _addError = null;
    });
    _phoneCtrl.clear();
    _passCtrl.clear();
    return true;
  }

  /// True when this user already exists on the server, so dropping them is a
  /// real deletion rather than discarding an unsaved row.
  bool _isPersisted(EntityUser u) =>
      widget.entity.liveUsers.any((x) => x.phone == u.phone);

  /// The users that would exist after a save — [_users] less anything marked
  /// for removal. Everything that asks "how many users will be left" must go
  /// through this and not [_users].
  List<EntityUser> get _effectiveUsers =>
      _users.where((u) => !_pendingRemoval.contains(u.phone)).toList();

  void _removeUser(EntityUser u) {
    // A row that was never saved has no server side to delete: dropping it is
    // free and reversible by re-typing, so it just goes.
    if (!_isPersisted(u)) {
      setState(
        () => _users.removeWhere((x) => x.id == u.id && x.phone == u.phone),
      );
      return;
    }
    // A real user is only MARKED here. Vanishing on tap read as "done" while
    // the deletion actually happened later at Save, so the operator never got
    // a chance to object to something irreversible.
    setState(() => _pendingRemoval.add(u.phone));
  }

  void _undoRemove(EntityUser u) {
    setState(() => _pendingRemoval.remove(u.phone));
  }

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String ar, String en) => _ar ? ar : en;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _resetPassword(EntityUser u) async {
    final ctrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          _ar ? 'كلمة مرور جديدة لـ ${u.phone}' : 'New password for ${u.phone}',
        ),
        // PROD-008: the strong rule, with its checklist; Save stays in the dialog until
        // every point is met.
        content: Form(
          key: formKey,
          child: NewPasswordField(allowGenerate: true, 
            controller: ctrl,
            autofocus: true,
            label: _ar ? 'كلمة المرور' : 'Password',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(ctx, ctrl.text.trim());
              }
            },
            child: Text(_ar ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
    if (pass == null) return;
    if (!PasswordRule.isStrong(pass)) {
      return;
    }
    try {
      await widget.onResetPassword(u.phone, pass);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _ar ? 'تمت إعادة تعيين كلمة المرور' : 'Password reset',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  Future<void> _resetTotp(EntityUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_ar ? 'إعادة تعيين المصادقة الثنائية' : 'Reset 2FA'),
        content: Text(
          _ar
              ? 'سيُطلب من ${u.phone} إعادة التسجيل في المصادقة الثنائية عند الدخول التالي.'
              : '${u.phone} will re-enroll in two-factor authentication on next login.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_ar ? 'إعادة تعيين' : 'Reset'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.onResetTotp(u.phone);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _ar ? 'تمت إعادة تعيين المصادقة الثنائية' : '2FA reset',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  /// PROD-111: one user's sections and hidden options, saved at once (not with the sheet's Save).
  Future<void> _editAccess(EntityUser u) async {
    final access = await showUserAccessDialog(context,
        user: u, mainAgent: widget.entity.type == EntityType.AGENT1);
    if (access == null || !mounted) return;
    try {
      await widget.onEditAccess!(u, access);
      if (!mounted) return;
      setState(() {
        _users = [
          for (final x in _users)
            x.phone == u.phone ? x.copyWith(capabilities: access.capabilities, hiddenFeatures: access.hidden) : x,
        ];
      });
      _snack(_t('تم حفظ أقسام وأزرار المستخدم', "The user's sections and buttons were saved"));
    } catch (e) {
      if (mounted) _snack(friendlyError(e, context));
    }
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context)!;

    // A phone and password typed into the sub-form and never "registered" used
    // to be dropped on the floor: Save reported success and no login existed.
    // Filling those fields IS the request, so save folds the draft in — or
    // stops on its error rather than discarding it.
    if (_hasDraft && !_tryAddUser()) {
      _snack(_t(
        'أكمل بيانات المستخدم الجديد أو امسحها قبل الحفظ.',
        'Finish or clear the new user before saving.',
      ));
      return;
    }

    final remaining = _effectiveUsers;
    // Counts what SURVIVES the save. Checking _users would happily let the
    // operator mark every user for removal and only find out server-side.
    if (remaining.isEmpty) {
      setState(() => _addError = l.manageUsersAtLeastOne);
      return;
    }

    // Archiving a login is the heaviest thing this sheet does, so the accounts
    // are named out loud — phone by phone — before anything is written.
    if (_pendingRemoval.isNotEmpty) {
      final going = _users
          .map((u) => u.phone)
          .where(_pendingRemoval.contains)
          .toList();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            icon: Icon(Icons.inventory_2_outlined, color: cs.error),
            title: Text(_ar
                ? '${arArchiveUsersCount(going.length)}؟'
                : (going.length == 1
                    ? 'Archive user?'
                    : 'Archive ${going.length} users?')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // UX-156: this used to say "can't be undone", which is now
                // false — and a warning that overstates the damage is as bad
                // as one that understates it. It stops the login and keeps
                // the record; the archive is where it goes.
                Text(_ar
                    ? (going.length == 1
                        ? 'لن يعود بإمكانه تسجيل الدخول، وينتقل الحساب إلى الأرشيف. يمكن إعادة تفعيله لاحقاً.'
                        : 'لن يعود بإمكان هؤلاء تسجيل الدخول، وتنتقل حساباتهم إلى الأرشيف. يمكن إعادة تفعيلها لاحقاً.')
                    : (going.length == 1
                        ? 'This person can no longer sign in and their account moves to the archive. It can be restored later.'
                        : 'These people can no longer sign in and their accounts move to the archive. They can be restored later.')),
                const SizedBox(height: IntesharSpacing.md),
                ...going.map((p) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(p,
                          style: GoogleFonts.jetBrainsMono(
                              fontSize: IntesharScale.bodyLg,
                              letterSpacing: 0.4)),
                    )),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(_ar ? 'إلغاء' : 'Cancel'),
              ),
              FilledButton(
                key: const Key('confirm-user-removal'),
                style: FilledButton.styleFrom(backgroundColor: cs.error),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(_ar ? 'أرشفة' : 'Archive'),
              ),
            ],
          );
        },
      );
      if (ok != true) return;
    }

    setState(() => _saving = true);
    try {
      await widget.onSave(List.unmodifiable(remaining));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.manageUsersErrorSaving)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final entityName = widget.entity.meta.name.isNotEmpty
        ? widget.entity.meta.name
        : widget.entity.id;

    // UX-131/127: handle, title (display **26** against the canonical 24),
    // keyboard inset and height cap were all hand-rolled here. SheetFrame owns
    // them; Save is pinned so it stays reachable while a long roster scrolls.
    return SheetFrame(
      eyebrow: l.manageUsersSectionLabel,
      title: l.manageUsersTitle,
      subtitle: entityName,
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.manageUsersSave),
        ),
      ),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Existing users
            if (_users.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.md),
                child: Text(
                  l.manageUsersEmpty,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              ..._users.map(
                (u) => _UserRow(
                  user: u,
                  canReset: _isPersisted(u),
                  markedForRemoval: _pendingRemoval.contains(u.phone),
                  onRemove: () => _removeUser(u),
                  onUndoRemove: () => _undoRemove(u),
                  onResetPassword: () => _resetPassword(u),
                  onResetTotp: () => _resetTotp(u),
                  onEditAccess: widget.onEditAccess == null || !_isPersisted(u) ? null : () => _editAccess(u),
                ),
              ),

            const SizedBox(height: IntesharSpacing.lg),

            // The sub-form is boxed so its own commit button reads as belonging
            // to it and not to the sheet. Two bare buttons stacked in one column
            // both looked like "the" commit, and the wrong one was pressed.
            Container(
              padding: const EdgeInsets.all(IntesharSpacing.lg),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(IntesharRadii.md),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.manageUsersNewUser,
                    style: IntesharType.overline(color: cs.onPrimaryContainer),
                  ),
                  const SizedBox(height: IntesharSpacing.md),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(11),
                    ],
                    // UX-12: Enter walks phone → password → role instead of
                    // doing nothing. Not a submit: the role dropdown below is
                    // part of the same record.
                    textInputAction: TextInputAction.next,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 14,
                      color: cs.onSurface,
                      letterSpacing: 0.6,
                    ),
                    decoration: InputDecoration(labelText: l.manageUsersPhone),
                  ),
                  const SizedBox(height: IntesharSpacing.md),
                  TextField(
                    controller: _passCtrl,
                    obscureText: _obscurePass,
                    textInputAction: TextInputAction.next,
                    // PROD-008: redraw the checklist under the field as they type.
                    onChanged: (_) => setState(() {}),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 14,
                      color: cs.onSurface,
                      letterSpacing: 0.8,
                    ),
                    decoration: InputDecoration(
                      labelText: l.manageUsersPassword,
                      suffixIcon: IconButton(
                        // UX-150.
                        tooltip: _obscurePass
                            ? (_ar ? 'إظهار كلمة المرور' : 'Show password')
                            : (_ar ? 'إخفاء كلمة المرور' : 'Hide password'),
                        icon: Icon(
                          _obscurePass
                              ? Icons.visibility
                              : Icons.visibility_off,
                          size: 18,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePass = !_obscurePass),
                      ),
                    ),
                  ),
                  const SizedBox(height: IntesharSpacing.sm),
                  PasswordRuleChecklist(value: _passCtrl.text),
                  const SizedBox(height: IntesharSpacing.md),
                  DropdownButtonFormField<UserRole>(
                    initialValue: _selectedRole,
                    decoration: InputDecoration(labelText: l.manageUsersRole),
                    items: _allowedRoles
                        .map((r) =>
                            DropdownMenuItem(value: r, child: Text(r.name)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedRole = v);
                    },
                  ),
                  // UX-96: on a shop this is the form people reach for when they
                  // want a till operator. It cannot make one — say so here,
                  // rather than let them find out from the POS screen later.
                  if (_isStore) ...[
                    const SizedBox(height: IntesharSpacing.sm2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline,
                            size: 15, color: cs.onSurfaceVariant),
                        const SizedBox(width: IntesharSpacing.sm),
                        Expanded(
                          child: Text(
                            _t(
                              'هذا الحساب مدير للمتجر ولا يستطيع البيع. مستخدم نقطة البيع '
                                  'يُنشأ من شاشة "نقاط البيع" فقط.',
                              'This account administers the shop and cannot sell. '
                                  'A till operator is created only from the POS points screen.',
                            ),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_addError != null) ...[
                    const SizedBox(height: IntesharSpacing.sm2),
                    Text(_addError!,
                        style: TextStyle(color: cs.error, fontSize: 12)),
                  ],
                  const SizedBox(height: IntesharSpacing.md),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _tryAddUser(),
                      icon: const Icon(Icons.person_add_alt, size: 16),
                      label: Text(l.manageUsersRegisterButton),
                    ),
                  ),
                  const SizedBox(height: 6),
                  // Says out loud what the two buttons do differently, since a
                  // draft left here is now folded into the save either way.
                  Text(
                    _t(
                      'يُضاف المستخدم إلى القائمة أعلاه — والحفظ بالأسفل يكتب القائمة.',
                      'Adds the user to the list above — the button below writes '
                          'the list.',
                    ),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}

class _UserRow extends StatelessWidget {
  final EntityUser user;
  final bool canReset;
  final bool markedForRemoval;
  final VoidCallback onRemove;
  final VoidCallback onUndoRemove;
  final VoidCallback onResetPassword;
  final VoidCallback onResetTotp;
  final VoidCallback? onEditAccess; // PROD-111
  const _UserRow({
    required this.user,
    required this.canReset,
    required this.markedForRemoval,
    required this.onRemove,
    required this.onUndoRemove,
    required this.onResetPassword,
    required this.onResetTotp,
    this.onEditAccess,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final color = markedForRemoval
        ? cs.error
        : user.role == UserRole.ADMIN
            ? cs.onPrimaryContainer
            : IntesharColors.sage;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.xs),
      child: InkCard(
        ruleColor: color,
        // UX-135: this was `EdgeInsets.fromLTRB(14, 10, 8, 10)` — physical
        // edges on a card whose `ruleColor` stripe is drawn at the START edge.
        // In Arabic the stripe moves to the right and the 14 of clearance for
        // it stayed on the left, so the rule sat 8px from the row's content in
        // the app's primary locale and 14px in English. Directional insets keep
        // the clearance with the stripe.
        padding: const EdgeInsetsDirectional.fromSTEB(
            14, IntesharSpacing.sm2, IntesharSpacing.sm, IntesharSpacing.sm2),
        child: Row(
          children: [
            Icon(Icons.person_outline, size: 18, color: cs.onSurfaceVariant),
            const SizedBox(width: IntesharSpacing.md),
            Expanded(
              child: SelectableText(
                user.phone,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: IntesharScale.bodyLg,
                  color: markedForRemoval ? cs.onSurfaceVariant : cs.onSurface,
                  letterSpacing: 0.4,
                  decoration:
                      markedForRemoval ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            StampPill(
              label: markedForRemoval
                  ? (ar ? 'سيُحذف' : 'Removing')
                  : user.role.name,
              color: color,
            ),
            const SizedBox(width: IntesharSpacing.xs),
            // A marked row offers only the way back. Leaving the menu live
            // would let it be "removed" twice and hide the undo behind it.
            if (markedForRemoval)
              TextButton(
                key: Key('undo-remove-${user.phone}'),
                onPressed: onUndoRemove,
                child: Text(ar ? 'تراجع' : 'Undo'),
              )
            else if (canReset)
              PopupMenuButton<String>(
                key: Key('remove-${user.phone}'),
                // UX-121: an unlabelled `⋮` next to a user row could be reset,
                // remove or anything else — name it rather than leaving the
                // framework's generic "Show menu".
                tooltip: ar ? 'إجراءات المستخدم' : 'User actions',
                icon: Icon(
                  Icons.more_vert,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                onSelected: (v) {
                  if (v == 'pass') {
                    onResetPassword();
                  } else if (v == 'totp') {
                    onResetTotp();
                  } else if (v == 'remove') {
                    onRemove();
                  } else if (v == 'access') {
                    onEditAccess?.call();
                  }
                },
                itemBuilder: (ctx) {
                  return [
                    // PROD-111: HQ picks this user's sections and buttons.
                    if (onEditAccess != null)
                      PopupMenuItem(
                        value: 'access',
                        child: Text(ar ? 'الأقسام والأزرار' : 'Sections and buttons'),
                      ),
                    PopupMenuItem(
                      value: 'pass',
                      child: Text(
                        ar ? 'إعادة تعيين كلمة المرور' : 'Reset password',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'totp',
                      child: Text(
                        ar ? 'إعادة تعيين المصادقة الثنائية' : 'Reset 2FA',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(ar ? 'حذف المستخدم' : 'Remove user'),
                    ),
                  ];
                },
              )
            else
              // UX-150: an icon-only, unrecoverable delete with no name on it.
              IconButton(
                key: Key('remove-${user.phone}'),
                tooltip: ar ? 'حذف المستخدم' : 'Remove user',
                icon: Icon(Icons.delete_outline, color: cs.error, size: 18),
                onPressed: onRemove,
              ),
          ],
        ),
      ),
    );
  }
}
