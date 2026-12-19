import 'dart:math';

/// معرّفات عالمية من غير حروف أجهزة ولا تسجيل جهاز على السيرفر.
///
/// كل عملية جديدة بتاخد رقم عشوائي آمن من 52 بت تقريباً، فأي عدد من الأجهزة
/// والمتصفحات والتبويبات يقدر يشتغل على نفس الحساب في نفس الوقت، حتى أوفلاين،
/// من غير ما يحتاجوا يتفقوا على حرف أو نطاق أرقام. الرقم أقل من 2^53 علشان
/// يفضل دقيق في JavaScript على الويب، وأكبر من كل نطاقات الأجهزة القديمة.
const int globalIdMin = 1000000000000000; // 10^15
const int globalIdMaxExclusive = 9007199254740992; // 2^53

final Random _secureRandom = Random.secure();

/// رقم جديد فريد عملياً لأي صنف/عميل/فاتورة/عملية على أي جهاز.
int newGlobalId([Random? random]) {
  final r = random ?? _secureRandom;
  while (true) {
    // بنركّب الرقم بالضرب والجمع بدل الشيفتات الكبيرة علشان الويب.
    final id = r.nextInt(1 << 26) * 134217728 + r.nextInt(1 << 27);
    if (id >= globalIdMin && id < globalIdMaxExclusive) return id;
  }
}

bool isGlobalId(int id) => id >= globalIdMin && id < globalIdMaxExclusive;

// النطاقات دي للتوافق مع البيانات القديمة بس، ومش بتستخدم في توليد أرقام جديدة.
const int idStride = 1000000000000;
const int invoiceStride = 1000000;

int deviceNoOfId(int id) => id ~/ idStride;
int deviceNoOfInvoice(int number) => number ~/ invoiceStride;
int idBase(int deviceNo) => deviceNo * idStride;
int invoiceStart(int deviceNo) => deviceNo * invoiceStride + 1001;

String _legacyDeviceLetter(int deviceNo) =>
    deviceNo >= 1 && deviceNo <= 26 ? String.fromCharCode(64 + deviceNo) : '';

String _groupDigits(String digits) {
  final parts = <String>[];
  var end = digits.length;
  while (end > 0) {
    final start = end - 4 < 0 ? 0 : end - 4;
    parts.insert(0, digits.substring(start, end));
    end = start;
  }
  return parts.join('-');
}

int? legacyInvoiceSequence(int number) {
  final no = deviceNoOfInvoice(number);
  if (no < 1 || no > 26) return null;
  final seq = number % invoiceStride;
  return seq > 0 ? seq : null;
}

/// رقم الفاتورة زي ما يتعرض.
///
/// [number] هو المعرّف الداخلي الفريد وممكن يكون رقماً عالمياً طويلاً،
/// لكن اللي يظهر للعميل هو [invoiceNo] القصير من عدّاد الفواتير.
/// الفواتير القديمة بنظام الحروف بتفضل معروضة زي ما هي.
String invoiceLabel(int number, [int? invoiceNo]) {
  if (invoiceNo != null && invoiceNo > 0) return '$invoiceNo';
  if (isGlobalId(number)) return _groupDigits('$number');
  final no = deviceNoOfInvoice(number);
  if (no >= 1 && no <= 26) {
    return '${_legacyDeviceLetter(no)}-${(number % invoiceStride).toString().padLeft(4, '0')}';
  }
  return '$number';
}
