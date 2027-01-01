/// What a line of the shop's bell is about (PROD-208).
enum BellKind {
  /// A notice of the head office.
  notice,

  /// An alert of the head office. It also stands as the red strip above the cards until somebody closes it.
  alert,

  /// Balance that came in, or that was taken back ([BellItem.amount] below zero).
  balance,
}

/// One line of the shop's bell, `GET /api/notifications/bell`.
class BellItem {
  final String id;
  final BellKind kind;
  final DateTime? at;
  final bool read;

  /// The words of a notice. Empty for balance: the app says that in the language it is used in.
  final String title;
  final String body;

  /// Balance only.
  final num amount;

  /// Balance only: the account it came from.
  final String from;

  const BellItem({
    this.id = '',
    this.kind = BellKind.notice,
    this.at,
    this.read = true,
    this.title = '',
    this.body = '',
    this.amount = 0,
    this.from = '',
  });

  factory BellItem.fromJson(Map<String, dynamic> j) => BellItem(
        id: j['id'] as String? ?? '',
        kind: switch (j['kind']) {
          'BALANCE' => BellKind.balance,
          'ALERT' => BellKind.alert,
          _ => BellKind.notice,
        },
        at: DateTime.tryParse(j['at'] as String? ?? ''),
        read: j['read'] as bool? ?? true,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        amount: j['amount'] as num? ?? 0,
        from: j['from'] as String? ?? '',
      );
}
