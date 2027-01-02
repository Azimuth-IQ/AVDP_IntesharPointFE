import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_brand.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_field.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';

/// Full-screen page for a login's FIRST PIN (the lock page leads here when there is none). Later the shop changes it on
/// its Account tab (PROD-193).
///
/// On success the session is unlocked ([posUnlockedProvider] = true) and the
/// router navigates to `/pos/home`. A PIN that is there already is never an end (PROD-214): see [_taken].
class PosPinSetupPage extends ConsumerStatefulWidget {
  const PosPinSetupPage({super.key});

  @override
  ConsumerState<PosPinSetupPage> createState() => _PosPinSetupPageState();
}

class _PosPinSetupPageState extends ConsumerState<PosPinSetupPage> {
  final _pinCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _pinCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  Future<void> _submit() async {
    if (_loading) return;
    final pin = _pinCtrl.text;
    if (pin.length != kPosPinLength) {
      setState(() => _error =
          _ar ? 'يجب أن يكون الرمز 4 أرقام' : 'PIN must be 4 digits');
      return;
    }
    if (pin != _confirmCtrl.text) {
      setState(() => _error = _ar ? 'الرمزان غير متطابقين' : 'PINs do not match');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await ref.read(posPinRepositoryProvider).setPin(pin);
      if (mounted) _open();
    } catch (e) {
      if (!mounted) return;
      if (ApiException.from(e)?.statusCode == 403) return _taken(pin);
      setState(() {
        _error = friendlyError(e, context);
        _loading = false;
      });
    }
  }

  void _open() {
    ref.read(firstPinProvider.notifier).state = FirstPin.unknown;
    ref.read(posUnlockedProvider.notifier).state = true;
    context.go('/pos/home');
  }

  /// This login has a PIN. Either the server saved ours and its answer was lost on the way: then it is the one just typed,
  /// and the shop goes on. Or its agent has set one meanwhile: then the lock page asks for that.
  Future<void> _taken(String pin) async {
    var ours = false;
    try {
      ours = (await ref.read(posPinRepositoryProvider).verifyPin(pin)).isOk;
    } catch (_) {}
    if (!mounted) return;
    if (ours) return _open();
    ref.read(firstPinProvider.notifier).state = FirstPin.taken;
    context.go('/pos/pin-lock');
  }

  @override
  Widget build(BuildContext context) => PosGatePage(
        child: _PinSetupForm(
          pinCtrl: _pinCtrl,
          confirmCtrl: _confirmCtrl,
          loading: _loading,
          error: _error,
          cs: Theme.of(context).colorScheme,
          onSubmit: _submit,
        ),
      );
}

// ── Setup form ───────────────────────────────────────────────────────────────

class _PinSetupForm extends StatelessWidget {
  final TextEditingController pinCtrl;
  final TextEditingController confirmCtrl;
  final bool loading;
  final String? error;
  final ColorScheme cs;
  final VoidCallback onSubmit;

  const _PinSetupForm({
    required this.pinCtrl,
    required this.confirmCtrl,
    required this.loading,
    required this.error,
    required this.cs,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              // UX-135: `circular(22)` was only ever "half of 44".
              decoration: BoxDecoration(
                color: context.tones.brand,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.lock_outline, color: context.tones.onBrand, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ar ? 'إعداد رمز نقطة البيع' : 'Set POS PIN',
                    // UX-127: was an off-scale 22; wraps rather than clipping in
                    // a 460dp-capped column, so `display` (24) is safe.
                    style: IntesharType.display(IntesharScale.display,
                        color: cs.onSurface, w: IntesharWeight.black),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ar
                        ? 'رمز مكوّن من 4 أرقام يحمي جلسة البيع'
                        : '4-digit code that protects your POS session',
                    style: IntesharType.codec(
                      size: 13,
                      color: cs.onSurfaceVariant,
                      w: IntesharWeight.regular,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        PosPinField(key: const ValueKey('pin-new'), controller: pinCtrl, label: ar ? 'الرمز الجديد' : 'New PIN'),
        const SizedBox(height: 14),
        PosPinField(
          key: const ValueKey('pin-again'),
          controller: confirmCtrl,
          label: ar ? 'تأكيد الرمز' : 'Confirm PIN',
          onDone: onSubmit,
        ),

        if (error != null) ...[
          const SizedBox(height: 14),
          _ErrorBanner(message: error!, cs: cs),
        ],

        const SizedBox(height: 24),
        BrandCTAButton(
          label: loading
              ? (ar ? 'جارٍ الحفظ...' : 'Saving…')
              : (ar ? 'تعيين الرمز' : 'Set PIN'),
          trailing: loading ? null : Icons.arrow_forward,
          loading: loading,
          onPressed: loading ? null : onSubmit,
        ),

        const SizedBox(height: 16),
        Center(
          child: Text(
            ar
                ? 'يُستخدم هذا الرمز لقفل جلسة نقطة البيع'
                : 'This PIN gates entry to each POS session',
            textAlign: TextAlign.center,
            style: IntesharType.codec(
              size: 12,
              color: cs.onSurfaceVariant,
              w: IntesharWeight.regular,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Error banner ─────────────────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  final String message;
  final ColorScheme cs;
  const _ErrorBanner({required this.message, required this.cs});

  @override
  Widget build(BuildContext context) {
    return Container(
      // UX-135: `all(14)` is on no scale — the token doc names it as the app's
      // single most common off-scale padding.
      padding: const EdgeInsets.all(IntesharSpacing.lg),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: cs.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 16, color: cs.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: IntesharType.codec(
                size: 13,
                color: cs.onErrorContainer,
                w: IntesharWeight.semibold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
