import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

void main() {
  (PosData, int) withSale() {
    final d = PosData.sample();
    final p = d.products.firstWhere((x) => x.sellMode == modeUnit && x.stock >= 5);
    final s = d.completeSale([
      CartLine(id: 1, productId: p.id, soldAs: soldUnit, quantity: 2, unitPrice: p.sellPrice, unitCost: p.buyPrice),
    ]);
    return (d, s.number);
  }

  Sale saleOf(PosData d, int n) => d.sales.firstWhere((x) => x.number == n);

  test('الموظف مينفعش يعدّل فاتورة إلا لو المدير فتح التعديل', () {
    final (d, n) = withSale();
    expect(() => d.editSale(n, [1], 0, byManager: false), throwsA(isA<PosException>()));
    expect(saleOf(d, n).items.first.quantity, 2);
  });

  test('المدير يفتح التعديل والموظف يعدّل مرة وبعدها بيتقفل لوحده', () {
    final (d, n) = withSale();
    d.setSaleEditOpen(n, true);
    expect(saleOf(d, n).editOpen, true);

    d.editSale(n, [1], 0, byManager: false);
    expect(saleOf(d, n).items.first.quantity, 1);
    expect(saleOf(d, n).editOpen, false);

    expect(() => d.editSale(n, [2], 0, byManager: false), throwsA(isA<PosException>()));
  });

  test('editOpen بيتحفظ ويرجع من JSON، والفواتير القديمة مقفولة', () {
    final (d, n) = withSale();
    final s = saleOf(d, n).withEditOpen(true);
    expect(Sale.fromJson(s.toJson()).editOpen, true);
    final old = s.toJson()..remove('editOpen');
    expect(Sale.fromJson(old).editOpen, false);
  });
}
