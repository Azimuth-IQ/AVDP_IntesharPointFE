import 'package:flutter/services.dart';

/// UX-49: what to tell the operator when a receipt did not print.
///
/// Printing failures are NOT API failures: every transport throws a plain
/// `Exception`/`PlatformException` (`printer_service.dart`, the Kotlin channels
/// in `android/.../*PrinterChannel.kt`), so the app-wide `friendlyError` — which
/// keys off `ApiException.statusCode` — cannot recognise any of them and falls
/// through to its "no API error" branch, `errNetwork`
/// ("مشكلة في الاتصال — تحقق من الشبكة"). That sent an operator whose printer is
/// out of paper to check the WiFi, with a sold, unprinted code on screen.
///
/// The strings are bilingual literals rather than ARB entries on purpose: this
/// vocabulary is printer-hardware specific and lives with the transports it
/// describes.
///
/// Matching is on the native error CODE first (`PlatformException.code`, set by
/// our own Kotlin channels) and only then on message keywords, because vendor
/// SDK messages are free-form English coming off the device.
/// PROD-100 (11 Dec, «اسواق قتيبة»): the built-in head is reached over the maker's virtual Bluetooth printer, and
/// Bluetooth is off ([off]) or «Nearby devices» is not allowed — the one cause the cashier can fix in a second.
class PrinterBluetoothOff implements Exception {
  final bool off;
  const PrinterBluetoothOff({required this.off});

  @override
  String toString() => off
      ? 'Bluetooth is off — the built-in printer is reached over Bluetooth'
      : 'Bluetooth (Nearby devices) is not allowed — the built-in printer is reached over Bluetooth';
}

/// PROD-163: a print, a connection or a search failed because Bluetooth is off, in the words of our own channel or of the
/// Bluetooth package. Android gives it no code of its own.
bool saysBluetoothIsOff(Object? e) =>
    e is PrinterBluetoothOff ? e.off : _has(_text(e).toLowerCase(), ['bluetooth is off', 'bluetooth must be turned on']);

/// PROD-163: why the search for a nearby printer did not start.
String printerSearchErrorMessage(Object? e, {required bool ar}) {
  final raw = _text(e).toLowerCase();
  if (_has(raw, ['permission'])) {
    return ar
        ? 'التطبيق غير مسموح له بالبحث عن الأجهزة المجاورة. اسمح له ثم جرّب مرة ثانية.'
        : 'Inteshar Point is not allowed to look for nearby devices. Allow it, then try again.';
  }
  if (_has(raw, ['location services'])) {
    return ar
        ? 'شغّل «الموقع» في الجهاز ثم جرّب مرة ثانية. أندرويد يحتاجه للبحث عن أجهزة البلوتوث.'
        : 'Turn on «Location» on this device, then try again. Android needs it to look for Bluetooth devices.';
  }
  return ar ? 'تعذّر البحث عن الطابعة. جرّب مرة ثانية.' : 'The search for a printer failed. Try again.';
}

String printerErrorMessage(Object? e, {required bool ar}) {
  if (e is PrinterBluetoothOff) {
    return e.off
        ? (ar
            ? 'البلوتوث مطفي — شغّله من إعدادات الجهاز، الطابعة الداخلية تشتغل عن طريقه. بعدين أعد الطباعة.'
            : 'Bluetooth is off — switch it on in the device settings (the built-in printer works through it), then reprint.')
        : (ar
            ? 'اسمح للتطبيق بـ«الأجهزة القريبة» من إعدادات الطابعة — الطابعة الداخلية تشتغل عن طريقها. بعدين أعد الطباعة.'
            : 'Allow «Nearby devices» for the app in printer setup (the built-in printer works through it), then reprint.');
  }
  // PROD-163: the shop's own Bluetooth printer. About 20 shops in three days read «the connection was lost, check that the
  // printer is on» instead.
  if (saysBluetoothIsOff(e)) {
    return ar
        ? 'البلوتوث مطفي — شغّله من إعدادات الجهاز. بعدين أعد الطباعة.'
        : 'Bluetooth is off — switch it on in the device settings, then reprint.';
  }
  final code = e is PlatformException ? e.code.toUpperCase() : '';
  final raw = _text(e).toLowerCase();

  // ── Consumables and hardware state — the most common real causes ───────────
  if (_has(raw, ['no paper', 'out of paper', 'paper end', 'paperend', 'lack of paper', 'paper is out'])) {
    return ar
        ? 'لا يوجد ورق في الطابعة — ضع لفة ورق جديدة ثم أعد الطباعة.'
        : 'The printer is out of paper — load a new roll, then reprint.';
  }
  if (_has(raw, ['cover', 'lid open', 'door open'])) {
    return ar
        ? 'غطاء الطابعة مفتوح — أغلقه ثم أعد الطباعة.'
        : "The printer's cover is open — close it, then reprint.";
  }
  if (_has(raw, ['overheat', 'temperature', 'too hot', 'thermal head'])) {
    return ar
        ? 'الطابعة ساخنة — انتظر نصف دقيقة ثم أعد الطباعة.'
        : 'The printer is overheated — wait about half a minute, then reprint.';
  }
  if (_has(raw, ['battery', 'voltage', 'power low', 'low power'])) {
    return ar
        ? 'بطارية الجهاز منخفضة للطباعة — وصّل الشاحن ثم أعد الطباعة.'
        : 'Battery is too low to print — plug in the charger, then reprint.';
  }
  if (_has(raw, ['busy', 'printing in progress'])) {
    return ar
        ? 'الطابعة مشغولة بطباعة أخرى — انتظر لحظة ثم أعد الطباعة.'
        : 'The printer is busy with another job — wait a moment, then reprint.';
  }

  // ── Nothing to print to ───────────────────────────────────────────────────
  if (code == 'NO_SERVICE' ||
      code == 'NOT_FOUND' ||
      _has(raw, [
        'no printer connected',
        'not bound',
        'not available',
        'not installed',
        'no answer from',
        'not attached',
        'permission',
      ])) {
    return ar
        ? 'لا توجد طابعة متصلة — افتح إعدادات الطابعة واربطها ثم أعد الطباعة.'
        : 'No printer is connected — open printer setup, connect it, then reprint.';
  }

  // ── The link to the printer dropped mid-job ───────────────────────────────
  if (code == 'SPP_FAIL' ||
      code == 'USB_FAIL' ||
      _has(raw, [
        'socket',
        'broken pipe',
        'closed',
        'disconnect',
        'timed out',
        'timeout',
        'read failed',
        'write failed',
        'connection reset',
        'gatt',
      ])) {
    return ar
        ? 'انقطع الاتصال بالطابعة — تأكد أنها مشغّلة وقريبة، ثم أعد الطباعة.'
        : 'Lost the connection to the printer — make sure it is switched on and nearby, then reprint.';
  }

  // ── This terminal cannot render this receipt ──────────────────────────────
  if (code == 'UNSUPPORTED' ||
      e is UnsupportedError ||
      _has(raw, ['cannot print a graphical receipt', 'android-only', 'needs a tcp socket'])) {
    return ar
        ? 'هذه الطابعة لا تدعم طباعة هذا الإيصال — اختر طابعة أخرى من الإعدادات.'
        : 'This printer cannot print this receipt — pick another printer in setup.';
  }
  if (e is StateError || _has(raw, ['rasteriz', 'decode'])) {
    return ar
        ? 'تعذّر تجهيز الإيصال للطباعة — أعد الطباعة.'
        : 'The receipt could not be prepared for printing — try again.';
  }

  // Deliberately NOT a network message: the printer is the thing that failed.
  return ar
      ? 'تعذّرت الطباعة — تحقق من الطابعة (ورق، تشغيل، اتصال) ثم أعد الطباعة.'
      : 'Printing failed — check the printer (paper, power, connection), then reprint.';
}

String _text(Object? e) {
  if (e is PlatformException) return '${e.code} ${e.message ?? ''} ${e.details ?? ''}';
  return e?.toString() ?? '';
}

bool _has(String haystack, List<String> needles) =>
    needles.any(haystack.contains);
