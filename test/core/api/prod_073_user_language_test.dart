import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';

/// PROD-073 (full recheck, 4 Dec): server messages carry "عربي · English"; the sign-in screen showed an Arabic title
/// over an English body. Only the user's language is shown now. Role names were English on Arabic screens too.
void main() {
  const both = 'رقم الهاتف أو كلمة المرور غير صحيحة — بقيت محاولتان · The phone number or password is incorrect — 2 tries left';

  test('a bilingual message shows only the user\'s language', () {
    expect(inUserLanguage(both, true), 'رقم الهاتف أو كلمة المرور غير صحيحة — بقيت محاولتان');
    expect(inUserLanguage(both, false), 'The phone number or password is incorrect — 2 tries left');
  });

  test('a one-language message, or one without the separator, is left as it is', () {
    expect(inUserLanguage('The phone number or password is incorrect', true), 'The phone number or password is incorrect');
    expect(inUserLanguage('هذا الحساب موقوف', false), 'هذا الحساب موقوف');
  });

  test('three parts keep every part in the user\'s language', () {
    const three = 'Prices applied · 2 below the parent\'s price were not applied · 2 سعر أقل من سعر الجهة الأعلى لم يُطبَّق';
    expect(inUserLanguage(three, true), '2 سعر أقل من سعر الجهة الأعلى لم يُطبَّق');
    expect(inUserLanguage(three, false), 'Prices applied · 2 below the parent\'s price were not applied');
  });

  test('role names follow the screen language', () {
    expect(EntityType.AGENT1.labelFor(true), 'وكيل رئيسي');
    expect(EntityType.AGENT2.labelFor(true), 'وكيل فرعي');
    expect(EntityType.STORE.labelFor(true), 'نقطة بيع');
    expect(EntityType.AGENT1.labelFor(false), 'Main Agent');
  });
}
