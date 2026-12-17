import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/device_ids.dart';

/// إيصال بعرض 80mm — تصميم فاتورة البيع: اسم الشركة، جدول بحدود سودا،
/// وملخص الإجماليات (الخصم / ديون سابقة / المدفوع / المتبقي على العميل).
const double invoiceWidth = 302;

/// رقم بالأرقام العربية وفواصل الآلاف (٣,٤٣٠) من غير عملة، زي الفاتورة الورقية.
String _a(double v) {
  final whole = v == v.roundToDouble();
  final s = whole ? v.round().toString() : v.toStringAsFixed(2);
  final parts = s.split('.');
  final intPart = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return arabicDigits(parts.length > 1 ? '$intPart.${parts[1]}' : intPart);
}

class InvoicePage extends StatelessWidget {
  const InvoicePage({
    super.key,
    required this.sale,
    required this.settings,
    required this.logo,
    this.customerPhone = '',
    this.previousDebt = 0,
  });

  final Sale sale;
  final AppSettings settings;
  final Uint8List? logo; // مبقاش بيظهر في التصميم الجديد، سايبينه علشان باقي الكود
  final String customerPhone;

  /// دين العميل قبل الفاتورة دي.
  final double previousDebt;

  static const _ink = Colors.black;

  Widget _line(String text, {double size = 12, bool bold = true}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 0.5),
        child: Text(
          text,
          style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w700),
        ),
      );

  Widget _cell(String text, {TextAlign align = TextAlign.center, bool bold = false, double size = 11}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2.5),
        child: Text(
          text,
          textAlign: align,
          style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, height: 1.2),
        ),
      );

  TableRow _itemRow(int i, SaleItem it) {
    final bagInfo = (it.soldAs == soldBag && it.bagWeightKg > 0)
        ? ' (${num2(it.bagWeightKg)} كجم)'
        : (it.soldAs == soldPack ? ' (${num2(it.factor)} وحدة)' : '');
    final extras = <String>[
      if (it.partNo.isNotEmpty) 'رقم القطعة: ${it.partNo}',
      if (it.warrantyDays > 0) 'ضمان ${it.warrantyDays} يوم',
      if (it.note.isNotEmpty) it.note,
    ];
    return TableRow(children: [
      _cell('${i + 1}', size: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '${it.name}$bagInfo',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, height: 1.2),
            ),
            for (final e in extras)
              Text(e, textAlign: TextAlign.center, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, height: 1.2)),
          ],
        ),
      ),
      _cell(num2(it.quantity)),
      _cell(_a(it.sellPrice)),
      _cell(_a(it.lineTotal), bold: true),
    ]);
  }

  String get _payMethod {
    final m = sale.paymentMethod.isEmpty ? 'نقدي' : sale.paymentMethod;
    if (!sale.isCredit) return m;
    return sale.paid > 0.004 ? '$m + آجل' : 'آجل';
  }

  @override
  Widget build(BuildContext context) {
    final customer = sale.customerName.isEmpty ? 'عميل نقدي' : sale.customerName;
    final finalTotal = sale.total + previousDebt;
    // إجمالي المتحصّل فعليًا في الفاتورة دي = المدفوع على الفاتورة + أي فايض اتحصّل تلقائي من دين سابق.
    final tendered = sale.paid + sale.oldDebtCollected;
    final remaining = finalTotal - tendered < 0 ? 0.0 : finalTotal - tendered;
    final footer = <String>[
      if (settings.thanksText.isNotEmpty) settings.thanksText,
      if (settings.storePhone.isNotEmpty) 'للتواصل: ${settings.storePhone}',
      if (settings.storeAddress.isNotEmpty) 'العنوان: ${settings.storeAddress}',
    ].join('\n');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Container(
          width: invoiceWidth,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: _ink, height: 1.3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (settings.companyLine.trim().isNotEmpty)
                  Text(
                    settings.companyLine.trim(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.3),
                  ),
                Text(
                  settings.storeName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.3),
                ),
                const SizedBox(height: 4),
                const _Dashed(),
                const SizedBox(height: 4),
                const Text(
                  'فاتورة بيع',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                _line('رقم الفاتورة: ${invoiceLabel(sale.number)}'),
                _line('التاريخ: ${arDateTime(sale.date)}'),
                _line('العميل: $customer'),
                if (customerPhone.isNotEmpty) _line('هاتف العميل: $customerPhone', size: 11),
                if (sale.cashier.isNotEmpty) _line('الكاشير: ${sale.cashier}', size: 11),
                const SizedBox(height: 4),
                // جدول الأصناف بحدود سودا
                Table(
                  border: TableBorder.all(color: _ink, width: 1.5),
                  columnWidths: const {
                    0: FixedColumnWidth(20),
                    1: FlexColumnWidth(),
                    2: FixedColumnWidth(36),
                    3: FixedColumnWidth(44),
                    4: FixedColumnWidth(52),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(children: [
                      _cell('#', bold: true, size: 10),
                      _cell('المنتج', bold: true),
                      _cell('الكمية', bold: true, size: 9.5),
                      _cell('السعر', bold: true),
                      _cell('الإجمالي', bold: true),
                    ]),
                    for (var i = 0; i < sale.items.length; i++) _itemRow(i, sale.items[i]),
                    // صف الإجمالي: مجموع الكميات ومجموع المبالغ
                    TableRow(children: [
                      _cell(''),
                      _cell('الإجمالي', bold: true),
                      _cell(num2(sale.items.fold<double>(0, (a, it) => a + it.quantity)), bold: true),
                      _cell(''),
                      _cell(_a(sale.items.fold<double>(0, (a, it) => a + it.lineTotal)), bold: true),
                    ]),
                  ],
                ),
                const SizedBox(height: 4),
                _line('طريقة الدفع: $_payMethod'),
                if (sale.note.isNotEmpty) _line('ملاحظة: ${sale.note}', size: 11),
                const SizedBox(height: 5),
                // ملخص الإجماليات
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    border: Border.all(color: _ink, width: 1.4),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _line('الخصم: ${_a(sale.discount)}'),
                      _line('إجمالي المنتجات: ${_a(sale.total)}'),
                      _line('ديون سابقة: ${_a(previousDebt)}'),
                      _line('الإجمالي النهائي: ${_a(finalTotal)}'),
                      _line('المدفوع: ${_a(tendered)}'),
                      _line('المتبقي على العميل: ${_a(remaining)}'),
                    ],
                  ),
                ),
                if (footer.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    footer,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, height: 1.4),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// خط منقّط تحت اسم الشركة.
class _Dashed extends StatelessWidget {
  const _Dashed();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final count = (c.maxWidth / 5).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < count; i++) Container(width: 2, height: 2, color: Colors.black),
            ],
          );
        },
      );
}
