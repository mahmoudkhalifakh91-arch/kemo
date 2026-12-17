import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

/// سجائر: السيجارة هي الأساس، العلبة = 20 سيجارة، القاروصة = 10 علب = 200 سيجارة.
Product cigarettes({double stock = 1037}) => Product(
      id: 900,
      name: 'سجائر اختبار',
      unitLabel: 'سيجارة',
      stock: stock,
      buyPrice: 3.5, // 70 للعلبة
      sellPrice: 4, // 80 للعلبة
      units: const [
        ProductUnit(name: 'علبة', factor: 20, price: 80, barcode: '111'),
        ProductUnit(name: 'قاروصة', factor: 200, price: 780, barcode: '222'),
      ],
    );

CartLine lineFor(Product p, double factor, double qty) {
  final u = p.sellUnitByFactor(factor)!;
  return CartLine(
    id: 1,
    productId: p.id,
    soldAs: u.isBase ? soldUnit : soldPack,
    quantity: qty,
    unitPrice: u.price,
    unitCost: u.cost,
    factor: u.isBase ? 1 : u.factor,
    unitLabel: u.name,
  );
}

void main() {
  test('نص المخزون موزّع على القاروصة والعلبة والسيجارة', () {
    final p = cigarettes();
    expect(p.qtyText(1037), '5 قاروصة + 1 علبة + 17 سيجارة');
    expect(p.qtyText(200), '1 قاروصة');
    expect(p.qtyText(0), '0 سيجارة');
    expect(p.sellUnits.map((u) => u.name).toList(), ['سيجارة', 'علبة', 'قاروصة']);
    expect(p.sellUnits[2].cost, 700); // تكلفة القاروصة = 3.5 × 200
  });

  test('البيع بالقاروصة والعلبة والفرط بيخصم صح من المخزن', () {
    final d = PosData.sample();
    final p = cigarettes();
    d.saveProduct(p);
    final before = d.product(p.id)!.stock;
    final s = d.completeSale([
      lineFor(p, 200, 1), // قاروصة
      lineFor(p, 20, 3), // 3 علب
      lineFor(p, 1, 7), // 7 سيجارة
    ]);
    expect(d.product(p.id)!.stock, before - 200 - 60 - 7);
    expect(s.total, 780 + 240 + 28);
    expect(s.items.map((i) => i.unitLabel).toList(), ['قاروصة', 'علبة', 'سيجارة']);
    expect(s.items[0].stockUse, 200);
  });

  test('مينفعش تبيع أكتر من المتاح بوحدة كبيرة', () {
    final d = PosData.sample();
    final p = cigarettes(stock: 150);
    d.saveProduct(p);
    expect(() => d.completeSale([lineFor(p, 200, 1)]), throwsA(isA<PosException>()));
    expect(d.product(p.id)!.stock, 150);
  });

  test('المرتجع بيرجّع المخزون بالمعامل الصحيح', () {
    final d = PosData.sample();
    final p = cigarettes();
    d.saveProduct(p);
    final s = d.completeSale([lineFor(p, 20, 5)]); // 100 سيجارة
    expect(d.product(p.id)!.stock, 937);
    d.addReturn(s.number, [2]); // رجّع علبتين
    expect(d.product(p.id)!.stock, 977);
  });

  test('تعديل الفاتورة بيظبط المخزن بالوحدة', () {
    final d = PosData.sample();
    final p = cigarettes();
    d.saveProduct(p);
    final s = d.completeSale([lineFor(p, 20, 5)]);
    d.editSale(s.number, [3], 0);
    expect(d.product(p.id)!.stock, 1037 - 60);
  });

  test('الشراء بالقاروصة بيزوّد المخزن بالسجاير ويحسب التكلفة للسيجارة', () {
    final d = PosData.sample();
    final p = cigarettes(stock: 0);
    d.saveProduct(p);
    d.addPurchase(p.id, 2, 700, unit: soldPack, packFactor: 200);
    final saved = d.product(p.id)!;
    expect(saved.stock, 400);
    expect(saved.buyPrice, closeTo(3.5, 0.0001));
    expect(() => d.addPurchase(p.id, 1, 10, unit: soldPack, packFactor: 33), throwsA(isA<PosException>()));
  });

  test('تحقق الوحدات والباركود', () {
    final d = PosData.sample();
    Product with_(List<ProductUnit> u, {int id = 901}) => Product(
          id: id,
          name: 'x$id',
          unitLabel: 'سيجارة',
          stock: 10,
          sellPrice: 4,
          units: u,
        );
    expect(() => d.saveProduct(with_(const [ProductUnit(name: 'علبة', factor: 1, price: 80)])), throwsA(isA<PosException>()));
    expect(
      () => d.saveProduct(with_(const [ProductUnit(name: 'علبة', factor: 20, price: 80), ProductUnit(name: 'كرتونة', factor: 10, price: 700)])),
      throwsA(isA<PosException>()),
    );
    expect(() => d.saveProduct(with_(const [ProductUnit(name: 'سيجارة', factor: 20, price: 80)])), throwsA(isA<PosException>()));
    d.saveProduct(cigarettes());
    // باركود وحدة مستخدم في منتج آخر
    expect(
      () => d.saveProduct(with_(const [ProductUnit(name: 'علبة', factor: 20, price: 80, barcode: '111')], id: 902)),
      throwsA(isA<PosException>()),
    );
  });

  test('تحويل JSON بيحافظ على الوحدات', () {
    final p = cigarettes();
    final back = Product.fromJson(p.toJson());
    expect(back.units.length, 2);
    expect(back.units[1].factor, 200);
    expect(back.units[0].barcode, '111');
    expect(Product.fromJson({...p.toJson()}..remove('units')).hasUnits, false);
  });
}
