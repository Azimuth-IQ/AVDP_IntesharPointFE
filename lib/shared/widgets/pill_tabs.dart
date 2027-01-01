import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';

/// The parts of a page as one rounded bar; the open one is filled with the brand's colour.
class PillTabs extends StatelessWidget {
  const PillTabs({super.key, required this.controller, required this.labels});

  final TabController controller;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(IntesharSpacing.xs),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(IntesharRadii.pill),
        ),
        child: TabBar(
          controller: controller,
          indicator: BoxDecoration(
            color: context.tones.brand,
            borderRadius: BorderRadius.circular(IntesharRadii.pill),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          // The indicator is a brand pill — the selected label rides on it.
          labelColor: context.tones.onBrand,
          unselectedLabelColor: cs.onSurfaceVariant,
          labelStyle: IntesharType.sans(14, w: FontWeight.w800),
          unselectedLabelStyle: IntesharType.sans(14, w: FontWeight.w700),
          tabs: [for (final label in labels) Tab(text: label)],
        ),
      ),
    );
  }
}
