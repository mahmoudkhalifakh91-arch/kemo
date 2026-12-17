import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/login_email.dart';

void main() {
  test('الإيميل بيفضل زي ما هو بعد قص المسافات', () {
    expect(loginEmail('  boss@shop.com '), 'boss@shop.com');
  });

  test('اسم المستخدم بيتحول لإيميل داخلي بحروف صغيرة', () {
    expect(loginEmail(' Ahmed '), 'ahmed@pos.khalifa.local');
  });

  test('حساب المطوّر بيتعرف بالإيميل (من غير حساسية لحالة الحروف أو المسافات)', () {
    expect(isDeveloperAccount('mahmoudkhalifa.kh91@gmail.com'), isTrue);
    expect(isDeveloperAccount('  MahmoudKhalifa.KH91@Gmail.com '), isTrue);
    expect(isDeveloperAccount('ahmed'), isFalse);
    expect(isDeveloperAccount('someone@gmail.com'), isFalse);
  });
}
