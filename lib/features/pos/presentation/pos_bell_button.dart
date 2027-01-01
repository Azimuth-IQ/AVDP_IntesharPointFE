import 'package:flutter/material.dart';

import 'package:inteshar/app/theme.dart';

/// The bell in the top bar of the shop's app (PROD-208), with the number of new lines behind it.
class PosBellButton extends StatelessWidget {
  const PosBellButton({super.key, required this.count, required this.ar, required this.onTap});

  final int count;
  final bool ar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = ar ? 'الإشعارات' : 'Notifications';
    final number = count > 99 ? '99+' : '$count';
    return IconButton(
      key: const ValueKey('pos-bell'),
      tooltip: count == 0 ? name : (ar ? '$name، الجديد: $number' : '$name, $number new'),
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(number),
        child: Icon(
          Icons.notifications_outlined,
          size: 22,
          color: count > 0 ? context.tones.brandInk : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
