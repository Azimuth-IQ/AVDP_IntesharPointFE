/// PROD-171: what came of asking Al-Rabiaa about a receiver, or of putting a card on it. The names are the server's.
enum ActivationResult {
  activated('ACTIVATED'),
  receiverKnown('RECEIVER_KNOWN'),
  receiverUnknown('RECEIVER_UNKNOWN'),
  receiverUnreadable('RECEIVER_UNREADABLE'),
  codeRefused('CODE_REFUSED'),
  codeUnreadable('CODE_UNREADABLE'),
  refused('REFUSED'),
  notSent('NOT_SENT'),
  unsure('UNSURE'),
  working('WORKING');

  const ActivationResult(this.wire);
  final String wire;

  /// One this app does not know is as good as no clear answer.
  static ActivationResult of(Object? wire) => values.firstWhere((r) => r.wire == wire, orElse: () => unsure);
}

class ActivationAnswer {
  final ActivationResult result;

  /// Al-Rabiaa's own words, in English.
  final String? said;

  /// All of its answer when the card was activated.
  final String? details;
  const ActivationAnswer(this.result, {this.said, this.details});

  factory ActivationAnswer.fromJson(Map<String, dynamic> m) => ActivationAnswer(
        ActivationResult.of(m['result']),
        said: m['said'] as String?,
        details: m['details'] as String?,
      );
}

/// The receiver's User ID in what was typed, in any way: 16 letters and digits. Null when it is not one.
String? userIdIn(String text) {
  final id = _latin(text).replaceAll(RegExp(r'[\s:\-]'), '').toUpperCase();
  return RegExp(r'^[0-9A-F]{16}$').hasMatch(id) ? id : null;
}

/// Whether a QR is a receiver's: its text is one long sealed word, which Al-Rabiaa opens by itself, or the User ID. The
/// server has the last say; this tells it from a card's.
bool isReceiverQr(String text) =>
    userIdIn(text) != null || (RegExp(r'^[\x21-\x7E]{24,512}$').hasMatch(text.trim()) && !text.contains('://'));

/// The card's code in what was typed.
String? typedCode(String text) {
  final code = _latin(text).replaceAll(RegExp(r'[\s\-]'), '');
  return _code.hasMatch(code) ? code : null;
}

/// The card's code in its QR, which holds the code alone, or inside the text the card's template puts around it
/// (`*133*…#`): the one number long enough. Null when there is none, or more than one.
String? codeInQr(String text) {
  if (isReceiverQr(text)) return null;
  final numbers = [for (final m in RegExp(r'\d+').allMatches(_latin(text))) m[0]!].where(_code.hasMatch).toList();
  return numbers.length == 1 ? numbers.single : null;
}

final _code = RegExp(r'^\d{8,16}$');

String _latin(String s) => String.fromCharCodes([
      for (final r in s.runes)
        if (r >= 0x660 && r <= 0x669) r - 0x660 + 0x30 else if (r >= 0x6F0 && r <= 0x6F9) r - 0x6F0 + 0x30 else r,
    ]);

typedef ActivationWords = ({String title, String text});

/// What the shop reads when the receiver was not taken.
ActivationWords receiverWords(ActivationResult r, {required bool ar}) => switch (r) {
      ActivationResult.receiverUnknown => (
          title: ar ? 'الرابعة لا تعرف هذا الجهاز' : 'Al-Rabiaa does not know this receiver',
          text: ar ? 'تأكد من رقم الجهاز، أو امسح رمز QR من شاشته.' : 'Check the User ID, or scan the QR on its screen.',
        ),
      ActivationResult.receiverUnreadable => (
          title: ar ? 'هذا ليس رمز جهاز' : 'This is not a receiver',
          text: ar
              ? 'امسح رمز QR من شاشة الجهاز، أو اكتب رقمه (User ID): 16 حرفاً ورقماً.'
              : 'Scan the QR on the receiver\'s screen, or type its User ID: 16 letters and numbers.',
        ),
      _ => (
          title: ar ? 'الرابعة لا تجيب الآن' : 'Al-Rabiaa is not answering right now',
          text: ar ? 'أعد المحاولة بعد دقيقة.' : 'Try again in a minute.',
        ),
    };

/// What the shop reads once a card was tried on a receiver.
ActivationWords cardWords(ActivationResult r, {required bool ar}) => switch (r) {
      ActivationResult.activated => (
          title: ar ? 'تم التفعيل' : 'Activated',
          text: ar
              ? 'صارت البطاقة على الجهاز. تأكد مع الزبون من التاريخ الجديد على الشاشة.'
              : 'The card is on the receiver. Check the new date on its screen with the customer.',
        ),
      ActivationResult.codeRefused => (
          title: ar ? 'الرابعة لم تقبل كود البطاقة' : 'Al-Rabiaa did not accept the card\'s code',
          text: ar
              ? 'الكود خطأ، أو البطاقة مستعملة. إن كنت قد جرّبتها على هذا الجهاز قبل قليل فانظر إلى تاريخه أولاً: قد تكون تفعّلت.'
              : 'The code is wrong, or the card was used. If you tried it on this receiver a moment ago, look at its date '
                  'first: it may be activated already.',
        ),
      ActivationResult.codeUnreadable => (
          title: ar ? 'هذا ليس كود بطاقة' : 'This is not a card\'s code',
          text: ar ? 'اكتب أرقام «الرقم السري» المطبوعة على البطاقة.' : 'Type the digits of the PIN printed on the card.',
        ),
      ActivationResult.refused => (
          title: ar ? 'الرابعة رفضت التفعيل' : 'Al-Rabiaa refused the activation',
          text: ar ? 'السبب مكتوب في الأسفل كما أرسلته الرابعة.' : 'Its reason is below, as it was sent.',
        ),
      ActivationResult.notSent => (
          title: ar ? 'الرابعة لا تجيب الآن' : 'Al-Rabiaa is not answering right now',
          text: ar ? 'لم يتفعّل شيء والبطاقة لم تُستعمل. أعد المحاولة بعد دقيقة.' : 'Nothing was activated and the card is not used. Try again in a minute.',
        ),
      ActivationResult.unsure || ActivationResult.working => (
          title: ar ? 'لم يصل رد واضح' : 'No clear answer came back',
          text: ar
              ? 'قد تكون البطاقة تفعّلت. انظر إلى التاريخ على شاشة الجهاز: إن تغيّر فقد تم التفعيل، وإلا فأعد المحاولة بنفس البطاقة.'
              : 'The card may be activated. Look at the date on the receiver\'s screen: if it changed, it is done. If not, try '
                  'again with the same card.',
        ),
      ActivationResult.receiverKnown || ActivationResult.receiverUnknown || ActivationResult.receiverUnreadable =>
        receiverWords(r, ar: ar),
    };
