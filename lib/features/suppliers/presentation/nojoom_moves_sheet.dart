import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// What HQ did with its wallet for a supplier and with the amounts it gives main agents of it, newest first (PROD-133).
/// [load] is asked for the Baghdad days of the chosen period. [named]: the lines are of several agents, so each says
/// whose it is. [mine]: a main agent reading its own.
Future<void> showNojoomMoves(
  BuildContext context, {
  required Supplier supplier,
  required String title,
  required Future<List<NojoomMove>> Function(String from, String to) load,
  bool named = false,
  bool mine = false,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MovesSheet(supplier: supplier, title: title, load: load, named: named, mine: mine),
    );

class _MovesSheet extends StatefulWidget {
  final Supplier supplier;
  final String title;
  final Future<List<NojoomMove>> Function(String from, String to) load;
  final bool named;
  final bool mine;
  const _MovesSheet({required this.supplier, required this.title, required this.load, required this.named, required this.mine});

  @override
  State<_MovesSheet> createState() => _MovesSheetState();
}

class _MovesSheetState extends State<_MovesSheet> {
  NojoomPeriod _period = NojoomPeriod.thisMonth;
  late Future<List<NojoomMove>> _moves = _ask();

  Future<List<NojoomMove>> _ask() {
    final days = nojoomPeriodDays(_period);
    return widget.load(days.from, days.to);
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final small = IntesharType.sans(13, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return SheetFrame(
      title: s.moves,
      subtitle: widget.title,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        NojoomPeriodChips(
          words: s,
          value: _period,
          onChanged: (p) => setState(() {
            _period = p;
            _moves = _ask();
          }),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<NojoomMove>>(
          future: _moves,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) return ErrorState(error: snap.error!, onRetry: () => setState(() => _moves = _ask()));
            final moves = snap.data!;
            if (moves.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(s.noMoves, style: small));
            return Column(children: [for (final m in moves) _line(s, m, small)]);
          },
        ),
      ]),
    );
  }

  Widget _line(NojoomStrings s, NojoomMove m, TextStyle small) {
    final cs = Theme.of(context).colorScheme;
    final (sign, color) = switch (m.type) {
      'GIVE' || 'WALLET_ADD' => ('+', context.status.success),
      'TAKE_BACK' || 'WALLET_OFF' => ('−', context.status.danger),
      _ => ('', cs.onSurface),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.move(m, named: widget.named, mine: widget.mine),
                style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            Text(
              [
                if (m.at != null) Formatters.dateTime(m.at!),
                if (m.byPhone != null) m.byPhone!,
                if (m.leftAfter != null) s.leftAfter(Formatters.money(m.leftAfter!)),
              ].join(' · '),
              style: small,
            ),
          ]),
        ),
        if (m.amount != null) ...[
          const SizedBox(width: 12),
          Text('$sign${Formatters.money(m.amount!)}', style: IntesharType.mono(14, color: color, w: FontWeight.w700)),
        ],
      ]),
    );
  }
}
