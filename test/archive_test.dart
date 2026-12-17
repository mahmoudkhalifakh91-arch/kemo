import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

void main() {
  test('الفواتير القديمة بتفضل محفوظة ومفيش أي مسح تلقائي', () {
    final d = PosData(
      products: [const Product(id: 1, name: 'مارش', stock: 100, buyPrice: 100, sellPrice: 150, minStock: 1)],
    );
    CartLine line(int q) => CartLine(id: q, productId: 1, soldAs: soldUnit, quantity: q.toDouble(), unitPrice: 150, unitCost: 100);
    d.completeSale([line(1)], now: DateTime(2020, 1, 10));
    d.completeSale([line(2)], now: DateTime(2026, 12, 1));
    d.addPurchase(1, 1, 100, now: DateTime(2020, 1, 15));
    expect(d.sales.length, 2);
    expect(d.purchases.length, 1);
  });

  test('ملخصات الشهور القديمة (لو موجودة) بتتحفظ وتتقرا تاني', () {
    final s = AppSettings(archive: [const MonthSummary(month: '2027-01', sales: 600, purchases: 1000, profit: 200, invoices: 2)]);
    final back = AppSettings.fromJson(s.toJson());
    expect(back.archive.length, 1);
    expect(back.archive.first.month, '2027-01');
    expect(back.archive.first.sales, 600);
  });
}
