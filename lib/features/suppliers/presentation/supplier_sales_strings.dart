import 'package:flutter/widgets.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';

/// The words of the sales that need HQ (PROD-133), and of the test supplier. The rest are in `NojoomStrings`; Asiacell's
/// are in [AsiacellSalesStrings].
class SupplierSalesStrings {
  final bool ar;
  const SupplierSalesStrings(this.ar);
  factory SupplierSalesStrings.of(BuildContext c, Supplier supplier) {
    final ar = Localizations.localeOf(c).languageCode == 'ar';
    return supplier == Supplier.asiacell ? AsiacellSalesStrings(ar) : SupplierSalesStrings(ar);
  }
  String p(String en, String arT) => ar ? arT : en;

  String get simWallet => p('Test wallet', 'محفظة تجريبية');
  String get simWalletNone => p('No wallet', 'بلا محفظة');
  String get simWalletSet => p('Set wallet', 'ضبط المحفظة');
  String get balance => p('Balance', 'الرصيد');
  // Sales Al-Rabiaa never gave us an answer for.
  String get unconfirmed => p('Unconfirmed sales', 'مبيعات غير مؤكدة');
  String get unconfirmedHelp => p(
      'If Al-Rabiaa\'s answer to a sale does not reach us, the sale waits here. The system asks again every minute, until the shop gets its code or its money back.',
      'إذا لم يصلنا رد الرابعة على عملية بيع، تنتظر العملية هنا. يعيد النظام السؤال كل دقيقة حتى يصل الكود إلى المتجر أو يعود إليه المبلغ.');
  String get unconfirmedNone => p('None. Every sale is confirmed.', 'لا توجد. كل المبيعات مؤكدة.');
  String get askNow => p('Ask Al-Rabiaa now', 'اسأل الرابعة الآن');
  String get askNowHelp => p('Asks right away instead of waiting for the next minute. It never buys a second card.',
      'يسأل فوراً دون انتظار الدقيقة التالية. لا يشتري بطاقة ثانية أبداً.');
  String get stillWaiting => p('Al-Rabiaa has not answered yet. The system asks again every minute.',
      'لم تُجب الرابعة بعد. يعيد النظام السؤال كل دقيقة.');
  String asked(SupplierCheck r) => [
        if (r.completed > 0) completed(r.completed),
        if (r.refunded > 0) p('Money back to the shop: ${r.refunded}', 'أُعيد المبلغ إلى المتجر: ${r.refunded}'),
        if (r.needsHq > 0) p('Needs you: ${r.needsHq}', 'تحتاج قرارك: ${r.needsHq}'),
      ].join(' · ');
  String completed(int n) => p('Completed, the shop has its code: $n', 'اكتملت ووصل الكود إلى المتجر: $n');
  String get waitingHelp => p('Waiting for Al-Rabiaa\'s answer. Settle it yourself only if Al-Rabiaa told you what happened.',
      'بانتظار رد الرابعة. لا تحسمها بنفسك إلا إذا أخبرتك الرابعة بما حدث.');
  String get needsYouHelp => p(
      'Al-Rabiaa charged us, but the code never arrived. Ask them for the code and enter it here, or refund the shop once they have refunded us.',
      'احتسبت الرابعة البطاقة علينا ولم يصلنا الكود. اطلب الكود منها وأدخله هنا، أو أعد المبلغ إلى المتجر بعد أن تعيده إلينا.');
  String get deliver => p('Enter code', 'إدخال الكود');
  String get delivered => p('Code saved — the shop can reprint the sale', 'تم حفظ الكود — يمكن للمتجر إعادة طباعة العملية');
  String get refund => p('Refund', 'إرجاع المبلغ');
  String get codeLabel => p('Code from Al-Rabiaa', 'الكود من الرابعة');
  String get refundTitle => p('Refund this sale?', 'إرجاع مبلغ هذه العملية؟');
  String get refundBody => p('The shop gets its money back and the sale is removed. Only do this once Al-Rabiaa has refunded us.',
      'يُعاد المبلغ إلى المتجر وتُحذف العملية. افعل ذلك فقط بعد أن تعيد الرابعة المبلغ إلينا.');
  String get recent => p('Recent sales', 'آخر المبيعات');
  String get sim => p('Simulator faults', 'أعطال المحاكي');
  String get simHelp => p('Make the next supplier calls fail on purpose, to see how the POS and the review list behave.',
      'اجعل الطلبات القادمة للمورّد تفشل عمداً لتجربة سلوك نقطة البيع وقائمة المراجعة.');
  String get holdFault => p('On reserve', 'عند الحجز');
  String get purchaseFault => p('On purchase', 'عند الشراء');
  String get beinFault => p('BeIN subscription', 'اشتراك BeIN');
  String get simRefund => p('Refund a card (as Al-Rabiaa)', 'إرجاع بطاقة (كأنها الرابعة)');
  String get cardIdLabel => p('Al-Rabiaa\'s card number', 'رقم البطاقة لدى الرابعة');
  String get bein => p('BeIN follow-up', 'متابعة BeIN');
  String get beinHelp => p(
      'BeIN Premium cards whose subscription failed or is still pending. The card was sold; take a failed one up with Al-Rabiaa.',
      'بطاقات BeIN Premium لم يتفعّل اشتراكها أو ما زال قيد التفعيل. البطاقة مُباعة؛ تابع الفاشلة مع الرابعة.');
  String beinStatus(String v) => switch (v) {
        'success' => p('BeIN active', 'BeIN مفعّل'),
        'pending' => p('BeIN pending', 'BeIN قيد التفعيل'),
        'failed' => p('BeIN failed', 'BeIN لم يتفعّل'),
        _ => v,
      };
  String get simDown => p('Answer nothing at all', 'لا تُجب إطلاقاً');
  String get times => p('For the next', 'للطلبات القادمة');
  String get arm => p('Arm', 'تفعيل');
  String get reset => p('Reset simulator', 'إعادة ضبط المحاكي');
  String simState(int sold, int holds) => p('Sold $sold · open reservations $holds', 'مُباع $sold · حجوزات مفتوحة $holds');
  String status(SupplierOrder o) => switch (o.status) {
        'SUCCEEDED' => p('Sold', 'تم البيع'),
        'FAILED' => p('Failed · refunded', 'فشل · أُعيد المبلغ'),
        'UNKNOWN' => p('Waiting for Al-Rabiaa', 'بانتظار الرابعة'),
        'NEEDS_REVIEW' => p('Needs you', 'تحتاج قرارك'),
        'REFUNDED' => p('Sold · refunded by Al-Rabiaa', 'مُباعة · أرجعتها الرابعة'),
        'SENT' || 'HELD' || 'CREATED' => p('In progress', 'قيد التنفيذ'),
        _ => o.status,
      };
}
