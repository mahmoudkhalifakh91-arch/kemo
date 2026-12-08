import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

PosData build() {
  final d = PosData(
    products: [const Product(id: 1, name: 'مارش', stock: 100, buyPrice: 100, sellPrice: 150, minStock: 1)],
    customers: [const Customer(id: 5, name: 'عميل', phone: '010')],
    suppliers: [const Supplier(id: 6, name: 'مورد')],
  );
  CartLine line(int q) => CartLine(id: q, productId: 1, soldAs: soldUnit, quantity: q.toDouble(), unitPrice: 150, unitCost: 100);
  // يناير: فاتورتين، واحدة نقدي وواحدة أجل (عليها 100)
  d.completeSale([line(2)], now: DateTime(2027, 1, 10)); // 300
  d.completeSale([line(2)], customerId: 5, paid: 200, now: DateTime(2027, 1, 20)); // 300، الباقي 100
  // فبراير
  d.completeSale([line(1)], now: DateTime(2027, 2, 5)); // 150
  // مارس: مرتجع من فاتورة نقدي
  final s = d.completeSale([line(2)], now: DateTime(2027, 3, 8)); // 300
  d.addReturn(s.number, [1], now: DateTime(2027, 3, 9)); // -150
  // أبريل: لازم تفضل
  d.completeSale([line(1)], now: DateTime(2027, 4, 2));
  // مشتريات: يناير بالأجل من المورد، وأبريل
  d.addPurchase(1, 10, 100, supplierId: 6, paid: 400, now: DateTime(2027, 1, 15)); // 1000، الباقي 600
  d.addPurchase(1, 1, 100, now: DateTime(2027, 4, 15));
  return d;
}

void main() {
  test('موعد القطع: 1 يوليو بيمسح يناير لمارس، و1 يناير بيمسح لحد سبتمبر', () {
    expect(PosData.archiveCutoffFor(DateTime(2027, 7, 1)), DateTime(2027, 4, 1));
    expect(PosData.archiveCutoffFor(DateTime(2027, 12, 31)), DateTime(2027, 4, 1));
    expect(PosData.archiveCutoffFor(DateTime(2028, 1, 1)), DateTime(2027, 10, 1));
    expect(PosData.archiveCutoffFor(DateTime(2028, 6, 30)), DateTime(2027, 10, 1));
  });

  test('الأرشفة بتحفظ ملخص كل شهر وتمسح الفواتير والمشتريات القديمة بس', () {
    final d = build();
    final stockBefore = d.product(1)!.stock;
    final n = d.archiveBefore(DateTime(2027, 4, 1));
    expect(n, greaterThan(0));
    expect(d.sales.length, 1); // فاتورة أبريل بس
    expect(d.returns, isEmpty);
    expect(d.purchases.length, 1);
    expect(d.product(1)!.stock, stockBefore); // المخزون ما اتغيرش

    final jan = d.settings.archive.firstWhere((m) => m.month == '2027-01');
    expect(jan.sales, 600);
    expect(jan.invoices, 2);
    expect(jan.profit, 200); // (300-200) + (300-200)
    expect(jan.purchases, 1000);
    final feb = d.settings.archive.firstWhere((m) => m.month == '2027-02');
    expect(feb.sales, 150);
    expect(feb.profit, 50);
    final mar = d.settings.archive.firstWhere((m) => m.month == '2027-03');
    expect(mar.sales, 150); // 300 - مرتجع 150
    expect(mar.profit, 50); // 100 - 50
    expect(d.settings.archive.map((m) => m.month).toList(), ['2027-01', '2027-02', '2027-03']);
  });

  test('دين العميل ورصيد المورد بيفضلوا زي ما هما بعد الأرشفة', () {
    final d = build();
    expect(d.customerDebt(5), 100);
    expect(d.supplierBalance(6), 600);
    d.archiveBefore(DateTime(2027, 4, 1));
    expect(d.sales.where((s) => s.customerId == 5), isEmpty);
    expect(d.customerDebt(5), 100);
    expect(d.supplierBalance(6), 600);
    // التحصيل بعد الأرشفة بيشتغل عادي
    d.addPayment(5, 40, now: DateTime(2027, 5, 1));
    expect(d.customerDebt(5), 60);
    d.addSupplierPayment(6, 100, now: DateTime(2027, 5, 1));
    expect(d.supplierBalance(6), 500);
  });

  test('تعديل بيانات العميل مبيمسحش الرصيد المرحّل', () {
    final d = build();
    d.archiveBefore(DateTime(2027, 4, 1));
    d.saveCustomer(const Customer(id: 5, name: 'اسم جديد', phone: '011'));
    expect(d.customerDebt(5), 100);
  });

  test('التشغيل التلقائي: أول مرة بيسجّل بس من غير مسح، وبعدين بيأرشف في الموعد', () {
    final d = build();
    expect(d.runAutoArchive(now: DateTime(2027, 1, 5)), 0); // تسجيل أول مرة
    expect(d.sales.length, 5);
    expect(d.runAutoArchive(now: DateTime(2027, 6, 30)), 0); // لسه مجاش الموعد
    expect(d.sales.length, 5);
    expect(d.runAutoArchive(now: DateTime(2027, 7, 1)), greaterThan(0));
    expect(d.sales.length, 1);
    expect(d.runAutoArchive(now: DateTime(2027, 7, 2)), 0); // مبيتكررش
    expect(d.settings.archive.length, 3);
  });

  test('ملخص الشهور بيتحفظ مع الإعدادات ويتقرا تاني', () {
    final d = build();
    d.archiveBefore(DateTime(2027, 4, 1));
    final back = AppSettings.fromJson(d.settings.toJson());
    expect(back.archive.length, 3);
    expect(back.archive.first.month, '2027-01');
    expect(back.archive.first.sales, 600);
  });
}
