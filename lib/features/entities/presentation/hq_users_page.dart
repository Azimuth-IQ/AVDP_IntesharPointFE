import 'package:flutter/material.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/core/storage/session_storage.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/presentation/confirm_code_dialog.dart';
import 'package:inteshar/features/entities/presentation/hq_user_form.dart';
import 'package:inteshar/features/entities/presentation/new_password_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

String _tr(BuildContext c, String ar, String en) =>
    Localizations.localeOf(c).languageCode == 'ar' ? ar : en;

/// HQ's own users (spec الادمن r7): who signs in, and since PROD-204 which sections and buttons are open to each. Uses
/// the single-user endpoints (add/update/remove) which avoid the full-entity-PUT childrenIds bug.
class HqUsersPage extends ConsumerStatefulWidget {
  const HqUsersPage({super.key});

  @override
  ConsumerState<HqUsersPage> createState() => _HqUsersPageState();
}

class _HqUsersPageState extends ConsumerState<HqUsersPage> {
  List<EntityUser>? _users;
  List<EntityUser>? _archived;
  bool _loading = true;
  Object? _error;
  String _entityId = '';

  /// UX-156: the archive is a segment of THIS screen, not a separate
  /// destination. Someone who just archived a user looks for it here.
  bool _showArchive = false;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authStateProvider).valueOrNull;
    if (auth is AuthAuthenticated) {
      _entityId = auth.entity.id;
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = EntityRepository(ref.read(apiClientProvider));
      // Both lists every time: the segment control shows the archive count, and
      // archiving moves a row from one list to the other.
      final users = await repo.listUsers(_entityId);
      final archived = await repo.listArchivedUsers(_entityId);
      if (mounted) {
        setState(() {
          _users = users;
          _archived = archived;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _openForm({EntityUser? existing}) async {
    if (!await showHqUserForm(context, entityId: _entityId, existing: existing) || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(existing == null
            ? _tr(context, 'أُضيف المستخدم', 'User added')
            // The server goes by it at once; a website that is open shows what it read when it was opened.
            : _tr(context, 'تم الحفظ. يراه المستخدم عند فتح الموقع من جديد.',
                'Saved. The user sees it the next time the website is opened.'))));
    _load();
    if (existing?.phone == await sessionStorage.getCurrentPhone() && mounted) {
      await ref.read(authStateProvider.notifier).refresh();
    }
  }

  /// PROD-204: HQ's users are administered on this page alone, so the way out of a forgotten password is here too.
  Future<void> _resetPassword(EntityUser u) async {
    final typed = await askNewPassword(context, u.phone);
    if (typed == null || !mounted) return;
    try {
      await EntityRepository(ref.read(apiClientProvider)).resetPassword(_entityId, u.phone, typed);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_tr(context, 'تمت إعادة تعيين كلمة المرور', 'Password reset'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  /// A user with chosen sections of its own leaves alone whoever may open more; the server refuses the same.
  bool _mayTouch(EntityUser u) {
    final mine = ref.read(authStateProvider).signedIn?.entity.effectiveHqOptions;
    return mine == null || (u.hqOptions != null && u.hqOptions!.every(mine.contains));
  }

  /// Archives a user (UX-156).
  ///
  /// The customer asked whether deleting a user moves it somewhere or cancels it
  /// for good. The dialog answers that in words before anything happens, because
  /// the previous prompt ("Remove 07…?") described an irreversible delete and
  /// performed one.
  Future<void> _archive(EntityUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          icon: Icon(Icons.inventory_2_outlined, color: cs.error),
          title: Text(_tr(ctx, 'أرشفة المستخدم', 'Archive user')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_tr(
                ctx,
                'سيتوقف ${u.phone} عن تسجيل الدخول فوراً وينتقل إلى الأرشيف. '
                    'لا يُحذف الحساب — يمكنك إعادة تفعيله لاحقاً بنفس كلمة المرور.',
                '${u.phone} stops being able to sign in immediately and moves to '
                    'the archive. The account is not deleted — you can restore it '
                    'later with the same password.',
              )),
              const SizedBox(height: IntesharSpacing.md),
              // The number staying taken is the surprise worth stating up front:
              // it is the one thing an admin will try to do next and be refused.
              Text(
                _tr(
                  ctx,
                  'يبقى رقم الهاتف محجوزاً لهذا الحساب ولا يمكن استخدامه لمستخدم جديد.',
                  'The phone number stays reserved for this account and cannot be '
                      'reused for a new user.',
                ),
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(_tr(ctx, 'إلغاء', 'Cancel'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: cs.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_tr(ctx, 'أرشفة', 'Archive')),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    // Same class of action as revoking a POS: it takes someone's login away.
    final code = await showConfirmCodeDialog(
      context,
      title: _tr(context, 'تأكيد الأرشفة', 'Confirm archiving'),
      warning: _tr(
        context,
        'سيتم إيقاف دخول ${u.phone} ونقله إلى الأرشيف.',
        '${u.phone} will be signed out and moved to the archive.',
      ),
      confirmLabel: _tr(context, 'أرشفة', 'Archive'),
    );
    if (code == null || !mounted) return;
    try {
      await EntityRepository(ref.read(apiClientProvider))
          .archiveUser(_entityId, u.phone, totp: code);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_tr(context, 'تمت الأرشفة', 'User archived'))));
      }
      _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(serverReason(e) ?? friendlyError(e, context))));
      }
    }
  }

  /// Brings an archived user back into service.
  Future<void> _restore(EntityUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          icon: Icon(Icons.restore_outlined, color: cs.primary),
          title: Text(_tr(ctx, 'إعادة تفعيل المستخدم', 'Restore user')),
          content: Text(_tr(
            ctx,
            'سيتمكن ${u.phone} من تسجيل الدخول بنفس كلمة المرور وتطبيق المصادقة '
                'كما كان، وتعود صلاحياته كما هي.',
            '${u.phone} will be able to sign in with the same password and '
                'authenticator as before, with their capabilities unchanged.',
          )),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(_tr(ctx, 'إلغاء', 'Cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(_tr(ctx, 'إعادة تفعيل', 'Restore'))),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;
    try {
      await EntityRepository(ref.read(apiClientProvider))
          .restoreUser(_entityId, u.phone);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_tr(context, 'تمت إعادة التفعيل', 'User restored'))));
      }
      _load();
    } catch (e) {
      if (mounted) {
        // Prefer the server's words: "AGENT2 may have at most 1 user(s)" is the
        // answer, and a generic failure would leave the admin guessing.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(serverReason(e) ?? friendlyError(e, context))));
      }
    }
  }

  Future<void> _resetTotp(EntityUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_tr(ctx, 'إعادة تعيين المصادقة الثنائية', 'Reset 2FA')),
        content: Text(_tr(
            ctx,
            'سيُطلب من ${u.phone} ربط تطبيق المصادقة من جديد عند تسجيل الدخول التالي.',
            'Will require ${u.phone} to re-enroll an authenticator on next login.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_tr(ctx, 'إلغاء', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_tr(ctx, 'إعادة تعيين', 'Reset'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await EntityRepository(ref.read(apiClientProvider)).resetUserTotp(u.phone);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                _tr(context, 'تمت إعادة تعيين المصادقة الثنائية', '2FA reset'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaxWidthBox(
      child: Column(
        children: [
          PageHeader(
            eyebrow: _tr(context, 'الادمن', 'Admin'),
            title: _tr(context, 'المستخدمون / المشرفون', 'Users & supervisors'),
            subtitle: _tr(context, 'لكل مستخدم أقسامه وأزراره', 'Each user has its own sections and buttons'),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
            child: Column(
              children: [
                if (!_showArchive)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _openForm(),
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: Text(_tr(context, 'إضافة مشرف', 'Add supervisor')),
                    ),
                  ),
                const SizedBox(height: IntesharSpacing.sm2),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: false,
                        icon: const Icon(Icons.people_outline, size: 16),
                        label: Text(_tr(context, 'النشطون', 'Active')),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.inventory_2_outlined, size: 16),
                        // The count is on the tab: an archive you cannot tell is
                        // empty is one nobody opens.
                        label: Text(_archived == null || _archived!.isEmpty
                            ? _tr(context, 'الأرشيف', 'Archived')
                            : _tr(context, 'الأرشيف (${_archived!.length})',
                                'Archived (${_archived!.length})')),
                      ),
                    ],
                    selected: {_showArchive},
                    onSelectionChanged: (v) =>
                        setState(() => _showArchive = v.first),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    if (_showArchive) {
      final a = _archived ?? const <EntityUser>[];
      if (a.isEmpty) {
        return EmptyState(
            message: _tr(context, 'لا يوجد مستخدمون مؤرشفون',
                'No archived users'));
      }
      return ListView.separated(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
        itemCount: a.length,
        separatorBuilder: (_, _) => const SizedBox(height: IntesharSpacing.sm2),
        itemBuilder: (_, i) =>
            _ArchivedUserCard(user: a[i], onRestore: _mayTouch(a[i]) ? () => _restore(a[i]) : null),
      );
    }
    final u = _users;
    if (u == null || u.isEmpty) {
      return EmptyState(
          message: _tr(context, 'لا يوجد مستخدمون بعد', 'No users yet'));
    }
    return ListView.separated(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
      itemCount: u.length,
      separatorBuilder: (_, _) => const SizedBox(height: IntesharSpacing.sm2),
      itemBuilder: (_, i) => _UserCard(
        user: u[i],
        buttons: !_mayTouch(u[i])
            ? const []
            : [
                (Icons.key_outlined, _tr(context, 'إعادة تعيين كلمة المرور', 'Reset password'), () => _resetPassword(u[i])),
                (Icons.lock_reset, _tr(context, 'إعادة تعيين 2FA', 'Reset 2FA'), () => _resetTotp(u[i])),
                (Icons.edit_outlined, _tr(context, 'الأقسام والأزرار', 'Sections and buttons'), () => _openForm(existing: u[i])),
                (Icons.inventory_2_outlined, _tr(context, 'أرشفة المستخدم', 'Archive user'), () => _archive(u[i])),
              ],
      ),
    );
  }
}

/// A retired account: who it was, when it was archived and by whom, and the one
/// action that applies to it (null: this user of HQ may open more than the one looking).
class _ArchivedUserCard extends StatelessWidget {
  final EntityUser user;
  final VoidCallback? onRestore;
  const _ArchivedUserCard({required this.user, required this.onRestore});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final when = user.archivedAt == null ? '' : Formatters.dateTime(Formatters.baghdad(user.archivedAt!));
    return InkCard(
      ruleColor: cs.outline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: monoText(user.phone,
                  size: 14, color: cs.onSurfaceVariant, w: FontWeight.w800),
            ),
            // UX-127: this asked for 10, which is on no scale — and StampPill
            // has clamped to its 12 floor since UX-142, so the argument only
            // ever misdescribed what shipped.
            StampPill(
              label: _tr(context, 'مؤرشف', 'Archived'),
              color: cs.onSurfaceVariant,
            ),
          ]),
          if (when.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              user.archivedBy.isEmpty
                  ? _tr(context, 'أُرشف في $when', 'Archived $when')
                  : _tr(context, 'أُرشف في $when بواسطة ${user.archivedBy}',
                      'Archived $when by ${user.archivedBy}'),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          if (onRestore != null) ...[
            const SizedBox(height: IntesharSpacing.sm2),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                key: Key('restore-user-${user.phone}'),
                onPressed: onRestore,
                icon: const Icon(Icons.restore_outlined, size: 16),
                label: Text(_tr(context, 'إعادة تفعيل', 'Restore')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One user of HQ: its phone, what it may open, and what can be done with it. The last button is the archive.
class _UserCard extends StatelessWidget {
  final EntityUser user;

  /// (icon, its name, what it does). UX-150: an icon without a name is no button anybody can know.
  final List<(IconData, String, VoidCallback)> buttons;
  const _UserCard({required this.user, required this.buttons});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final loc = Localizations.localeOf(context).languageCode;
    final open = user.hqOptions;
    return InkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: monoText(user.phone,
                  size: 14, color: cs.onSurface, w: FontWeight.w800),
            ),
            for (final (icon, name, act) in buttons)
              IconButton(
                tooltip: name,
                onPressed: act,
                icon: Icon(icon, size: 18, color: icon == buttons.last.$1 ? cs.error : null),
              ),
          ]),
          const SizedBox(height: IntesharSpacing.xs),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (user.opensEverything)
                _chip(context, _tr(context, 'وصول كامل', 'Full access'))
              else if (open != null)
                for (final s in kHqSections)
                  if (s.page == null && open.contains(s.key))
                    _chip(context, [s.label(loc), ?hqSectionNote(s, open, ar: loc == 'ar')].join(' · ')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext c, String label) {
    final ink = c.tones.brandInk;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: IntesharSpacing.sm2, vertical: IntesharSpacing.xs),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(IntesharRadii.pill),
        border: Border.all(color: ink.withValues(alpha: 0.3)),
      ),
      child: Text(label, style: IntesharType.sans(12, color: ink, w: FontWeight.w700)),
    );
  }
}
