import 'package:inteshar/core/api/api_exception.dart';

/// What to tell the operator when a sale attempt (`/product/draw`,
/// `/product/draw/bulk`) did not come back with a card (UX-62).
///
/// A 402 (no withdrawal limit left), a 409 (pool empty) and a plain timeout all
/// used to render as the same red sentence, which hid the only distinction that
/// matters at the counter:
///
/// * the **server answered** — nothing was claimed, nothing was debited, the
///   card is still there and the operator can fix the cause and sell again;
/// * **no answer came back** — the draw is atomic server-side, so the card may
///   ALREADY be sold and the code is sitting in a response that never arrived.
///
/// In the second case the sheet's per-attempt `clientRef` makes a retry re-serve
/// that same sale rather than burning a second card — but nothing on screen ever
/// said so, and nothing told the operator that a card they walked away from is
/// findable in التقارير.
class PosSaleFailure {
  /// True when the request may have reached the server, so the sale's outcome is
  /// genuinely unknown to the app.
  final bool outcomeUnknown;

  /// One line naming what happened.
  final String headline;

  /// One or two lines naming what to do about it.
  final String detail;

  const PosSaleFailure({
    required this.outcomeUnknown,
    required this.headline,
    required this.detail,
  });
}

/// Classifies a failed sale attempt.
///
/// [friendly] is the app-wide `friendlyError(e, context)` text; it carries the
/// backend's own message for the statuses that have one worth showing, so it is
/// used verbatim as the headline whenever the server actually answered.
PosSaleFailure posSaleFailure(
  Object? e, {
  required bool ar,
  required String friendly,
}) {
  final live = supplierSaleFailure(e, ar: ar);
  if (live != null) return live;
  final status = ApiException.from(e)?.statusCode;

  // No status at all = a timeout, a dropped connection, or an unparsable
  // response: the request may well have been served. 5xx is the same story —
  // a gateway or a crash after the card was claimed looks identical from here.
  final unknown = status == null || status >= 500;

  if (!unknown) {
    return PosSaleFailure(
      outcomeUnknown: false,
      headline: friendly,
      detail: ar
          ? 'لم تُبَع أي بطاقة ولم يُخصم أي مبلغ. عالج السبب ثم أعد المحاولة.'
          : 'No card was sold and nothing was charged. Fix the cause, then try again.',
    );
  }

  return PosSaleFailure(
    outcomeUnknown: true,
    headline: ar
        ? 'لم يصل رد من الخادم — قد تكون البطاقة قد بيعت فعلاً.'
        : 'No answer from the server — the card may already be sold.',
    detail: ar
        ? 'اضغط "أعد المحاولة": ستُعاد نفس العملية ولن تُخصم بطاقة ثانية. '
            'إذا خرجت من هذه الشاشة، ابحث عن العملية في تبويب التقارير وأعد طباعتها من هناك.'
        : 'Tap Retry: it re-serves the SAME sale — it cannot charge you twice. '
            'If you leave this screen, look the sale up in the التقارير (Reports) tab and reprint it from there.',
  );
}

/// A supplier's sale did not go through after all, and its money is back in the shop's balance.
bool saleGivenBack(Object? e) => ApiException.from(e)?.message.trim().startsWith('SALE_FAILED') ?? false;

/// Supplier (live) sales answer with a code at the start of the message
/// (`AGENT_STOCK_EMPTY — …`). The backend text is English; the counter needs Arabic and
/// one exact instruction, so each code gets its own words here. Null for anything
/// that is not one of them.
///
/// `SALE_PROCESSING` (HTTP 202) is the one that matters most: the supplier was asked
/// and did not answer for certain. The sale's charges are held, the card may still
/// arrive, and selling it again could buy a second one — so it is "outcome unknown",
/// and Retry (same clientRef) is the way to see the code once it lands.
PosSaleFailure? supplierSaleFailure(Object? e, {required bool ar}) {
  final api = ApiException.from(e);
  if (api == null) return null;
  final code = RegExp(r'^[A-Z_]+').stringMatch(api.message.trim()) ?? '';
  const nothingSoldAr = 'لم تُبَع أي بطاقة ولم يُخصم أي مبلغ.';
  const nothingSoldEn = 'No card was sold and nothing was charged.';
  PosSaleFailure answered(String headAr, String headEn, String nextAr, String nextEn) => PosSaleFailure(
        outcomeUnknown: false,
        headline: ar ? headAr : headEn,
        detail: ar ? '$nothingSoldAr $nextAr' : '$nothingSoldEn $nextEn',
      );
  switch (code) {
    case 'SALE_PROCESSING':
      return PosSaleFailure(
        outcomeUnknown: true,
        headline: ar ? 'المورّد لم يؤكد هذا البيع بعد.' : 'The supplier has not confirmed this sale yet.',
        detail: ar
            ? 'لا تبع البطاقة مرة ثانية. اضغط "أعد المحاولة" بعد دقيقة لعرض الكود إن اكتمل، '
                'أو تابعها لاحقاً من تبويب التقارير. لن تُحسب عليك مرتين.'
            : 'Do not sell it again. Tap Retry in a minute to show the code once it completes, '
                'or follow it up in the Reports tab. It is never charged twice.',
      );
    case 'AGENT_STOCK_EMPTY':
      // PROD-133: the shop has the balance; it is its main agent that has none of these cards left to sell.
      return answered('نفدت هذه البطاقة لدى وكيلك الرئيسي.', 'Your main agent has run out of this card.',
          'أخبر وكيلك، أو بِع بطاقة أخرى.', 'Tell your agent, or sell another card.');
    case 'NOT_ON_SALE':
      // PROD-133: HQ took the card, or its company, off sale for this shop since the list was loaded.
      return answered('هذه البطاقة غير معروضة للبيع حالياً.', 'This card is not on sale right now.',
          'اسحب القائمة للأسفل لتحديثها.', 'Pull the list down to refresh it.');
    case 'OUT_OF_STOCK':
      return answered('نفدت هذه البطاقة لدى المورّد.', 'The supplier has run out of this card.',
          'جرّب بطاقة أخرى أو أعد المحاولة لاحقاً.', 'Try another card or try again later.');
    case 'SUPPLIER_FAILED':
      return answered('تعذّر على المورّد إتمام هذا البيع.', 'The supplier could not complete this sale.',
          'أعد المحاولة.', 'Try again.');
    case 'SUPPLIER_BUSY':
      // PROD-133: the supplier's limit of cards of one product reserved at once. Nothing is wrong with the card.
      return answered('المورّد مشغول بهذه البطاقة الآن.', 'The supplier is busy with this card right now.',
          'أعد المحاولة بعد دقيقة.', 'Try again in a minute.');
    case 'SUPPLIER_OFF':
      return answered('هذه البطاقة غير متاحة حالياً.', 'This card is not available right now.', '', '');
    case 'SALE_FAILED':
      return answered('لم تتم هذه العملية وأُعيد المبلغ.', 'This sale did not go through and was refunded.',
          'يمكنك البيع من جديد.', 'You can sell it again.');
    case 'SUBSCRIBER_REQUIRED':
      return answered('بيانات مشترك BeIN ناقصة.', 'The BeIN subscriber details are incomplete.',
          'أكمل الاسم ورقم الهاتف والمحافظة ثم أعد المحاولة.', 'Fill in the name, phone number and province, then try again.');
    case 'SUBSCRIBER_REJECTED':
      // BeIN's own reason, as Nojoom passed it on (English), so the operator can fix it.
      final reason = RegExp(r'subscriber: (.+?)\. Nothing was charged').firstMatch(api.message)?.group(1)?.trim();
      return answered('رفضت BeIN بيانات المشترك.', 'BeIN turned down the subscriber details.',
          'تأكد من رقم هاتف الزبون ثم أعد المحاولة.${reason == null ? '' : ' ($reason)'}',
          'Check the customer\'s phone number, then try again.${reason == null ? '' : ' ($reason)'}');
    case 'BEIN_UNAVAILABLE':
      return answered('خدمة BeIN لا تستجيب الآن.', 'BeIN is not answering right now.',
          'أعد المحاولة بعد دقيقة.', 'Try again in a minute.');
  }
  return null;
}
