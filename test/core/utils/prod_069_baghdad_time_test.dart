import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/utils/formatters.dart';

/// PROD-069 (full recheck, 4 Dec): the shop's sales history and statement, the print log, batches, chat,
/// notifications and System Activity printed the server's UTC timestamp — three hours behind the shop's clock, and
/// the previous day after 21:00. They now show Baghdad wall time whatever zone the PC or phone is in.
void main() {
  test('an instant is shown in Baghdad time', () {
    expect(Formatters.baghdadIso('2026-12-04T21:20:44.123Z'), '2026-12-05 00:20');
    expect(Formatters.baghdadIso('2026-12-04T21:20:44Z', seconds: true), '2026-12-05 00:20:44');
    expect(Formatters.baghdadIso('2026-12-04T10:00:00+03:00'), '2026-12-04 10:00');
  });

  test('a bare server timestamp is UTC (the servers run on UTC)', () {
    expect(Formatters.baghdadIso('2026-12-04T21:12:55'), '2026-12-05 00:12');
  });

  test('empty or unreadable input is returned as it came', () {
    expect(Formatters.baghdadIso(''), '');
    expect(Formatters.baghdadIso('yesterday'), 'yesterday');
  });
}
