import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/utils/hand_off.dart';
import 'package:inteshar/core/printing/auto_connect.dart';
import 'package:inteshar/core/printing/centerm_printer.dart';
import 'package:inteshar/core/printing/printer_device_info.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/print_variant.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/printing/rovo_printer.dart';
import 'package:inteshar/core/printing/sunmi_printer.dart';
import 'package:inteshar/core/printing/transports/network_printer.dart';
import 'package:inteshar/core/printing/transports/spp_printer.dart';
import 'package:inteshar/core/printing/transports/usb_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything this terminal can print to, right now, without scanning.
///
/// A BLE scan is deliberately NOT part of this: it takes eight seconds and is
/// something the operator asks for, not something the POS does on launch.
class PrinterInventory {
  final bool sunmiAvailable;
  final bool centermAvailable;
  final bool intentAvailable;
  final List<SppDevice> bondedClassic;
  final List<UsbPrinterDevice> usbDevices;
  final PrinterTarget? remembered;

  /// PROD-153: [remembered] was the operator's own pick, so it outranks a built-in head at start-up.
  final bool rememberedChosen;

  /// Whether [bondedClassic] could be read at all — when it is not
  /// [BluetoothAccess.ready], an empty list means "can't look", not "none" (B-150).
  final BluetoothAccess bluetooth;

  const PrinterInventory({
    this.sunmiAvailable = false,
    this.centermAvailable = false,
    this.intentAvailable = false,
    this.bondedClassic = const [],
    this.usbDevices = const [],
    this.remembered,
    this.rememberedChosen = false,
    this.bluetooth = BluetoothAccess.ready,
  });

  /// Something here prints without Bluetooth: a built-in AIDL head, a USB printer
  /// we may already write to, or a remembered USB/network printer. The vendor
  /// intent does not count — it is the lossy last resort a real head should beat.
  bool get hasNonBluetoothPrinter {
    final r = remembered;
    return sunmiAvailable ||
        centermAvailable ||
        usbDevices.any((d) => d.isPrinterClass && d.hasPermission) ||
        (r != null &&
            (r.transport == PrinterTransport.usb || r.transport == PrinterTransport.tcp));
  }

  /// A bonded Classic device that plausibly IS a printer. Class first (when the
  /// unit bothers to declare one), name heuristic second — most cheap ESC/POS
  /// printers declare nothing useful.
  static bool isLikelyPrinter(SppDevice d) {
    // A loopback that accepts bytes and prints nothing must never be adopted —
    // it would false-confirm every sale. See isVirtualLoopbackName.
    if (isVirtualLoopbackName(d.name)) return false;
    return d.isPrinterClass || looksLikePrinterName(d.name);
  }

  /// Everything enumerable — used only to tell whether a *remembered* device is
  /// still paired/plugged in. Never used to pick a printer.
  List<PrinterTarget> get all => [
    ...bondedClassic.map((d) => d.toTarget()),
    ...usbDevices.map((d) => d.toTarget()),
  ];

  /// The subset eligible for automatic selection.
  ///
  /// USB entries need a granted permission: a device we cannot write to without
  /// throwing a system dialog is not something to adopt behind the operator's
  /// back on the sale screen.
  List<PrinterTarget> get candidates => [
    ...bondedClassic.where(isLikelyPrinter).map((d) => d.toTarget()),
    ...usbDevices
        .where((d) => d.isPrinterClass && d.hasPermission)
        .map((d) => d.toTarget()),
  ];
}

/// The app's single printer connection.
///
/// CR-06: one ESC/POS byte stream, many transports. [send] is the only place
/// that knows how bytes reach paper, so callers build a [PrintJob] and stop
/// caring what brand of terminal they are on.
class PrinterService extends Notifier<PrinterState> {
  BluetoothDevice? _bleDevice;
  BluetoothCharacteristic? _writeChar;
  PrinterTarget? _target;

  static const _prefTarget = 'last_printer_target';
  /// PROD-153: whether [_prefTarget] was picked by the operator (the printer screen) — only then does it outrank a
  /// built-in head at start-up. A printer auto-connect adopted by itself leaves it false.
  static const _prefChosen = 'last_printer_chosen';
  // Pre-CR-06 keys: a bare BLE MAC + name. Still read (so an existing shop keeps
  // its printer across the upgrade) and still written for the MAC prefill.
  static const _prefLegacyId = 'last_printer_id';
  static const _prefLegacyName = 'last_printer_name';
  static const _prefAskedBluetooth = 'printer_bluetooth_asked_at_start';

  @override
  PrinterState build() {
    // Fire-and-forget: the POS must render immediately, and every failure path
    // inside just leaves the state disconnected.
    autoConnect();
    return const PrinterState();
  }

  PrinterTarget? get target => _target;

  bool get isConnected =>
      _target != null && state.status == PrinterStatus.connected;

  /// How long a re-probe may take before it is called a failure. A probe runs
  /// while an operator is looking at a voucher sheet, so it must resolve in
  /// about the time it takes to read the price — not in an RFCOMM timeout.
  static const _probeTimeout = Duration(seconds: 4);

  /// One probe at a time. Two in flight would fight over the same socket.
  bool _probing = false;

  /// True while [send] is pushing a receipt. A probe must never touch a
  /// transport mid-receipt — re-opening an RFCOMM socket under a half-written
  /// voucher would cut the customer's code in two.
  bool _sending = false;

  /// True when the active transport re-renders our content instead of printing
  /// our bytes (the vendor intent path). The UI must say so.
  bool get isApproximate => _target?.isApproximate ?? false;

  // ---------------------------------------------------------------- discovery

  /// What is attached right now. Cheap enough to call on every picker open.
  Future<PrinterInventory> discover() async {
    final sunmi = await _safeBool(SunmiPrinter.isAvailable);
    final centerm = await _safeBool(CentermPrinter.isAvailable);
    final intent = await _safeBool(RovoPrinter.isAvailable);
    final bluetooth = await SppPrinter.access();
    final classic = [...await SppPrinter.bondedDevices()]; // off Android the list is fixed and can't be sorted (PROD-168)
    final usb = await UsbPrinter.list();
    classic.sort((a, b) {
      final ap = PrinterInventory.isLikelyPrinter(a) ? 0 : 1;
      final bp = PrinterInventory.isLikelyPrinter(b) ? 0 : 1;
      if (ap != bp) return ap - bp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return PrinterInventory(
      sunmiAvailable: sunmi,
      centermAvailable: centerm,
      intentAvailable: intent,
      bondedClassic: classic,
      usbDevices: usb,
      remembered: await rememberedTarget(),
      rememberedChosen: await rememberedIsChosen(),
      bluetooth: bluetooth,
    );
  }

  /// Shows Android's "Nearby devices" prompt — the operator asked to find the
  /// printer, so this is the moment (B-150). True when the grant is now held.
  Future<bool> allowBluetooth() => SppPrinter.requestAccess();

  static Future<bool> _safeBool(Future<bool> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------- auto-connect

  /// Pick and adopt a printer at POS start. See [decideAutoConnect] for the
  /// policy; the short version is *Sunmi → remembered → one obvious candidate →
  /// otherwise ask*.
  Future<void> autoConnect() async {
    if (!printingSupported) return; // PROD-168: the website and an iPhone have no printer to look for
    try {
      var inv = await discover();
      // Detection is slow enough that an impatient operator can open the picker
      // and connect while it runs. Their choice wins — never reset it.
      if (_target != null) return;

      // B-150: a printer behind Bluetooth — a paired one, or a head like the
      // Topwise T6's — is invisible until the app holds "Nearby devices", and
      // nothing used to ask for it. When nothing else here will print, ask: once
      // per install, at POS start, before the first customer. Unlike USB the
      // grant persists, so this is one prompt, not one per shift. A refusal is
      // not re-asked here; the printer screen says why and offers the way back.
      if (inv.bluetooth == BluetoothAccess.askable &&
          !inv.hasNonBluetoothPrinter &&
          await _firstBluetoothAsk()) {
        if (await SppPrinter.requestAccess()) {
          inv = await discover();
          if (_target != null) return;
        }
      }

      // A printer can be paired but switched off. Each failure is retired and
      // the decision retaken, so a dead remembered device falls through to the
      // one candidate present, and a dead candidate still falls through to the
      // vendor print app rather than leaving the counter with nothing.
      final failed = <PrinterTarget>{};
      for (var attempt = 0; attempt < 4; attempt++) {
        final remembered = inv.remembered;
        final decision = decideAutoConnect(
          sunmiAvailable: inv.sunmiAvailable && !failed.contains(PrinterTarget.sunmiInner),
          centermAvailable:
              inv.centermAvailable && !failed.contains(PrinterTarget.centermInner),
          intentAvailable:
              inv.intentAvailable && !failed.contains(PrinterTarget.vendorIntent),
          remembered: (remembered == null || failed.contains(remembered))
              ? null
              : remembered,
          rememberedChosen: inv.rememberedChosen,
          available: inv.all,
          candidates: inv.candidates.where((c) => !failed.contains(c)).toList(),
        );

        if (decision.action == AutoConnectAction.connect) {
          if (await _adopt(decision)) return;
          failed.add(decision.target!);
          continue;
        }

        if (_target != null) return;
        if (decision.action == AutoConnectAction.ask) {
          // More than one plausible printer. Printing a paid voucher to the
          // wrong one is worse than one tap of setup, so stop here and let the
          // operator choose in the picker.
          state = PrinterState(
            status: PrinterStatus.needsChoice,
            candidates: decision.candidates,
          );
        } else {
          state = const PrinterState();
        }
        return;
      }
    } catch (_) {
      // Detection must never take the POS down with it.
    }
  }

  /// Acts on a [AutoConnectAction.connect] decision. Returns false (leaving the
  /// state disconnected rather than in an alarming error) if it did not connect.
  Future<bool> _adopt(AutoConnectDecision decision) async {
    if (decision.action != AutoConnectAction.connect) return false;
    if (_target != null) return true;
    try {
      await use(
        decision.target!,
        interactive: false,
        // Only a printer we picked ourselves is worth persisting. Persisting the
        // vendor-intent fallback would pin the shop to the lossy path forever,
        // even after they pair a real printer — rule 2 would beat rule 3.
        remember: decision.reason == AutoConnectReason.soleCandidate,
      );
      return true;
    } catch (_) {
      state = const PrinterState();
      return false;
    }
  }

  // -------------------------------------------------------------- connecting

  /// Adopt [target], connecting its transport as needed.
  ///
  /// [interactive] gates anything that can put a system dialog on screen (the
  /// USB permission prompt) — false during auto-connect.
  Future<void> use(
    PrinterTarget target, {
    bool interactive = true,
    bool remember = true,
  }) async {
    state = PrinterState(
      status: PrinterStatus.connecting,
      deviceName: target.label,
      target: target,
    );
    try {
      switch (target.transport) {
        case PrinterTransport.sunmi:
          if (!await SunmiPrinter.isAvailable()) {
            throw Exception('Sunmi printer service not available');
          }
        case PrinterTransport.centerm:
          if (!await CentermPrinter.isAvailable()) {
            throw Exception('Centerm printer service not available');
          }
        case PrinterTransport.spp:
          await SppPrinter.connect(target.id);
        case PrinterTransport.usb:
          var granted = await UsbPrinter.hasPermission(target.id);
          if (!granted && interactive) {
            granted = await UsbPrinter.requestPermission(target.id);
          }
          if (!granted) throw Exception('USB permission not granted');
        case PrinterTransport.tcp:
          if (!await NetworkPrinter.probe(target.host, target.port)) {
            throw Exception('No answer from ${target.host}:${target.port}');
          }
        case PrinterTransport.ble:
          await _connectBle(BluetoothDevice.fromId(target.id));
        case PrinterTransport.intent:
          if (!await RovoPrinter.isAvailable()) {
            throw Exception('Vendor print service not installed');
          }
      }
      _target = target;
      // PROD-153: [interactive] is the operator's own pick in the printer screen; auto-connect passes false.
      if (remember) await _remember(target, chosen: interactive);
      state = PrinterState(
        status: PrinterStatus.connected,
        deviceName: target.label,
        target: target,
      );
    } catch (e) {
      _target = null;
      state = const PrinterState(status: PrinterStatus.error);
      rethrow;
    }
  }

  /// Connect to a BLE peripheral picked out of a scan.
  Future<void> connectBle(BluetoothDevice device, {String? name}) async {
    final label = (name ?? device.platformName).trim();
    await use(
      PrinterTarget(
        transport: PrinterTransport.ble,
        id: device.remoteId.str,
        name: label.isNotEmpty ? label : device.remoteId.str,
      ),
    );
  }

  /// GATT connect + writable-characteristic discovery. Unchanged from the
  /// pre-CR-06 Bluetooth path.
  Future<void> _connectBle(BluetoothDevice device) async {
    // Ensure any in-progress scan is fully stopped before opening a GATT
    // connection.  On Android the BLE scanner and GATT stack share internal
    // resources; connecting while a scan is still tearing down causes the
    // infamous GATT error 133 (ANDROID_SPECIFIC_ERROR).
    await FlutterBluePlus.stopScan();
    await Future.delayed(const Duration(milliseconds: 500));
    try {
      // mtu: null disables the automatic MTU negotiation that flutter_blue_plus
      // performs right after connect().  Many cheap ESC/POS printers have
      // minimal BLE stacks that crash when hit with an immediate MTU request,
      // causing a GATT 133 disconnect.  We use the safe default (23 bytes) and
      // rely on our own chunking in send() instead.
      await device.connect(timeout: const Duration(seconds: 10), mtu: null);
      _bleDevice = device;
      _writeChar = null;

      final services = await device.discoverServices();
      for (final s in services) {
        final svcUuid = s.serviceUuid.str.toLowerCase();
        // Skip standard BLE GATT services. flutter_blue_plus returns short UUIDs
        // (e.g. "1800") rather than the canonical full form, so we check both:
        //   - Short form: 1800 (Generic Access), 1801 (Generic Attribute)
        //   - Long form:  0000xxxx-0000-1000-8000-00805f9b34fb
        const skipServices = {'1800', '1801'};
        final isStandardShort = skipServices.contains(svcUuid);
        final isStandardLong =
            svcUuid.startsWith('0000') &&
            svcUuid.endsWith('-0000-1000-8000-00805f9b34fb');
        if (isStandardShort || isStandardLong) continue;
        for (final c in s.characteristics) {
          if (c.properties.write || c.properties.writeWithoutResponse) {
            _writeChar = c;
            break;
          }
        }
        if (_writeChar != null) break;
      }
      if (_writeChar == null) {
        throw Exception('No writable characteristic — this is not a printer');
      }
      debugPrint('[BT] writeChar=${_writeChar?.characteristicUuid.str}');
    } catch (e) {
      _bleDevice = null;
      _writeChar = null;
      try {
        await device.disconnect();
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final t = _target;
    if (t?.transport == PrinterTransport.spp) await SppPrinter.disconnect();
    try {
      await _bleDevice?.disconnect();
    } catch (_) {}
    _bleDevice = null;
    _writeChar = null;
    _target = null;
    state = const PrinterState(status: PrinterStatus.idle);
  }

  // ------------------------------------------------------------------ probing

  /// Re-check that the adopted printer is still actually there.
  ///
  /// UX-55: [use] validates a transport **once**, at adoption, and until now
  /// nothing ever re-checked it. A printer switched off, unplugged, out of paper
  /// on the shelf or carried out of range kept a green "connected" chip and an
  /// enabled Print button — and, worse, silenced the pre-sale "no printer
  /// connected" warning, which is the app's one chance to set expectations
  /// BEFORE an irreversible tap. The failure then surfaced only after the code
  /// had been burned.
  ///
  /// The contract, in order of importance:
  ///
  /// * **It never writes bytes.** Not a status query, not an `ESC @`, nothing
  ///   that could reach the head. A probe that prints — or that a loopback
  ///   "printer" answers happily — is worse than no probe at all.
  /// * **It never blocks a sale.** Callers fire it and forget; it self-limits
  ///   with [_probeTimeout] and it does not gate any button.
  /// * **It never adopts, drops or swaps a target.** The only thing it changes
  ///   is whether the state reads [PrinterStatus.connected] or
  ///   [PrinterStatus.unreachable] — the operator's choice of printer survives
  ///   a failed probe, because a probe can be wrong and a sold code must never
  ///   be trapped behind our guess.
  ///
  /// Returns true when the printer answered.
  Future<bool> verifyConnection() async {
    final t = _target;
    if (t == null) return false;
    // A connect is in flight; it will publish its own verdict in a moment.
    if (state.status == PrinterStatus.connecting) return false;
    // A receipt is on the wire. That IS the live proof of reachability, and
    // interrupting it is the one thing this must never do.
    if (_sending) return true;
    if (_probing) return state.status == PrinterStatus.connected;
    _probing = true;
    try {
      final ok =
          await _probe(t).timeout(_probeTimeout, onTimeout: () => false);
      // The operator may have picked a different printer while we were asking.
      if (_target != t) return ok;
      if (ok) {
        if (state.status != PrinterStatus.connected) {
          state = PrinterState(
            status: PrinterStatus.connected,
            deviceName: t.label,
            target: t,
          );
        }
      } else if (state.status != PrinterStatus.unreachable) {
        state = PrinterState(
          status: PrinterStatus.unreachable,
          deviceName: t.label,
          target: t,
        );
      }
      return ok;
    } finally {
      _probing = false;
    }
  }

  /// The per-transport reachability question, asked without printing anything.
  ///
  /// Each case is the cheapest check that can distinguish "the printer is there"
  /// from "the printer is gone", using only what the transport already exposes:
  /// no new native surface, and no byte ever reaches a print head.
  Future<bool> _probe(PrinterTarget t) async {
    try {
      switch (t.transport) {
        // The built-in heads answer through their vendor service binder. A dead
        // binder means the head is genuinely unusable; a live one cannot tell us
        // about paper, which only the print itself will.
        case PrinterTransport.sunmi:
          return await SunmiPrinter.isAvailable();
        case PrinterTransport.centerm:
          return await CentermPrinter.isAvailable();
        case PrinterTransport.intent:
          return await RovoPrinter.isAvailable();

        // The native side reuses a live RFCOMM socket and only re-opens a dead
        // one, so this is a socket check, not a print. A powered-off or
        // out-of-range printer fails the re-open and throws — which is exactly
        // the answer we came for.
        case PrinterTransport.spp:
          await SppPrinter.connect(t.id);
          return true;

        // Unplugged devices vanish from the list; a revoked permission means the
        // next write would fail on a system dialog we refuse to raise mid-sale.
        case PrinterTransport.usb:
          final attached = await UsbPrinter.list();
          if (!attached.any((d) => d.id == t.id)) return false;
          return await UsbPrinter.hasPermission(t.id);

        // Opens and immediately destroys a socket — the same check [use] runs
        // when adopting a network printer.
        case PrinterTransport.tcp:
          return await NetworkPrinter.probe(t.host, t.port);

        // GATT tells us whether the link is still up. Losing the write
        // characteristic means the connection was torn down under us.
        case PrinterTransport.ble:
          final d = _bleDevice;
          if (d == null || _writeChar == null) return false;
          return d.isConnected;
      }
    } catch (_) {
      // Any refusal, timeout or missing plugin reads as "not reachable". This is
      // deliberately not an error state: the printer is still SELECTED.
      return false;
    }
  }

  // ------------------------------------------------------------------ sending

  /// Send one receipt. The transport decides HOW; [PrintJob.bytes] decides WHAT,
  /// identically everywhere except the vendor-intent path (see [isApproximate]). PROD-124: the same pixels reach a
  /// built-in print service as one picture ([PrintJob.serviceBytes]) and a printer on a link in strips.
  ///
  /// PROD-101: a printer a print check switched to another way of printing ([PrintVariantStore]) prints that way.
  Future<void> send(PrintJob job) => _send(job, null);

  /// PROD-101: one receipt through [variant] — the daily print check's attempts. Saves nothing.
  Future<void> sendVia(PrintJob job, PrintVariant variant) => _send(job, variant);

  /// PROD-101: the way [target] prints now ([PrintVariant.normal] unless a print check switched it).
  Future<PrintVariant> variantFor(PrinterTarget target) => PrintVariantStore.read(target);

  /// PROD-101: make [target] print the [variant] way from now on (a print check found it works).
  Future<void> keepVariant(PrinterTarget target, PrintVariant variant) =>
      PrintVariantStore.write(target, variant);

  /// PROD-101: what the print check can try on this device — whether a maker's virtual Bluetooth printer is reachable
  /// and whether the maker's print app is installed.
  Future<({bool virtualBt, bool vendorApp})> alternativesAvailable() async => (
        virtualBt: await _findVirtualBt() != null,
        vendorApp: await _safeBool(RovoPrinter.isAvailable),
      );

  Future<void> _send(PrintJob job, PrintVariant? forced) async {
    final t = _target;
    if (t == null) throw Exception('No printer connected');
    // Marks the transport busy so [verifyConnection] stays off it (UX-55).
    _sending = true;
    _route = t.transport.name;
    _routeAddress = t.transport == PrinterTransport.spp ? t.id : null;
    _paper = null;
    final clock = Stopwatch()..start();
    try {
      final variant = forced ?? await PrintVariantStore.read(t);
      if (variant != PrintVariant.normal) {
        await _sendVariant(t, job, variant);
      } else {
        await _sendOwnRoute(t, job);
      }
      _reportRouteOnce(t);
      // A receipt that reached the printer is the strongest possible proof of
      // reachability — stronger than any probe — so a state left amber by an
      // earlier failed probe corrects itself here.
      _keepTrace(t, job, clock, null);
      if (_target == t && state.status == PrinterStatus.unreachable) {
        state = PrinterState(
          status: PrinterStatus.connected,
          deviceName: t.label,
          target: t,
        );
      }
    } catch (e) {
      _keepTrace(t, job, clock, e);
      // PROD-079: a print failure used to stay on the device, so a shop's "the printer doesn't work" could not be
      // answered from the logs. Every failure now reaches the server log with its transport and exact reason.
      unawaited(ClientLogReporter.report(
        message: 'Print failed on ${t.transport.name}: $e',
        errorType: 'PrintFailed',
        action: 'print:${t.transport.name}',
      ));
      rethrow;
    } finally {
      _sending = false;
    }
  }

  /// The transport's own route — what every printer did before PROD-101's variants.
  Future<void> _sendOwnRoute(PrinterTarget t, PrintJob job) async {
    switch (t.transport) {
      case PrinterTransport.sunmi:
        await _sendSunmi(job);
      case PrinterTransport.centerm:
        await _sendBuiltIn(job);
      case PrinterTransport.spp:
        await SppPrinter.write(t.id, job.bytes);
        _route = 'bluetooth';
      case PrinterTransport.usb:
        await UsbPrinter.write(t.id, job.bytes);
      case PrinterTransport.tcp:
        await NetworkPrinter.send(t.host, t.port, job.bytes);
      case PrinterTransport.ble:
        await _bleWrite(job.bytes);
      case PrinterTransport.intent:
        if (!job.hasText) {
          throw Exception('This printer cannot print a graphical receipt');
        }
        // PROD-033: the vendor app takes the screen; coming back must not ask for the PIN.
        HandOff.mark();
        await RovoPrinter.printText(job.text);
    }
  }

  /// PROD-101: one receipt the [variant] way (see [PrintVariant]). The link variants go to the printer itself for a
  /// Bluetooth printer, or to the maker's virtual Bluetooth printer for a built-in head.
  Future<void> _sendVariant(PrinterTarget t, PrintJob job, PrintVariant variant) async {
    _route = variant.wire;
    if (variant == PrintVariant.vendorApp) {
      if (!job.hasText) throw Exception('This printer cannot print a graphical receipt');
      HandOff.mark();
      await RovoPrinter.printText(job.text);
      return;
    }
    if (t.transport == PrinterTransport.ble) {
      // PROD-104: a Bluetooth LE printer has one way of its own besides the normal one — slower.
      await _bleWrite(job.bytes, slow: variant == PrintVariant.slowLink);
      return;
    }
    final address = t.transport == PrinterTransport.spp ? t.id : (await _findVirtualBt())?.address;
    if (address == null) throw await _virtualBtMissing(Exception('No virtual Bluetooth printer on this terminal'));
    _routeAddress = address;
    switch (variant) {
      case PrintVariant.freshLink:
        _paper = await SppPrinter.writeOnce(address, job.bytes);
      case PrintVariant.slowLink:
        _paper = await SppPrinter.writeOnce(address, job.bytes, slow: true);
      case PrintVariant.steadyLink:
        await SppPrinter.write(address, job.bytes);
      case PrintVariant.normal:
      case PrintVariant.vendorApp:
        break; // handled above / by the caller
    }
  }

  /// PROD-100 («اسواق قتيبة», 11 Dec): a built-in head that prints through the maker's virtual Bluetooth printer
  /// cannot be reached with Bluetooth off or «Nearby devices» refused — the cashier got a general failure. Say which.
  Future<Object> _virtualBtMissing(Object otherwise) async {
    final access = await SppPrinter.access();
    if (access == BluetoothAccess.off) return const PrinterBluetoothOff(off: true);
    if (access == BluetoothAccess.askable || access == BluetoothAccess.blocked) {
      return const PrinterBluetoothOff(off: false);
    }
    return otherwise;
  }

  /// PROD-100: every way of printing is reported once per session with its printer — before, only the built-in
  /// fallbacks were, so a phone's Bluetooth printer or a Z91 left no trace of how it printed.
  void _reportRouteOnce(PrinterTarget t) {
    final route = _route ?? t.transport.name;
    if (_reportedRoutes.contains(route) || !_reportedRoutes.add('ok:$route')) return;
    unawaited(ClientLogReporter.report(
      level: 'INFO',
      message: 'Prints through $route — printer "${t.label}" (${t.transport.name}'
          '${_routeAddress != null ? ' $_routeAddress' : ''})',
      errorType: 'PrintRoute',
      action: 'print:${t.transport.name}',
    ));
  }

  // PROD-095: what the receipt in flight went through — kept with each print for the «ما طلع الوصل؟» report.
  String? _route;
  String? _routeAddress;
  String? _paper;
  final List<PrintTrace> _traces = [];

  /// The last few receipts this device sent, newest last (PROD-095).
  List<PrintTrace> get recentTraces => List.unmodifiable(_traces);

  void _keepTrace(PrinterTarget t, PrintJob job, Stopwatch clock, Object? error) {
    _traces.add(PrintTrace(
      at: DateTime.now(),
      transport: t.transport.name,
      printer: t.label,
      route: _route ?? t.transport.name,
      address: _routeAddress,
      bytes: job.bytes.length,
      ms: clock.elapsedMilliseconds,
      paper: _paper,
      error: error == null ? null : '$error',
    ));
    if (_traces.length > 8) _traces.removeAt(0);
  }

  /// PROD-095 («ما طلع الوصل؟»): a Printer Doctor check of the printer the receipt went to — Bluetooth on and allowed,
  /// still paired, and the printer's own answer about being online and having paper; on Sunmi, whether the print
  /// service is connected and the last state the head announced. Never runs during a print.
  ///
  /// PROD-104: also the device's state ([deviceContext]: battery, charging, temperature, system build, print-service
  /// versions, the paired printers) unless [withDevice] is false, and for a Bluetooth LE printer how the link is doing.
  Future<Map<String, Object?>> diagnose({bool withDevice = true}) async {
    final t = _target;
    final out = <String, Object?>{
      'printer': t?.label,
      'transport': t?.transport.name,
      'chip': state.status.name,
      if (t?.isApproximate ?? false) 'approximate': true,
    };
    if (withDevice) out['device'] = await deviceContext();
    if (_sending || _probing) {
      out['skipped'] = 'printer busy';
      return out;
    }
    try {
      out['bluetooth'] = (await SppPrinter.access()).name;
    } catch (_) {}
    if (t?.transport == PrinterTransport.sunmi) out['sunmi'] = await SunmiPrinter.status();
    if (t?.transport == PrinterTransport.ble) out['ble'] = await _bleState();
    final address = _traces.isNotEmpty && _traces.last.address != null
        ? _traces.last.address
        : (t?.transport == PrinterTransport.spp ? t!.id : _virtualBt);
    if (address != null) {
      out['address'] = address;
      final bonded = await SppPrinter.bondedDevices();
      out['paired'] = bonded.any((d) => d.address == address);
      _sending = true; // keeps a probe off the link while the printer is asked
      try {
        final ask = await SppPrinter.status(address);
        out['ask'] = ask;
        out['answer'] = describeStatusReply(ask['printer'], ask['paper'], ask['linkError']);
      } finally {
        _sending = false;
      }
    }
    return out;
  }

  /// Routes that printed this session, reported once each (PROD-079).
  final Set<String> _reportedRoutes = {};

  /// PROD-079: the virtual Bluetooth printer that printed this session (its address), so the next receipt goes
  /// straight to it instead of being refused by the built-in service first.
  String? _virtualBt;

  /// The built-in head (ROVOO). The native side tries every built-in route; if all refuse, the maker's VIRTUAL
  /// Bluetooth printer gets the same ESC/POS bytes (PROD-079, Printer Doctor reports 828053 / 830179: on the Android 12
  /// units the print service v1.1.0 refuses the ESC/POS call, while «Bluetooth Printer» 00:00:00:00:00:01 — the
  /// internal printer simulated as an always-paired SPP printer, per the maker's SDK §2.1 — takes ESC/POS). Last, if
  /// the maker's print app is installed, the receipt goes there (its plain-text twin — approximate, but on paper).
  Future<void> _sendBuiltIn(PrintJob job) async {
    final known = _virtualBt;
    if (known != null) {
      try {
        _paper = await SppPrinter.writeOnce(known, job.bytes); // fresh link per receipt (PROD-079)
        _route = 'virtual-bt';
        _routeAddress = known;
        return;
      } catch (_) {
        _virtualBt = null; // try the whole chain again
      }
    }
    try {
      // PROD-124: the print service gets the receipt as ONE picture — in strips this head stops and starts between
      // them, and one picture is what it printed cleanly before the strips. The Bluetooth ways below keep the strips.
      final route = await CentermPrinter.printRaw(job.serviceBytes);
      _route = 'built-in:${route ?? 'centerm'}';
      if (route != null && route != 'centerm' && _reportedRoutes.add(route)) {
        unawaited(ClientLogReporter.report(
          level: 'WARN',
          message: 'Built-in printer prints through route "$route" on this terminal',
          errorType: 'PrintRoute',
          action: 'print:centerm',
        ));
      }
    } catch (e) {
      final vbt = await _findVirtualBt();
      if (vbt != null) {
        try {
          _paper = await SppPrinter.writeOnce(vbt.address, job.bytes); // fresh link per receipt (PROD-079)
          _virtualBt = vbt.address;
          _route = 'virtual-bt';
          _routeAddress = vbt.address;
          if (_reportedRoutes.add('virtual-bt')) {
            unawaited(ClientLogReporter.report(
              level: 'WARN',
              message: 'Built-in printer prints through the virtual Bluetooth printer "${vbt.name}" (${vbt.address}); '
                  'the print service refused: $e',
              errorType: 'PrintRoute',
              action: 'print:centerm',
            ));
          }
          return;
        } catch (e2) {
          unawaited(ClientLogReporter.report(
            message: 'Virtual Bluetooth printer ${vbt.address} failed too: $e2',
            errorType: 'PrintFailed',
            action: 'print:centerm',
          ));
        }
      }
      if (!job.hasText || !await _safeBool(RovoPrinter.isAvailable)) {
        if (vbt == null) throw await _virtualBtMissing(e);
        rethrow;
      }
      unawaited(ClientLogReporter.report(
        message: 'Built-in routes failed, printing through the vendor print app: $e',
        errorType: 'PrintFallback',
        action: 'print:centerm',
      ));
      HandOff.mark();
      await RovoPrinter.printText(job.text);
      _route = 'vendor-app';
    }
  }

  /// PROD-094 (10 Dec): the Sunmi head — its print service, and if that will not bind (V2s / V2_SE on Android 12),
  /// Sunmi's own virtual Bluetooth printer «InnerPrinter», which takes the same ESC/POS bytes.
  Future<void> _sendSunmi(PrintJob job) async {
    try {
      await SunmiPrinter.printRaw(job.serviceBytes); // PROD-124: one picture for the print service
      _route = 'sunmi';
    } catch (e) {
      final vbt = await _findVirtualBt();
      if (vbt == null) rethrow;
      _paper = await SppPrinter.writeOnce(vbt.address, job.bytes);
      _route = 'sunmi-virtual-bt';
      _routeAddress = vbt.address;
      if (_reportedRoutes.add('sunmi-virtual-bt')) {
        unawaited(ClientLogReporter.report(
          level: 'WARN',
          message: 'Sunmi head prints through its virtual Bluetooth printer "${vbt.name}" (${vbt.address}); '
              'the print service failed: $e',
          errorType: 'PrintRoute',
          action: 'print:sunmi',
        ));
      }
    }
  }

  /// PROD-079: the terminal's virtual Bluetooth printer, asking for the Bluetooth permission once if needed.
  Future<SppDevice?> _findVirtualBt() async {
    try {
      var access = await SppPrinter.access();
      if (access == BluetoothAccess.askable && await SppPrinter.requestAccess()) access = BluetoothAccess.ready;
      if (access != BluetoothAccess.ready) return null;
      return pickVirtualBtPrinter(await SppPrinter.bondedDevices());
    } catch (_) {
      return null;
    }
  }

  /// PROD-104: the device's state for a print check or a «ما طلع الوصل؟» report — battery level and charging, battery
  /// temperature, the system build, the print services' versions, and the paired printers (other paired devices are
  /// only counted). Never throws.
  Future<Map<String, Object?>> deviceContext() async {
    final out = <String, Object?>{...await PrinterDeviceInfo.read()};
    try {
      if (await SppPrinter.access() == BluetoothAccess.ready) {
        out['paired'] = pairedSummary(await SppPrinter.bondedDevices());
      }
    } catch (_) {}
    return out;
  }

  /// Times a Bluetooth LE printer had dropped the link when a receipt was due, this session (PROD-104).
  int _bleReconnects = 0;

  /// PROD-104: a Bluetooth LE printer's link — connected, packet size, signal, how it is written to, and the drops.
  Future<Map<String, Object?>> _bleState() async {
    final d = _bleDevice;
    final ch = _writeChar;
    final out = <String, Object?>{
      'connected': d?.isConnected,
      'reconnects': _bleReconnects,
      if (ch != null) 'char': ch.characteristicUuid.str,
      if (ch != null)
        'write': [
          if (ch.properties.write) 'with-response',
          if (ch.properties.writeWithoutResponse) 'without-response',
        ].join('+'),
    };
    if (d != null && d.isConnected) {
      try {
        out['mtu'] = d.mtuNow;
      } catch (_) {}
      try {
        out['rssi'] = await d.readRssi(timeout: 3);
      } catch (_) {}
    }
    return out;
  }

  /// [slow] (PROD-104, the print check's slow way): each piece waits for the printer's receipt when the printer allows
  /// it, else a longer pause — for a printer that drops bytes when they come too fast.
  Future<void> _bleWrite(List<int> bytes, {bool slow = false}) async {
    final ch0 = _writeChar;
    final d = _bleDevice;
    if (ch0 == null || d == null) throw Exception('No printer connected');
    // PROD-104 («مكتبة ابناء زوبع», 12 Dec): the printer had dropped the link since the last receipt and every write
    // failed with «device is not connected». Join again first.
    if (!d.isConnected) {
      _bleReconnects++;
      await _connectBle(d);
    }
    final ch = _writeChar;
    if (ch == null) throw Exception('No printer connected');
    // Without explicit MTU negotiation the BLE ATT default is 23 bytes,
    // leaving exactly 20 bytes of payload per write.  Staying at 20 is safe
    // for all ESC/POS printers regardless of whether they negotiate a larger MTU.
    const chunkSize = 20;
    final withoutResponse = ch.properties.writeWithoutResponse && !(slow && ch.properties.write);
    final pause = Duration(milliseconds: slow ? 80 : 30);
    for (var i = 0; i < bytes.length; i += chunkSize) {
      final end = (i + chunkSize < bytes.length) ? i + chunkSize : bytes.length;
      await ch.write(bytes.sublist(i, end), withoutResponse: withoutResponse);
      if (withoutResponse) {
        await Future.delayed(pause);
      }
    }
  }

  // ------------------------------------------------------------------ BLE scan

  /// Nearby Bluetooth LE devices. Ends with the search ([timeout], or [stopScan]); a search that fails is its error.
  Stream<List<ScanResult>> scan({
    Duration timeout = const Duration(seconds: 8),
  }) {
    // PROD-048: off Android (the website, an iPhone) there is no Bluetooth printing. FlutterBluePlus fails there
    // and its results stream never closes, so the screen spun forever and reported an error: answer "nothing
    // found" at once instead — the same guard every other transport already has.
    if (!printingSupported) return Stream.value(const <ScanResult>[]);
    // PROD-163: the package's own list of results never ends, so the wheel on the printer page turned until the page was
    // left. `isScanning` says when the search is over.
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<List<ScanResult>> out;
    out = StreamController(
      onListen: () async {
        try {
          await FlutterBluePlus.startScan(timeout: timeout);
        } catch (e, s) {
          out.addError(e, s);
          unawaited(out.close());
          return;
        }
        subs
          ..add(FlutterBluePlus.scanResults.listen(out.add, onError: out.addError))
          ..add(FlutterBluePlus.isScanning.listen((on) {
            if (!on) out.close();
          }));
      },
      onCancel: () {
        for (final s in subs) {
          unawaited(s.cancel());
        }
      },
    );
    return out.stream;
  }

  void stopScan() {
    if (!printingSupported) return; // PROD-048: nothing to stop off Android.
    FlutterBluePlus.stopScan();
  }

  /// PROD-048: receipts print only from the Android POS app (built-in head, Bluetooth, USB, network). The
  /// website and an iPhone (the web app in Safari) have no printer path at all.
  static bool get printingSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// BLE peripherals the system already knows about — a separate list from the
  /// bonded **Classic** devices in [PrinterInventory.bondedClassic]. Do not merge
  /// the two in the UI: they are different radios and connect differently.
  Future<List<BluetoothDevice>> knownBleDevices() async {
    final seen = <String, BluetoothDevice>{};
    try {
      for (final d in await FlutterBluePlus.bondedDevices) {
        seen[d.remoteId.str] = d;
      }
    } catch (_) {/* unsupported platform / permission denied */}
    try {
      // 1800 = Generic Access; every GATT peripheral exposes it.
      for (final d in await FlutterBluePlus.systemDevices([Guid('1800')])) {
        seen.putIfAbsent(d.remoteId.str, () => d);
      }
    } catch (_) {}
    final out = seen.values.toList()
      ..sort((a, b) {
        final ap = looksLikePrinterName(a.platformName) ? 0 : 1;
        final bp = looksLikePrinterName(b.platformName) ? 0 : 1;
        if (ap != bp) return ap - bp;
        return a.platformName.toLowerCase().compareTo(
          b.platformName.toLowerCase(),
        );
      });
    return out;
  }

  /// The best human name available for a device.
  ///
  /// `device.platformName` is only populated once the OS has learned the name —
  /// from a bond or a GATT read. A freshly SCANNED peripheral usually carries its
  /// name ONLY in the advertisement (`advertisementData.advName`), which nothing
  /// here was reading, so every scanned row fell back to the generic label and
  /// the whole list looked nameless. Falls back to the MAC, which at least
  /// distinguishes one row from another.
  static String displayName(BluetoothDevice device, {AdvertisementData? adv}) {
    final platform = device.platformName.trim();
    if (platform.isNotEmpty) return platform;
    final advertised = adv?.advName.trim() ?? '';
    if (advertised.isNotEmpty) return advertised;
    return device.remoteId.str;
  }

  /// Whether [device] advertises a name that reads like a printer — used to mark
  /// the likely candidate in the picker so an operator isn't guessing.
  static bool looksLikePrinter(BluetoothDevice device) =>
      looksLikePrinterName(device.platformName);

  // ------------------------------------------------------------- persistence

  /// True the first time only: the start-up Bluetooth prompt is asked once per
  /// install, whatever the answer was.
  Future<bool> _firstBluetoothAsk() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_prefAskedBluetooth) ?? false) return false;
    await prefs.setBool(_prefAskedBluetooth, true);
    return true;
  }

  Future<void> _remember(PrinterTarget target, {bool chosen = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefTarget, target.encode());
    await prefs.setBool(_prefChosen, chosen);
    // Keep the legacy keys in step so the picker's MAC prefill still works.
    if (target.transport == PrinterTransport.ble ||
        target.transport == PrinterTransport.spp) {
      await prefs.setString(_prefLegacyId, target.id);
      await prefs.setString(_prefLegacyName, target.name);
    }
  }

  /// The last printer that actually printed here, if any.
  ///
  /// Falls back to the pre-CR-06 keys, which only ever held a BLE MAC — so an
  /// existing shop keeps its printer through the upgrade instead of being sent
  /// back to the setup screen.
  Future<PrinterTarget?> rememberedTarget() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = PrinterTarget.decode(prefs.getString(_prefTarget));
      if (stored != null) return stored;
      final legacyId = prefs.getString(_prefLegacyId);
      if (legacyId == null || legacyId.trim().isEmpty) return null;
      return PrinterTarget(
        transport: PrinterTransport.ble,
        id: legacyId,
        name: prefs.getString(_prefLegacyName) ?? legacyId,
      );
    } catch (_) {
      return null;
    }
  }

  /// PROD-153: whether the remembered printer was the operator's own pick (see [decideAutoConnect] rule 0). False
  /// for a printer auto-connect adopted, and for one remembered by a version from before this rule.
  Future<bool> rememberedIsChosen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefChosen) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> get lastPrinterId async {
    final t = await rememberedTarget();
    if (t == null) return null;
    if (t.transport == PrinterTransport.spp ||
        t.transport == PrinterTransport.ble) {
      return t.id;
    }
    return null;
  }
}

enum PrinterStatus {
  idle,
  connecting,
  connected,
  error,

  /// Several plausible printers were found and none was remembered, so nothing
  /// was connected on purpose — the operator has to say which one.
  needsChoice,

  /// A printer IS selected, but the last probe could not reach it — switched
  /// off, unplugged, out of range (UX-55). Deliberately not [error] and
  /// deliberately not [idle]: the choice of printer stands and printing is still
  /// allowed to be attempted, we simply stop promising it will work.
  unreachable,
}

/// PROD-095: one receipt this device sent — how, how long, and what the paper sensor said.
class PrintTrace {
  final DateTime at;
  final String transport;
  final String? printer;
  final String route;
  final String? address;
  final int bytes;
  final int ms;
  final String? paper;
  final String? error;

  const PrintTrace({
    required this.at,
    required this.transport,
    required this.printer,
    required this.route,
    required this.address,
    required this.bytes,
    required this.ms,
    required this.paper,
    required this.error,
  });

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'route': route,
        'printer': printer,
        if (address != null) 'address': address,
        'bytes': bytes,
        'ms': ms,
        if (paper != null) 'paper': paper,
        if (error != null) 'error': error,
      };
}

/// PROD-095: the printer's replies to DLE EOT 1 (online) and DLE EOT 4 (paper), in words. -1 = no answer.
String describeStatusReply(Object? printer, Object? paper, Object? linkError) {
  if (linkError != null) return 'could not reach the printer: $linkError';
  final parts = <String>[];
  if (printer is int && printer >= 0) {
    parts.add((printer & 0x08) != 0 ? 'printer OFFLINE' : 'printer online');
  } else {
    parts.add('printer did not answer the status ask');
  }
  if (paper is int && paper >= 0) {
    parts.add((paper & 0x60) == 0x60
        ? 'NO PAPER'
        : (paper & 0x0C) == 0x0C
            ? 'paper near the end'
            : 'paper OK');
  } else {
    parts.add('no paper reading');
  }
  return parts.join(', ');
}

class PrinterState {
  final PrinterStatus status;
  final String? deviceName;
  final PrinterTarget? target;

  /// Only populated with [PrinterStatus.needsChoice].
  final List<PrinterTarget> candidates;

  const PrinterState({
    this.status = PrinterStatus.idle,
    this.deviceName,
    this.target,
    this.candidates = const [],
  });

  /// True when what prints is NOT the byte stream we built.
  bool get isApproximate => target?.isApproximate ?? false;

  /// A printer is selected AND answered the last probe. This is the only state
  /// allowed to look green.
  bool get isReady => status == PrinterStatus.connected;

  /// A printer is selected, reachable or not. Printing is offered on this, never
  /// on [isReady]: a probe can be wrong, and an already-sold code must never be
  /// trapped behind our own guess about the hardware.
  bool get hasPrinter =>
      status == PrinterStatus.connected || status == PrinterStatus.unreachable;

  /// The last probe failed. The chip says so instead of claiming a connection.
  bool get isUnreachable => status == PrinterStatus.unreachable;

  /// Auto-connect found more than one plausible printer and deliberately picked
  /// none — a decision is WAITING for the operator. Flattening this into "no
  /// printer found" (which it is not) meant nobody was ever told (UX-55).
  bool get needsChoice => status == PrinterStatus.needsChoice;

  PrinterState copyWith({
    PrinterStatus? status,
    String? deviceName,
    PrinterTarget? target,
    List<PrinterTarget>? candidates,
  }) => PrinterState(
    status: status ?? this.status,
    deviceName: deviceName ?? this.deviceName,
    target: target ?? this.target,
    candidates: candidates ?? this.candidates,
  );
}

final printerServiceProvider =
    NotifierProvider<PrinterService, PrinterState>(PrinterService.new);

/// PROD-079: the built-in printer as the maker simulates it over Bluetooth — always paired, takes ESC/POS. The ROVOO
/// Android 12 units show it as «Bluetooth Printer» at 00:00:00:00:00:01; the maker's SDK names it «IposPrinter»
/// (Sunmi's twin is «InnerPrinter»). An exact address wins; a name match only for a printer-class device or those
/// vendor names. Null when the terminal has none.
@visibleForTesting
SppDevice? pickVirtualBtPrinter(List<SppDevice> bonded) {
  for (final d in bonded) {
    if (d.address.toUpperCase() == '00:00:00:00:00:01') return d;
  }
  final vendor = RegExp(r'iposprinter|innerprinter', caseSensitive: false);
  for (final d in bonded) {
    if (vendor.hasMatch(d.name)) return d;
  }
  for (final d in bonded) {
    if (d.isPrinterClass && d.name.toLowerCase() == 'bluetooth printer') return d;
  }
  return null;
}
