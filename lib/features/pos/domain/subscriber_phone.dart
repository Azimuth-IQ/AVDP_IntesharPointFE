/// An Iraqi mobile number as E.164 (`+9647XXXXXXXXX`), or null when it is not one.
///
/// Accepts the ways a shop types it — `07…`, `7…`, `964…`, `+964…`, `00964…`, with spaces,
/// dashes or brackets, and Arabic-Indic digits. Mirrors the server's `LiveSaleHelper.e164Iraqi`,
/// which has the final say; this copy only lets the form say "not a mobile number" before a
/// round trip.
String? e164IraqiMobile(String? raw) {
  if (raw == null) return null;
  final digits = StringBuffer();
  for (final rune in raw.runes) {
    final ch = String.fromCharCode(rune);
    final d = _digit(rune);
    if (d != null) {
      digits.write(d);
    } else if (ch == '+' && digits.isEmpty) {
      digits.write('+');
    } else if (ch != ' ' && ch != '-' && ch != '(' && ch != ')' && ch != ' ') {
      return null;
    }
  }
  var n = digits.toString();
  if (n.startsWith('+')) {
    n = n.substring(1);
  } else if (n.startsWith('00')) {
    n = n.substring(2);
  }
  if (n.startsWith('964')) n = n.substring(3);
  if (n.startsWith('0')) n = n.substring(1);
  return RegExp(r'^7\d{9}$').hasMatch(n) ? '+964$n' : null;
}

/// [text] with its Arabic-Indic and Eastern Arabic-Indic digits as 0-9; everything else as it is.
String westernDigits(String text) =>
    String.fromCharCodes([for (final rune in text.runes) _digit(rune) == null ? rune : 0x30 + _digit(rune)!]);

/// 0-9 for ASCII, Arabic-Indic (٠-٩) and Eastern Arabic-Indic (۰-۹) digits.
int? _digit(int rune) {
  if (rune >= 0x30 && rune <= 0x39) return rune - 0x30;
  if (rune >= 0x660 && rune <= 0x669) return rune - 0x660;
  if (rune >= 0x6F0 && rune <= 0x6F9) return rune - 0x6F0;
  return null;
}
