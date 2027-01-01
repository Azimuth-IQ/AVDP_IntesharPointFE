import 'package:inteshar/features/inventory/domain/copy_as.dart';
import 'package:inteshar/features/inventory/domain/voucher_template.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';

class ProductDefinition {
  final String id;
  final String name;
  final String description;
  final String imageUrl;
  final String defaultPrice;
  final String sku;
  final String companyId; // owning Company; '' when uncategorized

  /// Print/redeem template applied by the Store/POS. Defaults to a sensible
  /// template when the backend hasn't stored one yet.
  final VoucherTemplate template;

  /// PROD-023: true = prints with its company's template ([template] is then only the
  /// starting point for "customise"); false = [template] is its own. null = not known yet
  /// (an old backend, or a new category) — never sent, so the backend keeps or decides.
  final bool? followsCompanyTemplate;

  /// PROD-084: HQ's «الترتيب» for this category on the POS and in the catalogue (lowest first; null or 0 = after
  /// the ordered ones, by name). null = not known (an old server) — never sent, so the server keeps its value.
  final int? displayOrder;

  /// PROD-177: what a shop's «بيع ونسخ» copies of this card; null = never set, so as its company. Sent only when known.
  final CopyAs? copyAs;

  /// PROD-157: the most of this card one shop may sell a day, next to its company's limit; PROD-166: the most of it in
  /// one sale, in place of its company's. 0 = none of its own. null = not known, so never sent: the server keeps its own.
  final int? dailyLimit;
  final int? maxPerSale;

  /// '' / STOCK = sold from uploaded cards; LIVE = bought from [supplierId] (NOJOOM, MASAL)
  /// at the moment of sale. Sent only when set: the server keeps its stored value
  /// for a body without it, so an edit elsewhere cannot flip a supplier card to stock.
  final String fulfilment;
  final String supplierId;

  bool get isLive => fulfilment == 'LIVE';

  /// Whom it is bought from at the sale, and priced with on that one's page; null = sold from uploaded cards.
  Supplier? get supplier => isLive ? Supplier.byId(supplierId) ?? Supplier.rabiaa : null;

  const ProductDefinition({
    required this.id,
    required this.name,
    this.description = '',
    this.imageUrl = '',
    required this.defaultPrice,
    required this.sku,
    this.companyId = '',
    this.template = const VoucherTemplate(),
    this.followsCompanyTemplate,
    this.displayOrder,
    this.copyAs,
    this.dailyLimit,
    this.maxPerSale,
    this.fulfilment = '',
    this.supplierId = '',
  });

  factory ProductDefinition.fromJson(Map<String, dynamic> j) =>
      ProductDefinition(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
        imageUrl: j['imageUrl'] as String? ?? '',
        defaultPrice: (j['defaultPrice'] is num)
            ? (j['defaultPrice'] as num).toInt().toString()
            : (j['defaultPrice']?.toString() ?? '0'),
        sku: j['sku'] as String? ?? '',
        companyId: j['companyId'] as String? ?? '',
        template: VoucherTemplate.fromJson(j['voucherTemplate'] as Map<String, dynamic>?),
        followsCompanyTemplate: j['followsCompanyTemplate'] as bool?,
        displayOrder: (j['displayOrder'] as num?)?.toInt(),
        copyAs: CopyAs.parse(j['copyAs']),
        dailyLimit: (j['withdrawalCap'] as num?)?.toInt(),
        maxPerSale: (j['maxPerSale'] as num?)?.toInt(),
        fulfilment: j['fulfilment'] as String? ?? '',
        supplierId: j['supplierId'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'imageUrl': imageUrl,
        'defaultPrice': defaultPrice,
        'sku': sku,
        if (companyId.isNotEmpty) 'companyId': companyId,
        'voucherTemplate': template.toJson(),
        if (followsCompanyTemplate != null) 'followsCompanyTemplate': followsCompanyTemplate,
        if (displayOrder != null) 'displayOrder': displayOrder,
        if (copyAs != null) 'copyAs': copyAs!.wire,
        if (dailyLimit != null) 'withdrawalCap': dailyLimit,
        if (maxPerSale != null) 'maxPerSale': maxPerSale,
        if (fulfilment.isNotEmpty) 'fulfilment': fulfilment,
        if (supplierId.isNotEmpty) 'supplierId': supplierId,
      };

  ProductDefinition copyWith({
    String? id,
    String? name,
    String? description,
    String? imageUrl,
    String? defaultPrice,
    String? sku,
    String? companyId,
    VoucherTemplate? template,
    bool? followsCompanyTemplate,
    int? displayOrder,
    CopyAs? copyAs,
    int? dailyLimit,
    int? maxPerSale,
    String? fulfilment,
    String? supplierId,
  }) =>
      ProductDefinition(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        imageUrl: imageUrl ?? this.imageUrl,
        defaultPrice: defaultPrice ?? this.defaultPrice,
        sku: sku ?? this.sku,
        companyId: companyId ?? this.companyId,
        template: template ?? this.template,
        followsCompanyTemplate: followsCompanyTemplate ?? this.followsCompanyTemplate,
        displayOrder: displayOrder ?? this.displayOrder,
        copyAs: copyAs ?? this.copyAs,
        dailyLimit: dailyLimit ?? this.dailyLimit,
        maxPerSale: maxPerSale ?? this.maxPerSale,
        fulfilment: fulfilment ?? this.fulfilment,
        supplierId: supplierId ?? this.supplierId,
      );
}

/// PROD-084: «الترتيب» as a sort key — a set order (1, 2, 3…) first, lowest first; unset (null/0) after them.
int categoryOrderKey(int? order) => (order == null || order <= 0) ? 1 << 30 : order;

/// PROD-084: the catalogue in HQ's order, then by name; what is bought from a supplier comes after the uploaded cards.
List<ProductDefinition> orderDefinitions(Iterable<ProductDefinition> defs) => defs.toList()
  ..sort((a, b) {
    if (a.isLive != b.isLive) return a.isLive ? 1 : -1;
    final byOrder = categoryOrderKey(a.displayOrder).compareTo(categoryOrderKey(b.displayOrder));
    return byOrder != 0 ? byOrder : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
