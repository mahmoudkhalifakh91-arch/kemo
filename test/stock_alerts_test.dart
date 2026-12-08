import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/core/stock_alerts.dart';

final now = DateTime(2026, 11, 30, 12);

PosData dataWith(Product p, {int salesDays = 5, double qty = 4}) {
  final d = PosData(products: [p]);
  for (var i = 1; i <= salesDays; i++) {
    d.completeSale(
      [CartLine(id: i, productId: p.id, soldAs: soldUnit, quantity: qty, unitPrice: 10, unitCost: 5)],
      now: now.subtract(Duration(days: i)),
    );
  }
  return d;
}

void main() {
  test('اقتراح الشراء بيعتمد على متوسط البيع + الحد الأدنى', () {
    final d = dataWith(const Product(id: 1, name: 'صنف', stock: 100, minStock: 90, sellPrice: 10, buyPrice: 5));
    final a = reorderAdvice(d, d.product(1)!, now: now);
    expect(a.windowDays, 6); // أول بيع من 5 أيام
    expect(a.soldQty, 20);
    expect(a.invoices, 5);
    expect(a.dailyAvg, closeTo(20 / 6, 0.001));
    expect(a.suggested, 57);
    expect(a.cappedByMax, false);
  });

  test('الكمية المقترحة ما بتعدّيش الحد الأقصى', () {
    final d = dataWith(const Product(id: 1, name: 'صنف', stock: 100, minStock: 90, maxStock: 100, sellPrice: 10, buyPrice: 5));
    final a = reorderAdvice(d, d.product(1)!, now: now);
    expect(a.cappedByMax, true);
    expect(a.suggested, 20);
  });

  test('من غير مبيعات: يرجّع المخزون لضعف الحد الأدنى، والشيكارة بتتقرّب لشكاير كاملة', () {
    final d = PosData(products: [
      const Product(
        id: 2,
        name: 'أسمنت',
        sellMode: modeBulk,
        stock: 100,
        minStock: 100,
        bagWeightKg: 50,
        bagPrice: 200,
        sellPrice: 4,
      ),
    ]);
    final a = reorderAdvice(d, d.product(2)!, now: now);
    expect(a.hasSales, false);
    expect(a.daysLeft, isNull);
    expect(a.suggested, 100); // شيكارتين
  });

  test('قوائم الحد الأدنى والأقصى', () {
    final d = PosData(products: [
      const Product(id: 1, name: 'قليل', stock: 1, minStock: 5),
      const Product(id: 2, name: 'كتير', stock: 50, minStock: 5, maxStock: 50),
      const Product(id: 3, name: 'عادي', stock: 20, minStock: 5, maxStock: 100),
    ]);
    expect(lowStockAdvice(d, now: now).map((a) => a.product.name), ['قليل']);
    expect(highStockAdvice(d, now: now).map((a) => a.product.name), ['كتير']);
  });
}
