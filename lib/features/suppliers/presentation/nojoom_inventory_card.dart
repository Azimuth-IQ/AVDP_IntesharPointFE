import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/design_system.dart';

/// Al-Rabiaa's line on an inventory page (PROD-133): cards bought at the sale are no rows of the list, so what stands
/// behind them is shown here — HQ's wallet, or what is left of the amount HQ gave a main agent. It takes no room
/// while it loads, when it cannot be read, or where there is nothing to show.
class NojoomInventoryCard extends ConsumerStatefulWidget {
  /// The main agent whose inventory HQ is looking at; null = the signed-in account's own.
  final String? agentId;
  final EdgeInsetsGeometry padding;
  const NojoomInventoryCard({super.key, this.agentId, this.padding = EdgeInsets.zero});

  @override
  ConsumerState<NojoomInventoryCard> createState() => _NojoomInventoryCardState();
}

class _NojoomInventoryCardState extends ConsumerState<NojoomInventoryCard> {
  NojoomHq? _hq;
  NojoomAmount? _agent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NojoomInventoryCard old) {
    super.didUpdateWidget(old);
    if (old.agentId != widget.agentId) {
      _hq = null;
      _agent = null;
      _load();
    }
  }

  Future<void> _load() async {
    final asked = widget.agentId;
    try {
      final repo = NojoomRepository(ref.read(apiClientProvider));
      NojoomHq? hq;
      NojoomAmount? agent;
      if (asked == null) {
        final me = await repo.me();
        hq = me.hq;
        agent = me.agent;
      } else {
        agent = (await repo.agents()).where((a) => a.entityId == asked).firstOrNull?.amount;
      }
      if (!mounted || asked != widget.agentId) return;
      setState(() {
        _hq = hq;
        _agent = agent;
      });
    } catch (_) {
      // The page's own list is what matters there; Al-Rabiaa's page shows what is wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    final hq = _hq;
    final a = _agent;
    if (hq == null && a == null) return const SizedBox.shrink();
    final s = NojoomStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    String money(double v) => Formatters.iqdOf(context, v);
    final mine = hq == null && widget.agentId == null;
    final under = hq != null
        ? (hq.walletUnreadable ? s.unreadable(hq) : '${s.withAgents} ${money(hq.withAgents)} · ${s.canGive} ${money(hq.canGive)}')
        : '${s.givenTotal} ${money(a!.given)} · ${s.used} ${money(a.used)}';
    return Padding(
      padding: widget.padding,
      child: InkCard(
        key: const ValueKey('nojoom-inventory-card'),
        onTap: () => context.go(mine ? '/agent1/nojoom' : (hq != null ? '/hq/nojoom' : '/hq/nojoom?tab=agents')),
        child: Row(children: [
          Icon(Icons.satellite_alt_outlined, size: 22, color: context.tones.brandInk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.inventory, style: IntesharType.sans(13, color: cs.onSurfaceVariant, w: FontWeight.w700)),
              Text(hq != null ? nojoomWorth(context, hq) : (a!.wholeWallet ? s.whole : money(a.left)),
                  style: IntesharType.sans(18, color: cs.onSurface, w: FontWeight.w800)),
              Text(under, style: small),
            ]),
          ),
          Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
        ]),
      ),
    );
  }
}
