import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/statement.dart';

void main() {
  StatementEntry e(DateTime d, {double plus = 0, double minus = 0, int? sale}) =>
      StatementEntry(d, 't', '', plus: plus, minus: minus, saleNumber: sale);

  // رصيد مرحّل 100 + فاتورة 500 (٥ يناير) + دفعة 200 (١٠ يناير) + فاتورة 300 (٢٠ يناير) + دفعة 50 (٣ فبراير)
  final data = StatementData([
    e(DateTime(1970), plus: 100),
    e(DateTime(2027, 1, 5, 10), plus: 500, sale: 1001),
    e(DateTime(2027, 1, 10, 9), minus: 200),
    e(DateTime(2027, 1, 20, 23, 59), plus: 300, sale: 1002),
    e(DateTime(2027, 2, 3, 12), minus: 50),
  ], 650);

  test('من غير فلتر: كل الحركات والرصيد النهائي = رصيد الكشف', () {
    final v = applyPeriod(data);
    expect(v.filtered, false);
    expect(v.rows.length, 5);
    expect(v.opening, 0);
    expect(v.totalPlus, 900);
    expect(v.totalMinus, 250);
    expect(v.closing, 650);
    expect(v.rows.map((r) => r.balance).toList(), [100, 600, 400, 700, 650]);
  });

  test('فلتر الفترة: اللي قبلها بيتجمّع في رصيد أول الفترة والرصيد الجاري يكمّل منه', () {
    final v = applyPeriod(data, from: DateTime(2027, 1, 10), to: DateTime(2027, 1, 20));
    expect(v.filtered, true);
    expect(v.opening, 600); // 100 + 500
    expect(v.rows.length, 2);
    expect(v.rows.map((r) => r.balance).toList(), [400, 700]);
    expect(v.totalPlus, 300);
    expect(v.totalMinus, 200);
    expect(v.closing, 700);
  });

  test('تاريخ النهاية شامل اليوم كله (حتى 11:59 م) ومبيدخلش اليوم اللي بعده', () {
    final v = applyPeriod(data, from: DateTime(2027, 1, 1), to: DateTime(2027, 1, 20));
    expect(v.rows.length, 3);
    expect(v.rows.last.entry.saleNumber, 1002);
    expect(v.closing, 700);
  });

  test('الرصيد المرحّل القديم بيدخل في رصيد أول الفترة لما الفترة تبدأ بعده', () {
    final v = applyPeriod(data, from: DateTime(2027, 2, 1), to: DateTime(2027, 2, 28));
    expect(v.opening, 700);
    expect(v.rows.length, 1);
    expect(v.closing, 650);
  });

  test('فترة من غير حركات: الرصيد في نهايتها = رصيد أولها', () {
    final v = applyPeriod(data, from: DateTime(2027, 3, 1), to: DateTime(2027, 3, 31));
    expect(v.rows.length, 0);
    expect(v.opening, 650);
    expect(v.closing, 650);
    expect(v.totalPlus, 0);
  });

  test('تقسيم صفحات A4', () {
    expect(a4PageSizes(0), [0]);
    expect(a4PageSizes(5), [5]);
    // آخر صفحة لازم يبقى فيها مكان للرصيد النهائي
    expect(a4PageSizes(a4FirstPageRows - a4FooterRows), [a4FirstPageRows - a4FooterRows]);
    final tight = a4PageSizes(a4FirstPageRows); // داخلة في الصفحة بس مفيش مكان للإجماليات
    expect(tight.length, 2);
    expect(tight.fold<int>(0, (a, b) => a + b), a4FirstPageRows);
    for (final n in [1, 9, 10, 13, 14, 15, 31, 32, 33, 50, 100, 237]) {
      final s = a4PageSizes(n);
      expect(s.fold<int>(0, (a, b) => a + b), n); // مفيش صف بيضيع
      expect(s.first <= a4FirstPageRows, true);
      for (final x in s.skip(1)) {
        expect(x <= a4NextPageRows, true);
      }
      final cap = s.length == 1 ? a4FirstPageRows : a4NextPageRows;
      expect(s.last + a4FooterRows <= cap, true); // الرصيد النهائي داخل آخر صفحة
    }
  });
}
