import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/printing/logo_loader.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/domain/sale_error.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
import 'package:inteshar/features/pos/presentation/not_printed_action.dart';
import 'package:inteshar/features/pos/presentation/top_up_receipt_view.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// How the sale of a top-up or bundle was left.
enum TopUpEnd {
  /// Nothing was sold.
  closed,

  /// Nothing was sold, and the shop wants another number.
  changeNumber,

  /// Closed while nobody has said whether it went through.
  unanswered,
  sold,
}

/// PROD-057: the second look at a number that takes [item], and the sale. Completes when it is closed. [clientRef] is the
/// sale's own key: with the same one the server never makes a second sale. `moneyMoved` = the balance behind it is to be
/// read again.
Future<({TopUpEnd how, bool moneyMoved})> showTopUpSheet(BuildContext context,
    {required SellableSku item, required String number, required String clientRef}) async {
  var how = TopUpEnd.closed;
  var moneyMoved = false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // As on a card's sale sheet: a swipe would close it past its PopScope, with a sale on its way.
    enableDrag: false,
    builder: (_) => TopUpSheet(
      item: item,
      number: number,
      clientRef: clientRef,
      onChange: (end) {
        how = end;
        if (end == TopUpEnd.sold || end == TopUpEnd.unanswered) moneyMoved = true;
      },
    ),
  );
  return (how: how, moneyMoved: moneyMoved);
}

enum _Step { confirm, selling, waiting, done }

/// The number in large digits, to read back to the customer; then the sale. The number was typed and checked with Asiacell
/// on the page behind (`pos_by_number.dart`).
///
/// Nothing prints by itself: the customer already has it, so a receipt is the shop's choice.
class TopUpSheet extends ConsumerStatefulWidget {
  final SellableSku item;
  final String number;
  final String clientRef;
  final ValueChanged<TopUpEnd> onChange;
  const TopUpSheet({super.key, required this.item, required this.number, required this.clientRef, required this.onChange});

  @override
  ConsumerState<TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends ConsumerState<TopUpSheet> {
  _Step _step = _Step.confirm;
  PosSaleFailure? _failure;

  RevealResult? _sale;
  String _soldAt = '';

  Timer? _next;
  bool _lookingUp = false;
  int _lookups = 0;
  int _neverHeardOf = 0;

  SellableSku get _item => widget.item;
  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _ar ? ar : en;
  ProductRepository get _repo => ProductRepository(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(printerServiceProvider.notifier).verifyConnection());
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  // ── 1. The sale ─────────────────────────────────────────────────────────────

  Future<void> _sell() async {
    if (_step != _Step.confirm) return;
    setState(() {
      _step = _Step.selling;
      _failure = null;
    });
    try {
      _sold(await _repo.topUp(sku: _item.sku, phone: widget.number, clientRef: widget.clientRef));
    } catch (e) {
      if (!mounted) return;
      final failure = topUpFailure(e, ar: _ar, friendly: friendlyError(e, context), bundle: _item.isBundle);
      if (failure.outcomeUnknown) {
        widget.onChange(TopUpEnd.unanswered); // the amount is held
        setState(() {
          _step = _Step.waiting;
          _failure = failure;
          _lookups = _neverHeardOf = 0;
        });
        _lookUpLater();
      } else {
        setState(() {
          _step = _Step.confirm;
          _failure = failure;
        });
      }
    }
  }

  void _sold(RevealResult sale) {
    if (!mounted) return;
    widget.onChange(TopUpEnd.sold);
    _next?.cancel();
    setState(() {
      _step = _Step.done;
      _sale = sale;
      _soldAt = Formatters.dateTime(Formatters.baghdad(DateTime.now()));
      _failure = null;
    });
    // Fetched now, so that the receipt never waits for them.
    final template = sale.product.productDefinition.template;
    if (template.showAgentLogo) loadReceiptLogo(sale.agentLogoUrl);
    if (template.showCompanyLogo) loadReceiptLogo(sale.companyLogoUrl);
  }

  // ── 2. Nobody has answered for it yet ───────────────────────────────────────

  void _lookUpLater() {
    _next?.cancel();
    _next = Timer(Duration(seconds: _lookups < 12 ? 5 : 15), _lookUp);
  }

  /// Asks the server what became of this sale; it never makes another. The server asks Asiacell in turn.
  Future<void> _lookUp() async {
    if (_lookingUp || _step != _Step.waiting || !mounted) return;
    _next?.cancel();
    setState(() => _lookingUp = true);
    _lookups++;
    try {
      _sold(await _repo.drawRecover(clientRef: widget.clientRef));
    } catch (e) {
      if (!mounted) return;
      // The server has never heard of it. Said twice before it counts: the request itself may still be on its way.
      _neverHeardOf = ApiException.from(e)?.statusCode == 404 ? _neverHeardOf + 1 : 0;
      if (saleGivenBack(e) || _neverHeardOf >= 2) {
        widget.onChange(TopUpEnd.closed);
        setState(() {
          _step = _Step.confirm;
          _failure = saleGivenBack(e)
              ? topUpFailure(e, ar: _ar, friendly: friendlyError(e, context), bundle: _item.isBundle)
              : PosSaleFailure(
                  outcomeUnknown: false,
                  headline: _t('The sale did not reach the server.', 'لم تصل العملية إلى الخادم.'),
                  detail: _t('Nothing was sold and nothing was charged. Try again.',
                      'لم يُبع شيء ولم يُخصم أي مبلغ. أعد المحاولة.'),
                );
        });
      } else {
        _lookUpLater();
      }
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  // ── On the screen ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Until the answer to «بيع» is here: 15 seconds at most, as for any request.
      canPop: _step != _Step.selling,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHandle(),
                  const SizedBox(height: 18),
                  ...switch (_step) {
                    _Step.confirm || _Step.selling => _confirmStep(),
                    _Step.waiting => _waitingStep(),
                    _Step.done => _doneStep(_sale!),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Text(text,
      textAlign: TextAlign.center,
      style: IntesharType.codec(size: 21, w: FontWeight.w900, color: Theme.of(context).colorScheme.onSurface));

  /// The way back, as wide as its words need, and what goes on in the rest of the row.
  Widget _buttons(String back, VoidCallback? onBack, Widget main) => Row(children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 108),
          child: BrandCTAButton(label: back, variant: BrandCTAVariant.outline, expand: false, onPressed: onBack),
        ),
        const SizedBox(width: 12),
        Expanded(child: main),
      ]);

  List<Widget> _confirmStep() {
    final cs = Theme.of(context).colorScheme;
    final selling = _step == _Step.selling;
    return [
      _title(_t('Is the number right?', 'هل الرقم صحيح؟')),
      const SizedBox(height: 14),
      _numberBox(),
      const SizedBox(height: 10),
      TopUpLine(_t('Type', 'النوع'), _item.name),
      TopUpLine(_t('Taken from your balance', 'يُخصم من رصيدك'), Formatters.iqdOf(context, _item.price)),
      const SizedBox(height: 14),
      if (_failure case final failure?)
        _notice(failure.headline, failure.detail, cs.error, cs.errorContainer, cs.onErrorContainer,
            key: const ValueKey('top-up-failed'))
      else
        _notice(_t('It cannot be undone after the sale', 'لا يمكن التراجع بعد البيع'), null, cs.error, cs.errorContainer,
            cs.onErrorContainer),
      const SizedBox(height: 16),
      _buttons(
        _t('Edit the number', 'تعديل الرقم'),
        selling
            ? null
            : () {
                widget.onChange(TopUpEnd.changeNumber);
                Navigator.pop(context);
              },
        BrandCTAButton(
          key: const ValueKey('top-up-sell'),
          label: selling ? _t('Sending…', 'جارٍ الإرسال…') : _t('Sell', 'بيع'),
          loading: selling,
          onPressed: selling ? null : _sell,
        ),
      ),
    ];
  }

  Widget _numberBox() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        decoration: BoxDecoration(
          color: context.tones.brand.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(IntesharRadii.lg),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(spokenNumber(widget.number),
              textDirection: TextDirection.ltr,
              style: IntesharType.codec(
                  size: 36, w: FontWeight.w900, letterSpacing: 0.5, color: Theme.of(context).colorScheme.onSurface)),
        ),
      );

  Widget _notice(String head, String? detail, Color line, Color fill, Color ink, {Key? key}) => Container(
        key: key,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(IntesharRadii.md),
          border: detail == null ? null : Border.all(color: line.withValues(alpha: 0.5)),
        ),
        child: Column(children: [
          Text(head,
              textAlign: TextAlign.center,
              style: IntesharType.codec(size: 15, height: 1.35, w: FontWeight.w800, color: ink)),
          if (detail != null && detail.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(detail,
                textAlign: TextAlign.center,
                style: IntesharType.codec(size: 13, height: 1.45, w: IntesharWeight.semibold, color: ink)),
          ],
        ]),
      );

  List<Widget> _waitingStep() {
    final cs = Theme.of(context).colorScheme;
    final warn = context.status.warn;
    return [
      Icon(Icons.hourglass_top_rounded, size: 56, color: warn),
      const SizedBox(height: 10),
      _title(_t('Waiting for confirmation', 'بانتظار التأكيد')),
      const SizedBox(height: 14),
      _numberBox(),
      const SizedBox(height: 10),
      TopUpLine(_t('Type', 'النوع'), _item.name),
      TopUpLine(_t('Held from your balance', 'محجوز من رصيدك'), Formatters.iqdOf(context, _item.price)),
      const SizedBox(height: 14),
      _notice(
          _t('Do not sell it again', 'لا تبعها مرة ثانية'),
          _t('Asiacell has not answered yet and it may still reach the customer. If it does not go through, the amount comes '
                  'back to you. You can close this: the sale stays under «Reports».',
              'لم يصل جواب آسياسيل بعد، وقد تصل إلى الزبون. إن لم تتم يرجع المبلغ إليك. يمكنك الإغلاق: تبقى العملية في «التقارير».'),
          warn,
          warn.withValues(alpha: 0.12),
          cs.onSurface,
          key: const ValueKey('top-up-waiting')),
      const SizedBox(height: 16),
      _buttons(
        _t('Close', 'إغلاق'),
        () => Navigator.pop(context),
        BrandCTAButton(
          key: const ValueKey('top-up-look-up'),
          label: _lookingUp ? _t('Checking…', 'جارٍ التحقق…') : _t('Check now', 'تحقق الآن'),
          loading: _lookingUp,
          onPressed: _lookingUp ? null : _lookUp,
        ),
      ),
    ];
  }

  List<Widget> _doneStep(RevealResult sale) => [
        Icon(Icons.check_circle, key: const ValueKey('top-up-done'), size: 76, color: context.status.success),
        const SizedBox(height: 8),
        _title(sale.isBundle ? _t('The bundle is active', 'تم تفعيل الباقة') : _t('Topped up', 'تمت التعبئة')),
        const SizedBox(height: 16),
        TopUpReceiptView(
          sale: sale,
          soldAt: _soldAt,
          onPrinted: () => _printed(sale),
          second: BrandCTAButton(
              label: _t('New sale', 'بيع جديد'), variant: BrandCTAVariant.outline, onPressed: () => Navigator.pop(context)),
        ),
      ];

  /// PROD-074/094: the sheet closes once the receipt went to the printer, and its note asks whether paper came out.
  void _printed(RevealResult sale) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ar = _ar;
    final repo = _repo;
    final printer = ref.read(printerServiceProvider.notifier);
    Navigator.pop(context);
    if (messenger == null) return;
    showPrintedSnack(
        messenger: messenger,
        ar: ar,
        message: ar ? 'تمت الطباعة' : 'Printed',
        repo: repo,
        printer: printer,
        operationIds: [?sale.operationId]);
  }
}
