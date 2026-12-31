import 'package:inteshar/features/entities/domain/entity_type.dart';

/// Projected entity row from `GET /api/entity/summary`, `GET /api/entity/search`
/// and `GET /api/entity/children`. Heavy arrays (`productsIds`, `childrenIds`,
/// `users`) and branding are stripped; the counts are computed server-side.
/// Never carries user passwords.
class EntitySummaryRow {
  final String id;
  final String name;
  final EntityType type;
  final String parentId;
  final String parentName;
  final int childrenCount;
  final int productsCount;
  final int userCount;
  final String slogan;
  final List<String> governorates; // governorate codes the entity operates in
  /// PROD-191: retired and waiting to be deleted. Only listed where a page asks for archived shops too.
  final bool archived;
  final bool active; // resolved server-side (legacy null → active)
  /// PROD-077: a shop's owner — name and phone (its POS sign-in phone). Shops only; empty otherwise.
  final String ownerName;
  final String ownerPhone;

  const EntitySummaryRow({
    this.id = '',
    this.name = '',
    this.type = EntityType.STORE,
    this.parentId = '',
    this.parentName = '',
    this.childrenCount = 0,
    this.productsCount = 0,
    this.userCount = 0,
    this.slogan = '',
    this.governorates = const [],
    this.active = true,
    this.archived = false,
    this.ownerName = '',
    this.ownerPhone = '',
  });

  String get label => name.isNotEmpty ? name : id;

  /// PROD-077: «owner · phone», shown under a shop's name in every list; '' when neither is known.
  String get ownerLine => shopOwnerText(ownerName, ownerPhone);

  factory EntitySummaryRow.fromJson(Map<String, dynamic> j) => EntitySummaryRow(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        type: EntityType.values.firstWhere(
          (e) => e.name == (j['type'] as String? ?? 'STORE'),
          orElse: () => EntityType.STORE,
        ),
        parentId: j['parentId'] as String? ?? '',
        parentName: j['parentName'] as String? ?? '',
        childrenCount: (j['childrenCount'] as num?)?.toInt() ?? 0,
        productsCount: (j['productsCount'] as num?)?.toInt() ?? 0,
        userCount: (j['userCount'] as num?)?.toInt() ?? 0,
        slogan: j['slogan'] as String? ?? '',
        governorates: (j['governorates'] as List<dynamic>?)?.cast<String>() ?? const [],
        active: j['active'] as bool? ?? true,
        archived: j['archived'] as bool? ?? false,
        ownerName: j['ownerName'] as String? ?? '',
        ownerPhone: j['ownerPhone'] as String? ?? '',
      );
}

/// PROD-077: the line under a shop's name — the owner's name and phone, whichever are known.
String shopOwnerText(String ownerName, String phone) =>
    [ownerName.trim(), phone.trim()].where((p) => p.isNotEmpty).join(' · ');
