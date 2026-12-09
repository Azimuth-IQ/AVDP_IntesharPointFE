import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/batch_report.dart';
import 'package:inteshar/features/inventory/domain/voucher_batch.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// PROD-083 (client, 7 Dec): «الدفعات» for a main agent — every card batch HQ uploaded for him, with the details
/// (date and time, category, governorate, uploaded / available / sold / expired, status, expiry range), filtered by
/// date and exported to Excel (PROD-085) for the daily reconciliation with HQ. Read-only: pausing, withdrawing and
/// deleting stay HQ's.
class AgentBatchesPage extends ConsumerStatefulWidget {
  const AgentBatchesPage({super.key});

  @override
  ConsumerState<AgentBatchesPage> createState() => _AgentBatchesPageState();
}

class _AgentBatchesPageState extends ConsumerState<AgentBatchesPage> {
  List<VoucherBatch>? _batches;
  bool _loading = true;
  Object? _error;
  DateTimeRange? _range;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String ar, String en) => _ar ? ar : en;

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
      final rows = await ProductRepository(ref.read(apiClientProvider)).listMyBatches();
      rows.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (mounted) setState(() => _batches = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<VoucherBatch> get _visible => [for (final b in _batches ?? const <VoucherBatch>[]) if (batchInRange(b, _range)) b];

  Future<void> _pickRange() async {
    final r = await pickBatchRange(context, _range);
    if (r != null && mounted) setState(() => _range = r);
  }

  Future<void> _export() async {
    final rows = _visible;
    final done = _t('تم تصدير الدفعات', 'Batches exported');
    if (rows.isEmpty) {
      showOk(context, _t('لا توجد دفعات للتصدير', 'No batches to export'));
      return;
    }
    try {
      final saved = await exportBatchesXlsx(rows, ar: _ar, range: _range);
      if (saved != null && mounted) showOk(context, done);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rows = _visible;
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ErrorState(error: _error!, onRetry: _load);
    } else if (rows.isEmpty) {
      body = EmptyState(
          message: _range == null
              ? _t('لا توجد دفعات مرفوعة لك بعد', 'No batches uploaded for you yet')
              : _t('لا توجد دفعات في هذه الفترة', 'No batches in this period'));
    } else {
      final total = rows.fold<int>(0, (a, b) => a + b.totalCount);
      final available = rows.fold<int>(0, (a, b) => a + b.availableCount);
      final sold = rows.fold<int>(0, (a, b) => a + b.printedCount);
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView.separated(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
          itemCount: rows.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: IntesharSpacing.sm),
          itemBuilder: (ctx, i) {
            if (i == 0) {
              return Text(
                _t('${rows.length} دفعة · مرفوع ${Formatters.money(total)} · متاح ${Formatters.money(available)} · مباع ${Formatters.money(sold)}',
                    '${rows.length} batches · uploaded ${Formatters.money(total)} · available ${Formatters.money(available)} · sold ${Formatters.money(sold)}'),
                style: IntesharType.sans(12, color: cs.onSurfaceVariant),
              );
            }
            return _BatchTile(batch: rows[i - 1], ar: _ar);
          },
        ),
      );
    }

    return MaxWidthBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            eyebrow: _t('المخزون', 'Inventory'),
            title: _t('الدفعات', 'Batches'),
            subtitle: _t('كل دفعة كروت رُفعت لك، مع تفاصيلها', 'Every card batch uploaded for you, with its details'),
            trailing: IconButton.filledTonal(
              tooltip: _t('تحديث', 'Refresh'),
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 20),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.date_range_outlined, size: 16),
                  label: Text(_range == null ? _t('كل التواريخ', 'All dates') : batchRangeLabel(_range!)),
                  onPressed: _loading ? null : _pickRange,
                ),
                if (_range != null)
                  InputChip(
                    label: Text(_t('مسح التاريخ', 'Clear date')),
                    onDeleted: () => setState(() => _range = null),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.table_view_outlined, size: 16),
                  label: Text(_t('تصدير Excel', 'Export Excel')),
                  onPressed: _loading ? null : _export,
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _BatchTile extends StatelessWidget {
  final VoucherBatch batch;
  final bool ar;
  const _BatchTile({required this.batch, required this.ar});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final at = batchUploadedAt(batch);
    final gov = (batch.governorate ?? '').trim();
    String t(String a, String e) => ar ? a : e;
    Widget stat(String label, int n, {Color? color}) => Column(
          children: [
            Text(Formatters.money(n), style: IntesharType.mono(15, color: color ?? cs.onSurface, w: FontWeight.w800)),
            Text(label, style: IntesharType.sans(11, color: cs.onSurfaceVariant)),
          ],
        );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(IntesharSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(batch.productName.isEmpty ? batch.sku : batch.productName,
                    style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(batch.paused ? t('موقوفة', 'Paused') : t('نشطة', 'Active')),
              ),
            ]),
            Text(
              [
                if (at != null) Formatters.dateTime(at),
                gov.isEmpty ? t('كل العراق', 'All Iraq') : governorateLabel(gov, ar ? 'ar' : 'en'),
                batch.type,
              ].join(' · '),
              style: IntesharType.sans(12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: IntesharSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                stat(t('المرفوع', 'Uploaded'), batch.totalCount),
                stat(t('المتاح', 'Available'), batch.availableCount, color: context.status.success),
                stat(t('المباع', 'Sold'), batch.printedCount),
                stat(t('منتهي', 'Expired'), batch.expiredCount, color: batch.expiredCount > 0 ? cs.error : null),
              ],
            ),
            if ((batch.minExpiryDate ?? '').isNotEmpty) ...[
              const SizedBox(height: IntesharSpacing.xs),
              Text(
                batch.minExpiryDate == batch.maxExpiryDate || (batch.maxExpiryDate ?? '').isEmpty
                    ? t('ينتهي ${batch.minExpiryDate}', 'Expires ${batch.minExpiryDate}')
                    : t('ينتهي ${batch.minExpiryDate} – ${batch.maxExpiryDate}',
                        'Expires ${batch.minExpiryDate} – ${batch.maxExpiryDate}'),
                style: IntesharType.sans(12, color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
