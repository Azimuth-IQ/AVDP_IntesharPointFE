import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/pos_admin/data/pos_admin_repository.dart';

/// PROD-107 (Ammar, 16 Dec): HQ finds a shop by any part of its name, its owner's name or its phone — across every
/// agent, main and sub — without first knowing whose shop it is. Returns the shop picked, or null. PROD-202: [stopped]
/// opens it with the shops that were switched off, which need no word to be found.
Future<Entity?> showShopFinder(BuildContext context, {bool stopped = false}) {
  return showDialog<Entity>(context: context, builder: (_) => _ShopFinderDialog(stopped: stopped));
}

class _ShopFinderDialog extends ConsumerStatefulWidget {
  final bool stopped;
  const _ShopFinderDialog({required this.stopped});

  @override
  ConsumerState<_ShopFinderDialog> createState() => _ShopFinderDialogState();
}

class _ShopFinderDialogState extends ConsumerState<_ShopFinderDialog> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Entity> _rows = const [];
  bool _busy = false;
  bool _hasMore = false;
  Object? _error;
  int _ticket = 0;
  late bool _stopped = widget.stopped;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _ar ? ar : en;

  @override
  void initState() {
    super.initState();
    if (_stopped) _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v));
  }

  Future<void> _search(String v) async {
    final q = v.trim();
    final ticket = ++_ticket; // a slow answer to an older term must not overwrite a newer one
    if (q.isEmpty && !_stopped) {
      setState(() { _rows = const []; _hasMore = false; _error = null; _busy = false; });
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final me = ref.read(authStateProvider).signedIn?.entity.id ?? '';
      final page = await PosAdminRepository(ref.read(apiClientProvider))
          .listPaged(entityId: me, q: q, size: 30, tree: true, stopped: _stopped);
      if (!mounted || ticket != _ticket) return;
      setState(() { _rows = page.items; _hasMore = page.hasMore; _busy = false; });
    } catch (e) {
      if (!mounted || ticket != _ticket) return;
      setState(() { _error = e; _busy = false; });
    }
  }

  String _phone(Entity e) {
    for (final u in e.liveUsers) {
      if (u.phone.isNotEmpty) return u.phone;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(_t('Find a point of sale', 'ابحث عن نقطة بيع')),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _ctrl,
            autofocus: !widget.stopped, // that list is there to be read first
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: _t('Any part of the name, owner or phone…', 'أي جزء من الاسم أو المالك أو الهاتف…'),
            ),
            onChanged: _onChanged,
          ),
          const SizedBox(height: IntesharSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilterChip(
              key: const ValueKey('only-stopped'),
              label: Text(_t('Only the stopped ones', 'الموقوفة فقط')),
              selected: _stopped,
              onSelected: (v) {
                _debounce?.cancel();
                _stopped = v;
                _search(_ctrl.text);
              },
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: IntesharSpacing.sm),
              child: Text(friendlyError(_error!, context), style: IntesharType.sans(13, color: cs.error)),
            ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: _rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        _busy || _error != null
                            ? ''
                            : _ctrl.text.trim().isNotEmpty
                                ? _t('No shop matches', 'لا توجد نقطة بيع مطابقة')
                                : _stopped ? _t('No stopped shops', 'لا توجد نقاط موقوفة') : '',
                        textAlign: TextAlign.center,
                        style: IntesharType.sans(13, color: cs.onSurfaceVariant),
                      ),
                    )
                  : ListView(shrinkWrap: true, children: [
                      for (final e in _rows)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.storefront_outlined),
                          title: Text(e.meta.name.isNotEmpty ? e.meta.name : _phone(e),
                              style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
                          subtitle: Text([
                            if ((e.profile?.ownerName ?? '').isNotEmpty) e.profile!.ownerName,
                            if (_phone(e).isNotEmpty) _phone(e),
                            if (e.hostName.isNotEmpty) _t('Under ${e.hostName}', 'تحت ${e.hostName}'),
                          ].join(' · '), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
                          onTap: () => Navigator.of(context).pop(e),
                        ),
                      if (_hasMore)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(_t('There are more — type a part of the name', 'توجد نقاط أخرى — اكتب جزءاً من الاسم'),
                              textAlign: TextAlign.center, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
                        ),
                    ]),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(_t('Close', 'إغلاق'))),
      ],
    );
  }
}
