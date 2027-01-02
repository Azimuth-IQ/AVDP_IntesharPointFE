import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/utils/hand_off.dart';
import 'package:inteshar/core/utils/late_copy.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/card_picture.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-195 (the client, 31 Dec): «بيع ومشاركة» sells the card, then opens the phone's share window with its code.
///
/// PROD-185: an iPhone takes a copy only from a tap, and forgets the tap in about a second. A sale that was answered
/// later was copied nowhere, without a word, and the customer got the code of the one before. So the copy starts in the
/// tap that sells, and the sheet says when a code did not get out.
///
/// PROD-213: one card goes out as a picture with its code as the text beside it. On an iPhone WhatsApp drops one of the two,
/// so there the picture goes alone and the code waits on the clipboard.
class _Phone {
  /// In order: what the app asked of the phone and of the server.
  final log = <String>[];
  String? share = 'com.whatsapp/Chat'; // '' = the window was closed, null = nothing to share with
  bool sharesPictures = true;
  Future<Uint8List> Function() draw = () async => Uint8List.fromList([1, 2, 3]);
  final _folder = Directory.systemTemp.createTempSync('share');

  /// What the phone still keeps of the pictures it shared.
  List<FileSystemEntity> get leftOver => _folder.listSync();
  bool copies = true;
  bool late = false; // an iPhone: a copy can be started in the tap
  bool lateWorks = true;
  Object? refusal; // the server's answer to the sale
  num affordable = 50;

  /// Answers true once the sale is marked as handed over.
  bool get handedOver => log.any((l) => l.startsWith('handed over'));

  Future<void> start(WidgetTester tester, {String lang = 'en', double width = 360, double height = 1400}) async {
    final m = tester.binding.defaultBinaryMessenger;
    const sharing = MethodChannel('dev.fluttercommunity.plus/share');
    const folders = MethodChannel('plugins.flutter.io/path_provider');
    m.setMockMethodCallHandler(sharing, (call) async {
      final what = call.arguments as Map, paths = what['paths'] as List?;
      if (paths != null) expect(File(paths.single as String).readAsBytesSync(), [1, 2, 3]);
      log.add('share ${[if (paths != null) 'picture', ?what['text']].join(' + ')}');
      if (paths != null && !sharesPictures) throw PlatformException(code: 'text only');
      return share ?? (throw PlatformException(code: 'none'));
    });
    m.setMockMethodCallHandler(folders, (_) async => _folder.path);
    addTearDown(() => m.setMockMethodCallHandler(folders, null));
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.setData') return null;
      if (!copies) throw PlatformException(code: 'copy_fail');
      log.add('copy ${(call.arguments as Map)['text']}');
      return null;
    });
    addTearDown(() => m.setMockMethodCallHandler(sharing, null));
    addTearDown(() => m.setMockMethodCallHandler(SystemChannels.platform, null));

    Map<String, dynamic> card(int i) => {
          'operationId': 'op-$i', 'receiptNo': i, 'companyName': 'Zain', 'categoryName': 'Zain 5000',
          'product': {
            'id': 'p-$i', 'serialNumber': 'SN-$i', 'pin': '1000000$i', 'status': 'PRINTED',
            'productDefinition': {'id': 'd', 'sku': 'Z5', 'name': 'Zain 5000', 'defaultPrice': 5000.0},
          },
        };
    Object? sold(Object? what) {
      log.add('sale');
      if (refusal case final r?) throw r;
      return what;
    }

    await open(
        tester,
        FakeServer(data: {
          Endpoints.productSellable: (_) => [
                {
                  'sku': 'Z5', 'name': 'Zain 5000', 'governorate': 'BAGHDAD', 'price': 5000.0, 'available': 90,
                  'affordable': affordable, 'companyName': 'Zain',
                },
              ],
          Endpoints.productBulkQuote: (_) =>
              {'maxAllowed': affordable > 0 ? 30 : 0, 'configuredLimit': 30, 'unitPrice': 5000.0},
          Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 320000},
        }, answer: {
          Endpoints.productDraw: (_) => sold(card(1)),
          Endpoints.productDrawBulk: (_) => sold({'batchRef': 'b', 'requested': 3, 'sold': 3, 'cards': [card(1), card(2), card(3)]}),
          Endpoints.productConfirmPrint: (_) {
            log.add('handed over');
            return null;
          },
        }),
        const PosHomePage(),
        lang: lang, width: width, height: height, session: () => FakeSession(type: 'STORE'),
        overrides: [
          posUnlockedProvider.overrideWith((_) => true),
          drawCardPictureProvider.overrideWithValue((_) {
            log.add('draw');
            return draw();
          }),
          if (late)
            startCopyProvider.overrideWithValue(() {
              log.add('start');
              return _Started(this);
            }),
        ]);
    await tap(tester, find.text('Zain'));
    await tap(tester, find.text('Zain 5000'));
  }
}

class _Started implements LateCopy {
  _Started(this.phone);
  final _Phone phone;

  @override
  Future<bool> fill(String text) async {
    phone.log.add('fill $text');
    return phone.lateWorks;
  }

  @override
  void cancel() => phone.log.add('drop');
}

const _one = 'Zain 5000 × 1\n10000001';
const _three = 'Zain 5000 × 3\n10000001\n10000002\n10000003';

/// The button the sheet asks for after codes that did not get out.
bool _standsOut(WidgetTester tester, String key) =>
    tester.widget<BrandCTAButton>(byKey(key)).variant == BrandCTAVariant.primary;

Future<void> _threeCards(WidgetTester tester) async {
  await tap(tester, find.byIcon(Icons.add));
  await tap(tester, find.byIcon(Icons.add));
}

Finder get _yes => find.widgetWithText(FilledButton, 'Sell 3 cards');

final _iPhone = TargetPlatformVariant.only(TargetPlatform.iOS);

void main() {
  setUpAll(loadAppFonts);
  setUp(HandOff.reset);
  tearDown(HandOff.reset);

  group('«بيع ومشاركة»', () {
    testWidgets('sells one card, then opens the share window with its picture and its code', (tester) async {
      final phone = _Phone();
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(phone.log, ['sale', 'draw', 'share picture + $_one', 'handed over']);
      expect(find.text('Share opened for 1 code(s).'), findsOneWidget);
      expect(phone.leftOver, isEmpty, reason: 'the picture holds a code');
    });

    testWidgets('several cards: after the yes, all codes in one message', (tester) async {
      final phone = _Phone();
      await phone.start(tester);
      await _threeCards(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(phone.log, isEmpty, reason: 'nothing is sold before the yes');
      await tap(tester, _yes);
      expect(phone.log, ['sale', 'share $_three', 'handed over', 'handed over', 'handed over']);
    });

    testWidgets('the window closed without an app: sold, not marked as sent, and the sheet shows the way', (tester) async {
      final phone = _Phone()..share = '';
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(phone.log, ['sale', 'draw', 'share picture + $_one']);
      expect(find.text('If the code was not sent yet, press “Share” or “Copy PIN”.'), findsOneWidget);
      expect(_standsOut(tester, 'pos-share-codes'), isTrue);

      await tap(tester, byKey('pos-copy-codes'));
      expect(phone.log.skip(3), ['copy $_one', 'handed over']);
      expect(_standsOut(tester, 'pos-share-codes'), isFalse);
    });

    testWidgets('a device with nothing to share with: the code is copied', (tester) async {
      final phone = _Phone()..share = null;
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(phone.log, ['sale', 'draw', 'share picture + $_one', 'share $_one', 'copy $_one', 'handed over']);
      expect(find.text('1 code(s) copied — paste them anywhere.'), findsOneWidget);
    });

    testWidgets('a device that shares no pictures, or a picture that fails: the code goes as text', (tester) async {
      for (final drawn in [true, false]) {
        final phone = _Phone()..sharesPictures = false;
        if (!drawn) phone.draw = () async => throw StateError('no memory');
        await phone.start(tester);
        await tap(tester, byKey('pos-sell-and-share'));
        expect(phone.log, ['sale', 'draw', if (drawn) 'share picture + $_one', 'share $_one', 'handed over']);
        expect(find.text('Share opened for 1 code(s).'), findsOneWidget);
        expect(phone.leftOver, isEmpty);
      }
    });

    testWidgets('«Share» waits for the picture, and draws it once', (tester) async {
      final ready = Completer<Uint8List>();
      final phone = _Phone()..draw = () => ready.future;
      await phone.start(tester);
      await tap(tester, find.text('Sell & reveal'));
      await tester.tap(byKey('pos-share-codes'));
      await tester.pump();
      expect(tester.widget<BrandCTAButton>(byKey('pos-share-codes')).loading, isTrue);
      expect(phone.log, ['sale', 'draw']);
      ready.complete(Uint8List.fromList([1, 2, 3]));
      await tester.pumpAndSettle();
      await tap(tester, byKey('pos-share-codes'));
      expect(phone.log.where((l) => l == 'draw'), hasLength(1));
      expect(phone.log.where((l) => l == 'share picture + $_one'), hasLength(2));
    });

    testWidgets('a sale the server refuses opens nothing; «Retry» shares', (tester) async {
      final phone = _Phone()..refusal = const ApiException('Out of stock', 409);
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(phone.log, ['sale']);
      phone.refusal = null;
      await tap(tester, find.text('Retry'));
      expect(phone.log, ['sale', 'sale', 'draw', 'share picture + $_one', 'handed over']);
    });

    for (final (lang, width) in const [('en', 360.0), ('ar', 360.0), ('en', 320.0), ('ar', 320.0)]) {
      testWidgets('whole words on the two buttons: $lang, $width wide', (tester) async {
        await _Phone().start(tester, lang: lang, width: width);
        for (final t in lang == 'ar' ? ['بيع ونسخ', 'بيع ومشاركة'] : ['Sell & copy', 'Sell & share']) {
          final shown = tester.getRect(find.text(t)), button = tester.getRect(find.ancestor(of: find.text(t), matching: find.byType(BrandCTAButton)));
          final full = tester.renderObject<RenderBox>(find.text(t)).size;
          expect(shown.left, greaterThan(button.left));
          expect(shown.right, lessThan(button.right));
          expect(shown.width / full.width, greaterThan(width == 360 ? 0.95 : 0.75), reason: '$t shrinks');
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the picture on an iPhone', () {
    testWidgets('goes alone, with the code on the clipboard since the tap that sold it', variant: _iPhone, (tester) async {
      final phone = _Phone()..late = true..copies = false;
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(phone.log, ['start', 'sale', 'draw', 'fill $_one', 'share picture', 'handed over']);
      expect(
          find.text('Share opened with the card’s picture. The code is copied too: paste it under the picture.'), findsOneWidget);

      phone.log.clear();
      phone.copies = true;
      await tap(tester, byKey('pos-share-codes'));
      expect(phone.log, ['copy $_one', 'share picture']);
    });

    testWidgets('is ready before «Share» is pressed', variant: _iPhone, (tester) async {
      final phone = _Phone()..late = true;
      await phone.start(tester);
      await tap(tester, find.text('Sell & reveal'));
      expect(phone.log, ['sale', 'draw']);
    });

    testWidgets('after a slow sale: the code is copied, and the sheet asks for one more press', variant: _iPhone,
        (tester) async {
      final phone = _Phone()..late = true..share = null;
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(find.text('The code is copied. To send the card’s picture, press “Share”.'), findsOneWidget);
      expect(_standsOut(tester, 'pos-share-codes'), isTrue);
      expect(phone.handedOver, isTrue, reason: 'copied');
    });

    testWidgets('an old one refuses both: it says so, and one more press shares', variant: _iPhone, (tester) async {
      final phone = _Phone()..share = null..copies = false;
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      expect(find.text('Sold, but the phone did not open sharing. Press “Share”.'), findsOneWidget);
      expect(phone.handedOver, isFalse);
      phone.share = 'com.whatsapp/Chat';
      await tap(tester, byKey('pos-share-codes'));
      expect(phone.handedOver, isTrue);
    });

    testWidgets('several cards: one text, and no copy beside it', variant: _iPhone, (tester) async {
      final phone = _Phone()..late = true;
      await phone.start(tester);
      await _threeCards(tester);
      await tap(tester, byKey('pos-sell-and-share'));
      await tap(tester, _yes);
      expect(phone.log, ['sale', 'share $_three', 'handed over', 'handed over', 'handed over']);
    });
  });

  group('the copy on an iPhone', () {
    testWidgets('one card: it starts in the tap, before the sale, and gets the code', (tester) async {
      final phone = _Phone()..late = true..copies = false;
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-copy'));
      expect(phone.log, ['start', 'sale', 'fill $_one', 'handed over']);
      expect(find.text('1 code(s) copied — paste them anywhere.'), findsOneWidget);
    });

    testWidgets('several: it starts in the yes', (tester) async {
      final phone = _Phone()..late = true..copies = false;
      await phone.start(tester);
      await _threeCards(tester);
      await tap(tester, byKey('pos-sell-and-copy'));
      expect(phone.log, isEmpty);
      await tap(tester, _yes);
      expect(phone.log, ['start', 'sale', 'fill $_three', 'handed over', 'handed over', 'handed over']);
    });

    testWidgets('a sale that is refused leaves the clipboard alone', (tester) async {
      for (final several in [false, true]) {
        final phone = _Phone()..late = true..refusal = const ApiException('Out of stock', 409);
        await phone.start(tester);
        if (several) await _threeCards(tester);
        await tap(tester, byKey('pos-sell-and-copy'));
        if (several) await tap(tester, _yes);
        expect(phone.log, ['start', 'sale', 'drop']);
      }
    });

    testWidgets('no balance: nothing is sold and nothing is copied', (tester) async {
      final phone = _Phone()..late = true..affordable = 0;
      await phone.start(tester);
      await tap(tester, byKey('pos-sell-and-copy'));
      expect(find.text('Your balance is not enough'), findsOneWidget);
      expect(phone.log, ['start', 'drop']);
    });

    testWidgets('the other two ways to sell start no copy', (tester) async {
      for (final button in [byKey('pos-sell-and-share'), find.text('Sell & reveal')]) {
        final phone = _Phone()..late = true;
        await phone.start(tester);
        await tap(tester, button);
        expect(phone.log, isNot(contains('start')));
        expect(phone.log, contains('sale'));
      }
    });

    testWidgets('refused all the same: the sheet says so, the sale is not marked as copied, one more press copies',
        (tester) async {
      for (final late in [true, false]) {
        final phone = _Phone()..late = late..lateWorks = false..copies = false;
        await phone.start(tester);
        await tap(tester, byKey('pos-sell-and-copy'));
        expect(find.text('Sold, but the phone did not allow the copy. Press “Copy PIN”.'), findsOneWidget);
        expect(_standsOut(tester, 'pos-copy-codes'), isTrue);
        expect(phone.handedOver, isFalse);

        phone.copies = true;
        await tap(tester, byKey('pos-copy-codes'));
        expect(phone.log.last, 'handed over');
        expect(find.text('1 code(s) copied — paste them anywhere.'), findsOneWidget);
      }
    });

    // The note stands at the end of the sheet, below the edge of a terminal's screen (720 high).
    for (final copies in [false, true]) {
      testWidgets('on a terminal the sheet goes to the note by itself (copied: $copies)', (tester) async {
        final phone = _Phone()..copies = copies;
        await phone.start(tester, height: 720);
        await tap(tester, byKey('pos-sell-and-copy'));
        for (final seen in [byKey('pos-copied-note'), byKey('pos-copy-codes'), find.text('1 0 0 0 0 0 0 1'), find.text('10000001')]) {
          for (final at in seen.evaluate()) {
            final box = tester.getRect(find.byElementPredicate((e) => e == at));
            expect(box.top >= 0 && box.bottom <= 720, isTrue, reason: '$seen stands at $box');
          }
        }
        expect(byKey('pos-copied-note'), findsOneWidget);
        expect(find.textContaining('10000001'), findsOneWidget, reason: 'the code stays in view');
      });
    }

    testWidgets('in Arabic, several cards, on a narrow phone', (tester) async {
      final phone = _Phone()..copies = false;
      await phone.start(tester, lang: 'ar', width: 320);
      await _threeCards(tester);
      await tap(tester, byKey('pos-sell-and-copy'));
      await tap(tester, find.widgetWithText(FilledButton, 'بيع 3 بطاقة'));
      expect(find.text('تم البيع، لكن الهاتف لم يسمح بالنسخ. اضغط «نسخ الكل».'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
