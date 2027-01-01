import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/domain/pin_relock.dart';
import 'package:inteshar/features/pos/domain/pin_verify_result.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_field.dart';

/// PROD-193 (the client, 31 Dec): the shop changes its PIN itself. True when it was changed.
Future<bool> changePosPin(BuildContext context) => _ask(context, change: true);

Future<bool> _ask(BuildContext context, {required bool change}) async =>
    await showDialog<bool>(context: context, builder: (_) => _PinDialog(change: change)) ?? false;

/// PROD-193: whether the app asks for the PIN, on the Account tab. On at first. Switching it off takes the PIN and says
/// who answers for the sales from then on; headquarters' record of the shop shows who did it, and when.
class PosPinSwitch extends ConsumerStatefulWidget {
  const PosPinSwitch({super.key});

  @override
  ConsumerState<PosPinSwitch> createState() => _PosPinSwitchState();
}

class _PosPinSwitchState extends ConsumerState<PosPinSwitch> {
  bool _busy = false;

  Future<void> _set(bool asks) async {
    setState(() => _busy = true);
    try {
      if (asks) {
        await ref.read(posPinRepositoryProvider).lockOn();
      } else if (!await _ask(context, change: false)) {
        return;
      }
      await ref.read(authStateProvider.notifier).posLockChanged(off: !asks);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final cs = Theme.of(context).colorScheme;
    final asks = !(ref.watch(authStateProvider).signedIn?.posLockOff ?? false);
    final minutes = posPinGrace.inMinutes;
    // A browser never says that the page was put away, so there the PIN is asked at the start alone.
    final when = kIsWeb
        ? (ar ? 'عند فتح الصفحة' : 'When the page opens')
        : (ar ? 'عند فتح التطبيق، وبعد $minutes دقائق من تركه' : 'When the app opens, and after $minutes minutes away');
    return MergeSemantics(
      child: Row(children: [
        Icon(asks ? Icons.lock_outline : Icons.lock_open_outlined, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: IntesharSpacing.sm2),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ar ? 'طلب رمز نقطة البيع' : 'Ask for the POS PIN', style: Theme.of(context).textTheme.bodyMedium),
            Text(
              asks
                  ? when
                  : (ar ? 'متوقف: أنت المسؤول عن كل بيع من هذا الجهاز' : 'Off: you answer for every sale from this device'),
              style: IntesharType.sans(11, color: cs.onSurfaceVariant),
            ),
          ]),
        ),
        const SizedBox(width: IntesharSpacing.sm2),
        Switch(key: const ValueKey('pos-pin-switch'), value: asks, onChanged: _busy ? null : _set),
      ]),
    );
  }
}

/// Takes the present PIN, to change it or to switch it off, and stays open until the server has accepted it: a wrong
/// one counts as at the lock page, so the cashier has to see how many tries are left.
class _PinDialog extends ConsumerStatefulWidget {
  final bool change;
  const _PinDialog({required this.change});

  @override
  ConsumerState<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends ConsumerState<_PinDialog> {
  final _present = TextEditingController(), _pin = TextEditingController(), _again = TextEditingController();
  String? _presentError, _pinError, _againError;
  bool _busy = false;

  @override
  void dispose() {
    _present.dispose();
    _pin.dispose();
    _again.dispose();
    super.dispose();
  }

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  Future<void> _send() async {
    if (_busy) return;
    final present = _present.text, pin = _pin.text;
    setState(() {
      _presentError = present.isEmpty ? (_ar ? 'أدخل الرمز الحالي' : 'Enter your current PIN') : null;
      _pinError = widget.change && pin.length != kPosPinLength
          ? (_ar ? 'يجب أن يكون الرمز 4 أرقام' : 'PIN must be 4 digits')
          : null;
      _againError = widget.change && _pinError == null && _again.text != pin
          ? (_ar ? 'الرمزان غير متطابقين' : 'PINs do not match')
          : null;
      _busy = _presentError == null && _pinError == null && _againError == null;
    });
    if (!_busy) return;
    final repo = ref.read(posPinRepositoryProvider);
    String error;
    try {
      final r = widget.change ? await repo.changePin(present, pin) : await repo.lockOff(present);
      if (!mounted) return;
      if (r.isOk) return Navigator.pop(context, true);
      error = posPinReasonText(r, _ar);
    } catch (e) {
      if (!mounted) return;
      error = friendlyError(e, context);
    }
    setState(() {
      _busy = false;
      _presentError = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ar = _ar, change = widget.change;
    return PopScope(
      canPop: !_busy, // the server may already have done it: wait for its answer
      child: AlertDialog(
        scrollable: true,
        title: Text(change
            ? (ar ? 'تغيير رمز نقطة البيع' : 'Change POS PIN')
            : (ar ? 'إيقاف رمز نقطة البيع؟' : 'Switch the POS PIN off?')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!change) ...[
            Text(ar
                ? 'أي شخص يمسك هذا الجهاز سيقدر يبيع من رصيدك بدون رمز، وأنت المسؤول عن كل عملية بيع.'
                : 'Anyone who holds this device can then sell from your balance without a PIN, and you are responsible '
                    'for every sale.'),
            const SizedBox(height: IntesharSpacing.lg),
          ],
          PosPinField(
            key: const ValueKey('pin-present'),
            controller: _present,
            label: ar ? 'الرمز الحالي' : 'Current PIN',
            error: _presentError,
            icon: Icons.lock_clock_outlined,
            maxLength: 6, // one set by an older app has up to six
            autofocus: true,
            onDone: change ? null : _send,
          ),
          if (change) ...[
            const SizedBox(height: IntesharSpacing.md),
            PosPinField(
              key: const ValueKey('pin-new'),
              controller: _pin,
              label: ar ? 'الرمز الجديد (4 أرقام)' : 'New PIN (4 digits)',
              error: _pinError,
            ),
            const SizedBox(height: IntesharSpacing.md),
            PosPinField(
              key: const ValueKey('pin-again'),
              controller: _again,
              label: ar ? 'تأكيد الرمز' : 'Confirm PIN',
              error: _againError,
              onDone: _send,
            ),
          ],
        ]),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: Text(ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            key: const ValueKey('pin-send'),
            onPressed: _busy ? null : _send,
            child: Text(change ? (ar ? 'تغيير الرمز' : 'Change PIN') : (ar ? 'إيقاف' : 'Switch off')),
          ),
        ],
      ),
    );
  }
}
