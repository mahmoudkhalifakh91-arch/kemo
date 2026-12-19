/// نماذج البيانات - Dart صافي بدون أي اعتماد على Flutter.
import 'format.dart';

const String roleManager = 'مدير';
const String roleEmployee = 'موظف';

/// طريقة بيع المنتج
const String modeUnit = 'unit'; // بالقطعة
const String modeMeter = 'meter'; // بالمتر (كمية عشرية)
const String modeKilo = 'kilo'; // بالكيلو (كمية عشرية، السعر لكل كيلو) للمسامير وأمثالها
const String modeBulk = 'bulk'; // بالشيكارة والكيلو (المخزون بالكيلو)

/// وحدة البند داخل السلة / الفاتورة
const String soldUnit = 'unit';
const String soldMeter = 'meter';
const String soldBag = 'bag';
const String soldKilo = 'kilo';

double money(num v) => (v * 100).round() / 100;
double _d(dynamic v) => (v as num? ?? 0).toDouble();
int _i(dynamic v) => (v as num? ?? 0).toInt();

class Product {
  final int id;
  final String name, category, barcode;

  /// صورة المنتج: فاضية، أو `asset:<اسم>` لصورة جاهزة، أو base64 لصورة مرفوعة.
  final String image;
  final String sellMode, unitLabel;

  /// بيانات قطع غيار كهرباء السيارات (كلها اختيارية):
  /// رقم القطعة (OEM)، الماركة، السيارات المتوافقة، المواصفات (12V / 90A / 1.4kW)،
  /// الحالة (أصلي / جديد / مستعمل)، مكان التخزين (رف)، ومدة الضمان بالأيام.
  final String partNo, brand, fitment, spec, condition, shelf;
  final int warrantyDays;

  /// للمنتج بالشيكارة والكيلو: [stock] و [minStock] بالكيلو،
  /// و [buyPrice] و [sellPrice] هما سعر الكيلو، و [bagPrice] سعر الشيكارة كاملة.
  final double stock, minStock, maxStock, buyPrice, sellPrice;
  final double bagWeightKg, bagPrice;

  const Product({
    required this.id,
    required this.name,
    this.category = '',
    this.barcode = '',
    this.image = '',
    this.sellMode = modeUnit,
    this.unitLabel = '',
    this.partNo = '',
    this.brand = '',
    this.fitment = '',
    this.spec = '',
    this.condition = '',
    this.shelf = '',
    this.warrantyDays = 0,
    this.stock = 0,
    this.minStock = 0,
    this.maxStock = 0, // 0 = بدون حد أقصى
    this.buyPrice = 0,
    this.sellPrice = 0,
    this.bagWeightKg = 0,
    this.bagPrice = 0,
  });

  bool get isBulk => sellMode == modeBulk;
  bool get isMeter => sellMode == modeMeter;
  bool get isKilo => sellMode == modeKilo;
  bool get isLow => stock <= minStock;
  bool get isHigh => maxStock > 0 && stock >= maxStock;

  /// سطر مختصر: الماركة • رقم القطعة • المواصفات.
  String get partLine => [
        if (brand.isNotEmpty) brand,
        if (partNo.isNotEmpty) partNo,
        if (spec.isNotEmpty) spec,
      ].join('  •  ');

  /// كل النصوص اللي البحث بيدور فيها.
  String get searchText => '$name $category $barcode $partNo $brand $fitment $spec $shelf'.toLowerCase();

  /// تكلفة الشيكارة كاملة.
  double get bagCost => money(buyPrice * bagWeightKg);
  double get bagProfit => money(bagPrice - buyPrice * bagWeightKg);

  String get unitName => isBulk
      ? 'كجم'
      : isMeter
          ? 'متر'
          : isKilo
              ? 'كجم'
              : (unitLabel.isEmpty ? 'قطعة' : unitLabel);

  String get stockText =>
      isBulk ? bagStockText(stock, bagWeightKg, withTotal: true) : '${num2(stock)} $unitName';

  /// نسخة مختصرة للكروت الضيقة.
  String get stockShort => isBulk ? bagStockText(stock, bagWeightKg) : '${num2(stock)} $unitName';

  /// اسم الوحدة اللي بيتباع بيها البند.
  String labelFor(String soldAs) {
    if (soldAs == soldBag) return 'شيكارة';
    if (soldAs == soldKilo) return 'كجم';
    if (soldAs == soldMeter) return 'متر';
    return unitName;
  }

  Product copyWith({double? stock, double? buyPrice}) => Product(
        id: id,
        name: name,
        category: category,
        barcode: barcode,
        image: image,
        sellMode: sellMode,
        unitLabel: unitLabel,
        partNo: partNo,
        brand: brand,
        fitment: fitment,
        spec: spec,
        condition: condition,
        shelf: shelf,
        warrantyDays: warrantyDays,
        minStock: minStock,
        maxStock: maxStock,
        sellPrice: sellPrice,
        bagWeightKg: bagWeightKg,
        bagPrice: bagPrice,
        stock: stock ?? this.stock,
        buyPrice: buyPrice ?? this.buyPrice,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'barcode': barcode,
        'image': image,
        'sellMode': sellMode,
        'unitLabel': unitLabel,
        'partNo': partNo,
        'brand': brand,
        'fitment': fitment,
        'spec': spec,
        'condition': condition,
        'shelf': shelf,
        'warrantyDays': warrantyDays,
        'stock': stock,
        'minStock': minStock,
        'maxStock': maxStock,
        'buyPrice': buyPrice,
        'sellPrice': sellPrice,
        'bagWeightKg': bagWeightKg,
        'bagPrice': bagPrice,
      };

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: _i(j['id']),
        name: j['name'] as String,
        category: j['category'] as String? ?? '',
        barcode: j['barcode'] as String? ?? '',
        image: j['image'] as String? ?? '',
        sellMode: j['sellMode'] as String? ?? modeUnit,
        unitLabel: j['unitLabel'] as String? ?? '',
        partNo: j['partNo'] as String? ?? '',
        brand: j['brand'] as String? ?? '',
        fitment: j['fitment'] as String? ?? '',
        spec: j['spec'] as String? ?? '',
        condition: j['condition'] as String? ?? '',
        shelf: j['shelf'] as String? ?? '',
        warrantyDays: _i(j['warrantyDays']),
        stock: _d(j['stock']),
        minStock: _d(j['minStock']),
        maxStock: _d(j['maxStock']),
        buyPrice: _d(j['buyPrice']),
        sellPrice: _d(j['sellPrice']),
        bagWeightKg: _d(j['bagWeightKg']),
        bagPrice: _d(j['bagPrice']),
      );
}

/// بند في السلة (مؤقت، مش بيتحفظ). نفس المنتج ممكن يظهر مرتين: شيكارة وكيلو.
class CartLine {
  CartLine({
    required this.id,
    required this.productId,
    required this.soldAs,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    this.bagWeightKg = 0,
    this.unitLabel = '',
    this.note = '',
    this.productName = '',
    this.partNo = '',
    this.warrantyDays = 0,
  });

  final int id, productId;
  final String soldAs, note, unitLabel;

  /// نسخة من بيانات الصنف وقت إضافته أو وقت فتح فاتورة قديمة للتعديل.
  /// بتخلي البند يظهر ويتعدل حتى لو الصنف اتحذف من المخزون بعد البيع.
  final String productName, partNo;
  final int warrantyDays;
  double quantity;

  /// سعر وتكلفة الوحدة المباعة (للشيكارة: سعر وتكلفة الشيكارة).
  final double unitPrice, unitCost, bagWeightKg;

  double get lineTotal => money(unitPrice * quantity);

  /// الكمية لازم تكون عدد صحيح (قطع وشكاير) مش كيلو أو متر.
  bool get isWhole => soldAs == soldUnit || soldAs == soldBag;

  bool quantityOk(double q) => !isWhole || q == q.roundToDouble();

  /// اللي هيتخصم من المخزن (بالكيلو لو شيكارة).
  double get stockUse => soldAs == soldBag ? quantity * bagWeightKg : quantity;

  String displayName(Product? p) => productName.isNotEmpty ? productName : (p?.name ?? 'صنف محذوف');

  String displayLabel(Product? p) {
    if (unitLabel.isNotEmpty) return unitLabel;
    if (p != null) return p.labelFor(soldAs);
    return switch (soldAs) {
      soldBag => 'شيكارة',
      soldKilo => 'كجم',
      soldMeter => 'متر',
      _ => 'قطعة',
    };
  }

  CartLine copy({int? id, double? quantity}) => CartLine(
        id: id ?? this.id,
        productId: productId,
        soldAs: soldAs,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice,
        unitCost: unitCost,
        bagWeightKg: bagWeightKg,
        unitLabel: unitLabel,
        note: note,
        productName: productName,
        partNo: partNo,
        warrantyDays: warrantyDays,
      );
}

class SaleItem {
  final int productId;
  final String name, soldAs, unitLabel, note;
  final double quantity, sellPrice, buyPrice, bagWeightKg;

  /// نسخة وقت البيع من رقم القطعة ومدة الضمان (بتتطبع على الفاتورة).
  final String partNo;
  final int warrantyDays;
  const SaleItem({
    required this.productId,
    required this.name,
    required this.quantity,
    required this.sellPrice,
    required this.buyPrice,
    this.soldAs = soldUnit,
    this.unitLabel = '',
    this.bagWeightKg = 0,
    this.note = '',
    this.partNo = '',
    this.warrantyDays = 0,
  });

  double get lineTotal => money(sellPrice * quantity);
  double get stockUse => soldAs == soldBag ? quantity * bagWeightKg : quantity;

  SaleItem withQuantity(double q) => SaleItem(
        productId: productId,
        name: name,
        quantity: q,
        sellPrice: sellPrice,
        buyPrice: buyPrice,
        soldAs: soldAs,
        unitLabel: unitLabel,
        bagWeightKg: bagWeightKg,
        note: note,
        partNo: partNo,
        warrantyDays: warrantyDays,
      );

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'quantity': quantity,
        'sellPrice': sellPrice,
        'buyPrice': buyPrice,
        'soldAs': soldAs,
        'unitLabel': unitLabel,
        'bagWeightKg': bagWeightKg,
        'note': note,
        'partNo': partNo,
        'warrantyDays': warrantyDays,
      };

  factory SaleItem.fromJson(Map<String, dynamic> j) => SaleItem(
        productId: _i(j['productId']),
        name: j['name'] as String,
        quantity: _d(j['quantity']),
        sellPrice: _d(j['sellPrice']),
        buyPrice: _d(j['buyPrice']),
        soldAs: j['soldAs'] as String? ?? soldUnit,
        unitLabel: j['unitLabel'] as String? ?? '',
        bagWeightKg: _d(j['bagWeightKg']),
        note: j['note'] as String? ?? '',
        partNo: j['partNo'] as String? ?? '',
        warrantyDays: _i(j['warrantyDays']),
      );
}

class Sale {
  final int number;
  final DateTime date;
  final List<SaleItem> items;
  final double discount;
  final int? customerId;
  final String customerName, customerPhone, cashier;

  /// null = اتدفعت بالكامل. لو أقل من الإجمالي يبقى الباقي دين على العميل.
  final double? paidAmount;

  /// المدير فتح تعديل الفاتورة دي للموظفين. بيتقفل لوحده بعد أول حفظ للتعديل.
  final bool editOpen;

  /// فايض المدفوع اللي اتحصّل تلقائي من دين سابق على نفس العميل (غير فاتورة النهارده).
  /// بيتخصم من مديونية العميل، ومالوش علاقة بـ [due] أو [paid] بتوع الفاتورة دي.
  final double oldDebtCollected;

  /// طريقة الدفع للمدفوع (نقدي / فيزا / تحويل / محفظة) وملاحظة الفاتورة.
  final String paymentMethod, note;

  const Sale({
    required this.number,
    required this.date,
    required this.items,
    this.discount = 0,
    this.customerId,
    this.customerName = '',
    this.customerPhone = '',
    this.cashier = '',
    this.paidAmount,
    this.editOpen = false,
    this.oldDebtCollected = 0,
    this.paymentMethod = '',
    this.note = '',
  });

  Sale withEditOpen(bool open) => Sale(
        number: number,
        date: date,
        items: items,
        discount: discount,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        cashier: cashier,
        paidAmount: paidAmount,
        editOpen: open,
        oldDebtCollected: oldDebtCollected,
        paymentMethod: paymentMethod,
        note: note,
      );

  double get subtotal => money(items.fold<double>(0, (s, i) => s + i.lineTotal));
  double get total => money(subtotal - discount);
  double get paid => paidAmount ?? total;
  double get due => money(total - paid) < 0 ? 0 : money(total - paid);
  bool get isCredit => due > 0.004;
  double get profit => money(
        total - items.fold<double>(0, (s, i) => s + i.buyPrice * i.quantity),
      );

  Map<String, dynamic> toJson() => {
        'number': number,
        'date': date.toIso8601String(),
        'items': items.map((e) => e.toJson()).toList(),
        'discount': discount,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'cashier': cashier,
        'paidAmount': paidAmount,
        'editOpen': editOpen,
        'oldDebtCollected': oldDebtCollected,
        'paymentMethod': paymentMethod,
        'note': note,
      };

  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
        number: _i(j['number']),
        date: DateTime.parse(j['date'] as String),
        items: (j['items'] as List).map((e) => SaleItem.fromJson(e as Map<String, dynamic>)).toList(),
        discount: _d(j['discount']),
        customerId: (j['customerId'] as num?)?.toInt(),
        customerName: j['customerName'] as String? ?? '',
        customerPhone: j['customerPhone'] as String? ?? '',
        cashier: j['cashier'] as String? ?? '',
        paidAmount: (j['paidAmount'] as num?)?.toDouble(),
        editOpen: j['editOpen'] == true,
        oldDebtCollected: _d(j['oldDebtCollected']),
        paymentMethod: j['paymentMethod'] as String? ?? '',
        note: j['note'] as String? ?? '',
      );
}

class Purchase {
  final int id, productId;
  final double quantity;
  final String productName, unit, unitLabel;

  /// سعر الوحدة المشتراة (للشيكارة: سعر الشيكارة).
  final double price, bagWeightKg;
  final DateTime date;
  final int? supplierId;

  /// null = اتدفع بالكامل للمورد.
  final double? paidAmount;

  /// فايض المدفوع اللي اتسدّد تلقائي من دين سابق للمورد ده (غير مشتريات النهارده).
  /// بيتخصم من المستحق للمورد، ومالوش علاقة بـ [due] أو [paid] بتوع العملية دي.
  final double oldDebtPaid;
  const Purchase({
    required this.id,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.price,
    required this.date,
    this.unit = soldUnit,
    this.unitLabel = '',
    this.bagWeightKg = 0,
    this.supplierId,
    this.paidAmount,
    this.oldDebtPaid = 0,
  });
  double get total => money(price * quantity);
  double get paid => paidAmount ?? total;
  double get due => money(total - paid) < 0 ? 0 : money(total - paid);

  /// اللي اتضاف للمخزن فعلاً.
  double get stockAdded => unit == soldBag ? quantity * bagWeightKg : quantity;

  Map<String, dynamic> toJson() => {
        'id': id,
        'productId': productId,
        'productName': productName,
        'quantity': quantity,
        'price': price,
        'date': date.toIso8601String(),
        'unit': unit,
        'unitLabel': unitLabel,
        'bagWeightKg': bagWeightKg,
        'supplierId': supplierId,
        'paidAmount': paidAmount,
        'oldDebtPaid': oldDebtPaid,
      };

  factory Purchase.fromJson(Map<String, dynamic> j) => Purchase(
        id: _i(j['id']),
        productId: _i(j['productId']),
        productName: j['productName'] as String,
        quantity: _d(j['quantity']),
        price: _d(j['price']),
        date: DateTime.parse(j['date'] as String),
        unit: j['unit'] as String? ?? soldUnit,
        unitLabel: j['unitLabel'] as String? ?? '',
        bagWeightKg: _d(j['bagWeightKg']),
        supplierId: (j['supplierId'] as num?)?.toInt(),
        paidAmount: (j['paidAmount'] as num?)?.toDouble(),
        oldDebtPaid: _d(j['oldDebtPaid']),
      );
}

class Customer {
  final int id;
  final String name, phone;

  /// رقم صفحة العميل في الدفتر الورقي (اختياري).
  final String page;

  /// أقصى دين مسموح للعميل (0 = من غير حد). البيع بالأجل اللي يعدّيه بيترفض.
  final double creditLimit;

  /// رصيد سابق على العميل (مديونية قبل استخدام البرنامج، أو مرحّل من فواتير اتأرشفت).
  final double openingBalance;
  const Customer({
    required this.id,
    required this.name,
    this.phone = '',
    this.page = '',
    this.creditLimit = 0,
    this.openingBalance = 0,
  });
  Customer withOpening(double v) =>
      Customer(id: id, name: name, phone: phone, page: page, creditLimit: creditLimit, openingBalance: v);
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'page': page,
        'creditLimit': creditLimit,
        'openingBalance': openingBalance,
      };
  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: _i(j['id']),
        name: j['name'] as String,
        phone: j['phone'] as String? ?? '',
        page: j['page'] as String? ?? '',
        creditLimit: _d(j['creditLimit']),
        openingBalance: _d(j['openingBalance']),
      );
}

class AppUser {
  final int id;
  final String username, role, salt, hash;
  const AppUser({
    required this.id,
    required this.username,
    required this.role,
    required this.salt,
    required this.hash,
  });
  bool get isManager => role == roleManager;
  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'role': role,
        'salt': salt,
        'hash': hash,
      };
  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: _i(j['id']),
        username: j['username'] as String,
        role: j['role'] as String,
        salt: j['salt'] as String,
        hash: j['hash'] as String,
      );
}

class AppSettings {
  bool darkMode;
  String storeName, thanksText, storeLogo; // storeLogo: base64

  /// عنوان المحل ورقم التواصل (بيظهروا في آخر الفاتورة والكشف لو مكتوبين).
  String storeAddress, storePhone;

  /// سطر اختياري بيظهر فوق اسم المحل في الفاتورة (اسم الشركة الأم مثلاً).
  String companyLine;

  /// تنبيهات المخزون: تشغيل/إيقاف، وساعة التنبيه اليومي للحد الأدنى (0-23).
  bool alertsOn;
  int alertHour;

  /// الأرشفة التلقائية: ملخصات الشهور اللي اتأرشفت، وآخر تاريخ قطع اتنفّذ (yyyy-MM-dd أو فاضي).
  List<MonthSummary> archive;
  String archiveCutoff;
  AppSettings({
    this.darkMode = false,
    this.storeName = 'HAZEM&KAREEM',
    this.thanksText = 'شكراً لتعاملكم معنا',
    this.storeAddress = '',
    this.storePhone = '',
    this.companyLine = '',
    this.storeLogo = '',
    this.alertsOn = true,
    this.alertHour = 8,
    List<MonthSummary>? archive,
    this.archiveCutoff = '',
  }) : archive = archive ?? [];
  Map<String, dynamic> toJson() => {
        'darkMode': darkMode,
        'storeName': storeName,
        'thanksText': thanksText,
        'storeAddress': storeAddress,
        'storePhone': storePhone,
        'companyLine': companyLine,
        'storeLogo': storeLogo,
        'alertsOn': alertsOn,
        'alertHour': alertHour,
        'archive': archive.map((e) => e.toJson()).toList(),
        'archiveCutoff': archiveCutoff,
      };
  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        darkMode: j['darkMode'] as bool? ?? false,
        storeName: j['storeName'] as String? ?? 'HAZEM&KAREEM',
        thanksText: j['thanksText'] as String? ?? 'شكراً لتعاملكم معنا',
        storeAddress: j['storeAddress'] as String? ?? '',
        storePhone: j['storePhone'] as String? ?? '',
        companyLine: j['companyLine'] as String? ?? '',
        storeLogo: j['storeLogo'] as String? ?? '',
        alertsOn: j['alertsOn'] as bool? ?? true,
        alertHour: ((j['alertHour'] as num?)?.toInt() ?? 8).clamp(0, 23),
        archive: [
          for (final e in (j['archive'] as List? ?? const []))
            MonthSummary.fromJson((e as Map).cast<String, dynamic>()),
        ],
        archiveCutoff: j['archiveCutoff'] as String? ?? '',
      );
}

/// تحصيل دفعة من عميل (بتقلل المديونية).
class Payment {
  final int id, customerId;
  final double amount;
  final DateTime date;
  final String note, cashier;
  const Payment({
    required this.id,
    required this.customerId,
    required this.amount,
    required this.date,
    this.note = '',
    this.cashier = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
        'cashier': cashier,
      };
  factory Payment.fromJson(Map<String, dynamic> j) => Payment(
        id: _i(j['id']),
        customerId: _i(j['customerId']),
        amount: _d(j['amount']),
        date: DateTime.parse(j['date'] as String),
        note: j['note'] as String? ?? '',
        cashier: j['cashier'] as String? ?? '',
      );
}

/// دين مضاف يدويًا على عميل (فاتورة اتنسي أجلها أو مبلغ مستحق من غير فاتورة). بيزوّد المديونية.
class DebtAdd {
  final int id, customerId;
  final double amount;
  final DateTime date;
  final String note, cashier;
  const DebtAdd({
    required this.id,
    required this.customerId,
    required this.amount,
    required this.date,
    this.note = '',
    this.cashier = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
        'cashier': cashier,
      };
  factory DebtAdd.fromJson(Map<String, dynamic> j) => DebtAdd(
        id: _i(j['id']),
        customerId: _i(j['customerId']),
        amount: _d(j['amount']),
        date: DateTime.parse(j['date'] as String),
        note: j['note'] as String? ?? '',
        cashier: j['cashier'] as String? ?? '',
      );
}

/// دين مضاف يدويًا للمورد (مشتريات اتنسي أجلها أو مبلغ مستحق للمورد من غير فاتورة مشتريات).
class SupplierDebtAdd {
  final int id, supplierId;
  final double amount;
  final DateTime date;
  final String note, cashier;
  const SupplierDebtAdd({
    required this.id,
    required this.supplierId,
    required this.amount,
    required this.date,
    this.note = '',
    this.cashier = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'supplierId': supplierId,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
        'cashier': cashier,
      };
  factory SupplierDebtAdd.fromJson(Map<String, dynamic> j) => SupplierDebtAdd(
        id: _i(j['id']),
        supplierId: _i(j['supplierId']),
        amount: _d(j['amount']),
        date: DateTime.parse(j['date'] as String),
        note: j['note'] as String? ?? '',
        cashier: j['cashier'] as String? ?? '',
      );
}

class Supplier {
  final int id;
  final String name, phone;

  /// رصيد مرحّل من مشتريات اتأرشفت (بيتحسب تلقائي وقت الأرشفة).
  final double openingBalance;
  const Supplier({required this.id, required this.name, this.phone = '', this.openingBalance = 0});
  Supplier withOpening(double v) => Supplier(id: id, name: name, phone: phone, openingBalance: v);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'phone': phone, 'openingBalance': openingBalance};
  factory Supplier.fromJson(Map<String, dynamic> j) => Supplier(
        id: _i(j['id']),
        name: j['name'] as String,
        phone: j['phone'] as String? ?? '',
        openingBalance: _d(j['openingBalance']),
      );
}

/// ملخص شهر اتأرشفت فواتيره: الإجماليات بس، من غير أي فاتورة.
/// [sales] صافي المبيعات بعد المرتجعات، و[profit] ربح المبيعات قبل المصروفات (زي شاشة التقارير).
class MonthSummary {
  final String month; // yyyy-MM
  final double sales, purchases, profit;
  final int invoices;
  const MonthSummary({
    required this.month,
    this.sales = 0,
    this.purchases = 0,
    this.profit = 0,
    this.invoices = 0,
  });

  int get year => int.tryParse(month.split('-').first) ?? 0;
  int get monthNo => int.tryParse(month.split('-').last) ?? 0;

  MonthSummary plus(MonthSummary o) => MonthSummary(
        month: month,
        sales: money(sales + o.sales),
        purchases: money(purchases + o.purchases),
        profit: money(profit + o.profit),
        invoices: invoices + o.invoices,
      );

  Map<String, dynamic> toJson() => {
        'month': month,
        'sales': sales,
        'purchases': purchases,
        'profit': profit,
        'invoices': invoices,
      };
  factory MonthSummary.fromJson(Map<String, dynamic> j) => MonthSummary(
        month: j['month'] as String? ?? '',
        sales: _d(j['sales']),
        purchases: _d(j['purchases']),
        profit: _d(j['profit']),
        invoices: _i(j['invoices']),
      );
}

/// دفعة للمورد (بتقلل اللي عليك له).
class SupplierPayment {
  final int id, supplierId;
  final double amount;
  final DateTime date;
  final String note, cashier;
  const SupplierPayment({
    required this.id,
    required this.supplierId,
    required this.amount,
    required this.date,
    this.note = '',
    this.cashier = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'supplierId': supplierId,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
        'cashier': cashier,
      };
  factory SupplierPayment.fromJson(Map<String, dynamic> j) => SupplierPayment(
        id: _i(j['id']),
        supplierId: _i(j['supplierId']),
        amount: _d(j['amount']),
        date: DateTime.parse(j['date'] as String),
        note: j['note'] as String? ?? '',
        cashier: j['cashier'] as String? ?? '',
      );
}

class Expense {
  final int id;
  final DateTime date;
  final String category, note, cashier;
  final double amount;
  const Expense({
    required this.id,
    required this.date,
    required this.category,
    required this.amount,
    this.note = '',
    this.cashier = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'amount': amount,
        'note': note,
        'cashier': cashier,
      };
  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
        id: _i(j['id']),
        date: DateTime.parse(j['date'] as String),
        category: j['category'] as String? ?? '',
        amount: _d(j['amount']),
        note: j['note'] as String? ?? '',
        cashier: j['cashier'] as String? ?? '',
      );
}

/// مرتجع من فاتورة. أسعار البنود هنا هي السعر الفعلي بعد توزيع الخصم، فمجموعها = المبلغ المرتجع.
class SaleReturn {
  final int id, saleNumber;
  final int? customerId;
  final DateTime date;
  final List<SaleItem> items;

  /// رقم البند في الفاتورة الأصلية لكل بند مرتجع (بنفس ترتيب [items]).
  final List<int> indexes;

  /// المبلغ المرتجع، والجزء اللي نزل من دين الفاتورة، والربح اللي اتخصم.
  final double refund, creditReduction, profitLoss;
  final String cashier, note;
  const SaleReturn({
    required this.id,
    required this.saleNumber,
    required this.date,
    required this.items,
    required this.indexes,
    required this.refund,
    this.customerId,
    this.creditReduction = 0,
    this.profitLoss = 0,
    this.cashier = '',
    this.note = '',
  });

  /// اللي رجع كاش للعميل.
  double get cashRefund => money(refund - creditReduction);

  Map<String, dynamic> toJson() => {
        'id': id,
        'saleNumber': saleNumber,
        'customerId': customerId,
        'date': date.toIso8601String(),
        'items': items.map((e) => e.toJson()).toList(),
        'indexes': indexes,
        'refund': refund,
        'creditReduction': creditReduction,
        'profitLoss': profitLoss,
        'cashier': cashier,
        'note': note,
      };
  factory SaleReturn.fromJson(Map<String, dynamic> j) => SaleReturn(
        id: _i(j['id']),
        saleNumber: _i(j['saleNumber']),
        customerId: (j['customerId'] as num?)?.toInt(),
        date: DateTime.parse(j['date'] as String),
        items: (j['items'] as List).map((e) => SaleItem.fromJson(e as Map<String, dynamic>)).toList(),
        indexes: (j['indexes'] as List).map((e) => (e as num).toInt()).toList(),
        refund: _d(j['refund']),
        creditReduction: _d(j['creditReduction']),
        profitLoss: _d(j['profitLoss']),
        cashier: j['cashier'] as String? ?? '',
        note: j['note'] as String? ?? '',
      );
}

/// قفل وردية / يوم لكاشير معيّن.
class Shift {
  final int id;
  final String cashier, note;
  final DateTime from, to;
  final double opening, cashSales, collections, refunds, expenses, supplierPaid, expected, counted;
  const Shift({
    required this.id,
    required this.cashier,
    required this.from,
    required this.to,
    required this.opening,
    required this.cashSales,
    required this.collections,
    required this.refunds,
    required this.expenses,
    required this.supplierPaid,
    required this.expected,
    required this.counted,
    this.note = '',
  });
  double get difference => money(counted - expected);
  Map<String, dynamic> toJson() => {
        'id': id,
        'cashier': cashier,
        'note': note,
        'from': from.toIso8601String(),
        'to': to.toIso8601String(),
        'opening': opening,
        'cashSales': cashSales,
        'collections': collections,
        'refunds': refunds,
        'expenses': expenses,
        'supplierPaid': supplierPaid,
        'expected': expected,
        'counted': counted,
      };
  factory Shift.fromJson(Map<String, dynamic> j) => Shift(
        id: _i(j['id']),
        cashier: j['cashier'] as String? ?? '',
        note: j['note'] as String? ?? '',
        from: DateTime.parse(j['from'] as String),
        to: DateTime.parse(j['to'] as String),
        opening: _d(j['opening']),
        cashSales: _d(j['cashSales']),
        collections: _d(j['collections']),
        refunds: _d(j['refunds']),
        expenses: _d(j['expenses']),
        supplierPaid: _d(j['supplierPaid']),
        expected: _d(j['expected']),
        counted: _d(j['counted']),
      );
}

/// سجل النشاط: مين عمل إيه ومتى.
class LogEntry {
  final int id;
  final DateTime date;

  /// اسم منفّذ العملية وقت ما اتعملت، و[uid] بتاع حسابه.
  ///
  /// الـ uid هو المرجع الثابت: لو الاسم المحفوظ في سجل قديم كان غلط أو اتغيّر،
  /// شاشة السجل تقدر تجيب اسم صاحب الـ uid الحقيقي من قائمة مستخدمين المحل.
  final String user, userUid, actorRole, action, details;
  const LogEntry({
    required this.id,
    required this.date,
    required this.user,
    this.userUid = '',
    this.actorRole = '',
    required this.action,
    this.details = '',
  });

  String displayUser(Map<String, String> usernamesByUid) =>
      usernamesByUid[userUid] ?? user;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'user': user,
        if (userUid.isNotEmpty) 'userUid': userUid,
        if (actorRole.isNotEmpty) 'actorRole': actorRole,
        'action': action,
        'details': details,
      };
  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        id: _i(j['id']),
        date: DateTime.parse(j['date'] as String),
        user: j['user'] as String? ?? '',
        userUid: j['userUid'] as String? ?? j['cashierUid'] as String? ?? '',
        actorRole: j['actorRole'] as String? ?? '',
        action: j['action'] as String? ?? '',
        details: j['details'] as String? ?? '',
      );
}
