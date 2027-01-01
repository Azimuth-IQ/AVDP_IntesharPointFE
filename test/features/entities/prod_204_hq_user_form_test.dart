import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/features/entities/presentation/hq_users_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-204 (the client, 31 Dec): «عند إضافة مستخدم جديد ادمن - اتاحة الأقسام وتفاصيلها للاضهار او الاخفاء»: HQ chooses for
/// each of its users the sections of the menu and the buttons on them.
const _boss = {'id': 'u1', 'phone': '07700000001', 'role': 'ADMIN', 'capabilities': ['AGENT_ADMIN']};

Map<String, dynamic> _user(String phone, List<String> lines, {Map<String, dynamic> more = const {}}) =>
    {'id': 'u-$phone', 'phone': phone, 'role': 'ADMIN', 'capabilities': ['VIEW_PRICE_LOG'], 'hqOptions': lines, ...more};

class _Server extends FakeServer {
  _Server(List<Map<String, dynamic>> users, {List<Map<String, dynamic>> archived = const [], super.answer})
      : super(data: {Endpoints.entityUsers: (_) => users, Endpoints.entityUsersArchived: (_) => archived});

  /// What was saved of a user who exists already.
  final saved = <Map<String, dynamic>>[];

  @override
  Future<Response<dynamic>> put(String path, {dynamic data, Map<String, dynamic>? params}) async {
    expect(path, Endpoints.entityUserUpdate);
    saved.add((data as Map).cast<String, dynamic>());
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': 'ok'});
  }
}

/// A session that counts how often it is read again.
class _Session extends FakeSession {
  _Session({super.lines, super.on, super.topUps});
  static int readAgain = 0;
  @override
  Future<void> refresh() async => readAgain++;
}

List<String> _with(String page) => [page, for (final b in hqButtonsOf(page)) b.key];

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({'current_phone': '07700000001'});
    _Session.readAgain = 0;
  });

  Finder section(String key) => byKey('hq-section-$key');
  Finder button(String key) => byKey('hq-button-$key');
  bool ticked(WidgetTester t, Finder f) => switch (t.widget(f)) {
        final CheckboxListTile s => s.value!,
        final FilterChip b => b.selected,
        final w => throw StateError('$w'),
      };
  String? note(WidgetTester t, String key) => (t.widget<CheckboxListTile>(section(key)).secondary as Text?)?.data;

  Future<_Server> page(WidgetTester t, _Server server,
      {List<String>? mine, bool rabiaa = true, bool asiacell = false, String lang = 'en', double width = 900, double height = 5200}) async {
    await open(t, server, const HqUsersPage(),
        lang: lang, width: width, height: height, session: () => _Session(lines: mine, on: rabiaa, topUps: asiacell));
    return server;
  }

  Future<void> newUser(WidgetTester t) async {
    await tap(t, find.text('Add supervisor'));
    await t.enterText(find.widgetWithText(TextField, 'Phone'), '07709000001');
    await t.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextFormField)), 'Strong#204');
    await t.pump();
  }

  Future<void> save(WidgetTester t) => tap(t, byKey('hq-user-save'));
  Finder error() => byKey('hq-user-error');

  group('a new user', () {
    testWidgets('starts with nothing, and with nothing it is not saved', (t) async {
      final server = await page(t, _Server([_boss]));
      await newUser(t);
      for (final s in kHqSections.where((s) => s.page == null && s.key != 'hq.masal')) {
        expect(ticked(t, section(s.key)), isFalse, reason: s.key);
      }
      expect(find.byType(FilterChip), findsNothing, reason: 'the buttons come with their section');
      await save(t);
      expect(t.widget<Text>(error()).data, 'Choose at least one section, or full access.');
      expect(server.posted, isEmpty);
    });

    testWidgets('a section comes with all its buttons, each can be taken away, and exactly that is sent', (t) async {
      final server = await page(t, _Server([_boss]));
      await newUser(t);
      await tap(t, section('hq.takeBack'));
      await tap(t, section('hq.pos'));
      for (final b in hqButtonsOf('hq.pos')) {
        expect(ticked(t, button(b.key)), isTrue, reason: b.key);
      }
      expect(note(t, 'hq.pos'), isNull, reason: 'complete');
      await tap(t, button('hq.pos.delete'));
      await tap(t, button('hq.pos.points'));
      expect(note(t, 'hq.pos'), '10 of 12');
      await save(t);
      expect(server.posted.single, sent(Endpoints.entityUserAdd, {
        'entityId': 'me', 'phone': '07709000001', 'password': 'Strong#204', 'role': 'ADMIN',
        // No permission at all would mean «everything» to a server that doesn't know the sections.
        'capabilities': ['VIEW_PRICE_LOG'],
        'hqOptions': [for (final k in _with('hq.pos')) if (!['hq.pos.delete', 'hq.pos.points'].contains(k)) k, 'hq.takeBack'],
      }));
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('User added'), findsOneWidget);
      expect(server.read.where((r) => r.path == Endpoints.entityUsers), hasLength(2), reason: 'the list is read again');
    });

    testWidgets('full access is one switch: no list goes along', (t) async {
      final server = await page(t, _Server([_boss]));
      await newUser(t);
      await tap(t, section('hq.chat'));
      await tap(t, byKey('hq-user-everything'));
      expect(find.byType(CheckboxListTile), findsNothing);
      await save(t);
      expect(server.posted.single.body['capabilities'], ['AGENT_ADMIN']);
      expect(server.posted.single.body.containsKey('hqOptions'), isFalse);
    });

    testWidgets('switched on by mistake, the ticks are still there', (t) async {
      await page(t, _Server([_boss]));
      await newUser(t);
      await tap(t, section('hq.chat'));
      await tap(t, byKey('hq-user-everything'));
      await tap(t, byKey('hq-user-everything'));
      expect(ticked(t, section('hq.chat')), isTrue);
      expect(ticked(t, section('hq.slider')), isFalse);
    });

    testWidgets('a phone or a password that is missing is asked for first', (t) async {
      final server = await page(t, _Server([_boss]));
      await tap(t, find.text('Add supervisor'));
      await save(t);
      expect(t.widget<Text>(error()).data, 'Enter a phone');
      await t.enterText(find.widgetWithText(TextField, 'Phone'), '07709000001');
      await save(t);
      expect(t.widget<Text>(error()).data, 'Enter a password');
      await t.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextFormField)), 'weak');
      await save(t);
      expect(t.widget<Text>(error()).data, isNotEmpty);
      expect(server.posted, isEmpty);
    });

    testWidgets('what the server refuses is said beside the button, and the form stays', (t) async {
      await page(t, _Server([_boss], answer: {
        Endpoints.entityUserAdd: (_) => throw ApiException('رقم الهاتف مستخدم · This phone is in use', 400),
      }));
      await newUser(t);
      await tap(t, section('hq.chat'));
      await save(t);
      expect(t.widget<Text>(error()).data, 'This phone is in use');
      expect(ticked(t, section('hq.chat')), isTrue);
    });
  });

  group('sections and buttons', () {
    testWidgets('a section without its buttons is for reading', (t) async {
      final server = await page(t, _Server([_boss]));
      await newUser(t);
      await tap(t, section('hq.catalog'));
      await tap(t, button('hq.catalog.edit'));
      await tap(t, button('hq.catalog.delete'));
      expect(note(t, 'hq.catalog'), 'View only');
      await save(t);
      expect(server.posted.single.body['hqOptions'], ['hq.catalog']);
    });

    testWidgets('the reports are nothing without one of their three groups', (t) async {
      await page(t, _Server([_boss]));
      await newUser(t);
      await tap(t, section('hq.reports'));
      await tap(t, button('hq.reports.money'));
      await tap(t, button('hq.reports.stock'));
      expect(note(t, 'hq.reports'), '1 of 3');
      await tap(t, button('hq.reports.activity'));
      expect(ticked(t, section('hq.reports')), isFalse);
      expect(button('hq.reports.money'), findsNothing);
    });

    testWidgets('a section that goes takes its buttons along', (t) async {
      final server = await page(t, _Server([_boss]));
      await newUser(t);
      await tap(t, section('hq.chat'));
      await tap(t, section('hq.pos'));
      await tap(t, section('hq.pos'));
      await save(t);
      expect(server.posted.single.body['hqOptions'], ['hq.chat']);
    });

    testWidgets('all of them in one tap, and none', (t) async {
      final server = await page(t, _Server([_boss]), asiacell: true);
      await newUser(t);
      await tap(t, find.text('Select all'));
      await tap(t, find.text('Clear'));
      await save(t);
      expect(error(), findsOneWidget);
      await tap(t, find.text('Select all'));
      await save(t);
      expect(server.posted.single.body['hqOptions'], [for (final s in kHqSections) s.key]);
    });

    testWidgets('a supplier\'s page stands there while that one is switched on', (t) async {
      await page(t, _Server([_boss]), rabiaa: false);
      await newUser(t);
      expect(section('hq.nojoom'), findsNothing);
      expect(section('hq.masal'), findsNothing);
      await page(t, _Server([_boss]), asiacell: true);
      await newUser(t);
      expect(section('hq.nojoom'), findsOneWidget);
      expect(section('hq.masal'), findsOneWidget);
    });
  });

  group('a user who exists', () {
    testWidgets('opens with what it has, and the change is saved', (t) async {
      final server = await page(t, _Server([_boss, _user('07709000002', ['hq.catalog', 'hq.catalog.edit', 'hq.chat'])]));
      await tap(t, find.byTooltip('Sections and buttons').last);
      expect(t.widget<TextField>(find.widgetWithText(TextField, 'Phone')).enabled, isFalse);
      expect(find.text('Initial password'), findsNothing);
      expect(note(t, 'hq.catalog'), '1 of 2');
      await tap(t, section('hq.chat'));
      await tap(t, button('hq.catalog.delete'));
      await save(t);
      expect(server.saved.single, {
        'phone': '07709000002', 'role': 'ADMIN', 'capabilities': ['VIEW_PRICE_LOG'],
        'hqOptions': ['hq.catalog', 'hq.catalog.edit', 'hq.catalog.delete'],
      });
      expect(find.textContaining('the next time the website is opened'), findsOneWidget);
      expect(_Session.readAgain, 0, reason: 'somebody else');
    });

    testWidgets('with full access: switched off, everything is ticked and can be taken away', (t) async {
      final server = await page(t, _Server([_boss]));
      await tap(t, find.byTooltip('Sections and buttons'));
      expect(find.byType(CheckboxListTile), findsNothing);
      await tap(t, byKey('hq-user-everything'));
      for (final s in kHqSections.where((s) => !s.key.startsWith('hq.masal'))) {
        expect(ticked(t, s.page == null ? section(s.key) : button(s.key)), isTrue, reason: s.key);
      }
      await tap(t, section('hq.users'));
      await save(t);
      expect(server.saved.single['hqOptions'], isNot(contains('hq.users')));
      expect(server.saved.single['hqOptions'], contains('hq.workingHours'));
      await t.pumpAndSettle();
      expect(_Session.readAgain, 1, reason: 'its own account: the menu follows at once');
    });
  });

  group('the page', () {
    testWidgets('says on each card what is open', (t) async {
      await page(t, _Server([
        _boss,
        _user('07709000002', ['hq.reports', 'hq.reports.money', 'hq.catalog', 'hq.chat', 'hq.pos', ...hqButtonsOf('hq.pos').map((b) => b.key)]),
      ]));
      expect(find.text('Full access'), findsOneWidget);
      for (final chip in ['Reports · 1 of 3', 'Catalog · View only', 'Conversations', 'POS points']) {
        expect(find.text(chip), findsOneWidget, reason: chip);
      }
    });

    testWidgets('a new password goes in the body, not in the address', (t) async {
      final server = await page(t, _Server([_boss, _user('07709000002', ['hq.chat'])]));
      await tap(t, find.byTooltip('Reset password').last);
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField)), 'weak');
      await tap(t, find.text('Save'));
      expect(server.posted, isEmpty, reason: 'the strong rule holds here too');
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField)), 'Strong#204');
      await tap(t, find.text('Save'));
      expect(server.posted.single, sent(Endpoints.entityResetPassword, {'password': 'Strong#204'}));
      expect(server.queries.single, {'id': 'me', 'phone': '07709000002'});
      expect(find.text('Password reset'), findsOneWidget);
    });

    testWidgets('a user with chosen sections gives no more than it has, and leaves those with more alone', (t) async {
      final server = await page(
        t,
        _Server(
          [_boss, _user('07709000002', ['hq.chat']), _user('07709000003', ['hq.chat', 'hq.slider'])],
          archived: [
            _user('07709000004', ['hq.chat'], more: {'archivedAt': '2026-12-31T21:30:00Z', 'archivedBy': '07700000001'}),
            {..._boss, 'phone': '07709000005', 'archivedAt': '2026-12-31T21:30:00Z'},
          ],
        ),
        mine: ['hq.chat', 'hq.users'],
      );
      for (final name in ['Reset password', 'Reset 2FA', 'Sections and buttons', 'Archive user']) {
        expect(find.byTooltip(name), findsOneWidget, reason: '$name: only for the one with the same or less');
      }
      await newUser(t);
      expect(byKey('hq-user-everything'), findsNothing);
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      await tap(t, find.text('Select all'));
      await save(t);
      expect(server.posted.single.body['hqOptions'], ['hq.chat', 'hq.users']);

      await tap(t, find.textContaining('Archived'));
      expect(find.text('Archived 2027-01-01 00:30 by 07700000001'), findsOneWidget, reason: 'the time in Baghdad');
      expect(find.byKey(const Key('restore-user-07709000004')), findsOneWidget);
      expect(find.byKey(const Key('restore-user-07709000005')), findsNothing);
    });

    for (final (lang, width, height) in [('ar', 360.0, 740.0), ('en', 360.0, 740.0), ('ar', 1280.0, 900.0), ('en', 1280.0, 900.0)]) {
      testWidgets('fits at ${width.round()} wide in $lang, with everything ticked', (t) async {
        final all = [for (final s in kHqSections) s.key];
        await page(t, _Server([_boss, _user('07709000002', all.where((k) => k != 'hq.pos.delete').toList())]),
            lang: lang, width: width, height: height, asiacell: true);
        await tap(t, find.byTooltip(lang == 'ar' ? 'الأقسام والأزرار' : 'Sections and buttons').last);
        expect(t.takeException(), isNull);
        await t.scrollUntilVisible(section('hq.workingHours'), 300,
            scrollable: find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first);
        expect(t.takeException(), isNull);
        expect(byKey('hq-user-save').hitTestable(), findsOneWidget, reason: 'the button stays in reach');
      });
    }
  });
}
