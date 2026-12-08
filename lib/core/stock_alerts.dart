/// تحليل تنبيهات المخزون: الأصناف عند الحد الأدنى أو الأقصى، واقتراح كمية الشراء حسب حركة البيع.
import 'models.dart';
import 'pos_data.dart';
import 'reports.dart';

/// بنفترض إن المطلوب يغطي كام يوم بيع لما تشتري.
const double reorderCoverDays = 14;

class ReorderAdvice {
  ReorderAdvice({
    required this.product,
    required this.windowDays,
    required this.soldQty,
    required this.invoices,
    required this.boughtQty,
    required this.dailyAvg,
    required this.daysLeft,
    required this.target,
    required this.suggested,
    required this.cappedByMax,
  });

  final Product product;

  /// عدد الأيام اللي اتحسب عليها التحليل (أقل من المدة المطلوبة لو حركة المحل لسه جديدة).
  final int windowDays;

  /// المباع (صافي بعد المرتجعات) وعدد الفواتير والمشتريات في المدة، بوحدة المخزون (كجم للشيكارة).
  final double soldQty, boughtQty;
  final int invoices;

  /// متوسط البيع في اليوم بوحدة المخزون.
  final double dailyAvg;

  /// المخزون الحالي هيكفي كام يوم على نفس المعدل (null = مفيش مبيعات).
  final double? daysLeft;

  /// المخزون المستهدف بعد الشراء والكمية المقترحة (بوحدة المخزون، 0 = مفيش داعي للشراء).
  final double target, suggested;

  /// الكمية اتقلّلت علشان ما تعدّيش الحد الأقصى.
  final bool cappedByMax;

  bool get hasSales => soldQty > 0;
}

ReorderAdvice reorderAdvice(
  PosData d,
  Product p, {
  int days = 30,
  DateTime? now,
  double coverDays = reorderCoverDays,
}) {
  final t = now ?? DateTime.now();
  final range = DateRange.lastDays(days, t);

  // لو المحل بدأ يبيع من أيام قليلة، منقسمش على مدة أطول من عمره.
  var eff = days;
  if (d.sales.isNotEmpty) {
    final first = d.sales.map((s) => s.date).reduce((a, b) => a.isBefore(b) ? a : b);
    final since = DateTime(t.year, t.month, t.day).difference(DateTime(first.year, first.month, first.day)).inDays + 1;
    if (since < eff) eff = since < 1 ? 1 : since;
  }

  final r = itemReport(d, p.id, range);
  final sold = r.soldQty > 0 ? r.soldQty : 0.0;
  final avg = sold / eff;
  final daysLeft = avg > 0 ? p.stock / avg : null;

  final w = p.bagWeightKg > 0 ? p.bagWeightKg : 50.0;
  double up(double v) {
    if (v <= 0) return 0;
    return p.isBulk ? (v / w).ceil() * w : v.ceilToDouble();
  }

  double down(double v) {
    if (v <= 0) return 0;
    return p.isBulk ? (v / w).floor() * w : v.floorToDouble();
  }

  // المستهدف: يغطي مدة التغطية + الحد الأدنى كاحتياطي. لو مفيش مبيعات، يرجع للحد الأدنى × 2.
  final target = avg > 0 ? avg * coverDays + p.minStock : (p.minStock > 0 ? p.minStock * 2 : 0.0);
  var suggested = up(target - p.stock);
  var capped = false;
  if (p.maxStock > 0 && p.stock + suggested > p.maxStock + 0.0001) {
    suggested = down(p.maxStock - p.stock);
    capped = true;
  }

  return ReorderAdvice(
    product: p,
    windowDays: eff,
    soldQty: sold,
    invoices: r.invoices,
    boughtQty: r.boughtQty,
    dailyAvg: avg,
    daysLeft: daysLeft,
    target: target,
    suggested: suggested,
    cappedByMax: capped,
  );
}

/// الأصناف عند الحد الأدنى (الأقل مخزوناً أولاً) أو عند الحد الأقصى.
List<ReorderAdvice> lowStockAdvice(PosData d, {int days = 30, DateTime? now}) {
  final list = [for (final p in d.products) if (p.isLow) reorderAdvice(d, p, days: days, now: now)];
  list.sort((a, b) {
    final x = a.daysLeft ?? double.infinity, y = b.daysLeft ?? double.infinity;
    return x.compareTo(y);
  });
  return list;
}

List<ReorderAdvice> highStockAdvice(PosData d, {int days = 30, DateTime? now}) =>
    [for (final p in d.products) if (p.isHigh) reorderAdvice(d, p, days: days, now: now)];
