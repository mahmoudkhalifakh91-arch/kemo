/// أرقام الأجهزة: كل جهاز له حرف (A, B, C...) ونطاق أرقام خاص بيه، فمفيش جهازين
/// يطلّعوا نفس رقم الصنف أو الفاتورة. الأرقام القديمة (قبل المزامنة) نطاقها 0.
const int idStride = 1000000000000; // نطاق أرقام الأصناف والعملاء... لكل جهاز
const int invoiceStride = 1000000; // نطاق أرقام الفواتير لكل جهاز
const String deviceLetters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';

/// رقم الجهاز اللي طلّع الرقم ده (0 = قديم قبل المزامنة).
int deviceNoOfId(int id) => id ~/ idStride;
int deviceNoOfInvoice(int number) => number ~/ invoiceStride;

/// أول رقم صنف/عميل... لجهاز معيّن.
int idBase(int deviceNo) => deviceNo * idStride;

/// أول رقم فاتورة لجهاز معيّن (A-1001 هي أول فاتورة للجهاز A).
int invoiceStart(int deviceNo) => deviceNo * invoiceStride + 1001;

/// A = 1، B = 2... و 0 لو الحرف غلط.
int deviceNoOfLetter(String letter) {
  if (letter.length != 1) return 0;
  return deviceLetters.indexOf(letter.toUpperCase()) + 1;
}

String deviceLetter(int deviceNo) =>
    deviceNo >= 1 && deviceNo <= deviceLetters.length ? deviceLetters[deviceNo - 1] : '';

/// رقم الفاتورة زي ما يتعرض: الفواتير القديمة 1001، والجديدة A-1001.
String invoiceLabel(int number) {
  final no = deviceNoOfInvoice(number);
  if (no == 0) return '$number';
  return '${deviceLetter(no)}-${(number % invoiceStride).toString().padLeft(4, '0')}';
}
