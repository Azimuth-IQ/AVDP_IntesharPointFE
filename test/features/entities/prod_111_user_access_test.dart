import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/user_access_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-111 (Ammar, 14 Dec): HQ sets the sections and buttons of ONE user of an agent.
class _Recorder implements HttpClientAdapter {
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    last = o;
    return ResponseBody.fromString('{"status":200,"message":"ok","data":"ok"}', 200,
        headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all sections ticked saves none (= every section, as before); fewer saves exactly those', () {
    expect(capabilitiesFor(kUserSectionChoices.toSet(), mainAgent: true), isEmpty);
    expect(capabilitiesFor({Capability.VIEW_REPORTS}, mainAgent: true), {Capability.VIEW_REPORTS});
    // A sub-agent has no pricing section: the other three ticked = all.
    expect(capabilitiesFor({Capability.VIEW_REPORTS, Capability.MANAGE_POS, Capability.CREATE_TRANSACTIONS}, mainAgent: false),
        isEmpty);
  });

  test('a user\'s hidden options are read, kept by copyWith, and never sent back in an entity save', () {
    final u = EntityUser.fromJson({'phone': '07700000002', 'role': 'ADMIN', 'hiddenFeatures': ['pos.archive']});
    expect(u.hiddenFeatures, ['pos.archive']);
    expect(u.copyWith(role: UserRole.ADMIN).hiddenFeatures, ['pos.archive']);
    expect(u.toJson().containsKey('hiddenFeatures'), isFalse);
  });

  test('saving sends the sections and the hidden options together', () async {
    SharedPreferences.setMockInitialValues({'jwt_token': 'header.payload.sig'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final host = _Recorder();
    c.read(dioProvider).httpClientAdapter = host;
    await EntityRepository(c.read(apiClientProvider)).updateUser(
      phone: '07700000002',
      role: UserRole.ADMIN,
      capabilities: {Capability.VIEW_REPORTS},
      hiddenFeatures: ['pos.archive', 'nav.chat'],
    );
    final body = host.last!.data as Map;
    expect(host.last!.method, 'PUT');
    expect(body['hiddenFeatures'], ['pos.archive', 'nav.chat']);
    expect(body['capabilities'], ['VIEW_REPORTS']);
  });

  testWidgets('the dialog starts from what the user has and returns the change', (tester) async {
    UserAccess? got;
    const user = EntityUser(phone: '07700000002', role: UserRole.ADMIN, hiddenFeatures: ['pos.archive']);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(
            onPressed: () async => got = await showUserAccessDialog(ctx, user: user, mainAgent: true),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    FilterChip chip(String label) => tester.widget<FilterChip>(find.widgetWithText(FilterChip, label));
    expect(chip('Archive').selected, isFalse, reason: 'hidden for this user');
    expect(chip('Edit').selected, isTrue);
    expect(chip('View reports').selected, isTrue, reason: 'no capabilities = every section');
    await tester.tap(find.widgetWithText(FilterChip, 'Edit'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(got!.hidden, ['pos.edit', 'pos.archive']);
    expect(got!.capabilities, isEmpty);
  });
}
