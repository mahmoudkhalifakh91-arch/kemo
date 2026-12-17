import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../store.dart';
import '../widgets.dart';

/// ملخص شهور قديمة اتأرشفت قبل إلغاء الأرشفة (للعرض فقط).
class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  Widget _row(String label, String value, {Color? color, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = widget.store.data;
    final months = [...d.settings.archive]..sort((a, b) => b.month.compareTo(a.month));
    final sales = money(months.fold<double>(0, (a, m) => a + m.sales));
    final purchases = money(months.fold<double>(0, (a, m) => a + m.purchases));
    final profit = money(months.fold<double>(0, (a, m) => a + m.profit));
    final invoices = months.fold<int>(0, (a, m) => a + m.invoices);
    final hint = Theme.of(context).hintColor;
    final green = Colors.green.shade700;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'دي ملخصات شهور قديمة اتأرشفت قبل كده. الأرشفة اتلغت، وكل الفواتير والمشتريات الجديدة بتفضل محفوظة كاملة.',
            style: TextStyle(fontSize: 12.5, color: hint, height: 1.5),
          ),
        ),
        if (months.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _row('إجمالي المبيعات المؤرشفة', egp(sales), bold: true),
                  _row('إجمالي المشتريات المؤرشفة', egp(purchases), bold: true),
                  _row('إجمالي الأرباح', egp(profit), color: profit >= 0 ? green : Colors.red.shade700, bold: true),
                  _row('عدد الفواتير', arabicDigits('$invoices')),
                ],
              ),
            ),
          ),
        SectionTitle('الشهور المؤرشفة (${months.length})'),
        if (months.isEmpty) const EmptyState('لسه مفيش شهور اتأرشفت'),
        for (final m in months)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(arMonthYear(m.year, m.monthNo), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  _row('المبيعات', egp(m.sales)),
                  _row('المشتريات', egp(m.purchases)),
                  _row('الربح', egp(m.profit), color: m.profit >= 0 ? green : Colors.red.shade700, bold: true),
                  Text('${arabicDigits('${m.invoices}')} فاتورة', style: TextStyle(fontSize: 12, color: hint)),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'الربح هنا ربح المبيعات قبل المصروفات (زي شاشة التقارير). المبيعات بعد خصم المرتجعات.',
            style: TextStyle(fontSize: 11.5, color: hint),
          ),
        ),
      ],
    );
  }
}
