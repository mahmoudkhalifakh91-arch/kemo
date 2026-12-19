import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/global_ids.dart';
import 'package:khalifa_pos/core/firestore_codec.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/core/sync_diff.dart';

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
  group('الأرقام العالمية بدون حروف أجهزة', () {
    test('الفواتير القديمة بتتعرض زي ما هي والجديدة أرقام طويلة متقسمة', () {
      expect(invoiceLabel(1050), '1050');
      expect(invoiceLabel(invoiceStart(1)), 'A-1001');
      expect(invoiceLabel(invoiceStart(2) + 4), 'B-1005');
      expect(invoiceLabel(1234567890123456), '1234-5678-9012-3456');
    });

    test('الأرقام الجديدة في النطاق الآمن ومش بتتكرر عملياً', () {
      final ids = {for (var i = 0; i < 1000; i++) newGlobalId()};
      expect(ids.length, 1000);
      expect(ids.every(isGlobalId), isTrue);
    });

    test('معاينة الفاتورة والحفظ بيستخدموا نفس الرقم العالمي', () {
      final d = PosData.sample();
      final draft = d.previewSale([unitLine(d, 1, 1)]);
      expect(isGlobalId(draft.number), isTrue);
      final sale = d.completeSale([unitLine(d, 1, 1)]);
      expect(sale.number, draft.number);
    });
  });

  group('تحويل Firestore', () {
    test('الإرسال والاستقبال بيرجّع نفس البيانات', () {
      final m = <String, dynamic>{
        'name': 'صنبور',
        'qty': 2,
        'price': 1.5,
        'ok': true,
        'none': null,
        'tags': ['a', 'b'],
        'nested': {'x': 1, 'y': 'z'},
        'empty': <Object?>[],
        'big': 1234567890123456,
      };
      expect(decodeFields(encodeFields(m)), equals(m));
    });

    test('الأرقام الصحيحة بتتبعت integerValue والكسور doubleValue', () {
      expect(encodeValue(3), {'integerValue': '3'});
      expect(encodeValue(1.5), {'doubleValue': 1.5});
      expect(encodeValue(double.nan), {'doubleValue': 0.0});
    });
  });

  group('رصد التغييرات', () {
    test('بيع بيطلّع فاتورة جديدة وخصم مخزون وعميل جديد، ومفيش تكرار', () {
      final d = PosData.sample();
      final shadow = SyncShadow()..snapshot(d, isManager: true);
      expect(shadow.capture(d, isManager: true), isEmpty);

      final s = d.completeSale([unitLine(d, 1, 2)], customerName: 'زبون جديد', customerPhone: '01111111111', paid: 100);
      final ch = shadow.capture(d, isManager: true);
      final paths = ch.map((c) => '${c.kind.name}:${c.path}').toList();
      expect(paths, contains('create:sales/${s.number}'));
      expect(ch.any((c) => c.collection.name == 'customers' && c.kind == ChangeKind.create), isTrue);
      final prod = ch.firstWhere((c) => c.path == 'products/1');
      expect(prod.kind, ChangeKind.update);
      expect(prod.stockDelta, -2);
      expect(shadow.capture(d, isManager: true), isEmpty);
    });

    test('حذف فاتورة بيطلّع حذف وبيرجّع المخزون بـ increment موجب', () {
      final d = PosData.sample();
      final s = d.completeSale([unitLine(d, 1, 2)]);
      final shadow = SyncShadow()..snapshot(d, isManager: true);
      d.deleteSale(s.number);
      final ch = shadow.capture(d, isManager: true);
      expect(ch.any((c) => c.kind == ChangeKind.delete && c.path == 'sales/${s.number}'), isTrue);
      expect(ch.firstWhere((c) => c.path == 'products/1').stockDelta, 2);
    });

    test('قص سجل النشاط محلياً مبيتحوّلش لحذف على السيرفر', () {
      final d = PosData.sample();
      for (var i = 0; i < 500; i++) {
        d.addLog('عملية', '$i');
      }
      final shadow = SyncShadow()..snapshot(d, isManager: true);
      for (var i = 0; i < 5; i++) {
        d.addLog('عملية', 'جديدة $i');
      }
      final ch = shadow.capture(d, isManager: true);
      expect(ch.where((c) => c.kind == ChangeKind.delete), isEmpty);
      expect(ch.where((c) => c.kind == ChangeKind.create && c.collection.name == 'logs').length, 5);
    });

    test('الموظف مبيرصدش الموردين والمشتريات', () {
      final names = syncCollections.where((c) => c.managerOnly).map((c) => c.name).toSet();
      expect(names, {'purchases', 'suppliers', 'supplierPayments', 'supplierDebtAdds'});
      final d = PosData.sample();
      final shadow = SyncShadow()..snapshot(d, isManager: false);
      d.suppliers.add(const Supplier(id: 900, name: 'مورد', phone: ''));
      final ch = shadow.capture(d, isManager: false);
      expect(ch.where((c) => c.collection.name == 'suppliers'), isEmpty);
    });
  });

  group('البيانات التجريبية', () {
    test('أول تشغيل بيبدأ فاضي', () {
      final d = PosData.empty();
      expect(d.products, isEmpty);
      expect(d.customers, isEmpty);
    });

    test('المسح بيشيل التجريبي وعملياته وبيسيب الحقيقي', () {
      final d = PosData.sample();
      d.saveProduct(const Product(id: 1000, name: 'صنف حقيقي', category: 'عام', stock: 5, buyPrice: 1, sellPrice: 2, minStock: 0));
      final demoSale = d.completeSale([unitLine(d, 1, 2)]);
      final real = d.completeSale([unitLine(d, 1000, 1)]);
      final n = d.removeDemoData();
      expect(n, greaterThanOrEqualTo(9)); // 7 أصناف + 2 عميل + الفاتورة التجريبية
      expect(d.products.map((p) => p.id), [1000]);
      expect(d.customers, isEmpty);
      expect(d.sales.any((s) => s.number == demoSale.number), isFalse);
      expect(d.sales.any((s) => s.number == real.number), isTrue);
    });
  });
}
