import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/hand_off.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/product.dart';
import 'package:inteshar/features/pos/presentation/card_picture.dart';
import 'package:inteshar/features/pos/presentation/pos_sales_panel.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-213 (the client, 2 Jan): the shop sends its customer a picture of the card it sold. How the sale hands it over is in
/// prod_195_sell_and_share_test; here: what stands on it, the picture itself, and the same from «التقارير».
RevealResult _sold({Map<String, dynamic>? template, String? image, String? expiry}) => RevealResult(
      operationId: 'op',
      receiptNo: 7,
      companyName: 'Zain',
      companyLogoUrl: '/media/zain.png',
      agentLogoUrl: '/media/agent.png',
      categoryName: 'Zain 5000',
      product: Product.fromJson({
        'id': 'p', 'serialNumber': 'SN-7', 'pin': '12345678', 'status': 'PRINTED', 'expiryDate': ?expiry,
        'productDefinition': {
          'id': 'd', 'sku': 'Z5', 'name': 'Zain 5000', 'defaultPrice': 5000.0, 'imageUrl': ?image, 'voucherTemplate': ?template,
        },
      }),
    );

const _all = [
  'showProductName', 'showSerial', 'showPin', 'showPrice', 'qrEnabled', 'showAgentLogo', 'showCompanyLogo', 'showExpiry',
  'showCompanyName', 'showCategoryName',
];

/// What the shop's page puts on the picture of [sold].
Future<CardPicture> _pictured(WidgetTester tester, RevealResult sold, {String lang = 'en'}) async {
  late CardPicture card;
  await open(
    tester,
    FakeServer(),
    Consumer(
      builder: (context, ref, _) =>
          TextButton(onPressed: () => pictureOfSoldCard(context, ref, sold), child: const Text('draw')),
    ),
    lang: lang,
    session: () => FakeSession(type: 'STORE'),
    overrides: [
      drawCardPictureProvider.overrideWithValue((c) async {
        card = c;
        return Uint8List(0);
      }),
    ],
  );
  await tap(tester, find.text('draw'));
  return card;
}

Future<void> _show(WidgetTester tester, CardPicture card) async {
  await tester.pumpWidget(SingleChildScrollView(child: Center(child: CardPictureView(card))));
}

void main() {
  setUpAll(loadAppFonts);

  group('what stands on it is what HQ lets stand on the receipt', () {
    testWidgets('as HQ leaves it', (tester) async {
      final c = await _pictured(tester, _sold(image: '/media/z5.jpg', expiry: '2028-01-31'));
      expect([c.company, c.name, c.price, c.code, c.qr, c.howTo, c.footer, c.header],
          ['Zain', 'Zain 5000', null, '12345678', '12345678', null, null, null]);
      expect([c.logoUrl, c.cardUrl, c.companyLogoUrl], ['/media/agent.png', '/media/z5.jpg', '/media/zain.png']);
      expect(c.shop, isNotEmpty);
      expect(c.brand, IntesharColors.saffron);
      expect(c.details, [
        (label: 'Serial', value: 'SN-7'),
        (label: 'Expiry', value: '2028-01-31'),
        (label: 'Receipt #', value: '7'),
      ]);
    });

    testWidgets('everything off: the receipt number is left', (tester) async {
      final c = await _pictured(tester, _sold(template: {for (final s in _all) s: false}, expiry: '2028-01-31'));
      expect([c.company, c.name, c.price, c.code, c.qr, c.howTo, c.logoUrl, c.companyLogoUrl], everyElement(isNull));
      expect(c.details, [(label: 'Receipt #', value: '7')]);
    });

    testWidgets('a card that is a link: the QR without the code', (tester) async {
      final c = await _pictured(tester, _sold(template: {'showPin': false, 'qrPrefix': 'https://shop.example/'}));
      expect([c.code, c.qr], [null, 'https://shop.example/12345678']);
    });

    testWidgets("HQ's own lines and the price", (tester) async {
      final c = await _pictured(
          tester,
          _sold(template: {
            'headerText': ' Point ', 'footerText': 'Call 107', 'redeemInstructions': '*101*PIN#', 'showPrice': true,
          }));
      expect([c.header, c.footer, c.howTo], ['Point', 'Call 107', '*101*PIN#']);
      expect(c.price, contains('5,000'));
    });

    testWidgets('in Arabic', (tester) async {
      final c = await _pictured(tester, _sold(expiry: '2028-01-31'), lang: 'ar');
      expect(c.direction, TextDirection.rtl);
      expect(c.codeLabel, 'الرقم السري');
      expect(c.details.map((d) => d.label), ['الرقم التسلسلي', 'تاريخ الانتهاء', 'رقم العملية']);
    });
  });

  group('the picture', () {
    CardPicture card({String? code = '12345678901234', String name = 'Zain 5000', String shop = 'Karrar', String? qr, String? howTo}) =>
        CardPicture(
          brand: const Color(0xFF018C07), direction: TextDirection.rtl, shop: shop, name: name, codeLabel: 'PIN', code: code,
          qr: qr, howTo: howTo, details: const [(label: 'Serial', value: 'SN-7')],
        );

    testWidgets('a code is never broken, unless it is as long as a link', (tester) async {
      for (final code in ['1234', '12345678901234', 'ABCDE-FGHIJ-KLMNO-PQRST-UVWX']) {
        await _show(tester, card(code: code));
        final shown = tester.getRect(find.text(code)), one = tester.renderObject<RenderBox>(find.text(code)).size;
        expect(one.height, lessThan(50), reason: 'one line');
        expect(shown.width, lessThanOrEqualTo(320));
      }
      const link = 'https://shop.example/account/3f9a2b7c-77aa-4c11-8f30-000000000000';
      await _show(tester, card(code: link));
      expect(tester.getSize(find.text(link)).height, greaterThan(30));
      expect(tester.takeException(), isNull);
    });

    testWidgets('long names and long instructions stay inside', (tester) async {
      final long = 'Al-Rafidain Center for Mobile Phones, Accessories and Prepaid Cards ' * 2;
      await _show(tester, card(name: long, shop: long, qr: 'x' * 120, howTo: long));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(CardPictureView)).width, CardPictureView.width);
    });

    testWidgets('the numbers stand under each other beside the QR, and in a row without one', (tester) async {
      const numbers = [(label: 'Serial', value: 'SN-7'), (label: 'Receipt #', value: '9')];
      Future<(Offset, Offset)> places({String? qr}) async {
        await _show(
            tester,
            CardPicture(
                brand: Colors.teal, direction: TextDirection.ltr, shop: 'Karrar', name: 'Zain 5000', qr: qr, details: numbers));
        return (tester.getTopLeft(find.text('Serial')), tester.getTopLeft(find.text('Receipt #')));
      }

      final (a, b) = await places(qr: '12345678');
      expect(a.dx, b.dx);
      expect(b.dy, greaterThan(a.dy));
      final (c, d) = await places();
      expect(c.dy, d.dy);
      expect(d.dx, greaterThan(c.dx));
    });

    testWidgets('a long serial number is squeezed, it never runs over the edge', (tester) async {
      for (final direction in TextDirection.values) {
        for (final qr in ['12345678', null]) {
          for (final serial in ['SN-7', '8964001234567890123F', 'FW-8e77286c-5-327a4d50b6', 'SN-${'0123456789' * 6}']) {
            await _show(
                tester,
                CardPicture(
                    brand: Colors.teal, direction: direction, shop: 'Karrar', name: 'Zain 5000', qr: qr,
                    details: [(label: 'Serial', value: serial), (label: 'Receipt #', value: '9')]));
            final picture = tester.getRect(find.byType(CardPictureView)), at = tester.getRect(find.text(serial));
            final why = '$serial, $direction, ${qr == null ? 'no QR' : 'a QR'}';
            expect(at.left, greaterThanOrEqualTo(picture.left + 20), reason: why);
            expect(at.right, lessThanOrEqualTo(picture.right - 20), reason: why);
            if (qr == null) continue;
            final code = tester.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is QrPainter));
            expect(at.overlaps(code), isFalse, reason: why);
          }
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the QR is dark on white; a text too long for one leaves it out', (tester) async {
      bool qr() => find
          .byWidgetPredicate((w) => w is CustomPaint && w.painter is QrPainter)
          .evaluate()
          .isNotEmpty;
      await _show(tester, card(qr: '12345678'));
      expect(qr(), isTrue);
      await _show(tester, card(qr: 'x' * 3000));
      expect(qr(), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets("is drawn as a small JPEG, with the card's picture and the agent's colour", (tester) async {
      await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final art = img.encodeJpg(img.fill(img.Image(width: 800, height: 600), color: img.ColorRgb8(200, 20, 20)));
        server.listen((r) {
          if (r.uri.path == '/art.jpg') {
            r.response.add(art);
          } else if (r.uri.path == '/slow.jpg') {
            return; // never answered
          } else {
            r.response.statusCode = 404;
          }
          r.response.close();
        });
        final before = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = before);
        String at(String file) => 'http://127.0.0.1:${server.port}/$file';
        Future<img.Image> drawn(String art, {String? logo}) async {
          final jpeg = await drawCardPicture(CardPicture(
            brand: const Color(0xFF018C07), direction: TextDirection.ltr, shop: 'Karrar', name: 'Zain 5000', logoUrl: logo,
            cardUrl: at(art), code: '12345678901234', qr: '12345678901234',
          ));
          expect(jpeg.length, lessThan(200 * 1024));
          return img.decodeJpg(jpeg)!;
        }

        bool near(img.Pixel p, int r, int g, int b) => (p.r - r).abs() + (p.g - g).abs() + (p.b - b).abs() < 24;
        final whole = await drawn('art.jpg');
        expect(whole.width, 900);
        expect(near(whole.getPixel(20, 20), 1, 140, 7), isTrue, reason: "the agent's colour");
        expect(near(whole.getPixel(450, 300), 200, 20, 20), isTrue, reason: "the card's picture");
        expect(near(whole.getPixel(20, whole.height - 10), 255, 255, 255), isTrue);
        expect(near(whole.getPixel(450, whole.height - 1), 255, 255, 255), isTrue, reason: 'no grey line at its foot');

        final without = await drawn('slow.jpg', logo: at('gone.png'));
        expect(without.height, lessThan(whole.height), reason: 'no empty frame for a picture that did not come');
        await server.close(force: true);
      });
    });
  });

  group('a card sold before, from «التقارير»', () {
    setUp(HandOff.reset);
    tearDown(HandOff.reset);

    /// What was asked of the phone, in order.
    Future<List<String>> opened(WidgetTester tester, {bool shares = true}) async {
      final log = <String>[];
      final m = tester.binding.defaultBinaryMessenger;
      final folder = Directory.systemTemp.createTempSync('share');
      void answer(String channel, Future<Object?> Function(MethodCall) by) {
        m.setMockMethodCallHandler(MethodChannel(channel), by);
        addTearDown(() => m.setMockMethodCallHandler(MethodChannel(channel), null));
      }

      answer('plugins.flutter.io/path_provider', (_) async => folder.path);
      answer('dev.fluttercommunity.plus/share', (call) async {
        final what = call.arguments as Map;
        log.add('share ${[if (what['paths'] != null) 'picture', ?what['text']].join(' + ')}');
        return shares ? 'com.whatsapp/Chat' : throw PlatformException(code: 'none');
      });
      m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') log.add('copy ${(call.arguments as Map)['text']}');
        return null;
      });
      addTearDown(() => m.setMockMethodCallHandler(SystemChannels.platform, null));
      await open(
        tester,
        FakeServer(),
        Builder(
          builder: (c) =>
              TextButton(onPressed: () => showSoldCard(c, _sold(), onPrinted: () {}), child: const Text('open')),
        ),
        height: 720,
        session: () => FakeSession(type: 'STORE'),
        overrides: [
          drawCardPictureProvider.overrideWithValue((_) async {
            log.add('draw');
            return Uint8List(3);
          }),
        ],
      );
      await tap(tester, find.text('open'));
      return log;
    }

    const receipt = 'Zain\nZain 5000\nSN: SN-7\nPIN: 12345678\n#7';
    Finder told(String what) => find.descendant(of: find.byType(SheetFrame), matching: find.text(what));

    testWidgets('«Share» sends its picture with the receipt as text', (tester) async {
      final log = await opened(tester);
      expect(log, isEmpty);
      await tap(tester, find.text('Share'));
      expect(log, ['draw', 'share picture + $receipt']);
    });

    testWidgets('on an iPhone the picture goes alone, and the sheet says where the text is',
        variant: TargetPlatformVariant.only(TargetPlatform.iOS), (tester) async {
      final log = await opened(tester);
      expect(log, ['draw'], reason: 'ready before the tap');
      await tap(tester, find.text('Share'));
      expect(log, ['draw', 'copy $receipt', 'share picture']);
      expect(told('The text is copied too: paste it under the picture.'), findsOneWidget);
    });

    testWidgets('what happened stands in the sheet, not behind it', (tester) async {
      final log = await opened(tester, shares: false);
      await tap(tester, find.text('Copy PIN'));
      expect(told('Copied'), findsOneWidget);
      await tap(tester, find.text('Share'));
      expect(log, ['copy 12345678', 'draw', 'share picture + $receipt', 'share $receipt', 'copy $receipt']);
      expect(told('Receipt copied — paste it anywhere to share'), findsOneWidget);
      expect(told('Copied'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
