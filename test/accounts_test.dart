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
  });

  test('حذف فاتورة عليها مرتجع: المخزون والدين يترجعوا صح والمرتجع يتحذف معاها', () {
    final d = PosData.sample();
    d.actorIsManager = true;
    final before = d.product(1)!.stock;
    final s = d.completeSale([unitLine(d, 1, 3)], customerName: 'عميل', paid: 100); // 240، دين 140
    final cid = s.customerId!;
    d.addReturn(s.number, [2]); // رجع 2 للمخزن
    expect(d.product(1)!.stock, before - 1);
    d.deleteSale(s.number);
    expect(d.product(1)!.stock, before); // رجع الواحد اللي كان لسه مع العميل بس
    expect(d.sales, isEmpty);
    expect(d.returns, isEmpty);
    expect(d.customerDebt(cid), 0);
  });

  test('صافي مبيعات وكمية اليوم بعد المرتجع', () {
    final d = PosData.sample();
    final s = d.completeSale([unitLine(d, 1, 3)]); // 240، 3 قطع
    expect(d.salesOfDay(DateTime.now()), 240);
    expect(d.qtyOfDay(DateTime.now()), 3);
    d.addReturn(s.number, [1]); // 80
    expect(d.returnsOfDay(DateTime.now()), 80);
    expect(d.salesOfDay(DateTime.now()), 160);
    expect(d.qtyOfDay(DateTime.now()), 2);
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

  test('عميل جديد بمديونية سابقة: الدين يظهر والسداد ينزّله', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 900, name: 'عميل قديم', page: '12', openingBalance: 500));
    expect(d.customerDebt(900), 500);
    d.addPayment(900, 200);
    expect(d.customerDebt(900), 300);
    expect(d.customers.firstWhere((c) => c.id == 900).page, '12');
  });

  test('تعديل عميل: الرصيد السابق مبيتغيّرش إلا لو setOpening', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 902, name: 'س', openingBalance: 100));
    d.saveCustomer(const Customer(id: 902, name: 'س', openingBalance: 999));
    expect(d.customerDebt(902), 100);
    d.saveCustomer(const Customer(id: 902, name: 'س', openingBalance: 250), setOpening: true);
    expect(d.customerDebt(902), 250);
  });

  test('الحد الأقصى للدين: البيع بالأجل اللي يعدّيه يترفض', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 901, name: 'محدود', creditLimit: 300, openingBalance: 100));
    // فاتورة 240 كلها آجل: الدين يبقى 340 وده أكبر من 300
    expect(() => d.completeSale([unitLine(d, 1, 3)], customerId: 901, paid: 0), throwsA(isA<PosException>()));
    expect(() => d.previewSale([unitLine(d, 1, 3)], customerId: 901, paid: 0), throwsA(isA<PosException>()));
    expect(d.sales, isEmpty); // الرفض ما سجّلش حاجة
    final s = d.completeSale([unitLine(d, 1, 2)], customerId: 901, paid: 0); // 160: الدين 260 مسموح
    expect(s.due, 160);
    expect(d.customerDebt(901), 260);
  });

  test('مبيعات وأرباح الوردية تتصفر بعد قفل الوردية وتبدأ من جديد', () {
    final d = PosData.sample();
    d.completeSale([unitLine(d, 1, 2)], cashier: 'ali'); // 160، ربح (80-50)*2=60
    expect(d.shiftTotals('ali').sales, 160);
    expect(d.shiftTotals('ali').profit, 60);
    d.closeShift('ali', opening: 0, counted: 160);
    expect(d.shiftTotals('ali').sales, 0);
    expect(d.shiftTotals('ali').profit, 0);
    d.completeSale([unitLine(d, 1, 1)], cashier: 'ali'); // 80 بس بعد القفل
    expect(d.shiftTotals('ali').sales, 80);
    // كاشير تاني مابيتأثرش بقفل وردية ali
    d.completeSale([unitLine(d, 1, 1)], cashier: 'sara');
    expect(d.shiftTotals('sara').sales, 80);
  });
  test('فايض المدفوع عن قيمة الفاتورة بيتحصّل تلقائي من الدين السابق (جزئي)', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 950, name: 'سامي', openingBalance: 100));
    final s = d.completeSale([unitLine(d, 1, 2)], customerId: 950, paid: 180); // net=160، فايض=20
    expect(s.due, 0);
    expect(s.oldDebtCollected, 20);
    expect(d.customerDebt(950), 80); // 100 - 20
    expect(d.payments.first.customerId, 950);
    expect(d.payments.first.amount, 20);
  });

  test('فايض المدفوع لو أكبر من الدين السابق بيتحصّل منه بس، والباقي مش بيتسجل كدين سالب', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 951, name: 'منى', openingBalance: 30));
    final s = d.completeSale([unitLine(d, 1, 2)], customerId: 951, paid: 250); // net=160، فايض=90
    expect(s.oldDebtCollected, 30); // الدين كله بس، الباقي (60) فكة للعميل
    expect(d.customerDebt(951), 0);
  });

  test('previewSale بيحسب الفايض للعرض بس من غير ما يسجل دفعة أو يغيّر دين العميل', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 952, name: 'كريم', openingBalance: 100));
    final paymentsBefore = d.payments.length;
    final draft = d.previewSale([unitLine(d, 1, 2)], customerId: 952, paid: 180);
    expect(draft.oldDebtCollected, 20);
    expect(d.payments.length, paymentsBefore); // مفيش دفعة اتسجلت فعلاً
    expect(d.customerDebt(952), 100); // الدين لسه زي ما هو
  });

  test('مورد جديد بمبلغ مستحق سابق: يظهر في supplierBalance والدفع ينزّله', () {
    final d = PosData.sample();
    d.saveSupplier(const Supplier(id: 960, name: 'مورد قديم', openingBalance: 400));
    expect(d.supplierBalance(960), 400);
    d.addSupplierPayment(960, 150);
    expect(d.supplierBalance(960), 250);
  });

  test('تعديل مورد: المبلغ السابق مبيتغيّرش إلا لو setOpening', () {
    final d = PosData.sample();
    d.saveSupplier(const Supplier(id: 961, name: 'م', openingBalance: 100));
    d.saveSupplier(const Supplier(id: 961, name: 'م', openingBalance: 999));
    expect(d.supplierBalance(961), 100);
    d.saveSupplier(const Supplier(id: 961, name: 'م', openingBalance: 300), setOpening: true);
    expect(d.supplierBalance(961), 300);
  });


  test('إضافة دين يدوي بيزوّد المديونية وبيتحفظ ويتسجل في الدفعات بعد كده', () {
    final d = PosData.sample();
    d.saveCustomer(const Customer(id: 960, name: 'حسام', openingBalance: 900));
    d.addDebt(960, 250, note: 'فاتورة منسية');
    expect(d.customerDebt(960), 1150);
    expect(() => d.addDebt(960, 0), throwsA(isA<PosException>()));
    d.addPayment(960, 150);
    expect(d.customerDebt(960), 1000);
    final back = PosData.fromJson(d.toJson());
    expect(back.customerDebt(960), 1000);
    expect(back.debtAdds.single.note, 'فاتورة منسية');
  });

  test('إضافة دين يدوي للمورد بيزوّد المستحق وبيتحفظ ومعاه الحذف محمي', () {
    final d = PosData.sample();
    d.saveSupplier(const Supplier(id: 970, name: 'مورد', openingBalance: 100));
    d.addSupplierDebt(970, 400, note: 'مشتريات منسية');
    expect(d.supplierBalance(970), 500);
    expect(() => d.addSupplierDebt(970, -1), throwsA(isA<PosException>()));
    d.addSupplierPayment(970, 200);
    expect(d.supplierBalance(970), 300);
    final back = PosData.fromJson(d.toJson());
    expect(back.supplierBalance(970), 300);
    expect(() => back.deleteSupplier(970), throwsA(isA<PosException>()));
  });

  test('نص قاروصة مسموح لو طلع قطع كاملة، والقطعة الواحدة لازم عدد صحيح', () {
    CartLine line(String soldAs, double factor) => CartLine(
          id: 1,
          productId: 1,
          soldAs: soldAs,
          quantity: 1,
          unitPrice: 10,
          unitCost: 5,
          factor: factor,
        );
    expect(line(soldPack, 200).quantityOk(0.5), isTrue); // نص قاروصة = 100 سيجارة
    expect(line(soldPack, 20).quantityOk(0.25), isTrue); // ربع علبة = 5 سجائر
    expect(line(soldPack, 3).quantityOk(0.5), isFalse); // 1.5 قطعة مينفعش
    expect(line(soldUnit, 1).quantityOk(0.5), isFalse); // نص سيجارة مينفعش
    expect(line(soldUnit, 1).quantityOk(3), isTrue);
  });
}
