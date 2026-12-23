import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/auto_connect.dart';
import 'package:inteshar/core/printing/printer_target.dart';

/// PROD-153 (22 Dec 2026, two videos from a ROVOO): the shop picked «VirtualBT» (00:00:00:00:00:01) in the printer
/// screen because the built-in head did not print for it, and the sale printed; after every restart the app went back
/// to the built-in head and the print check came back. The owner: «راح اخلي اخير طابعة مستخدمة تكون هية
/// الافتراضية» — the printer the operator picked last is the one the app starts on.
void main() {
  const virtualBt =
      PrinterTarget(transport: PrinterTransport.spp, id: '00:00:00:00:00:01', name: 'VirtualBT');
  const xprinter = PrinterTarget(transport: PrinterTransport.spp, id: 'AA:11', name: 'XP-58');
  const lanPrinter =
      PrinterTarget(transport: PrinterTransport.tcp, id: '192.168.1.50:9100', name: 'LAN');

  AutoConnectDecision decide({
    bool sunmi = false,
    bool centerm = false,
    bool intent = false,
    PrinterTarget? remembered,
    bool chosen = false,
    List<PrinterTarget> available = const [],
    List<PrinterTarget> candidates = const [],
  }) =>
      decideAutoConnect(
        sunmiAvailable: sunmi,
        centermAvailable: centerm,
        intentAvailable: intent,
        remembered: remembered,
        rememberedChosen: chosen,
        available: available,
        candidates: candidates,
      );

  test('ROVOO: the printer the shop picked wins over the built-in head after a restart', () {
    final d = decide(centerm: true, intent: true, remembered: virtualBt, chosen: true, available: const [virtualBt]);
    expect(d.action, AutoConnectAction.connect);
    expect(d.target, virtualBt, reason: 'before PROD-153 the built-in head won at every start');
    expect(d.reason, AutoConnectReason.chosen);
  });

  test('Sunmi: a printer the shop picked wins there too', () {
    final d = decide(sunmi: true, remembered: xprinter, chosen: true, available: const [xprinter]);
    expect(d.target, xprinter);
    expect(d.reason, AutoConnectReason.chosen);
  });

  test('a picked network printer is tried first (nothing can list it), the head stays the fallback', () {
    final d = decide(centerm: true, remembered: lanPrinter, chosen: true);
    expect(d.target, lanPrinter);
  });

  test('a printer the app adopted by itself does not outrank the head — a MTHD-M1 keeps its head', () {
    final d = decide(centerm: true, remembered: virtualBt, available: const [virtualBt]);
    expect(d.target, PrinterTarget.centermInner);
    expect(d.reason, AutoConnectReason.centermBuiltIn);
  });

  test('a picked printer that was unpaired since falls back to the built-in head', () {
    final d = decide(centerm: true, remembered: virtualBt, chosen: true);
    expect(d.target, PrinterTarget.centermInner);
    expect(d.reason, AutoConnectReason.centermBuiltIn);
  });

  test('nothing picked: the Sunmi keeps its built-in printer, as before', () {
    final d = decide(sunmi: true, available: const [xprinter], candidates: const [xprinter]);
    expect(d.target, PrinterTarget.sunmiInner);
    expect(d.reason, AutoConnectReason.sunmiBuiltIn);
  });

  test('picking the built-in head itself keeps the head', () {
    final d = decide(centerm: true, remembered: PrinterTarget.centermInner, chosen: true);
    expect(d.target, PrinterTarget.centermInner);
  });
}
