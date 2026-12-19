/// One receipt, ready to print.
///
/// CR-06: [bytes] is the single source of truth — the ESC/POS stream built by
/// `escpos_builder.dart`. Every raw transport (Sunmi AIDL, Bluetooth SPP, USB,
/// TCP, BLE) writes these bytes **unmodified**, so the paper looks the same
/// whatever the device.
///
/// [text] exists only for the lossy vendor-intent transport, which cannot accept
/// bytes at all: it hands a string to another app that re-renders it. Carrying
/// both on the job is what lets the POS stop branching on the printer brand —
/// it builds one job and the transport decides which field it can use.
///
/// PROD-124: a receipt picture has two forms of the same pixels. [bytes] carries it in strips, for a printer at the end
/// of a link (Bluetooth, USB, network), where a lost byte must spoil one strip and not the receipt. [serviceBytes]
/// carries it as one picture, for a print service on the terminal itself (the Sunmi and ROVOO built-in heads), where
/// no byte can be lost on the way and one picture is what those heads printed cleanly before the strips.
class PrintJob {
  final List<int> bytes;
  final String text;
  final List<int>? _serviceBytes;

  const PrintJob({required this.bytes, this.text = '', List<int>? serviceBytes}) : _serviceBytes = serviceBytes;

  /// A job with no text fallback — printable on every raw transport, and on the
  /// intent transport only if [text] is supplied elsewhere.
  const PrintJob.escPos(this.bytes, {this.text = ''}) : _serviceBytes = null;

  /// What a print service on the terminal gets (PROD-124); [bytes] for a job that has one form only.
  List<int> get serviceBytes => _serviceBytes ?? bytes;

  bool get hasText => text.trim().isNotEmpty;
}
