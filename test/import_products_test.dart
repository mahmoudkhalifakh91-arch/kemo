import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/import_products.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

Uint8List csv(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  test('استيراد CSV: صنف بالقطعة وبالشيكارة وتحديث الموجود', () {
    final d = PosData.sample();
    final before = d.products.length;
    const text = '\uFEFFالاسم,الفئة,الباركود,طريقة البيع,الوحدة,الكمية,سعر الشراء,سعر البيع,الحد الأدنى,الحد الأقصى,وزن الشيكارة,سعر الكيلو\n'
        'صنف تجريبي 1,تجارب,987654321,قطعة,علبة,10,5,8,2,0,,\n'
        'أسمنت تجريبي,مواد,,شيكارة,,4,180,210,1,0,50,\n';
    final prev = parseProducts(readTable(csv(text)), d);
    expect(prev.bad, isEmpty);
    expect(prev.addCount, 2);
    final res = importProducts(d, prev);
    expect(res.added, 2);
    expect(d.products.length, before + 2);
    final cement = d.products.firstWhere((p) => p.name == 'أسمنت تجريبي');
    expect(cement.isBulk, true);
    expect(cement.stock, 200);
    expect(cement.bagPrice, 210);
    expect(cement.sellPrice, 4.2);

    // استيراد تاني بنفس الباركود بيحدّث ولا يكرر
    final prev2 = parseProducts(
      readTable(csv('الاسم,الباركود,الكمية,سعر الشراء,سعر البيع\nاسم جديد,987654321,30,6,9\n')),
      d,
    );
    expect(prev2.updateCount, 1);
    final res2 = importProducts(d, prev2);
    expect(res2.updated, 1);
    expect(d.products.length, before + 2);
    expect(d.products.firstWhere((p) => p.barcode == '987654321').stock, 30);
  });

  test('أخطاء الأسطر بتتعرض ومش بتوقف الباقي', () {
    final d = PosData.sample();
    final prev = parseProducts(
      readTable(csv('الاسم,الكمية,سعر البيع\nسليم,5,10\n,3,4\nغلط,abc,4\n')),
      d,
    );
    expect(prev.good.length, 1);
    expect(prev.bad.length, 2);
  });

  test('من غير عمود الاسم بيرفض الملف', () {
    expect(
      () => parseProducts(readTable(csv('أ,ب\n1,2\n')), PosData.sample()),
      throwsA(isA<PosException>()),
    );
  });

  test('الصنف بالكيلو: استيراد وبيع بكمية عشرية وشراء', () {
    final d = PosData.sample();
    final prev = parseProducts(
      readTable(csv('الاسم,طريقة البيع,الكمية,سعر الشراء,سعر البيع\nمسامير 3 بوصة,كيلو,80,30,45\n')),
      d,
    );
    expect(importProducts(d, prev).added, 1);
    final p = d.products.firstWhere((x) => x.name == 'مسامير 3 بوصة');
    expect(p.isKilo, true);
    expect(p.unitName, 'كجم');
    expect(p.stock, 80);

    final sale = d.completeSale([
      CartLine(id: 1, productId: p.id, soldAs: soldKilo, quantity: 2.5, unitPrice: p.sellPrice, unitCost: p.buyPrice),
    ]);
    expect(sale.total, 112.5);
    expect(d.product(p.id)!.stock, 77.5);

    d.addPurchase(p.id, 10.5, 32);
    expect(d.product(p.id)!.stock, 88);
  });
}
