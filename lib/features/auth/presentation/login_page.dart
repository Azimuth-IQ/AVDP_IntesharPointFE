import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/session_invalidation.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/locale/locale_controller.dart';
import 'package:inteshar/core/storage/password_vault.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/core/storage/session_storage.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/auth/presentation/login_brand_header.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/password_field.dart';
import 'package:inteshar/shared/widgets/new_password_field.dart';
import 'package:inteshar/core/auth/password_rule.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:inteshar/features/update/application/web_release_controller.dart';

enum _TotpStep { credentials, enroll, code, changePassword }

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  // G17: pre-fill the phone next time. PROD-106: ticked from the start in the installed app (sessions now end after
  // 2 hours unused, and a shop that has to type a forgotten password gets locked out — PROD-105).
  bool _remember = PasswordVault.supported;
  /// PROD-082: a take-over flag kept through a 2-step code. Never set since 10 Dec (no take-over — the first sign-in stays).
  bool _takeOver = false;
  bool _loading = false;
  String? _error;
  _TotpStep _totpStep = _TotpStep.credentials;
  String _otpauthUri = '';
  String _secret = '';
  final _totpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  // UX-65: the sign-in form is the most-executed form in the product and had no
  // deliberate focus order at all — nothing was focused on open and Enter did
  // nothing, so every operator reached for the mouse (or the tap) twice before
  // typing. These drive both: phone → password → submit.
  final _phoneFocus = FocusNode(debugLabel: 'login.phone');
  final _passFocus = FocusNode(debugLabel: 'login.password');

  // PROD-139: kept from initState, because `ref` cannot be used once the page is being taken down.
  late final WebReleaseController _webRelease = ref.read(webReleaseProvider.notifier);

  @override
  void initState() {
    super.initState();
    // PROD-139: the sign-in page is where the website moves to a newer build by itself — nobody is in the middle
    // of anything here. After the first frame, so a reload never starts while the page is still being built.
    final webRelease = _webRelease;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) webRelease.signInPage(shown: true);
    });
    // G17: restore a remembered phone so a daily operator doesn't retype it.
    // PROD-080: and, in the installed app, its saved password — signing back in is one tap.
    sessionStorage.getRememberedPhone().then((phone) async {
      final password = (phone == null || phone.isEmpty) ? null : await PasswordVault.passwordFor(phone);
      if (!mounted) return;
      final restored = phone != null && phone.isNotEmpty;
      if (restored) {
        setState(() {
          _phoneCtrl.text = phone;
          if (password != null && _passCtrl.text.isEmpty) _passCtrl.text = password;
          _remember = true;
        });
      }
      if (password != null) return; // all filled in: nothing to focus, the shop taps «تسجيل الدخول»
      // UX-65: focus the first field that still needs typing. `autofocus` can't
      // decide this — the remembered phone arrives from storage AFTER the first
      // build — so the choice is made here, once the answer is known. Skipped if
      // the operator already tapped a field: this callback lands a beat late and
      // must never yank the caret out from under them.
      final busy = _phoneFocus.hasFocus || _passFocus.hasFocus;
      if (_totpStep == _TotpStep.credentials && !busy) {
        (restored ? _passFocus : _phoneFocus).requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _webRelease.signInPage(shown: false);
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    _totpCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    _phoneFocus.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  void _resetToCredentials() {
    // PROD-209: what was typed before is not to be kept: another account comes, or the password was just changed.
    TextInput.finishAutofillContext(shouldSave: false);
    setState(() {
      _totpStep = _TotpStep.credentials;
      _totpCtrl.clear();
      _newPassCtrl.clear();
      _confirmPassCtrl.clear();
      // Clear any in-progress enrollment data so a stale QR/secret can't linger
      // when the next sign-in (e.g. a different account) is attempted.
      _otpauthUri = '';
      _secret = '';
      _error = null;
      _takeOver = false;
    });
  }

  /// PROD-082 (Ammar's UAT check, 10 Dec: «المطلوب يبقى على الدخول الاول»): the account is open on another device —
  /// this device is told so and does NOT sign in; the first sign-in stays. No take-over.
  Future<bool> _askTakeOver(LoginElsewhere e) async {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final device = (e.device ?? '').trim();
    final since = e.since == null ? '' : Formatters.dateTime(Formatters.baghdad(e.since!));
    final where = [
      if (device.isNotEmpty) device,
      if (since.isNotEmpty) (ar ? 'آخر استخدام $since' : 'last used $since'),
    ].join(' · ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.devices_outlined, size: 30),
        title: Text(ar ? 'الحساب مفتوح على جهاز آخر' : 'This account is open on another device'),
        content: Text(
          [
            if (where.isNotEmpty) where,
            ar
                ? 'سجّل الخروج من الجهاز الآخر أولاً. إذا الجهاز ضايع أو عاطل، اطلب من الوكيل أو الإدارة تغيير كلمة السر حتى ينغلق.'
                : 'Sign out on the other device first. If it is lost or broken, ask your agent or HQ to change the password to close it.',
          ].join('\n\n'),
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ar ? 'تمام' : 'OK')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _changePassword() async {
    if (_loading) return;
    final newPass = _newPassCtrl.text;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    if (newPass.isEmpty) {
      setState(
        () => _error = ar ? 'أدخل كلمة مرور جديدة' : 'Enter a new password',
      );
      return;
    }
    // PROD-008: the strong rule, said before the server has to refuse it.
    final weak = PasswordRule.validate(newPass, ar: ar);
    if (weak != null) {
      setState(() => _error = weak);
      return;
    }
    if (newPass != _confirmPassCtrl.text) {
      setState(
        () => _error = ar
            ? 'كلمتا المرور غير متطابقتين'
            : 'Passwords do not match',
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final outcome = await ref
        .read(authStateProvider.notifier)
        .changePassword(
          _phoneCtrl.text.trim(),
          _passCtrl.text, // the password they just signed in with
          newPass,
        );
    if (!mounted) return;
    setState(() => _loading = false);
    if (outcome is LoginPasswordChanged) {
      // B-011: no session was created — send the user back to sign in with the
      // new password so the second factor (TOTP/SMS OTP) is enforced by /login.
      _passCtrl.clear();
      _resetToCredentials();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ar
                ? 'تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة.'
                : 'Password changed. Sign in with your new password.',
          ),
        ),
      );
    } else if (outcome is LoginFailed) {
      setState(() =>
          _error = _friendlyLoginError(outcome.statusCode, outcome.message));
    }
  }

  /// A friendly login error. B-108: the BACKEND's message wins when it is
  /// user-facing — a 403 saying "Closed now — working hours are 09:00–21:00" or
  /// "The POS section is disabled for this account" tells the operator what to
  /// do; flattening it to "something went wrong" is why a failed POS login was
  /// unreadable. Status-keyed text remains the fallback for empty/technical bodies.
  String _friendlyLoginError(int? statusCode, [String? backend]) =>
      loginErrorText(AppLocalizations.of(context)!, statusCode, backend);


  Future<void> _signIn() async {
    // PROD-182: the keyboard's "done" and the button each look at the page as last drawn, and a slow terminal draws late.
    // Sent twice, the second sign-in ends the session of the first (a shop has one).
    if (_loading) return;
    if (_totpStep == _TotpStep.credentials &&
        !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final code = _totpStep == _TotpStep.credentials
        ? null
        : _totpCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final outcome = await ref
        .read(authStateProvider.notifier)
        .login(phone, _passCtrl.text, totp: code, takeOver: _takeOver);
    // G17: persist (or forget) the phone once the password step is accepted —
    // i.e. any outcome other than a hard failure means the credentials were valid.
    if (outcome is! LoginFailed) {
      await sessionStorage.setRememberedPhone(_remember ? phone : '');
    }
    // PROD-080: the password is kept only after a COMPLETE sign-in (not before a forced change, whose new
    // password is not known yet), and forgotten when the tick is cleared or the server refuses it.
    if (outcome is LoginDone) {
      if (_remember) {
        await PasswordVault.save(phone, _passCtrl.text);
      } else {
        await PasswordVault.forget();
      }
      // The browser's (or phone's) own password manager: offer to save what was typed.
      TextInput.finishAutofillContext();
    } else if (outcome is LoginFailed && (outcome.statusCode == 401 || outcome.statusCode == 403)) {
      await PasswordVault.forget();
    }
    if (!mounted) return;
    // PROD-082: open elsewhere → tell the operator; the first sign-in stays (no take-over since 10 Dec).
    if (outcome is LoginElsewhere) {
      setState(() => _loading = false);
      if (await _askTakeOver(outcome) && mounted) {
        _takeOver = true;
        await _signIn();
      }
      return;
    }
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    setState(() {
      _loading = false;
      switch (outcome) {
        case LoginDone():
          break; // the authState listener navigates home
        case LoginEnroll(:final otpauthUri, :final secret, :final message):
          _totpStep = _TotpStep.enroll;
          _otpauthUri = otpauthUri;
          _secret = secret;
          _error = message;
        case LoginNeedsCode(:final message):
          _totpStep = _TotpStep.code;
          _error = message;
        case LoginNeedsPasswordChange():
          _totpStep = _TotpStep.changePassword;
          _error = null;
        case LoginElsewhere():
          break; // handled above (PROD-082)
        case LoginPasswordChanged():
          // Only produced by the change-password flow, never by login(); handled
          // in _changePassword. No-op here to keep the switch exhaustive.
          break;
        case LoginFailed(:final statusCode, :final message):
          // On the 2FA step the password was already accepted, so a 4xx means the
          // 6-digit code was wrong — say so, don't recycle "wrong credentials".
          final onCode =
              _totpStep == _TotpStep.code || _totpStep == _TotpStep.enroll;
          // PROD-016: no status = no answer from the server; that is a network
          // problem, not a wrong code.
          _error = (onCode && statusCode != null && statusCode < 500)
              ? (ar ? 'رمز التحقق غير صحيح' : 'Incorrect verification code')
              : _friendlyLoginError(statusCode, message);
      }
    });
  }

  Future<void> _showUrlSheet() async {
    final current = await sessionStorage.getBaseUrl();
    if (!mounted) return;
    final ctrl = TextEditingController(text: current);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final lCtx = AppLocalizations.of(ctx)!;
        // UX-12: one field, one button — Enter has to mean "save". Extracted
        // from the button's `onPressed` so the key and the tap run the SAME
        // validation; a second copy is how the two drift.
        Future<void> save() async {
          // Validate before saving — a typo silently pointed the app at a
          // dead backend with no feedback (B-080).
          final url = ctrl.text.trim();
          final uri = Uri.tryParse(url);
          final valid =
              url.isNotEmpty &&
              uri != null &&
              (uri.isScheme('http') || uri.isScheme('https')) &&
              uri.host.isNotEmpty;
          if (!valid) {
            final ar = Localizations.localeOf(ctx).languageCode == 'ar';
            ScaffoldMessenger.of(ctx).showSnackBar(
              SnackBar(
                content: Text(
                  ar
                      ? 'أدخل رابطاً صحيحاً يبدأ بـ ‎http(s)://'
                      : 'Enter a valid http(s):// URL',
                ),
              ),
            );
            return;
          }
          await sessionStorage.setBaseUrl(url);
          if (ctx.mounted) Navigator.pop(ctx);
        }

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
            left: IntesharSpacing.xl,
            right: IntesharSpacing.xl,
            top: IntesharSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.outline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: IntesharSpacing.lg),
              SectionLabel(lCtx.loginServerEndpoint),
              Text(
                lCtx.loginServerUrl,
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: IntesharSpacing.lg),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => save(),
                decoration: InputDecoration(
                  labelText: lCtx.loginBaseUrlLabel,
                  hintText: 'http://192.168.1.x:8080',
                ),
              ),
              const SizedBox(height: IntesharSpacing.lg),
              BrandCTAButton(
                label: lCtx.loginSaveEndpoint,
                variant: BrandCTAVariant.inverse,
                onPressed: save,
              ),
              const SizedBox(height: IntesharSpacing.xl),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authStateProvider, (_, next) {
      if (next.hasValue && next.value is AuthAuthenticated) {
        context.go((next.value as AuthAuthenticated).homeRoute);
      }
    });

    final l = AppLocalizations.of(context)!;
    final authState = ref.watch(authStateProvider);
    final isAuthenticated = authState.valueOrNull is AuthAuthenticated;

    final isWide = context.isWide;
    final ended = switch (authState.valueOrNull) {
      AuthUnauthenticated(ended: true) => _sessionEndedWords(
          ref.watch(sessionEndReasonProvider), ar: l.localeName.startsWith('ar')),
      _ => null,
    };

    final Widget step = _totpStep == _TotpStep.changePassword
        ? _ChangePasswordForm(
            newPassCtrl: _newPassCtrl,
            confirmPassCtrl: _confirmPassCtrl,
            loading: _loading,
            error: _error,
            onSubmit: _changePassword,
          )
        : _totpStep != _TotpStep.credentials
        ? _TotpChallenge(
            enroll: _totpStep == _TotpStep.enroll,
            otpauthUri: _otpauthUri,
            secret: _secret,
            codeCtrl: _totpCtrl,
            loading: _loading,
            error: _error,
            onVerify: _signIn,
            onBack: _resetToCredentials,
          )
        : _LoginForm(
            formKey: _formKey,
            phoneCtrl: _phoneCtrl,
            passCtrl: _passCtrl,
            phoneFocus: _phoneFocus,
            passFocus: _passFocus,
            obscure: _obscure,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
            remember: _remember,
            onToggleRemember: (v) => setState(() => _remember = v),
            loading: _loading,
            ended: ended,
            error: _error,
            isAuthenticated: isAuthenticated,
            l: l,
            onSignIn: _signIn,
            onShowUrlSheet: _showUrlSheet,
          );
    // PROD-080: one autofill group, so a browser or the phone's password manager can save and fill the phone and the
    // password as a pair. PROD-209: it stands around the six digits too, so the pair is handed over when the sign-in is
    // complete (`finishAutofillContext` in `_signIn`). Around the first step alone it was handed over before the digits
    // were typed, and an iPhone forgets it as soon as something is typed into another field: agents and HQ were never
    // asked. Not around the change of password: the phone number would be filled into one of its two fields.
    final Widget formCard = _totpStep == _TotpStep.changePassword ? step : AutofillGroup(child: step);

    // Intercept the system/browser back button while on enroll or code step so
    // that pressing device-back resets to the credentials view (clearing any
    // stale QR/secret/code state) rather than popping the login route.
    return PopScope<Object?>(
      canPop: _totpStep == _TotpStep.credentials,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _totpStep != _TotpStep.credentials) {
          _resetToCredentials();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: isWide
              ? Row(
                  children: [
                    const Expanded(child: LoginBrandPanel()),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(IntesharSpacing.xxl),
                            child: formCard,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    GestureDetector(
                      onLongPress: () => context.push('/diagnostics'),
                      behavior: HitTestBehavior.opaque,
                      child: const LoginMobileBrandHeader(),
                    ),
                    // B-094: centre the card in the space that's left instead of
                    // top-aligning it. `Center` inside a scroll view does nothing
                    // vertically (unbounded height), which is why a third of the
                    // phone screen sat empty; the minHeight makes it centre when
                    // there's room and still scroll when the keyboard is up.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) => SingleChildScrollView(
                          padding: const EdgeInsets.all(IntesharSpacing.xl),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: c.maxHeight - 48,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 460,
                                ),
                                child: formCard,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Two-factor step shown after a correct password: a QR + manual key on first
/// enrollment (bind an authenticator app), or just a code field on every login after.
class _TotpChallenge extends StatelessWidget {
  final bool enroll;
  final String otpauthUri;
  final String secret;
  final TextEditingController codeCtrl;
  final bool loading;
  final String? error;
  final VoidCallback onVerify;
  final VoidCallback onBack;
  const _TotpChallenge({
    required this.enroll,
    required this.otpauthUri,
    required this.secret,
    required this.codeCtrl,
    required this.loading,
    required this.error,
    required this.onVerify,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return InkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.verified_user_outlined, color: cs.primary),
              const SizedBox(width: IntesharSpacing.sm),
              Expanded(
                child: Text(
                  enroll
                      ? (ar ? 'إعداد المصادقة الثنائية' : 'Set up two-factor')
                      : (ar
                            ? 'المصادقة الثنائية'
                            : 'Two-factor authentication'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: IntesharSpacing.sm),
          Text(
            enroll
                ? (ar
                      ? 'امسح الرمز بتطبيق مصادقة (مثل Google Authenticator)، ثم أدخل الرمز المكوّن من 6 أرقام لتأكيد الربط.'
                      : 'Scan the QR with an authenticator app (e.g. Google Authenticator), then enter the 6-digit code to finish setup.')
                : (ar
                      ? 'أدخل الرمز المكوّن من 6 أرقام من تطبيق المصادقة.'
                      : 'Enter the 6-digit code from your authenticator app.'),
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          if (enroll) ...[
            const SizedBox(height: IntesharSpacing.lg),
            Center(
              child: Container(
                padding: const EdgeInsets.all(IntesharSpacing.md),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(IntesharRadii.md),
                ),
                child: QrImageView(data: otpauthUri, size: 184),
              ),
            ),
            const SizedBox(height: IntesharSpacing.md),
            Text(
              ar ? 'أو أدخل المفتاح يدوياً:' : 'Or enter this key manually:',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: IntesharSpacing.xs),
            SelectableText(
              secret,
              // UX-125: was a bare `fontFamily: 'JetBrainsMono'` literal naming a
              // family nothing had registered, so the secret the user has to
              // transcribe into an authenticator rendered PROPORTIONAL. Goes
              // through the helper now, which carries the mono fallback chain.
              style: IntesharType.mono(14, w: FontWeight.w400, letterSpacing: 1.5),
            ),
            const SizedBox(height: IntesharSpacing.sm2),
            Text(
              ar
                  ? 'إذا كان الرمز السابق لا يعمل، احذف المدخل القديم من تطبيق المصادقة ثم امسح هذا الرمز من جديد.'
                  : 'If a previously scanned code no longer works, delete that old entry from your authenticator app and scan this QR again.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: IntesharSpacing.sm2),
            // Half-enrolled hint: if the user already added the entry in a
            // previous session that was abandoned, the server reuses the same
            // secret — they don't need to rescan, just enter the current code.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: IntesharSpacing.sm2, vertical: IntesharSpacing.sm),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(IntesharRadii.sm),
                border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.tips_and_updates_outlined,
                    size: 14,
                    color: cs.primary,
                  ),
                  const SizedBox(width: IntesharSpacing.sm),
                  Expanded(
                    child: Text(
                      ar
                          ? 'هل أضفت إنتشار إلى تطبيق المصادقة مسبقاً؟ فقط أدخل الرمز المكوّن من 6 أرقام أدناه — لا حاجة لإعادة المسح.'
                          : 'Already added Inteshar to your authenticator? Just enter the current 6-digit code below — no need to rescan.',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          TextField(
            controller: codeCtrl,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofocus: true,
            // PROD-209: nothing for a browser to keep or to suggest. With hints it is a form of its own, and that one
            // would be handed over after the phone and password.
            autofillHints: null,
            textAlign: TextAlign.center,
            // UX-125: `letterSpacing: 10` only reads as six evenly-spaced digit
            // cells if the face actually has fixed advance widths — and the old
            // `fontFamily: 'JetBrainsMono'` literal named an unregistered family,
            // so it never did.
            style: IntesharType.mono(24, w: FontWeight.w500, letterSpacing: 10),
            decoration: InputDecoration(
              labelText: ar ? 'رمز التحقق' : 'Verification code',
              counterText: '',
            ),
            onSubmitted: (_) => onVerify(),
          ),
          if (error != null) ...[
            const SizedBox(height: IntesharSpacing.sm),
            Text(error!, style: TextStyle(color: cs.error)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: loading ? null : onVerify,
              child: loading
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      enroll
                          ? (ar ? 'تأكيد وربط' : 'Confirm & bind')
                          : (ar ? 'تحقق' : 'Verify'),
                    ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: loading ? null : onBack,
              child: Text(ar ? 'رجوع' : 'Back'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Forced password-change step (auth Phase 4) — shown after a correct password when
/// the account is flagged/expired for rotation. The old password is the one just
/// entered; on success the user is signed straight in.
class _ChangePasswordForm extends StatelessWidget {
  final TextEditingController newPassCtrl;
  final TextEditingController confirmPassCtrl;
  final bool loading;
  final String? error;
  final VoidCallback onSubmit;
  const _ChangePasswordForm({
    required this.newPassCtrl,
    required this.confirmPassCtrl,
    required this.loading,
    required this.error,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return InkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.lock_reset, color: cs.primary),
              const SizedBox(width: IntesharSpacing.sm),
              Expanded(
                child: Text(
                  ar ? 'تغيير كلمة المرور' : 'Change your password',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: IntesharSpacing.sm),
          Text(
            ar
                ? 'يجب تعيين كلمة مرور جديدة قبل المتابعة.'
                : 'You must set a new password before continuing.',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: IntesharSpacing.sm),
          // B-080: say this BEFORE they submit. Changing the password mints no
          // token by design (B-011 — a token here would skip the second factor),
          // so the user lands back on sign-in. Without the warning that reads as
          // "it failed" and people retype the old password.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 15, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ar
                      ? 'بعد الحفظ سيُطلب منك تسجيل الدخول مرة أخرى بكلمة المرور الجديدة.'
                      : "After saving you'll be asked to sign in again with the new password.",
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: IntesharSpacing.lg),
          NewPasswordField(
            controller: newPassCtrl,
            label: ar ? 'كلمة المرور الجديدة' : 'New password',
          ),
          const SizedBox(height: IntesharSpacing.md),
          PasswordField(
            controller: confirmPassCtrl,
            label: ar ? 'تأكيد كلمة المرور' : 'Confirm password',
            onSubmitted: (_) => onSubmit(),
          ),
          if (error != null) ...[
            const SizedBox(height: IntesharSpacing.sm),
            Text(error!, style: TextStyle(color: cs.error)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: loading ? null : onSubmit,
              child: loading
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(ar ? 'حفظ وتسجيل الدخول' : 'Save & sign in'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Title and text of why the session ended by itself. [why] is the server's code.
(String, String) _sessionEndedWords(String? why, {required bool ar}) => switch (why) {
      // PROD-073: a stopped account is told so.
      'ACCOUNT_STOPPED' => ar
          ? ('الحساب موقوف', 'أُوقف هذا الحساب. راجع الجهة التابع لها لإعادة تفعيله.')
          : ('Account stopped', 'This account was stopped. Ask the account above you to turn it back on.'),
      // PROD-082: closed because the account was signed in on another device.
      'SIGNED_IN_ELSEWHERE' => ar
          ? (
              'تم تسجيل الدخول من جهاز آخر',
              'سُجّل الدخول إلى هذا الحساب من جهاز آخر، فأُغلق هنا. إذا لم تكن أنت، غيّر كلمة السر.'
            )
          : (
              'Signed in on another device',
              'This account was signed in on another device, so it was closed here. If it was not you, change the password.'
            ),
      'OUTSIDE_WORKING_HOURS' => ar
          ? ('خارج أوقات الدوام', 'انتهى وقت الدوام، فأُغلق الحساب حتى يبدأ من جديد.')
          : ('Outside working hours', 'The working hours are over. The account opens again when they start.'),
      // PROD-106: a session ends after 2 hours unused.
      'TOKEN_EXPIRED' => ar
          ? ('انتهت الجلسة', 'لم يُستعمل الحساب لمدة ساعتين، فأُغلق. سجّل الدخول من جديد.')
          : ('Session ended', 'The account was not used for 2 hours, so it was closed. Please sign in again.'),
      _ => ar
          ? ('انتهت الجلسة', 'لم يُستعمل الحساب لمدة ساعتين، أو أُغلق من جهة أخرى. سجّل الدخول من جديد.')
          : ('Session ended', 'The account was not used for 2 hours, or it was closed elsewhere. Please sign in again.'),
    };

/// B-094: the sign-in brand panel is now WHITE-dominant. It used to be a full-bleed
/// gold band, which is why the whole app read as gold no matter what we re-themed.
/// Gold survives as a precise accent — the star and a short rule — over paper.
class _LoginForm extends ConsumerWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController phoneCtrl;
  final TextEditingController passCtrl;
  final FocusNode phoneFocus;
  final FocusNode passFocus;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final bool remember;
  final ValueChanged<bool> onToggleRemember;
  final bool loading;
  final (String, String)? ended;
  final String? error;
  final bool isAuthenticated;
  final AppLocalizations l;
  final VoidCallback onSignIn;
  final VoidCallback onShowUrlSheet;

  const _LoginForm({
    required this.formKey,
    required this.phoneCtrl,
    required this.passCtrl,
    required this.phoneFocus,
    required this.passFocus,
    required this.obscure,
    required this.onToggleObscure,
    required this.remember,
    required this.onToggleRemember,
    required this.loading,
    required this.ended,
    required this.error,
    required this.isAuthenticated,
    required this.l,
    required this.onSignIn,
    required this.onShowUrlSheet,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A9: ar/en language toggle at the top of the login card.
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () =>
                  ref.read(localeControllerProvider.notifier).toggle(),
              icon: const Icon(Icons.language, size: 18),
              label: Text(ar ? 'English' : 'العربية'),
            ),
          ),
          Text(
            l.loginWelcomeBack,
            style: IntesharType.display(
              34,
              color: cs.onSurface,
              w: FontWeight.w900,
            ),
          ),
          const SizedBox(height: IntesharSpacing.sm),
          // An answer to the last try counts more than what happened before it.
          if (ended case (final title, final body) when error == null)
            _Banner(
              key: const ValueKey('login-session-ended'),
              tone: context.status.warn,
              icon: Icons.lock_clock_outlined,
              title: title,
              body: body,
            )
          else
            Text(
              l.loginSubtitle,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          const SizedBox(height: 28),
          TextFormField(
            controller: phoneCtrl,
            focusNode: phoneFocus,
            keyboardType: TextInputType.phone,
            // UX-65: the phone is the username here, so the platform can offer
            // the saved credential instead of the operator retyping it.
            autofillHints: const [AutofillHints.username, AutofillHints.telephoneNumber],
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => passFocus.requestFocus(),
            style: IntesharType.mono(
              14,
              color: cs.onSurface,
              letterSpacing: 0.6,
            ),
            decoration: InputDecoration(
              labelText: l.loginPhone,
              hintText: '07701234567',
              prefixIcon: const Icon(Icons.phone_outlined, size: 18),
            ),
            validator: (v) =>
                v == null || v.isEmpty ? l.loginFieldRequired : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: passCtrl,
            focusNode: passFocus,
            obscureText: obscure,
            autofillHints: const [AutofillHints.password],
            // UX-65: Enter on the last field submits — the same thing the "Sign
            // in" button does, guarded by the same `loading` check so a double
            // Enter can't fire two logins.
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (!loading) onSignIn();
            },
            style: IntesharType.mono(
              14,
              color: cs.onSurface,
              letterSpacing: 1.2,
            ),
            decoration: InputDecoration(
              labelText: l.loginPassword,
              prefixIcon: const Icon(Icons.lock_outline, size: 18),
              suffixIcon: IconButton(
                // UX-150: an icon-only control that toggles whether a secret is
                // on screen has to say which way it will go — and this is the
                // first control anyone meets, on the sign-in screen.
                tooltip: obscure
                    ? (ar ? 'إظهار كلمة المرور' : 'Show password')
                    : (ar ? 'إخفاء كلمة المرور' : 'Hide password'),
                icon: Icon(
                  obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
                onPressed: onToggleObscure,
              ),
            ),
            validator: (v) =>
                v == null || v.isEmpty ? l.loginFieldRequired : null,
          ),
          // G17: remember-me pre-fills the phone on the next launch.
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: InkWell(
              onTap: () => onToggleRemember(!remember),
              borderRadius: BorderRadius.circular(IntesharRadii.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: Checkbox(
                        value: remember,
                        onChanged: (v) => onToggleRemember(v ?? false),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: IntesharSpacing.sm),
                    Flexible(
                      child: Text(
                        // PROD-080: the installed app keeps the password too (encrypted, this device only);
                        // on the website the browser's own password manager does that.
                        PasswordVault.supported
                            ? (ar ? 'تذكّر رقم الهاتف وكلمة السر' : 'Remember my phone and password')
                            : (ar ? 'تذكّر رقم الهاتف' : 'Remember my phone'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: IntesharSpacing.sm2),
            _Banner(
              tone: cs.error,
              icon: Icons.error_outline,
              title: l.loginAuthDeclined,
              body: error!,
            ),
          ],
          const SizedBox(height: IntesharSpacing.xl),
          // The server-endpoint sheet is intentionally hidden behind a long-press
          // on the sign-in button (no visible field) — testers/admins can still
          // reach it to point the app at a different backend.
          BrandCTAButton(
            label: l.loginSignIn,
            trailing: Icons.arrow_forward,
            loading: loading,
            onPressed: loading ? null : onSignIn,
            onLongPress: () {
              HapticFeedback.mediumImpact();
              onShowUrlSheet();
            },
          ),
          // A8: forgot password → notifies the account's supervisor (the agent).
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => _forgotPassword(context, ref, ar),
              child: Text(ar ? 'نسيت كلمة المرور؟' : 'Forgot password?'),
            ),
          ),
        ],
      ),
    );
  }

  /// A8: ask the backend to notify the supervisor. Public + rate-limited; the
  /// response is deliberately the same whether or not the phone exists.
  Future<void> _forgotPassword(
    BuildContext context,
    WidgetRef ref,
    bool ar,
  ) async {
    final ctrl = TextEditingController(text: phoneCtrl.text.trim());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ar ? 'إعادة تعيين كلمة المرور' : 'Reset password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ar
                  ? 'أدخل رقم هاتفك وسيصل طلب إلى وكيلك لإعادة تعيين كلمة المرور.'
                  : 'Enter your phone and a reset request will be sent to your agent.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: IntesharSpacing.md),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.phone,
              // UX-12: a one-field dialog. The caret starts here and Enter is
              // "Send" — otherwise the only way out of a dialog you opened by
              // mistyping a password is a mouse trip to a button.
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => Navigator.pop(ctx, true),
              decoration: InputDecoration(
                labelText: ar ? 'رقم الهاتف' : 'Phone',
                hintText: '07701234567',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ar ? 'إرسال' : 'Send'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(apiClientProvider)
          .post(
            Endpoints.authForgotPassword,
            data: {'phone': ctrl.text.trim()},
          );
    } catch (_) {
      // Same generic outcome regardless — never reveal whether the phone exists.
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ar
              ? 'إذا كان الحساب موجوداً، فقد تم إشعار وكيلك.'
              : 'If the account exists, your agent was notified.',
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final Color tone;
  final IconData icon;
  final String title;
  final String body;
  const _Banner({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: tone),
              const SizedBox(width: IntesharSpacing.sm),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'CodecPro',
                    color: tone,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: IntesharSpacing.sm),
          Text(
            body,
            style: TextStyle(
              fontFamily: 'CodecPro',
              fontSize: 12.5,
              height: 1.5,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
