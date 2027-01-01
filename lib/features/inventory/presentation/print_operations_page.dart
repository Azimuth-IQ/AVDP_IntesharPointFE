import 'package:flutter/material.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/card_trace.dart';
import 'package:inteshar/features/inventory/domain/print_operation.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart' show westernDigits;
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/loading_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

String _tr(BuildContext c, String ar, String en) =>
    Localizations.localeOf(c).languageCode == 'ar' ? ar : en;

/// Operations screen: search the recorded voucher prints/sales by receipt number or
/// serial and inspect the operation (store, product, expiry, operator, timestamp).
/// HQ sees all stores; other roles are scoped server-side to their own store.
///
/// PROD-207: a whole serial number also finds the CARD, sold or not: the upload it came with, where it is now and who
/// sold it. It stands above the sales.
class PrintOperationsPage extends ConsumerStatefulWidget {
  const PrintOperationsPage({super.key});

  @override
  ConsumerState<PrintOperationsPage> createState() => _PrintOperationsPageState();
}

class _PrintOperationsPageState extends ConsumerState<PrintOperationsPage> {
  final _qCtrl = TextEditingController();
  List<PrintOperation>? _results;
  List<CardTrace> _cards = const [];
  String _searched = '';
  bool _loading = false;
  Object? _error;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _qCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final mine = ++_asked; // a slower answer to an earlier search must not replace this one
    final q = westernDigits(_qCtrl.text).trim();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ProductRepository(ref.read(apiClientProvider));
      final answers = await Future.wait<List<Object>>(
          [repo.printOperations(q: q), if (q.isNotEmpty) repo.traceCard(q)]);
      if (mounted && mine == _asked) {
        setState(() {
          _searched = q;
          _cards = q.isEmpty ? const [] : answers[1].cast<CardTrace>();
          // the sale that stands on the card itself isn't listed a second time
          _results = [
            for (final op in answers[0].cast<PrintOperation>())
              if (!_cards.any((c) => c.sale != null && c.sale!.shop?.id == op.storeId && c.sale!.receiptNo == op.receiptNo)) op,
          ];
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && mine == _asked) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaxWidthBox(
      child: Column(
        children: [
          PageHeader(
            eyebrow: _tr(context, 'العمليات', 'Operations'),
            title: _tr(context, 'عمليات الطباعة', 'Print operations'),
            subtitle: _tr(
                context,
                'اكتب رقم السيريال لمعرفة متى رُفع الكرت وأين هو ومن باعه، أو رقم العملية لمراجعة عملية بيع',
                'Type a serial number to see when a card was uploaded, where it is and who sold it, or a receipt number to check a sale'),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qCtrl,
                    decoration: InputDecoration(
                      labelText: _tr(context, 'رقم العملية أو السيريال',
                          'Receipt # or serial'),
                      prefixIcon: const Icon(Icons.search, size: 18),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: IntesharSpacing.sm2),
                FilledButton.icon(
                  onPressed: _loading ? null : _search,
                  icon: const Icon(Icons.search, size: 18),
                  label: Text(_tr(context, 'بحث', 'Search')),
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
    if (_loading) {
      return LoadingState(
          message: _tr(context, 'جارٍ البحث…', 'Searching…'));
    }
    if (_error != null) return ErrorState(error: _error!, onRetry: _search);
    final r = _results ?? const <PrintOperation>[];
    if (r.isEmpty && _cards.isEmpty) {
      return EmptyState(
        message: _searched.isEmpty
            ? _tr(context, 'لا توجد عمليات بيع بعد', 'No sales yet')
            : _tr(
                context,
                'لا يوجد كرت ولا عملية بيع بهذا الرقم. للبحث عن كرت اكتب رقم السيريال كاملاً.',
                'No card and no sale has this number. To find a card, type its whole serial number.'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
      itemCount: _cards.length + r.length,
      separatorBuilder: (_, _) => const SizedBox(height: IntesharSpacing.sm2),
      itemBuilder: (_, i) => i < _cards.length ? _TraceCard(card: _cards[i]) : _OpCard(op: r[i - _cards.length]),
    );
  }
}

/// One line of a card on this page: its label and what stands there.
class _Line extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;
  const _Line(this.label, this.value, {this.mono = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: IntesharSpacing.xs),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 104, child: Text(label, style: IntesharType.sans(12, color: cs.onSurfaceVariant))),
        Expanded(
          child: mono
              // UX-127: was an off-scale 12.5.
              ? monoText(value, size: IntesharScale.body, color: cs.onSurface)
              : Text(value, style: IntesharType.sans(12, color: cs.onSurface, w: IntesharWeight.semibold)),
        ),
      ]),
    );
  }
}

/// PROD-207: the card itself, from its upload to its sale.
class _TraceCard extends StatelessWidget {
  final CardTrace card;
  const _TraceCard({required this.card});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final lang = Localizations.localeOf(context).languageCode;
    String t(String ar, String en) => lang == 'ar' ? ar : en;
    String stock(TraceAccount a) => a.isHq ? t('مخزن الإدارة', 'Headquarters\' stock') : t('مخزن ${a.name}', 'The stock of ${a.name}');
    final sale = card.sale;
    final sold = card.state == CardState.sold;
    final (label, tone) = switch (card.state) {
      CardState.inStock => (t('غير مباع', 'Not sold'), context.status.success),
      CardState.paused => (t('موقوف', 'Paused'), context.status.warn),
      CardState.expired => (l.inventoryStatusExpired, context.status.warn),
      CardState.sold => (t('مباع', 'Sold'), context.status.brand),
      CardState.takenBack => (l.inventoryStatusRetired, context.status.neutral),
      CardState.damaged => (l.inventoryStatusDamaged, context.status.warn),
    };
    Widget part(String title) => Padding(
          padding: const EdgeInsets.only(top: IntesharSpacing.md),
          child: Text(title, style: IntesharType.sans(12, color: context.tones.brandInk, w: FontWeight.w800)),
        );

    return InkCard(
      key: ValueKey('card-trace-${card.serialNumber}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text([card.name, if (card.company.isNotEmpty) card.company].join(' · '),
                style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w900)),
          ),
          const SizedBox(width: IntesharSpacing.sm),
          StampPill(label: label, color: tone),
        ]),
        const SizedBox(height: 6),
        _Line(t('السيريال', 'Serial'), card.serialNumber, mono: true),
        if ((card.governorate ?? '').isNotEmpty)
          _Line(t('المحافظة', 'Governorate'), governorateLabel(card.governorate!, lang)),
        if ((card.expiryDate ?? '').isNotEmpty) _Line(t('الانتهاء', 'Expiry'), card.expiryDate!, mono: true),
        if (card.state == CardState.paused)
          _Line(t('سبب الإيقاف', 'Why'), t('الرفعة موقوفة، فلا تبيعها المتاجر', 'Its upload is paused, so no shop can sell it')),

        part(t('الرفع', 'Upload')),
        if (card.bought)
          _Line(t('المصدر', 'Source'), t('اشتُري من المجهّز لحظة البيع', 'Bought from the supplier at the moment of the sale'))
        else if (card.uploadedAt == null)
          _Line(t('التاريخ', 'Date'), t('غير مسجّل', 'Not recorded'))
        else ...[
          _Line(t('التاريخ', 'Date'), Formatters.baghdadIso(card.uploadedAt!, seconds: true)),
          _Line(t('رفعه', 'Uploaded by'),
              card.uploadedBy ?? t('غير مسجّل في الرفعات السابقة', 'Not recorded for earlier uploads'), mono: card.uploadedBy != null),
          _Line(t('كروت الرفعة', 'Cards in it'), Formatters.money(card.uploadedCards)),
        ],

        if (!sold && card.holder != null) ...[
          part(t('موقعه الآن', 'Where it is now')),
          _Line(t('المخزن', 'Stock'), stock(card.holder!)),
          if (card.cameBackFrom != null) _Line(t('كان عند', 'Before that'), card.cameBackFrom!.name),
          if (card.state == CardState.takenBack) ...[
            if (card.takenBackAt != null)
              _Line(t('سُحب', 'Taken back'), Formatters.baghdadIso(card.takenBackAt!, seconds: true)),
            if (card.takenBackBy != null) _Line(t('سحبه', 'Taken by'), card.takenBackBy!, mono: true),
            if (card.takenBackFrom != null) _Line(t('سُحب من', 'Taken from'), card.takenBackFrom!.name),
          ],
        ],

        if (sold) ...[
          part(t('البيع', 'Sale')),
          if (sale == null)
            _Line(t('التاريخ', 'Date'), t('لا يوجد سجل لعملية البيع', 'The sale is not on record'))
          else ...[
            _Line(t('التاريخ', 'Date'), Formatters.baghdadIso(sale.at, seconds: true)),
            if (sale.shop != null) _Line(t('المتجر', 'Shop'), sale.shop!.name),
            for (final agent in sale.agents)
              _Line(agent.type == 'AGENT2' ? l.entityTypeAgent2 : l.entityTypeAgent1, agent.name),
            _Line(t('رقم العملية', 'Receipt'), '#${sale.receiptNo}', mono: true),
            if (sale.price != null) _Line(t('السعر', 'Price'), Formatters.iqdOf(context, sale.price)),
            if (sale.operator.isNotEmpty) _Line(t('المشغّل', 'Operator'), sale.operator, mono: true),
            if (sale.refundedAt != null)
              _Line(t('أُعيد المبلغ', 'Money given back'), Formatters.baghdadIso(sale.refundedAt!, seconds: true)),
          ],
          // sold from another agent's stock than the shop's own today: the shop was moved since
          if (card.holder != null && !card.holder!.isHq && sale != null && !sale.agents.any((a) => a.id == card.holder!.id))
            _Line(t('من مخزن', 'From the stock of'), card.holder!.name),
        ],
      ]),
    );
  }
}

class _OpCard extends StatelessWidget {
  final PrintOperation op;
  const _OpCard({required this.op});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      // UX-135: was `all(14)`.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('#${op.receiptNo}',
                  style: IntesharType.sans(16,
                      color: context.tones.brandInk, w: FontWeight.w900)),
            ),
            if (op.productName.isNotEmpty)
              Text(op.productName,
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          ]),
          const SizedBox(height: 6),
          _Line(_tr(context, 'السيريال', 'Serial'), op.serialNumber, mono: true),
          if (op.storeName.isNotEmpty)
            _Line(_tr(context, 'المتجر', 'Store'), op.storeName),
          if ((op.expiryDate ?? '').isNotEmpty)
            _Line(_tr(context, 'الانتهاء', 'Expiry'), op.expiryDate!, mono: true),
          if ((op.operatorPhone ?? '').isNotEmpty)
            _Line(_tr(context, 'المشغّل', 'Operator'), op.operatorPhone!, mono: true),
          if (op.createdAt.isNotEmpty)
            _Line(_tr(context, 'التاريخ', 'Date'),
                Formatters.baghdadIso(op.createdAt, seconds: true)), // PROD-069: Baghdad time
        ],
      ),
    );
  }
}
