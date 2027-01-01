import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/printing/escpos_builder.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/print_variant.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:inteshar/core/printing/transports/spp_printer.dart';
import 'package:inteshar/features/pos/application/print_check.dart';
import 'package:permission_handler/permission_handler.dart';

/// PROD-101: opens the print check full screen and returns when it is finished or put off («لاحقاً»).
Future<void> openPrintCheck(
  BuildContext context, {
  required PrintCheckReason reason,
  required bool canSnooze,
}) =>
    Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PrintCheckPage(reason: reason, canSnooze: canSnooze),
    ));

enum _Phase { intro, printing, asking, fixing, diagnosing, done }

/// Which slip an attempt was (PROD-104).
enum _Step {
  /// The receipt slip, the way this device prints today.
  first('first'),

  /// The same slip the same way once more — on 12 Dec three ROVOO units on Android 13 answered «the first way bad,
  /// the second way clear» and minutes later the exact opposite: the first slip was bad, whichever way it went.
  again('again'),

  /// The same way again after the cashier turned the roll or charged the device.
  afterFix('after-fix'),

  /// The plain-text slip on the way that failed: is it the receipt picture, or everything?
  text('text'),

  /// Another way of printing ([alternativeVariants]).
  other('other');

  const _Step(this.wire);
  final String wire;
}

/// One slip went out (or failed to), and what the cashier said about it.
class _Attempt {
  final PrintVariant variant;
  final _Step step;
  final String? sendError;
  PrintCheckAnswer? answer;
  _Attempt(this.variant, this.step, {this.sendError});

  bool get ok => answer == PrintCheckAnswer.ok;

  /// A receipt slip (every step but the text slip).
  bool get receipt => step != _Step.text;

  /// What the cashier saw — a slip that never reached the printer moved no paper.
  PrintCheckAnswer get seen => answer ?? PrintCheckAnswer.noFeed;

  String get result => answer?.wire ?? (sendError != null ? 'send-failed' : '?');

  String get label => '${variant.wire}${switch (step) {
        _Step.again => '(again)',
        _Step.afterFix => '(after fix)',
        _Step.text => '[text]',
        _ => '',
      }}';

  Map<String, Object?> toJson() => {
        'variant': variant.wire,
        'step': step.wire,
        if (sendError != null) 'sendError': sendError,
        'answer': answer?.wire ?? (sendError != null ? 'send-failed' : null),
      };
}

/// PROD-101 (owner, 11 Dec): the print check — Printer Doctor inside the app. A test slip goes out the way this device
/// prints receipts and the cashier says what came out. On a bad answer the app tries up to two other ways of printing
/// ([alternativeVariants]), keeps the first that came out clear, and sends the whole result to the server log
/// (`PrintCheck`).
///
/// PROD-104 (13 Dec), to tell the failures apart:
/// * six answers instead of three ([PrintCheckAnswer]);
/// * blank or faint paper → «turn the roll» / «charge the device», then the same way again;
/// * any other bad slip → the same way once more before anything changes (a first-slip fault no longer switches the
///   device to the maker's app, which prints text only);
/// * still bad → the printer check, «الأجهزة القريبة» asked for when missing, a plain-text slip, then the other ways;
/// * the report carries the device's state (battery, charging, temperature, system build, print services, paired
///   printers) and, for a Bluetooth LE printer, how its link is doing.
class PrintCheckPage extends ConsumerStatefulWidget {
  final PrintCheckReason reason;
  final bool canSnooze;

  /// The test slip; tests pass a small one (the real one is rendered, see [buildTestPrintJob]).
  @visibleForTesting
  final Future<PrintJob> Function()? testJob;

  const PrintCheckPage({super.key, required this.reason, required this.canSnooze, this.testJob});

  @override
  ConsumerState<PrintCheckPage> createState() => _PrintCheckPageState();
}

class _PrintCheckPageState extends ConsumerState<PrintCheckPage> {
  /// Seconds before the test slip prints by itself.
  static const _autoStart = 5;

  /// Time for the paper to come out before the question, so nobody answers before looking.
  static const _paperTime = Duration(seconds: 2);

  _Phase _phase = _Phase.intro;
  int _countdown = _autoStart;
  Timer? _timer;
  PrintJob? _job;
  PrintVariant _before = PrintVariant.normal;
  final List<_Attempt> _attempts = [];
  List<PrintVariant>? _alternatives;
  Map<String, Object?>? _doctor;
  PrintVariant? _kept;
  Object? _lastError;
  bool _reported = false;
  bool _started = false;

  /// The answer that showed the fix screen (blank or faint), once per check.
  PrintCheckAnswer? _fixFor;

  /// «الأجهزة القريبة» asked inside the check: "granted" / "refused"; null when not asked.
  String? _nearby;

  /// The device's state, read while the first slip prints.
  Map<String, Object?>? _device;
  Future<void>? _deviceRead;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  PrinterService get _printer => ref.read(printerServiceProvider.notifier);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _phase != _Phase.intro) {
        t.cancel();
        return;
      }
      if (_countdown <= 1) {
        t.cancel();
        unawaited(_start());
      } else {
        setState(() => _countdown--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _later() async {
    _timer?.cancel();
    await PrintCheckStore.save(printCheckSnoozed(await PrintCheckStore.load(), now: DateTime.now()));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _start() async {
    _timer?.cancel();
    if (_started) return;
    _started = true;
    final t = _printer.target;
    if (t == null) {
      setState(() {
        _phase = _Phase.done;
        _lastError = Exception('No printer connected');
      });
      return;
    }
    _deviceRead = _printer.deviceContext().then((d) => _device = d, onError: (_) {});
    _before = await _printer.variantFor(t);
    _job ??= await (widget.testJob ?? buildTestPrintJob)();
    await _attempt(_before, _Step.first);
  }

  Future<void> _attempt(PrintVariant v, _Step step) async {
    if (!mounted) return;
    setState(() => _phase = _Phase.printing);
    try {
      await _printer.sendVia(step == _Step.text ? buildTextTestJob() : _job!, v);
      _attempts.add(_Attempt(v, step));
      await Future<void>.delayed(_paperTime);
      if (mounted) setState(() => _phase = _Phase.asking);
    } catch (e) {
      _lastError = e;
      // Nothing reached the printer — no question to ask.
      _attempts.add(_Attempt(v, step, sendError: '$e'));
      await _next();
    }
  }

  Future<void> _answer(PrintCheckAnswer a) async {
    if (_phase != _Phase.asking) return; // one answer per slip
    setState(() => _phase = _Phase.printing);
    final last = _attempts.last;
    last.answer = a;
    if (a == PrintCheckAnswer.ok && last.receipt) {
      final t = _printer.target;
      if (t != null && last.variant != _before) {
        await _printer.keepVariant(t, last.variant);
        _kept = last.variant;
      }
      return _finish();
    }
    await _next();
  }

  /// What goes out after a slip that did not come out clear (see [PrintCheckPage]).
  Future<void> _next() async {
    final t = _printer.target;
    if (t == null) return _finish();
    final last = _attempts.last;
    switch (last.step) {
      case _Step.first:
        final seen = last.seen;
        if (last.sendError == null && seen.isPaperSide && _fixFor == null) {
          if (mounted) setState(() => _phase = _Phase.fixing);
          _fixFor = seen;
          return;
        }
        if (_lastError is PrinterBluetoothOff && last.sendError != null) {
          await _askNearby(t);
          if (_nearby != 'granted') return _afterBad(t, last);
        }
        return _attempt(last.variant, _Step.again);
      case _Step.again:
      case _Step.afterFix:
        return _afterBad(t, last);
      case _Step.text:
      case _Step.other:
        return _tryOther(t);
    }
  }

  /// From the fix screen: the roll was turned or the device charged — the same way again; or skip to the next steps.
  Future<void> _afterFix({required bool printAgain}) async {
    if (_phase != _Phase.fixing) return; // one tap
    setState(() => _phase = _Phase.printing);
    final t = _printer.target;
    if (t == null) return _finish();
    final first = _attempts.last;
    if (printAgain) return _attempt(first.variant, _Step.afterFix);
    return _afterBad(t, first);
  }

  /// The receipt slip failed twice the same way: check the printer, ask for «الأجهزة القريبة» when it is missing,
  /// print the plain-text slip once, then try the other ways.
  Future<void> _afterBad(PrinterTarget t, _Attempt last) async {
    if (mounted) setState(() => _phase = _Phase.diagnosing);
    if (_doctor == null) {
      try {
        _doctor = await _printer.diagnose(withDevice: false).timeout(const Duration(seconds: 12));
      } catch (e) {
        _doctor = {'error': '$e'};
      }
    }
    await _askNearby(t);
    // Nothing reached the printer at all → a text slip the same way would not either.
    if (last.sendError == null && !_attempts.any((a) => a.step == _Step.text)) {
      return _attempt(last.variant, _Step.text);
    }
    return _tryOther(t);
  }

  Future<void> _tryOther(PrinterTarget t) async {
    if (_alternatives == null) {
      final avail = await _printer.alternativesAvailable();
      final lastReceipt = _attempts.lastWhere((a) => a.receipt);
      _alternatives = alternativeVariants(
        transport: t.transport,
        current: _before,
        answer: lastReceipt.seen,
        hasVirtualBt: avail.virtualBt,
        vendorApp: avail.vendorApp,
      );
    }
    final tried = {for (final x in _attempts) if (x.receipt) x.variant};
    final next = _alternatives!.where((v) => !tried.contains(v)).firstOrNull;
    if (next == null) return _finish();
    await _attempt(next, _Step.other);
  }

  /// PROD-104: «الأجهزة القريبة» missing hides a built-in head's virtual printer and every Bluetooth printer
  /// (اسواق بغداد and مكتب ايليا 5G, 12 Dec). Asked once per check, only where Bluetooth carries the print.
  Future<void> _askNearby(PrinterTarget t) async {
    if (_nearby != null) return;
    const viaBluetooth = {
      PrinterTransport.spp,
      PrinterTransport.ble,
      PrinterTransport.centerm,
      PrinterTransport.sunmi,
    };
    if (!viaBluetooth.contains(t.transport)) return;
    if (await SppPrinter.access() != BluetoothAccess.askable) return;
    _nearby = await SppPrinter.requestAccess() ? 'granted' : 'refused';
  }

  Future<void> _finish() async {
    final t = _printer.target;
    if (t != null) {
      final now = DateTime.now();
      await PrintCheckStore.save(printCheckDone(await PrintCheckStore.load(),
          now: now, build: await PrintCheckStore.build(), printerKey: PrintVariantStore.keyFor(t),
          ok: _okAttempt != null)); // PROD-113: a check that found no way that prints comes back the next day
    }
    if (mounted) setState(() => _phase = _Phase.done);
    unawaited(_report());
  }

  List<_Attempt> get _receipts => [for (final a in _attempts) if (a.receipt) a];

  /// The receipt slip that came out clear, if any.
  _Attempt? get _okAttempt => _receipts.where((a) => a.ok).firstOrNull;

  /// The same way printed clear the second time — the first slip was the fault, not the way.
  bool get _intermittent => _okAttempt?.step == _Step.again;

  _Attempt? get _textSlip => _attempts.where((a) => a.step == _Step.text).firstOrNull;

  /// One `PrintCheck` row in the server log: the answers, the ways tried, the one kept, the printer check, the device.
  Future<void> _report() async {
    if (_reported) return;
    _reported = true;
    try {
      try {
        await _deviceRead?.timeout(const Duration(seconds: 3));
      } catch (_) {}
      final t = _printer.target;
      final receipts = _receipts;
      final firstOk = receipts.isNotEmpty && receipts.first.ok;
      final anyOk = _okAttempt != null;
      final fixed = _okAttempt?.step == _Step.afterFix ? _fixFor?.wire : null;
      final battery = _device?['battery'];
      final steps = [for (final a in _attempts) '${a.label}=${a.result}'].join(', ');
      final summary = 'Print check (${widget.reason.wire}) on "${t?.label ?? 'no printer'}" (${t?.transport.name ?? '-'}): '
          '$steps'
          '${_kept != null ? ' → switched to ${_kept!.wire}' : ''}'
          '${_intermittent ? ' → clear the second time (intermittent)' : ''}'
          '${fixed != null ? ' → clear after the fix ($fixed)' : ''}'
          '${anyOk ? '' : ' → NO WAY PRINTED'}'
          '${battery != null ? ' · battery $battery%${_device?['charging'] == true ? ' charging' : ''}' : ''}';
      await ClientLogReporter.report(
        level: firstOk ? 'INFO' : 'WARN',
        errorType: 'PrintCheck',
        action: 'print:check',
        message: summary,
        stack: fitPrintCheckReport({
          'reason': widget.reason.wire,
          'printer': t?.label,
          'transport': t?.transport.name,
          'before': _before.wire,
          'kept': _kept?.wire,
          'firstOk': firstOk,
          'anyOk': anyOk,
          'intermittent': _intermittent,
          'fixed': ?fixed,
          if (_textSlip != null) 'textSlip': _textSlip!.result,
          'nearby': ?_nearby,
          'attempts': [for (final a in _attempts) a.toJson()],
          if (_doctor != null) 'doctor': _doctor,
          if (_device != null) 'device': _device,
          'recentPrints': [for (final x in _printer.recentTraces.reversed.take(4)) x.toJson()],
        }),
      );
    } catch (_) {}
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final ar = _ar;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final n = _attempts.length;

    Widget body;
    switch (_phase) {
      case _Phase.intro:
        body = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.print_outlined, size: 72, color: cs.primary),
            const SizedBox(height: 16),
            Text(ar ? 'فحص الطابعة' : 'Printer check',
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(
              [
                _reasonText(ar),
                ar
                    ? 'نطبع وصل تجريبي قصير — تأكد أكو ورق بالطابعة وراقبها.'
                    : 'We print a short test slip — make sure there is paper, and watch the printer.',
              ].where((x) => x.isNotEmpty).join('\n'),
              style: tt.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              onPressed: _start,
              icon: const Icon(Icons.print),
              label: Text(ar ? 'اطبع الآن ($_countdown)' : 'Print now ($_countdown)'),
            ),
            if (widget.canSnooze) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _later,
                child: Text(ar ? 'لاحقاً (بعد نص ساعة)' : 'Later (in 30 minutes)'),
              ),
            ] else ...[
              const SizedBox(height: 12),
              Text(
                ar ? 'الفحص مطلوب مرة باليوم على الأقل.' : 'The check is needed at least once a day.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        );
      case _Phase.printing:
        final step = _nextStepLabel(ar);
        body = _busy(step, sub: ar ? 'محاولة ${n + 1}' : 'Try ${n + 1}');
      case _Phase.diagnosing:
        body = _busy(ar ? 'نفحص الطابعة…' : 'Checking the printer…');
      case _Phase.fixing:
        body = _fixScreen(ar, cs, tt);
      case _Phase.asking:
        final text = _attempts.isNotEmpty && _attempts.last.step == _Step.text;
        body = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
                text
                    ? (ar ? 'شنو طلع بهاي الورقة القصيرة؟' : 'What came out on this short slip?')
                    : (ar ? 'شنو طلع من الطابعة؟' : 'What came out of the printer?'),
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(ar ? 'محاولة $n' : 'Try $n', style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 20),
            for (final a in PrintCheckAnswer.values) ...[
              _answerButton(a, cs, ar),
              const SizedBox(height: 10),
            ],
          ],
        );
      case _Phase.done:
        body = _result(ar, cs, tt);
    }

    return PopScope(
      canPop: _phase == _Phase.done,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: body),
            ),
          ),
        ),
      ),
    );
  }

  String _reasonText(bool ar) => switch (widget.reason) {
        PrintCheckReason.update => ar ? 'نزل تحديث جديد للتطبيق.' : 'The app was just updated.',
        PrintCheckReason.retry => ar ? 'الفحص السابق ما طبع — نجرب مرة ثانية.' : 'The last check printed nothing — trying again.',
        PrintCheckReason.daily => ar ? 'فحص اليوم.' : "Today's check.",
        PrintCheckReason.printerChanged => ar ? 'تغيّرت الطابعة.' : 'The printer changed.',
        PrintCheckReason.notOut => ar ? 'وصل ما طلع قبل شوية.' : 'A receipt did not come out.',
        PrintCheckReason.manual => '',
      };

  Widget _busy(String text, {String? sub}) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 56, height: 56, child: CircularProgressIndicator(strokeWidth: 5)),
          const SizedBox(height: 24),
          Text(text, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          if (sub != null) ...[
            const SizedBox(height: 8),
            Text(sub, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      );

  /// What the slip about to go out is, for the busy screen.
  String _nextStepLabel(bool ar) {
    if (_attempts.isEmpty) {
      return ar ? 'نطبع الوصل التجريبي… راقب الطابعة' : 'Printing the test slip… watch the printer';
    }
    final last = _attempts.last;
    final textNext = last.step == _Step.again || last.step == _Step.afterFix;
    if (last.step == _Step.first && _fixFor == null) {
      return ar ? 'نعيد نفس الطريقة مرة ثانية… راقب الطابعة' : 'The same way once more… watch the printer';
    }
    if (last.step == _Step.first) {
      return ar ? 'نطبع مرة ثانية… راقب الطابعة' : 'Printing again… watch the printer';
    }
    if (textNext && _textSlip == null && last.sendError == null) {
      return ar ? 'نطبع سطور قصيرة بدون صور… راقب الطابعة' : 'Printing a few lines of plain text… watch the printer';
    }
    return ar ? 'نجرب طريقة طباعة ثانية… راقب الطابعة' : 'Trying another way to print… watch the printer';
  }

  Widget _answerButton(PrintCheckAnswer a, ColorScheme cs, bool ar) {
    final (IconData icon, Color color, String label) = switch (a) {
      PrintCheckAnswer.ok => (Icons.check_circle, Colors.green.shade700, ar ? 'طلع وواضح' : 'It came out clear'),
      PrintCheckAnswer.noFeed => (Icons.cancel, cs.error, ar ? 'ما طلعت ورقة' : 'No paper came out'),
      PrintCheckAnswer.blank =>
        (Icons.crop_portrait, Colors.red.shade400, ar ? 'طلعت ورقة بيضاء' : 'Blank paper came out'),
      PrintCheckAnswer.symbols =>
        (Icons.warning_amber_rounded, Colors.orange.shade800, ar ? 'رموز وحروف غريبة' : 'Random symbols'),
      PrintCheckAnswer.cutShort =>
        (Icons.content_cut, Colors.orange.shade700, ar ? 'انقطع بالنص' : 'Cut off part-way'),
      PrintCheckAnswer.faint => (Icons.blur_on, Colors.amber.shade800, ar ? 'باهت أو خفيف' : 'Faint or pale'),
    };
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      onPressed: () => _answer(a),
      icon: Icon(icon, size: 26),
      label: Text(label),
    );
  }

  /// PROD-104: blank or faint paper is fixed at the printer, not by another way of printing.
  Widget _fixScreen(bool ar, ColorScheme cs, TextTheme tt) {
    final blank = _fixFor == PrintCheckAnswer.blank;
    final battery = _device?['battery'];
    final charging = _device?['charging'] == true;
    final lines = blank
        ? [
            ar
                ? 'غالباً رول الورق مقلوب. افتح غطاء الطابعة واقلب الرول، بحيث الوجه اللامع يكون باتجاه رأس الطباعة، وسدّ الغطاء زين.'
                : 'The roll is most likely upside down. Open the cover and turn the roll so its shiny side faces the '
                    'print head, then close the cover firmly.',
          ]
        : [
            if (battery != null)
              ar
                  ? 'البطارية $battery%${charging ? ' (على الشاحن)' : ''}.'
                  : 'Battery $battery%${charging ? ' (charging)' : ''}.',
            ar
                ? 'اشحن الجهاز إذا البطارية قليلة، وتأكد إن الورق حراري (يسوّد إذا حكّيته بالظفر).'
                : 'Charge the device if the battery is low, and check the paper is thermal (it turns black when '
                    'scratched with a nail).',
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(blank ? Icons.flip : Icons.battery_alert, size: 72, color: cs.primary),
        const SizedBox(height: 16),
        Text(
          blank ? (ar ? 'طلعت ورقة بيضاء' : 'Blank paper') : (ar ? 'الطباعة باهتة' : 'Faint print'),
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(lines.join('\n'), style: tt.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: () => _afterFix(printAgain: true),
          icon: const Icon(Icons.print),
          label: Text(ar ? 'اطبع مرة ثانية' : 'Print again'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => _afterFix(printAgain: false),
          child: Text(ar ? 'تخطي' : 'Skip'),
        ),
      ],
    );
  }

  Widget _result(bool ar, ColorScheme cs, TextTheme tt) {
    final ok = _okAttempt != null;
    final t = _printer.target;
    final bluetoothOff = _lastError is PrinterBluetoothOff || saysBluetoothIsOff(_lastError);
    final ble = t?.transport == PrinterTransport.ble;
    final nearbyRefused = _nearby == 'refused';
    final String message;
    if (ok) {
      message = _kept != null
          ? (ar ? 'غيّرنا طريقة الطباعة لهذا الجهاز للطريقة اللي اشتغلت.' : 'This device now prints the way that worked.')
          : _intermittent
              ? (ar
                  ? 'أول ورقة ما طلعت زين والثانية طلعت. إذا تكررت، كلّم الوكيل.'
                  : 'The first slip came out wrong and the second was fine. If it happens again, call your agent.')
              : (ar ? 'تكدر تكمل البيع.' : 'You can carry on selling.');
    } else if (bluetoothOff && !nearbyRefused) {
      message = printerErrorMessage(_lastError, ar: ar);
    } else {
      message = [
        ar
            ? 'تأكد من الورق (الوجه اللامع باتجاه رأس الطباعة) وسدّ الغطاء زين، وأعد تشغيل الجهاز. '
                'إذا بقت المشكلة اتصل بالوكيل — النتيجة وصلت للدعم.'
            : 'Check the paper (shiny side towards the print head), close the cover firmly and restart the device. '
                'If it still fails, call your agent — support has the result.',
        if (ble)
          ar
              ? 'هاي الطابعة تكدر تنربط بالبلوتوث العادي: اقرنها من إعدادات البلوتوث بالجهاز، وبعدين اخترها من قائمة الطابعات بالتطبيق.'
              : 'This printer can also join over classic Bluetooth: pair it in the device\'s Bluetooth settings, then '
                  'pick it from the app\'s printer list.',
        if (nearbyRefused)
          ar
              ? 'التطبيق يحتاج صلاحية «الأجهزة القريبة» حتى يوصل للطابعة — فعّلها من إعدادات التطبيق.'
              : 'The app needs the «Nearby devices» permission to reach the printer — turn it on in the app settings.',
      ].join('\n\n');
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(ok ? Icons.check_circle : Icons.error, size: 72, color: ok ? Colors.green.shade700 : cs.error),
        const SizedBox(height: 16),
        Text(
          ok ? (ar ? 'الطابعة تشتغل' : 'The printer works') : (ar ? 'الطابعة ما طبعت' : 'The printer did not print'),
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(message, style: tt.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        if (!ok && (bluetoothOff || ble) && !nearbyRefused) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: SppPrinter.openBluetoothSettings,
            icon: const Icon(Icons.bluetooth),
            label: Text(ar ? 'إعدادات البلوتوث' : 'Bluetooth settings'),
          ),
          const SizedBox(height: 12),
        ],
        if (!ok && nearbyRefused) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: openAppSettings,
            icon: const Icon(Icons.settings),
            label: Text(ar ? 'إعدادات التطبيق' : 'App settings'),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(ar ? 'تم' : 'Done'),
        ),
      ],
    );
  }
}
