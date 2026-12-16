/// PROD-107 (Ammar, 13 Dec): text folded the way people type Arabic, for "any part of the name" searches — أ/إ/آ → ا,
/// ة → ه, ى → ي, no tatweel, Arabic-Indic digits → 0-9, lower case, one space between words. Fold both sides, then
/// `contains`. The server folds its searches the same way (PosSearchHelper).
String foldArabic(String s) {
  final b = StringBuffer();
  var lastSpace = false;
  for (final r in s.trim().runes) {
    var c = r;
    if (c >= 0x0660 && c <= 0x0669) c = 0x30 + (c - 0x0660); // ٠-٩
    if (c >= 0x06F0 && c <= 0x06F9) c = 0x30 + (c - 0x06F0); // ۰-۹
    switch (c) {
      case 0x0623 || 0x0625 || 0x0622: c = 0x0627; // أ إ آ → ا
      case 0x0629: c = 0x0647; // ة → ه
      case 0x0649: c = 0x064A; // ى → ي
      case 0x0640: continue; // ـ
    }
    final ch = String.fromCharCode(c);
    if (ch.trim().isEmpty) {
      if (!lastSpace) b.write(' ');
      lastSpace = true;
      continue;
    }
    lastSpace = false;
    b.write(ch.toLowerCase());
  }
  return b.toString();
}

/// Whether [text] contains [query], both folded with [foldArabic].
bool foldedContains(String text, String query) {
  final q = foldArabic(query);
  return q.isEmpty || foldArabic(text).contains(q);
}
