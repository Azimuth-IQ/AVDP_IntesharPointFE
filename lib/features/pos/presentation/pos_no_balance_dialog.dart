import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/formatters.dart';

/// PROD-125 (owner, 19 Dec): what a shop sees when it presses «بيع» on a card its balance does not cover.
///
/// Until now such a card was drawn washed out on the card list, with a small «الرصيد لا يكفي» on it, and its
/// sale sheet had the sell buttons switched off. Shop owners did not read the note: a grey card that does nothing
/// read as «the system has run out of this card». Now the card looks like every other and opens as usual, and the
/// answer comes when the shop tries to sell — in a box that cannot be missed, with the two numbers and one line that
/// says the card IS in stock and what to do.
///
/// Nothing is sold, printed or copied; the server refuses such a sale as well (402).
class PosNoBalanceDialog extends StatelessWidget {
  /// What one card costs this shop.
  final num price;

  /// The shop's balance now; null when it could not be read (the line is then left out).
  final num? balance;

  /// PROD-133: a Nojoom card — paid from the shop's Nojoom balance, which its agent gives separately.
  final bool nojoom;

  const PosNoBalanceDialog({super.key, required this.price, this.balance, this.nojoom = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';

    Widget line(String label, String value, {required bool strong}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: IntesharType.codec(size: 15, w: FontWeight.w700, color: cs.onSurfaceVariant)),
              ),
              Text(value,
                  style: IntesharType.codec(
                      size: 17, w: FontWeight.w900, color: strong ? cs.error : cs.onSurface)),
            ],
          ),
        );

    return AlertDialog(
      key: const ValueKey('pos-no-balance-dialog'),
      icon: Icon(Icons.account_balance_wallet_outlined, size: 44, color: cs.error),
      title: Text(
        nojoom
            ? (ar ? 'رصيد نجوم لا يكفي' : 'Your Nojoom balance is not enough')
            : (ar ? 'رصيدك لا يكفي' : 'Your balance is not enough'),
        textAlign: TextAlign.center,
        style: IntesharType.codec(size: 22, w: FontWeight.w900, color: cs.error),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line(ar ? 'سعر البطاقة' : 'Card price', Formatters.iqdOf(context, price), strong: false),
          if (balance != null)
            line(nojoom ? (ar ? 'رصيد نجوم' : 'Nojoom balance') : (ar ? 'رصيدك' : 'Your balance'),
                Formatters.iqdOf(context, balance), strong: true),
          const SizedBox(height: 12),
          Text(
            nojoom
                ? (ar
                    ? 'بطاقات نجوم تُدفع من رصيد نجوم، وهو منفصل عن رصيدك العادي. اطلب رصيد نجوم من وكيلك ثم حاول مرة ثانية.'
                    : 'Nojoom cards are paid from your Nojoom balance, which is separate from your usual balance. Ask your agent for Nojoom balance, then try again.')
                : (ar
                    ? 'البطاقة متوفرة، لكن رصيدك أقل من سعرها. اطلب رصيداً من وكيلك ثم حاول مرة ثانية.'
                    : 'The card is in stock, but your balance is less than its price. Ask your agent for balance, then try again.'),
            textAlign: TextAlign.center,
            style: IntesharType.codec(size: 15, height: 1.45, w: FontWeight.w700, color: cs.onSurface),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Text(ar ? 'فهمت' : 'OK', style: IntesharType.codec(size: 16, w: FontWeight.w800)),
          ),
        ),
      ],
    );
  }
}

/// Shows [PosNoBalanceDialog] and completes when the shop closes it.
Future<void> showPosNoBalanceDialog(BuildContext context, {required num price, num? balance, bool nojoom = false}) =>
    showDialog<void>(
      context: context,
      builder: (_) => PosNoBalanceDialog(price: price, balance: balance, nojoom: nojoom),
    );
