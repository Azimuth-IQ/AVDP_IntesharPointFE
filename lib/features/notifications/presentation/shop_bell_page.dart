import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/notifications/application/notification_provider.dart';
import 'package:inteshar/features/notifications/domain/bell_item.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) => _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  String get title => p('Notifications', 'الإشعارات');
  String get empty => p('No notifications yet', 'لا توجد إشعارات بعد');
  String get emptyHint => p('Messages from headquarters and the balance sent to you appear here.',
      'هنا تصلك رسائل الإدارة والرصيد المحوّل إليك.');
  String get received => p('Balance received', 'وصلك رصيد');
  String get takenBack => p('Balance taken back', 'استُرجع رصيد منك');
  String from(String name) => p('From $name', 'من $name');
  String get loadMore => p('Load more', 'تحميل المزيد');
}

String _dateAndTime(DateTime at) => DateFormat('yyyy-MM-dd HH:mm').format(Formatters.baghdad(at));

/// What stands behind the bell of the shop's app (PROD-208; the client, 31 Dec: «إضافة جرس اعلى التطبيق للاشعارات -
/// ارسال اشعارات الإدارة واشعارات الرصيد المحول يحتوي وقت وتاريخ»): what the head office wrote to the shop and every
/// balance it received, newest first, each with its date and time.
///
/// Opening it is enough for its lines to count as seen. They keep their mark on this visit, so the shop sees which ones
/// were new.
class ShopBellPage extends ConsumerStatefulWidget {
  const ShopBellPage({super.key, this.onSeen});

  /// How many lines are new still: the number for the bell.
  final ValueChanged<int>? onSeen;

  @override
  ConsumerState<ShopBellPage> createState() => _ShopBellPageState();
}

class _ShopBellPageState extends ConsumerState<ShopBellPage> {
  List<BellItem> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final paged = await ref.read(notificationRepositoryProvider).bell();
      if (!mounted) return;
      setState(() {
        _items = paged.items;
        _page = 0;
        _hasMore = paged.hasMore;
        _loading = false;
      });
      unawaited(_seen());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// Up to the newest line on the screen, not up to now: what comes in while the list is read stays new.
  Future<void> _seen() async {
    if (_items.every((i) => i.read)) return widget.onSeen?.call(0);
    final newest = _items.first.at;
    if (newest == null) return;
    try {
      widget.onSeen?.call(await ref.read(notificationRepositoryProvider).seen(newest));
    } catch (_) {
      // The number stays on the bell; the next visit says it again.
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final paged = await ref.read(notificationRepositoryProvider).bell(page: next);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...paged.items];
        _page = next;
        _hasMore = paged.hasMore;
      });
    } catch (_) {
      // The button is still there to try again.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _S.of(context);
    final Widget body;
    if (_items.isNotEmpty) {
      body = MaxWidthBox(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            itemCount: _items.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: IntesharSpacing.sm2),
            itemBuilder: (_, i) => i < _items.length ? _BellCard(_items[i], s) : _more(s),
          ),
        ),
      );
    } else if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ErrorState(error: _error!, onRetry: _load);
    } else {
      body = EmptyState(message: '${s.empty}\n${s.emptyHint}');
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.title, style: Theme.of(context).appBarTheme.titleTextStyle)),
      body: body,
    );
  }

  Widget _more(_S s) => !_hasMore
      ? const SizedBox.shrink()
      : Center(
          child: _loadingMore
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
              : OutlinedButton.icon(
                  onPressed: _loadMore,
                  icon: const Icon(Icons.expand_more, size: 18),
                  label: Text(s.loadMore),
                ),
        );
}

class _BellCard extends StatelessWidget {
  const _BellCard(this.item, this.s);

  final BellItem item;
  final _S s;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isNew = !item.read;
    final balance = item.kind == BellKind.balance;
    final takenBack = balance && item.amount < 0;
    final (icon, tint) = switch (item.kind) {
      BellKind.balance when takenBack => (Icons.undo, context.status.warn),
      BellKind.balance => (Icons.account_balance_wallet_outlined, context.status.success),
      BellKind.alert => (Icons.warning_amber_rounded, context.status.danger),
      BellKind.notice => (Icons.notifications_outlined, context.tones.brandInk),
    };
    final title = switch (item.kind) {
      BellKind.balance => takenBack ? s.takenBack : s.received,
      _ => item.title,
    };
    return InkCard(
      key: ValueKey('bell-${item.id}'),
      ruleColor: isNew ? context.tones.brand : null,
      density: CardDensity.dense,
      // Balance says everything on its card; a notice may be longer than two lines.
      onTap: balance ? null : () => _open(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: tint),
          ),
          const SizedBox(width: IntesharSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OwnDirectionText(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IntesharType.sans(14, color: cs.onSurface, w: isNew ? FontWeight.w800 : IntesharWeight.semibold),
                ),
                if (balance) ...[
                  const SizedBox(height: 2),
                  Text(
                    Formatters.iqdOf(context, item.amount.abs()),
                    style: IntesharType.sans(16, color: takenBack ? cs.onSurface : context.status.success, w: FontWeight.w800),
                  ),
                  if (item.from.isNotEmpty && !takenBack)
                    Text(s.from(item.from), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
                ] else if (item.body.isNotEmpty) ...[
                  const SizedBox(height: IntesharSpacing.xs),
                  OwnDirectionText(
                    item.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IntesharType.sans(12, color: cs.onSurfaceVariant),
                  ),
                ],
                if (item.at != null) ...[
                  const SizedBox(height: 6),
                  Text(_dateAndTime(item.at!), style: IntesharType.mono(11, color: cs.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          if (isNew) ...[
            const SizedBox(width: IntesharSpacing.sm),
            Container(
              key: ValueKey('bell-new-${item.id}'),
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(color: context.tones.brandInk, shape: BoxShape.circle),
            ),
          ],
        ],
      ),
    );
  }

  void _open(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) {
          final cs = Theme.of(context).colorScheme;
          return SheetFrame(
            handle: false,
            title: item.title,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                OwnDirectionText(item.body,
                    style: IntesharText.title(color: cs.onSurface, w: IntesharWeight.regular, height: 1.55)),
                if (item.at != null) ...[
                  IntesharSpacing.gapXl,
                  Text(_dateAndTime(item.at!), style: IntesharType.mono(12, color: cs.onSurfaceVariant)),
                ],
              ],
            ),
          );
        },
      );
}
