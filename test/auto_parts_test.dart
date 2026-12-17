import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';

const starter = Product(
  id: 1,
  name: 'مارش لانسر',
  category: 'مارش كامل',
  partNo: 'M002T85771',
  brand: 'Mitsubishi',
  fitment: 'لانسر 2008-2015',
  spec: '12V 1.4kW',
  condition: 'تجديد',
  shelf: 'A3',
  warrantyDays: 90,
  stock: 5,
  buyPrice: 1500,
  sellPrice: 2200,
);

void main() {
  test('حقول قطع الغيار بتتحفظ وتتقرا من JSON', () {
    final p = Product.fromJson(starter.toJson());
    expect(p.partNo, 'M002T85771');
    expect(p.brand, 'Mitsubishi');
    expect(p.fitment, 'لانسر 2008-2015');
    expect(p.condition, 'تجديد');
    expect(p.warrantyDays, 90);
    expect(p.partLine, 'Mitsubishi  •  M002T85771  •  12V 1.4kW');
  });

  test('الأصناف القديمة من غير الحقول الجديدة بتتقرا عادي', () {
    final p = Product.fromJson({'id': 2, 'name': 'قديم'});
    expect(p.partNo, '');
    expect(p.warrantyDays, 0);
  });

  test('البحث برقم القطعة والماركة والسيارة', () {
    expect(starter.searchText.contains('m002t85771'), true);
    expect(starter.searchText.contains('mitsubishi'), true);
    expect(starter.searchText.contains('لانسر'), true);
    expect(starter.searchText.contains('بيجو'), false);
  });

  test('تعديل المخزون بيحافظ على بيانات القطعة', () {
    final p = starter.copyWith(stock: 3);
    expect(p.stock, 3);
    expect(p.partNo, starter.partNo);
    expect(p.warrantyDays, 90);
  });

  test('الفاتورة بتحفظ رقم القطعة والضمان وقت البيع', () {
    final d = PosData(products: [starter]);
    final sale = d.completeSale([
      CartLine(id: 1, productId: 1, soldAs: soldUnit, quantity: 1, unitPrice: 2200, unitCost: 1500),
    ]);
    expect(sale.items.first.partNo, 'M002T85771');
    expect(sale.items.first.warrantyDays, 90);
    final back = SaleItem.fromJson(sale.items.first.toJson());
    expect(back.partNo, 'M002T85771');
    expect(back.warrantyDays, 90);
    // المرتجع بيكمّل بنفس البيانات
    final r = d.addReturn(sale.number, [1]);
    expect(r.items.first.partNo, 'M002T85771');
  });
}
