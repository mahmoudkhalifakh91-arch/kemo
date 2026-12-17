import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

CartLine line(PosData d, int productId, double qty) {
  final p = d.product(productId)!;
  return CartLine(
    id: 1,
    productId: productId,
    soldAs: soldUnit,
    quantity: qty,
    unitPrice: p.sellPrice,
    unitCost: p.buyPrice,
    bagWeightKg: 0,
  );
}

void main() {
  test('الموظف مايقدرش يعدّل فاتورة لسه المدير ماأذنش فيها', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, 2)]);
    d.actorIsManager = false;
    expect(() => d.editSale(s.number, [1], 0), throwsA(isA<PosException>()));
    expect(d.sales.first.items.first.quantity, 2);
    expect(d.product(1)!.stock, 23);
  });

  test('الموظف مايقدرش يفتح التعديل ولا يحذف ولا يرجّع', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, 2)]);
    d.actorIsManager = false;
    expect(() => d.openSaleEdit(s.number), throwsA(isA<PosException>()));
    expect(() => d.deleteSale(s.number), throwsA(isA<PosException>()));
    expect(() => d.addReturn(s.number, [1]), throwsA(isA<PosException>()));
  });

  test('المدير يفتح التعديل والموظف يعدّل مرة واحدة وبعدها تتقفل', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, 2)]);
    d.actor = 'المدير';
    d.openSaleEdit(s.number);
    expect(d.sales.first.editOpen, true);
    expect(d.sales.first.editOpenBy, 'المدير');

    d.actorIsManager = false;
    d.actor = 'كاشير';
    d.editSale(s.number, [1], 0);
    expect(d.sales.first.items.first.quantity, 1);
    expect(d.product(1)!.stock, 24);
    expect(d.sales.first.editOpen, false);
    expect(d.logs.first.details.contains('بإذن المدير'), true);

    expect(() => d.editSale(s.number, [2], 0), throwsA(isA<PosException>()));
  });

  test('المدير يقفل التعديل قبل ما الموظف يستخدمه', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, 2)]);
    d.openSaleEdit(s.number);
    d.closeSaleEdit(s.number);
    d.actorIsManager = false;
    expect(() => d.editSale(s.number, [1], 0), throwsA(isA<PosException>()));
  });

  test('المدير يعدّل أي فاتورة من غير فتح', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, 2)]);
    d.editSale(s.number, [1], 0);
    expect(d.sales.first.items.first.quantity, 1);
  });

  test('حالة التعديل بتتحفظ وتتقرا من JSON', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, 2)]);
    d.actor = 'المدير';
    d.openSaleEdit(s.number);
    final back = Sale.fromJson(d.sales.first.toJson());
    expect(back.editOpen, true);
    expect(back.editOpenBy, 'المدير');
    expect(Sale.fromJson({...s.toJson()}..remove('editOpen')).editOpen, false);
  });
}
