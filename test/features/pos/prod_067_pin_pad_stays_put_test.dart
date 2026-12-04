import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/data/pos_pin_repository.dart';
import 'package:inteshar/features/pos/domain/pin_verify_result.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_lock_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-067 (full recheck, 4 Dec): after a wrong PIN the red message sat above the pad, and the first digit of the
/// next try removed it — the pad jumped up one row, so the cashier's next digits hit the keys below the ones aimed
/// at: a wrong PIN after a wrong PIN, then the lockout. The message now stays until the next answer replaces it.
class _FakeRepo extends PosPinRepository {
  _FakeRepo() : super(ApiClient(Dio()));
  final tried = <String>[];

  @override
  Future<PinVerifyResult> verifyPin(String pin) async {
    tried.add(pin);
    if (pin == '4826') return const PinVerifyResult(reason: PinVerifyReason.ok);
    return const PinVerifyResult(reason: PinVerifyReason.wrongPin, attemptsLeft: 3);
  }
}

void main() {
  testWidgets('a wrong PIN leaves the pad where it is while the next PIN is typed', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _FakeRepo();
    final router = GoRouter(initialLocation: '/pos/pin-lock', routes: [
      GoRoute(path: '/pos/pin-lock', builder: (_, _) => const PosPinLockPage()),
      GoRoute(path: '/pos/home', builder: (_, _) => const Scaffold(body: Text('HOME'))),
      GoRoute(path: '/pos/pin-setup', builder: (_, _) => const Scaffold(body: Text('SETUP'))),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [posPinRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pumpAndSettle(); // the background probe ('') answers "wrong PIN": no message for it

    Future<void> type(String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    await type('1111');
    final message = find.textContaining('3');
    expect(message, findsWidgets, reason: 'the wrong-PIN message with the tries left');
    final fiveBefore = tester.getCenter(find.text('5'));

    // The first digit of the next try: the pad must not move, the message stays.
    await tester.tap(find.text('4'));
    await tester.pump();
    expect(tester.getCenter(find.text('5')), fiveBefore, reason: 'the pad jumped — the next digits would hit other keys');
    expect(message, findsWidgets);

    // The rest of the right PIN, tapped where the keys were: it unlocks.
    await type('826');
    expect(repo.tried.where((p) => p.isNotEmpty), ['1111', '4826']);
    expect(find.text('HOME'), findsOneWidget);
  });
}
