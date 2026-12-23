import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/geo/governorates.dart';

String _locale(BuildContext context) =>
    Localizations.localeOf(context).languageCode;

/// Single-select governorate dropdown that allows an explicit "no region lock"
/// (null) option — used when uploading vouchers (a null governorate = movable
/// anywhere).
class GovernorateDropdown extends StatelessWidget {
  final String? value; // governorate code, or null = not geo-locked
  final ValueChanged<String?> onChanged;
  final String? labelText;
  final String noneLabel; // label shown for the null option

  const GovernorateDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    required this.noneLabel,
    this.labelText,
  });

  @override
  Widget build(BuildContext context) {
    final loc = _locale(context);
    return DropdownButtonFormField<String?>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: labelText),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(noneLabel)),
        ...kGovernorates.map(
          (g) => DropdownMenuItem<String?>(value: g.code, child: Text(g.label(loc))),
        ),
      ],
      onChanged: onChanged,
    );
  }
}

/// PROD-015: where uploaded cards may be sold, as ONE dropdown — "كل المحافظات" first, then
/// Baghdad, then the other governorates ([kGovernorates] order, which starts with Baghdad). It
/// replaces a two-button choice followed by a second governorate list.
///
/// The page decides the starting answer. HQ's upload starts on "all governorates" since PROD-128
/// (the client, 22 Dec: he changes it only for a one-governorate batch); the words under the field
/// still say where the cards will sell (C-08). null stays visibly unanswered and blocks the import —
/// what a one-governorate choice becomes when the receiving agent no longer covers it.
class SaleScopeDropdown extends StatelessWidget {
  /// The value standing for "all governorates" (region-free).
  static const all = '*';

  /// null = not answered yet; false = all governorates; true = [governorate] only.
  final bool? regionLocked;
  final String? governorate;
  final void Function(bool regionLocked, String? governorate) onChanged;
  final String? labelText;
  /// PROD-073 (F17): the governorates the receiving agent covers. When set, only those are offered (plus "all") — a
  /// Baghdad-only agent was offered Basra, and cards locked to a governorate its shops are not in can never sell.
  final Set<String>? allowedCodes;

  const SaleScopeDropdown({
    super.key,
    required this.regionLocked,
    required this.governorate,
    required this.onChanged,
    this.labelText,
    this.allowedCodes,
  });

  /// The dropdown value for a scope, or null while unanswered.
  static String? valueFor(bool? regionLocked, String? governorate) =>
      regionLocked == null ? null : (regionLocked ? governorate : all);

  @override
  Widget build(BuildContext context) {
    final loc = _locale(context);
    final ar = loc == 'ar';
    final allowed = (allowedCodes == null || allowedCodes!.isEmpty) ? null : allowedCodes;
    final raw = valueFor(regionLocked, governorate);
    // A governorate the (newly chosen) agent does not cover is shown unanswered again, never kept silently.
    final value = raw != null && raw != all && allowed != null && !allowed.contains(raw) ? null : raw;
    return DropdownButtonFormField<String>(
      // The field keeps its own selection after the first build; keying it on the value makes a
      // reset from the page (e.g. after an upload) show up here too.
      key: ValueKey('sale-scope-$value'),
      initialValue: value,
      isExpanded: true,
      hint: Text(ar ? '— اختر نطاق البيع —' : '— Choose where these can be sold —'),
      decoration: InputDecoration(labelText: labelText),
      items: [
        DropdownMenuItem<String>(value: all, child: Text(ar ? 'كل المحافظات' : 'All governorates')),
        ...kGovernorates.where((g) => allowed == null || allowed.contains(g.code)).map(
          (g) => DropdownMenuItem<String>(value: g.code, child: Text(g.label(loc))),
        ),
      ],
      onChanged: (v) {
        if (v == null) return;
        v == all ? onChanged(false, null) : onChanged(true, v);
      },
    );
  }
}

/// Multi-select governorate chips — used during agent onboarding to set the
/// governorates an entity operates in. When [allowedCodes] is non-null and
/// non-empty the choices are restricted to it (e.g. a Sub Agent may only cover
/// governorates within its parent Main Agent's coverage).
class GovernorateMultiSelect extends StatelessWidget {
  final Set<String> selected; // governorate codes
  final ValueChanged<Set<String>> onChanged;
  final Set<String>? allowedCodes;

  const GovernorateMultiSelect({
    super.key,
    required this.selected,
    required this.onChanged,
    this.allowedCodes,
  });

  @override
  Widget build(BuildContext context) {
    final loc = _locale(context);
    final options = (allowedCodes == null || allowedCodes!.isEmpty)
        ? kGovernorates
        : kGovernorates.where((g) => allowedCodes!.contains(g.code)).toList();
    return Wrap(
      spacing: IntesharSpacing.sm,
      runSpacing: IntesharSpacing.sm,
      children: options.map((g) {
        final on = selected.contains(g.code);
        return FilterChip(
          label: Text(g.label(loc)),
          selected: on,
          showCheckmark: true,
          selectedColor: context.tones.brand.withValues(alpha: 0.28),
          onSelected: (_) {
            final next = Set<String>.from(selected);
            if (on) {
              next.remove(g.code);
            } else {
              next.add(g.code);
            }
            onChanged(next);
          },
        );
      }).toList(),
    );
  }
}
