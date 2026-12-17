import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/format.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

/// معسل: العلبة 250 جم، والمخزون بالكيلو (10 كجم = 40 علبة)، وبيتباع سايب بالكيلو.
Product molasses({double stock = 10}) => Product(
      id: 800,
      name: 'معسل تفاحتين',
      sellMode: modeBulk,
      unitLabel: 'كجم',
      bagLabel: 'علبة',
      bagWeightKg: 0.25,
      bagPrice: 100,
      sellPrice: 380,
      buyPrice: 300,
      stock: stock,
      minStock: 1,
    );

void main() {
  test('نص مخزون المعسل بالعلبة والسايب', () {
    expect(bagStockText(10, 0.25, withTotal: true, bag: 'علبة'), '40 علبة (10 كجم)');
    expect(bagStockText(1.1, 0.25, bag: 'علبة'), '4 علبة + 0.10 كجم');
    expect(bagStockText(0.1, 0.25, bag: 'علبة'), '0.10 كجم فرط');
    // مشكلة الكسور العشرية: 0.3 / 0.1 لازم تطلع 3 مش 2
    expect(bagStockText(0.3, 0.1, bag: 'علبة'), '3 علبة');
  });

  test('اسم العبوة الافتراضي شيكارة وبيتحفظ في JSON', () {
    expect(const Product(id: 1, name: 'فحم', sellMode: modeBulk).bagName, 'شيكارة');
    final back = Product.fromJson(molasses().toJson());
    expect(back.bagName, 'علبة');
    expect(back.labelFor(soldBag), 'علبة');
    expect(back.stockText, '40 علبة (10 كجم)');
  });

  test('بيع علب وسايب من المعسل بيخصم بالكيلو', () {
    final d = PosData.sample();
    final p = molasses();
    d.saveProduct(p);
    final s = d.completeSale([
      CartLine(id: 1, productId: p.id, soldAs: soldBag, quantity: 3, unitPrice: 100, unitCost: p.bagCost, bagWeightKg: 0.25),
      CartLine(id: 2, productId: p.id, soldAs: soldKilo, quantity: 0.5, unitPrice: 380, unitCost: 300),
    ]);
    expect(d.product(p.id)!.stock, closeTo(10 - 0.75 - 0.5, 0.0001));
    expect(s.total, 300 + 190);
    expect(s.items.first.unitLabel, 'علبة');
  });

  test('الحفظ بيرفض عبوة وزنها صفر برسالة فيها اسم العبوة', () {
    final d = PosData.sample();
    final bad = Product(id: 801, name: 'س', sellMode: modeBulk, bagLabel: 'علبة', bagWeightKg: 0, bagPrice: 10, sellPrice: 5);
    expect(() => d.saveProduct(bad), throwsA(isA<PosException>()));
  });
}
