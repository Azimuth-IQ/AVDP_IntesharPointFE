import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:inteshar/core/printing/transports/spp_printer.dart';

/// PROD-104 (13 Dec): what the print check sends about the device itself. On 12 Dec the same ROVOO printed random
/// symbols at 23:39 and a clear slip at 14:43 the next day, and two ROVOO units of one model behaved differently on
/// Android 12 and 13 — the check could not say whether the battery, the heat, the system build or the print service
/// was the difference.
class PrinterDeviceInfo {
  static const _channel = MethodChannel('inteshar/device_info');

  /// Battery level and charging, battery temperature, the system build and the installed print services' versions.
  /// Empty off Android or when the call fails — the check never waits on it for long.
  static Future<Map<String, Object?>> read() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const {};
    try {
      final r = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('printerContext')
          .timeout(const Duration(seconds: 3));
      return {for (final e in (r ?? const {}).entries) '${e.key}': e.value};
    } catch (_) {
      return const {};
    }
  }
}

/// Names that belong to a printer (or a terminal's built-in head shown as one).
final _printerish = RegExp(
  r'print|pos|mtp|ipos|inner|zcs|xp-|rpp|thermal|receipt|bt-?p|58|80mm',
  caseSensitive: false,
);

/// PROD-104: the paired Bluetooth devices, for the check report. A terminal on Android 13 never showed its virtual
/// printer to the app, and nobody could see what IS paired there. A shop's paired list also holds the cashier's
/// headphones, car and phones — those are counted, never named.
Map<String, Object?> pairedSummary(List<SppDevice> bonded) {
  final printers = [
    for (final d in bonded)
      if (d.isPrinterClass || _printerish.hasMatch(d.name)) '${d.name} ${d.address} ${d.type}',
  ];
  return {
    'printers': printers,
    'others': bonded.length - printers.length,
  };
}
