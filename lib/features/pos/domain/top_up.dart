import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart' show SellableSku;
import 'package:inteshar/features/pos/domain/sale_error.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart';

// PROD-057: Asiacell's credit top-ups and bundles on the POS. They go straight to the customer's number: there is no
// card and no code, and what a customer received cannot be taken back. So the number is checked before anything is sold,
// read back to the customer in large digits, and a sale nobody has answered for is waited for, never made again.

/// An Asiacell number as the server takes it (`+96477XXXXXXXX`), or null when [raw] is not one.
String? asiacellNumber(String? raw) {
  final n = e164IraqiMobile(raw);
  return n != null && n.startsWith('+96477') ? n : null;
}

/// What is wrong with the number typed so far; null while it is empty, not finished, or right.
String? numberProblem(String raw, {required bool ar}) {
  if (asiacellNumber(raw) != null) return null;
  final typed = westernDigits(raw).replaceAll(RegExp(r'[\s\-()]'), '');
  if (typed.isEmpty) return null;
  if (!RegExp(r'^\+?\d*$').hasMatch(typed)) return ar ? 'اكتب أرقاماً فقط' : 'Digits only';
  final local = typed.replaceFirst(RegExp(r'^(\+|00)'), '').replaceFirst(RegExp(r'^964'), '').replaceFirst(RegExp(r'^0'), '');
  // «07», «+964», «9» … may still become an Asiacell number.
  if (local.length >= 2 && !local.startsWith('77') && !'964'.startsWith(local)) {
    return ar ? 'رقم آسياسيل يبدأ بـ 077' : 'An Asiacell number starts with 077';
  }
  return local.length > 10 ? (ar ? 'الرقم أطول من 11 مرتبة' : 'The number has more than 11 digits') : null;
}

/// The number as people read it out: `0770 000 0000`. A masked one, or anything else, comes back as it is.
String spokenNumber(String number) {
  final m = RegExp(r'^\+964(\d{3})(\d{3})(\d{4})$').firstMatch(number.trim());
  return m == null ? number.trim() : '0${m[1]} ${m[2]} ${m[3]}';
}

/// The supplier's number for a sale is 30 characters long: on the screen its two ends are enough to compare.
String shortReference(String reference) =>
    reference.length <= 12 ? reference : '${reference.substring(0, 4)}…${reference.substring(reference.length - 4)}';

// ── What a company sells ─────────────────────────────────────────────────────

/// The parts a company's list is shown in, in this order.
enum PosPart {
  cards,
  topUps,
  bundles;

  static PosPart of(SellableSku s) => s.isTopUp ? topUps : s.isBundle ? bundles : cards;

  String label(bool ar) => switch (this) {
        cards => ar ? 'بطاقات' : 'Cards',
        topUps => ar ? 'تعبئة رصيد' : 'Top-up',
        bundles => ar ? 'باقات' : 'Bundles',
      };

  /// What the shop does in this part.
  String prompt(bool ar) => switch (this) {
        cards => ar ? 'اختر نوع البطاقة' : 'Choose a card type',
        topUps => ar ? 'اختر المبلغ' : 'Choose the amount',
        bundles => ar ? 'اختر نوع الباقة' : 'Choose a kind of bundle',
      };
}

/// The parts [rows] come in: a company that only sells cards has one, and shows no bar.
List<PosPart> posParts(List<SellableSku> rows) =>
    [for (final part in PosPart.values) if (rows.any((s) => PosPart.of(s) == part)) part];

/// A family of bundles («ماكس كارد») with HQ's name, picture and place for it.
class BundleFamily {
  final String key;
  final String name;
  final String? imageUrl;
  final int order;
  final List<SellableSku> bundles;

  const BundleFamily({required this.key, required this.name, this.imageUrl, this.order = 0, this.bundles = const []});

  String title(bool ar) => name.isNotEmpty ? name : (ar ? 'باقات أخرى' : 'Other bundles');
}

/// What tells [bundle] from the others of its family: «50 GB شهرية» of «فري سوشيال 50 GB شهرية».
String bundleWords(SellableSku bundle) {
  final name = bundle.name.trim();
  for (final family in [bundle.groupKey, bundle.groupName]) {
    final words = (family ?? '').trim();
    if (words.isNotEmpty && name.startsWith('$words ')) return name.substring(words.length).trim();
  }
  return name;
}

/// The bundles in [rows] by family, in HQ's order; the ones with no family come last.
List<BundleFamily> bundleFamilies(List<SellableSku> rows) {
  final byKey = <String, List<SellableSku>>{};
  for (final s in rows) {
    if (s.isBundle) byKey.putIfAbsent((s.groupKey ?? '').trim(), () => []).add(s);
  }
  final families = [
    for (final MapEntry(:key, value: bundles) in byKey.entries)
      BundleFamily(
        key: key,
        name: (bundles.first.groupName ?? '').trim(),
        imageUrl: bundles.first.groupImageUrl,
        order: bundles.first.groupOrder,
        bundles: bundles,
      ),
  ];
  int last(BundleFamily f) => f.key.isEmpty ? 1 : 0;
  return families
    ..sort((a, b) {
      final byLast = last(a).compareTo(last(b));
      if (byLast != 0) return byLast;
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
    });
}

// ── What went wrong ──────────────────────────────────────────────────────────

/// Why a top-up or bundle was not sold, in the shop's words. The answers of a card's sale speak of cards and codes,
/// which these do not have (see [posSaleFailure]).
///
/// [PosSaleFailure.outcomeUnknown] = nobody has said whether it went through: it may still reach the customer, so it is
/// never sold again meanwhile.
PosSaleFailure topUpFailure(Object? e, {required bool ar, required String friendly, bool bundle = false}) {
  final api = ApiException.from(e);
  final status = api?.statusCode;
  final code = api == null ? '' : RegExp(r'^[A-Z_]+').stringMatch(api.message.trim()) ?? '';
  if (code == 'SALE_PROCESSING' || status == null || (status >= 500 && code != 'CHECK_FAILED')) {
    return PosSaleFailure(
      outcomeUnknown: true,
      headline: ar ? 'بانتظار التأكيد' : 'Waiting for confirmation',
      detail: ar
          ? 'لم يصل جواب آسياسيل بعد. لا تبعها مرة ثانية: قد تصل إلى الزبون. المبلغ محجوز من رصيدك، ويرجع إليك إن لم تتم.'
          : 'Asiacell has not answered yet. Do not sell it again: it may still reach the customer. The amount is held from '
              'your balance and comes back to you if it does not go through.',
    );
  }
  final nothing = ar ? 'لم يُبع شيء ولم يُخصم أي مبلغ.' : 'Nothing was sold and nothing was charged.';
  PosSaleFailure say((String, String) head, [(String, String) next = ('', '')]) => PosSaleFailure(
        outcomeUnknown: false,
        headline: ar ? head.$1 : head.$2,
        detail: '$nothing ${ar ? next.$1 : next.$2}'.trim(),
      );
  final it = bundle ? ('هذه الباقة', 'this bundle') : ('هذه التعبئة', 'this top-up');
  if (status == 402) {
    return say(('رصيدك لا يكفي.', 'Your balance is not enough.'),
        ('اطلب رصيداً من وكيلك ثم حاول مرة ثانية.', 'Ask your agent for balance, then try again.'));
  }
  return switch (code) {
    'NUMBER_REQUIRED' || 'NUMBER_INVALID' => say(('رقم الزبون غير صحيح.', "The customer's number is not right."),
        ('رقم آسياسيل من 11 مرتبة ويبدأ بـ 077.', 'An Asiacell number has 11 digits and starts with 077.')),
    'NUMBER_REJECTED' => say(('آسياسيل لا تقبل ${it.$1} لهذا الرقم.', 'Asiacell does not accept ${it.$2} for this number.'),
        ('تأكد من الرقم، أو اختر غيرها.', 'Check the number, or choose another one.')),
    'CHECK_FAILED' => say(('تعذّر التحقق من الرقم الآن.', 'The number could not be checked now.'),
        ('أعد المحاولة بعد دقيقة.', 'Try again in a minute.')),
    'AGENT_STOCK_EMPTY' => say(('مبلغ آسياسيل لدى وكيلك الرئيسي لا يكفي.', "Your main agent's Asiacell amount is not enough."),
        ('أخبر وكيلك.', 'Tell your agent.')),
    'NOT_ON_SALE' => say(('${it.$1} غير معروضة للبيع حالياً.', 'This one is not on sale right now.'),
        ('اسحب القائمة للأسفل لتحديثها.', 'Pull the list down to refresh it.')),
    'OUT_OF_STOCK' => say(('آسياسيل أوقفت ${it.$1} حالياً.', 'Asiacell has stopped ${it.$2} for now.'),
        ('اختر غيرها.', 'Choose another one.')),
    'LIST_CHANGED' => say(('تغيّرت قائمة آسياسيل الآن.', "Asiacell's list has just changed."),
        ('أعد المحاولة بعد دقيقة.', 'Try again in a minute.')),
    'SUPPLIER_BUSY' => say(('الخدمة مشغولة الآن.', 'The service is busy right now.'),
        ('أعد المحاولة بعد دقيقة.', 'Try again in a minute.')),
    'SUPPLIER_OFF' => say(('خدمة تعبئة آسياسيل متوقفة حالياً.', "Asiacell's top-ups are switched off right now.")),
    'SUPPLIER_FAILED' => say(('تعذّر إتمام العملية لدى آسياسيل.', 'Asiacell could not complete it.'),
        ('أعد المحاولة، وإن تكررت أخبر الإدارة.', 'Try again; if it happens again, tell HQ.')),
    'SALE_FAILED' => say(('لم تتم العملية، ورجع المبلغ إلى رصيدك.', 'It did not go through, and the amount is back in your balance.'),
        ('يمكنك المحاولة من جديد.', 'You can try again.')),
    _ => say((friendly, friendly)),
  };
}

/// Why the number could not be checked. The check comes before the sale and sells nothing, so there is nothing to wait
/// for: the shop asks again.
String checkFailure(Object? e, {required bool ar, required String friendly, bool bundle = false}) {
  final f = topUpFailure(e, ar: ar, friendly: friendly, bundle: bundle);
  return f.outcomeUnknown ? (ar ? 'تعذّر التحقق من الرقم الآن.' : 'The number could not be checked now.') : f.headline;
}
