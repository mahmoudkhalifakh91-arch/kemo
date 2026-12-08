import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/pos_data.dart';
import '../store.dart';
import '../widgets.dart';

/// ملخص الشهور اللي اتأرشفت: مبيعات ومشتريات وأرباح كل شهر من غير أي فاتورة.
class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  /// موعد الأرشفة الجاي (1 يوليو أو 1 يناير).
  DateTime _nextRun(DateTime now) => now.month < 7 ? DateTime(now.year, 7, 1) : DateTime(now.year + 1, 1, 1);

  String _dateText(DateTime d) => arabicDigits('${d.day}/${d.month}/${d.year}');

  Future<void> _runNow() async {
    final store = widget.store;
    final cutoff = PosData.archiveCutoffFor(DateTime.now());
    final p = store.data.archivePreview(cutoff);
    if (p.sales == 0 && p.purchases == 0) {
      toast(context, 'مفيش فواتير ولا مشتريات أقدم من ${_dateText(cutoff)} علشان تتأرشف');
      return;
    }
    final ok = await confirm(
      context,
      'هيتمسح ${p.sales} فاتورة و${p.returns} مرتجع و${p.purchases} عملية شراء أقدم من ${_dateText(cutoff)}، '
      'ويفضل ملخص كل شهر (مبيعات ومشتريات وأرباح). المخزون وديون العملاء والموردين مش هتتأثر.\n\n'
      'المسح نهائي، فخد نسخة احتياطية الأول. تكمّل؟',
    );
    if (!ok || !mounted) return;
    guard(
      context,
      () => store.mutate((d) => d.archiveNow()),
      'تمت الأرشفة',
    );
  }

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
    final next = _nextRun(DateTime.now());
    final nextCutoff = PosData.archiveCutoffFor(next);
    final hint = Theme.of(context).hintColor;
    final green = Colors.green.shade700;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('الأرشفة التلقائية', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'كل 6 شهور (1 يناير و1 يوليو) بيتمسح تلقائي كل فاتورة ومرتجع وشراء أقدم من 3 شهور، '
                  'ويفضل هنا ملخص كل شهر بس. المخزون وديون العملاء والموردين بتفضل زي ما هي.',
                  style: TextStyle(fontSize: 12.5, color: hint, height: 1.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'الموعد الجاي: ${_dateText(next)} (هيتأرشف كل اللي قبل ${_dateText(nextCutoff)})',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _runNow,
                  icon: const Icon(Icons.inventory, size: 18),
                  label: const Text('أرشفة الآن'),
                ),
              ],
            ),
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
