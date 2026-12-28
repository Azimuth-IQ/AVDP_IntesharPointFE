import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/core/utils/image_decode.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
import 'package:inteshar/features/pos/presentation/pos_no_balance_dialog.dart';
import 'package:inteshar/features/pos/presentation/pos_tiles.dart';
import 'package:inteshar/features/pos/presentation/top_up_sheet.dart';
import 'package:inteshar/features/pricing/data/pricing_repository.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

// PROD-057, as the client drew it (28 Dec 2026): Asiacell opens with one row for each thing it sells. The cards are as
// they always were; the top-ups and the bundles are each one page: the customer's number, then everything on sale in one
// list, in words. No pictures there, and no family to open: a family's name stands above its bundles.

/// The rows of a company that sells more than cards.
class PosPartList extends StatelessWidget {
  final List<PosPart> parts;
  final String company;
  final String? logoUrl;
  final ValueChanged<PosPart> onOpen;
  const PosPartList({super.key, required this.parts, required this.company, required this.logoUrl, required this.onOpen});

  /// The logo stands at the start of its row, edge to edge: a company's picture is 4:3.
  static const _logo = Size(96, 72);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final logo = (logoUrl ?? '').trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Heading(ar ? 'اختر النوع' : 'Choose the type'),
      const SizedBox(height: 12),
      for (final part in parts)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: PressableScale(
            key: ValueKey('pos-part-${part.name}'),
            onTap: () => onOpen(part),
            child: Container(
              constraints: BoxConstraints(minHeight: _logo.height),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(IntesharRadii.lg),
                boxShadow: IntesharShadows.elev1,
              ),
              clipBehavior: Clip.antiAlias,
              child: Row(children: [
                SizedBox.fromSize(
                  size: _logo,
                  child: logo.isEmpty
                      ? PosLetterArt(name: company)
                      : ColoredBox(
                          color: Colors.white,
                          child: NetPicture(logo,
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, _logo.width),
                              excludeFromSemantics: true,
                              errorBuilder: (_, _, _) => PosLetterArt(name: company)),
                        ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(part.label(ar),
                      style: IntesharType.codec(size: 18, height: 1.25, w: FontWeight.w800, color: cs.onSurface)),
                ),
                Icon(Icons.chevron_right, size: 28, color: cs.onSurfaceVariant),
                const SizedBox(width: 12),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: OwnDirectionText(text,
            style: IntesharType.codec(size: 16, w: FontWeight.w900, color: Theme.of(context).colorScheme.onSurface)),
      );
}

/// The page of the top-ups, or of the bundles.
class PosByNumberPage extends ConsumerStatefulWidget {
  final PosPart part;

  /// What is on sale in this part.
  final List<SellableSku> items;

  /// The way back, the company's name and the balance.
  final Widget header;
  final Future<void> Function() onRefresh;

  /// The balance and the list are to be read again.
  final VoidCallback onMoneyMoved;
  const PosByNumberPage({
    super.key,
    required this.part,
    required this.items,
    required this.header,
    required this.onRefresh,
    required this.onMoneyMoved,
  });

  @override
  ConsumerState<PosByNumberPage> createState() => _PosByNumberPageState();
}

class _PosByNumberPageState extends ConsumerState<PosByNumberPage> {
  final _typed = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// The number typed, once it is an Asiacell number, and what was picked.
  String? _number;
  String? _sku;

  /// Before the second look: is there balance, and does the number take this? [_asked] tells an answer about what is on
  /// the screen from a late one about something else.
  bool _asking = false;
  int _asked = 0;

  /// What came of it, in the shop's words, when it goes no further. [_refused] = Asiacell said no.
  String? _answer;
  bool _refused = false;

  /// One key for each sale, kept until it is known to be sold: whatever the shop presses meanwhile, the same item for the
  /// same number is the same sale to the server.
  final _keys = <String, String>{};

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _ar ? ar : en;
  bool get _bundles => widget.part == PosPart.bundles;
  SellableSku? get _item => widget.items.where((s) => s.sku == _sku).firstOrNull;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {})); // the line under the number
  }

  @override
  void dispose() {
    _typed.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// An answer stands only for the number and the item it was given for.
  void _forgetAnswer() {
    _asked++;
    _asking = false;
    _answer = null;
  }

  void _onTyped(String text) {
    final number = asiacellNumber(text);
    if (number != null && number != _number) _focus.unfocus(); // the keyboard covers the list
    setState(() {
      if (number != _number) _forgetAnswer();
      _number = number;
    });
  }

  void _pick(SellableSku item) {
    if (item.sku == _sku) return;
    setState(() {
      _sku = item.sku;
      _forgetAnswer();
    });
  }

  Future<void> _continue() async {
    final item = _item, number = _number;
    if (item == null || number == null || _asking) return;
    _focus.unfocus();
    setState(() {
      _forgetAnswer();
      _asking = true;
    });
    final asked = _asked;
    void stop([String? answer, bool refused = false]) {
      if (mounted && asked == _asked) {
        setState(() {
          _asking = false;
          _answer = answer;
          _refused = refused;
        });
      }
    }

    if (item.affordable <= 0) {
      // PROD-125: the list knew the balance as too small. It may have grown since, so the server is asked once more.
      final balance = await _balance();
      if (!mounted || asked != _asked) return;
      if (balance == null || balance < item.price) {
        stop();
        return showPosNoBalanceDialog(context, price: item.price, balance: balance, topUp: true);
      }
    }
    try {
      final takesIt = await ProductRepository(ref.read(apiClientProvider)).checkNumber(sku: item.sku, phone: number);
      if (!mounted || asked != _asked) return;
      final it = _bundles ? _t('this bundle', 'هذه الباقة') : _t('this top-up', 'هذه التعبئة');
      if (!takesIt) return stop(_t('Asiacell does not accept $it for this number', 'آسياسيل لا تقبل $it لهذا الرقم'), true);
    } catch (e) {
      if (!mounted) return;
      return stop(checkFailure(e, ar: _ar, friendly: friendlyError(e, context), bundle: _bundles));
    }
    stop();
    if (!mounted) return;
    final sale = '${item.sku} $number';
    final end = await showTopUpSheet(context,
        item: item,
        number: number,
        clientRef: _keys.putIfAbsent(sale, () => 'topup-${item.sku}-${DateTime.now().microsecondsSinceEpoch}'));
    if (!mounted) return;
    if (end.moneyMoved) widget.onMoneyMoved();
    switch (end.how) {
      case TopUpEnd.closed:
        break;
      case TopUpEnd.changeNumber:
        _focus.requestFocus();
      case TopUpEnd.sold:
        _keys.remove(sale);
        _nextCustomer();
      case TopUpEnd.unanswered:
        _nextCustomer();
    }
  }

  void _nextCustomer() {
    setState(() {
      _typed.clear();
      _number = _sku = null;
      _forgetAnswer();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// The shop's balance now; null = it could not be read, and the box leaves it out.
  Future<num?> _balance() async {
    try {
      final b = await PricingRepository(ref.read(apiClientProvider))
          .balance(entityId: ref.read(authStateProvider).signedIn?.entity.id)
          .timeout(const Duration(seconds: 6));
      return b.available;
    } catch (_) {
      return null;
    }
  }

  // ── On the screen ───────────────────────────────────────────────────────────

  static const _side = 20.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // On a small terminal an open keyboard leaves room for the number and the list only.
        final cramped = View.of(context).viewInsets.bottom > 0 && box.maxHeight < 420;
        return _page(context, whole: !cramped);
      });

  Widget _page(BuildContext context, {required bool whole}) {
    // The keys keep the number field and the list the same while what stands above and below them comes and goes: without
    // them the keyboard's own arrival built a new field, which had no keyboard, and it closed at once.
    return Column(children: [
      whole ? widget.header : const SizedBox.shrink(),
      Padding(key: const ValueKey('number'), padding: const EdgeInsets.fromLTRB(_side, 6, _side, 4), child: _numberField()),
      Expanded(
        key: const ValueKey('list'),
        child: RefreshIndicator(
          onRefresh: widget.onRefresh,
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (_bundles)
                for (final family in _families) ..._group(family.title(_ar), family.bundles)
              else
                ..._group(widget.part.prompt(_ar), widget.items),
              const SliverToBoxAdapter(child: SizedBox(height: 12)),
            ],
          ),
        ),
      ),
      whole ? _bar() : const SizedBox.shrink(),
    ]);
  }

  /// Bundles that belong to no family stand under «اختر الباقة» when there is no other family.
  List<BundleFamily> get _families {
    final families = bundleFamilies(widget.items);
    if (families.length != 1 || families.single.key.isNotEmpty) return families;
    return [BundleFamily(key: '', name: widget.part.prompt(_ar), bundles: families.single.bundles)];
  }

  /// A name that stays at the top while its rows pass under it.
  List<Widget> _group(String title, List<SellableSku> items) => [
        SliverMainAxisGroup(slivers: [
          PinnedHeaderSliver(
            child: Container(
              width: double.infinity,
              color: Theme.of(context).scaffoldBackgroundColor,
              padding: const EdgeInsets.fromLTRB(_side, 10, _side, 8),
              child: _Heading(title),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: _side),
            sliver: SliverList.builder(
              itemCount: items.length,
              itemBuilder: (_, i) => _Choice(
                  item: items[i], picked: items[i].sku == _sku, onTap: () => _pick(items[i])),
            ),
          ),
        ]),
      ];

  Widget _numberField() {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const ValueKey('top-up-number'),
        controller: _typed,
        focusNode: _focus,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.done,
        textDirection: TextDirection.ltr,
        textAlign: _ar ? TextAlign.right : TextAlign.left,
        onChanged: _onTyped,
        style: IntesharType.codec(size: 21, w: FontWeight.w800, letterSpacing: 0.6, color: cs.onSurface),
        decoration: InputDecoration(
          labelText: _t("Customer's number", 'رقم الزبون'),
          floatingLabelBehavior: FloatingLabelBehavior.always, // the example shows before the first touch
          hintText: '077X XXX XXXX',
          hintTextDirection: TextDirection.ltr,
          prefixIcon: const Icon(Icons.phone_outlined),
          suffixIcon: _typed.text.isEmpty
              ? null
              : IconButton(
                  key: const ValueKey('top-up-clear'),
                  tooltip: _t('Clear the number', 'مسح الرقم'),
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _typed.clear();
                    _onTyped('');
                    _focus.requestFocus();
                  },
                ),
        ),
      ),
      const SizedBox(height: 4),
      _underNumber(),
    ]);
  }

  /// What is wrong with the number or what Asiacell said about it; the number as it is read out once it is right.
  Widget _underNumber() {
    final cs = Theme.of(context).colorScheme;
    Widget line(String text, Color color, IconData? icon, {TextDirection? reads}) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 26),
          child: Row(children: [
            if (icon != null) ...[Icon(icon, size: 18, color: color), const SizedBox(width: 6)],
            Flexible(
              child: Text(text,
                  key: const ValueKey('top-up-note'),
                  textDirection: reads,
                  style: IntesharType.codec(size: 14, height: 1.35, w: FontWeight.w800, color: color)),
            ),
          ]),
        );
    if (numberProblem(_typed.text, ar: _ar) case final problem?) return line(problem, cs.error, Icons.error_outline);
    if (_answer case final answer?) {
      return line(answer, _refused ? cs.error : context.status.warn, _refused ? Icons.cancel_outlined : Icons.error_outline);
    }
    if (_number case final number?) {
      return line(spokenNumber(number), context.status.success, Icons.check_circle, reads: TextDirection.ltr);
    }
    if (_typed.text.trim().isNotEmpty && !_focus.hasFocus) {
      return line(_t('The number is not complete', 'الرقم غير مكتمل'), cs.error, Icons.error_outline);
    }
    return line(_t('Starts with 077, with or without the zero', 'يبدأ بـ 077، ويُكتب بالصفر أو بدونه'), cs.onSurfaceVariant, null);
  }

  /// The button names what is still missing.
  Widget _bar() => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          boxShadow: const [BoxShadow(blurRadius: 12, offset: Offset(0, -2), color: Color(0x14000000))],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_side, 10, _side, 10),
            child: BrandCTAButton(
              key: const ValueKey('top-up-continue'),
              label: _asking
                  ? _t('Checking the number…', 'جارٍ التحقق من الرقم…')
                  : _number == null
                      ? _t('Enter the number', 'اكتب رقم الزبون')
                      : _item == null
                          ? widget.part.prompt(_ar)
                          : _t('Continue', 'متابعة'),
              loading: _asking,
              onPressed: _item != null && _number != null ? _continue : null,
            ),
          ),
        ),
      );
}

/// One thing on sale: its name, what the shop pays, and whether it is the one picked.
class _Choice extends StatelessWidget {
  final SellableSku item;
  final bool picked;
  final VoidCallback onTap;
  const _Choice({required this.item, required this.picked, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brand = context.tones.brandOnSurface;
    final radius = BorderRadius.circular(IntesharRadii.md);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          inMutuallyExclusiveGroup: true,
          checked: picked,
          child: Container(
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              borderRadius: radius,
              boxShadow: IntesharShadows.elev1,
            ),
            // Drawn over the row, so that picking it moves nothing.
            foregroundDecoration: picked ? BoxDecoration(borderRadius: radius, border: Border.all(color: brand, width: 2)) : null,
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: picked ? context.tones.brandWash : Colors.transparent,
              child: InkWell(
                key: ValueKey('top-up-item-${item.sku}'),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 11, 12, 11),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        OwnDirectionText(item.name,
                            style: IntesharType.codec(size: 16, height: 1.3, w: FontWeight.w800, color: cs.onSurface)),
                        const SizedBox(height: 2),
                        Text(Formatters.iqdOf(context, item.price),
                            style: IntesharType.codec(size: 15, w: FontWeight.w700, color: cs.onSurfaceVariant)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Icon(picked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        size: 28, color: picked ? brand : cs.onSurfaceVariant),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
