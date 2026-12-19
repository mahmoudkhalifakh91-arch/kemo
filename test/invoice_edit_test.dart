import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/main.dart';
import 'package:khalifa_pos/store.dart';
import 'package:khalifa_pos/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

PosData autoPartsData() => PosData(
      products: [
        const Product(
          id: 1,
          name: 'دينامو بوش',
          category: 'دينامو كامل',
          stock: 10,
          buyPrice: 600,
          sellPrice: 1000,
          partNo: 'BOSCH-0123',
          brand: 'Bosch',
          fitment: 'هيونداي فيرنا',
          spec: '12V 90A',
          condition: 'أصلي',
          shelf: 'A1',
          warrantyDays: 90,
        ),
        const Product(
          id: 2,
          name: 'مارش فاليو',
          category: 'مارش كامل',
          stock: 8,
          buyPrice: 500,
          sellPrice: 800,
          partNo: 'VALEO-0456',
          brand: 'Valeo',
          fitment: 'كيا سيراتو',
          spec: '12V 1.4kW',
          condition: 'أصلي',
          shelf: 'A2',
          warrantyDays: 60,
        ),
        const Product(
          id: 3,
          name: 'ريجيوليتر دينامو',
          category: 'ريجيوليتر',
          stock: 20,
          buyPrice: 100,
          sellPrice: 200,
          partNo: 'REG-789',
          warrantyDays: 30,
        ),
      ],
      customers: const [
        Customer(id: 10, name: 'عميل أول', phone: '01000000001'),
        Customer(id: 11, name: 'عميل تاني', phone: '01000000002'),
      ],
      settings: AppSettings(alertsOn: false),
    );

CartLine line(PosData d, int productId, double qty, {int id = 1}) {
  final p = d.product(productId)!;
  return CartLine(
    id: id,
    productId: p.id,
    soldAs: soldUnit,
    quantity: qty,
    unitPrice: p.sellPrice,
    unitCost: p.buyPrice,
    unitLabel: p.labelFor(soldUnit),
    productName: p.name,
    partNo: p.partNo,
    warrantyDays: p.warrantyDays,
  );
}

void main() {
  test('تعديل فاتورة كاملة بيغيّر البنود والعميل والدفع وبيحافظ على الرقم والتاريخ', () {
    final d = autoPartsData();
    final date = DateTime(2026, 12, 1, 10);
    final old = d.completeSale(
      [line(d, 1, 2), line(d, 3, 1, id: 2)],
      customerId: 10,
      paid: 1000,
      cashier: 'كاشير أصلي',
      paymentMethod: 'نقدي',
      note: 'ملاحظة قديمة',
      now: date,
    );
    expect(d.product(1)!.stock, 8);
    expect(d.product(3)!.stock, 19);
    expect(d.customerDebt(10), 1200);

    final updated = d.replaceSale(
      old.number,
      [line(d, 1, 1), line(d, 2, 2, id: 2)],
      discount: 100,
      customerId: 11,
      customerName: 'عميل تاني',
      customerPhone: '01000000002',
      paid: 2000,
      paymentMethod: 'فيزا',
      note: 'ملاحظة جديدة',
    );

    expect(updated.number, old.number);
    expect(updated.date, date);
    expect(updated.cashier, 'كاشير أصلي');
    expect(updated.items.map((i) => i.productId), [1, 2]);
    expect(updated.items.first.partNo, 'BOSCH-0123');
    expect(updated.items.first.warrantyDays, 90);
    expect(updated.items.last.partNo, 'VALEO-0456');
    expect(updated.total, 2500);
    expect(updated.due, 500);
    expect(updated.customerId, 11);
    expect(updated.paymentMethod, 'فيزا');
    expect(updated.note, 'ملاحظة جديدة');
    expect(d.product(1)!.stock, 9);
    expect(d.product(2)!.stock, 6);
    expect(d.product(3)!.stock, 20);
    expect(d.customerDebt(10), 0);
    expect(d.customerDebt(11), 500);
  });

  test('معاينة تعديل الفاتورة ما بتغيّرش مخزون ولا بتنشئ عميل', () {
    final d = autoPartsData();
    final old = d.completeSale([line(d, 1, 1)], customerId: 10);
    final stock = d.product(1)!.stock;
    final customers = d.customers.length;

    final preview = d.previewReplaceSale(
      old.number,
      [line(d, 1, 2)],
      customerName: 'عميل جديد',
      customerPhone: '01099999999',
      paid: 500,
    );

    expect(preview.number, old.number);
    expect(preview.date, old.date);
    expect(preview.total, 2000);
    expect(d.product(1)!.stock, stock);
    expect(d.customers.length, customers);
    expect(d.sales.single.items.single.quantity, 1);
  });

  test('الموظف يعدّل فاتورة كاملة مرة واحدة بس لو المدير فتح التعديل', () {
    final d = autoPartsData();
    final old = d.completeSale([line(d, 1, 1)], customerId: 10);

    d.actorIsManager = false;
    expect(
      () => d.replaceSale(old.number, [line(d, 1, 2)], customerId: 10),
      throwsA(isA<PosException>()),
    );

    d.actorIsManager = true;
    d.setSaleEditOpen(old.number, true);
    d.actorIsManager = false;
    final updated = d.replaceSale(
      old.number,
      [line(d, 2, 1)],
      customerId: 11,
      customerName: 'عميل تاني',
      customerPhone: '01000000002',
      paymentMethod: 'محفظة إلكترونية',
      note: 'تعديل موظف',
    );
    expect(updated.editOpen, false);
    expect(updated.items.single.productId, 2);
    expect(
      () => d.replaceSale(old.number, [line(d, 1, 1)], customerId: 10),
      throwsA(isA<PosException>()),
    );
  });

  test('بند صنف اتحذف من المخزون يفضل قابل للتعديل في حدود كمية الفاتورة الأصلية', () {
    final d = autoPartsData();
    final old = d.completeSale([line(d, 1, 2)], customerId: 10);
    d.deleteProduct(1);

    final snapshotLine = CartLine(
      id: 9,
      productId: 1,
      soldAs: soldUnit,
      quantity: 1,
      unitPrice: old.items.single.sellPrice,
      unitCost: old.items.single.buyPrice,
      unitLabel: old.items.single.unitLabel,
      productName: old.items.single.name,
      partNo: old.items.single.partNo,
      warrantyDays: old.items.single.warrantyDays,
    );
    final updated = d.replaceSale(old.number, [snapshotLine], customerId: 10);
    expect(updated.items.single.quantity, 1);
    expect(updated.items.single.partNo, 'BOSCH-0123');

    expect(
      () => d.replaceSale(old.number, [snapshotLine.copy(quantity: 3)], customerId: 10),
      throwsA(isA<PosException>()),
    );
  });

  test('فتح التعديل في السلة بيحتفظ بالفاتورة الجديدة ويرجّعها بعد الإلغاء والحفظ', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final d = autoPartsData();
    final old = d.completeSale([line(d, 1, 2)], customerId: 10, paid: 1000, note: 'قديمة');
    final store = PosStore.forTest(
      prefs,
      d,
      user: const AppUser(id: 1, username: 'manager', role: roleManager, salt: '', hash: ''),
    );

    store.addToCart(3);
    store.updateInvoiceDraft(
      InvoiceDraft(
        customerId: 11,
        customerName: 'عميل تاني',
        customerPhone: '01000000002',
        discountText: '10',
        paidText: '50',
        paymentMethod: 'فيزا',
        note: 'فاتورة جديدة',
      ),
    );

    store.beginEditSale(old);
    expect(store.isEditingSale, isTrue);
    expect(store.cart.single.productId, 1);
    expect(store.cart.single.quantity, 2);
    expect(store.invoiceDraft.customerName, 'عميل أول');
    expect(store.availableStockFor(1), 10);

    store.cancelEditSale();
    expect(store.isEditingSale, isFalse);
    expect(store.cart.single.productId, 3);
    expect(store.invoiceDraft.customerName, 'عميل تاني');
    expect(store.invoiceDraft.note, 'فاتورة جديدة');

    store.beginEditSale(old);
    store.setLineQuantity(store.cart.single.id, 1);
    final saved = store.saveEditedSale(
      customerId: 10,
      customerName: 'عميل أول',
      customerPhone: '01000000001',
      paid: 1000,
      paymentMethod: 'نقدي',
      note: 'اتعدلت',
    );
    expect(saved.number, old.number);
    expect(saved.items.single.quantity, 1);
    expect(store.isEditingSale, isFalse);
    expect(store.cart.single.productId, 3);
    expect(store.invoiceDraft.note, 'فاتورة جديدة');
  });

  testWidgets('خانة الأرقام بتحدد الرقم كله عند الضغط عليها', (tester) async {
    final controller = TextEditingController(text: '12345');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: NumberTextField(controller: controller))),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();

    expect(controller.selection.baseOffset, 0);
    expect(controller.selection.extentOffset, 5);
  });

  testWidgets('زر تعديل بيفتح الفاتورة في شبكة المنتجات والسلة', (tester) async {
    tester.view.physicalSize = const Size(1600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final d = autoPartsData();
    d.completeSale([line(d, 1, 1)], customerId: 10, note: 'ضمان سنة');
    final store = PosStore.forTest(
      prefs,
      d,
      user: const AppUser(id: 1, username: 'manager', role: roleManager, salt: '', hash: ''),
    );

    await tester.pumpWidget(PosApp(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('التقارير').first);
    await tester.pumpAndSettle();

    final editButton = find.widgetWithText(TextButton, 'تعديل').first;
    await tester.ensureVisible(editButton);
    await tester.tap(editButton);
    await tester.pumpAndSettle();

    expect(find.textContaining('ابحث عن منتج أو امسح الباركود'), findsOneWidget);
    expect(find.textContaining('تعديل فاتورة #'), findsOneWidget);
    expect(find.text('دينامو بوش'), findsWidgets);
    expect(find.text('عميل أول'), findsWidgets);

    final saveButton = find.text('حفظ تعديل الفاتورة', skipOffstage: false);
    final cancelButton = find.text('إلغاء التعديل والرجوع للفواتير', skipOffstage: false);
    expect(saveButton, findsOneWidget);
    expect(cancelButton, findsOneWidget);
  });
}
