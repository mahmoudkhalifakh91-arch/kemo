import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/login_email.dart';

void main() {
  test('الإيميل بيفضل زي ما هو بعد قص المسافات', () {
    expect(loginEmail('  boss@shop.com '), 'boss@shop.com');
  });

  test('اسم المستخدم بيتحول لإيميل داخلي بحروف صغيرة', () {
    expect(loginEmail(' Ahmed '), 'ahmed@pos.khalifa.local');
  });
}
