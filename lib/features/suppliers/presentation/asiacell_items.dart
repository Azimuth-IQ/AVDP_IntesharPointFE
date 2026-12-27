import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/image_upload_field.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

/// Asiacell's list in its parts (PROD-057): the top-ups, then each family of bundles, in the order the shops see them.
/// The list is long, so a part opens and closes. The first one starts open.
class AsiacellParts<T> extends StatefulWidget {
  final List<AsiacellSection<T>> parts;

  /// The line under a part's name.
  final String Function(AsiacellSection<T> part) line;
  final Widget Function(T item) item;

  /// What stands at the end of a part's head.
  final Widget? Function(AsiacellSection<T> part)? action;

  const AsiacellParts({super.key, required this.parts, required this.line, required this.item, this.action});

  @override
  State<AsiacellParts<T>> createState() => _AsiacellPartsState<T>();
}

class _AsiacellPartsState<T> extends State<AsiacellParts<T>> {
  /// Two items stand side by side where each can be this wide.
  static const _wide = 380.0;
  static const _between = 32.0;

  /// Parts the reader opened or closed, against how they start.
  final Map<String, bool> _open = {};

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      for (final (i, part) in widget.parts.indexed) ...[
        if (i > 0) const SizedBox(height: 12),
        _part(cs, part, _open[part.key] ?? i == 0),
      ],
    ]);
  }

  Widget _part(ColorScheme cs, AsiacellSection<T> part, bool open) => InkCard(
        density: CardDensity.dense,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Semantics(
                button: true,
                expanded: open,
                child: InkWell(
                  key: ValueKey('asiacell-part-${part.key}'),
                  borderRadius: BorderRadius.circular(IntesharRadii.sm),
                  onTap: () => setState(() => _open[part.key] = !open),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      NojoomPicture(part.group?.imageUrl, icon: Supplier.asiacell.icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          OwnDirectionText(part.title, style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(widget.line(part), style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
                        ]),
                      ),
                      Icon(open ? Icons.expand_less : Icons.expand_more, color: cs.onSurfaceVariant),
                    ]),
                  ),
                ),
              ),
            ),
            ?widget.action?.call(part),
          ]),
          if (open) ...[
            Divider(height: 16, color: cs.outlineVariant),
            LayoutBuilder(builder: (_, box) {
              final items = [for (final x in part.items) widget.item(x)];
              if (box.maxWidth < 2 * _wide + _between) return Column(children: items);
              return Column(children: [
                for (var i = 0; i < items.length; i += 2)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: items[i]),
                    const SizedBox(width: _between),
                    Expanded(child: i + 1 < items.length ? items[i + 1] : const SizedBox.shrink()),
                  ]),
              ]);
            }),
            const SizedBox(height: 4),
          ],
        ]),
      );
}

/// What Asiacell sells, on HQ's page: each item with what it costs HQ and its price, and a switch that puts it on sale.
/// HQ names the families here; an item's own name and picture are the catalog's.
class AsiacellItems extends StatelessWidget {
  final AsiacellStrings words;
  final List<NojoomCard> cards;
  final List<NojoomGroup> groups;

  /// HQ's prices, by item. An item without one is not sold.
  final Map<String, NojoomPriceRow> prices;

  /// Asiacell is open to someone. Until then nothing is on sale, whatever its switch says.
  final bool open;

  /// Null = this account may only read them.
  final void Function(NojoomCard card, bool on)? onPublish;
  final void Function(NojoomGroup group)? onEditGroup;
  final VoidCallback onSeePrices;
  const AsiacellItems({
    super.key,
    required this.words,
    required this.cards,
    required this.groups,
    required this.prices,
    required this.open,
    required this.onPublish,
    required this.onEditGroup,
    required this.onSeePrices,
  });

  double? _price(NojoomCard c) => prices[c.sku]?.price.now;

  @override
  Widget build(BuildContext context) {
    final s = words;
    final unpriced = open ? cards.where((c) => c.published && _price(c) == null).length : 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (unpriced > 0) ...[
        InkCard(
          key: const ValueKey('asiacell-unpriced'),
          ruleColor: context.status.warn,
          child: Row(children: [
            Expanded(child: NojoomNote(s.unpricedOnSale(unpriced), color: context.status.warn)),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('asiacell-see-prices'),
              onPressed: onSeePrices,
              child: Text(s.seePrices),
            ),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      Text(s.itemsHelp, style: IntesharType.sans(13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      const SizedBox(height: 8),
      AsiacellParts<NojoomCard>(
        parts: asiacellSections(cards, kindOf: (c) => c.kind, groups: groups, words: s),
        line: (p) {
          final without = p.items.where((c) => _price(c) == null).length;
          return [
            open ? s.onSaleOf(p.items.where((c) => c.published).length, p.items.length) : s.itemsN(p.items.length),
            if (without > 0) s.unpriced(without),
          ].join(' · ');
        },
        action: (p) => p.group == null || onEditGroup == null
            ? null
            : IconButton(
                key: ValueKey('asiacell-family-${p.key}'),
                tooltip: s.edit,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => onEditGroup!(p.group!),
              ),
        item: (c) => _item(context, c),
      ),
    ]);
  }

  Widget _item(BuildContext context, NojoomCard c) {
    final s = words;
    final cs = Theme.of(context).colorScheme;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    final price = _price(c);
    final cost = c.offers.firstOrNull?.vendorPrice ?? 0;
    final paused = !c.offers.any((o) => o.inStock);
    return Padding(
      key: ValueKey('asiacell-item-${c.sku}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        NojoomPicture(c.imageUrl, icon: Supplier.asiacell.icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            OwnDirectionText(c.title, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              [
                if (cost > 0) '${s.ourCost} ${Formatters.money(cost)}',
                if (price != null) '${s.price} ${Formatters.money(price)}',
              ].join(' · '),
              style: small,
            ),
            if (price == null || paused)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  if (price == null) StampPill(label: s.notPriced, color: context.status.warn, filled: false),
                  if (paused) StampPill(label: s.paused, color: context.status.neutral, filled: false),
                ]),
              ),
          ]),
        ),
        if (open)
          Semantics(
            label: '${s.showCard} · ${c.title}',
            child: Switch(
              key: ValueKey('asiacell-publish-${c.sku}'),
              value: c.published,
              onChanged: onPublish == null ? null : (on) => onPublish!(c, on),
            ),
          ),
      ]),
    );
  }
}

/// What HQ changed of a family: null = as it was, an empty text = back to Masal's name, or to no picture.
typedef AsiacellFamilyChange = ({String? name, String? imageUrl, int? place});

/// HQ's own name and picture for a family of bundles, and its place among the [of] families the shops see.
class AsiacellFamilyDialog extends StatefulWidget {
  final AsiacellStrings words;
  final NojoomGroup group;
  final int of;
  const AsiacellFamilyDialog({super.key, required this.words, required this.group, required this.of});

  @override
  State<AsiacellFamilyDialog> createState() => _AsiacellFamilyDialogState();
}

class _AsiacellFamilyDialogState extends State<AsiacellFamilyDialog> {
  late final _name = TextEditingController(text: widget.group.name);
  late String _picture = widget.group.imageUrl ?? '';
  late int _place = widget.group.place.clamp(1, widget.of);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final g = widget.group;
    final name = _name.text.trim();
    Navigator.pop<AsiacellFamilyChange>(context, (
      name: name == g.name ? null : name,
      imageUrl: _picture == (g.imageUrl ?? '') ? null : _picture,
      place: _place == g.place ? null : _place,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.words;
    return AlertDialog(
      title: Text('${s.family} · ${widget.group.title}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('asiacell-family-name'),
              controller: _name,
              decoration: InputDecoration(
                labelText: s.familyName,
                hintText: widget.group.key,
                helperText: s.familyNameHelp(widget.group.key),
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              key: const ValueKey('asiacell-family-place'),
              initialValue: _place,
              decoration: InputDecoration(labelText: s.familyPlace),
              items: [for (var i = 1; i <= widget.of; i++) DropdownMenuItem(value: i, child: Text('$i'))],
              onChanged: (v) => _place = v ?? _place,
            ),
            const SizedBox(height: 16),
            ImageUploadField(
              value: _picture,
              kind: 'product-image',
              label: s.picture,
              onChanged: (url) => setState(() => _picture = url),
            ),
            if (_picture.isNotEmpty)
              TextButton(
                key: const ValueKey('asiacell-family-no-picture'),
                onPressed: () => setState(() => _picture = ''),
                child: Text(s.removePicture),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(key: const ValueKey('asiacell-family-save'), onPressed: _save, child: Text(s.save)),
      ],
    );
  }
}
