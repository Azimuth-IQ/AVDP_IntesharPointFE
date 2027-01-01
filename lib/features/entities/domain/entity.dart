import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';

/// Per-account login window (BRD FR-03). Null on EntityMeta / disabled = always open.
class WorkingHours {
  final bool enabled;
  final String start; // "HH:mm" 24h, Asia/Baghdad
  final String end; // "HH:mm"; end < start means the window wraps past midnight
  final List<int> days; // ISO day-of-week 1=Mon..7=Sun; empty = every day

  const WorkingHours({this.enabled = false, this.start = '', this.end = '', this.days = const []});

  factory WorkingHours.fromJson(Map<String, dynamic> j) => WorkingHours(
        enabled: j['enabled'] as bool? ?? false,
        start: j['start'] as String? ?? '',
        end: j['end'] as String? ?? '',
        days: (j['days'] as List<dynamic>?)?.map((e) => (e as num).toInt()).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'start': start,
        'end': end,
        'days': days,
      };

  WorkingHours copyWith({bool? enabled, String? start, String? end, List<int>? days}) => WorkingHours(
        enabled: enabled ?? this.enabled,
        start: start ?? this.start,
        end: end ?? this.end,
        days: days ?? this.days,
      );
}

/// One HQ-managed home-slider image: an uploaded [url] plus an [active] toggle.
/// Display order is the position within [EntityMeta.sliderImages] (index 0 first).
class SliderImage {
  final String url;
  final bool active;
  const SliderImage({required this.url, this.active = true});

  factory SliderImage.fromJson(Map<String, dynamic> j) => SliderImage(
        url: j['url'] as String? ?? '',
        active: j['active'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {'url': url, 'active': active};

  SliderImage copyWith({String? url, bool? active}) =>
      SliderImage(url: url ?? this.url, active: active ?? this.active);
}

class EntityMeta {
  /// App-wide fallback used when an entity hasn't configured its own
  /// [lowStockThreshold]. A SKU with fewer available units is flagged low.
  static const int defaultLowStockThreshold = 50;

  final String name;
  final String slogan;
  final String description;
  final String logoUrl;
  final String backgroundUrl;
  final List<String> sliderImagesUrl;      // legacy flat list (active URLs, in order)
  final List<SliderImage> sliderImages;    // structured slider: per-image active + order
  final String primaryColor;   // brand hex (e.g. #F5B100) — white-label
  final String secondaryColor; // accent hex — white-label
  final int lowStockThreshold; // per-account low-stock alert level; 0 = unset → default
  // B-086: cards sellable in ONE bulk request. 0 = inherit; the EFFECTIVE value is the
  // minimum over the chain (server-resolved), so an agent can only ever tighten.
  final int maxBulkPrint;
  // B-086: when true this account (and its subtree) may not edit bulk limits — HQ-only
  // to change. Defaults to true (locked) so the right is granted, never assumed.
  final bool bulkLimitLocked;
  // PROD-029 (Main Agent): its shops' receipts leave out the print template's header text
  // (e.g. «inteshar»). HQ sets it; the server keeps it for everyone else.
  final bool receiptHeaderHidden;
  // PROD-031 (Sub-Agent): it may not add POS itself — its Main Agent adds them for it.
  final bool posCreationLocked;
  // PROD-050 (Main Agent): HQ stopped it from managing its sub-agents' POS. HQ's alone.
  final bool subPosManagementLocked;
  final List<String> governorates; // governorate codes this entity operates in (geo-lock)
  final WorkingHours? workingHours; // per-account login window (BRD FR-03); null = always open

  const EntityMeta({this.name = '', this.slogan = '', this.description = '', this.logoUrl = '', this.backgroundUrl = '', this.sliderImagesUrl = const [], this.sliderImages = const [], this.primaryColor = '', this.secondaryColor = '', this.lowStockThreshold = 0, this.maxBulkPrint = 0, this.bulkLimitLocked = true, this.receiptHeaderHidden = false, this.posCreationLocked = false, this.subPosManagementLocked = false, this.governorates = const [], this.workingHours});

  /// The structured slider list, migrating legacy flat [sliderImagesUrl] (all
  /// active, in order) when no structured list has been saved yet.
  List<SliderImage> get effectiveSliderImages => sliderImages.isNotEmpty
      ? sliderImages
      : sliderImagesUrl.map((u) => SliderImage(url: u)).toList();

  /// The threshold to actually apply: the configured value, or the default
  /// when unset (0 or negative).
  int get effectiveLowStockThreshold =>
      lowStockThreshold > 0 ? lowStockThreshold : defaultLowStockThreshold;

  factory EntityMeta.fromJson(Map<String, dynamic> j) => EntityMeta(
    name: j['name'] as String? ?? '',
    slogan: j['slogan'] as String? ?? '',
    description: j['description'] as String? ?? '',
    logoUrl: j['logoUrl'] as String? ?? '',
    backgroundUrl: j['backgroundUrl'] as String? ?? '',
    sliderImagesUrl: (j['sliderImagesUrl'] as List<dynamic>?)?.cast<String>() ?? [],
    sliderImages: (j['sliderImages'] as List<dynamic>?)
            ?.map((e) => SliderImage.fromJson((e as Map).cast<String, dynamic>()))
            .toList() ??
        const [],
    primaryColor: j['primaryColor'] as String? ?? '',
    secondaryColor: j['secondaryColor'] as String? ?? '',
    lowStockThreshold: (j['lowStockThreshold'] as num?)?.toInt() ?? 0,
    maxBulkPrint: (j['maxBulkPrint'] as num?)?.toInt() ?? 0,
    bulkLimitLocked: j['bulkLimitLocked'] as bool? ?? true,
    receiptHeaderHidden: j['receiptHeaderHidden'] as bool? ?? false,
    posCreationLocked: j['posCreationLocked'] as bool? ?? false,
    subPosManagementLocked: j['subPosManagementLocked'] as bool? ?? false,
    governorates: (j['governorates'] as List<dynamic>?)?.cast<String>() ?? const [],
    workingHours: j['workingHours'] == null ? null : WorkingHours.fromJson((j['workingHours'] as Map).cast<String, dynamic>()),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'slogan': slogan,
    'description': description,
    'logoUrl': logoUrl,
    'backgroundUrl': backgroundUrl,
    'sliderImagesUrl': sliderImagesUrl,
    'sliderImages': sliderImages.map((e) => e.toJson()).toList(),
    'primaryColor': primaryColor,
    'secondaryColor': secondaryColor,
    'lowStockThreshold': lowStockThreshold,
    if (maxBulkPrint > 0) 'maxBulkPrint': maxBulkPrint,
    'bulkLimitLocked': bulkLimitLocked,
    'receiptHeaderHidden': receiptHeaderHidden,
    'posCreationLocked': posCreationLocked,
    'subPosManagementLocked': subPosManagementLocked,
    'governorates': governorates,
    if (workingHours != null) 'workingHours': workingHours!.toJson(),
  };

  EntityMeta copyWith({String? name, String? slogan, String? description, String? logoUrl, String? backgroundUrl, List<String>? sliderImagesUrl, List<SliderImage>? sliderImages, String? primaryColor, String? secondaryColor, int? lowStockThreshold, int? maxBulkPrint, bool? bulkLimitLocked, bool? receiptHeaderHidden, bool? posCreationLocked, bool? subPosManagementLocked, List<String>? governorates, WorkingHours? workingHours}) => EntityMeta(
    name: name ?? this.name,
    slogan: slogan ?? this.slogan,
    description: description ?? this.description,
    logoUrl: logoUrl ?? this.logoUrl,
    backgroundUrl: backgroundUrl ?? this.backgroundUrl,
    sliderImagesUrl: sliderImagesUrl ?? this.sliderImagesUrl,
    sliderImages: sliderImages ?? this.sliderImages,
    primaryColor: primaryColor ?? this.primaryColor,
    secondaryColor: secondaryColor ?? this.secondaryColor,
    lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
    maxBulkPrint: maxBulkPrint ?? this.maxBulkPrint,
    bulkLimitLocked: bulkLimitLocked ?? this.bulkLimitLocked,
    receiptHeaderHidden: receiptHeaderHidden ?? this.receiptHeaderHidden,
    posCreationLocked: posCreationLocked ?? this.posCreationLocked,
    subPosManagementLocked: subPosManagementLocked ?? this.subPosManagementLocked,
    governorates: governorates ?? this.governorates,
    workingHours: workingHours ?? this.workingHours,
  );
}

/// Operational / KYC details captured during agent onboarding (separate from
/// branding [EntityMeta]). Mirrors backend `EntityProfile`. All fields optional.
class EntityProfile {
  final String ownerName;
  final List<String> documentUrls;
  final double? latitude;
  final double? longitude;
  final String nearestLandmark;
  final String address; // street address text — العنوان (B-052)
  // B-054: one-time at-the-shop location confirmation. Selling is blocked
  // (server + UI gate) until locationConfirmedAt is set.
  final double? confirmedLatitude;
  final double? confirmedLongitude;
  final String? locationConfirmedAt;
  final String contactPhone;
  final String contactEmail;

  /// «المندوب», the representative who brought the account in; may be empty (PROD-200).
  final String representative;

  const EntityProfile({
    this.ownerName = '',
    this.documentUrls = const [],
    this.latitude,
    this.longitude,
    this.nearestLandmark = '',
    this.address = '',
    this.confirmedLatitude,
    this.confirmedLongitude,
    this.locationConfirmedAt,
    this.contactPhone = '',
    this.contactEmail = '',
    this.representative = '',
  });

  factory EntityProfile.fromJson(Map<String, dynamic> j) => EntityProfile(
        ownerName: j['ownerName'] as String? ?? '',
        documentUrls: (j['documentUrls'] as List<dynamic>?)?.cast<String>() ?? const [],
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        nearestLandmark: j['nearestLandmark'] as String? ?? '',
        address: j['address'] as String? ?? '',
        confirmedLatitude: (j['confirmedLatitude'] as num?)?.toDouble(),
        confirmedLongitude: (j['confirmedLongitude'] as num?)?.toDouble(),
        locationConfirmedAt: j['locationConfirmedAt']?.toString(),
        contactPhone: j['contactPhone'] as String? ?? '',
        contactEmail: j['contactEmail'] as String? ?? '',
        representative: j['representative'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'ownerName': ownerName,
        'documentUrls': documentUrls,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'nearestLandmark': nearestLandmark,
        'address': address,
        'contactPhone': contactPhone,
        'contactEmail': contactEmail,
        'representative': representative,
      };

  EntityProfile copyWith({String? ownerName, List<String>? documentUrls, double? latitude, double? longitude, String? nearestLandmark, String? address, String? contactPhone, String? contactEmail, String? representative}) => EntityProfile(
        ownerName: ownerName ?? this.ownerName,
        documentUrls: documentUrls ?? this.documentUrls,
        latitude: latitude ?? this.latitude,
        longitude: longitude ?? this.longitude,
        nearestLandmark: nearestLandmark ?? this.nearestLandmark,
        address: address ?? this.address,
        contactPhone: contactPhone ?? this.contactPhone,
        contactEmail: contactEmail ?? this.contactEmail,
        representative: representative ?? this.representative,
      );
}

class EntityUser {
  final String id;
  final String phone;
  final String password;
  final UserRole role;
  final Set<Capability> capabilities; // fine-grained RBAC permissions
  // POS-user quota model: a POS is a USER with isPos=true attached to ANY entity. isPos (not the
  // entity type) drives the POS session. The point-of-sale "full details" live on the user.
  final bool isPos;
  final String posName;
  final String posOwnerName;
  final String posGovernorate;
  final String posAddress;

  /// UX-156 — when this user was archived, or null while it is in service.
  ///
  /// Deleting a user retires it instead of destroying it: the account stops
  /// authenticating, drops out of every roster, and can be restored. Rosters read
  /// [Entity.liveUsers]; the archive screen reads this.
  final DateTime? archivedAt;

  /// Phone of whoever archived it — shown on the archive row so "who did this?"
  /// does not need a trip to the activity log.
  final String archivedBy;

  /// PROD-111: the options HQ hid for this one user (null = none / not sent). Read-only here: it is saved through
  /// [EntityRepository.updateUser] only, and an entity save never changes it.
  final List<String>? hiddenFeatures;

  /// PROD-193: the shop switched its PIN off. Read-only here, like the PIN itself: only the shop's own app changes it.
  final bool posLockOff;

  /// PROD-204, one of HQ's own users: the sections and buttons open to it (keys of `kHqSections`); null = everything.
  /// Comes with the list of HQ's users and is saved through [EntityRepository.addUser] / `updateUser` only.
  final List<String>? hqOptions;

  bool get isArchived => archivedAt != null;

  /// One of HQ's own users to whom everything is open: no chosen sections, and the full permission or none ticked.
  bool get opensEverything =>
      hqOptions == null && (capabilities.isEmpty || capabilities.contains(Capability.AGENT_ADMIN));

  const EntityUser({
    this.id = '',
    required this.phone,
    this.password = '',
    required this.role,
    this.capabilities = const {},
    this.isPos = false,
    this.posName = '',
    this.posOwnerName = '',
    this.posGovernorate = '',
    this.posAddress = '',
    this.archivedAt,
    this.archivedBy = '',
    this.hiddenFeatures,
    this.posLockOff = false,
    this.hqOptions,
  });

  factory EntityUser.fromJson(Map<String, dynamic> j) => EntityUser(
    id: j['id'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    password: j['password'] as String? ?? '',
    role: UserRole.values.firstWhere((e) => e.name == (j['role'] as String? ?? 'USER'), orElse: () => UserRole.USER),
    capabilities: capabilitiesFromJson(j['capabilities']),
    isPos: j['isPos'] as bool? ?? false,
    posName: j['posName'] as String? ?? '',
    posOwnerName: j['posOwnerName'] as String? ?? '',
    posGovernorate: j['posGovernorate'] as String? ?? '',
    posAddress: j['posAddress'] as String? ?? '',
    archivedAt: DateTime.tryParse(j['archivedAt'] as String? ?? ''),
    archivedBy: j['archivedBy'] as String? ?? '',
    hiddenFeatures: (j['hiddenFeatures'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
    posLockOff: j['posLockOff'] as bool? ?? false,
    hqOptions: (j['hqOptions'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
  );

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{'phone': phone, 'role': role.name};
    if (id.isNotEmpty) m['id'] = id;
    if (password.isNotEmpty) m['password'] = password;
    if (capabilities.isNotEmpty) m['capabilities'] = capabilitiesToJson(capabilities);
    // UX-156: an archived user should never be in an update payload at all (the
    // rosters that build one exclude it). If one ever is, say so — dropping the
    // stamp would make the full-document save silently RESURRECT the account.
    if (archivedAt != null) m['archivedAt'] = archivedAt!.toUtc().toIso8601String();
    return m;
  }

  EntityUser copyWith({String? id, String? phone, String? password, UserRole? role, Set<Capability>? capabilities, List<String>? hiddenFeatures}) => EntityUser(
    id: id ?? this.id,
    phone: phone ?? this.phone,
    password: password ?? this.password,
    role: role ?? this.role,
    capabilities: capabilities ?? this.capabilities,
    isPos: isPos,
    posName: posName,
    posOwnerName: posOwnerName,
    posGovernorate: posGovernorate,
    posAddress: posAddress,
    archivedAt: archivedAt,
    archivedBy: archivedBy,
    hiddenFeatures: hiddenFeatures ?? this.hiddenFeatures,
    posLockOff: posLockOff,
    hqOptions: hqOptions,
  );
}

class Entity {
  final String id;
  final EntityMeta meta;
  final EntityProfile? profile;
  final String parent;
  final EntityType type;
  final List<String> childrenIds;
  final List<String> productsIds;
  final List<EntityUser> users;
  final bool active; // operational on/off — a disabled point's users cannot log in

  /// B-055 section ceiling HQ set on THIS entity (cascades to its subtree).
  /// Null = unrestricted; `{AGENT_ADMIN}` also reads as unrestricted.
  final Set<Capability>? allowedCapabilities;

  /// B-055: the caller USER's resolved capability set from `GET /entity/me`
  /// (own caps ∩ chain ceiling, wildcards expanded). Null on other reads.
  final Set<Capability>? effectiveCapabilities;
  /// PROD-090: the options HQ hid on this agent's pages (keys in `kHideableOptions`); null = not sent / unchanged.
  final List<String>? hiddenFeatures;
  /// PROD-090: from `/entity/me` — the hidden options resolved over the chain (this account and every agent above it).
  final List<String> effectiveHiddenFeatures;
  /// PROD-204: from `/entity/me`, for a user of HQ with chosen sections: the sections and buttons open to it (keys of
  /// `kHqSections`). Null = everything: a full admin, every other account, and a server from before.
  final List<String>? effectiveHqOptions;

  /// B-061: the caller's own ntfy push topic + base URL, returned only by
  /// `/entity/me` (empty when push is disabled server-side).
  final String pushToken;
  final String pushBaseUrl;

  /// PROD-107: on a shop found by a search across agents, the agent it is under (read-only; never sent back).
  final String hostName;

  /// From `/entity/me`: supplier (live) cards are switched on server-side
  /// (SUPPLIER_ENABLED). Gates everything about Al-Rabiaa's cards.
  final bool suppliersEnabled;

  /// From `/entity/me`: Asiacell's top-ups and bundles are switched on server-side (MASAL_ENABLED, PROD-057).
  final bool topUpsEnabled;

  const Entity({required this.id, required this.meta, this.profile, this.parent = '', required this.type, this.childrenIds = const [], this.productsIds = const [], this.users = const [], this.active = true, this.allowedCapabilities, this.effectiveCapabilities, this.hiddenFeatures, this.effectiveHiddenFeatures = const [], this.effectiveHqOptions, this.pushToken = '', this.pushBaseUrl = '', this.hostName = '', this.suppliersEnabled = false, this.topUpsEnabled = false});

  /// The users still in service — [users] minus the archived ones (UX-156).
  ///
  /// Reads that return a whole entity (`/entity/read`, `/entity/readwithchildren`)
  /// include archived users, because the server keeps the record. Every roster,
  /// user COUNT and "who operates this shop" lookup wants this list instead: a
  /// retired account showing up as a shop's operator, or padding an agent's user
  /// count, is the archive leaking into places it was supposed to disappear from.
  ///
  /// It is also what any list feeding an entity PUT must be built from — the
  /// server re-attaches archived users it does not see, and sending one back
  /// would risk resurrecting it.
  List<EntityUser> get liveUsers =>
      users.where((u) => !u.isArchived).toList(growable: false);

  /// The retired accounts, newest archive first — the archive screen's list.
  List<EntityUser> get archivedUsers {
    final rows = users.where((u) => u.isArchived).toList();
    rows.sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
    return rows;
  }

  factory Entity.fromJson(Map<String, dynamic> j) => Entity(
    id: j['id'] as String? ?? j['_id'] as String? ?? '',
    meta: EntityMeta.fromJson(j['meta'] as Map<String, dynamic>? ?? {}),
    profile: j['profile'] == null ? null : EntityProfile.fromJson(j['profile'] as Map<String, dynamic>),
    parent: j['parent'] as String? ?? '',
    type: EntityType.values.firstWhere((e) => e.name == (j['type'] as String? ?? 'INTESHAR'), orElse: () => EntityType.INTESHAR),
    childrenIds: (j['childrenIds'] as List<dynamic>?)?.cast<String>() ?? [],
    productsIds: (j['productsIds'] as List<dynamic>?)?.cast<String>() ?? [],
    users: (j['users'] as List<dynamic>?)?.map((u) => EntityUser.fromJson(u as Map<String, dynamic>)).toList() ?? [],
    active: j['active'] as bool? ?? true,
    allowedCapabilities: j['allowedCapabilities'] == null ? null : capabilitiesFromJson(j['allowedCapabilities']),
    effectiveCapabilities: j['effectiveCapabilities'] == null ? null : capabilitiesFromJson(j['effectiveCapabilities']),
    hiddenFeatures: (j['hiddenFeatures'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
    effectiveHiddenFeatures: (j['effectiveHiddenFeatures'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
    effectiveHqOptions: (j['effectiveHqOptions'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
    pushToken: j['pushToken'] as String? ?? '',
    pushBaseUrl: j['pushBaseUrl'] as String? ?? '',
    hostName: j['hostName'] as String? ?? '',
    suppliersEnabled: j['suppliersEnabled'] == true,
    topUpsEnabled: j['topUpsEnabled'] == true,
  );

  Map<String, dynamic> toJson({bool includeUsers = false}) {
    final m = <String, dynamic>{
      'id': id,
      'meta': meta.toJson(),
      'parent': parent.isEmpty ? null : parent,
      'type': type.name,
      'childrenIds': childrenIds,
      'productsIds': productsIds,
      'active': active,
    };
    if (profile != null) m['profile'] = profile!.toJson();
    // Omitted (null) = "no change" server-side; to clear a ceiling send {AGENT_ADMIN}.
    if (hiddenFeatures != null) m['hiddenFeatures'] = hiddenFeatures; // PROD-090 (HQ only — the server checks)
    if (allowedCapabilities != null) {
      m['allowedCapabilities'] = capabilitiesToJson(allowedCapabilities!);
    }
    if (includeUsers && users.isNotEmpty) {
      m['users'] = users.map((u) => u.toJson()).toList();
    }
    return m;
  }

  Entity copyWith({String? id, EntityMeta? meta, EntityProfile? profile, String? parent, EntityType? type, List<String>? childrenIds, List<String>? productsIds, List<EntityUser>? users, bool? active, Set<Capability>? allowedCapabilities, List<String>? hiddenFeatures}) => Entity(
    id: id ?? this.id,
    meta: meta ?? this.meta,
    profile: profile ?? this.profile,
    parent: parent ?? this.parent,
    type: type ?? this.type,
    childrenIds: childrenIds ?? this.childrenIds,
    productsIds: productsIds ?? this.productsIds,
    users: users ?? this.users,
    active: active ?? this.active,
    allowedCapabilities: allowedCapabilities ?? this.allowedCapabilities,
    effectiveCapabilities: effectiveCapabilities,
    hiddenFeatures: hiddenFeatures ?? this.hiddenFeatures,
    effectiveHiddenFeatures: effectiveHiddenFeatures,
    effectiveHqOptions: effectiveHqOptions,
    hostName: hostName,
  );
}
