import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/core/printing/logo_loader.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/core/utils/image_decode.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/domain/sale_error.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
import 'package:inteshar/features/pos/presentation/not_printed_action.dart';
import 'package:inteshar/features/pos/presentation/pos_no_balance_dialog.dart';
import 'package:inteshar/features/pos/presentation/pos_tiles.dart';
import 'package:inteshar/features/pos/presentation/top_up_receipt_view.dart';
import 'package:inteshar/features/pricing/data/pricing_repository.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// PROD-057: opens the sale of a top-up or bundle. Completes when it is closed: true = money moved, so the balance
/// behind it is read again.
Future<bool> showTopUpSheet(BuildContext context, SellableSku item) async {
  var moved = false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // As on a card's sale sheet: a swipe would close it past its PopScope, with a sale on its way.
    enableDrag: false,
    builder: (_) => TopUpSheet(item: item, onMoneyMoved: () => moved = true),
  );
  return moved;
}

/// What stands for an item without a picture of its own: a bundle takes its family's.
String? topUpPicture(SellableSku item) =>
    (item.imageUrl ?? '').trim().isNotEmpty ? item.imageUrl : item.groupImageUrl;

/// And with no picture at all: a top-up is its amount, a bundle the first letter of its name.
Widget topUpArt(SellableSku item) =>
    item.isTopUp && item.amount != null ? PosAmountArt(amount: item.amount!) : PosLetterArt(name: item.name);

enum _Step { number, confirm, selling, waiting, done }

enum _Checked { notYet, asking, yes, refused, failed }

/// The sale of a top-up or bundle to a customer's number, in the three steps of the owner's picture: the number, which
/// Asiacell is asked about at once; the number again in large digits, to read back to the customer; the sale.
///
/// Nothing prints by itself: the customer already has it, so a receipt is the shop's choice.
class TopUpSheet extends ConsumerStatefulWidget {
  final SellableSku item;
  final VoidCallback onMoneyMoved;
  const TopUpSheet({super.key, required this.item, required this.onMoneyMoved});

  @override
  ConsumerState<TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends ConsumerState<TopUpSheet> {
  final _typed = TextEditingController();
  final _focus = FocusNode();

  _Step _step = _Step.number;

  /// The number typed, once it is an Asiacell number, and what Asiacell said about it. [_asked] tells an answer about
  /// this number from a late one about an earlier number.
  String? _number;
  _Checked _checked = _Checked.notYet;
  int _asked = 0;
  String? _checkProblem;
  bool _readingBalance = false;

  /// One key for each number: pressing «بيع» again after a failure is the same sale to the server, never a second one.
  final _keys = <String, String>{};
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
    _typed.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ── 1. The number ───────────────────────────────────────────────────────────

  void _onTyped(String text) {
    final number = asiacellNumber(text);
    if (number != null && number == _number) return setState(() {}); // a space more or less
    setState(() {
      _number = number;
      _checked = _Checked.notYet;
      _checkProblem = null;
      _failure = null;
      _asked++;
    });
    if (number != null) unawaited(_check(number));
  }

  /// Asks Asiacell whether the number takes this. The shop goes on only with a yes: while Asiacell is silent, a sale
  /// would only end up unconfirmed.
  Future<void> _check(String number) async {
    final asked = ++_asked;
    setState(() {
      _checked = _Checked.asking;
      _checkProblem = null;
    });
    try {
      final accepted = await _repo.checkNumber(sku: _item.sku, phone: number);
      if (!mounted || asked != _asked) return;
      setState(() => _checked = accepted ? _Checked.yes : _Checked.refused);
      if (accepted) _focus.unfocus(); // the keyboard covers «متابعة»
    } catch (e) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _checked = _Checked.failed;
        _checkProblem = checkFailure(e, ar: _ar, friendly: friendlyError(e, context), bundle: _item.isBundle);
      });
    }
  }

  Future<void> _continue() async {
    if (_checked != _Checked.yes || _readingBalance) return;
    if (_item.affordable <= 0 && !await _covered()) return;
    if (!mounted) return;
    setState(() {
      _step = _Step.confirm;
      _failure = null;
    });
  }

  /// PROD-125: the list knew the balance as too small. It may have grown since, so the server is asked once more before
  /// the box that says so.
  Future<bool> _covered() async {
    setState(() => _readingBalance = true);
    num? balance;
    try {
      balance = (await PricingRepository(ref.read(apiClientProvider))
              .balance(entityId: ref.read(authStateProvider).signedIn?.entity.id)
              .timeout(const Duration(seconds: 6)))
          .available;
    } catch (_) {
      // The box then leaves the balance out.
    }
    if (!mounted) return false;
    setState(() => _readingBalance = false);
    if (balance != null && balance >= _item.price) return true;
    await showPosNoBalanceDialog(context, price: _item.price, balance: balance, topUp: true);
    return false;
  }

  // ── 2. The sale ─────────────────────────────────────────────────────────────

  Future<void> _sell() async {
    final number = _number;
    if (number == null || _step != _Step.confirm) return;
    final key = _keys.putIfAbsent(number, () => 'topup-${_item.sku}-${DateTime.now().microsecondsSinceEpoch}');
    setState(() {
      _step = _Step.selling;
      _failure = null;
    });
    try {
      _sold(await _repo.topUp(sku: _item.sku, phone: number, clientRef: key));
    } catch (e) {
      if (!mounted) return;
      final failure = topUpFailure(e, ar: _ar, friendly: friendlyError(e, context), bundle: _item.isBundle);
      if (failure.outcomeUnknown) {
        widget.onMoneyMoved(); // the amount is held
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
    widget.onMoneyMoved();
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

  // ── 3. Nobody has answered for it yet ───────────────────────────────────────

  void _lookUpLater() {
    _next?.cancel();
    _next = Timer(Duration(seconds: _lookups < 12 ? 5 : 15), _lookUp);
  }

  /// Asks the server what became of this sale; it never makes another. The server asks Asiacell in turn.
  Future<void> _lookUp() async {
    final key = _keys[_number];
    if (key == null || _lookingUp || _step != _Step.waiting || !mounted) return;
    _next?.cancel();
    setState(() => _lookingUp = true);
    _lookups++;
    try {
      _sold(await _repo.drawRecover(clientRef: key));
    } catch (e) {
      if (!mounted) return;
      // The server has never heard of it. Said twice before it counts: the request itself may still be on its way.
      _neverHeardOf = ApiException.from(e)?.statusCode == 404 ? _neverHeardOf + 1 : 0;
      if (saleGivenBack(e) || _neverHeardOf >= 2) {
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
                    _Step.number => _numberStep(),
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

  List<Widget> _numberStep() {
    final cs = Theme.of(context).colorScheme;
    const width = 156.0;
    final picture = (topUpPicture(_item) ?? '').trim();
    return [
      Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(IntesharRadii.lg),
          child: SizedBox(
            width: width,
            height: width * kPosTilePictureRatio,
            child: picture.isEmpty
                ? topUpArt(_item)
                : ColoredBox(
                    color: Colors.white,
                    child: NetPicture(picture,
                        fit: BoxFit.contain,
                        cacheWidth: decodePx(context, width),
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => topUpArt(_item)),
                  ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      OwnDirectionText(_item.name,
          textAlign: TextAlign.center,
          style: IntesharType.codec(size: 22, w: FontWeight.w900, letterSpacing: -0.4, color: cs.onSurface)),
      const SizedBox(height: 4),
      Text(Formatters.iqdOf(context, _item.price),
          textAlign: TextAlign.center,
          style: IntesharType.codec(size: 17, w: FontWeight.w800, color: context.tones.brandInk)),
      const SizedBox(height: 18),
      TextField(
        key: const ValueKey('top-up-number'),
        controller: _typed,
        focusNode: _focus,
        autofocus: true,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.done,
        textDirection: TextDirection.ltr,
        onChanged: _onTyped,
        onSubmitted: (_) => _continue(),
        style: IntesharType.codec(size: 22, w: FontWeight.w800, letterSpacing: 0.6, color: cs.onSurface),
        decoration: InputDecoration(
          labelText: _t("Customer's number", 'رقم الزبون'),
          hintText: '077X XXX XXXX',
          hintTextDirection: TextDirection.ltr,
        ),
      ),
      const SizedBox(height: 10),
      _numberNote(),
      const SizedBox(height: 14),
      _buttons(
        _t('Cancel', 'إلغاء'),
        () => Navigator.pop(context),
        BrandCTAButton(
          key: const ValueKey('top-up-continue'),
          label: _t('Continue', 'متابعة'),
          loading: _readingBalance,
          onPressed: _checked == _Checked.yes && !_readingBalance ? _continue : null,
        ),
      ),
    ];
  }

  /// The line under the number: what is wrong with it, or what Asiacell says about it.
  Widget _numberNote() {
    final cs = Theme.of(context).colorScheme;
    Widget line(String text, Color color, {Widget? before, Widget? after}) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(children: [
            if (before != null) ...[before, const SizedBox(width: 8)],
            Expanded(
              child: Text(text, style: IntesharType.codec(size: 14, height: 1.35, w: FontWeight.w800, color: color)),
            ),
            ?after,
          ]),
        );
    Icon icon(IconData data, Color color) => Icon(data, size: 19, color: color);
    final problem = numberProblem(_typed.text, ar: _ar);
    if (problem != null) return line(problem, cs.error, before: icon(Icons.error_outline, cs.error));
    final it = _item.isBundle ? _t('this bundle', 'هذه الباقة') : _t('this top-up', 'هذه التعبئة');
    return switch (_checked) {
      _Checked.notYet => line(
          _t('11 digits that start with 077', '11 مرتبة تبدأ بـ 077'), cs.onSurfaceVariant),
      _Checked.asking => line(
          _t('Checking the number…', 'جارٍ التحقق من الرقم…'),
          cs.onSurfaceVariant,
          before: const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2.2)),
        ),
      _Checked.yes => line(_t('The number takes $it', 'الرقم يقبل $it'), context.status.success,
          before: icon(Icons.check_circle, context.status.success)),
      _Checked.refused => line(
          _t('Asiacell does not accept $it for this number', 'آسياسيل لا تقبل $it لهذا الرقم'), cs.error,
          before: icon(Icons.cancel_outlined, cs.error)),
      _Checked.failed => line(
          _checkProblem ?? _t('The number could not be checked now.', 'تعذّر التحقق من الرقم الآن.'),
          cs.onSurface,
          before: icon(Icons.error_outline, context.status.warn),
          after: TextButton(
            key: const ValueKey('top-up-check-again'),
            onPressed: () => _check(_number!),
            child: Text(_t('Check again', 'أعد التحقق')),
          ),
        ),
    };
  }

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
        selling ? null : () => setState(() => _step = _Step.number),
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
          child: Text(spokenNumber(_number ?? ''),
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
