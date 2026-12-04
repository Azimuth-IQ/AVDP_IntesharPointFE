/// Today as an ISO `yyyy-MM-dd` string, the format every voucher expiry is stored in.
///
/// PROD-068: Baghdad's date, the same "today" the server checks expiry against (the servers run on UTC, the shops on
/// Baghdad time; a PC set to another zone must not move the line either).
String isoToday({DateTime? now}) {
  final d = now ?? DateTime.now().toUtc().add(const Duration(hours: 3));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Whether an expiry date (ISO `yyyy-MM-dd`) is already behind us.
///
/// The same lexical test the server applies before every sale (`expiryDate < today`),
/// so a card shows "Expired" exactly when a shop would be refused it. A card is still
/// sellable ON its expiry date. Null or blank means the card has no expiry and never
/// expires.
///
/// 2026-11-08: 2,000 Baghdad cards uploaded with a 2022 expiry were listed as
/// "available" while every shop was refused them, which looked like a governorate fault.
bool isPastExpiry(String? expiryDate, {DateTime? now}) {
  final e = expiryDate?.trim() ?? '';
  if (e.isEmpty) return false;
  return e.compareTo(isoToday(now: now)) < 0;
}
