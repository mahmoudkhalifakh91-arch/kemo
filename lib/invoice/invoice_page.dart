import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/device_ids.dart';

/// إيصال بعرض 80mm بنفس تصميم فاتورة كاشير السباكة (الطول حسب عدد الأصناف).
const double invoiceWidth = 302;

String _n(double v) => v.toStringAsFixed(2).replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+\.)'),
      (m) => '${m[1]},',
    );
String _m(double v) => '${_n(v)} ج.م';

class InvoicePage extends StatelessWidget {
  const InvoicePage({
    super.key,
    required this.sale,
    required this.settings,
    required this.logo,
    this.customerPhone = '',
  });

  final Sale sale;
  final AppSettings settings;
  final Uint8List? logo;
  final String customerPhone;

  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _line = Color(0xFFCBD5E1);
  static const _rowLine = Color(0xFFF1F5F9);

  Widget _kv(String k, String v, {Color? valueColor, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(color: _muted)),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                v,
                textAlign: TextAlign.left,
                style: TextStyle(
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: valueColor,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _itemRow(SaleItem it) {
    final unit = it.unitLabel.isEmpty ? 'وحدة' : it.unitLabel;
    final bagInfo = (it.soldAs == soldBag && it.bagWeightKg > 0) ? ' (${num2(it.bagWeightKg)} كجم)' : '';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _rowLine)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  '${_n(it.sellPrice)} ج.م / $unit$bagInfo',
                  style: const TextStyle(fontSize: 10.5, color: _muted),
                ),
                if (it.partNo.isNotEmpty)
                  Text('رقم القطعة: ${it.partNo}', style: const TextStyle(fontSize: 10, color: _muted)),
                if (it.warrantyDays > 0)
                  Text('ضمان ${it.warrantyDays} يوم', style: const TextStyle(fontSize: 10, color: _muted)),
                if (it.note.isNotEmpty)
                  Text(it.note, style: const TextStyle(fontSize: 10, color: _muted)),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Column(
              children: [
                Text(num2(it.quantity), textAlign: TextAlign.center),
                if (it.unitLabel.isNotEmpty)
                  Text(
                    it.unitLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, color: _muted),
                  ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              _n(it.lineTotal),
              textAlign: TextAlign.left,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customer = sale.customerName.isEmpty ? 'عميل نقدي' : sale.customerName;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Container(
          width: invoiceWidth,
          color: Colors.white,
          padding: const EdgeInsets.all(20),
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              color: _ink,
              height: 1.5,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // رأس الفاتورة
                Column(
                  children: [
                    if (logo != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Image.memory(logo!, height: 48),
                      ),
                    Text(
                      settings.storeName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    const Text(
                      'فاتورة مبيعات',
                      style: TextStyle(fontSize: 12, color: _muted),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const _Dashed(),
                const SizedBox(height: 8),
                _kv('رقم الفاتورة:', invoiceLabel(sale.number), bold: true),
                _kv('التاريخ:', arDateTime(sale.date)),
                _kv('العميل:', customer, bold: true),
                if (customerPhone.isNotEmpty) _kv('هاتف العميل:', customerPhone),
                if (sale.cashier.isNotEmpty) _kv('الكاشير:', sale.cashier),
                const SizedBox(height: 8),
                const _Dashed(),
                const SizedBox(height: 12),
                // الأصناف
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                  ),
                  child: const Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: Text('الصنف', style: TextStyle(color: _muted, fontWeight: FontWeight.w500)),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'الكمية',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _muted, fontWeight: FontWeight.w500),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'الإجمالي',
                          textAlign: TextAlign.left,
                          style: TextStyle(color: _muted, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final it in sale.items) _itemRow(it),
                const SizedBox(height: 12),
                const _Dashed(),
                const SizedBox(height: 8),
                // الإجماليات
                _kv('المجموع الفرعي:', _m(sale.subtotal)),
                if (sale.discount > 0)
                  _kv('الخصم:', '- ${_m(sale.discount)}', valueColor: const Color(0xFFDC2626)),
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.only(top: 8),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'الصافي المطلوب:',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        _m(sale.total),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                if (sale.isCredit) ...[
                  const SizedBox(height: 6),
                  _kv('المدفوع:', _m(sale.paid)),
                  _kv('المتبقي (آجل):', _m(sale.due), bold: true, valueColor: const Color(0xFFDC2626)),
                ],
                const SizedBox(height: 16),
                const _Dashed(),
                const SizedBox(height: 12),
                Text(
                  '${settings.thanksText}\nنرحب بكم دائماً في ${settings.storeName}${settings.storeAddress.isEmpty ? '' : '\n${settings.storeAddress}'}${settings.storePhone.isEmpty ? '' : '\nللتواصل: ${settings.storePhone}'}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: _muted, height: 1.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// خط متقطع زي حدود الإيصال في كاشير السباكة.
class _Dashed extends StatelessWidget {
  const _Dashed();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final count = (c.maxWidth / 6).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < count; i++)
                Container(width: 3, height: 1, color: const Color(0xFFCBD5E1)),
            ],
          );
        },
      );
}
