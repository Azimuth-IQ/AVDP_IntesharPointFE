/// PROD-177 (the owner, 29 Dec 2026): what a shop's «بيع ونسخ» copies. HQ sets it on the company and, when a card differs,
/// on the card. The name in front of the code broke the cards a customer pastes into a site's one-line box (PUBG).
enum CopyAs {
  /// Only on a card: whatever its company says.
  company('COMPANY'),

  /// A first line with the card's name and how many, then the codes (PROD-074).
  nameAndCode('NAME_AND_CODE'),

  /// The code alone, one line per card.
  code('CODE');

  const CopyAs(this.wire);

  /// The server's word for it.
  final String wire;

  static CopyAs? parse(Object? v) {
    for (final c in values) {
      if (c.wire == v) return c;
    }
    return null;
  }
}
