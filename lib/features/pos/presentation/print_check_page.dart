import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/printing/escpos_builder.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/print_variant.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/transports/spp_printer.dart';
import 'package:inteshar/features/pos/application/print_check.dart';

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

enum _Phase { intro, printing, asking, diagnosing, done }

/// One test slip went out (or failed to), and what the cashier said about it.
class _Attempt {
  final PrintVariant variant;
  final String? sendError;
  PrintCheckAnswer? answer;
  _Attempt(this.variant, {this.sendError});

  bool get ok => answer == PrintCheckAnswer.ok;

  Map<String, Object?> toJson() => {
        'variant': variant.wire,
        if (sendError != null) 'sendError': sendError,
        'answer': answer?.wire ?? (sendError != null ? 'send-failed' : null),
      };
}

/// PROD-101 (owner, 11 Dec): the print check — Printer Doctor inside the app. A test slip goes out the way this device
/// prints receipts; the cashier says what came out (clear / nothing / random characters). On a bad answer the app runs
/// the printer check of PROD-095, then tries up to two other ways of printing ([alternativeVariants]), keeps the first
/// that came out clear, and sends the whole result to the server log (`PrintCheck`).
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
    _before = await _printer.variantFor(t);
    _job ??= await (widget.testJob ?? buildTestPrintJob)();
    await _attempt(_before);
  }

  Future<void> _attempt(PrintVariant v) async {
    if (!mounted) return;
    setState(() => _phase = _Phase.printing);
    try {
      await _printer.sendVia(_job!, v);
      _attempts.add(_Attempt(v));
      await Future<void>.delayed(_paperTime);
      if (mounted) setState(() => _phase = _Phase.asking);
    } catch (e) {
      _lastError = e;
      _attempts.add(_Attempt(v, sendError: '$e'));
      // Nothing reached the printer — no question to ask; treat it as «nothing came out».
      await _afterBad(PrintCheckAnswer.nothing);
    }
  }

  Future<void> _answer(PrintCheckAnswer a) async {
    _attempts.last.answer = a;
    if (a == PrintCheckAnswer.ok) {
      final t = _printer.target;
      if (t != null && _attempts.last.variant != _before) {
        await _printer.keepVariant(t, _attempts.last.variant);
        _kept = _attempts.last.variant;
      }
      await _finish();
    } else {
      await _afterBad(a);
    }
  }

  /// A test slip did not come out clear: check the printer once, then try the next way of printing.
  Future<void> _afterBad(PrintCheckAnswer a) async {
    final t = _printer.target;
    if (t == null) return _finish();
    if (_alternatives == null) {
      if (mounted) setState(() => _phase = _Phase.diagnosing);
      try {
        _doctor = await _printer.diagnose().timeout(const Duration(seconds: 12));
      } catch (e) {
        _doctor = {'error': '$e'};
      }
      final avail = await _printer.alternativesAvailable();
      _alternatives = alternativeVariants(
        transport: t.transport,
        current: _before,
        answer: a,
        hasVirtualBt: avail.virtualBt,
        vendorApp: avail.vendorApp,
      );
    }
    final tried = {for (final x in _attempts) x.variant};
    final next = _alternatives!.where((v) => !tried.contains(v)).firstOrNull;
    if (next == null) return _finish();
    await _attempt(next);
  }

  Future<void> _finish() async {
    final t = _printer.target;
    if (t != null) {
      final now = DateTime.now();
      await PrintCheckStore.save(printCheckDone(await PrintCheckStore.load(),
          now: now, build: await PrintCheckStore.build(), printerKey: PrintVariantStore.keyFor(t)));
    }
    if (mounted) setState(() => _phase = _Phase.done);
    unawaited(_report());
  }

  /// One `PrintCheck` row in the server log: the answers, the ways tried, the one kept, the printer check.
  Future<void> _report() async {
    if (_reported) return;
    _reported = true;
    try {
      final t = _printer.target;
      final firstOk = _attempts.isNotEmpty && _attempts.first.ok;
      final anyOk = _attempts.any((a) => a.ok);
      final steps = [
        for (final a in _attempts) '${a.variant.wire}=${a.answer?.wire ?? (a.sendError != null ? 'send-failed' : '?')}',
      ].join(', ');
      final summary = 'Print check (${widget.reason.wire}) on "${t?.label ?? 'no printer'}" (${t?.transport.name ?? '-'}): '
          '$steps'
          '${_kept != null ? ' → switched to ${_kept!.wire}' : ''}'
          '${anyOk ? '' : ' → NO WAY PRINTED'}';
      await ClientLogReporter.report(
        level: firstOk ? 'INFO' : 'WARN',
        errorType: 'PrintCheck',
        action: 'print:check',
        message: summary,
        stack: jsonEncode({
          'reason': widget.reason.wire,
          'printer': t?.label,
          'transport': t?.transport.name,
          'before': _before.wire,
          'kept': _kept?.wire,
          'firstOk': firstOk,
          'anyOk': anyOk,
          'attempts': [for (final a in _attempts) a.toJson()],
          if (_doctor != null) 'doctor': _doctor,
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
    final total = 1 + (_alternatives?.length ?? 2);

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
        body = _busy(
          ar
              ? (_attempts.isEmpty ? 'نطبع الوصل التجريبي… راقب الطابعة' : 'نجرب طريقة طباعة ثانية… راقب الطابعة')
              : (_attempts.isEmpty ? 'Printing the test slip… watch the printer' : 'Trying another way to print… watch the printer'),
          sub: ar ? 'محاولة ${n + 1} من $total' : 'Try ${n + 1} of $total',
        );
      case _Phase.diagnosing:
        body = _busy(ar ? 'نفحص الطابعة…' : 'Checking the printer…');
      case _Phase.asking:
        body = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(ar ? 'شنو طلع من الطابعة؟' : 'What came out of the printer?',
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(ar ? 'محاولة $n من $total' : 'Try $n of $total',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 24),
            _answerButton(PrintCheckAnswer.ok, Icons.check_circle, Colors.green.shade700,
                ar ? 'طلع وواضح' : 'It came out clear'),
            const SizedBox(height: 12),
            _answerButton(PrintCheckAnswer.nothing, Icons.cancel, cs.error, ar ? 'ما طلع شي' : 'Nothing came out'),
            const SizedBox(height: 12),
            _answerButton(PrintCheckAnswer.garbled, Icons.warning_amber_rounded, Colors.orange.shade800,
                ar ? 'طلع بس حروف غلط أو ناقص' : 'Random characters, or cut short'),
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

  Widget _answerButton(PrintCheckAnswer a, IconData icon, Color color, String label) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(64),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        onPressed: () => _answer(a),
        icon: Icon(icon, size: 28),
        label: Text(label),
      );

  Widget _result(bool ar, ColorScheme cs, TextTheme tt) {
    final ok = _attempts.any((a) => a.ok);
    final bluetoothOff = _lastError is PrinterBluetoothOff;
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
        Text(
          ok
              ? (_kept != null
                  ? (ar
                      ? 'غيّرنا طريقة الطباعة لهذا الجهاز للطريقة اللي اشتغلت.'
                      : 'This device now prints the way that worked.')
                  : (ar ? 'تكدر تكمل البيع.' : 'You can carry on selling.'))
              : bluetoothOff
                  ? printerErrorMessage(_lastError, ar: ar)
                  : (ar
                      ? 'تأكد من الورق (الوجه اللامع باتجاه رأس الطباعة) وسدّ الغطاء زين، وأعد تشغيل الجهاز. '
                          'إذا بقت المشكلة اتصل بالوكيل — النتيجة وصلت للدعم.'
                      : 'Check the paper (shiny side towards the print head), close the cover firmly and restart the '
                          'device. If it still fails, call your agent — support has the result.'),
          style: tt.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        if (bluetoothOff) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: SppPrinter.openBluetoothSettings,
            icon: const Icon(Icons.bluetooth),
            label: Text(ar ? 'إعدادات البلوتوث' : 'Bluetooth settings'),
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
