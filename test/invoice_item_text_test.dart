import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/format.dart';

void main() {
  test('invoice item line shows quantity and name', () {
    expect(invoiceItemText('مارش فيرنا', 1, 'unit', 'قطعة'), 'عدد 1 مارش فيرنا');
    expect(invoiceItemText('سلك', 1.5, 'kilo', 'كجم'), '1.50 كجم سلك');
  });
}
