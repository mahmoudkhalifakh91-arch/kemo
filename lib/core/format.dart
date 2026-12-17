String num2(num v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
String egp(num v) => '${num2(v)} ج.م';

/// المخزون بالكيلو مكتوب كعبوات + فرط. مثال: "24 شيكارة + 35 كجم" أو "12 علبة + 0.1 كجم".
/// [bag] اسم العبوة (شيكارة للفحم، علبة للمعسل...).
String bagStockText(double kg, double bagWeight, {bool withTotal = false, String bag = 'شيكارة'}) {
  final double w = bagWeight > 0 ? bagWeight : 50.0;
  final double s = kg < 0 ? 0.0 : (kg * 1000).round() / 1000;
  final int bags = (s / w + 0.000001).floor();
  final double loose = ((s - bags * w) * 1000).round() / 1000;
  final total = withTotal ? ' (${num2(s)} كجم)' : '';
  if (bags > 0 && loose > 0.0005) return '$bags $bag + ${num2(loose)} كجم$total';
  if (bags > 0) return '$bags $bag$total';
  return '${num2(loose)} كجم فرط';
}

/// جمع أسماء العبوات الشائعة (للعرض بس). أي اسم تاني بيرجع زي ما هو.
String pluralOf(String name) {
  const plurals = {
    'شيكارة': 'شكائر',
    'كرتونة': 'كراتين',
    'علبة': 'علب',
    'كيس': 'أكياس',
    'باكو': 'باكوهات',
    'قاروصة': 'قراريص',
  };
  return plurals[name.trim()] ?? name;
}

String arabicDigits(String s) => s.replaceAllMapped(
      RegExp(r'[0-9]'),
      (m) => String.fromCharCode(0x0660 + int.parse(m[0]!)),
    );

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${arabicDigits('$h:${two(d.minute)}:${two(d.second)}')} ${d.hour < 12 ? 'ص' : 'م'}';
}

/// نفس شكل toLocaleString('ar-EG') في النسخة القديمة.
String arDateTime(DateTime d) => '${arabicDigits('${d.day}‏/${d.month}‏/${d.year}')}، ${_time(d)}';

const _days = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];
const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String dayName(DateTime d) => _days[d.weekday - 1];
String arClock(DateTime d) =>
    '${dayName(d)}، ${arabicDigits('${d.day}')} ${_months[d.month - 1]} ${arabicDigits('${d.year}')} - ${_time(d)}';

/// يقبل الأرقام العربية والإنجليزية. يرجع null لو النص مش رقم.
double? parseNum(String s) {
  var t = s.trim().replaceAll('٫', '.').replaceAll(',', '.');
  t = t.replaceAllMapped(
    RegExp(r'[٠-٩]'),
    (m) => '${m[0]!.codeUnitAt(0) - 0x0660}',
  );
  final v = double.tryParse(t);
  return (v == null || !v.isFinite) ? null : v;
}

int? parseInt(String s) {
  final v = parseNum(s);
  return (v == null || v != v.roundToDouble()) ? null : v.toInt();
}

/// اسم الشهر والسنة: يناير ٢٠٢٧.
String arMonthYear(int year, int month) => '${_months[(month - 1).clamp(0, 11)]} ${arabicDigits('$year')}';
