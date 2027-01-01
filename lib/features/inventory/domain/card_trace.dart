/// PROD-207: the whole way of one card, found by its serial number: the upload it came with, where it is now and who
/// sold it. For HQ. The card's code is never part of it (PROD-167).
enum CardState {
  inStock,
  paused,
  expired,
  sold,
  takenBack,
  damaged;

  static CardState parse(dynamic value) => switch ('$value') {
        'PAUSED' => paused,
        'EXPIRED' => expired,
        'SOLD' => sold,
        'TAKEN_BACK' => takenBack,
        'DAMAGED' => damaged,
        _ => inStock,
      };
}

/// An account on the card's way, by its name of today.
class TraceAccount {
  final String id;
  final String name;

  /// INTESHAR, AGENT1, AGENT2 or STORE; empty when the account was deleted since.
  final String type;

  const TraceAccount({this.id = '', this.name = '', this.type = ''});

  bool get isHq => type == 'INTESHAR';

  static TraceAccount? parse(dynamic j) => j is! Map
      ? null
      : TraceAccount(id: '${j['id'] ?? ''}', name: '${j['name'] ?? ''}', type: '${j['type'] ?? ''}');
}

class TraceSale {
  final String at;
  final int receiptNo;
  final TraceAccount? shop;

  /// The shop's agents, the nearest first.
  final List<TraceAccount> agents;
  final double? price;
  final String operator;
  final String? refundedAt;

  const TraceSale({
    this.at = '',
    this.receiptNo = 0,
    this.shop,
    this.agents = const [],
    this.price,
    this.operator = '',
    this.refundedAt,
  });
}

class CardTrace {
  final String serialNumber;
  final String name;
  final String company;
  final String? governorate;
  final String? expiryDate;
  final CardState state;

  /// The upload: when, who (a phone; null for the older ones, which did not keep it), and how many cards came with it.
  final String? uploadedAt;
  final String? uploadedBy;
  final int uploadedCards;

  /// Bought from a supplier at the moment of the sale, so it has no upload.
  final bool bought;

  /// In whose stock it is; of a sold card: from whose stock it was sold.
  final TraceAccount? holder;

  /// Who had it before HQ took the unsold card back into its own stock.
  final TraceAccount? cameBackFrom;

  final String? takenBackAt;
  final String? takenBackBy;
  final TraceAccount? takenBackFrom;

  /// Null for an unsold card, and for a sold one whose sale is not on record.
  final TraceSale? sale;

  const CardTrace({
    required this.serialNumber,
    this.name = '',
    this.company = '',
    this.governorate,
    this.expiryDate,
    this.state = CardState.inStock,
    this.uploadedAt,
    this.uploadedBy,
    this.uploadedCards = 0,
    this.bought = false,
    this.holder,
    this.cameBackFrom,
    this.takenBackAt,
    this.takenBackBy,
    this.takenBackFrom,
    this.sale,
  });

  factory CardTrace.fromJson(Map<String, dynamic> j) {
    final upload = j['upload'] is Map ? j['upload'] as Map : const {};
    final back = j['takenBack'] is Map ? j['takenBack'] as Map : const {};
    final sale = j['sale'];
    return CardTrace(
      serialNumber: '${j['serialNumber'] ?? ''}',
      name: '${j['name'] ?? j['sku'] ?? ''}',
      company: '${j['company'] ?? ''}',
      governorate: j['governorate'] as String?,
      expiryDate: j['expiryDate'] as String?,
      state: CardState.parse(j['state']),
      uploadedAt: upload['at'] as String?,
      uploadedBy: upload['by'] as String?,
      uploadedCards: (upload['cards'] as num?)?.toInt() ?? 0,
      bought: j['bought'] == true,
      holder: TraceAccount.parse(j['holder']),
      cameBackFrom: TraceAccount.parse(j['cameBackFrom']),
      takenBackAt: back['at'] as String?,
      takenBackBy: back['by'] as String?,
      takenBackFrom: TraceAccount.parse(back['from']),
      sale: sale is! Map
          ? null
          : TraceSale(
              at: '${sale['at'] ?? ''}',
              receiptNo: (sale['receiptNo'] as num?)?.toInt() ?? 0,
              shop: TraceAccount.parse(sale['shop']),
              agents: [for (final a in (sale['agents'] as List? ?? const [])) ?TraceAccount.parse(a)],
              price: (sale['price'] as num?)?.toDouble(),
              operator: '${sale['operator'] ?? ''}',
              refundedAt: sale['refundedAt'] as String?,
            ),
    );
  }
}
