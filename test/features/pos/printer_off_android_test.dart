import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/pos/presentation/printer_picker_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-048: the website and an iPhone (the web app in Safari) have no printer. The printer screen there spun
/// forever and reported an error, because the Bluetooth search started anyway and never finished.
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('off Android the Bluetooth search answers "nothing" at once and stopping it is harmless', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(PrinterService.printingSupported, isFalse);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final service = container.read(printerServiceProvider.notifier);
    final results = await service.scan().toList(); // completes: the stream is closed
    expect(results, [isEmpty]);
    service.stopScan(); // no throw
  });

  testWidgets('off Android the printer screen says printing is on the Android POS — no spinner, no search',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        locale: Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PrinterPickerPage(),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('أندرويد فقط'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox()); // leaving the screen stops nothing that would throw
    debugDefaultTargetPlatformOverride = null;
  });

  test('on Android printing is supported (the POS devices)', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(PrinterService.printingSupported, isTrue);
  });
}
