import 'dart:convert';

import 'models.dart';
import 'pos_data.dart';

/// وصف نوع بيانات بيتزامن مع Firestore (مجموعة تحت shops/{shopId}).
class SyncCollection {
  SyncCollection({
    required this.name,
    required this.entities,
    required this.idOf,
    required this.toJson,
    required this.upsert,
    required this.remove,
    required this.clear,
    this.managerOnly = false,
    this.managerRead = false,
    this.appendOnly = false,
    this.attributed = false,
  });

  final String name;
  final Iterable<Object> Function(PosData) entities;
  final int Function(Object) idOf;
  final Map<String, dynamic> Function(Object) toJson;
  final void Function(PosData, Map<String, dynamic>) upsert;
  final void Function(PosData, int) remove;
  final void Function(PosData) clear;

  /// المدير بس يكتبها ويقراها (موردين، مشتريات...).
  final bool managerOnly;

  /// الكل يكتب فيها لكن المدير بس يقراها (سجل النشاط والورديات): الموظف بيرفع ومبيسحبش.
  final bool managerRead;

  /// مبتتحذفش من السيرفر لما تتشال محلياً (سجل النشاط بيتقص لآخر 500).
  final bool appendOnly;

  /// بيتسجل معاها cashierUid (قواعد الحماية بتطلبه).
  final bool attributed;
}

void _put<T>(List<T> list, T e, int Function(T) idOf) {
  final id = idOf(e);
  final i = list.indexWhere((x) => idOf(x) == id);
  if (i >= 0) {
    list[i] = e;
  } else {
    list.insert(0, e);
  }
}

final List<SyncCollection> syncCollections = [
  SyncCollection(
    name: 'products',
    entities: (d) => d.products,
    idOf: (e) => (e as Product).id,
    toJson: (e) => (e as Product).toJson(),
    upsert: (d, j) => _put<Product>(d.products, Product.fromJson(j), (x) => x.id),
    remove: (d, id) => d.products.removeWhere((x) => x.id == id),
    clear: (d) => d.products.clear(),
  ),
  SyncCollection(
    name: 'customers',
    entities: (d) => d.customers,
    idOf: (e) => (e as Customer).id,
    toJson: (e) => (e as Customer).toJson(),
    upsert: (d, j) => _put<Customer>(d.customers, Customer.fromJson(j), (x) => x.id),
    remove: (d, id) => d.customers.removeWhere((x) => x.id == id),
    clear: (d) => d.customers.clear(),
  ),
  SyncCollection(
    name: 'sales',
    entities: (d) => d.sales,
    idOf: (e) => (e as Sale).number,
    toJson: (e) => (e as Sale).toJson(),
    upsert: (d, j) => _put<Sale>(d.sales, Sale.fromJson(j), (x) => x.number),
    remove: (d, id) => d.sales.removeWhere((x) => x.number == id),
    clear: (d) => d.sales.clear(),
    attributed: true,
  ),
  SyncCollection(
    name: 'payments',
    entities: (d) => d.payments,
    idOf: (e) => (e as Payment).id,
    toJson: (e) => (e as Payment).toJson(),
    upsert: (d, j) => _put<Payment>(d.payments, Payment.fromJson(j), (x) => x.id),
    remove: (d, id) => d.payments.removeWhere((x) => x.id == id),
    clear: (d) => d.payments.clear(),
    attributed: true,
  ),
  SyncCollection(
    name: 'debtAdds',
    entities: (d) => d.debtAdds,
    idOf: (e) => (e as DebtAdd).id,
    toJson: (e) => (e as DebtAdd).toJson(),
    upsert: (d, j) => _put<DebtAdd>(d.debtAdds, DebtAdd.fromJson(j), (x) => x.id),
    remove: (d, id) => d.debtAdds.removeWhere((x) => x.id == id),
    clear: (d) => d.debtAdds.clear(),
    attributed: true,
  ),
  SyncCollection(
    name: 'expenses',
    entities: (d) => d.expenses,
    idOf: (e) => (e as Expense).id,
    toJson: (e) => (e as Expense).toJson(),
    upsert: (d, j) => _put<Expense>(d.expenses, Expense.fromJson(j), (x) => x.id),
    remove: (d, id) => d.expenses.removeWhere((x) => x.id == id),
    clear: (d) => d.expenses.clear(),
    attributed: true,
  ),
  SyncCollection(
    name: 'returns',
    entities: (d) => d.returns,
    idOf: (e) => (e as SaleReturn).id,
    toJson: (e) => (e as SaleReturn).toJson(),
    upsert: (d, j) => _put<SaleReturn>(d.returns, SaleReturn.fromJson(j), (x) => x.id),
    remove: (d, id) => d.returns.removeWhere((x) => x.id == id),
    clear: (d) => d.returns.clear(),
    attributed: true,
  ),
  SyncCollection(
    name: 'shifts',
    entities: (d) => d.shifts,
    idOf: (e) => (e as Shift).id,
    toJson: (e) => (e as Shift).toJson(),
    upsert: (d, j) => _put<Shift>(d.shifts, Shift.fromJson(j), (x) => x.id),
    remove: (d, id) => d.shifts.removeWhere((x) => x.id == id),
    clear: (d) => d.shifts.clear(),
    attributed: true,
    managerRead: true,
    appendOnly: true,
  ),
  SyncCollection(
    name: 'logs',
    entities: (d) => d.logs,
    idOf: (e) => (e as LogEntry).id,
    toJson: (e) => (e as LogEntry).toJson(),
    upsert: (d, j) => _put<LogEntry>(d.logs, LogEntry.fromJson(j), (x) => x.id),
    remove: (d, id) => d.logs.removeWhere((x) => x.id == id),
    clear: (d) => d.logs.clear(),
    attributed: true,
    managerRead: true,
    appendOnly: true,
  ),
  SyncCollection(
    name: 'purchases',
    entities: (d) => d.purchases,
    idOf: (e) => (e as Purchase).id,
    toJson: (e) => (e as Purchase).toJson(),
    upsert: (d, j) => _put<Purchase>(d.purchases, Purchase.fromJson(j), (x) => x.id),
    remove: (d, id) => d.purchases.removeWhere((x) => x.id == id),
    clear: (d) => d.purchases.clear(),
    managerOnly: true,
  ),
  SyncCollection(
    name: 'suppliers',
    entities: (d) => d.suppliers,
    idOf: (e) => (e as Supplier).id,
    toJson: (e) => (e as Supplier).toJson(),
    upsert: (d, j) => _put<Supplier>(d.suppliers, Supplier.fromJson(j), (x) => x.id),
    remove: (d, id) => d.suppliers.removeWhere((x) => x.id == id),
    clear: (d) => d.suppliers.clear(),
    managerOnly: true,
  ),
  SyncCollection(
    name: 'supplierDebtAdds',
    entities: (d) => d.supplierDebtAdds,
    idOf: (e) => (e as SupplierDebtAdd).id,
    toJson: (e) => (e as SupplierDebtAdd).toJson(),
    upsert: (d, j) => _put<SupplierDebtAdd>(d.supplierDebtAdds, SupplierDebtAdd.fromJson(j), (x) => x.id),
    remove: (d, id) => d.supplierDebtAdds.removeWhere((x) => x.id == id),
    clear: (d) => d.supplierDebtAdds.clear(),
    managerOnly: true,
  ),
  SyncCollection(
    name: 'supplierPayments',
    entities: (d) => d.supplierPayments,
    idOf: (e) => (e as SupplierPayment).id,
    toJson: (e) => (e as SupplierPayment).toJson(),
    upsert: (d, j) => _put<SupplierPayment>(d.supplierPayments, SupplierPayment.fromJson(j), (x) => x.id),
    remove: (d, id) => d.supplierPayments.removeWhere((x) => x.id == id),
    clear: (d) => d.supplierPayments.clear(),
    managerOnly: true,
  ),
];

SyncCollection? syncCollectionByName(String name) {
  for (final c in syncCollections) {
    if (c.name == name) return c;
  }
  return null;
}

/// إعدادات المحل اللي بتتزامن (الوضع الليلي خاص بكل جهاز).
Map<String, dynamic> syncSettingsJson(AppSettings s) => {
      'storeName': s.storeName,
      'thanksText': s.thanksText,
      'storeAddress': s.storeAddress,
      'storePhone': s.storePhone,
      'companyLine': s.companyLine,
      'storeLogo': s.storeLogo,
      'alertsOn': s.alertsOn,
      'alertHour': s.alertHour,
      'archive': s.archive.map((e) => e.toJson()).toList(),
      'archiveCutoff': s.archiveCutoff,
    };

void applySyncSettings(AppSettings s, Map<String, dynamic> j) {
  s.storeName = j['storeName'] as String? ?? s.storeName;
  s.thanksText = j['thanksText'] as String? ?? s.thanksText;
  s.storeAddress = j['storeAddress'] as String? ?? s.storeAddress;
  s.storePhone = j['storePhone'] as String? ?? s.storePhone;
  s.companyLine = j['companyLine'] as String? ?? s.companyLine;
  s.storeLogo = j['storeLogo'] as String? ?? s.storeLogo;
  s.alertsOn = j['alertsOn'] as bool? ?? s.alertsOn;
  s.alertHour = ((j['alertHour'] as num?)?.toInt() ?? s.alertHour).clamp(0, 23);
  final arch = j['archive'];
  if (arch is List) {
    s.archive = [
      for (final e in arch)
        if (e is Map) MonthSummary.fromJson(e.cast<String, dynamic>()),
    ];
  }
  s.archiveCutoff = j['archiveCutoff'] as String? ?? s.archiveCutoff;
}

enum ChangeKind { create, update, delete }

class SyncChange {
  SyncChange(this.collection, this.id, this.kind, {this.json, this.prevJson});
  final SyncCollection collection;
  final int id;
  final ChangeKind kind;
  final Map<String, dynamic>? json;
  final Map<String, dynamic>? prevJson;

  String get path => '${collection.name}/$id';

  /// التغيير في المخزون (للأصناف بس): الفرق بين القيمة الجديدة والقديمة.
  double get stockDelta {
    if (collection.name != 'products') return 0;
    final a = (prevJson?['stock'] as num?)?.toDouble() ?? 0;
    final b = (json?['stock'] as num?)?.toDouble() ?? 0;
    return ((b - a) * 1000).round() / 1000;
  }
}

/// لقطة من آخر حالة معروفة للبيانات، بتقارن بيها بعد كل عملية علشان نعرف إيه اللي اتغيّر.
/// الكيانات ثابتة (immutable)، فالمقارنة بالمرجع سريعة، ولا بنحوّل لـ JSON غير اللي اتغيّر.
class SyncShadow {
  final Map<String, Map<int, Object>> _maps = {};

  /// نصوّر الحالة الحالية من غير ما نطلّع تغييرات.
  void snapshot(PosData d, {required bool isManager}) {
    _maps.clear();
    for (final c in syncCollections) {
      if (c.managerOnly && !isManager) continue;
      final m = <int, Object>{};
      for (final e in c.entities(d)) {
        m[c.idOf(e)] = e;
      }
      _maps[c.name] = m;
    }
  }

  /// بيرجّع التغييرات من آخر لقطة، وبيحدّث اللقطة.
  List<SyncChange> capture(PosData d, {required bool isManager}) {
    final out = <SyncChange>[];
    for (final c in syncCollections) {
      if (c.managerOnly && !isManager) continue;
      final old = _maps[c.name] ?? <int, Object>{};
      final next = <int, Object>{};
      for (final e in c.entities(d)) {
        final id = c.idOf(e);
        next[id] = e;
        final before = old[id];
        if (before == null) {
          out.add(SyncChange(c, id, ChangeKind.create, json: c.toJson(e)));
        } else if (!identical(before, e)) {
          final a = c.toJson(before);
          final b = c.toJson(e);
          if (jsonEncode(a) != jsonEncode(b)) {
            out.add(SyncChange(c, id, ChangeKind.update, json: b, prevJson: a));
          }
        }
      }
      if (!c.appendOnly) {
        for (final id in old.keys) {
          if (!next.containsKey(id)) out.add(SyncChange(c, id, ChangeKind.delete));
        }
      }
      _maps[c.name] = next;
    }
    return out;
  }
}
