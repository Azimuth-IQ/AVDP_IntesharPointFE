import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';

/// What the last copy, share or print did, inside the sheet: a SnackBar sits under it. [done] = nothing is left to press.
class PosNote extends StatelessWidget {
  const PosNote(this.text, {super.key, required this.done});

  final String text;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final tint = done ? context.status.success : context.status.warn;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: tint.withValues(alpha: 0.45)),
      ),
      child: Row(children: [
        Icon(done ? Icons.check_circle_outline : Icons.info_outline, size: 18, color: tint),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              style: IntesharType.codec(
                  size: 12.5, height: 1.35, w: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface)),
        ),
      ]),
    );
  }
}
