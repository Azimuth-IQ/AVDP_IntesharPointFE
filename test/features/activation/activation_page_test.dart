import 'dart:async';

import 'package:dio/dio.dart' show Response;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/activation/presentation/activation_page.dart';
import 'package:inteshar/features/activation/presentation/qr_scan_page.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';

import '../suppliers/rabiaa_kit.dart';
import 'activation_rules_test.dart' show receiverQr;

/// PROD-171, as the owner put it on 28 Dec 2026: scan the customer's receiver, then type the code, scan the card's QR or
/// buy a new one, and see what Al-Rabiaa answered.
const _code = '4821759036'; // made up
const _userId = '63AC86150000EC39';

const _rabiaa = 'شبكة النجوم';

Map<String, Object?> _card(String sku, String name,
        {num price = 25000, bool activatable = true, int affordable = 4, String company = _rabiaa}) =>
    {
      'sku': sku, 'name': name, 'price': price, 'available': 999, 'affordable': affordable, 'companyName': company,
      'governorate': 'BAGHDAD', 'live': true, 'activatable': activatable,
    };

Map<String, Object?> _sold() => {
      'operationId': 'op-7', 'receiptNo': 52, 'companyName': 'نجوم الرابعة', 'categoryName': 'اشتراك شهر',
      'product': {
        'id': 'live-7', 'serialNumber': 'SN-00052', 'pin': _code, 'status': 'PRINTED',
        'productDefinition': {'id': 'd7', 'sku': 'NJ-1M', 'name': 'اشتراك شهر', 'defaultPrice': 25000},
      },
    };

Map<String, Object?> _says(String result, {String? said, String? details}) => {'result': result, 'said': said, 'details': details};

/// Al-Rabiaa through our server: it knows [_userId] and [receiverQr], and answers [onCard] to a card. While [on] is
/// false (the activation is off, or the server is older) no card says that it can go on a receiver.
FakeServer _server({bool on = true, Object? Function(Map<String, dynamic>)? onCard, Object? Function()? sale, int affordable = 4}) => FakeServer(data: {
      Endpoints.productSellable: (_) => [
            _card('NJ-1M', 'اشتراك شهر', affordable: affordable, activatable: on),
            _card('NJ-12M', 'اشتراك سنة', price: 165000, activatable: on),
            _card('NJ-BEIN', 'BeIN Premium', activatable: false),
            _card('QN-1M', 'قمر شهر', activatable: on, company: 'قمر النوارس'),
            _card('ZN-5', 'زين 5,000', price: 5000, activatable: false, company: 'زين'),
          ],
      Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 12000},
    }, answer: {
      Endpoints.liveActivationReceiver: (b) => [_userId, receiverQr].contains(b['receiver'])
          ? _says('RECEIVER_KNOWN')
          : _says('RECEIVER_UNKNOWN', said: 'device not found'),
      Endpoints.liveActivation: onCard ?? (_) => _says('ACTIVATED', details: '{"message":"done","expiry":"2027-01-28"}'),
      Endpoints.productDraw: (_) => sale == null ? _sold() : sale(),
    });

class _Printer extends PrinterService {
  _Printer(this.selected, {this.fails = false});
  final bool selected;
  final bool fails;
  final jobs = <PrintJob>[];

  @override
  PrinterState build() => PrinterState(status: selected ? PrinterStatus.connected : PrinterStatus.idle);
  @override
  Future<bool> verifyConnection() async => selected;
  @override
  Future<void> send(PrintJob job) async {
    if (fails) throw StateError('no paper');
    jobs.add(job);
  }
}

/// What the camera reads next, into the page that is open.
late ValueChanged<String> _camera;

Future<_Printer> _open(WidgetTester tester, FakeServer server,
    {String lang = 'en', bool camera = true, _Printer? printer, double width = 360, double height = 900}) async {
  final p = printer ?? _Printer(false);
  await open(tester, server, const PosHomePage(), lang: lang, width: width, height: height, session: () => FakeSession(type: 'STORE'), overrides: [
    posUnlockedProvider.overrideWith((_) => true),
    printerServiceProvider.overrideWith(() => p),
    qrCameraProvider.overrideWithValue(camera
        ? (onRead) {
            _camera = onRead;
            return const SizedBox.expand();
          }
        : null),
  ]);
  await tap(tester, find.text(_rabiaa));
  await tap(tester, byKey('pos-activation'));
  return p;
}

Future<void> _read(WidgetTester tester, String text) async {
  _camera(text);
  await tester.pumpAndSettle();
}

Future<void> _scanReceiver(WidgetTester tester) async {
  await tap(tester, byKey('activation-scan-receiver'));
  await _read(tester, receiverQr);
}

Future<void> _typeCard(WidgetTester tester) async {
  await tester.enterText(byKey('activation-code'), _code);
  await tester.pumpAndSettle();
  await tap(tester, byKey('activation-go'));
}

/// The receipt is drawn as a picture, which takes real time; so do the pauses between the printer's tries.
Future<void> _paper(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(seconds: 1));
  }
}

List<Map<String, dynamic>> _sent(FakeServer s, String path) => [for (final p in s.posted) if (p.path == path) p.body];

void main() {
  setUpAll(loadAppFonts);

  group('the button', () {
    Future<void> home(WidgetTester tester, FakeServer server) => open(tester, server, const PosHomePage(),
        session: () => FakeSession(type: 'STORE'),
        overrides: [posUnlockedProvider.overrideWith((_) => true), printerServiceProvider.overrideWith(() => _Printer(false))]);

    testWidgets('stands above the cards of a company whose cards can go on a receiver, and nowhere else', (tester) async {
      await home(tester, _server());
      expect(byKey('pos-activation'), findsNothing, reason: 'the owner, 28 Dec 2026: not on the home');
      for (final (company, there) in [(_rabiaa, findsOneWidget), ('قمر النوارس', findsOneWidget), ('زين', findsNothing)]) {
        await tap(tester, find.text(company));
        expect(byKey('pos-activation'), there, reason: company);
        await tap(tester, find.byIcon(Icons.arrow_back));
      }
    });

    testWidgets('is not there when the server says of no card that it can go on one', (tester) async {
      await home(tester, _server(on: false));
      await tap(tester, find.text(_rabiaa));
      expect(find.text('اشتراك شهر'), findsOneWidget);
      expect(byKey('pos-activation'), findsNothing);
    });

    testWidgets('offers the cards of that company that can go on a receiver, and no others', (tester) async {
      await _open(tester, _server());
      await _scanReceiver(tester);
      expect(byKey('activation-buy-NJ-1M'), findsOneWidget);
      expect(byKey('activation-buy-NJ-12M'), findsOneWidget);
      expect(byKey('activation-buy-NJ-BEIN'), findsNothing);
      expect(byKey('activation-buy-QN-1M'), findsNothing);
    });
  });

  group('a card the customer brought', () {
    testWidgets('both scanned: the wrong QR is said and the camera goes on', (tester) async {
      final server = _server();
      await _open(tester, server);
      await tap(tester, byKey('activation-scan-receiver'));
      await _read(tester, _code);
      expect(find.text('This is the card\'s QR. Scan the one on the receiver\'s screen first.'), findsOneWidget);
      await _read(tester, 'WIFI:S:shop;;');
      expect(find.text('This QR is not a receiver\'s.'), findsOneWidget);
      expect(server.posted, isEmpty);
      await _read(tester, receiverQr);
      expect(byKey('activation-receiver-ok'), findsOneWidget);

      await tap(tester, byKey('activation-scan-card'));
      await _read(tester, receiverQr);
      expect(find.text('This is the receiver\'s QR. Scan the one on the card.'), findsOneWidget);
      await _read(tester, _code);
      expect(_sent(server, Endpoints.liveActivation), isEmpty, reason: 'nothing happens to a card before the button');
      await tap(tester, byKey('activation-go'));

      expect(byKey('activation-result-activated'), findsOneWidget);
      expect(tester.widget<SelectableText>(byKey('activation-said')).data, '{"message":"done","expiry":"2027-01-28"}');
      expect(_sent(server, Endpoints.liveActivationReceiver), [{'receiver': receiverQr}]);
      final sent = _sent(server, Endpoints.liveActivation).single;
      expect({...sent}..remove('ref'), {'receiver': receiverQr, 'code': _code}, reason: 'and no sale: it was not bought here');
      expect(_sent(server, Endpoints.productDraw), isEmpty);
      await tap(tester, byKey('activation-done'));
      expect(byKey('pos-activation'), findsOneWidget);
    });

    testWidgets('both typed, on the website, where nothing can be scanned', (tester) async {
      final server = _server();
      await _open(tester, server, camera: false, lang: 'ar');
      expect(byKey('activation-scan-receiver'), findsNothing);
      await tester.enterText(byKey('activation-user-id'), '٦٣ac 8615 0000 ec39');
      await tester.pumpAndSettle();
      await tap(tester, byKey('activation-check'));
      expect(find.text('63AC 8615 0000 EC39'), findsOneWidget);
      expect(byKey('activation-scan-card'), findsNothing);
      await _typeCard(tester);
      expect(byKey('activation-result-activated'), findsOneWidget);
      expect(_sent(server, Endpoints.liveActivation).single, containsPair('receiver', _userId));
    });

    testWidgets('a receiver Al-Rabiaa does not know goes no further', (tester) async {
      await _open(tester, _server());
      await tester.enterText(byKey('activation-user-id'), 'ABCDEF0123456789');
      await tester.pumpAndSettle();
      await tap(tester, byKey('activation-check'));
      expect(byKey('activation-not-taken'), findsOneWidget);
      expect(tester.widget<SelectableText>(byKey('activation-said')).data, 'device not found');
      expect(byKey('activation-code'), findsNothing);
    });

    testWidgets('a refused card: said in our words and in theirs, and the same receiver can take another', (tester) async {
      final server = _server(onCard: (_) => _says('CODE_REFUSED', said: 'invalid Code'));
      await _open(tester, server);
      await _scanReceiver(tester);
      await _typeCard(tester);
      expect(byKey('activation-result-codeRefused'), findsOneWidget);
      expect(tester.widget<SelectableText>(byKey('activation-said')).data, 'invalid Code');
      await tap(tester, byKey('activation-again'));
      expect(byKey('activation-receiver-ok'), findsOneWidget);
      expect(byKey('activation-code'), findsOneWidget);
      expect(_sent(server, Endpoints.liveActivation), hasLength(1));
    });

    testWidgets('no clear answer sends the shop to the receiver\'s date, and says neither yes nor no', (tester) async {
      await _open(tester, _server(onCard: (_) => _says('UNSURE')), lang: 'ar');
      await _scanReceiver(tester);
      await _typeCard(tester);
      expect(byKey('activation-result-unsure'), findsOneWidget);
      expect(find.textContaining('انظر إلى التاريخ على شاشة الجهاز'), findsOneWidget);
    });

    testWidgets('our own server would not try', (tester) async {
      await _open(tester, _server(onCard: (_) => throw const ApiException('TOO_MANY — too many tries. Wait ten minutes.', 429)));
      await _scanReceiver(tester);
      await _typeCard(tester);
      expect(byKey('activation-result-not-tried'), findsOneWidget);
      expect(find.text('Too many tries. Wait ten minutes.'), findsOneWidget);
    });

    testWidgets('the page cannot be left while the card is on its way', (tester) async {
      final answer = Completer<void>();
      final server = _SlowServer(_server(), answer.future);
      await _open(tester, server);
      await _scanReceiver(tester);
      await tester.enterText(byKey('activation-code'), _code);
      await tester.pumpAndSettle();
      await tester.tap(byKey('activation-go'));
      await tester.pump();
      expect(byKey('activation-working'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(byKey('activation-working'), findsOneWidget);
      answer.complete();
      await tester.pumpAndSettle();
      expect(byKey('activation-result-activated'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ActivationPage), findsNothing);
    });
  });

  group('a card bought for it', () {
    Future<void> buy(WidgetTester tester) async {
      await _scanReceiver(tester);
      await tap(tester, byKey('activation-buy-NJ-1M'));
      expect(byKey('pos-sell-and-copy'), findsNothing);
      expect(find.byIcon(Icons.add), findsNothing, reason: 'one receiver, one card');
      await tap(tester, find.text('Buy & activate'));
    }

    testWidgets('is sold, activated, and printed once, with the answer on the screen', (tester) async {
      final server = _server();
      final printer = await _open(tester, server, printer: _Printer(true));
      await buy(tester);
      expect(byKey('activation-result-activated'), findsOneWidget);
      await _paper(tester);
      expect(_sent(server, Endpoints.productDraw), hasLength(1));
      expect({..._sent(server, Endpoints.liveActivation).single}..remove('ref'), {'receiver': receiverQr, 'code': _code, 'saleId': 'op-7'});
      expect(printer.jobs, hasLength(1));
      expect([for (final (i, p) in server.posted.indexed) if (p.path == Endpoints.productConfirmPrint) server.queries[i]],
          [{'id': 'op-7', 'printed': true}], reason: 'and the sale is reported printed');
      expect(find.text(_code), findsNothing, reason: 'the code is on the paper, not left on the screen');
    });

    testWidgets('refused: it is sold all the same, so it is printed, and can be tried again', (tester) async {
      var tries = 0;
      final server = _server(onCard: (_) => ++tries == 1 ? _says('NOT_SENT') : _says('ACTIVATED'));
      final printer = await _open(tester, server, printer: _Printer(true));
      await buy(tester);
      expect(byKey('activation-result-notSent'), findsOneWidget);
      await _paper(tester);
      expect(printer.jobs, hasLength(1));
      await tap(tester, byKey('activation-again'));
      expect(byKey('activation-result-activated'), findsOneWidget);
      final sent = _sent(server, Endpoints.liveActivation);
      expect(sent.map((b) => b['code']).toSet(), {_code});
      expect(sent.map((b) => b['ref']).toSet(), hasLength(2));
      await _paper(tester);
      expect(_sent(server, Endpoints.productDraw), hasLength(1), reason: 'never a second card');
      expect(printer.jobs, hasLength(1), reason: 'nor a second receipt');
    });

    testWidgets('without a printer its code is one tap away, to copy or share', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await _open(tester, _server());
      await buy(tester);
      expect(byKey('activation-print-error'), findsNothing);
      await tap(tester, byKey('activation-receipt'));
      expect(find.text(_code), findsOneWidget);
      await tap(tester, find.text('Copy PIN'));
      expect(copied, [_code]);
    });

    testWidgets('the printer failed: said, and the receipt can be asked for again', (tester) async {
      await _open(tester, _server(), printer: _Printer(true, fails: true));
      await _scanReceiver(tester);
      await tap(tester, byKey('activation-buy-NJ-1M'));
      await tap(tester, find.text('Buy & activate'));
      await _paper(tester);
      expect(byKey('activation-result-activated'), findsOneWidget);
      expect(byKey('activation-print-error'), findsOneWidget);
      expect(byKey('activation-receipt'), findsOneWidget);
    });

    testWidgets('no card came: nothing is activated', (tester) async {
      final server = _server(sale: () => throw const ApiException('OUT_OF_STOCK', 409));
      await _open(tester, server);
      await buy(tester);
      expect(find.text('Retry'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(byKey('activation-receiver-ok'), findsOneWidget);
      expect(_sent(server, Endpoints.liveActivation), isEmpty);
    });

    testWidgets('no balance for it: nothing is bought', (tester) async {
      final server = _server(affordable: 0);
      await _open(tester, server);
      await buy(tester);
      expect(byKey('pos-no-balance-dialog'), findsOneWidget);
      expect(_sent(server, Endpoints.productDraw), isEmpty);
    });
  });

  for (final lang in ['ar', 'en']) {
    testWidgets('every step fits a small screen ($lang)', (tester) async {
      await _open(tester, _server(), lang: lang, width: 320, height: 533);
      await _scanReceiver(tester);
      await tap(tester, byKey('activation-buy-NJ-12M'));
      await tap(tester, find.text(lang == 'ar' ? 'شراء وتفعيل' : 'Buy & activate'));
      expect(byKey('activation-result-activated'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the keyboard stays while a number is typed, on a small screen too', (tester) async {
    await _open(tester, _server(), camera: false, width: 320, height: 533);
    addTearDown(tester.view.resetViewInsets);
    Future<void> type(String key, String text) async {
      await tester.tap(byKey(key));
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pump();
      for (var i = 1; i <= text.length; i++) {
        tester.testTextInput.updateEditingValue(
            TextEditingValue(text: text.substring(0, i), selection: TextSelection.collapsed(offset: i)));
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue, reason: '$key after ${text.substring(0, i)}');
      }
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
    }

    await type('activation-user-id', _userId);
    await tap(tester, byKey('activation-check'));
    await type('activation-code', _code);
    expect(byKey('activation-go'), findsOneWidget);
  });
}

/// Holds the answer to a card back until [until].
class _SlowServer extends FakeServer {
  _SlowServer(FakeServer s, this.until) : super(data: s.data, answer: s.answer);
  final Future<void> until;

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    if (path == Endpoints.liveActivation) await until;
    return super.post(path, data: data, params: params);
  }
}
