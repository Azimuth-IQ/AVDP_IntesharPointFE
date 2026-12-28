import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/activation/data/activation_repository.dart';
import 'package:inteshar/features/activation/domain/activation.dart';
import 'package:inteshar/features/activation/presentation/qr_scan_page.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/presentation/not_printed_action.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_sales_panel.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// The way in, on the shop's home.
class ActivationButton extends StatelessWidget {
  final VoidCallback onTap;
  const ActivationButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return PressableScale(
      key: const ValueKey('pos-activation'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: cs.surfaceContainer,
          borderRadius: BorderRadius.circular(IntesharRadii.lg),
          boxShadow: IntesharShadows.elev1,
        ),
        child: Row(children: [
          Icon(Icons.qr_code_scanner, size: 30, color: context.tones.brandInk),
          const SizedBox(width: 14),
          Expanded(
            child: Text(ar ? 'تفعيل جهاز الرابعة' : 'Activate an Al-Rabiaa receiver',
                style: IntesharType.codec(size: 16, height: 1.3, w: FontWeight.w800, color: cs.onSurface)),
          ),
          Icon(Icons.chevron_right, size: 26, color: cs.onSurfaceVariant),
        ]),
      ),
    );
  }
}

/// PROD-171: a card on the customer's receiver, by Al-Rabiaa's activation API. First the receiver, which Al-Rabiaa is
/// asked about before any card is touched; then the card: scanned, typed, or bought now. A bought card's receipt prints
/// once the answer is here, whatever it is: the card is sold, and its code is on the paper.
class ActivationPage extends ConsumerStatefulWidget {
  /// What the shop can buy for a receiver now.
  final List<SellableSku> cards;

  /// A sale was started here: the balance and the list are to be read again.
  final VoidCallback onSale;
  const ActivationPage({super.key, required this.cards, required this.onSale});

  @override
  ConsumerState<ActivationPage> createState() => _ActivationPageState();
}

class _ActivationPageState extends ConsumerState<ActivationPage> {
  final _userId = TextEditingController();
  final _code = TextEditingController();
  final _scroll = ScrollController();

  /// As it is sent; null until Al-Rabiaa has said that it knows it.
  String? _receiver;
  bool _asking = false;
  ActivationWords? _notTaken;
  String? _notTakenSaid;

  bool _activating = false;
  ActivationAnswer? _answer;

  /// Our server would not try, in its own words.
  String? _refusal;

  RevealResult? _bought;
  bool _printing = false;
  bool _printAsked = false;
  String? _printError;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _ar ? ar : en;
  ActivationRepository get _repo => ref.read(activationRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(printerServiceProvider.notifier).verifyConnection());
  }

  @override
  void dispose() {
    _userId.dispose();
    _code.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// The server's refusals of its own, in the shop's words.
  String _failed(Object e) {
    final said = ApiException.from(e)?.message ?? '';
    if (said.startsWith('TOO_MANY')) return _t('Too many tries. Wait ten minutes.', 'محاولات كثيرة. انتظر عشر دقائق.');
    if (said.startsWith('ACTIVATION_OFF')) {
      return _t('Receivers cannot be activated from here right now.', 'التفعيل متوقف حالياً.');
    }
    return friendlyError(e, context);
  }

  // ── 1. The receiver ─────────────────────────────────────────────────────────

  Future<String?> _scan({required String title, required String hint, required String? Function(String) wrong}) =>
      Navigator.push<String>(context, MaterialPageRoute(builder: (_) => QrScanPage(title: title, hint: hint, wrong: wrong)));

  Future<void> _scanReceiver() async {
    final notReceiver = _t('This QR is not a receiver\'s.', 'هذا الرمز ليس لجهاز.');
    final aCard = _t('This is the card\'s QR. Scan the one on the receiver\'s screen first.', 'هذا رمز البطاقة. امسح رمز شاشة الجهاز أولاً.');
    final text = await _scan(
      title: _t('Scan the receiver', 'امسح رمز الجهاز'),
      hint: _t('Point the camera at the QR on the receiver\'s screen', 'وجّه الكاميرا إلى رمز QR على شاشة الجهاز'),
      wrong: (t) => isReceiverQr(t) ? null : (codeInQr(t) != null ? aCard : notReceiver),
    );
    if (text != null) await _ask(text);
  }

  Future<void> _ask(String receiver) async {
    if (_asking || !mounted) return;
    setState(() {
      _asking = true;
      _notTaken = null;
      _notTakenSaid = null;
    });
    ActivationWords? notTaken;
    String? said;
    try {
      final a = await _repo.check(receiver);
      if (!mounted) return;
      if (a.result != ActivationResult.receiverKnown) {
        notTaken = receiverWords(a.result, ar: _ar);
        said = a.said;
      }
    } catch (e) {
      if (!mounted) return;
      notTaken = (title: _failed(e), text: '');
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _asking = false;
      _notTaken = notTaken;
      _notTakenSaid = said;
      _receiver = notTaken == null ? receiver : null;
    });
    _toTop();
  }

  void _changeReceiver() => setState(() {
        _receiver = null;
        _answer = null;
        _refusal = null;
        _notTaken = null;
        _notTakenSaid = null;
      });

  // ── 2. The card ─────────────────────────────────────────────────────────────

  Future<void> _scanCard() async {
    final aReceiver = _t('This is the receiver\'s QR. Scan the one on the card.', 'هذا رمز الجهاز. امسح الرمز المطبوع على البطاقة.');
    final notCard = _t('No card code in this QR. Go back and type the code.', 'لا يوجد كود بطاقة في هذا الرمز. ارجع واكتب الكود.');
    final text = await _scan(
      title: _t('Scan the card', 'امسح رمز البطاقة'),
      hint: _t('Point the camera at the QR on the card', 'وجّه الكاميرا إلى رمز QR المطبوع على البطاقة'),
      wrong: (t) => codeInQr(t) != null ? null : (isReceiverQr(t) ? aReceiver : notCard),
    );
    if (text != null && mounted) setState(() => _code.text = codeInQr(text)!);
  }

  Future<void> _buy(SellableSku card) async {
    final sold = await buyForReceiver(context, card);
    widget.onSale();
    if (sold == null || !mounted) return;
    setState(() {
      _bought = sold;
      _printAsked = false;
      _printError = null;
    });
    await _activate();
  }

  Future<void> _activate() async {
    final receiver = _receiver;
    final bought = _bought;
    final code = typedCode(_code.text);
    if (receiver == null || (bought == null && code == null) || _activating) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _activating = true;
      _answer = null;
      _refusal = null;
    });
    ActivationAnswer? answer;
    String? refusal;
    try {
      answer = bought == null
          ? await _repo.activate(receiver: receiver, code: code!)
          : await putOnReceiver(_repo, bought, receiver);
    } catch (e) {
      if (mounted) refusal = _failed(e);
    }
    if (!mounted) return;
    setState(() {
      _activating = false;
      _answer = answer;
      _refusal = refusal;
    });
    _toTop();
    if (bought != null && !_printAsked && autoPrintAfterSale(ref.read(printerServiceProvider))) unawaited(_print(bought));
  }

  Future<void> _print(RevealResult card) async {
    _printAsked = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final repo = ProductRepository(ref.read(apiClientProvider));
    final printer = ref.read(printerServiceProvider.notifier);
    final ar = _ar;
    setState(() {
      _printing = true;
      _printError = null;
    });
    String? error;
    try {
      await printSoldCard(ref, card, receiptLabelsOf(context));
    } catch (e) {
      error = printerErrorMessage(e, ar: ar);
    }
    if (error == null && messenger != null) {
      showPrintedSnack(
          messenger: messenger,
          ar: ar,
          message: ar ? 'تمت الطباعة' : 'Printed',
          repo: repo,
          printer: printer,
          operationIds: [?card.operationId]);
    }
    if (!mounted) return;
    setState(() {
      _printing = false;
      _printError = error;
    });
  }

  // ── On the screen ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final answered = _answer != null || _refusal != null;
    return PopScope(
      canPop: !_activating,
      child: Scaffold(
        appBar: AppBar(title: Text(_t('Activate a receiver', 'تفعيل جهاز الرابعة'))),
        body: SafeArea(
          child: MaxWidthBox(
            maxWidth: 480,
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              children: _activating
                  ? _working()
                  : answered
                      ? _result()
                      : _receiver == null
                          ? _receiverStep()
                          : [_receiverTaken(), const SizedBox(height: 22), ...(_bought == null ? _cardStep() : _boughtStep())],
            ),
          ),
        ),
      ),
    );
  }

  bool get _canScan => ref.watch(qrCameraProvider) != null;

  Widget _heading(String text) => Semantics(
        header: true,
        child: Text(text,
            style: IntesharType.codec(size: 20, height: 1.3, w: FontWeight.w900, color: Theme.of(context).colorScheme.onSurface)),
      );

  Widget _small(String text, {TextAlign? align}) => Text(text,
      textAlign: align,
      style: IntesharType.codec(
          size: 13, height: 1.45, w: IntesharWeight.semibold, color: Theme.of(context).colorScheme.onSurfaceVariant));

  Widget _or() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Row(children: [
          const Expanded(child: Divider()),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _small(_t('or', 'أو'))),
          const Expanded(child: Divider()),
        ]),
      );

  Widget _notice(String head, String text, {Key? key}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: key,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: cs.error.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(head, style: IntesharType.codec(size: 15, height: 1.35, w: FontWeight.w800, color: cs.onErrorContainer)),
        if (text.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(text, style: IntesharType.codec(size: 13, height: 1.45, w: IntesharWeight.semibold, color: cs.onErrorContainer)),
        ],
      ]),
    );
  }

  /// What Al-Rabiaa itself wrote.
  Widget _said(String text) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(IntesharRadii.md)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _small(_t('Al-Rabiaa\'s answer', 'جواب الرابعة')),
        const SizedBox(height: 4),
        SelectableText(text,
            key: const ValueKey('activation-said'),
            textDirection: TextDirection.ltr,
            style: IntesharType.mono(13, color: cs.onSurface)),
      ]),
    );
  }

  /// A number read off a screen or a paper: left to right in both languages, in digits that cannot be mistaken.
  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String label,
    required List<TextInputFormatter> only,
    required VoidCallback onDone,
    bool digits = false,
  }) =>
      TextField(
        key: key,
        controller: controller,
        enabled: !_asking,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        keyboardType: digits ? TextInputType.number : TextInputType.visiblePassword,
        textCapitalization: digits ? TextCapitalization.none : TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: only,
        style: IntesharType.mono(20, color: Theme.of(context).colorScheme.onSurface, letterSpacing: 1.5),
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => onDone(),
      );

  List<Widget> _receiverStep() {
    final typed = userIdIn(_userId.text);
    void check() {
      if (typed != null) unawaited(_ask(typed));
    }

    return [
      _heading(_t('1. The receiver', '1. الجهاز')),
      const SizedBox(height: 6),
      // Its own words, unbroken: they are looked for on the television as they stand here.
      _small(_t('On the television, open «CA\u00A0Info», then «Provider\u00A0info».',
          'على شاشة التلفزيون افتح «CA\u00A0Info» ثم «Provider\u00A0info».')),
      const SizedBox(height: 16),
      if (_notTaken case final n?) _notice(n.title, n.text, key: const ValueKey('activation-not-taken')),
      if (_notTakenSaid case final s? when s.trim().isNotEmpty) ...[_said(s.trim()), const SizedBox(height: 16)],
      if (_canScan) ...[
        BrandCTAButton(
          key: const ValueKey('activation-scan-receiver'),
          label: _t('Scan the receiver\'s QR', 'امسح رمز QR للجهاز'),
          leading: Icons.qr_code_scanner,
          loading: _asking,
          onPressed: _asking ? null : _scanReceiver,
        ),
        _or(),
      ],
      _field(
        key: const ValueKey('activation-user-id'),
        controller: _userId,
        label: _t('Type its User ID (16)', 'اكتب رقمه User ID (16)'),
        only: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Fa-f٠-٩۰-۹ :\-]')),
          LengthLimitingTextInputFormatter(24),
        ],
        onDone: check,
      ),
      const SizedBox(height: 12),
      BrandCTAButton(
        key: const ValueKey('activation-check'),
        label: _t('Check', 'تحقق'),
        variant: _canScan ? BrandCTAVariant.outline : BrandCTAVariant.primary,
        loading: _asking && !_canScan,
        onPressed: typed == null || _asking ? null : check,
      ),
    ];
  }

  Widget _receiverTaken() {
    final cs = Theme.of(context).colorScheme;
    final id = userIdIn(_receiver!);
    return Container(
      key: const ValueKey('activation-receiver-ok'),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: context.status.success.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: context.status.success.withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        Icon(Icons.check_circle, size: 24, color: context.status.success),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_t('Al-Rabiaa knows this receiver', 'الرابعة تعرف هذا الجهاز'),
                style: IntesharType.codec(size: 15, height: 1.35, w: FontWeight.w800, color: cs.onSurface)),
            if (id != null)
              Text([for (var i = 0; i < 16; i += 4) id.substring(i, i + 4)].join(' '),
                  textDirection: TextDirection.ltr, style: IntesharType.mono(13, color: cs.onSurfaceVariant)),
          ]),
        ),
        TextButton(
          key: const ValueKey('activation-change'),
          onPressed: _changeReceiver,
          child: Text(_t('Change', 'تغيير')),
        ),
      ]),
    );
  }

  List<Widget> _cardStep() {
    final code = typedCode(_code.text);
    return [
      _heading(_t('2. The card', '2. البطاقة')),
      const SizedBox(height: 14),
      if (_canScan) ...[
        BrandCTAButton(
          key: const ValueKey('activation-scan-card'),
          label: _t('Scan the card\'s QR', 'امسح رمز QR للبطاقة'),
          leading: Icons.qr_code_scanner,
          variant: code == null ? BrandCTAVariant.primary : BrandCTAVariant.outline,
          onPressed: _scanCard,
        ),
        const SizedBox(height: 14),
      ],
      _field(
        key: const ValueKey('activation-code'),
        controller: _code,
        label: _canScan ? _t('or type the card\'s code', 'أو اكتب كود البطاقة') : _t('Type the card\'s code', 'اكتب كود البطاقة'),
        only: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹ \-]')), LengthLimitingTextInputFormatter(20)],
        onDone: () {},
        digits: true,
      ),
      if (code != null) ...[const SizedBox(height: 14), ..._go()],
      _or(),
      _heading(_t('Buy a new card', 'اشترِ بطاقة جديدة')),
      const SizedBox(height: 12),
      if (widget.cards.isEmpty)
        _small(_t('No Al-Rabiaa cards on sale right now.', 'لا توجد بطاقات رابعة للبيع الآن.'))
      else
        for (final card in widget.cards) _cardRow(card),
    ];
  }

  List<Widget> _go() => [
        BrandCTAButton(
          key: const ValueKey('activation-go'),
          label: _t('Activate on this receiver', 'فعّلها على هذا الجهاز'),
          onPressed: _activate,
        ),
        const SizedBox(height: 8),
        _small(_t('The card is used up by this. It cannot be undone.', 'تُستهلك البطاقة بهذا ولا يمكن التراجع.'), align: TextAlign.center),
      ];

  Widget _cardRow(SellableSku card) {
    final cs = Theme.of(context).colorScheme;
    final company = (card.companyName ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressableScale(
        key: ValueKey('activation-buy-${card.sku}'),
        onTap: () => _buy(card),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(IntesharRadii.md),
            boxShadow: IntesharShadows.elev1,
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                OwnDirectionText(card.name,
                    style: IntesharType.codec(size: 15, height: 1.3, w: FontWeight.w800, color: cs.onSurface)),
                if (company.isNotEmpty) _small(company),
              ]),
            ),
            const SizedBox(width: 12),
            Text(Formatters.iqdOf(context, card.price),
                style: IntesharType.codec(size: 15, w: FontWeight.w900, color: context.tones.brandInk)),
          ]),
        ),
      ),
    );
  }

  /// A card bought here whose activation has not worked yet, on another receiver.
  List<Widget> _boughtStep() => [
        _heading(_t('2. The card', '2. البطاقة')),
        const SizedBox(height: 14),
        _boughtCard(_bought!),
        const SizedBox(height: 14),
        ..._go(),
      ];

  List<Widget> _working() => [
        const SizedBox(height: 60),
        const Center(child: SizedBox(width: 56, height: 56, child: CircularProgressIndicator(strokeWidth: 5))),
        const SizedBox(height: 24),
        Text(_t('Activating the receiver…', 'جارٍ تفعيل الجهاز…'),
            key: const ValueKey('activation-working'),
            textAlign: TextAlign.center,
            style: IntesharType.codec(size: 20, w: FontWeight.w900, color: Theme.of(context).colorScheme.onSurface)),
        const SizedBox(height: 8),
        _small(_t('Wait for the answer.', 'انتظر الجواب.'), align: TextAlign.center),
      ];

  List<Widget> _result() {
    final cs = Theme.of(context).colorScheme;
    final result = _answer?.result;
    final words = result == null
        ? (title: _refusal!, text: _t('Nothing was activated and the card is not used.', 'لم يتفعّل شيء والبطاقة لم تُستعمل.'))
        : cardWords(result, ar: _ar);
    final done = result == ActivationResult.activated;
    final unsure = result == ActivationResult.unsure;
    final wrongReceiver = result == ActivationResult.receiverUnknown || result == ActivationResult.receiverUnreadable;
    final said = (done ? _answer!.details ?? _answer!.said : _answer?.said)?.trim() ?? '';
    return [
      const SizedBox(height: 8),
      Icon(done ? Icons.check_circle : unsure ? Icons.help : Icons.cancel,
          key: ValueKey('activation-result-${result?.name ?? 'not-tried'}'),
          size: 80,
          color: done ? context.status.success : unsure ? context.status.warn : context.status.danger),
      const SizedBox(height: 10),
      Text(words.title,
          textAlign: TextAlign.center,
          style: IntesharType.codec(size: 24, height: 1.3, w: FontWeight.w900, color: cs.onSurface)),
      const SizedBox(height: 8),
      Text(words.text,
          textAlign: TextAlign.center,
          style: IntesharType.codec(size: 15, height: 1.5, w: IntesharWeight.semibold, color: cs.onSurface)),
      if (said.isNotEmpty) ...[
        const SizedBox(height: 16),
        _said(said),
      ],
      if (_bought case final card?) ...[
        const SizedBox(height: 16),
        if (_printError case final e?)
          _notice(_t('The receipt did not print', 'لم يُطبع الوصل'), e, key: const ValueKey('activation-print-error')),
        _boughtCard(card),
      ],
      const SizedBox(height: 20),
      if (done)
        BrandCTAButton(key: const ValueKey('activation-done'), label: _t('Done', 'تم'), onPressed: () => Navigator.pop(context))
      else ...[
        BrandCTAButton(
          key: const ValueKey('activation-again'),
          label: wrongReceiver ? _t('Another receiver', 'جهاز آخر') : _t('Try again', 'أعد المحاولة'),
          onPressed: wrongReceiver
              ? _changeReceiver
              : _bought != null
                  ? _activate
                  : () => setState(() {
                        _answer = null;
                        _refusal = null;
                      }),
        ),
        const SizedBox(height: 10),
        BrandCTAButton(
          key: const ValueKey('activation-close'),
          label: _t('Close', 'إغلاق'),
          variant: BrandCTAVariant.outline,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ];
  }

  /// The card sold here: the customer's, whatever became of the activation.
  Widget _boughtCard(RevealResult card) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('activation-bought'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(IntesharRadii.md), border: Border.all(color: cs.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _small(_t('Sold to the customer', 'بيعت للزبون'), align: TextAlign.center),
        const SizedBox(height: 2),
        Text(card.categoryName ?? card.product.productDefinition.name,
            textAlign: TextAlign.center,
            style: IntesharType.codec(size: 16, height: 1.3, w: FontWeight.w800, color: cs.onSurface)),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('activation-receipt'),
          onPressed: _printing
              ? null
              : () => showSoldCard(context, card, onPrinted: () {
                    if (mounted) setState(() => _printError = null);
                  }),
          icon: const Icon(Icons.print_outlined, size: 18),
          label: Text(_printing ? _t('Printing…', 'جارٍ الطباعة…') : _t('Print or copy the card', 'طباعة البطاقة أو نسخها')),
        ),
      ]),
    );
  }
}
