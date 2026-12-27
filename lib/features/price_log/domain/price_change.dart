/// PROD-040: one change to a price, as the server logged it. Rows are never edited or deleted.
///
/// [kind] is what changed: an account's price for a category ([agentPrice]), HQ's official
/// price of a category ([officialPrice]; a deleted category has no [newPrice]), a company's
/// "no agent below its parent" switch ([priceFloor]), or a number HQ set for something bought from a
/// supplier at the sale ([apiPrice], PROD-133: no price before or after = it follows the level above).
/// Names are the ones at the time of the change.
class PriceChange {
  static const agentPrice = 'AGENT_PRICE';
  static const officialPrice = 'OFFICIAL_PRICE';
  static const priceFloor = 'PRICE_FLOOR';
  static const apiPrice = 'API_PRICE';

  /// How it was changed.
  static const viaPage = 'PAGE';
  static const viaSheet = 'SHEET';
  static const viaCategory = 'CATEGORY';
  static const viaCompany = 'COMPANY';
  static const viaApiCards = 'API_CARDS';
  static const viaOther = 'OTHER';

  final String id;
  final DateTime? at;
  final String kind;
  final String via;
  final String byEntityId;
  final String byEntityName;
  final String byEntityType;
  final String byPhone;
  final String forEntityId;
  final String forEntityName;
  final String forEntityType;
  final String sku;
  final String categoryName;
  final String companyId;
  final String companyName;
  final num? oldPrice;
  final num? newPrice;
  final bool? floorBefore;
  final bool? floorAfter;

  /// Of an [apiPrice]; '' = every governorate.
  final String governorate;

  /// Of an [apiPrice]: whom it is bought from, as the server names it (NOJOOM, MASAL). '' = an older row: Al-Rabiaa.
  final String supplierId;

  const PriceChange({
    this.id = '',
    this.at,
    this.kind = '',
    this.via = '',
    this.byEntityId = '',
    this.byEntityName = '',
    this.byEntityType = '',
    this.byPhone = '',
    this.forEntityId = '',
    this.forEntityName = '',
    this.forEntityType = '',
    this.sku = '',
    this.categoryName = '',
    this.companyId = '',
    this.companyName = '',
    this.oldPrice,
    this.newPrice,
    this.floorBefore,
    this.floorAfter,
    this.governorate = '',
    this.supplierId = '',
  });

  factory PriceChange.fromJson(Map<String, dynamic> j) => PriceChange(
        id: _s(j['id']),
        at: _time(j['at']),
        kind: _s(j['kind']),
        via: _s(j['via']),
        byEntityId: _s(j['byEntityId']),
        byEntityName: _s(j['byEntityName']),
        byEntityType: _s(j['byEntityType']),
        byPhone: _s(j['byPhone']),
        forEntityId: _s(j['forEntityId']),
        forEntityName: _s(j['forEntityName']),
        forEntityType: _s(j['forEntityType']),
        sku: _s(j['sku']),
        categoryName: _s(j['categoryName']),
        companyId: _s(j['companyId']),
        companyName: _s(j['companyName']),
        oldPrice: _num(j['oldPrice']),
        newPrice: _num(j['newPrice']),
        floorBefore: j['floorBefore'] is bool ? j['floorBefore'] as bool : null,
        floorAfter: j['floorAfter'] is bool ? j['floorAfter'] as bool : null,
        governorate: _s(j['governorate']),
        supplierId: _s(j['supplierId']),
      );

  /// The category's name, or its SKU when the name was not known.
  String get category => categoryName.isNotEmpty ? categoryName : sku;

  /// +1 the price went up, -1 down, 0 otherwise (new, removed, or a switch).
  int get direction {
    final o = oldPrice, n = newPrice;
    if (o == null || n == null || o == n) return 0;
    return n > o ? 1 : -1;
  }
}

/// One page of the log, newest first.
class PriceChangePage {
  final List<PriceChange> items;
  final int page;
  final bool hasMore;
  const PriceChangePage(this.items, this.page, this.hasMore);

  factory PriceChangePage.fromJson(Map<String, dynamic> j) => PriceChangePage(
        ((j['items'] as List<dynamic>?) ?? const [])
            .map((e) => PriceChange.fromJson(e as Map<String, dynamic>))
            .toList(),
        (j['page'] as num?)?.toInt() ?? 0,
        j['hasMore'] == true,
      );
}

String _s(dynamic v) => v == null ? '' : v.toString();

num? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) return v;
  return num.tryParse(v.toString());
}

/// The server writes an Instant as ISO text or as epoch seconds (with a fraction).
DateTime? _time(dynamic v) {
  if (v == null) return null;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch((v * 1000).round()).toLocal();
  return DateTime.tryParse(v.toString())?.toLocal();
}
