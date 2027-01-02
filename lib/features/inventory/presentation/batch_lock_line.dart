import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/entities/presentation/confirm_code_dialog.dart';
import 'package:inteshar/features/inventory/domain/batch_lock.dart';

String _tr(BuildContext c, String ar, String en) =>
    Localizations.localeOf(c).languageCode == 'ar' ? ar : en;

/// PROD-212: the confirmation of a locked button, with the code of the user who locked it. Null = backed out.
Future<String?> askBatchCode(
  BuildContext context,
  BatchLock lock, {
  required String title,
  required String warning,
  required String confirmLabel,
  bool destructive = true,
}) =>
    showConfirmCodeDialog(
      context,
      title: title,
      warning: warning,
      confirmLabel: confirmLabel,
      destructive: destructive,
      useRootNavigator: false,
      from: lock.mine
          ? null
          : _tr(context, 'من تطبيق المصادقة للمستخدم المنتهي رقمه بـ ${lock.ending}',
              'From the authenticator app of the user whose number ends in ${lock.ending}'),
    );

/// What the three buttons ask for, above the list of uploads. [onLock] and [onUnlock] are null for whoever can't.
class BatchLockLine extends StatelessWidget {
  final BatchLock lock;
  final VoidCallback? onLock;
  final VoidCallback? onUnlock;

  const BatchLockLine({super.key, required this.lock, this.onLock, this.onUnlock});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = !lock.on
        ? _tr(context, '«تصدير TXT» و«سحب» و«حذف» غير مقفلة', 'Export TXT, Withdraw and Delete aren\'t locked')
        : lock.mine
            ? _tr(context, '«تصدير TXT» و«سحب» و«حذف» مقفلة برمزك', 'Export TXT, Withdraw and Delete are locked with your code')
            : _tr(context, '«تصدير TXT» و«سحب» و«حذف» مقفلة برمز المستخدم المنتهي رقمه بـ ${lock.ending}',
                'Export TXT, Withdraw and Delete are locked with the code of the user whose number ends in ${lock.ending}');
    final action = lock.on ? onUnlock : onLock;
    return Wrap(
      spacing: IntesharSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text.rich(
          TextSpan(children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Icon(lock.on ? Icons.lock_outline : Icons.lock_open_outlined,
                    size: 16, color: lock.on ? context.tones.brandOnSurface : cs.onSurfaceVariant),
              ),
            ),
            TextSpan(text: text),
          ]),
          style: IntesharType.sans(13, color: lock.on ? cs.onSurface : cs.onSurfaceVariant),
        ),
        if (action != null)
          TextButton(
            onPressed: action,
            child: Text(lock.on ? _tr(context, 'إزالة القفل', 'Remove lock') : _tr(context, 'اقفلها برمزي', 'Lock with my code')),
          ),
      ],
    );
  }
}
