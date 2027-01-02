import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/inventory/domain/batch_lock.dart';
import 'package:inteshar/features/inventory/domain/card_trace.dart';
import 'package:inteshar/features/inventory/domain/print_operation.dart';
import 'package:inteshar/features/inventory/domain/product.dart';
import 'package:inteshar/features/inventory/domain/sku_summary.dart';
import 'package:inteshar/features/inventory/domain/batch_withdraw_result.dart';
import 'package:inteshar/features/inventory/domain/stock_retire_result.dart';
import 'package:inteshar/features/inventory/domain/stock_transfer_result.dart';
import 'package:inteshar/features/inventory/domain/stock_withdraw_result.dart';
import 'package:inteshar/features/inventory/domain/voucher_batch.dart';
import 'package:inteshar/features/inventory/domain/voucher_import.dart';
import 'package:inteshar/features/pos/domain/pos_report_summary.dart';

/// B-086 pre-flight quote for a bulk sale (no money moves, no cards claimed).
class BulkQuote {
  /// Most cards sellable right now = min(limit, cap headroom, stock, affordable).
  final int maxAllowed;

  /// This account's configured per-request ceiling, before the other clamps.
  final int configuredLimit;
  final double unitPrice;
  final double total;

  /// Which constraint bound [maxAllowed]: LIMIT | CAP | STOCK | BALANCE | NONE.
  final String limitedBy;

  /// Cards still allowed by the rolling withdrawal cap (-1 = uncapped).
  final int capRemaining;
  final int available;

  const BulkQuote({
    this.maxAllowed = 1,
    this.configuredLimit = 1,
    this.unitPrice = 0,
    this.total = 0,
    this.limitedBy = 'NONE',
    this.capRemaining = -1,
    this.available = 0,
  });

  /// True when this account may sell more than one card per request.
  bool get bulkEnabled => configuredLimit > 1;

  factory BulkQuote.fromJson(Map<String, dynamic> j) => BulkQuote(
        maxAllowed: (j['maxAllowed'] as num?)?.toInt() ?? 1,
        configuredLimit: (j['configuredLimit'] as num?)?.toInt() ?? 1,
        unitPrice: (j['unitPrice'] as num?)?.toDouble() ?? 0,
        total: (j['total'] as num?)?.toDouble() ?? 0,
        limitedBy: j['limitedBy'] as String? ?? 'NONE',
        capRemaining: (j['capRemaining'] as num?)?.toInt() ?? -1,
        available: (j['available'] as num?)?.toInt() ?? 0,
      );
}

/// B-086 result of a bulk sale. Each card is a fully committed sale with its own
/// receipt — [sold] may be < [requested] if the pool drained (the rest was refunded).
class BulkDrawResult {
  final String batchRef;
  final int requested;
  final int sold;
  final String? shortfallReason;
  final double unitPrice;
  final double total;
  final List<RevealResult> cards;

  const BulkDrawResult({
    required this.batchRef,
    required this.requested,
    required this.sold,
    this.shortfallReason,
    this.unitPrice = 0,
    this.total = 0,
    this.cards = const [],
  });

  bool get isPartial => sold < requested;
}

/// Enriched voucher-reveal payload: the consumed product (PIN decrypted), the
/// per-store sequential receipt number, and the resolved main-agent + company logo
/// URLs the POS prints on the receipt.
class RevealResult {
  final Product product;
  final int receiptNo;

  /// B-054: the sale's PrintOperation id — confirmPrint reports the physical
  /// print outcome against it.
  final String? operationId;
  final String? agentLogoUrl;
  final String? companyLogoUrl;

  /// Telecom company name (Company.name resolved via ProductDefinition.companyId).
  final String? companyName;

  /// Human-readable category name (the ProductDefinition.name).
  final String? categoryName;

  /// A BeIN Premium card: whether the subscription went through (success | failed |
  /// pending); null for every other card.
  final String? beinStatus;

  /// PROD-057: a top-up (`recharge`) or `bundle` — the number it went to (+9647…); both null for a card, which has a
  /// code instead.
  final String? customerPhone;
  final String? kind;

  bool get isBundle => kind == 'bundle';
  const RevealResult({
    required this.product,
    this.receiptNo = 0,
    this.operationId,
    this.agentLogoUrl,
    this.companyLogoUrl,
    this.companyName,
    this.categoryName,
    this.beinStatus,
    this.customerPhone,
    this.kind,
  });
}

/// Who a BeIN Premium card is for. Sent in the request BODY (the query string is
/// logged server-side); the phone may be typed the local way (07…).
class SubscriberDetails {
  final String firstName;
  final String lastName;
  final String phone;
  final String beinProvinceId;
  const SubscriberDetails({
    required this.firstName,
    required this.lastName,
    required this.phone,
    required this.beinProvinceId,
  });

  Map<String, dynamic> toJson() => {
        'firstName': firstName,
        'lastName': lastName,
        'phone': phone,
        'beinProvinceId': beinProvinceId,
      };
}

/// A BeIN Connect province for the subscriber form ([id] goes back as beinProvinceId).
class BeinProvince {
  final String id;
  final String name;
  const BeinProvince({required this.id, required this.name});

  factory BeinProvince.fromJson(Map<String, dynamic> m) =>
      BeinProvince(id: '${m['id'] ?? ''}', name: m['name'] as String? ?? '');
}

/// One sellable (SKU × governorate) option on the POS draw-on-print screen: a voucher kind
/// the store can draw from its parent Main Agent's pool. [price] is the store's cost (its
/// parent's effective price), [available] is the pool count, and [affordable] is how many of
/// those the store's withdrawal limit can cover.
class SellableSku {
  final String sku;
  final String name;
  final String? companyName;
  final String? companyLogoUrl; // telecom company logo (for the Companies step)
  /// PROD-042: HQ's «الترتيب» for the company (lower first); 0 when unset or from an older server.
  final int companyOrder;
  /// PROD-084: HQ's «الترتيب» for the category (0 = unset — after the ordered ones).
  final int categoryOrder;
  final String? imageUrl;       // card-type artwork (ProductDefinition.imageUrl)
  final String? governorate; // null/"" = untagged (region-free)
  final num price;
  final int available;
  final int affordable;

  /// Bought from a supplier (Al-Rabiaa) at the moment of sale: there is no stock count — [available] is only a
  /// large number — and [affordable] is what the shop's normal balance covers, as for any other card.
  final bool live;

  /// A BeIN Premium card: the sale needs the subscriber's name, phone and BeIN province.
  final bool subscriberRequired;

  /// PROD-057: null = a card. `recharge` (credit) and `bundle` go straight to the customer's number: there is no card
  /// and no code. [amount] = what it gives by Asiacell's own list; the shop pays [price].
  final String? kind;
  final num? amount;

  /// The family a bundle belongs to («ماكس كارد»), with HQ's name and place for it.
  final String? groupKey;
  final String? groupName;
  final int groupOrder;

  bool get isTopUp => kind == 'recharge';
  bool get isBundle => kind == 'bundle';

  /// Sold to a customer's number, not as a card.
  bool get byNumber => isTopUp || isBundle;

  /// PROD-171: the shop can buy it for a customer's receiver and have it activated there.
  final bool activatable;
  /// PROD-177: HQ wants «بيع ونسخ» to copy this card's code alone, without the card's name in front.
  final bool copyCodeOnly;
  const SellableSku({
    required this.sku,
    required this.name,
    this.companyName,
    this.companyLogoUrl,
    this.companyOrder = 0,
    this.categoryOrder = 0,
    this.imageUrl,
    this.governorate,
    this.price = 0,
    this.available = 0,
    this.affordable = 0,
    this.live = false,
    this.subscriberRequired = false,
    this.kind,
    this.amount,
    this.groupKey,
    this.groupName,
    this.groupOrder = 0,
    this.activatable = false,
    this.copyCodeOnly = false,
  });

  factory SellableSku.fromJson(Map<String, dynamic> m) => SellableSku(
        sku: m['sku'] as String? ?? '',
        name: m['name'] as String? ?? '',
        companyName: m['companyName'] as String?,
        companyLogoUrl: m['companyLogoUrl'] as String?,
        companyOrder: (m['companyOrder'] as num?)?.toInt() ?? 0,
        categoryOrder: (m['categoryOrder'] as num?)?.toInt() ?? 0,
        imageUrl: m['imageUrl'] as String?,
        governorate: m['governorate'] as String?,
        price: (m['price'] as num?) ?? 0,
        available: (m['available'] as num?)?.toInt() ?? 0,
        affordable: (m['affordable'] as num?)?.toInt() ?? 0,
        live: m['live'] == true,
        subscriberRequired: m['subscriberRequired'] == true,
        kind: m['kind'] as String?,
        amount: m['amount'] as num?,
        groupKey: m['groupKey'] as String?,
        groupName: m['groupName'] as String?,
        groupOrder: (m['groupOrder'] as num?)?.toInt() ?? 0,
        activatable: m['activatable'] == true,
        copyCodeOnly: m['copyCodeOnly'] == true,
      );
}

class ProductRepository {
  final ApiClient _api;
  ProductRepository(this._api);

  /// Per-SKU rollup (counts per status + price) for an entity — one small,
  /// indexed aggregation that replaces downloading every voucher to group them.
  Future<List<SkuSummary>> summaryByEntity(String entityId) async {
    final response = await _api
        .get(Endpoints.productSummaryByEntity, params: {'entityId': entityId});
    return _api.unwrap(response, (d) {
      final list = d as List<dynamic>;
      return list
          .map((e) => SkuSummary.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  /// One page of a single SKU's vouchers for an entity (lazy expand).
  Future<List<Product>> readByEntityAndSku(
    String entityId,
    String sku, {
    int page = 0,
    int size = 50,
  }) async {
    final response = await _api.get(Endpoints.productReadByEntityAndSku, params: {
      'entityId': entityId,
      'sku': sku,
      'page': page,
      'size': size,
    });
    return _api.unwrap(response, (d) {
      final list = d as List<dynamic>;
      return list
          .map((e) => Product.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  Future<Product> create(Product product) async {
    final response =
        await _api.post(Endpoints.productCreate, data: product.toJson());
    return _api.unwrap(
        response, (d) => Product.fromJson(d as Map<String, dynamic>));
  }

  /// Bulk voucher import (HQ "الرفع"). Sends the parsed batch in chunks of [chunk]
  /// to `POST /api/inventory/product/batch` (the backend encrypts each PIN, dedups
  /// by serial, and bulk-inserts), aggregating the per-chunk results. [governorate]
  /// region-locks the vouchers; null leaves them region-free.
  ///
  /// One batch per FILE (2026-09-29): the first chunk opens the batch and the
  /// server returns its id; every later chunk passes that id back and is appended.
  /// A 6,500-row file used to become seven batches — one per request — and every
  /// per-batch operation (pause, withdraw, delete, export, the uploads report)
  /// then had to be done seven times. [batchId] lets a retry continue the batch
  /// the failed attempt had already opened.
  ///
  /// UX-85: a chunk that fails after an earlier one succeeded throws a
  /// [PartialImportException] carrying the counts so far — the vouchers from the
  /// successful chunks are already on the server, owned and sellable, so the
  /// caller must report them rather than a flat failure. Failing on the FIRST
  /// chunk rethrows unchanged: nothing landed, and there is nothing to reconcile.
  Future<BatchImportResult> batchImport({
    required String definitionId,
    required String ownerId,
    String? governorate,
    required String type,
    required List<ParsedVoucher> vouchers,
    int chunk = 1000,
    int from = 0,
    String? batchId,
    void Function(int done, int total)? onProgress,
  }) async {
    var agg = const BatchImportResult();
    var sent = from;
    var openBatch = batchId;
    for (var i = from; i < vouchers.length; i += chunk) {
      final end = (i + chunk) < vouchers.length ? (i + chunk) : vouchers.length;
      final slice = vouchers.sublist(i, end);
      final body = <String, dynamic>{
        'definitionId': definitionId,
        'ownerId': ownerId,
        'type': type,
        if (governorate != null && governorate.isNotEmpty)
          'governorate': governorate,
        'batchId': ?openBatch,
        'vouchers': slice
            .map((v) => {
                  'serialNumber': v.serial,
                  'pin': v.pin,
                  if (v.expiry != null) 'expiryDate': v.expiry,
                  if (v.label != null) 'label': v.label,
                })
            .toList(),
      };
      try {
        final response = await _api.post(Endpoints.productBatch, data: body);
        final res = _api.unwrap(response,
            (d) => BatchImportResult.fromJson(d as Map<String, dynamic>));
        agg = agg.merge(res);
        sent = end;
        // Chunk 1 opened the batch; everything after appends to it.
        openBatch ??= res.batchIds.isNotEmpty ? res.batchIds.first : null;
      } catch (e) {
        if (agg.isEmpty) rethrow;
        throw PartialImportException(
          partial: agg,
          cause: e,
          sentRows: sent,
          totalRows: vouchers.length,
          batchId: openBatch,
        );
      }
      onProgress?.call(end, vouchers.length);
    }
    return agg;
  }

  Future<List<Product>> readByEntity(String entityId) async {
    final response = await _api
        .get(Endpoints.productReadByEntity, params: {'entityId': entityId});
    return _api.unwrap(response, (d) {
      final list = d as List<dynamic>;
      return list
          .map((e) => Product.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  Future<Product> read(String id) async {
    final response =
        await _api.get(Endpoints.productRead, params: {'id': id});
    return _api.unwrap(
        response, (d) => Product.fromJson(d as Map<String, dynamic>));
  }

  /// Draw-on-print: the SKUs this entity can sell from its parent Main Agent's pool — each
  /// with the store's cost, the pool's available count, and how many its withdrawal limit
  /// can afford. Pass [entityId] to view another account (HQ/ancestor); omit for the
  /// caller's own. Calls `GET /api/inventory/product/sellable`.
  ///
  /// `live` tells the server what this app can sell besides uploaded cards: 1 = the supplier's cards (PROD-133), 2 = also
  /// top-ups and bundles that go to a customer's number (PROD-057). An app that doesn't say so is never sent them.
  Future<List<SellableSku>> sellable({String? entityId}) async {
    final response = await _api.get(Endpoints.productSellable, params: {
      if (entityId != null && entityId.isNotEmpty) 'entityId': entityId,
      'live': 2,
    });
    return _api.unwrap(response, (d) {
      final list = (d as List<dynamic>? ?? const []);
      return list
          .map((e) => SellableSku.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  /// Draw + sell one voucher of [sku] (optional [governorate] bucket) from the parent pool:
  /// atomic claim + per-tier withdrawal-limit debit, returns the decrypted PIN + receipt
  /// (same shape as a reveal). [clientRef] is a per-attempt idempotency key so a retry over
  /// a flaky link returns the SAME sale instead of burning a second card.
  /// Calls `POST /api/inventory/product/draw`.
  /// A BeIN Premium card also needs [subscriber].
  Future<RevealResult> draw({
    required String sku,
    String? governorate,
    String? clientRef,
    SubscriberDetails? subscriber,
  }) async {
    final response = await _api.post(Endpoints.productDraw, data: subscriber?.toJson(), params: {
      'sku': sku,
      if (governorate != null && governorate.isNotEmpty) 'governorate': governorate,
      if (clientRef != null && clientRef.isNotEmpty) 'clientRef': clientRef,
    });
    _throwIfProcessing(response);
    return _api.unwrap(response, _revealFromJson);
  }

  /// PROD-057: whether the customer's number [phone] takes this top-up or bundle. Asked before the sale: nothing is
  /// sold or charged. Throws when it cannot be known now (`CHECK_FAILED`), or the item is not sold here any more.
  Future<bool> checkNumber({required String sku, required String phone}) async {
    final response = await _api.post(Endpoints.liveCheck, data: {'sku': sku, 'phone': phone});
    return _api.unwrap(response, (d) => (d as Map?)?['accepted'] == true);
  }

  /// PROD-057: sells a top-up or bundle to the customer's number [phone]. It has no code: the credit is on the number.
  /// [clientRef] as in [draw]. The number travels in the body only, which is never logged.
  Future<RevealResult> topUp({required String sku, required String phone, required String clientRef}) async {
    final response =
        await _api.post(Endpoints.productDraw, data: {'phone': phone}, params: {'sku': sku, 'clientRef': clientRef});
    _throwIfProcessing(response);
    return _api.unwrap(response, _revealFromJson);
  }

  /// A supplier (live) sale the supplier has not confirmed comes back 202 with no card.
  /// It is NOT a sale to print: surface it as an error the sheet explains, so the
  /// operator neither sells the card again nor treats it as failed (see posSaleFailure).
  static void _throwIfProcessing(Response<dynamic> response) {
    final body = response.data;
    final status = body is Map ? (body['status'] as num?)?.toInt() : null;
    if (response.statusCode == 202 || status == 202) {
      final message = body is Map ? body['message'] as String? : null;
      throw ApiException(message ?? 'SALE_PROCESSING', 202, body);
    }
  }

  /// Recover a drawn voucher whose response was lost: re-returns the SAME PIN + receipt for
  /// the seller, never a new card or debit. Looks up by the idempotency [clientRef]
  /// (preferred) or the [productId] from a partial response.
  /// Calls `POST /api/inventory/product/draw/recover`.
  Future<RevealResult> drawRecover({String? clientRef, String? productId}) async {
    final response = await _api.post(Endpoints.productDrawRecover, params: {
      if (clientRef != null && clientRef.isNotEmpty) 'clientRef': clientRef,
      if (productId != null && productId.isNotEmpty) 'productId': productId,
    });
    _throwIfProcessing(response);
    return _api.unwrap(response, _revealFromJson);
  }

  /// B-086 pre-flight for a bulk sale — moves NO money and claims NO cards. Tells the
  /// POS the most cards sellable right now and which constraint bound it.
  Future<BulkQuote> bulkQuote({
    required String sku,
    String? governorate,
    int qty = 1,
  }) async {
    final r = await _api.get(Endpoints.productBulkQuote, params: {
      'sku': sku,
      if (governorate != null && governorate.isNotEmpty) 'governorate': governorate,
      'qty': qty,
    });
    return _api.unwrap(r, (d) => BulkQuote.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// B-086: sell [qty] cards of one SKU in a single guarded request. [batchRef] is the
  /// batch idempotency key — replaying it re-serves the SAME cards, never a second charge.
  Future<BulkDrawResult> drawBulk({
    required String sku,
    String? governorate,
    required int qty,
    required String batchRef,
  }) async {
    final r = await _api.post(Endpoints.productDrawBulk, params: {
      'sku': sku,
      if (governorate != null && governorate.isNotEmpty) 'governorate': governorate,
      'qty': qty,
      'batchRef': batchRef,
    });
    return _api.unwrap(r, (d) => _bulkFromJson(d));
  }

  /// Recover a whole bulk sale whose response was lost (app killed mid-print).
  Future<BulkDrawResult> drawRecoverBatch(String batchRef) async {
    final r = await _api.post(Endpoints.productDrawRecoverBatch, params: {'batchRef': batchRef});
    return _api.unwrap(r, (d) => _bulkFromJson(d));
  }

  BulkDrawResult _bulkFromJson(dynamic d) {
    final m = (d as Map).cast<String, dynamic>();
    return BulkDrawResult(
      batchRef: m['batchRef'] as String? ?? '',
      requested: (m['requested'] as num?)?.toInt() ?? 0,
      sold: (m['sold'] as num?)?.toInt() ?? 0,
      shortfallReason: m['shortfallReason'] as String?,
      unitPrice: (m['unitPrice'] as num?)?.toDouble() ?? 0,
      total: (m['total'] as num?)?.toDouble() ?? 0,
      cards: ((m['cards'] as List?) ?? const [])
          .map((e) => _revealFromJson(e))
          .toList(),
    );
  }

  RevealResult _revealFromJson(dynamic d) {
    final m = d as Map<String, dynamic>;
    return RevealResult(
      product: Product.fromJson(m['product'] as Map<String, dynamic>? ?? {}),
      receiptNo: (m['receiptNo'] as num?)?.toInt() ?? 0,
      operationId: m['operationId'] as String?,
      agentLogoUrl: m['agentLogoUrl'] as String?,
      companyLogoUrl: m['companyLogoUrl'] as String?,
      companyName: m['companyName'] as String?,
      categoryName: m['categoryName'] as String?,
      beinStatus: m['beinStatus'] as String?,
      customerPhone: m['customerPhone'] as String?,
      kind: m['kind'] as String?,
    );
  }

  /// BeIN Connect provinces for a premium card's subscriber form.
  /// Calls `GET /api/live/bein-provinces`.
  Future<List<BeinProvince>> beinProvinces() async {
    final response = await _api.get(Endpoints.liveBeinProvinces);
    return _api.unwrap(response, (d) => ((d as List?) ?? const [])
        .map((e) => BeinProvince.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  /// Print-operations (sales) for the inspection screen. HQ may pass [storeId] to
  /// scope to one store (omit for all); other roles are scoped server-side to self.
  /// [q] matches a voucher serial (substring) or an exact receipt number.
  Future<List<PrintOperation>> printOperations({
    String? storeId,
    String? q,
    String? from, // YYYY-MM-DD Baghdad-local day (inclusive), B-054
    String? to,
    int page = 0,
    int size = 50,
  }) async {
    final response = await _api.get(Endpoints.productPrintOperations, params: {
      if (storeId != null && storeId.isNotEmpty) 'storeId': storeId,
      if (q != null && q.isNotEmpty) 'q': q,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
      'page': page,
      'size': size,
    });
    return _api.unwrap(response, (d) {
      final list = d as List<dynamic>;
      return list
          .map((e) => PrintOperation.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  /// PROD-207, HQ: every card with exactly this serial number (as a rule one or none): its upload, where it is now, and
  /// the shop that sold it.
  Future<List<CardTrace>> traceCard(String serial) async {
    final response = await _api.get(Endpoints.productTrace, params: {'serial': serial});
    return _api.unwrap(response,
        (d) => [for (final e in d as List) CardTrace.fromJson(Map<String, dynamic>.from(e as Map))]);
  }

  /// UX-50: the TOTALS for one window of [printOperations] — cards, money, the
  /// per-category breakdown and the unpriced / not-printed counts — as a single
  /// request. Filtered and scoped identically to the feed, so the figures always
  /// describe exactly the rows the feed would list.
  ///
  /// [storeId] is HQ-only; every other caller is pinned server-side to its own
  /// store, so a POS session must not send it.
  Future<PosReportSummary> printOperationsSummary({
    String? storeId,
    String? q,
    String? from, // YYYY-MM-DD Baghdad-local day (inclusive)
    String? to,
  }) async {
    final response =
        await _api.get(Endpoints.productPrintOperationsSummary, params: {
      if (storeId != null && storeId.isNotEmpty) 'storeId': storeId,
      if (q != null && q.isNotEmpty) 'q': q,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
    });
    return _api.unwrap(response,
        (d) => PosReportSummary.fromJson(Map<String, dynamic>.from(d as Map)));
  }

  /// Resolves an in-flight print: PRINTED when [printed] is true, else
  /// FAILED_PRINTING. Never returns a PIN.
  /// [via] = 'COPY' (PROD-074) when the sold PINs were copied/shared as text instead of
  /// printed; omitted means paper, as every release before it.
  Future<void> confirmPrint(String id, {required bool printed, String? via}) async {
    await _api.post(Endpoints.productConfirmPrint,
        params: {'id': id, 'printed': printed, 'via': ?via});
  }

  /// Corrects a single voucher's status (HQ only).
  ///
  /// Only AVAILABLE and DAMAGED are accepted; the server refuses to move a sold
  /// voucher, whose code is already in a customer's hands. Never returns a PIN.
  /// `POST /api/inventory/product/setStatus?id=&status=`.
  Future<Product> setStatus(String id, ProductStatus status) async {
    final response = await _api.post(
      Endpoints.productSetStatus,
      params: {'id': id, 'status': status.name},
    );
    return _api.unwrap(
        response, (d) => Product.fromJson(d as Map<String, dynamic>));
  }

  /// Replaces the code on a voucher that is still available (HQ only).
  ///
  /// The server re-encrypts it and never echoes it back.
  /// `POST /api/inventory/product/setPin?id=` with `{pin}`.
  Future<Product> setPin(String id, String pin) async {
    final response = await _api.post(
      Endpoints.productSetPin,
      params: {'id': id},
      data: {'pin': pin},
    );
    return _api.unwrap(
        response, (d) => Product.fromJson(d as Map<String, dynamic>));
  }

  /// Lists all voucher batches (newest first). The endpoint is HQ-only and
  /// returns every batch the platform admin manages, so no owner filter is sent.
  /// Calls `GET /api/inventory/batches`.
  /// PROD-083: the batches uploaded for the signed-in main agent (HQ gets every batch), read-only.
  Future<List<VoucherBatch>> listMyBatches() async {
    final response = await _api.get(Endpoints.productBatchesMine);
    return _api.unwrap(response, (d) => [
          for (final e in d as List<dynamic>) VoucherBatch.fromJson(e as Map<String, dynamic>),
        ]);
  }

  Future<List<VoucherBatch>> listBatches() async {
    final response = await _api.get(Endpoints.productBatches);
    return _api.unwrap(response, (d) {
      final list = d as List<dynamic>;
      return list
          .map((e) => VoucherBatch.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  /// Pauses or resumes a batch via the single toggle endpoint.
  /// `POST /api/inventory/batch/pause?batchId=&paused=` (paused true/false).
  Future<void> pauseBatch(String batchId, {required bool pause}) async {
    final response = await _api.post(
      Endpoints.productBatchPause,
      params: {'batchId': batchId, 'paused': pause},
    );
    _api.unwrap(response, (_) {});
  }

  /// Deletes all AVAILABLE vouchers in a batch.
  /// The backend rejects with 409 when any voucher in the batch is already
  /// PRINTED (sold), so [VoucherBatch.canDelete] should be checked first.
  Future<void> deleteBatch(String batchId, {String? totp}) async {
    await _api.delete(Endpoints.productBatchDelete, params: _withCode(batchId, totp));
  }

  /// PROD-212: [totp] is the code of the user who locked the buttons ([batchLock]), whoever is signed in.
  static Map<String, dynamic> _withCode(String batchId, String? totp) =>
      {'batchId': batchId, if (totp != null && totp.isNotEmpty) 'totp': totp};

  /// PROD-212: whether an upload's export, withdraw and delete ask for a code, and whose.
  Future<BatchLock> batchLock() async => _lock(await _api.get(Endpoints.productBatchLock));

  /// PROD-212: the signed-in user locks the three buttons with its own code, or opens them again.
  Future<BatchLock> setBatchLock({required bool on, required String totp}) async =>
      _lock(await _api.post(Endpoints.productBatchLock, data: {'on': on, 'totp': totp}));

  BatchLock _lock(Response<dynamic> r) => _api.unwrap(r, (d) => BatchLock.fromJson(d as Map<String, dynamic>));

  /// Pulls [count] still-sellable vouchers of one SKU back from an agent's
  /// warehouse to HQ (C-09 — the reallocation removed in B-051).
  ///
  /// Returns how many actually moved, which can be fewer than asked: the agent may
  /// hold fewer, or some may have sold between looking and pressing.
  /// `POST /api/inventory/withdraw`.
  Future<StockWithdrawResult> withdrawStock({
    required String fromEntityId,
    required String sku,
    String? governorate,
    required int count,
  }) async {
    final response = await _api.post(Endpoints.productWithdrawStock, params: {
      'fromEntityId': fromEntityId,
      'sku': sku,
      if (governorate != null && governorate.isNotEmpty) 'governorate': governorate,
      'count': count,
    });
    return _api.unwrap(
        response, (d) => StockWithdrawResult.fromJson(d as Map<String, dynamic>));
  }

  /// Takes [count] sellable vouchers of one SKU out of circulation for good
  /// (C-19 — "اخراج من السستم بشكل نهائي").
  ///
  /// Not a delete: the cards move to a terminal non-sellable state under HQ, keep
  /// their code and history, and can be put back with [restoreRetired]. Needs the
  /// operator's authenticator code like every other irreversible action.
  /// `POST /api/inventory/retire`.
  Future<StockRetireResult> retireStock({
    required String fromEntityId,
    required String sku,
    String? governorate,
    required int count,
    String? totp,
  }) async {
    final response = await _api.post(Endpoints.productRetireStock, params: {
      'fromEntityId': fromEntityId,
      'sku': sku,
      if (governorate != null && governorate.isNotEmpty)
        'governorate': governorate,
      'count': count,
      if (totp != null && totp.isNotEmpty) 'totp': totp,
    });
    return _api.unwrap(
        response, (d) => StockRetireResult.fromJson(d as Map<String, dynamic>));
  }

  /// Moves stock straight from one agent's warehouse to another
  /// (C-19 — "تحويل لوكيل اخر"). `POST /api/inventory/transfer`.
  ///
  /// No authenticator code, unlike [retireStock]: a transfer can be transferred
  /// back, and the step-up is reserved for what cannot be undone. The server
  /// sends only what the destination could sell, so `moved` may be short — or
  /// zero — without the agent being out of stock.
  Future<StockTransferResult> transferStock({
    required String fromEntityId,
    required String toEntityId,
    required String sku,
    String? governorate,
    required int count,
  }) async {
    final response = await _api.post(Endpoints.productTransferStock, params: {
      'fromEntityId': fromEntityId,
      'toEntityId': toEntityId,
      'sku': sku,
      if (governorate != null && governorate.isNotEmpty)
        'governorate': governorate,
      'count': count,
    });
    return _api.unwrap(response,
        (d) => StockTransferResult.fromJson(d as Map<String, dynamic>));
  }

  /// Puts one retire action's cards back with the account they came from.
  /// `POST /api/inventory/retire/restore`.
  Future<RetiredLot> restoreRetired(String retireRef, {String? totp}) async {
    final response = await _api.post(Endpoints.productRetireRestore, params: {
      'retireRef': retireRef,
      if (totp != null && totp.isNotEmpty) 'totp': totp,
    });
    return _api.unwrap(
        response, (d) => RetiredLot.fromJson(d as Map<String, dynamic>));
  }

  /// The retire actions HQ can still undo, newest first.
  /// `GET /api/inventory/retired`.
  Future<List<RetiredLot>> retiredLots() async {
    final response = await _api.get(Endpoints.productRetiredLots);
    return _api.unwrap(
      response,
      (d) => (d as List<dynamic>)
          .map((e) => RetiredLot.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Withdraws (reclaims) all still-AVAILABLE vouchers in a batch back to the
  /// batch origin (HQ), regardless of which descendant currently holds them.
  /// PRINTED (sold) vouchers are tallied but never blocked — only AVAILABLE
  /// codes move. Returns counts of [reclaimed], [used], and [total] so the
  /// caller can surface a meaningful summary.
  /// Calls `POST /api/inventory/batch/withdraw?batchId=`. HQ-only.
  Future<BatchWithdrawResult> withdrawBatch(String batchId, {String? totp}) async {
    final response = await _api.post(Endpoints.productBatchWithdraw, params: _withCode(batchId, totp));
    return _api.unwrap(
      response,
      (d) => BatchWithdrawResult.fromJson(d as Map<String, dynamic>),
    );
  }

  /// Downloads the TXT list of a batch's unsold cards (raw bytes, not JSON). It carries no PINs (PROD-167).
  /// Uses [ApiClient.getBytes] with ResponseType.bytes. HQ-only.
  Future<Uint8List> exportBatchTxt(String batchId, {String? totp}) =>
      _api.getBytes(Endpoints.productBatchExport, params: _withCode(batchId, totp));
}
