/// منطق الكاشير كله هنا (مخزون / بيع / فواتير / مشتريات).
/// كل عملية بتتأكد من البيانات الأول وبعدين تعدّل.
import 'models.dart';

class PosException implements Exception {
  final String message;
  PosException(this.message);
  @override
  String toString() => message;
}

class PosData {
  List<Product> products;
  List<Sale> sales; // الأحدث أولاً
  List<Purchase> purchases;
  List<Customer> customers;
  List<AppUser> users;
  AppSettings settings;
  List<Payment> payments;
  List<Supplier> suppliers;
  List<SupplierPayment> supplierPayments;
  List<Expense> expenses;
  List<SaleReturn> returns;
  List<Shift> shifts;
  List<LogEntry> logs; // الأحدث أولاً
  int nextId;
  int nextInvoice;

  /// اسم المستخدم الحالي (بيتحدد من store) علشان سجل النشاط.
  String actor = '';

  PosData({
    List<Product>? products,
    List<Sale>? sales,
    List<Purchase>? purchases,
    List<Customer>? customers,
    List<AppUser>? users,
    AppSettings? settings,
    List<Payment>? payments,
    List<Supplier>? suppliers,
    List<SupplierPayment>? supplierPayments,
    List<Expense>? expenses,
    List<SaleReturn>? returns,
    List<Shift>? shifts,
    List<LogEntry>? logs,
    this.nextId = 1000,
    this.nextInvoice = 1001,
  })  : products = products ?? [],
        payments = payments ?? [],
        suppliers = suppliers ?? [],
        supplierPayments = supplierPayments ?? [],
        expenses = expenses ?? [],
        returns = returns ?? [],
        shifts = shifts ?? [],
        logs = logs ?? [],
        sales = sales ?? [],
        purchases = purchases ?? [],
        customers = customers ?? [],
        users = users ?? [],
        settings = settings ?? AppSettings();

  factory PosData.sample() => PosData(
        products: const [
          Product(
            id: 1,
            name: 'صنبور مياه',
            category: 'صنابير',
            image: 'asset:valves',
            stock: 25,
            buyPrice: 50,
            sellPrice: 80,
            minStock: 5,
          ),
          Product(
            id: 2,
            name: 'خرطوم مياه 1/2',
            category: 'خراطيم',
            image: 'asset:ppr',
            stock: 40,
            buyPrice: 20,
            sellPrice: 35,
            minStock: 10,
          ),
          Product(
            id: 3,
            name: 'كوع بلاستيك',
            category: 'توصيلات',
            image: 'asset:pvc',
            stock: 100,
            buyPrice: 2,
            sellPrice: 5,
            minStock: 20,
          ),
          Product(
            id: 4,
            name: 'محبس كروي',
            category: 'محابس',
            image: 'asset:valves',
            stock: 15,
            buyPrice: 80,
            sellPrice: 120,
            minStock: 5,
          ),
          Product(
            id: 5,
            name: 'سخان مياه',
            category: 'سخانات',
            stock: 8,
            buyPrice: 800,
            sellPrice: 1200,
            minStock: 3,
          ),
          // منتجات بالشيكارة والكيلو: المخزون بالكيلو
          Product(
            id: 6,
            name: 'أسمنت بورتلاندي أسود',
            category: 'أسمنت ومونة',
            image: 'asset:cement',
            sellMode: modeBulk,
            unitLabel: 'كجم',
            stock: 1235,
            minStock: 250,
            buyPrice: 3.5,
            sellPrice: 4.5,
            bagWeightKg: 50,
            bagPrice: 195,
          ),
          Product(
            id: 7,
            name: 'أسمنت أبيض فاخر',
            category: 'أسمنت ومونة',
            image: 'asset:white_cement',
            sellMode: modeBulk,
            unitLabel: 'كجم',
            stock: 420,
            minStock: 100,
            buyPrice: 6.1,
            sellPrice: 7.5,
            bagWeightKg: 50,
            bagPrice: 340,
          ),
        ].toList(),
        customers: [
          const Customer(id: 6, name: 'أحمد محمد', phone: '01012345678'),
          const Customer(id: 7, name: 'محمود علي', phone: '01098765432'),
        ],
      );

  /// بيانات فاضية (أول تشغيل): من غير أي أصناف أو عملاء تجريبيين.
  factory PosData.empty() => PosData();

  /// بيمسح البيانات التجريبية اللي جت مع التطبيق (الأصناف والعملاء) وأي عمليات مرتبطة بيها.
  /// بيطابق الرقم والاسم، فأي صنف أو عميل اتعدّل اسمه أو اتضاف بعد كده مبيتمسحش.
  /// بيرجّع عدد العناصر اللي اتمسحت.
  int removeDemoData() {
    final demo = PosData.sample();
    final demoProducts = {for (final p in demo.products) p.id: p.name};
    final demoCustomers = {for (final c in demo.customers) c.id: c.name};
    final pIds = <int>{
      for (final p in products)
        if (demoProducts[p.id] == p.name) p.id,
    };
    final cIds = <int>{
      for (final c in customers)
        if (demoCustomers[c.id] == c.name) c.id,
    };
    var n = 0;

    // الفواتير اللي كل بنودها تجريبية، وأي مرتجع عليها
    final saleNumbers = <int>{
      for (final s in sales)
        if (s.items.isNotEmpty && s.items.every((i) => pIds.contains(i.productId))) s.number,
    };
    n += saleNumbers.length;
    sales.removeWhere((s) => saleNumbers.contains(s.number));
    final r0 = returns.length;
    returns.removeWhere((r) => saleNumbers.contains(r.saleNumber));
    n += r0 - returns.length;

    final pu0 = purchases.length;
    purchases.removeWhere((p) => pIds.contains(p.productId));
    n += pu0 - purchases.length;

    // عميل تجريبي لسه عليه فواتير حقيقية مبيتمسحش
    for (final s in sales) {
      final id = s.customerId;
      if (id != null) cIds.remove(id);
    }
    final pay0 = payments.length;
    payments.removeWhere((p) => cIds.contains(p.customerId));
    n += pay0 - payments.length;

    n += pIds.length + cIds.length;
    products.removeWhere((p) => pIds.contains(p.id));
    customers.removeWhere((c) => cIds.contains(c.id));
    if (n > 0) addLog('حذف البيانات التجريبية', '$n عنصر');
    return n;
  }

  // ---------- الأرشفة: ملخص شهري بدل الفواتير القديمة ----------
  static String monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// مواعيد الأرشفة 1 يناير و1 يوليو (كل 6 شهور). تاريخ القطع = أحدث موعد ناقص 3 شهور،
  /// وكل الفواتير والمشتريات قبله بتتمسح ويتبقى ملخصها الشهري. (مثلاً يوم 1/7/2027 بيتمسح يناير وفبراير ومارس.)
  static DateTime archiveCutoffFor(DateTime now) {
    final boundaryMonth = now.month >= 7 ? 7 : 1;
    return DateTime(now.year, boundaryMonth - 3, 1);
  }

  /// معاينة اللي هيتأرشف قبل [cutoff].
  ({int sales, int returns, int purchases}) archivePreview(DateTime cutoff) {
    final nums = <int>{
      for (final s in sales)
        if (s.date.isBefore(cutoff)) s.number,
    };
    return (
      sales: nums.length,
      returns: returns.where((r) => nums.contains(r.saleNumber)).length,
      purchases: purchases.where((p) => p.date.isBefore(cutoff)).length,
    );
  }

  /// بيحفظ ملخص كل شهر (مبيعات، مشتريات، ربح، عدد الفواتير) وبيمسح الفواتير والمرتجعات والمشتريات
  /// اللي قبل [cutoff]. المخزون مبيتمسّش، وديون العملاء والموردين بتتحفظ كرصيد مرحّل.
  /// بيرجّع عدد السجلات اللي اتمسحت.
  int archiveBefore(DateTime cutoff) {
    final oldSales = sales.where((s) => s.date.isBefore(cutoff)).toList();
    final oldNums = <int>{for (final s in oldSales) s.number};
    final oldReturns = returns.where((r) => oldNums.contains(r.saleNumber)).toList();
    final oldPurchases = purchases.where((p) => p.date.isBefore(cutoff)).toList();
    if (oldSales.isEmpty && oldPurchases.isEmpty) return 0;

    final byMonth = <String, MonthSummary>{};
    void add(MonthSummary m) {
      final cur = byMonth[m.month];
      byMonth[m.month] = cur == null ? m : cur.plus(m);
    }

    final saleMonth = <int, String>{};
    for (final s in oldSales) {
      final k = monthKey(s.date);
      saleMonth[s.number] = k;
      add(MonthSummary(month: k, sales: s.total, profit: s.profit, invoices: 1));
    }
    for (final r in oldReturns) {
      final k = saleMonth[r.saleNumber] ?? monthKey(r.date);
      add(MonthSummary(month: k, sales: -r.refund, profit: -r.profitLoss));
    }
    for (final p in oldPurchases) {
      add(MonthSummary(month: monthKey(p.date), purchases: p.total));
    }

    // الديون الحالية قبل المسح، علشان نرحّلها كرصيد افتتاحي
    final custIds = <int>{};
    for (final s in oldSales) {
      final id = s.customerId;
      if (id != null) custIds.add(id);
    }
    for (final r in oldReturns) {
      final id = r.customerId;
      if (id != null) custIds.add(id);
    }
    final supIds = <int>{};
    for (final p in oldPurchases) {
      final id = p.supplierId;
      if (id != null) supIds.add(id);
    }
    final custBefore = <int, double>{for (final id in custIds) id: customerDebt(id)};
    final supBefore = <int, double>{for (final id in supIds) id: supplierBalance(id)};

    sales.removeWhere((s) => s.date.isBefore(cutoff));
    returns.removeWhere((r) => oldNums.contains(r.saleNumber));
    purchases.removeWhere((p) => p.date.isBefore(cutoff));

    for (final id in custIds) {
      final i = customers.indexWhere((c) => c.id == id);
      if (i < 0) continue;
      customers[i] = customers[i].withOpening(money((custBefore[id] ?? 0) - _customerFlow(id)));
    }
    for (final id in supIds) {
      final i = suppliers.indexWhere((x) => x.id == id);
      if (i < 0) continue;
      suppliers[i] = suppliers[i].withOpening(money((supBefore[id] ?? 0) - _supplierFlow(id)));
    }

    final merged = <String, MonthSummary>{for (final m in settings.archive) m.month: m};
    byMonth.forEach((k, m) {
      final cur = merged[k];
      merged[k] = cur == null ? m : cur.plus(m);
    });
    settings.archive = merged.values.toList()..sort((a, b) => a.month.compareTo(b.month));

    final n = oldSales.length + oldReturns.length + oldPurchases.length;
    addLog('أرشفة', '${oldSales.length} فاتورة و${oldPurchases.length} شراء قبل ${_dateKey(cutoff)}');
    return n;
  }

  /// أرشفة يدوية بنفس القاعدة (كل اللي أقدم من تاريخ القطع الحالي).
  int archiveNow({DateTime? now}) {
    final cutoff = archiveCutoffFor(now ?? DateTime.now());
    final n = archiveBefore(cutoff);
    final last = DateTime.tryParse(settings.archiveCutoff);
    if (last == null || cutoff.isAfter(last)) settings.archiveCutoff = _dateKey(cutoff);
    return n;
  }

  /// بتتنادى لما المدير يفتح التطبيق: لو جه موعد أرشفة جديد بتأرشف، وغير كده مبتعملش حاجة.
  /// أول مرة بس بتسجّل التاريخ من غير ما تمسح أي حاجة، علشان محدش يتفاجئ بمسح بيانات موجودة.
  int runAutoArchive({DateTime? now}) {
    final cutoff = archiveCutoffFor(now ?? DateTime.now());
    final last = DateTime.tryParse(settings.archiveCutoff);
    if (last == null) {
      settings.archiveCutoff = _dateKey(cutoff);
      return 0;
    }
    if (!cutoff.isAfter(last)) return 0;
    final n = archiveBefore(cutoff);
    settings.archiveCutoff = _dateKey(cutoff);
    return n;
  }

  int newId() => nextId++;

  /// تسجيل نشاط (آخر 500 عملية بس).
  void addLog(String action, [String details = '']) {
    logs.insert(0, LogEntry(id: newId(), date: DateTime.now(), user: actor, action: action, details: details));
    if (logs.length > 500) logs.removeRange(500, logs.length);
  }

  Product? product(int id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _adjustStock(int productId, double delta) {
    final i = products.indexWhere((p) => p.id == productId);
    if (i >= 0) products[i] = products[i].copyWith(stock: money(products[i].stock + delta));
  }

  void _checkDiscount(double discount, List<SaleItem> items) {
    final sub = items.fold<double>(0, (s, i) => s + i.lineTotal);
    if (!discount.isFinite || discount < 0 || discount > money(sub)) {
      throw PosException('قيمة الخصم غير صحيحة');
    }
  }

  // ---------- المنتجات ----------
  void saveProduct(Product p) {
    if (p.name.trim().isEmpty) throw PosException('ادخل اسم المنتج');
    if (p.stock < 0 || p.minStock < 0 || p.maxStock < 0 || p.buyPrice < 0 || p.sellPrice < 0 || p.bagPrice < 0) {
      throw PosException('لا يمكن إدخال قيم سالبة');
    }
    if (p.maxStock > 0 && p.maxStock <= p.minStock) {
      throw PosException('الحد الأقصى لازم يكون أكبر من الحد الأدنى');
    }
    if (p.isBulk) {
      if (p.bagWeightKg <= 0) throw PosException('وزن الشيكارة لازم يكون أكبر من صفر');
      if (p.bagPrice <= 0 || p.sellPrice <= 0) throw PosException('ادخل سعر الشيكارة وسعر الكيلو');
    } else if (!p.isMeter && !p.isKilo && p.stock != p.stock.roundToDouble()) {
      throw PosException('كمية القطع لازم تكون رقم صحيح');
    }
    if (p.barcode.isNotEmpty && products.any((x) => x.id != p.id && x.barcode == p.barcode)) {
      throw PosException('الباركود مستخدم لمنتج آخر');
    }
    final i = products.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      final o = products[i];
      if (o.sellPrice != p.sellPrice || o.bagPrice != p.bagPrice || o.buyPrice != p.buyPrice || o.stock != p.stock) {
        addLog('تعديل منتج', '${p.name}: سعر البيع ${o.sellPrice}→${p.sellPrice}، المخزون ${o.stock}→${p.stock}');
      }
      products[i] = p;
    } else {
      products.insert(0, p);
    }
  }

  void deleteProduct(int id) {
    final p = product(id);
    products.removeWhere((x) => x.id == id);
    if (p != null) addLog('حذف منتج', p.name);
  }

  // ---------- البيع ----------
  Sale completeSale(
    List<CartLine> cart, {
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String cashier = '',
    DateTime? now,
  }) {
    if (cart.isEmpty) throw PosException('السلة فارغة');
    final items = <SaleItem>[];
    final used = <int, double>{};
    for (final l in cart) {
      final p = product(l.productId);
      if (p == null) throw PosException('منتج في السلة لم يعد موجوداً');
      if (l.quantity <= 0) throw PosException('الكمية غير صحيحة في "${p.name}"');
      final total = (used[p.id] ?? 0) + l.stockUse;
      if (total > p.stock + 0.0001) throw PosException('الكمية غير كافية من "${p.name}"');
      used[p.id] = total;
      items.add(
        SaleItem(
          productId: p.id,
          name: p.name,
          quantity: l.quantity,
          sellPrice: l.unitPrice,
          buyPrice: l.unitCost,
          soldAs: l.soldAs,
          unitLabel: p.labelFor(l.soldAs),
          bagWeightKg: l.bagWeightKg,
          note: l.note,
          partNo: p.partNo,
          warrantyDays: p.warrantyDays,
        ),
      );
    }
    _checkDiscount(discount, items);
    var name = customerName.trim();
    var phone = customerPhone.trim();
    Customer? found;
    for (final c in customers) {
      if (c.id == customerId) found = c;
    }
    final net = money(items.fold<double>(0, (a, i) => a + i.lineTotal) - discount);
    final isCredit = paid != null && paid < net - 0.004;
    if (isCredit && found == null && name.isEmpty && phone.isEmpty) {
      throw PosException('ادخل اسم العميل أو رقم هاتفه للبيع بالأجل');
    }
    if (paid != null && (!paid.isFinite || paid < 0)) throw PosException('المبلغ المدفوع غير صحيح');
    // ربط الفاتورة بعميل: بالهاتف أولاً ثم بالاسم، ولو مش موجود بنضيفه تلقائي
    if (found == null && (name.isNotEmpty || phone.isNotEmpty)) {
      if (phone.isNotEmpty) found = customers.where((c) => c.phone == phone).firstOrNull;
      found ??= name.isEmpty ? null : customers.where((c) => c.name == name && (phone.isEmpty || c.phone.isEmpty)).firstOrNull;
      if (found == null) {
        found = Customer(id: newId(), name: name.isEmpty ? phone : name, phone: phone);
        customers.insert(0, found);
      }
    }
    final linkedId = found?.id;
    if (found != null) {
      if (name.isEmpty) name = found.name;
      if (phone.isEmpty) phone = found.phone;
    }
    final sale = Sale(
      number: nextInvoice++,
      date: now ?? DateTime.now(),
      items: items,
      discount: money(discount),
      customerId: linkedId,
      customerName: name,
      customerPhone: phone,
      paidAmount: isCredit ? money(paid!) : null,
      cashier: cashier,
    );
    for (final it in items) {
      _adjustStock(it.productId, -it.stockUse);
    }
    sales.insert(0, sale);
    if (sale.isCredit) addLog('بيع بالأجل', 'فاتورة ${sale.number} - ${sale.customerName} - الباقي ${sale.due}');
    return sale;
  }

  /// [quantities] بنفس ترتيب بنود الفاتورة، و 0 معناها حذف البند.
  Sale editSale(int number, List<double> quantities, double discount) {
    final i = sales.indexWhere((s) => s.number == number);
    if (i < 0) throw PosException('الفاتورة غير موجودة');
    final old = sales[i];
    if (returns.any((r) => r.saleNumber == number)) throw PosException('الفاتورة عليها مرتجعات، لا يمكن تعديلها');
    if (quantities.length != old.items.length) throw PosException('بيانات غير متطابقة');
    final items = <SaleItem>[];
    final avail = <int, double>{for (final p in products) p.id: p.stock};
    for (var k = 0; k < old.items.length; k++) {
      final it = old.items[k];
      final q = money(quantities[k]);
      if (q < 0) throw PosException('الكمية لا يمكن أن تكون سالبة');
      if ((it.soldAs == soldUnit || it.soldAs == soldBag) && q != q.roundToDouble()) {
        throw PosException('الكمية لازم تكون رقم صحيح في "${it.name}"');
      }
      final factor = it.soldAs == soldBag ? it.bagWeightKg : 1.0;
      final extra = (q - it.quantity) * factor; // موجب = سحب إضافي من المخزن
      final left = (avail[it.productId] ?? 0) - extra;
      if (extra > 0 && left < -0.0001) {
        throw PosException('المخزون لا يكفي لزيادة "${it.name}"');
      }
      avail[it.productId] = left;
      if (q > 0) items.add(it.withQuantity(q));
    }
    if (items.isEmpty) throw PosException('الفاتورة فارغة، استخدم زر الحذف');
    _checkDiscount(discount, items);
    for (var k = 0; k < old.items.length; k++) {
      final it = old.items[k];
      final factor = it.soldAs == soldBag ? it.bagWeightKg : 1.0;
      _adjustStock(it.productId, (it.quantity - money(quantities[k])) * factor);
    }
    final updated = Sale(
      number: old.number,
      date: old.date,
      items: items,
      discount: money(discount),
      customerId: old.customerId,
      customerName: old.customerName,
      customerPhone: old.customerPhone,
      cashier: old.cashier,
      paidAmount: old.paidAmount == null ? null : (old.paidAmount! > money(items.fold<double>(0, (a, x) => a + x.lineTotal) - discount) ? null : old.paidAmount),
    );
    sales[i] = updated;
    addLog('تعديل فاتورة', 'فاتورة ${old.number}: ${old.total} → ${updated.total}');
    return updated;
  }

  void deleteSale(int number) {
    final i = sales.indexWhere((s) => s.number == number);
    if (i < 0) return;
    if (returns.any((r) => r.saleNumber == number)) throw PosException('الفاتورة عليها مرتجعات، لا يمكن حذفها');
    final gone = sales[i];
    for (final it in gone.items) {
      _adjustStock(it.productId, it.stockUse);
    }
    sales.removeAt(i);
    addLog('حذف فاتورة', 'فاتورة ${gone.number} بقيمة ${gone.total} - ${gone.customerName.isEmpty ? 'عميل نقدي' : gone.customerName}');
  }

  // ---------- المشتريات ----------
  /// [unit]: للمنتج بالشيكارة والكيلو يا [soldBag] (السعر لكل شيكارة) يا [soldKilo] (السعر لكل كيلو).
  void addPurchase(
    int productId,
    double quantity,
    double price, {
    String unit = soldUnit,
    int? supplierId,
    double? paid,
    DateTime? now,
  }) {
    final p = product(productId);
    if (p == null || !quantity.isFinite || quantity <= 0 || !price.isFinite || price <= 0) {
      throw PosException('ادخل بيانات صحيحة');
    }
    final String u;
    if (p.isBulk) {
      u = unit == soldBag ? soldBag : soldKilo;
    } else {
      u = p.isMeter ? soldMeter : (p.isKilo ? soldKilo : soldUnit);
      if (!p.isMeter && !p.isKilo && quantity != quantity.roundToDouble()) {
        throw PosException('كمية القطع لازم تكون رقم صحيح');
      }
    }
    if (supplierId != null && !suppliers.any((x) => x.id == supplierId)) throw PosException('المورد غير موجود');
    if (paid != null && (!paid.isFinite || paid < 0)) throw PosException('المبلغ المدفوع غير صحيح');
    final totalCost = money(price * quantity);
    if (paid != null && paid < totalCost - 0.004 && supplierId == null) {
      throw PosException('اختار المورد للشراء بالأجل');
    }
    final added = u == soldBag ? quantity * p.bagWeightKg : quantity;
    final costPerStockUnit = u == soldBag ? price / p.bagWeightKg : price;
    purchases.insert(
      0,
      Purchase(
        id: newId(),
        productId: p.id,
        productName: p.name,
        quantity: quantity,
        price: price,
        date: now ?? DateTime.now(),
        unit: u,
        unitLabel: p.labelFor(u),
        bagWeightKg: p.bagWeightKg,
        supplierId: supplierId,
        paidAmount: (paid == null || paid >= totalCost) ? null : money(paid),
      ),
    );
    final i = products.indexWhere((x) => x.id == productId);
    products[i] = p.copyWith(stock: money(p.stock + added), buyPrice: costPerStockUnit);
  }

  // ---------- العملاء ----------
  void saveCustomer(Customer c) {
    if (c.name.trim().isEmpty) throw PosException('ادخل اسم العميل');
    final i = customers.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      customers[i] = c.withOpening(customers[i].openingBalance); // الرصيد المرحّل مش بيتعدّل من الشاشة
    } else {
      customers.insert(0, c);
    }
  }

  void deleteCustomer(int id) {
    if (customerDebt(id) > 0.004) throw PosException('العميل عليه مديونية، حصّلها الأول');
    final c = customers.where((x) => x.id == id).firstOrNull;
    customers.removeWhere((x) => x.id == id);
    if (c != null) addLog('حذف عميل', c.name);
  }

  double customerTotal(int id) => money(
        sales.where((s) => s.customerId == id).fold<double>(0, (a, s) => a + s.total),
      );

  // ---------- ديون العملاء والتحصيل ----------
  /// المستحق على العميل = ديون فواتيره - المرتجعات اللي نزلت من الدين - اللي دفعه.
  double customerDebt(int id) {
    var debt = _customerFlow(id);
    for (final c in customers) {
      if (c.id == id) debt += c.openingBalance;
    }
    return money(debt < 0 ? 0 : debt);
  }

  /// حركة العميل (فواتير ومرتجعات ودفعات) من غير الرصيد المرحّل ومن غير تقريب لصفر.
  double _customerFlow(int id) {
    var debt = 0.0;
    for (final s in sales) {
      if (s.customerId == id) debt += s.due;
    }
    for (final r in returns) {
      if (r.customerId == id) debt -= r.creditReduction;
    }
    for (final p in payments) {
      if (p.customerId == id) debt -= p.amount;
    }
    return debt;
  }

  double get totalCustomerDebts => money(customers.fold<double>(0, (a, c) => a + customerDebt(c.id)));

  Payment addPayment(int customerId, double amount, {String note = '', String cashier = '', DateTime? now}) {
    final c = customers.where((x) => x.id == customerId).firstOrNull;
    if (c == null) throw PosException('العميل غير موجود');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    if (amount > customerDebt(customerId) + 0.004) throw PosException('المبلغ أكبر من المديونية');
    final p = Payment(
      id: newId(),
      customerId: customerId,
      amount: money(amount),
      date: now ?? DateTime.now(),
      note: note.trim(),
      cashier: cashier,
    );
    payments.insert(0, p);
    addLog('تحصيل من عميل', '${c.name}: ${p.amount}');
    return p;
  }

  void deletePayment(int id) {
    final p = payments.where((x) => x.id == id).firstOrNull;
    if (p == null) return;
    payments.removeWhere((x) => x.id == id);
    addLog('حذف دفعة عميل', '${p.amount}');
  }

  // ---------- الموردين ----------
  void saveSupplier(Supplier s) {
    if (s.name.trim().isEmpty) throw PosException('ادخل اسم المورد');
    final i = suppliers.indexWhere((x) => x.id == s.id);
    if (i >= 0) {
      suppliers[i] = s.withOpening(suppliers[i].openingBalance);
    } else {
      suppliers.insert(0, s);
    }
  }

  void deleteSupplier(int id) {
    if (purchases.any((p) => p.supplierId == id) || supplierPayments.any((p) => p.supplierId == id)) {
      throw PosException('المورد عليه حركات مسجلة، لا يمكن حذفه');
    }
    suppliers.removeWhere((x) => x.id == id);
  }

  /// اللي عليك للمورد = مشترياته غير المدفوعة - اللي دفعته له.
  double supplierBalance(int id) {
    var bal = _supplierFlow(id);
    for (final s in suppliers) {
      if (s.id == id) bal += s.openingBalance;
    }
    return money(bal < 0 ? 0 : bal);
  }

  double _supplierFlow(int id) {
    var bal = 0.0;
    for (final p in purchases) {
      if (p.supplierId == id) bal += p.due;
    }
    for (final p in supplierPayments) {
      if (p.supplierId == id) bal -= p.amount;
    }
    return bal;
  }

  double get totalSupplierDebts => money(suppliers.fold<double>(0, (a, s) => a + supplierBalance(s.id)));

  SupplierPayment addSupplierPayment(int supplierId, double amount, {String note = '', String cashier = '', DateTime? now}) {
    final s = suppliers.where((x) => x.id == supplierId).firstOrNull;
    if (s == null) throw PosException('المورد غير موجود');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    if (amount > supplierBalance(supplierId) + 0.004) throw PosException('المبلغ أكبر من المستحق للمورد');
    final p = SupplierPayment(
      id: newId(),
      supplierId: supplierId,
      amount: money(amount),
      date: now ?? DateTime.now(),
      note: note.trim(),
      cashier: cashier,
    );
    supplierPayments.insert(0, p);
    addLog('دفعة لمورد', '${s.name}: ${p.amount}');
    return p;
  }

  void deleteSupplierPayment(int id) {
    final p = supplierPayments.where((x) => x.id == id).firstOrNull;
    if (p == null) return;
    supplierPayments.removeWhere((x) => x.id == id);
    addLog('حذف دفعة مورد', '${p.amount}');
  }

  // ---------- المصروفات ----------
  Expense addExpense(String category, double amount, {String note = '', String cashier = '', DateTime? now}) {
    if (category.trim().isEmpty) throw PosException('ادخل نوع المصروف');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    final e = Expense(
      id: newId(),
      date: now ?? DateTime.now(),
      category: category.trim(),
      amount: money(amount),
      note: note.trim(),
      cashier: cashier,
    );
    expenses.insert(0, e);
    addLog('مصروف', '${e.category}: ${e.amount}');
    return e;
  }

  void deleteExpense(int id) {
    final e = expenses.where((x) => x.id == id).firstOrNull;
    if (e == null) return;
    expenses.removeWhere((x) => x.id == id);
    addLog('حذف مصروف', '${e.category}: ${e.amount}');
  }

  // ---------- المرتجعات ----------
  /// الكمية اللي اترجعت قبل كده من بند معيّن في فاتورة.
  double returnedQty(int saleNumber, int itemIndex) {
    var q = 0.0;
    for (final r in returns) {
      if (r.saleNumber != saleNumber) continue;
      for (var k = 0; k < r.indexes.length; k++) {
        if (r.indexes[k] == itemIndex) q += r.items[k].quantity;
      }
    }
    return money(q);
  }

  /// [quantities] بنفس ترتيب بنود الفاتورة (0 = مفيش مرتجع من البند ده).
  SaleReturn addReturn(int saleNumber, List<double> quantities, {String note = '', String cashier = '', DateTime? now}) {
    final sale = sales.where((s) => s.number == saleNumber).firstOrNull;
    if (sale == null) throw PosException('الفاتورة غير موجودة');
    if (quantities.length != sale.items.length) throw PosException('بيانات غير متطابقة');
    final factor = sale.subtotal > 0 ? sale.total / sale.subtotal : 1.0; // توزيع الخصم على البنود
    final items = <SaleItem>[];
    final indexes = <int>[];
    for (var k = 0; k < sale.items.length; k++) {
      final it = sale.items[k];
      final q = money(quantities[k]);
      if (q < 0) throw PosException('الكمية لا يمكن أن تكون سالبة');
      if (q == 0) continue;
      if ((it.soldAs == soldUnit || it.soldAs == soldBag) && q != q.roundToDouble()) {
        throw PosException('الكمية لازم تكون رقم صحيح في \"${it.name}\"');
      }
      final left = money(it.quantity - returnedQty(saleNumber, k));
      if (q > left + 0.0001) throw PosException('الكمية المرتجعة أكبر من المتاح في \"${it.name}\"');
      items.add(SaleItem(
        productId: it.productId,
        name: it.name,
        quantity: q,
        sellPrice: it.sellPrice * factor,
        buyPrice: it.buyPrice,
        soldAs: it.soldAs,
        unitLabel: it.unitLabel,
        bagWeightKg: it.bagWeightKg,
        note: it.note,
        partNo: it.partNo,
        warrantyDays: it.warrantyDays,
      ));
      indexes.add(k);
    }
    if (items.isEmpty) throw PosException('اختار كمية مرتجعة من بند واحد على الأقل');
    final refund = money(items.fold<double>(0, (a, i) => a + i.lineTotal));
    final profitLoss = money(items.fold<double>(0, (a, i) => a + i.lineTotal - i.buyPrice * i.quantity));
    var dueLeft = sale.due;
    for (final r in returns.where((r) => r.saleNumber == saleNumber)) {
      dueLeft -= r.creditReduction;
    }
    final credit = money(dueLeft <= 0 ? 0 : (refund < dueLeft ? refund : dueLeft));
    for (final it in items) {
      _adjustStock(it.productId, it.stockUse);
    }
    final r = SaleReturn(
      id: newId(),
      saleNumber: saleNumber,
      customerId: sale.customerId,
      date: now ?? DateTime.now(),
      items: items,
      indexes: indexes,
      refund: refund,
      creditReduction: credit,
      profitLoss: profitLoss,
      cashier: cashier,
      note: note.trim(),
    );
    returns.insert(0, r);
    addLog('مرتجع', 'فاتورة $saleNumber بقيمة $refund');
    return r;
  }

  double returnsOfSale(int saleNumber) =>
      money(returns.where((r) => r.saleNumber == saleNumber).fold<double>(0, (a, r) => a + r.refund));

  // ---------- قفل الوردية ----------
  Shift? lastShift(String cashier) => shifts.where((s) => s.cashier == cashier).firstOrNull;

  /// ملخص حركة الكاشير من آخر قفل لحد دلوقتي.
  ({DateTime from, double opening, double cashSales, double collections, double refunds, double expenses, double supplierPaid, double expected}) shiftSummary(
    String cashier, {
    double? opening,
    DateTime? now,
  }) {
    final last = lastShift(cashier);
    final from = last?.to ?? DateTime(2000);
    final to = now ?? DateTime.now();
    bool inRange(DateTime d) => d.isAfter(from) && !d.isAfter(to);
    final open = opening ?? last?.counted ?? 0;
    final cashSales = money(sales.where((s) => s.cashier == cashier && inRange(s.date)).fold<double>(0, (a, s) => a + s.paid));
    final collections = money(payments.where((p) => p.cashier == cashier && inRange(p.date)).fold<double>(0, (a, p) => a + p.amount));
    final refunds = money(returns.where((r) => r.cashier == cashier && inRange(r.date)).fold<double>(0, (a, r) => a + r.cashRefund));
    final exp = money(expenses.where((e) => e.cashier == cashier && inRange(e.date)).fold<double>(0, (a, e) => a + e.amount));
    final sup = money(supplierPayments.where((p) => p.cashier == cashier && inRange(p.date)).fold<double>(0, (a, p) => a + p.amount));
    return (
      from: from,
      opening: money(open),
      cashSales: cashSales,
      collections: collections,
      refunds: refunds,
      expenses: exp,
      supplierPaid: sup,
      expected: money(open + cashSales + collections - refunds - exp - sup),
    );
  }

  Shift closeShift(String cashier, {required double opening, required double counted, String note = '', DateTime? now}) {
    if (cashier.isEmpty) throw PosException('لازم تسجل دخول الأول');
    if (!opening.isFinite || opening < 0 || !counted.isFinite || counted < 0) throw PosException('ادخل مبالغ صحيحة');
    final t = now ?? DateTime.now();
    final sm = shiftSummary(cashier, opening: opening, now: t);
    final sh = Shift(
      id: newId(),
      cashier: cashier,
      from: sm.from,
      to: t,
      opening: sm.opening,
      cashSales: sm.cashSales,
      collections: sm.collections,
      refunds: sm.refunds,
      expenses: sm.expenses,
      supplierPaid: sm.supplierPaid,
      expected: sm.expected,
      counted: money(counted),
      note: note.trim(),
    );
    shifts.insert(0, sh);
    addLog('قفل وردية', '$cashier: متوقع ${sh.expected}، فعلي ${sh.counted}، فرق ${sh.difference}');
    return sh;
  }

  // ---------- المستخدمين ----------
  void saveUser(AppUser u) {
    if (u.username.trim().isEmpty) throw PosException('ادخل اسم المستخدم');
    if (users.any((x) => x.id != u.id && x.username == u.username)) throw PosException('اسم المستخدم موجود بالفعل');
    final i = users.indexWhere((x) => x.id == u.id);
    if (i >= 0) {
      if (users[i].isManager && !u.isManager && _managers == 1) throw PosException('لازم يفضل مدير واحد على الأقل');
      users[i] = u;
    } else {
      if (users.isEmpty && !u.isManager) throw PosException('أول مستخدم لازم يكون مدير');
      users.add(u);
    }
  }

  void deleteUser(int id) {
    if (users.any((u) => u.id == id && u.isManager) && _managers == 1) {
      throw PosException('لا يمكن حذف آخر مدير');
    }
    users.removeWhere((u) => u.id == id);
  }

  int get _managers => users.where((u) => u.isManager).length;

  // ---------- التقارير ----------
  double get totalSales => money(sales.fold<double>(0, (a, s) => a + s.total));
  double get totalProfit => money(sales.fold<double>(0, (a, s) => a + s.profit));
  int get lowCount => products.where((p) => p.isLow).length;
  List<Product> get lowProducts => products.where((p) => p.isLow).toList();
  List<Product> get highProducts => products.where((p) => p.isHigh).toList();
  /// القطع والأمتار فقط (المنتجات بالكيلو ليها إجمالي وزن منفصل).
  double get totalQuantity => money(products.where((p) => !p.isBulk && !p.isKilo).fold<double>(0, (a, p) => a + p.stock));
  bool get hasBulk => products.any((p) => p.isBulk || p.isKilo);
  double get totalBulkKg => money(products.where((p) => p.isBulk || p.isKilo).fold<double>(0, (a, p) => a + p.stock));
  double get stockValue => money(products.fold<double>(0, (a, p) => a + p.stock * p.buyPrice));

  double salesOfDay(DateTime d) => money(
        sales
            .where(
              (s) => s.date.year == d.year && s.date.month == d.month && s.date.day == d.day,
            )
            .fold<double>(0, (a, s) => a + s.total),
      );

  // ---------- الحفظ ----------
  Map<String, dynamic> toJson() => {
        'version': 1,
        'products': products.map((e) => e.toJson()).toList(),
        'sales': sales.map((e) => e.toJson()).toList(),
        'purchases': purchases.map((e) => e.toJson()).toList(),
        'customers': customers.map((e) => e.toJson()).toList(),
        'users': users.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
        'payments': payments.map((e) => e.toJson()).toList(),
        'suppliers': suppliers.map((e) => e.toJson()).toList(),
        'supplierPayments': supplierPayments.map((e) => e.toJson()).toList(),
        'expenses': expenses.map((e) => e.toJson()).toList(),
        'returns': returns.map((e) => e.toJson()).toList(),
        'shifts': shifts.map((e) => e.toJson()).toList(),
        'logs': logs.map((e) => e.toJson()).toList(),
        'nextId': nextId,
        'nextInvoice': nextInvoice,
      };

  factory PosData.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) throw PosException('ملف بيانات غير معروف');
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        ((j[k] as List?) ?? const []).map((e) => f(e as Map<String, dynamic>)).toList();
    return PosData(
      products: list('products', Product.fromJson),
      sales: list('sales', Sale.fromJson),
      purchases: list('purchases', Purchase.fromJson),
      customers: list('customers', Customer.fromJson),
      users: list('users', AppUser.fromJson),
      settings: AppSettings.fromJson(j['settings'] as Map<String, dynamic>),
      payments: list('payments', Payment.fromJson),
      suppliers: list('suppliers', Supplier.fromJson),
      supplierPayments: list('supplierPayments', SupplierPayment.fromJson),
      expenses: list('expenses', Expense.fromJson),
      returns: list('returns', SaleReturn.fromJson),
      shifts: list('shifts', Shift.fromJson),
      logs: list('logs', LogEntry.fromJson),
      nextId: (j['nextId'] as num).toInt(),
      nextInvoice: (j['nextInvoice'] as num).toInt(),
    );
  }
}
