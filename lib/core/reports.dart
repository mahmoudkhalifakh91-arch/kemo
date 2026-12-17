/// حسابات التقارير حسب مدة زمنية (يومي / أسبوعي / شهري / مدة مخصصة).
import 'format.dart';
import 'models.dart';
import 'pos_data.dart';

/// مدة زمنية: [from] من أول اليوم (شامل) إلى [to] (غير شامل).
class DateRange {
  const DateRange(this.from, this.to);
  final DateTime from, to;

  factory DateRange.lastDays(int n, DateTime now) =>
      DateRange(DateTime(now.year, now.month, now.day - (n - 1)), DateTime(now.year, now.month, now.day + 1));
  factory DateRange.thisMonth(DateTime now) => DateRange(DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 1));
  factory DateRange.custom(DateTime a, DateTime b) {
    final s = a.isBefore(b) ? a : b, e = a.isBefore(b) ? b : a;
    return DateRange(DateTime(s.year, s.month, s.day), DateTime(e.year, e.month, e.day + 1));
  }

  bool contains(DateTime d) => !d.isBefore(from) && d.isBefore(to);
  int get days => (to.difference(from).inHours / 24).round();

  String get label {
    final last = to.subtract(const Duration(days: 1));
    String f(DateTime d) => arabicDigits('${d.day}/${d.month}/${d.year}');
    return days <= 1 ? f(from) : '${f(from)} - ${f(last)}';
  }
}

class Bucket {
  const Bucket(this.label, this.value);
  final String label;
  final double value;
}

/// بيجمّع القيم يومياً (لو المدة 45 يوم أو أقل) أو شهرياً.
List<Bucket> bucketize(DateRange r, Iterable<MapEntry<DateTime, double>> entries) {
  final daily = r.days <= 45;
  final map = <String, double>{};
  String key(DateTime d) => daily ? '${d.year}-${d.month}-${d.day}' : '${d.year}-${d.month}';
  for (final e in entries) {
    map[key(e.key)] = (map[key(e.key)] ?? 0) + e.value;
  }
  final out = <Bucket>[];
  if (daily) {
    for (var d = r.from; d.isBefore(r.to); d = DateTime(d.year, d.month, d.day + 1)) {
      out.add(Bucket('${dayName(d)} ${arabicDigits('${d.day}/${d.month}')}', money(map[key(d)] ?? 0)));
    }
  } else {
    for (var d = DateTime(r.from.year, r.from.month, 1); d.isBefore(r.to); d = DateTime(d.year, d.month + 1, 1)) {
      out.add(Bucket(arabicDigits('${d.month}/${d.year}'), money(map[key(d)] ?? 0)));
    }
  }
  return out;
}

/// كمية بالوحدة المناسبة للصنف (شكاير + كيلوهات للأسمنت مثلاً).
String qtyText(PosData d, int productId, double qty) {
  final p = d.product(productId);
  if (p == null) return num2(qty);
  return p.isBulk ? bagStockText(qty, p.bagWeightKg, withTotal: true, bag: p.bagName) : p.qtyText(qty, withTotal: true);
}

class ItemRow {
  ItemRow(this.productId, this.name);
  final int productId;
  final String name;
  double qty = 0, amount = 0, profit = 0;
}

class SalesReport {
  SalesReport({
    required this.invoices,
    required this.total,
    required this.profit,
    required this.discount,
    required this.returns,
    required this.expenses,
    required this.credit,
    required this.daily,
    required this.top,
    required this.expenseRows,
  });
  final int invoices;

  /// الإجمالي والربح بعد خصم المرتجعات.
  final double total, profit, discount, returns, expenses, credit;
  final List<Bucket> daily;
  final List<ItemRow> top;
  final List<MapEntry<String, double>> expenseRows;
  double get average => invoices == 0 ? 0 : money(total / invoices);
  double get netProfit => money(profit - expenses);
}

SalesReport salesReport(PosData d, DateRange r) {
  final sales = d.sales.where((s) => r.contains(s.date)).toList();
  final rets = d.returns.where((x) => r.contains(x.date)).toList();
  final rows = <int, ItemRow>{};
  for (final s in sales) {
    for (final it in s.items) {
      final row = rows.putIfAbsent(it.productId, () => ItemRow(it.productId, it.name));
      row.qty += it.stockUse;
      row.amount += it.lineTotal;
      row.profit += it.lineTotal - it.buyPrice * it.quantity;
    }
  }
  for (final x in rets) {
    for (final it in x.items) {
      final row = rows.putIfAbsent(it.productId, () => ItemRow(it.productId, it.name));
      row.qty -= it.stockUse;
      row.amount -= it.lineTotal;
      row.profit -= it.lineTotal - it.buyPrice * it.quantity;
    }
  }
  final top = rows.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
  final refund = money(rets.fold<double>(0, (a, x) => a + x.refund));
  final exps = d.expenses.where((e) => r.contains(e.date)).toList();
  final byCat = <String, double>{};
  for (final e in exps) {
    byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
  }
  final expenseRows = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return SalesReport(
    invoices: sales.length,
    total: money(sales.fold<double>(0, (a, s) => a + s.total) - refund),
    profit: money(sales.fold<double>(0, (a, s) => a + s.profit) - rets.fold<double>(0, (a, x) => a + x.profitLoss)),
    discount: money(sales.fold<double>(0, (a, s) => a + s.discount)),
    returns: refund,
    expenses: money(exps.fold<double>(0, (a, e) => a + e.amount)),
    credit: money(sales.fold<double>(0, (a, s) => a + s.due)),
    daily: bucketize(r, [
      ...sales.map((s) => MapEntry(s.date, s.total)),
      ...rets.map((x) => MapEntry(x.date, -x.refund)),
    ]),
    top: top,
    expenseRows: [for (final e in expenseRows) MapEntry(e.key, money(e.value))],
  );
}

class PurchasesReport {
  PurchasesReport(this.count, this.total, this.daily, this.byItem);
  final int count;
  final double total;
  final List<Bucket> daily;
  final List<ItemRow> byItem;
}

PurchasesReport purchasesReport(PosData d, DateRange r) {
  final list = d.purchases.where((p) => r.contains(p.date)).toList();
  final rows = <int, ItemRow>{};
  for (final p in list) {
    final row = rows.putIfAbsent(p.productId, () => ItemRow(p.productId, p.productName));
    row.qty += p.stockAdded;
    row.amount += p.total;
  }
  final byItem = rows.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
  return PurchasesReport(
    list.length,
    money(list.fold<double>(0, (a, p) => a + p.total)),
    bucketize(r, list.map((p) => MapEntry(p.date, p.total))),
    byItem,
  );
}

class ItemReport {
  ItemReport({
    required this.soldQty,
    required this.revenue,
    required this.profit,
    required this.invoices,
    required this.boughtQty,
    required this.boughtTotal,
    required this.dailySold,
  });
  final double soldQty, revenue, profit, boughtQty, boughtTotal;
  final int invoices;
  final List<Bucket> dailySold;
}

ItemReport itemReport(PosData d, int productId, DateRange r) {
  var qty = 0.0, rev = 0.0, prof = 0.0;
  var inv = 0;
  final entries = <MapEntry<DateTime, double>>[];
  for (final s in d.sales.where((s) => r.contains(s.date))) {
    var hit = false;
    for (final it in s.items.where((i) => i.productId == productId)) {
      hit = true;
      qty += it.stockUse;
      rev += it.lineTotal;
      prof += it.lineTotal - it.buyPrice * it.quantity;
      entries.add(MapEntry(s.date, it.stockUse));
    }
    if (hit) inv++;
  }
  for (final x in d.returns.where((x) => r.contains(x.date))) {
    for (final it in x.items.where((i) => i.productId == productId)) {
      qty -= it.stockUse;
      rev -= it.lineTotal;
      prof -= it.lineTotal - it.buyPrice * it.quantity;
      entries.add(MapEntry(x.date, -it.stockUse));
    }
  }
  var bq = 0.0, bt = 0.0;
  for (final p in d.purchases.where((p) => p.productId == productId && r.contains(p.date))) {
    bq += p.stockAdded;
    bt += p.total;
  }
  return ItemReport(
    soldQty: money(qty),
    revenue: money(rev),
    profit: money(prof),
    invoices: inv,
    boughtQty: money(bq),
    boughtTotal: money(bt),
    dailySold: bucketize(r, entries),
  );
}
