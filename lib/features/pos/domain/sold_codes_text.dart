/// PROD-074 — the text «بيع ونسخ» puts on the clipboard (or hands to the share sheet).
///
/// The client's chosen format (5 Dec 2026): one header line naming the category and how
/// many cards, then each PIN on its own line — so a shop that sells 20 cards pastes them
/// into WhatsApp as one message the customer can read top to bottom.
///
/// ```
/// Asiacell 5000 × 20
/// 12345678901234
/// 23456789012345
/// …
/// ```
///
/// PINs are written exactly as sold (no spaces added — a customer copies them into a
/// dialler); empty ones are skipped. Nothing else (serials, prices, receipt numbers) goes in.
String soldCodesText({required String name, required List<String> pins}) {
  final codes = pins.map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
  final title = name.trim();
  final header = title.isEmpty ? '× ${codes.length}' : '$title × ${codes.length}';
  return [header, ...codes].join('\n');
}
