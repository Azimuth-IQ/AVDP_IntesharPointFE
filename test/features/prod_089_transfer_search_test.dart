import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/balance_transfer/presentation/transfers_page.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';

/// PROD-089 (client, 9 Dec): «عند التحويل لنقطة البيع ارجو ان يكون البحث من خلال اسم الزبون واسم المكتب» — office
/// names repeat, so a transfer recipient is found by the owner's name and phone too.
void main() {
  const shop = EntitySummaryRow(
    id: 'store-1',
    name: 'مكتبة المصطفى',
    ownerName: 'علي فلاح حسن عزيز',
    ownerPhone: '07712733900',
  );

  test('the office name still finds it', () => expect(recipientMatches(shop, 'المصطفى'), isTrue));
  test('the owner\'s name finds it', () => expect(recipientMatches(shop, 'فلاح'), isTrue));
  test('the phone finds it, with or without the leading 0', () {
    expect(recipientMatches(shop, '07712733900'), isTrue);
    expect(recipientMatches(shop, '7712733900'), isTrue);
    expect(recipientMatches(shop, '3390'), isTrue);
  });
  test('too few digits do not match every phone', () => expect(recipientMatches(shop, '07'), isFalse));
  test('an unrelated name does not match', () => expect(recipientMatches(shop, 'حازم'), isFalse));
  test('the transfer history finds a shop by its owner', () {
    expect(ownerMatches('علي فلاح حسن عزيز', '07712733900', 'فلاح'), isTrue);
    expect(ownerMatches('', '', 'x'), isFalse);
  });
}
