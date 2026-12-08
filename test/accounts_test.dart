import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/core/reports.dart';

CartLine unitLine(PosData d, int productId, double qty) {
  final p = d.product(productId)!;
  return CartLine(
    id: 1,
    productId: productId,
    soldAs: soldUnit,
    quantity: qty,
    unitPrice: p.sellPrice,
    unitCost: p.buyPrice,
  );
}

void main() {
  test('البيع بالأجل بيسجل دين على العميل والتحصيل بيصفّره', () {
    final d = PosData.sample();
    final s = d.completeSale(
      [unitLine(d, 1, 2)],
      customerName: 'زبون جديد',
      customerPhone: '01111111111',
      paid: 100,
    );
    expect(s.total, 160);
    expect(s.due, 60);
    expect(s.customerId, isNotNull);
    expect(d.customerDebt(s.customerId!), 60);
    d.addPayment(s.customerId!, 60);
    expect(d.customerDebt(s.customerId!), 0);
  });

  test('البيع بالأجل من غير عميل مرفوض ومبيعش بيتسجل', () {
    final d = PosData.sample();
    expect(() => d.completeSale([unitLine(d, 1, 1)], paid: 10), throwsA(isA<PosException>()));
    expect(d.sales, isEmpty);
    expect(d.product(1)!.stock, 25);
  });

  test('المرتجع بيرجّع المخزون وبينقص الدين أولاً', () {
    final d = PosData.sample();
    final s = d.completeSale([unitLine(d, 1, 3)], customerName: 'عميل', paid: 100); // 240، دين 140
    expect(d.product(1)!.stock, 22);
    final r = d.addReturn(s.number, [2]); // 160
    expect(r.refund, 160);
    expect(r.creditReduction, 140);
    expect(r.cashRefund, 20);
    expect(d.product(1)!.stock, 24);
    expect(d.customerDebt(s.customerId!), 0);
    expect(() => d.addReturn(s.number, [5]), throwsA(isA<PosException>()));
    expect(() => d.deleteSale(s.number), throwsA(isA<PosException>()));
  });

  test('تقرير المبيعات بيخصم المرتجعات', () {
    final d = PosData.sample();
    final s = d.completeSale([unitLine(d, 1, 3)]);
    d.addReturn(s.number, [1]);
    final now = DateTime.now();
    final rep = salesReport(d, DateRange.lastDays(1, now));
    expect(rep.total, 160);
    expect(rep.returns, 80);
  });

  test('الموردين: شراء بالأجل ودفعات', () {
    final d = PosData.sample();
    final id = d.newId();
    d.saveSupplier(Supplier(id: id, name: 'مورد'));
    d.addPurchase(1, 10, 50, supplierId: id, paid: 200); // 500 والمدفوع 200
    expect(d.supplierBalance(id), 300);
    d.addSupplierPayment(id, 300);
    expect(d.supplierBalance(id), 0);
    expect(() => d.addPurchase(1, 1, 50, paid: 10), throwsA(isA<PosException>()));
  });

  test('قفل الوردية بيحسب المتوقع والفرق', () {
    final d = PosData.sample();
    d.completeSale([unitLine(d, 1, 2)], cashier: 'ali'); // 160 كاش
    d.addExpense('كهرباء', 10, cashier: 'ali');
    final sh = d.closeShift('ali', opening: 100, counted: 250);
    expect(sh.expected, 250);
    expect(sh.difference, 0);
    expect(d.lastShift('ali')!.counted, 250);
  });

  test('الحفظ والتحميل بيحافظ على البيانات الجديدة', () {
    final d = PosData.sample();
    final s = d.completeSale([unitLine(d, 1, 2)], customerName: 'عميل', paid: 50);
    d.addExpense('إيجار', 500);
    final back = PosData.fromJson(d.toJson());
    expect(back.sales.first.due, s.due);
    expect(back.expenses.length, 1);
    expect(back.customerDebt(s.customerId!), 110);
  });
}
