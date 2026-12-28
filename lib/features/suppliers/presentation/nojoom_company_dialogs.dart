import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/arabic_search.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/app_search_field.dart';

/// The questions HQ answers about a supplier's companies and cards (PROD-133). Only opening a company is asked for
/// Asiacell too (PROD-057); its items have one company and no governorates.

/// How HQ opens a company: under which of ours ([companyId], or a new one named [newName]; neither = as it was), and
/// to every main agent or to [agentIds].
typedef NojoomOpening = ({bool toAll, List<String> agentIds, String? companyId, String? newName});

/// Where HQ moves a card: a company of the API ([key]), one of ours ([companyId]) or a new one ([newName]).
typedef NojoomDestination = ({String? key, String? companyId, String? newName});

const _new = 'new';

/// Opens a company, or changes who sells it. Our company of the same name is chosen by itself; with none, a new one of
/// that name is offered.
class NojoomOpenDialog extends StatefulWidget {
  final Supplier supplier;
  final NojoomCompany company;
  final List<Company> ours;
  final List<NojoomAgent> agents;
  const NojoomOpenDialog(
      {super.key, required this.supplier, required this.company, required this.ours, required this.agents});

  @override
  State<NojoomOpenDialog> createState() => _NojoomOpenDialogState();
}

class _NojoomOpenDialogState extends State<NojoomOpenDialog> {
  late String? _ours = _start();
  late final _name = TextEditingController(text: widget.company.name ?? '');
  late bool _toAll = widget.company.open != 'SOME';
  late final Set<String> _agents = {...widget.company.agentIds};

  String? _start() {
    final set = widget.company.companyId;
    if (set != null) return widget.ours.any((o) => o.id == set) ? set : null;
    final name = _plain(widget.company.name ?? '');
    if (name.isEmpty) return null;
    final same = widget.supplier == Supplier.asiacell ? _asiacell : RegExp('^${RegExp.escape(name)}\$');
    return widget.ours.where((o) => same.hasMatch(_plain(o.name))).firstOrNull?.id ?? _new;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _ready =>
      _ours != null && (_ours != _new || _name.text.trim().isNotEmpty) && (_toAll || _agents.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final cs = Theme.of(context).colorScheme;
    final c = widget.company;
    return AlertDialog(
      title: Text(s.openTitle(c.companyName ?? c.name ?? s.noCompanyName)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 8),
            _OurCompanyField(
                words: s, ours: widget.ours, value: _ours, label: s.shownUnder, onChanged: (v) => setState(() => _ours = v)),
            if (_ours == _new) ...[
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('nojoom-open-new-name'),
                controller: _name,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: s.newCompanyName),
              ),
            ],
            const SizedBox(height: 16),
            Text(s.whoSells, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w800)),
            RadioGroup<bool>(
              groupValue: _toAll,
              onChanged: (v) => setState(() => _toAll = v ?? true),
              child: Column(children: [
                RadioListTile<bool>(
                  key: const ValueKey('nojoom-open-all'),
                  contentPadding: EdgeInsets.zero,
                  value: true,
                  title: Text(s.everyMainAgent),
                ),
                RadioListTile<bool>(
                  key: const ValueKey('nojoom-open-some'),
                  contentPadding: EdgeInsets.zero,
                  value: false,
                  title: Text(s.someMainAgents),
                ),
              ]),
            ),
            if (!_toAll)
              for (final a in widget.agents)
                CheckboxListTile(
                  key: ValueKey('nojoom-open-agent-${a.entityId}'),
                  dense: true,
                  contentPadding: const EdgeInsetsDirectional.only(start: 16),
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _agents.contains(a.entityId),
                  title: Text(a.title),
                  onChanged: (v) => setState(() => v == true ? _agents.add(a.entityId) : _agents.remove(a.entityId)),
                ),
            const SizedBox(height: 8),
            Text(s.openNote, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const ValueKey('nojoom-open-confirm'),
          onPressed: !_ready
              ? null
              : () => Navigator.pop<NojoomOpening>(context, (
                    toAll: _toAll,
                    agentIds: _toAll ? const [] : _agents.toList(),
                    companyId: _ours == _new ? null : _ours,
                    newName: _ours == _new ? _name.text.trim() : null,
                  )),
          child: Text(c.isOpen ? s.save : s.open),
        ),
      ],
    );
  }
}

String _plain(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Asiacell as HQ writes it for its uploaded cards («اسياسل», «ASIACELL»). Under that company the shops find the cards,
/// the top-ups and the bundles on one page.
final _asiacell = RegExp(r'^[آأا]سيا ?سي?ل$|^asia ?cell$');

/// Our companies, by name, and «a new company».
class _OurCompanyField extends StatelessWidget {
  final NojoomStrings words;
  final List<Company> ours;
  final String? value;
  final String label;
  final ValueChanged<String?> onChanged;
  const _OurCompanyField({required this.words, required this.ours, required this.value, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = words;
    final sorted = [...ours]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return DropdownButtonFormField<String>(
      key: const ValueKey('nojoom-our-company'),
      initialValue: value,
      isExpanded: true,
      hint: Text(s.choose),
      decoration: InputDecoration(labelText: label),
      items: [
        DropdownMenuItem(value: _new, child: Text(s.newCompany)),
        for (final o in sorted) DropdownMenuItem(value: o.id, child: Text(o.name, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: onChanged,
    );
  }
}

/// Moves a card to another of the API's companies, or to one of ours that the API does not name.
class NojoomMoveDialog extends StatefulWidget {
  final NojoomCard card;
  final List<NojoomCompany> companies;
  final List<Company> ours;
  const NojoomMoveDialog({super.key, required this.card, required this.companies, required this.ours});

  @override
  State<NojoomMoveDialog> createState() => _NojoomMoveDialogState();
}

class _NojoomMoveDialogState extends State<NojoomMoveDialog> {
  /// `key:<a company of the API>`, `own:<one of ours>` or `new`.
  String? _to;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, Supplier.rabiaa);
    final shown = {for (final c in widget.companies) c.companyId};
    final ours = widget.ours.where((o) => !shown.contains(o.id)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return AlertDialog(
      title: Text(s.moveCard),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.moveCardHelp(widget.card.title),
              style: IntesharType.sans(13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('nojoom-move-to'),
            initialValue: _to,
            isExpanded: true,
            hint: Text(s.choose),
            decoration: InputDecoration(labelText: s.shownUnder),
            items: [
              for (final c in widget.companies)
                if (c.key != widget.card.companyKey)
                  DropdownMenuItem(value: 'key:${c.key}', child: Text(c.companyName ?? c.name ?? s.noCompanyName)),
              DropdownMenuItem(value: _new, child: Text(s.newCompany)),
              for (final o in ours) DropdownMenuItem(value: 'own:${o.id}', child: Text(o.name)),
            ],
            onChanged: (v) => setState(() => _to = v),
          ),
          if (_to == _new) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: s.newCompanyName),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const ValueKey('nojoom-move-confirm'),
          onPressed: _to == null || (_to == _new && _name.text.trim().isEmpty)
              ? null
              : () {
                  final to = _to!;
                  Navigator.pop<NojoomDestination>(context, (
                    key: to.startsWith('key:') ? to.substring(4) : null,
                    companyId: to.startsWith('own:') ? to.substring(4) : null,
                    newName: to == _new ? _name.text.trim() : null,
                  ));
                },
          child: Text(s.moveIt),
        ),
      ],
    );
  }
}

/// Which uploaded card sells before this one. Answers with its code, '' for none.
class NojoomStockDialog extends StatefulWidget {
  final NojoomCard card;
  final List<ProductDefinition> uploaded;
  const NojoomStockDialog({super.key, required this.card, required this.uploaded});

  @override
  State<NojoomStockDialog> createState() => _NojoomStockDialogState();
}

class _NojoomStockDialogState extends State<NojoomStockDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, Supplier.rabiaa);
    final cs = Theme.of(context).colorScheme;
    final q = _search.text.trim();
    final found = widget.uploaded.where((d) => foldedContains('${d.name} ${d.sku}', q)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    Widget line(String sku, String name, {String? code}) => ListTile(
          key: ValueKey('nojoom-stock-$sku'),
          dense: true,
          selected: (widget.card.stockSku ?? '') == sku,
          title: Text(name),
          subtitle: code == null ? null : Text(code, style: IntesharType.mono(12, color: cs.onSurfaceVariant)),
          trailing: (widget.card.stockSku ?? '') == sku ? const Icon(Icons.check) : null,
          onTap: () => Navigator.pop(context, sku),
        );
    return AlertDialog(
      title: Text(s.stockFirst),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.stockFirstHelp, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          AppSearchField(
              controller: _search, hintText: s.searchCard, padding: EdgeInsets.zero, onChanged: (_) => setState(() {})),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              if (q.isEmpty) line('', s.none),
              for (final d in found) line(d.sku, d.name, code: d.sku),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel))],
    );
  }
}

/// Which of our cards an offer is sold as, and where. Both are filled in when they can be told; an offer whose
/// governorate is not known waits for HQ to pick one, so it never goes on sale everywhere by accident.
class NojoomSellDialog extends StatefulWidget {
  final NojoomUnfiled offer;
  final List<NojoomCard> cards;
  const NojoomSellDialog({super.key, required this.offer, required this.cards});

  @override
  State<NojoomSellDialog> createState() => _NojoomSellDialogState();
}

class _NojoomSellDialogState extends State<NojoomSellDialog> {
  static const _everywhere = '*';

  late NojoomCard? _card = widget.cards.where((c) => _plain(c.name) == _plain(widget.offer.title)).firstOrNull;
  late String? _where =
      widget.offer.governorate ?? ((widget.offer.provinceName ?? '').isEmpty ? _everywhere : null);

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, Supplier.rabiaa);
    final province = widget.offer.provinceName ?? '';
    return AlertDialog(
      title: Text([widget.offer.title, if (province.isNotEmpty) province].join(' · ')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<NojoomCard>(
          key: const ValueKey('sell-as'),
          initialValue: _card,
          isExpanded: true,
          hint: Text(s.choose),
          decoration: InputDecoration(labelText: s.sellAs),
          items: [for (final c in widget.cards) DropdownMenuItem(value: c, child: Text(c.title))],
          onChanged: (v) => setState(() => _card = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('sell-where'),
          initialValue: _where,
          isExpanded: true,
          hint: Text(s.choose),
          decoration: InputDecoration(labelText: s.sellWhere),
          items: [
            for (final g in kGovernorates) DropdownMenuItem(value: g.code, child: Text(g.label(s.ar ? 'ar' : 'en'))),
            DropdownMenuItem(value: _everywhere, child: Text(s.allGovernorates)),
          ],
          onChanged: (v) => setState(() => _where = v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const ValueKey('sell-confirm'),
          onPressed: _card == null || _where == null
              ? null
              : () => Navigator.pop(context, (card: _card!, governorate: _where == _everywhere ? null : _where)),
          child: Text(s.sellIt),
        ),
      ],
    );
  }
}
