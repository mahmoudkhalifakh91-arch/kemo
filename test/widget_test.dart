import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

CartLine line(
  PosData d,
  int productId,
  String soldAs,
  double qty, {
  double? price,
  int id = 1,
}) {
  final p = d.product(productId)!;
  final bag = soldAs == soldBag;
  return CartLine(
    id: id,
    productId: productId,
    soldAs: soldAs,
    quantity: qty,
    unitPrice: price ?? (bag ? p.bagPrice : p.sellPrice),
    unitCost: bag ? p.bagCost : p.buyPrice,
    bagWeightKg: bag ? p.bagWeightKg : 0,
  );
}

void main() {
  test('البيع يخصم من المخزون والحذف يرجّعه', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 1, soldUnit, 2)]);
    expect(d.product(1)!.stock, 23);
    d.deleteSale(s.number);
    expect(d.product(1)!.stock, 25);
  });

  test('بيع شيكارة وكيلوهات من نفس الصنف يخصم بالكيلو', () {
    final d = PosData.sample();
    // أسمنت أسود: 1235 كجم، الشيكارة 50 كجم بـ 195، والكيلو بـ 4.5
    final s = d.completeSale([
      line(d, 6, soldBag, 2, id: 1),
      line(d, 6, soldKilo, 5.5, id: 2),
    ]);
    expect(d.product(6)!.stock, 1235 - 100 - 5.5);
    expect(s.subtotal, 2 * 195 + 5.5 * 4.5);
    // ربح الشيكارة = 195 - 175 = 20، وربح الكيلو = 1
    expect(s.profit, 2 * 20 + 5.5 * 1);
    d.deleteSale(s.number);
    expect(d.product(6)!.stock, 1235);
  });

  test('البيع بالمبلغ يحسب الكيلو من المبلغ', () {
    final d = PosData.sample();
    // 50 جنيه ÷ 4.5 = 11.11 كجم
    final qty = (50 / 4.5 * 100).round() / 100;
    final price = (50 / qty * 10000).round() / 10000;
    final s = d.completeSale([line(d, 6, soldKilo, qty, price: price)]);
    expect(s.total, 50);
    expect(d.product(6)!.stock, closeTo(1235 - qty, 0.001));
  });

  test('لا يمكن بيع أكتر من المتاح (مجموع الشكائر والكيلو)', () {
    final d = PosData.sample();
    expect(
      () => d.completeSale([
        line(d, 7, soldBag, 8, id: 1), // 400 كجم من 420
        line(d, 7, soldKilo, 25, id: 2), // الإجمالي 425 > 420
      ]),
      throwsA(isA<PosException>()),
    );
    expect(d.product(7)!.stock, 420);
  });

  test('تعديل الفاتورة يرجّع الفرق للمخزن بالكيلو', () {
    final d = PosData.sample();
    final s = d.completeSale([line(d, 6, soldBag, 3)]);
    expect(d.product(6)!.stock, 1235 - 150);
    d.editSale(s.number, [1], 0);
    expect(d.product(6)!.stock, 1235 - 50);
    expect(() => d.editSale(s.number, [1.5], 0), throwsA(isA<PosException>()));
  });

  test('شراء بالشيكارة يزوّد المخزون بالكيلو ويحدّث سعر الكيلو', () {
    final d = PosData.sample();
    d.addPurchase(6, 4, 200, unit: soldBag); // 4 شكائر بـ 200 للشيكارة
    expect(d.product(6)!.stock, 1235 + 200);
    expect(d.product(6)!.buyPrice, 4);
    expect(d.product(6)!.bagCost, 200);
    d.addPurchase(6, 10, 4.2, unit: soldKilo);
    expect(d.product(6)!.stock, 1235 + 210);
  });

  test('المنتج بالكيلو يحتاج وزن شيكارة وأسعار', () {
    final d = PosData.sample();
    expect(
      () => d.saveProduct(const Product(id: 99, name: 'جير', sellMode: modeBulk, sellPrice: 3)),
      throwsA(isA<PosException>()),
    );
  });

  test('الحفظ والاسترجاع بيحافظ على الصورة وبيانات الشيكارة', () {
    final d = PosData.sample();
    final back = PosData.fromJson(d.toJson());
    final p = back.product(6)!;
    expect(p.isBulk, true);
    expect(p.bagWeightKg, 50);
    expect(p.image, 'asset:cement');
    expect(p.stockText, '24 شيكارة + 35 كجم (1235 كجم)');
  });

  test('بيانات قديمة بدون الحقول الجديدة بتتقرا عادي', () {
    final old = Product.fromJson({
      'id': 1,
      'name': 'صنبور',
      'stock': 25,
      'minStock': 5,
      'buyPrice': 50,
      'sellPrice': 80,
    });
    expect(old.sellMode, modeUnit);
    expect(old.image, '');
    expect(old.stock, 25);
  });
}
