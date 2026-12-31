import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/shared/widgets/design_system.dart';

import '../features/suppliers/rabiaa_kit.dart' show loadAppFonts;

/// PROD-201 (the client, 31 Dec: «تصغير كل العناوين الرئيسية لكل النظام … وجعل المساحة الأكبر للتفاصيل»): the title of a
/// page is one small line; its short text stands beside it on a computer and under it on a phone.
void main() {
  setUpAll(loadAppFonts); // measured with the real letters

  Future<void> pump(WidgetTester tester, double width, PageHeader header, {String lang = 'ar'}) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildBrandThemes().light,
      home: Directionality(
        textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(body: Column(children: [header])),
      ),
    ));
  }

  const plain = PageHeader(eyebrow: 'الرصيد', title: 'التحويلات', subtitle: 'حوّل الرصيد إلى حساباتك');
  final title = find.text('التحويلات');
  final note = find.text('الرصيد · حوّل الرصيد إلى حساباتك');
  double height(WidgetTester t) => t.getSize(find.byType(PageHeader)).height;

  testWidgets('on a computer everything is one line', (tester) async {
    await pump(tester, 1100, plain);
    expect(tester.widget<Text>(title).style!.fontSize, 20);
    expect(tester.getRect(note).right, lessThan(tester.getRect(title).left), reason: 'beside the title, right to left');
    expect((tester.getCenter(note).dy - tester.getCenter(title).dy).abs(), lessThan(4));
    expect(height(tester), lessThanOrEqualTo(48), reason: 'it was about 124');
  });

  testWidgets('on a phone the short text goes under it', (tester) async {
    await pump(tester, 360, plain);
    expect(tester.getRect(note).top, greaterThanOrEqualTo(tester.getRect(title).bottom));
    expect(height(tester), lessThanOrEqualTo(68));
  });

  testWidgets('a section that only repeats the title is not shown twice, and a page may have no text at all', (tester) async {
    await pump(tester, 1100, const PageHeader(eyebrow: 'التقارير', title: 'التقارير', subtitle: 'مجاميع يمكن تصديرها'));
    expect(find.text('مجاميع يمكن تصديرها'), findsOneWidget);
    await pump(tester, 360, const PageHeader(eyebrow: 'التقارير', title: 'التقارير'));
    expect(find.byType(Text), findsOneWidget);
  });

  testWidgets('a long text is cut, and whole when the mouse rests on it', (tester) async {
    final long = 'كل الحسابات التابعة لك ' * 12;
    await pump(tester, 900, PageHeader(eyebrow: '', title: 'الهيكل', subtitle: long));
    expect(tester.takeException(), isNull);
    expect(height(tester), lessThanOrEqualTo(48));
    expect(tester.widget<Tooltip>(find.byType(Tooltip)).message, long.trim());
  });

  testWidgets('a long account name on a phone takes two readable lines', (tester) async {
    const name = 'شركة الانتشار للتجارة العامة وخدمات الاتصالات';
    await pump(tester, 360, const PageHeader(eyebrow: '', title: name, subtitle: 'وكيل رئيسي'));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text(name)).height, closeTo(48, 1));
    expect(find.ancestor(of: find.text(name), matching: find.byType(FittedBox)), findsNothing);
  });

  for (final (w, lang) in [(360.0, 'ar'), (360.0, 'en'), (412.0, 'ar'), (760.0, 'en'), (1100.0, 'ar')]) {
    testWidgets('the buttons fit beside it: $lang, $w wide', (tester) async {
      await pump(
        tester,
        w,
        lang: lang,
        PageHeader(
          eyebrow: 'Network',
          title: lang == 'ar' ? 'الهيكل التنظيمي' : 'Hierarchy',
          subtitle: 'Every account under you',
          actions: PageActions(
            primary: PageAction(label: lang == 'ar' ? 'إضافة حساب جديد' : 'New account', icon: Icons.add, onPressed: () {}),
            secondary: [PageAction(label: 'Export', icon: Icons.download, onPressed: () {})],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(height(tester), lessThanOrEqualTo(w < 720 ? 110 : 72));
    });
  }

  test('no page draws a large title of its own', () {
    final large = <String>[];
    for (final f in Directory('lib/features').listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('.dart') && f.readAsStringSync().contains('displayLg(')) large.add(f.path.split('/').last);
    }
    expect(large, ['dashboard_page.dart'], reason: 'the balance on the home page');
  });
}
