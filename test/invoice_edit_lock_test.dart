import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

void main() {
  PosData withSale() {
    final d = PosData.sample();
    final p = d.products.firstWhere((x) => x.sellMode == modeUnit && x.stock >= 5);
    d.completeSale([
      CartLine(id: 1, productId: p.id, soldAs: soldUnit, quantity: 2, unitPrice: p.sellPrice, unitCost: p.buyPrice),
    ]);
    return d;
  }

  test('الموظف مينفعش يعدّل فاتورة إلا لو المدير فتح التعديل', () {
    final d = withSale();
    final n = d.sales.last.number;
    expect(() => d.editSale(n, [1], 0, byManager: false), throwsA(isA<PosException>()));
    expect(d.sales.last.total, isNot(0));
  });

  test('المدير يفتح التعديل والموظف يعدّل مرة وبعدها بيتقفل لوحده', () {
    final d = withSale();
    final n = d.sales.last.number;
    d.setSaleEditOpen(n, true);
    expect(d.sales.last.editOpen, true);

    d.editSale(n, [1], 0, byManager: false);
    expect(d.sales.last.items.first.quantity, 1);
    expect(d.sales.last.editOpen, false);

    expect(() => d.editSale(n, [2], 0, byManager: false), throwsA(isA<PosException>()));
  });

  test('editOpen بيتحفظ ويرجع من JSON، والفواتير القديمة مقفولة', () {
    final d = withSale();
    final s = d.sales.last.withEditOpen(true);
    expect(Sale.fromJson(s.toJson()).editOpen, true);
    final old = s.toJson()..remove('editOpen');
    expect(Sale.fromJson(old).editOpen, false);
  });
}
