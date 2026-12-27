import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';

/// Small pieces the pages of a supplier share (PROD-133). What they say comes from the page that shows them.

/// A number under its label.
class NojoomFigure extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const NojoomFigure(this.label, this.value, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
      Text(value, style: IntesharType.mono(14, color: color ?? cs.onSurface, w: FontWeight.w700)),
    ]);
  }
}

/// The totals of a report, side by side: each box is as wide as its words need, two on a phone's line.
class NojoomTotals extends StatelessWidget {
  final List<({String label, String value, Color? color})> figures;
  const NojoomTotals(this.figures, {super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final f in figures)
        Container(
          constraints: const BoxConstraints(minWidth: 132),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(IntesharRadii.md),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.label, style: IntesharType.sans(11, color: cs.onSurfaceVariant, w: FontWeight.w700)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(f.value, style: IntesharType.mono(15, color: f.color ?? cs.onSurface, w: FontWeight.w800)),
            ),
          ]),
        ),
    ]);
  }
}

/// Lines of a name and its figures under one heading. No two columns touch, whatever their words, on a phone either.
class NojoomTable extends StatelessWidget {
  final List<String> head;
  final List<List<Widget>> lines;
  const NojoomTable({super.key, required this.head, required this.lines});

  /// A price in its column. Longer than the column, it shrinks. [none] = there is no price.
  static Widget price(BuildContext context, double? v, {String none = '—', Color? color}) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(v == null ? none : Formatters.money(v),
            style: IntesharType.mono(13, color: color ?? Theme.of(context).colorScheme.onSurface)),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final heading = IntesharType.sans(12, color: cs.onSurfaceVariant, w: FontWeight.w700);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth >= 400 ? 100.0 : 66.0;
      Widget line(List<Widget> cells) => Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant))),
            child: Row(children: [
              Expanded(child: cells.first),
              for (final c in cells.skip(1))
                Container(
                  width: width,
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  alignment: AlignmentDirectional.centerEnd,
                  child: c,
                ),
            ]),
          );
      return Column(children: [
        line([
          Text(head.first, style: heading),
          for (final h in head.skip(1)) Text(h, style: heading, textAlign: TextAlign.end),
        ]),
        for (final l in lines) line(l),
      ]);
    });
  }
}

/// One line that must not be missed, with its icon. It wraps on a phone.
class NojoomNote extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const NojoomNote(this.text, {super.key, required this.color, this.icon = Icons.error_outline});

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: IntesharType.sans(13, color: color, w: FontWeight.w700))),
      ]);
}

/// What is in the wallet HQ goes by. A dash when Al-Rabiaa stopped saying it: not known is not nothing.
String nojoomWorth(BuildContext context, NojoomHq a) => a.walletGone ? '—' : Formatters.iqdOf(context, a.worth);

/// What stops HQ from giving now, or null: what is in the wallet is not known, it is empty, or the main agents hold more
/// than it has.
Widget? nojoomWalletNote(BuildContext context, NojoomStrings s, NojoomHq a) {
  final (key, text) = a.walletUnreadable
      ? ('nojoom-not-answering', s.unreadable(a))
      : a.isEmpty
          ? ('nojoom-empty', s.walletEmpty(a.typed))
          : a.canGive < 0
              ? ('nojoom-over-given', s.overGiven(Formatters.iqdOf(context, -a.canGive)))
              : ('', '');
  return text.isEmpty ? null : NojoomNote(text, key: ValueKey(key), color: context.status.danger);
}

enum NojoomPeriod { today, thisMonth, lastMonth }

/// The Baghdad days (yyyy-MM-dd) a period covers — the server's days are Baghdad days. Iraq keeps UTC+3 all year.
/// [now] is for tests.
({String from, String to}) nojoomPeriodDays(NojoomPeriod p, {DateTime? now}) {
  final b = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 3));
  String d(DateTime x) =>
      '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
  final today = DateTime.utc(b.year, b.month, b.day);
  return switch (p) {
    NojoomPeriod.today => (from: d(today), to: d(today)),
    NojoomPeriod.thisMonth => (from: d(DateTime.utc(b.year, b.month, 1)), to: d(today)),
    NojoomPeriod.lastMonth => (
        from: d(DateTime.utc(b.year, b.month - 1, 1)),
        to: d(DateTime.utc(b.year, b.month, 0)),
      ),
  };
}

class NojoomPeriodChips extends StatelessWidget {
  final NojoomStrings words;
  final NojoomPeriod value;
  final ValueChanged<NojoomPeriod> onChanged;
  const NojoomPeriodChips({super.key, required this.words, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = words;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final p in NojoomPeriod.values)
        ChoiceChip(
          key: ValueKey('nojoom-period-${p.name}'),
          label: Text(switch (p) {
            NojoomPeriod.today => s.today,
            NojoomPeriod.thisMonth => s.thisMonth,
            NojoomPeriod.lastMonth => s.lastMonth,
          }),
          selected: value == p,
          onSelected: (_) => onChanged(p),
        ),
    ]);
  }
}

/// A card's or a company's picture, or a plain icon when there is none.
class NojoomPicture extends StatelessWidget {
  final String? url;
  final IconData icon;
  final double width;
  final double height;
  final BoxFit fit;
  const NojoomPicture(this.url,
      {super.key, this.icon = Icons.credit_card, this.width = 64, this.height = 48, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final none = ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest, child: Icon(icon));
    return ClipRRect(
      borderRadius: BorderRadius.circular(IntesharRadii.sm),
      child: SizedBox(
        width: width,
        height: height,
        child: (url ?? '').isEmpty
            ? none
            : NetPicture(url!, fit: fit, cacheWidth: (width * 2).round(), errorBuilder: (_, _, _) => none),
      ),
    );
  }
}

/// Asks for an amount in dinars. Null = cancelled; with [emptyIsNone] an empty field answers with no amount.
Future<({double? amount})?> askNojoomAmount(
  BuildContext context,
  NojoomStrings s, {
  required String title,
  String? help,
  double? initial,
  String? confirm,
  bool emptyIsNone = false,
}) {
  final ctrl = TextEditingController(text: initial == null ? '' : Formatters.money(initial));
  return showDialog<({double? amount})>(
    context: context,
    builder: (ctx) {
      void done() {
        final v = parseAmount(ctrl.text)?.toDouble();
        if (emptyIsNone ? false : (v == null || v <= 0)) return;
        Navigator.pop(ctx, (amount: v));
      }

      return AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (help != null) ...[
            Text(help, style: IntesharType.sans(13, color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('nojoom-amount'),
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: const [ThousandsInputFormatter()],
            onSubmitted: (_) => done(),
            decoration: InputDecoration(
              labelText: s.amountLabel,
              suffixText: Formatters.currencyUnit(Localizations.localeOf(ctx).languageCode),
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(key: const ValueKey('nojoom-amount-save'), onPressed: done, child: Text(confirm ?? s.save)),
        ],
      );
    },
  );
}
