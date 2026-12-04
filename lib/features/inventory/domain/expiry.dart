/// Today as an ISO `yyyy-MM-dd` string, the format every voucher expiry is stored in.
String isoToday({DateTime? now}) {
  final d = now ?? DateTime.now();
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
