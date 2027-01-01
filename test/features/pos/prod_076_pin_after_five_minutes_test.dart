import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pos/domain/pin_relock.dart';

/// PROD-076 (the client, 6 Dec 10:05): «نكدر نخلي كل 5 دقائق يطلبة في حال كان خافي او غالق الجهاز»
/// — ask for the PIN again only after 5 minutes away (screen off, or out of the app).
void main() {
  final t0 = DateTime(2026, 12, 6, 10, 0);

  bool needs(Duration away, {bool handOff = false, bool lockOff = false}) =>
      posNeedsPinOnResume(pausedAt: t0, resumedAt: t0.add(away), handOff: handOff, lockOff: lockOff);

  test('the grace is 5 minutes', () {
    expect(posPinGrace, const Duration(minutes: 5));
  });

  test('a short trip goes straight back to selling', () {
    expect(needs(Duration.zero), isFalse);
    expect(needs(const Duration(seconds: 90)), isFalse);
    expect(needs(const Duration(minutes: 4, seconds: 59)), isFalse);
  });

  test('5 minutes or more away asks for the PIN', () {
    expect(needs(const Duration(minutes: 5)), isTrue);
    expect(needs(const Duration(hours: 3)), isTrue);
  });

  test('a trip the app started itself never asks', () {
    expect(needs(const Duration(minutes: 30), handOff: true), isFalse);
  });

  test('PROD-193: a shop that switched its PIN off is never asked', () {
    expect(needs(const Duration(hours: 3), lockOff: true), isFalse);
    expect(needs(const Duration(minutes: -10), lockOff: true), isFalse);
  });

  test('a clock that went backwards asks', () {
    expect(needs(const Duration(minutes: -10)), isTrue);
  });

  test('the POS home decides with it on every return from the background', () {
    final home = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();
    expect(home, contains('final ours = left != null && HandOff.consume(left);'));
    expect(home, contains('posNeedsPinOnResume(pausedAt: since, resumedAt: DateTime.now(), handOff: ours, lockOff: _lockOff)'));
  });
}
