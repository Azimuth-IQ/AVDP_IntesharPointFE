import 'dart:convert';

import 'package:inteshar/core/printing/printer_target.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-101 (owner, 11 Dec): the ways one printer can be driven. «تمت الطباعة» on a Bluetooth route only means the
/// printer took the bytes (PROD-079), so the daily print check asks the cashier what came out, and when the answer is
/// «nothing» or «random characters» it tries these in turn and keeps the first that worked for this device.
enum PrintVariant {
  /// What the app did before any check: the transport's own route (for the built-in heads, their service first, then
  /// the maker's virtual Bluetooth printer with a fresh link per receipt).
  normal('normal'),

  /// A new Bluetooth link for each receipt: connect → write → wait → close.
  freshLink('fresh-link'),

  /// As [freshLink], sent in smaller pieces with longer pauses — for a printer that drops bytes (garbled receipts).
  slowLink('slow-link'),

  /// The built-in head's virtual Bluetooth printer over one link kept open between receipts.
  steadyLink('steady-link'),

  /// The maker's own print app (text only, no pictures) — the last resort on a built-in head.
  vendorApp('vendor-app');

  const PrintVariant(this.wire);

  /// The name in logs and in the saved preference.
  final String wire;

  static PrintVariant? fromWire(String? s) {
    for (final v in values) {
      if (v.wire == s) return v;
    }
    return null;
  }
}

/// What the cashier saw come out of the test slip.
enum PrintCheckAnswer {
  ok('ok'),
  nothing('nothing'),
  garbled('garbled');

  const PrintCheckAnswer(this.wire);
  final String wire;
}

/// The ways to try after [current] did not print, best first, at most [max].
///
/// * Nothing came out → a different link first (fresh / kept open), then slow.
/// * Random characters → slow first (the printer is losing bytes), then a different link.
/// * The built-in heads reach their printer over the maker's virtual Bluetooth printer, so their link variants need
///   [hasVirtualBt]; the maker's print app needs [vendorApp].
/// * USB, network, BLE and the vendor-intent target have only their own route.
/// * A device already switched to a variant gets [PrintVariant.normal] back as its last option.
List<PrintVariant> alternativeVariants({
  required PrinterTransport transport,
  required PrintVariant current,
  required PrintCheckAnswer answer,
  required bool hasVirtualBt,
  required bool vendorApp,
  int max = 2,
}) {
  final garbled = answer == PrintCheckAnswer.garbled;
  final List<PrintVariant> order;
  switch (transport) {
    case PrinterTransport.centerm:
      order = [
        if (hasVirtualBt && garbled) PrintVariant.slowLink,
        if (hasVirtualBt) PrintVariant.steadyLink,
        if (hasVirtualBt && !garbled) PrintVariant.slowLink,
        if (vendorApp) PrintVariant.vendorApp,
      ];
    case PrinterTransport.sunmi:
      order = [
        if (hasVirtualBt) ...(garbled
            ? [PrintVariant.slowLink, PrintVariant.freshLink]
            : [PrintVariant.freshLink, PrintVariant.slowLink]),
      ];
    case PrinterTransport.spp:
      order = garbled
          ? [PrintVariant.slowLink, PrintVariant.freshLink]
          : [PrintVariant.freshLink, PrintVariant.slowLink];
    case PrinterTransport.usb:
    case PrinterTransport.tcp:
    case PrinterTransport.ble:
    case PrinterTransport.intent:
      order = const [];
  }
  final out = [
    for (final v in order)
      if (v != current) v,
    if (current != PrintVariant.normal) PrintVariant.normal,
  ];
  return out.take(max).toList();
}

/// The variant each printer was switched to by a print check, saved on the device. A printer never checked, or one
/// whose check found its own route worked, prints the [PrintVariant.normal] way.
class PrintVariantStore {
  static const _key = 'print_variant_v1';

  static String keyFor(PrinterTarget t) => '${t.transport.name}:${t.id}';

  static Future<Map<String, String>> _all(SharedPreferences prefs) async {
    try {
      final raw = prefs.getString(_key);
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {
      return {};
    }
  }

  static Future<PrintVariant> read(PrinterTarget t) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return PrintVariant.fromWire((await _all(prefs))[keyFor(t)]) ?? PrintVariant.normal;
    } catch (_) {
      return PrintVariant.normal;
    }
  }

  static Future<void> write(PrinterTarget t, PrintVariant v) async {
    final prefs = await SharedPreferences.getInstance();
    final all = await _all(prefs);
    if (v == PrintVariant.normal) {
      all.remove(keyFor(t));
    } else {
      all[keyFor(t)] = v.wire;
    }
    await prefs.setString(_key, jsonEncode(all));
  }
}
