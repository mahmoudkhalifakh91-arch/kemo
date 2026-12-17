/// منطق كشف الحساب (عملاء وموردين) - Dart صافي بدون أي اعتماد على Flutter.
import 'dart:typed_data';

import 'models.dart' show money;

/// حركة واحدة في الكشف.
class StatementEntry {
  const StatementEntry(
    this.date,
    this.title,
    this.detail, {
    this.plus = 0,
    this.minus = 0,
    this.saleNumber,
  });
  final DateTime date;
  final String title, detail;

  /// plus = بيزوّد المبلغ المستحق، minus = بينقصه.
  final double plus, minus;

  /// لو الحركة فاتورة بيع (أو مرتجع منها): رقم الفاتورة علشان تتفتح من الكشف.
  final int? saleNumber;
}

class StatementData {
  const StatementData(this.entries, this.balance);
  final List<StatementEntry> entries; // الأقدم أولاً
  final double balance;
}

/// حركة + الرصيد بعدها.
class StatementRow {
  const StatementRow(this.entry, this.balance);
  final StatementEntry entry;
  final double balance;
}

/// الكشف بعد تطبيق فلتر التاريخ.
class StatementView {
  const StatementView({
    required this.rows,
    required this.opening,
    required this.totalPlus,
    required this.totalMinus,
    required this.closing,
    required this.filtered,
  });

  final List<StatementRow> rows;

  /// الرصيد قبل أول يوم في الفترة (0 لو مفيش فلتر على تاريخ البداية).
  final double opening;
  final double totalPlus, totalMinus;

  /// الرصيد في نهاية الفترة.
  final double closing;

  /// true لو فيه فلتر تاريخ متطبّق.
  final bool filtered;
}

/// بيطبّق فلتر التاريخ. [from] و[to] أيام كاملة وشاملة الطرفين (من أول يوم لآخر يوم).
/// الحركات اللي قبل [from] بتتجمّع في «رصيد أول الفترة» علشان الرصيد الجاري يفضل صح.
StatementView applyPeriod(StatementData data, {DateTime? from, DateTime? to}) {
  final start = from == null ? null : DateTime(from.year, from.month, from.day);
  final end = to == null ? null : DateTime(to.year, to.month, to.day + 1); // حد أعلى غير شامل

  var opening = 0.0;
  final inRange = <StatementEntry>[];
  for (final e in data.entries) {
    if (start != null && e.date.isBefore(start)) {
      opening = money(opening + e.plus - e.minus);
      continue;
    }
    if (end != null && !e.date.isBefore(end)) continue;
    inRange.add(e);
  }

  var running = opening;
  var plus = 0.0, minus = 0.0;
  final rows = <StatementRow>[];
  for (final e in inRange) {
    running = money(running + e.plus - e.minus);
    plus = money(plus + e.plus);
    minus = money(minus + e.minus);
    rows.add(StatementRow(e, running));
  }

  return StatementView(
    rows: rows,
    opening: opening,
    totalPlus: plus,
    totalMinus: minus,
    closing: running,
    filtered: start != null || end != null,
  );
}

// ------------------------- تقسيم صفحات A4 -------------------------
// كل صف في A4 ارتفاعه ثابت، فعدد الصفوف في الصفحة معروف مقدماً (بهامش أمان).

/// صفوف الصفحة الأولى (فيها الهيدر وملخص الكشف).
const int a4FirstPageRows = 14;

/// صفوف باقي الصفحات (هيدر صغير بس).
const int a4NextPageRows = 18;

/// المساحة اللي بياخدها قسم الرصيد النهائي في آخر صفحة، بعدد صفوف.
const int a4FooterRows = 4;

/// عدد الصفوف في كل صفحة A4. دايماً فيه صفحة على الأقل (حتى لو الكشف فاضي).
List<int> a4PageSizes(int rowCount) {
  final sizes = <int>[];
  var left = rowCount;
  var first = true;
  while (true) {
    final cap = first ? a4FirstPageRows : a4NextPageRows;
    if (left + a4FooterRows <= cap) {
      sizes.add(left); // آخر صفحة: باقي الصفوف + الرصيد النهائي
      return sizes;
    }
    // لو الباقي داخل الصفحة بس مفيش مكان للرصيد النهائي، نسيب شوية صفوف للصفحة الجاية
    final take = left <= cap ? cap - a4FooterRows : cap;
    sizes.add(take);
    left -= take;
    first = false;
  }
}

/// كل اللي الطباعة محتاجاه (80mm أو A4) في كائن واحد.
class StatementDoc {
  const StatementDoc({
    required this.storeName,
    required this.thanksText,
    this.storeAddress = '',
    this.storePhone = '',
    required this.partyLabel,
    required this.partyName,
    required this.phone,
    required this.periodText,
    required this.printedAt,
    required this.balanceLabel,
    required this.plusLabel,
    required this.minusLabel,
    required this.view,
    this.logo,
  });

  final String storeName, thanksText;

  /// عنوان المحل ورقم التواصل (اختياريين، بيظهروا في آخر الكشف).
  final String storeAddress, storePhone;

  /// «العميل» أو «المورد».
  final String partyLabel, partyName, phone;
  final String periodText;
  final DateTime printedAt;

  /// مثال: «المستحق على العميل».
  final String balanceLabel;

  /// عناوين عمودي الزيادة والنقص (مثال: مدين / دائن).
  final String plusLabel, minusLabel;
  final StatementView view;
  final Uint8List? logo;

  bool get filtered => view.filtered;
  String get closingLabel => view.filtered ? 'الرصيد في نهاية الفترة' : balanceLabel;
}
