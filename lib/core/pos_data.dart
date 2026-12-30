/// منطق الكاشير كله هنا (مخزون / بيع / فواتير / مشتريات).
/// كل عملية بتتأكد من البيانات الأول وبعدين تعدّل.
import 'global_ids.dart';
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
  List<DebtAdd> debtAdds;
  List<Supplier> suppliers;
  List<SupplierPayment> supplierPayments;
  List<SupplierDebtAdd> supplierDebtAdds;
  List<Expense> expenses;
  List<SaleReturn> returns;
  List<Shift> shifts;
  List<LogEntry> logs; // الأحدث أولاً
  int nextId;

  /// الرقم الجاي في عدّاد الفواتير القصير اللي يظهر للعميل.
  /// المعرّف الداخلي للفاتورة يفضل عالمياً وفريداً للمزامنة.
  int nextInvoice;

  /// محرك المزامنة بيحجز بلوك أرقام من السيرفر ويدّي منه هنا، علشان
  /// أجهزة كتير ما تطلعش نفس رقم الفاتورة. null = مفيش بلوك محجوز دلوقتي.
  int? Function()? invoiceNumberAllocator;

  final int Function() _idGenerator;
  int? _pendingInvoiceNumber;
  int? _pendingInvoiceNo;

  /// اسم المستخدم الحالي (بيتحدد من store) علشان سجل النشاط.
  String actor = '';

  /// UID حساب منفّذ العملية وصلاحيته وقت التنفيذ، علشان سجل النشاط ما يعتمدش
  /// على اسم المستخدم اللي فاتح الشاشة بعد كده.
  String actorUid = '';
  String actorRole = '';

  /// المستخدم الحالي مدير؟ (الـ store بيظبطها قبل كل عملية). الافتراضي true للاستخدام المباشر والاختبارات.
  bool actorIsManager = true;

  PosData({
    List<Product>? products,
    List<Sale>? sales,
    List<Purchase>? purchases,
    List<Customer>? customers,
    List<AppUser>? users,
    AppSettings? settings,
    List<Payment>? payments,
    List<DebtAdd>? debtAdds,
    List<Supplier>? suppliers,
    List<SupplierPayment>? supplierPayments,
    List<SupplierDebtAdd>? supplierDebtAdds,
    List<Expense>? expenses,
    List<SaleReturn>? returns,
    List<Shift>? shifts,
    List<LogEntry>? logs,
    this.nextId = 1000,
    this.nextInvoice = 1001,
    int Function()? idGenerator,
  }) : _idGenerator = idGenerator ?? newGlobalId,
       products = products ?? [],
       payments = payments ?? [],
       debtAdds = debtAdds ?? [],
       suppliers = suppliers ?? [],
       supplierPayments = supplierPayments ?? [],
       supplierDebtAdds = supplierDebtAdds ?? [],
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
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف البيانات التجريبية');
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
        if (s.items.isNotEmpty &&
            s.items.every((i) => pIds.contains(i.productId)))
          s.number,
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
    debtAdds.removeWhere((x) => cIds.contains(x.customerId));

    n += pIds.length + cIds.length;
    products.removeWhere((p) => pIds.contains(p.id));
    customers.removeWhere((c) => cIds.contains(c.id));
    if (n > 0) addLog('حذف البيانات التجريبية', '$n عنصر');
    return n;
  }

  static String monthKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  /// معرّف عالمي جديد: ينفع يتولّد على أي عدد أجهزة/متصفحات في نفس اللحظة.
  int newId() => _idGenerator();

  /// المعرّف الداخلي للفاتورة الجاية. المعاينة والحفظ بيستخدموا نفس المعرّف.
  int get previewInvoiceNumber => _pendingInvoiceNumber ??= newId();

  int get _maxAssignedInvoiceNo {
    var maxNo = 1000;
    for (final sale in sales) {
      final candidate =
          sale.invoiceNo ?? legacyInvoiceSequence(sale.number) ?? 0;
      if (candidate > maxNo) maxNo = candidate;
    }
    return maxNo;
  }

  /// بيكمّل أرقام الفواتير القصيرة للفواتير العالمية اللي اتعملت قبل رجوع
  /// العدّاد، بترتيب تاريخها وبعد آخر رقم قديم. بيرجّع true لو حصل تغيير.
  bool normalizeInvoiceNumbers() {
    var maxNo = _maxAssignedInvoiceNo;
    final missing =
        sales
            .where(
              (s) =>
                  (s.invoiceNo ?? 0) <= 0 &&
                  legacyInvoiceSequence(s.number) == null,
            )
            .toList()
          ..sort((a, b) {
            final byDate = a.date.compareTo(b.date);
            return byDate != 0 ? byDate : a.number.compareTo(b.number);
          });
    for (final sale in missing) {
      maxNo++;
      final i = sales.indexWhere((s) => s.number == sale.number);
      if (i >= 0) sales[i] = sales[i].withInvoiceNo(maxNo);
    }
    final storedNext = nextInvoice >= invoiceStride
        ? nextInvoice % invoiceStride
        : nextInvoice;
    final next = storedNext > maxNo + 1 ? storedNext : maxNo + 1;
    final changed = missing.isNotEmpty || next != nextInvoice;
    nextInvoice = next < 1001 ? 1001 : next;
    return changed;
  }

  /// أول رقم آمن يبدأ منه حجز بلوك جديد على السيرفر.
  int get invoiceCounterSeed {
    normalizeInvoiceNumbers();
    return nextInvoice;
  }

  int _allocateInvoiceNo() {
    normalizeInvoiceNumbers();
    final used = {
      for (final s in sales)
        if ((s.invoiceNo ?? 0) > 0) s.invoiceNo!,
    };
    for (var attempt = 0; attempt < 100; attempt++) {
      final reserved = invoiceNumberAllocator?.call();
      if (reserved == null) break;
      if (reserved > 0 && !used.contains(reserved)) {
        if (reserved >= nextInvoice) nextInvoice = reserved + 1;
        return reserved;
      }
    }
    var value = nextInvoice;
    while (used.contains(value)) {
      value++;
    }
    nextInvoice = value + 1;
    return value;
  }

  /// رقم العدّاد القصير للفاتورة الجاية؛ المعاينة والحفظ نفس الرقم.
  int get previewInvoiceNo => _pendingInvoiceNo ??= _allocateInvoiceNo();

  String invoiceLabelFor(int number) {
    final sale = sales.where((s) => s.number == number).firstOrNull;
    return invoiceLabel(number, sale?.invoiceNo);
  }

  /// تسجيل نشاط (آخر 500 عملية بس).
  void addLog(String action, [String details = '']) {
    logs.insert(
      0,
      LogEntry(
        id: newId(),
        date: DateTime.now(),
        user: actor,
        userUid: actorUid,
        actorRole: actorRole,
        action: action,
        details: details,
      ),
    );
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
    if (i >= 0)
      products[i] = products[i].copyWith(
        stock: money(products[i].stock + delta),
      );
  }

  void _checkDiscount(double discount, List<SaleItem> items) {
    final sub = items.fold<double>(0, (s, i) => s + i.lineTotal);
    if (!discount.isFinite || discount < 0 || discount > money(sub)) {
      throw PosException('قيمة الخصم غير صحيحة');
    }
  }

  // ---------- المنتجات ----------
  void saveProduct(Product p) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يضيف أو يعدّل المنتجات');
    if (p.name.trim().isEmpty) throw PosException('ادخل اسم المنتج');
    if (p.stock < 0 ||
        p.minStock < 0 ||
        p.maxStock < 0 ||
        p.buyPrice < 0 ||
        p.sellPrice < 0 ||
        p.bagPrice < 0) {
      throw PosException('لا يمكن إدخال قيم سالبة');
    }
    if (p.maxStock > 0 && p.maxStock <= p.minStock) {
      throw PosException('الحد الأقصى لازم يكون أكبر من الحد الأدنى');
    }
    if (p.isBulk) {
      if (p.bagWeightKg <= 0)
        throw PosException('وزن الشيكارة لازم يكون أكبر من صفر');
      if (p.bagPrice <= 0 || p.sellPrice <= 0)
        throw PosException('ادخل سعر الشيكارة وسعر الكيلو');
    } else if (!p.isMeter && !p.isKilo && p.stock != p.stock.roundToDouble()) {
      throw PosException('كمية القطع لازم تكون رقم صحيح');
    }
    if (p.barcode.isNotEmpty &&
        products.any((x) => x.id != p.id && x.barcode == p.barcode)) {
      throw PosException('الباركود مستخدم لمنتج آخر');
    }
    final i = products.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      final o = products[i];
      if (o.sellPrice != p.sellPrice ||
          o.bagPrice != p.bagPrice ||
          o.buyPrice != p.buyPrice ||
          o.stock != p.stock) {
        addLog(
          'تعديل منتج',
          '${p.name}: سعر البيع ${o.sellPrice}→${p.sellPrice}، المخزون ${o.stock}→${p.stock}',
        );
      }
      products[i] = p;
    } else {
      products.insert(0, p);
    }
  }

  void deleteProduct(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف المنتجات');
    final p = product(id);
    products.removeWhere((x) => x.id == id);
    if (p != null) addLog('حذف منتج', p.name);
  }

  // ---------- البيع ----------
  /// بنود الفاتورة من السلة (بيتأكد من الكميات والمخزون) من غير ما يغيّر أي حاجة.
  ///
  /// [stockAllowance] بتستخدم وقت تعديل فاتورة موجودة: كمية الفاتورة الأصلية
  /// كانت اتخصمت من المخزون قبل كده، فبتتضاف للمتاح أثناء التحقق. ولو الصنف
  /// اتحذف من المخزون بعد البيع، [allowMissingSnapshot] بتسمح بتعديل البند
  /// من بياناته المحفوظة في الفاتورة بدل ما التعديل يقف خالص.
  List<SaleItem> _saleItems(
    List<CartLine> cart, {
    Map<int, double> stockAllowance = const {},
    bool allowMissingSnapshot = false,
  }) {
    final items = <SaleItem>[];
    final used = <int, double>{};
    for (final l in cart) {
      final p = product(l.productId);
      final name = l.displayName(p);
      if (p == null && !(allowMissingSnapshot && l.productName.isNotEmpty)) {
        throw PosException('منتج في السلة لم يعد موجوداً');
      }
      if (!l.quantity.isFinite ||
          l.quantity <= 0 ||
          !l.quantityOk(l.quantity)) {
        throw PosException('الكمية غير صحيحة في "$name"');
      }
      final total = (used[l.productId] ?? 0) + l.stockUse;
      final available = (p?.stock ?? 0) + (stockAllowance[l.productId] ?? 0);
      if (total > available + 0.0001)
        throw PosException('الكمية غير كافية من "$name"');
      used[l.productId] = total;
      items.add(
        SaleItem(
          productId: l.productId,
          name: name,
          quantity: money(l.quantity),
          sellPrice: l.unitPrice,
          buyPrice: l.unitCost,
          soldAs: l.soldAs,
          unitLabel: l.displayLabel(p),
          bagWeightKg: l.bagWeightKg,
          note: l.note,
          partNo: l.partNo.isNotEmpty ? l.partNo : (p?.partNo ?? ''),
          warrantyDays: l.warrantyDays != 0
              ? l.warrantyDays
              : (p?.warrantyDays ?? 0),
        ),
      );
    }
    return items;
  }

  /// العميل المطابق للاسم/الهاتف المكتوبين (بالهاتف أولاً ثم بالاسم) من غير ما يضيف حاجة.
  Customer? findCustomer(String name, String phone) {
    final n = name.trim(), p = phone.trim();
    Customer? found;
    if (p.isNotEmpty) found = customers.where((c) => c.phone == p).firstOrNull;
    found ??= n.isEmpty
        ? null
        : customers
              .where((c) => c.name == n && (p.isEmpty || c.phone.isEmpty))
              .firstOrNull;
    return found;
  }

  /// فاتورة مؤقتة للمعاينة قبل الحفظ: نفس شروط البيع بالظبط، لكن مفيش حاجة بتتغيّر
  /// (المخزون، رقم الفاتورة، العملاء، السجل).
  Sale previewSale(
    List<CartLine> cart, {
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String cashier = '',
    String paymentMethod = '',
    String note = '',
  }) {
    if (cart.isEmpty) throw PosException('السلة فارغة');
    final items = _saleItems(cart);
    _checkDiscount(discount, items);
    Customer? found;
    for (final c in customers) {
      if (c.id == customerId) found = c;
    }
    // نفس ربط العميل اللي بيحصل وقت الحفظ (بالهاتف ثم الاسم)، عشان المعاينة تعرض ديونه السابقة صح.
    found ??= findCustomer(customerName, customerPhone);
    final name = customerName.trim();
    final phone = customerPhone.trim();
    final net = money(
      items.fold<double>(0, (a, i) => a + i.lineTotal) - discount,
    );
    final isCredit = paid != null && paid < net - 0.004;
    if (isCredit && found == null && name.isEmpty && phone.isEmpty) {
      throw PosException('ادخل اسم العميل أو رقم هاتفه للبيع بالأجل');
    }
    if (paid != null && (!paid.isFinite || paid < 0))
      throw PosException('المبلغ المدفوع غير صحيح');
    if (isCredit) {
      var match = found;
      if (match == null && phone.isNotEmpty)
        match = customers.where((c) => c.phone == phone).firstOrNull;
      match ??= name.isEmpty
          ? null
          : customers
                .where(
                  (c) => c.name == name && (phone.isEmpty || c.phone.isEmpty),
                )
                .firstOrNull;
      _checkCreditLimit(match, net - paid!);
    }
    // فايض المدفوع هيتحصّل تلقائي من أي دين سابق على نفس العميل (للعرض بس هنا، الفاتورة لسه معاينة).
    var overpayApplied = 0.0;
    if (!isCredit && paid != null && paid > net + 0.004) {
      final match = found ?? findCustomer(name, phone);
      if (match != null) {
        final overpaid = money(paid - net);
        final priorDebt = customerDebt(match.id);
        overpayApplied = overpaid > priorDebt ? priorDebt : overpaid;
      }
    }
    return Sale(
      number: previewInvoiceNumber,
      invoiceNo: previewInvoiceNo,
      date: DateTime.now(),
      items: items,
      discount: money(discount),
      customerId: found?.id,
      customerName: found?.name ?? name,
      customerPhone: found?.phone ?? phone,
      paidAmount: isCredit ? money(paid!) : null,
      cashier: cashier,
      paymentMethod: paymentMethod.trim(),
      note: note.trim(),
      oldDebtCollected: money(overpayApplied),
    );
  }

  Sale completeSale(
    List<CartLine> cart, {
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String cashier = '',
    String paymentMethod = '',
    String note = '',
    DateTime? now,
  }) {
    if (cart.isEmpty) throw PosException('السلة فارغة');
    final items = _saleItems(cart);
    _checkDiscount(discount, items);
    var name = customerName.trim();
    var phone = customerPhone.trim();
    Customer? found;
    for (final c in customers) {
      if (c.id == customerId) found = c;
    }
    final net = money(
      items.fold<double>(0, (a, i) => a + i.lineTotal) - discount,
    );
    final isCredit = paid != null && paid < net - 0.004;
    if (isCredit && found == null && name.isEmpty && phone.isEmpty) {
      throw PosException('ادخل اسم العميل أو رقم هاتفه للبيع بالأجل');
    }
    if (paid != null && (!paid.isFinite || paid < 0))
      throw PosException('المبلغ المدفوع غير صحيح');
    // ربط الفاتورة بعميل: بالهاتف أولاً ثم بالاسم، ولو مش موجود بنضيفه تلقائي
    if (found == null && (name.isNotEmpty || phone.isNotEmpty)) {
      if (phone.isNotEmpty)
        found = customers.where((c) => c.phone == phone).firstOrNull;
      found ??= name.isEmpty
          ? null
          : customers
                .where(
                  (c) => c.name == name && (phone.isEmpty || c.phone.isEmpty),
                )
                .firstOrNull;
      if (found == null) {
        found = Customer(
          id: newId(),
          name: name.isEmpty ? phone : name,
          phone: phone,
        );
        customers.insert(0, found);
      } else if (isCredit) {
        _checkCreditLimit(found, net - paid!);
      }
    } else if (isCredit) {
      _checkCreditLimit(found, net - paid!);
    }
    final linkedId = found?.id;
    if (found != null) {
      if (name.isEmpty) name = found.name;
      if (phone.isEmpty) phone = found.phone;
    }
    // فايض المدفوع عن قيمة الفاتورة دي بيتحصّل تلقائي من أي دين سابق على نفس العميل.
    var overpayApplied = 0.0;
    if (!isCredit && found != null && paid != null && paid > net + 0.004) {
      final overpaid = money(paid - net);
      final priorDebt = customerDebt(found.id);
      overpayApplied = overpaid > priorDebt ? priorDebt : overpaid;
    }
    final invoiceNumber = previewInvoiceNumber;
    final invoiceNo = previewInvoiceNo;
    _pendingInvoiceNumber = null;
    _pendingInvoiceNo = null;
    final sale = Sale(
      number: invoiceNumber,
      invoiceNo: invoiceNo,
      date: now ?? DateTime.now(),
      items: items,
      discount: money(discount),
      customerId: linkedId,
      customerName: name,
      customerPhone: phone,
      paidAmount: isCredit ? money(paid!) : null,
      cashier: cashier,
      paymentMethod: paymentMethod.trim(),
      note: note.trim(),
      oldDebtCollected: money(overpayApplied),
    );
    for (final it in items) {
      _adjustStock(it.productId, -it.stockUse);
    }
    sales.insert(0, sale);
    if (sale.isCredit)
      addLog(
        'بيع بالأجل',
        'فاتورة ${invoiceLabel(sale.number, sale.invoiceNo)} - ${sale.customerName} - الباقي ${sale.due}',
      );
    return sale;
  }

  /// [quantities] بنفس ترتيب بنود الفاتورة، و 0 معناها حذف البند.
  /// [byManager] = false للموظف: مسموح بس لو المدير فتح تعديل الفاتورة دي، وبيتقفل بعد الحفظ.
  Sale editSale(
    int number,
    List<double> quantities,
    double discount, {
    bool byManager = true,
  }) {
    final i = sales.indexWhere((s) => s.number == number);
    if (i < 0) throw PosException('الفاتورة غير موجودة');
    final old = sales[i];
    if ((!actorIsManager || !byManager) && !old.editOpen) {
      throw PosException(
        'تعديل الفواتير للمدير بس. اطلب منه يفتح لك التعديل على الفاتورة دي',
      );
    }
    if (returns.any((r) => r.saleNumber == number))
      throw PosException('الفاتورة عليها مرتجعات، لا يمكن تعديلها');
    if (quantities.length != old.items.length)
      throw PosException('بيانات غير متطابقة');
    final items = <SaleItem>[];
    final avail = <int, double>{for (final p in products) p.id: p.stock};
    for (var k = 0; k < old.items.length; k++) {
      final it = old.items[k];
      final q = money(quantities[k]);
      if (q < 0) throw PosException('الكمية لا يمكن أن تكون سالبة');
      if ((it.soldAs == soldUnit || it.soldAs == soldBag) &&
          q != q.roundToDouble()) {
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
      invoiceNo: old.invoiceNo,
      date: old.date,
      items: items,
      discount: money(discount),
      customerId: old.customerId,
      customerName: old.customerName,
      customerPhone: old.customerPhone,
      cashier: old.cashier,
      paymentMethod: old.paymentMethod,
      note: old.note,
      paidAmount: old.paidAmount == null
          ? null
          : (old.paidAmount! >
                    money(
                      items.fold<double>(0, (a, x) => a + x.lineTotal) -
                          discount,
                    )
                ? null
                : old.paidAmount),
      oldDebtCollected: old.oldDebtCollected,
    );
    sales[i] = updated;
    addLog(
      'تعديل فاتورة',
      'فاتورة ${invoiceLabel(old.number, old.invoiceNo)}: ${old.total} → ${updated.total}',
    );
    return updated;
  }

  Sale _saleForEdit(int number) {
    final i = sales.indexWhere((s) => s.number == number);
    if (i < 0) throw PosException('الفاتورة غير موجودة');
    final old = sales[i];
    if (!actorIsManager && !old.editOpen) {
      throw PosException(
        'تعديل الفواتير للمدير بس. اطلب منه يفتح لك التعديل على الفاتورة دي',
      );
    }
    if (returns.any((r) => r.saleNumber == number)) {
      throw PosException('الفاتورة عليها مرتجعات، لا يمكن تعديلها');
    }
    return old;
  }

  /// التأكد إن الفاتورة ينفع تتفتح للتعديل الكامل في شبكة المنتجات والسلة.
  void assertCanEditSale(int number) => _saleForEdit(number);

  ({Customer? customer, String name, String phone}) _resolveEditCustomer(
    int? customerId,
    String customerName,
    String customerPhone, {
    required bool create,
  }) {
    var name = customerName.trim();
    var phone = customerPhone.trim();
    Customer? found;
    for (final c in customers) {
      if (c.id == customerId) found = c;
    }
    if (found == null && (name.isNotEmpty || phone.isNotEmpty)) {
      found = findCustomer(name, phone);
      if (found == null && create) {
        found = Customer(
          id: newId(),
          name: name.isEmpty ? phone : name,
          phone: phone,
        );
        customers.insert(0, found);
      }
    }
    if (found != null) {
      if (name.isEmpty) name = found.name;
      if (phone.isEmpty) phone = found.phone;
    }
    return (customer: found, name: name, phone: phone);
  }

  Sale _buildEditedSale(
    Sale old,
    List<CartLine> cart, {
    required double discount,
    required int? customerId,
    required String customerName,
    required String customerPhone,
    required double? paid,
    required String paymentMethod,
    required String note,
    required bool createCustomer,
  }) {
    if (cart.isEmpty)
      throw PosException('الفاتورة فارغة، أضف منتجاً أو استخدم زر الحذف');
    final allowance = <int, double>{};
    for (final it in old.items) {
      allowance[it.productId] = (allowance[it.productId] ?? 0) + it.stockUse;
    }
    final items = _saleItems(
      cart,
      stockAllowance: allowance,
      allowMissingSnapshot: true,
    );
    _checkDiscount(discount, items);
    if (paid != null && (!paid.isFinite || paid < 0))
      throw PosException('المبلغ المدفوع غير صحيح');
    final net = money(
      items.fold<double>(0, (a, i) => a + i.lineTotal) - discount,
    );
    final isCredit = paid != null && paid < net - 0.004;
    if (isCredit &&
        customerId == null &&
        customerName.trim().isEmpty &&
        customerPhone.trim().isEmpty) {
      throw PosException('ادخل اسم العميل أو رقم هاتفه للبيع بالأجل');
    }
    final resolved = _resolveEditCustomer(
      customerId,
      customerName,
      customerPhone,
      create: createCustomer,
    );
    final sameCustomer =
        resolved.customer?.id != null &&
        resolved.customer!.id == old.customerId;
    if (isCredit) {
      // دين الفاتورة الأصلية مستبعد من الحساب، وفايض التحصيل القديم يفضل
      // محسوب لو العميل هو نفسه علشان ما يتحسبش الدين مرتين.
      _checkCreditLimit(
        resolved.customer,
        net - paid - (sameCustomer ? old.oldDebtCollected : 0),
        excludeSaleNumber: old.number,
      );
    }
    return Sale(
      number: old.number,
      invoiceNo: old.invoiceNo,
      date: old.date,
      items: items,
      discount: money(discount),
      customerId: resolved.customer?.id,
      customerName: resolved.name,
      customerPhone: resolved.phone,
      cashier: old.cashier,
      paymentMethod: paymentMethod.trim(),
      note: note.trim(),
      // المدفوع هنا خاص بالفاتورة دي بس. أي فايض فوق قيمتها مش بيتحصّل من دين
      // سابق أثناء التعديل، علشان ما يحصلش تحصيل مكرر لفايض اتسجل قبل كده.
      paidAmount: isCredit ? money(paid) : null,
      oldDebtCollected: sameCustomer ? old.oldDebtCollected : 0,
    );
  }

  /// معاينة تعديل فاتورة موجودة بنفس رقمها وتاريخها، من غير حفظ أو تغيير مخزون.
  Sale previewReplaceSale(
    int number,
    List<CartLine> cart, {
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String paymentMethod = '',
    String note = '',
  }) {
    final old = _saleForEdit(number);
    return _buildEditedSale(
      old,
      cart,
      discount: discount,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      paid: paid,
      paymentMethod: paymentMethod,
      note: note,
      createCustomer: false,
    );
  }

  /// تعديل فاتورة كاملة من شبكة المنتجات والسلة: بنود وعميل وخصم ودفع وملاحظة،
  /// مع الحفاظ على رقم الفاتورة وتاريخها والكاشير الأصلي. المخزون بيتحرك
  /// بالفرق بس بين البنود القديمة والجديدة.
  Sale replaceSale(
    int number,
    List<CartLine> cart, {
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String paymentMethod = '',
    String note = '',
  }) {
    final old = _saleForEdit(number);
    final updated = _buildEditedSale(
      old,
      cart,
      discount: discount,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      paid: paid,
      paymentMethod: paymentMethod,
      note: note,
      createCustomer: true,
    );
    final stockDelta = <int, double>{};
    for (final it in old.items) {
      stockDelta[it.productId] = (stockDelta[it.productId] ?? 0) + it.stockUse;
    }
    for (final it in updated.items) {
      stockDelta[it.productId] = (stockDelta[it.productId] ?? 0) - it.stockUse;
    }
    stockDelta.forEach(_adjustStock);
    final i = sales.indexWhere((s) => s.number == number);
    sales[i] = updated;
    final viaPermission = !actorIsManager ? ' (بإذن المدير)' : '';
    addLog(
      'تعديل فاتورة',
      'فاتورة ${invoiceLabel(old.number, old.invoiceNo)}: ${old.total} → ${updated.total}$viaPermission',
    );
    return updated;
  }

  /// المدير بس: فتح/قفل تعديل فاتورة للموظفين.
  void setSaleEditOpen(int number, bool open) {
    if (!actorIsManager)
      throw PosException('المدير بس يقدر يفتح أو يقفل تعديل الفاتورة');
    final i = sales.indexWhere((s) => s.number == number);
    if (open && returns.any((r) => r.saleNumber == number)) {
      throw PosException('الفاتورة عليها مرتجعات، لا يمكن تعديلها');
    }
    if (i < 0) throw PosException('الفاتورة غير موجودة');
    if (sales[i].editOpen == open) return;
    sales[i] = sales[i].withEditOpen(open);
    addLog(
      open ? 'فتح تعديل فاتورة' : 'قفل تعديل فاتورة',
      'فاتورة ${invoiceLabelFor(number)}',
    );
  }

  /// حذف فاتورة. لو عليها مرتجعات بتتحذف معاها في نفس العملية:
  /// - المخزون: بيرجع للمخزن اللي لسه مع العميل بس (المباع - المرتجع)، لأن المرتجع كان رجّع جزء قبل كده.
  /// - الفلوس: الفاتورة ومرتجعاتها بيتشالوا مع بعض، فدين العميل بيتحسب صح (دين الفاتورة - اللي نزل منه بالمرتجع).
  void deleteSale(int number) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف الفاتورة');
    final i = sales.indexWhere((s) => s.number == number);
    if (i < 0) return;
    final gone = sales[i];
    final related = returns.where((r) => r.saleNumber == number).toList();

    // صافي اللي يرجع للمخزن لكل منتج = المباع - المرتجع (بيتحسب كله قبل ما نغيّر أي حاجة)
    final back = <int, double>{};
    for (final it in gone.items) {
      back[it.productId] = (back[it.productId] ?? 0) + it.stockUse;
    }
    for (final r in related) {
      for (final it in r.items) {
        back[it.productId] = (back[it.productId] ?? 0) - it.stockUse;
      }
    }
    for (final e in back.entries) {
      if (e.value < -0.0001)
        throw PosException(
          'بيانات المرتجعات غير متطابقة مع الفاتورة، لا يمكن الحذف',
        );
    }
    back.forEach((id, qty) {
      if (qty > 0.0001) _adjustStock(id, qty);
    });

    final refunded = money(related.fold<double>(0, (a, r) => a + r.refund));
    final cashBack = money(related.fold<double>(0, (a, r) => a + r.cashRefund));
    returns.removeWhere((r) => r.saleNumber == number);
    sales.removeAt(i);
    final who = gone.customerName.isEmpty ? 'عميل نقدي' : gone.customerName;
    addLog(
      related.isEmpty ? 'حذف فاتورة' : 'حذف فاتورة مع مرتجعاتها',
      related.isEmpty
          ? 'فاتورة ${invoiceLabel(gone.number, gone.invoiceNo)} بقيمة ${gone.total} - $who'
          : 'فاتورة ${invoiceLabel(gone.number, gone.invoiceNo)} بقيمة ${gone.total} - $who | مرتجعات اتحذفت معاها: ${related.length} بقيمة $refunded (رد نقدي $cashBack)',
    );
  }

  // ---------- المشتريات ----------
  /// [unit]: للمنتج بالشيكارة والكيلو يا [soldBag] (السعر لكل شيكارة) يا [soldKilo] (السعر لكل كيلو).
  void addPurchase(
    int productId,
    double quantity,
    double price, {
    String unit = soldUnit,
    int? supplierId,
    String supplierName = '',
    double? paid,
    DateTime? now,
  }) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يسجّل مشتريات');
    final p = product(productId);
    if (p == null ||
        !quantity.isFinite ||
        quantity <= 0 ||
        !price.isFinite ||
        price <= 0) {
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
    if (supplierId != null && !suppliers.any((x) => x.id == supplierId))
      throw PosException('المورد غير موجود');
    if (paid != null && (!paid.isFinite || paid < 0))
      throw PosException('المبلغ المدفوع غير صحيح');
    final totalCost = money(price * quantity);
    final typedSupplier = supplierName.trim();
    if (paid != null &&
        paid < totalCost - 0.004 &&
        supplierId == null &&
        typedSupplier.isEmpty) {
      throw PosException('اختار المورد للشراء بالأجل');
    }
    // المورد: المختار، أو المكتوب اسمه (لو موجود نستخدمه، ولو لأ نضيفه تلقائي).
    Supplier? sup = supplierId == null
        ? null
        : suppliers.where((x) => x.id == supplierId).firstOrNull;
    if (sup == null && typedSupplier.isNotEmpty) {
      sup = findSupplier(typedSupplier);
      if (sup == null) {
        sup = Supplier(id: newId(), name: typedSupplier);
        suppliers.insert(0, sup);
      }
    }
    // فايض المدفوع عن قيمة المشتريات دي بيتسدّد تلقائي من أي دين سابق للمورد ده.
    var overpayApplied = 0.0;
    if (sup != null && paid != null && paid > totalCost + 0.004) {
      final overpaid = money(paid - totalCost);
      final priorDebt = supplierBalance(sup.id);
      overpayApplied = overpaid > priorDebt ? priorDebt : overpaid;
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
        supplierId: sup?.id,
        paidAmount: (paid == null || paid >= totalCost) ? null : money(paid),
        oldDebtPaid: money(overpayApplied),
      ),
    );
    final i = products.indexWhere((x) => x.id == productId);
    products[i] = p.copyWith(
      stock: money(p.stock + added),
      buyPrice: costPerStockUnit,
    );
  }

  // ---------- العملاء ----------
  /// حفظ عميل جديد أو تعديله. الرصيد السابق ([Customer.openingBalance]) بيتسجّل للعميل الجديد،
  /// ولما نعدّل عميل موجود بيتغيّر بس لو [setOpening] = true (المدير بس من الشاشة).
  void saveCustomer(Customer c, {bool setOpening = false}) {
    if (c.name.trim().isEmpty) throw PosException('ادخل اسم العميل');
    if (!c.creditLimit.isFinite || c.creditLimit < 0)
      throw PosException('الحد الأقصى غير صحيح');
    if (!c.openingBalance.isFinite || c.openingBalance < 0)
      throw PosException('المديونية السابقة غير صحيحة');
    final i = customers.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      if (!actorIsManager) {
        throw PosException('المدير بس يقدر يعدّل بيانات العميل');
      }
      final old = customers[i];
      if (setOpening && (c.openingBalance - old.openingBalance).abs() > 0.004) {
        addLog(
          'تعديل رصيد سابق لعميل',
          '${c.name}: ${old.openingBalance} ← ${c.openingBalance}',
        );
        customers[i] = c;
      } else {
        customers[i] = c.withOpening(
          old.openingBalance,
        ); // الرصيد المرحّل مش بيتعدّل من الشاشة
      }
    } else {
      if (!actorIsManager && (c.openingBalance > 0 || c.creditLimit > 0)) {
        throw PosException('المديونية السابقة والحد الأقصى للدين للمدير بس');
      }
      customers.insert(0, c);
      if (c.openingBalance > 0.004)
        addLog('إضافة عميل بمديونية سابقة', '${c.name}: ${c.openingBalance}');
    }
  }

  /// بيرفض البيع بالأجل لو الدين بعد الفاتورة هيعدّي الحد الأقصى للعميل (لو متحدد).
  void _checkCreditLimit(Customer? c, double due, {int? excludeSaleNumber}) {
    if (c == null || c.creditLimit <= 0) return;
    final after = money(
      customerDebt(c.id, excludeSaleNumber: excludeSaleNumber) + due,
    );
    if (after > c.creditLimit + 0.004) {
      throw PosException(
        'البيع ده هيخلّي دين ${c.name} $after، وده أكبر من حده الأقصى ${c.creditLimit}',
      );
    }
  }

  void deleteCustomer(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف العملاء');
    if (customerDebt(id) > 0.004)
      throw PosException('العميل عليه مديونية، حصّلها الأول');
    final c = customers.where((x) => x.id == id).firstOrNull;
    customers.removeWhere((x) => x.id == id);
    if (c != null) addLog('حذف عميل', c.name);
  }

  double customerTotal(int id) => money(
    sales
        .where((s) => s.customerId == id)
        .fold<double>(0, (a, s) => a + s.total),
  );

  // ---------- ديون العملاء والتحصيل ----------
  /// المستحق على العميل = ديون فواتيره - المرتجعات اللي نزلت من الدين - اللي دفعه.
  double customerDebt(int id, {int? excludeSaleNumber}) {
    var debt = _customerFlow(id, excludeSaleNumber: excludeSaleNumber);
    for (final c in customers) {
      if (c.id == id) debt += c.openingBalance;
    }
    return money(debt < 0 ? 0 : debt);
  }

  /// حركة العميل (فواتير ومرتجعات ودفعات) من غير الرصيد المرحّل ومن غير تقريب لصفر.
  double _customerFlow(int id, {int? excludeSaleNumber}) {
    var debt = 0.0;
    for (final s in sales) {
      if (s.customerId == id && s.number != excludeSaleNumber)
        debt += s.due - s.oldDebtCollected;
    }
    for (final r in returns) {
      if (r.customerId == id) debt -= r.creditReduction;
    }
    for (final p in payments) {
      if (p.customerId == id) debt -= p.amount;
    }
    for (final a in debtAdds) {
      if (a.customerId == id) debt += a.amount;
    }
    return debt;
  }

  double get totalCustomerDebts =>
      money(customers.fold<double>(0, (a, c) => a + customerDebt(c.id)));

  Payment addPayment(
    int customerId,
    double amount, {
    String note = '',
    String cashier = '',
    DateTime? now,
  }) {
    final c = customers.where((x) => x.id == customerId).firstOrNull;
    if (c == null) throw PosException('العميل غير موجود');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    if (amount > customerDebt(customerId) + 0.004)
      throw PosException('المبلغ أكبر من المديونية');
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

  /// إضافة دين يدوي على عميل (لفاتورة اتنسي أجلها أو مبلغ من غير فاتورة).
  DebtAdd addDebt(
    int customerId,
    double amount, {
    String note = '',
    String cashier = '',
    DateTime? now,
  }) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يضيف دين يدوي');
    final c = customers.where((x) => x.id == customerId).firstOrNull;
    if (c == null) throw PosException('العميل غير موجود');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    final a = DebtAdd(
      id: newId(),
      customerId: customerId,
      amount: money(amount),
      date: now ?? DateTime.now(),
      note: note.trim(),
      cashier: cashier,
    );
    debtAdds.insert(0, a);
    addLog(
      'إضافة دين على عميل',
      '${c.name}: ${a.amount}${a.note.isEmpty ? '' : ' (${a.note})'}',
    );
    return a;
  }

  void deleteDebtAdd(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف دين مضاف');
    final a = debtAdds.where((x) => x.id == id).firstOrNull;
    if (a == null) return;
    debtAdds.removeWhere((x) => x.id == id);
    addLog('حذف دين مضاف', '${a.amount}');
  }

  void deletePayment(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف دفعة عميل');
    final p = payments.where((x) => x.id == id).firstOrNull;
    if (p == null) return;
    payments.removeWhere((x) => x.id == id);
    addLog('حذف دفعة عميل', '${p.amount}');
  }

  // ---------- الموردين ----------
  /// المورد المطابق للاسم المكتوب (من غير ما يضيف حاجة).
  Supplier? findSupplier(String name) {
    final n = name.trim();
    if (n.isEmpty) return null;
    return suppliers.where((x) => x.name == n).firstOrNull;
  }

  /// حفظ مورد جديد أو تعديله. المبلغ السابق المستحق له ([Supplier.openingBalance]) بيتسجّل للمورد الجديد،
  /// ولما نعدّل مورد موجود بيتغيّر بس لو [setOpening] = true (المدير بس من الشاشة).
  void saveSupplier(Supplier s, {bool setOpening = false}) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يضيف أو يعدّل الموردين');
    if (s.name.trim().isEmpty) throw PosException('ادخل اسم المورد');
    if (!s.openingBalance.isFinite || s.openingBalance < 0)
      throw PosException('المبلغ السابق غير صحيح');
    final i = suppliers.indexWhere((x) => x.id == s.id);
    if (i >= 0) {
      final old = suppliers[i];
      if (setOpening && (s.openingBalance - old.openingBalance).abs() > 0.004) {
        addLog(
          'تعديل مبلغ سابق لمورد',
          '${s.name}: ${old.openingBalance} ← ${s.openingBalance}',
        );
        suppliers[i] = s;
      } else {
        suppliers[i] = s.withOpening(old.openingBalance);
      }
    } else {
      suppliers.insert(0, s);
      if (s.openingBalance > 0.004)
        addLog('إضافة مورد بمبلغ سابق مستحق', '${s.name}: ${s.openingBalance}');
    }
  }

  void deleteSupplier(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف الموردين');
    if (purchases.any((p) => p.supplierId == id) ||
        supplierPayments.any((p) => p.supplierId == id) ||
        supplierDebtAdds.any((a) => a.supplierId == id)) {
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
      if (p.supplierId == id) bal += p.due - p.oldDebtPaid;
    }
    for (final p in supplierPayments) {
      if (p.supplierId == id) bal -= p.amount;
    }
    for (final a in supplierDebtAdds) {
      if (a.supplierId == id) bal += a.amount;
    }
    return bal;
  }

  double get totalSupplierDebts =>
      money(suppliers.fold<double>(0, (a, s) => a + supplierBalance(s.id)));

  SupplierPayment addSupplierPayment(
    int supplierId,
    double amount, {
    String note = '',
    String cashier = '',
    DateTime? now,
  }) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يسجّل دفعة لمورد');
    final s = suppliers.where((x) => x.id == supplierId).firstOrNull;
    if (s == null) throw PosException('المورد غير موجود');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    if (amount > supplierBalance(supplierId) + 0.004)
      throw PosException('المبلغ أكبر من المستحق للمورد');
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

  /// إضافة دين يدوي للمورد (لمشتريات اتنسي أجلها أو مبلغ مستحق من غير فاتورة).
  SupplierDebtAdd addSupplierDebt(
    int supplierId,
    double amount, {
    String note = '',
    String cashier = '',
    DateTime? now,
  }) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يضيف دين لمورد');
    final s = suppliers.where((x) => x.id == supplierId).firstOrNull;
    if (s == null) throw PosException('المورد غير موجود');
    if (!amount.isFinite || amount <= 0) throw PosException('ادخل مبلغ صحيح');
    final a = SupplierDebtAdd(
      id: newId(),
      supplierId: supplierId,
      amount: money(amount),
      date: now ?? DateTime.now(),
      note: note.trim(),
      cashier: cashier,
    );
    supplierDebtAdds.insert(0, a);
    addLog(
      'إضافة دين لمورد',
      '${s.name}: ${a.amount}${a.note.isEmpty ? '' : ' (${a.note})'}',
    );
    return a;
  }

  void deleteSupplierDebtAdd(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف دين مورد');
    final a = supplierDebtAdds.where((x) => x.id == id).firstOrNull;
    if (a == null) return;
    supplierDebtAdds.removeWhere((x) => x.id == id);
    addLog('حذف دين مضاف لمورد', '${a.amount}');
  }

  void deleteSupplierPayment(int id) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف دفعة مورد');
    final p = supplierPayments.where((x) => x.id == id).firstOrNull;
    if (p == null) return;
    supplierPayments.removeWhere((x) => x.id == id);
    addLog('حذف دفعة مورد', '${p.amount}');
  }

  // ---------- المصروفات ----------
  Expense addExpense(
    String category,
    double amount, {
    String note = '',
    String cashier = '',
    DateTime? now,
  }) {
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
    if (!actorIsManager) throw PosException('المدير بس يقدر يحذف مصروف');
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
  SaleReturn addReturn(
    int saleNumber,
    List<double> quantities, {
    String note = '',
    String cashier = '',
    DateTime? now,
  }) {
    if (!actorIsManager) throw PosException('المدير بس يقدر يسجّل مرتجع');
    final sale = sales.where((s) => s.number == saleNumber).firstOrNull;
    if (sale == null) throw PosException('الفاتورة غير موجودة');
    if (quantities.length != sale.items.length)
      throw PosException('بيانات غير متطابقة');
    final factor = sale.subtotal > 0
        ? sale.total / sale.subtotal
        : 1.0; // توزيع الخصم على البنود
    final items = <SaleItem>[];
    final indexes = <int>[];
    for (var k = 0; k < sale.items.length; k++) {
      final it = sale.items[k];
      final q = money(quantities[k]);
      if (q < 0) throw PosException('الكمية لا يمكن أن تكون سالبة');
      if (q == 0) continue;
      if ((it.soldAs == soldUnit || it.soldAs == soldBag) &&
          q != q.roundToDouble()) {
        throw PosException('الكمية لازم تكون رقم صحيح في \"${it.name}\"');
      }
      final left = money(it.quantity - returnedQty(saleNumber, k));
      if (q > left + 0.0001)
        throw PosException('الكمية المرتجعة أكبر من المتاح في \"${it.name}\"');
      items.add(
        SaleItem(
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
        ),
      );
      indexes.add(k);
    }
    if (items.isEmpty)
      throw PosException('اختار كمية مرتجعة من بند واحد على الأقل');
    final refund = money(items.fold<double>(0, (a, i) => a + i.lineTotal));
    final profitLoss = money(
      items.fold<double>(
        0,
        (a, i) => a + i.lineTotal - i.buyPrice * i.quantity,
      ),
    );
    var dueLeft = sale.due;
    for (final r in returns.where((r) => r.saleNumber == saleNumber)) {
      dueLeft -= r.creditReduction;
    }
    final credit = money(
      dueLeft <= 0 ? 0 : (refund < dueLeft ? refund : dueLeft),
    );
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
    addLog('مرتجع', 'فاتورة ${invoiceLabelFor(saleNumber)} بقيمة $refund');
    return r;
  }

  double returnsOfSale(int saleNumber) => money(
    returns
        .where((r) => r.saleNumber == saleNumber)
        .fold<double>(0, (a, r) => a + r.refund),
  );

  // ---------- قفل الوردية ----------
  Shift? lastShift(String cashier) =>
      shifts.where((s) => s.cashier == cashier).firstOrNull;

  /// مبيعات وأرباح الوردية الحالية بس: من آخر قفل وردية للكاشير ده لحد دلوقتي.
  /// قبل أول قفل وردية بتبقى من بداية الاستخدام (زي ما كانت قبل كده)، وبعد كل قفل بتبدأ من صفر.
  ({double sales, double profit}) shiftTotals(String cashier) {
    final from = lastShift(cashier)?.to ?? DateTime(2000);
    final mine = sales.where(
      (s) => s.cashier == cashier && s.date.isAfter(from),
    );
    return (
      sales: money(mine.fold<double>(0, (a, s) => a + s.total)),
      profit: money(mine.fold<double>(0, (a, s) => a + s.profit)),
    );
  }

  /// ملخص حركة الكاشير من آخر قفل لحد دلوقتي.
  ({
    DateTime from,
    double opening,
    double cashSales,
    double collections,
    double refunds,
    double expenses,
    double supplierPaid,
    double expected,
  })
  shiftSummary(String cashier, {double? opening, DateTime? now}) {
    final last = lastShift(cashier);
    final from = last?.to ?? DateTime(2000);
    final to = now ?? DateTime.now();
    bool inRange(DateTime d) => d.isAfter(from) && !d.isAfter(to);
    final open = opening ?? last?.counted ?? 0;
    final cashSales = money(
      sales
          .where((s) => s.cashier == cashier && inRange(s.date))
          .fold<double>(0, (a, s) => a + s.paid),
    );
    final collections = money(
      payments
          .where((p) => p.cashier == cashier && inRange(p.date))
          .fold<double>(0, (a, p) => a + p.amount),
    );
    final refunds = money(
      returns
          .where((r) => r.cashier == cashier && inRange(r.date))
          .fold<double>(0, (a, r) => a + r.cashRefund),
    );
    final exp = money(
      expenses
          .where((e) => e.cashier == cashier && inRange(e.date))
          .fold<double>(0, (a, e) => a + e.amount),
    );
    final sup = money(
      supplierPayments
          .where((p) => p.cashier == cashier && inRange(p.date))
          .fold<double>(0, (a, p) => a + p.amount),
    );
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

  Shift closeShift(
    String cashier, {
    required double opening,
    required double counted,
    String note = '',
    DateTime? now,
  }) {
    if (cashier.isEmpty) throw PosException('لازم تسجل دخول الأول');
    if (!opening.isFinite || opening < 0 || !counted.isFinite || counted < 0)
      throw PosException('ادخل مبالغ صحيحة');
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
    addLog(
      'قفل وردية',
      '$cashier: متوقع ${sh.expected}، فعلي ${sh.counted}، فرق ${sh.difference}',
    );
    return sh;
  }

  // ---------- المستخدمين ----------
  void saveUser(AppUser u) {
    if (u.username.trim().isEmpty) throw PosException('ادخل اسم المستخدم');
    if (users.any((x) => x.id != u.id && x.username == u.username))
      throw PosException('اسم المستخدم موجود بالفعل');
    final i = users.indexWhere((x) => x.id == u.id);
    if (i >= 0) {
      if (users[i].isManager && !u.isManager && _managers == 1)
        throw PosException('لازم يفضل مدير واحد على الأقل');
      users[i] = u;
    } else {
      if (users.isEmpty && !u.isManager)
        throw PosException('أول مستخدم لازم يكون مدير');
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
  double get totalProfit =>
      money(sales.fold<double>(0, (a, s) => a + s.profit));
  int get lowCount => products.where((p) => p.isLow).length;
  List<Product> get lowProducts => products.where((p) => p.isLow).toList();
  List<Product> get highProducts => products.where((p) => p.isHigh).toList();

  /// القطع والأمتار فقط (المنتجات بالكيلو ليها إجمالي وزن منفصل).
  double get totalQuantity => money(
    products
        .where((p) => !p.isBulk && !p.isKilo)
        .fold<double>(0, (a, p) => a + p.stock),
  );
  bool get hasBulk => products.any((p) => p.isBulk || p.isKilo);
  double get totalBulkKg => money(
    products
        .where((p) => p.isBulk || p.isKilo)
        .fold<double>(0, (a, p) => a + p.stock),
  );
  double get stockValue =>
      money(products.fold<double>(0, (a, p) => a + p.stock * p.buyPrice));

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// مرتجعات اليوم (بتاريخ تسجيل المرتجع، زي التقارير).
  double returnsOfDay(DateTime d) => money(
    returns
        .where((r) => _sameDay(r.date, d))
        .fold<double>(0, (a, r) => a + r.refund),
  );

  /// إجمالي مبيعات اليوم قبل خصم المرتجعات.
  double grossSalesOfDay(DateTime d) => money(
    sales
        .where((s) => _sameDay(s.date, d))
        .fold<double>(0, (a, s) => a + s.total),
  );

  /// المبيعات اليوم (الصافي) = إجمالي المبيعات - مرتجعات اليوم.
  double salesOfDay(DateTime d) => money(grossSalesOfDay(d) - returnsOfDay(d));

  /// صافي كمية اليوم = الكميات المباعة - الكميات المرتجعة.
  double qtyOfDay(DateTime d) {
    var q = 0.0;
    for (final s in sales.where((s) => _sameDay(s.date, d))) {
      for (final it in s.items) {
        q += it.quantity;
      }
    }
    for (final r in returns.where((r) => _sameDay(r.date, d))) {
      for (final it in r.items) {
        q -= it.quantity;
      }
    }
    return money(q);
  }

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
    'debtAdds': debtAdds.map((e) => e.toJson()).toList(),
    'suppliers': suppliers.map((e) => e.toJson()).toList(),
    'supplierPayments': supplierPayments.map((e) => e.toJson()).toList(),
    'supplierDebtAdds': supplierDebtAdds.map((e) => e.toJson()).toList(),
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
        ((j[k] as List?) ?? const [])
            .map((e) => f(e as Map<String, dynamic>))
            .toList();
    final data = PosData(
      products: list('products', Product.fromJson),
      sales: list('sales', Sale.fromJson),
      purchases: list('purchases', Purchase.fromJson),
      customers: list('customers', Customer.fromJson),
      users: list('users', AppUser.fromJson),
      settings: j['settings'] is Map<String, dynamic>
          ? AppSettings.fromJson(j['settings'] as Map<String, dynamic>)
          : AppSettings(),
      payments: list('payments', Payment.fromJson),
      debtAdds: list('debtAdds', DebtAdd.fromJson),
      suppliers: list('suppliers', Supplier.fromJson),
      supplierPayments: list('supplierPayments', SupplierPayment.fromJson),
      supplierDebtAdds: list('supplierDebtAdds', SupplierDebtAdd.fromJson),
      expenses: list('expenses', Expense.fromJson),
      returns: list('returns', SaleReturn.fromJson),
      shifts: list('shifts', Shift.fromJson),
      logs: list('logs', LogEntry.fromJson),
      nextId: (j['nextId'] as num?)?.toInt() ?? 1000,
      nextInvoice: (j['nextInvoice'] as num?)?.toInt() ?? 1001,
    );
    data.normalizeInvoiceNumbers();
    return data;
  }
}
