import 'package:inteshar/features/inventory/domain/copy_as.dart';
import 'package:inteshar/features/inventory/domain/voucher_template.dart';

/// PROD-166: nobody sells more cards than this in one go; also what "no limit" means (the server's `BulkLimitHelper`).
const kMostPerSale = 100;

/// A telecom provider (Asiacell, Zain, …) — the top of the catalog. Categories
/// (ProductDefinitions) reference it by id. Mirrors backend `Pricing/Models/Company`.
class Company {
  final String id;
  final String name;
  final String logoUrl;
  /// PROD-028: the logo printed on receipts (transparent PNG), separate from [logoUrl], the
  /// full-colour picture on the POS tile. Empty = receipts use [logoUrl], as before.
  final String receiptLogoUrl;
  final String description;
  final int displayOrder;
  final bool active;
  // B-058 per-shop withdrawal cap (0 = unlimited) over a rolling window.
  final int withdrawalCap;
  final int withdrawalWindowHours;

  /// PROD-166: the most of its cards in one sale (0 = open, [kMostPerSale]); a card may have its own number.
  final int maxPerSale;

  /// PROD-023: the print template its categories follow unless they have their own.
  /// null = the built-in default. Read-only here: set with [CompanyRepository.setTemplate],
  /// never sent by [toJson] (the backend keeps it on a company edit).
  final VoucherTemplate? voucherTemplate;

  /// PROD-038: an agent may not price this company's cards below the price from above (its
  /// parent's, or HQ's official). On for Asiacell and Zain; every other company is unbound.
  final bool parentPriceFloor;

  /// PROD-015 part 3: this company's card files come in the NEW upload format (serial, PIN, expiry), as Asiacell's
  /// and Zain's do. The upload screen lists its categories under NEW only; the rest under OTHER.
  final bool newUploadFormat;

  /// PROD-177: a shop's «بيع ونسخ» copies the code alone for this company's cards, without the card's name in front.
  final bool copyCodeOnly;

  /// PROD-196: the logo that really comes out of the printer — the receipt's own, else the company's picture. The same
  /// rule as the server's (`InventoryController`, `companyLogoUrl` of a sold card). Empty = the company has none.
  String get paperLogoUrl => receiptLogoUrl.trim().isNotEmpty ? receiptLogoUrl.trim() : logoUrl.trim();

  const Company({
    this.id = '',
    required this.name,
    this.logoUrl = '',
    this.receiptLogoUrl = '',
    this.description = '',
    this.displayOrder = 0,
    this.active = true,
    this.withdrawalCap = 0,
    this.withdrawalWindowHours = 24,
    this.maxPerSale = 0,
    this.voucherTemplate,
    this.parentPriceFloor = false,
    this.newUploadFormat = false,
    this.copyCodeOnly = false,
  });

  factory Company.fromJson(Map<String, dynamic> j) => Company(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        logoUrl: j['logoUrl'] as String? ?? '',
        receiptLogoUrl: j['receiptLogoUrl'] as String? ?? '',
        description: j['description'] as String? ?? '',
        displayOrder: (j['displayOrder'] as num?)?.toInt() ?? 0,
        active: j['active'] as bool? ?? true,
        withdrawalCap: (j['withdrawalCap'] as num?)?.toInt() ?? 0,
        withdrawalWindowHours: (j['withdrawalWindowHours'] as num?)?.toInt() ?? 24,
        maxPerSale: (j['maxPerSale'] as num?)?.toInt() ?? 0,
        voucherTemplate: j['voucherTemplate'] is Map<String, dynamic>
            ? VoucherTemplate.fromJson(j['voucherTemplate'] as Map<String, dynamic>)
            : null,
        parentPriceFloor: j['parentPriceFloor'] as bool? ?? false,
        newUploadFormat: j['newUploadFormat'] as bool? ?? false,
        copyCodeOnly: CopyAs.parse(j['copyAs']) == CopyAs.code,
      );

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'name': name,
        'logoUrl': logoUrl,
        'receiptLogoUrl': receiptLogoUrl,
        'description': description,
        'displayOrder': displayOrder,
        'active': active,
        'withdrawalCap': withdrawalCap,
        'withdrawalWindowHours': withdrawalWindowHours,
        'maxPerSale': maxPerSale,
        'parentPriceFloor': parentPriceFloor,
        'newUploadFormat': newUploadFormat,
        'copyAs': (copyCodeOnly ? CopyAs.code : CopyAs.nameAndCode).wire,
      };

  Company copyWith({String? id, String? name, String? logoUrl, String? receiptLogoUrl, String? description, int? displayOrder, bool? active, int? withdrawalCap, int? withdrawalWindowHours, int? maxPerSale, bool? parentPriceFloor, bool? newUploadFormat, bool? copyCodeOnly}) =>
      Company(
        id: id ?? this.id,
        name: name ?? this.name,
        logoUrl: logoUrl ?? this.logoUrl,
        receiptLogoUrl: receiptLogoUrl ?? this.receiptLogoUrl,
        description: description ?? this.description,
        displayOrder: displayOrder ?? this.displayOrder,
        active: active ?? this.active,
        withdrawalCap: withdrawalCap ?? this.withdrawalCap,
        withdrawalWindowHours: withdrawalWindowHours ?? this.withdrawalWindowHours,
        maxPerSale: maxPerSale ?? this.maxPerSale,
        voucherTemplate: voucherTemplate,
        parentPriceFloor: parentPriceFloor ?? this.parentPriceFloor,
        newUploadFormat: newUploadFormat ?? this.newUploadFormat,
        copyCodeOnly: copyCodeOnly ?? this.copyCodeOnly,
      );
}
