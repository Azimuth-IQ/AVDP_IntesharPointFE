import 'dart:convert';

import 'package:inteshar/core/utils/formatters.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-101 (owner, 11 Dec): «تمت الطباعة» on a Bluetooth route only means the printer took the bytes — a ROVOO at
/// «اسواق الرافدين» printed nothing for two days, a Z91 printed metres of random characters, and the logs could not
/// tell either from a good print. So every device with a printer runs a print check on the POS — one test slip, and
/// the cashier says what came out — and the app switches to another way of printing when the answer is bad.
///
/// When it runs (owner: «allow later but I need it once a day at least»):
/// * the first time the POS opens after an app update,
/// * the first time it opens each day (Baghdad day),
/// * after the printer changed,
/// * after a cashier said a receipt did not come out («ما طلع الوصل؟»).
/// «لاحقاً» puts it off for [printCheckSnooze], at most [printCheckMaxSnoozes] times a day; after that it has no
/// «later» button, so it runs at least once every day.
enum PrintCheckReason {
  update('update'),
  daily('daily'),
  printerChanged('printer-changed'),
  notOut('not-out'),
  manual('manual');

  const PrintCheckReason(this.wire);
  final String wire;
}

const printCheckSnooze = Duration(minutes: 30);
const printCheckMaxSnoozes = 2;

/// What this device remembers about its print checks.
class PrintCheckRecord {
  /// Baghdad day (yyyy-MM-dd) of the last finished check.
  final String? doneDay;

  /// App build that ran it.
  final int? doneBuild;

  /// The printer it checked (`PrintVariantStore.keyFor`).
  final String? donePrinter;

  /// A cashier said «ما طلع» since the last check.
  final bool notOut;

  /// The Baghdad day [snoozes] counts for.
  final String? snoozeDay;
  final int snoozes;
  final DateTime? snoozedUntil;

  const PrintCheckRecord({
    this.doneDay,
    this.doneBuild,
    this.donePrinter,
    this.notOut = false,
    this.snoozeDay,
    this.snoozes = 0,
    this.snoozedUntil,
  });

  Map<String, Object?> toJson() => {
        'doneDay': doneDay,
        'doneBuild': doneBuild,
        'donePrinter': donePrinter,
        'notOut': notOut,
        'snoozeDay': snoozeDay,
        'snoozes': snoozes,
        'snoozedUntil': snoozedUntil?.toUtc().toIso8601String(),
      };

  factory PrintCheckRecord.fromJson(Map<String, dynamic> j) => PrintCheckRecord(
        doneDay: j['doneDay'] as String?,
        doneBuild: (j['doneBuild'] as num?)?.toInt(),
        donePrinter: j['donePrinter'] as String?,
        notOut: j['notOut'] == true,
        snoozeDay: j['snoozeDay'] as String?,
        snoozes: (j['snoozes'] as num?)?.toInt() ?? 0,
        snoozedUntil: DateTime.tryParse('${j['snoozedUntil'] ?? ''}'),
      );
}

/// Whether a check should run now, why, and whether «لاحقاً» may be offered.
class PrintCheckDue {
  final PrintCheckReason? reason;
  final bool canSnooze;

  const PrintCheckDue(this.reason, {this.canSnooze = false});
  static const notNow = PrintCheckDue(null);

  bool get due => reason != null;
}

/// The Baghdad calendar day of [now] (Iraq is UTC+3 all year).
String baghdadDay(DateTime now) => Formatters.date(Formatters.baghdad(now));

/// The check policy (see [PrintCheckReason]). Pure, so it is tested without a device.
PrintCheckDue printCheckDue(
  PrintCheckRecord r, {
  required DateTime now,
  required int build,
  required String printerKey,
}) {
  final today = baghdadDay(now);
  final PrintCheckReason? reason = r.doneBuild != build
      ? PrintCheckReason.update
      : r.donePrinter != printerKey
          ? PrintCheckReason.printerChanged
          : r.notOut
              ? PrintCheckReason.notOut
              : r.doneDay != today
                  ? PrintCheckReason.daily
                  : null;
  if (reason == null) return PrintCheckDue.notNow;
  final until = r.snoozedUntil;
  if (until != null && now.isBefore(until)) return PrintCheckDue.notNow;
  final snoozesToday = r.snoozeDay == today ? r.snoozes : 0;
  return PrintCheckDue(reason, canSnooze: snoozesToday < printCheckMaxSnoozes);
}

/// The record after a check finished (whatever its result — a failed check is not repeated the same day unless a
/// cashier says «ما طلع» again or the printer changes).
PrintCheckRecord printCheckDone(PrintCheckRecord r,
        {required DateTime now, required int build, required String printerKey}) =>
    PrintCheckRecord(
      doneDay: baghdadDay(now),
      doneBuild: build,
      donePrinter: printerKey,
      snoozeDay: r.snoozeDay,
      snoozes: r.snoozes,
    );

/// The record after «لاحقاً».
PrintCheckRecord printCheckSnoozed(PrintCheckRecord r, {required DateTime now}) {
  final today = baghdadDay(now);
  return PrintCheckRecord(
    doneDay: r.doneDay,
    doneBuild: r.doneBuild,
    donePrinter: r.donePrinter,
    notOut: r.notOut,
    snoozeDay: today,
    snoozes: (r.snoozeDay == today ? r.snoozes : 0) + 1,
    snoozedUntil: now.add(printCheckSnooze),
  );
}

/// Saved on the device (SharedPreferences).
class PrintCheckStore {
  static const _key = 'print_check_v1';

  static Future<PrintCheckRecord> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return const PrintCheckRecord();
      return PrintCheckRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const PrintCheckRecord();
    }
  }

  static Future<void> save(PrintCheckRecord r) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(r.toJson()));
    } catch (_) {}
  }

  /// A cashier said a receipt did not come out — the next check is due now.
  static Future<void> markNotOut() async {
    final r = await load();
    await save(PrintCheckRecord(
      doneDay: r.doneDay,
      doneBuild: r.doneBuild,
      donePrinter: r.donePrinter,
      notOut: true,
      snoozeDay: r.snoozeDay,
      snoozes: r.snoozes,
    ));
  }

  static int? _build;

  /// This app's build number (the APK versionCode).
  static Future<int> build() async {
    final cached = _build;
    if (cached != null) return cached;
    try {
      return _build = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    } catch (_) {
      return _build = 0;
    }
  }
}

/// The server keeps the first 4,000 characters of a client log's details (`OperationLogHelper`); a longer report would
/// arrive as broken JSON. Room is kept for that limit.
const printCheckReportLimit = 3900;

/// PROD-104: the `PrintCheck` details as JSON within [limit]. A failing check now carries up to five slips, the printer
/// check and the device's state, so when it does not fit, the least useful parts go first: the last receipts sent, the
/// printer's raw status reply, the paired printers, then the whole printer check.
String fitPrintCheckReport(Map<String, Object?> report, {int limit = printCheckReportLimit}) {
  final r = Map<String, Object?>.of(report);
  var json = jsonEncode(r);
  final steps = <void Function()>[
    () => r.remove('recentPrints'),
    () {
      final d = r['doctor'];
      if (d is Map) r['doctor'] = Map<String, Object?>.of(d.cast<String, Object?>())..remove('ask');
    },
    () {
      final d = r['device'];
      if (d is Map) r['device'] = Map<String, Object?>.of(d.cast<String, Object?>())..remove('paired');
    },
    () => r.remove('doctor'),
  ];
  for (final step in steps) {
    if (json.length <= limit) break;
    step();
    json = jsonEncode(r);
  }
  return json;
}
