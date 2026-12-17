import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../export.dart';
import '../core/reports.dart';
import '../store.dart';
import '../widgets.dart';

/// تقارير حسب المدة: مبيعات / مشتريات / صنف معيّن (يومي، أسبوعي، شهري، أو مدة تحددها).
class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  String _preset = 'week'; // today / week / month30 / month / custom
  DateTimeRange? _custom;
  String _kind = 'sales'; // sales / purchases / item
  int? _productId;
  final _exportKey = GlobalKey();
  bool _busy = false;

  DateRange get _range {
    final now = DateTime.now();
    switch (_preset) {
      case 'today':
        return DateRange.lastDays(1, now);
      case 'week':
        return DateRange.lastDays(7, now);
      case 'month30':
        return DateRange.lastDays(30, now);
      case 'month':
        return DateRange.thisMonth(now);
      default:
        final c = _custom ?? DateTimeRange(start: now.subtract(const Duration(days: 6)), end: now);
        return DateRange.custom(c.start, c.end);
    }
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day + 1),
      initialDateRange: _custom,
      helpText: 'اختار المدة',
      saveText: 'تطبيق',
    );
    if (picked != null) setState(() {
      _custom = picked;
      _preset = 'custom';
    });
  }

  Widget _chip(String id, String label) => ChoiceChip(
        label: Text(label),
        selected: _preset == id,
        onSelected: (_) => setState(() => _preset = id),
      );

  Widget _stat(String label, String value, {Color? color}) => SizedBox(
        width: 160,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 4),
                Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
              ],
            ),
          ),
        ),
      );

  Widget _bars(List<Bucket> data, String Function(double) fmt) {
    final top = data.fold<double>(0, (a, b) => b.value > a ? b.value : a);
    final color = Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            for (final b in data)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(width: 96, child: Text(b.label, style: const TextStyle(fontSize: 11.5))),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: top <= 0 ? 0 : (b.value / top).clamp(0.0, 1.0).toDouble(),
                          minHeight: 10,
                          color: color,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 90,
                      child: Text(fmt(b.value), textAlign: TextAlign.end, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rows(List<ItemRow> rows, {required bool showProfit, required String amountLabel}) {
    final d = widget.store.data;
    return Card(
      child: Column(
        children: [
          for (final r in rows)
            ListTile(
              dense: true,
              title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('الكمية: ${qtyText(d, r.productId, money(r.qty))}'),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$amountLabel ${egp(money(r.amount))}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (showProfit) Text('ربح ${egp(money(r.profit))}', style: TextStyle(fontSize: 12, color: Colors.green.shade700)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _sales(DateRange r) {
    final rep = salesReport(widget.store.data, r);
    if (rep.invoices == 0 && rep.expenses == 0) return [const EmptyState('لا توجد مبيعات في هذه المدة')];
    return [
      Wrap(children: [
        _stat('عدد الفواتير', '${rep.invoices}'),
        _stat('إجمالي المبيعات', egp(rep.total)),
        _stat('إجمالي الأرباح', egp(rep.profit), color: Colors.green.shade700),
        _stat('متوسط الفاتورة', egp(rep.average)),
        if (rep.discount > 0) _stat('إجمالي الخصومات', egp(rep.discount)),
        if (rep.returns > 0) _stat('المرتجعات', egp(rep.returns), color: Colors.red.shade700),
        if (rep.credit > 0) _stat('مبيعات آجلة (لسه متحصلتش)', egp(rep.credit), color: Colors.orange.shade800),
        _stat('المصروفات', egp(rep.expenses), color: Colors.red.shade700),
        _stat('صافي الربح (بعد المصروفات)', egp(rep.netProfit), color: rep.netProfit >= 0 ? Colors.green.shade700 : Colors.red.shade700),
      ]),
      if (rep.expenseRows.isNotEmpty) ...[
        const SectionTitle('المصروفات حسب النوع'),
        Card(
          child: Column(
            children: [
              for (final e in rep.expenseRows)
                ListTile(dense: true, title: Text(e.key), trailing: Text(egp(e.value), style: const TextStyle(fontWeight: FontWeight.w700))),
            ],
          ),
        ),
      ],
      SectionTitle(rep.daily.length > 45 || r.days > 45 ? 'المبيعات شهرياً' : 'المبيعات يومياً'),
      _bars(rep.daily, egp),
      const SectionTitle('المبيعات لكل صنف'),
      _rows(rep.top, showProfit: true, amountLabel: 'مبيعات'),
    ];
  }

  List<Widget> _purchases(DateRange r) {
    final rep = purchasesReport(widget.store.data, r);
    if (rep.count == 0) return [const EmptyState('لا توجد مشتريات في هذه المدة')];
    return [
      Wrap(children: [
        _stat('عدد عمليات الشراء', '${rep.count}'),
        _stat('إجمالي المشتريات', egp(rep.total)),
      ]),
      SectionTitle(r.days > 45 ? 'المشتريات شهرياً' : 'المشتريات يومياً'),
      _bars(rep.daily, egp),
      const SectionTitle('المشتريات لكل صنف'),
      _rows(rep.byItem, showProfit: false, amountLabel: 'اشتريت بـ'),
    ];
  }

  List<Widget> _item(DateRange r) {
    final d = widget.store.data;
    if (d.products.isEmpty) return [const EmptyState('لا توجد منتجات')];
    if (_productId == null || d.product(_productId!) == null) _productId = d.products.first.id;
    final p = d.product(_productId!)!;
    final rep = itemReport(d, p.id, r);
    String q(double v) => qtyText(d, p.id, v);
    return [
      dropdown<int>(
        label: 'الصنف',
        value: p.id,
        items: [for (final x in d.products) DropdownMenuItem(value: x.id, child: Text(x.name, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => _productId = v),
      ),
      Wrap(children: [
        _stat('اتباع في المدة', q(rep.soldQty)),
        _stat('قيمة المبيعات', egp(rep.revenue)),
        _stat('الربح (قبل الخصم)', egp(rep.profit), color: Colors.green.shade700),
        _stat('عدد الفواتير', '${rep.invoices}'),
        _stat('اتشرى في المدة', q(rep.boughtQty)),
        _stat('قيمة المشتريات', egp(rep.boughtTotal)),
        _stat('المخزون الحالي', p.stockText),
      ]),
      if (rep.soldQty > 0) ...[
        SectionTitle(r.days > 45 ? 'الكمية المباعة شهرياً' : 'الكمية المباعة يومياً'),
        _bars(rep.dailySold, (v) => '${num2(v)} ${p.unitName}'),
      ],
    ];
  }

  String get _title => _kind == 'sales' ? 'تقرير المبيعات' : (_kind == 'purchases' ? 'تقرير المشتريات' : 'تقرير صنف');

  Future<void> _pdf() async {
    setState(() => _busy = true);
    try {
      final bytes = await boundaryToPdf(_exportKey);
      if (mounted) await sharePdfBytes(context, bytes, '$_title.pdf');
    } catch (e) {
      if (mounted) toast(context, 'تعذّر إنشاء الملف: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<List<String>> _csvRows(DateRange r) {
    final d = widget.store.data;
    final rows = <List<String>>[
      [_title],
      ['المدة', r.label],
      [],
    ];
    if (_kind == 'sales') {
      final rep = salesReport(d, r);
      rows
        ..add(['عدد الفواتير', '${rep.invoices}'])
        ..add(['إجمالي المبيعات (بعد المرتجعات)', num2(rep.total)])
        ..add(['إجمالي الأرباح', num2(rep.profit)])
        ..add(['المرتجعات', num2(rep.returns)])
        ..add(['المصروفات', num2(rep.expenses)])
        ..add(['صافي الربح', num2(rep.netProfit)])
        ..add([])
        ..add(['اليوم / الشهر', 'المبيعات']);
      for (final b in rep.daily) {
        rows.add([b.label, num2(b.value)]);
      }
      rows
        ..add([])
        ..add(['الصنف', 'الكمية', 'المبيعات', 'الربح']);
      for (final x in rep.top) {
        rows.add([x.name, qtyText(d, x.productId, money(x.qty)), num2(x.amount), num2(x.profit)]);
      }
      if (rep.expenseRows.isNotEmpty) {
        rows
          ..add([])
          ..add(['نوع المصروف', 'المبلغ']);
        for (final e in rep.expenseRows) {
          rows.add([e.key, num2(e.value)]);
        }
      }
    } else if (_kind == 'purchases') {
      final rep = purchasesReport(d, r);
      rows
        ..add(['عدد عمليات الشراء', '${rep.count}'])
        ..add(['إجمالي المشتريات', num2(rep.total)])
        ..add([])
        ..add(['اليوم / الشهر', 'المشتريات']);
      for (final b in rep.daily) {
        rows.add([b.label, num2(b.value)]);
      }
      rows
        ..add([])
        ..add(['الصنف', 'الكمية', 'القيمة']);
      for (final x in rep.byItem) {
        rows.add([x.name, qtyText(d, x.productId, money(x.qty)), num2(x.amount)]);
      }
    } else {
      final p = d.product(_productId ?? -1);
      if (p != null) {
        final rep = itemReport(d, p.id, r);
        rows
          ..add(['الصنف', p.name])
          ..add(['اتباع في المدة', qtyText(d, p.id, rep.soldQty)])
          ..add(['قيمة المبيعات', num2(rep.revenue)])
          ..add(['الربح', num2(rep.profit)])
          ..add(['عدد الفواتير', '${rep.invoices}'])
          ..add(['اتشرى في المدة', qtyText(d, p.id, rep.boughtQty)])
          ..add(['قيمة المشتريات', num2(rep.boughtTotal)])
          ..add(['المخزون الحالي', p.stockText])
          ..add([])
          ..add(['اليوم / الشهر', 'الكمية المباعة']);
        for (final b in rep.dailySold) {
          rows.add([b.label, num2(b.value)]);
        }
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final r = _range;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _chip('today', 'اليوم'),
            _chip('week', 'آخر 7 أيام'),
            _chip('month30', 'آخر 30 يوم'),
            _chip('month', 'الشهر الحالي'),
            ChoiceChip(
              avatar: const Icon(Icons.date_range, size: 18),
              label: const Text('مدة محددة'),
              selected: _preset == 'custom',
              onSelected: (_) => _pickCustom(),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text('المدة: ${r.label}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'sales', label: Text('المبيعات'), icon: Icon(Icons.trending_up)),
            ButtonSegment(value: 'purchases', label: Text('المشتريات'), icon: Icon(Icons.add_box)),
            ButtonSegment(value: 'item', label: Text('صنف'), icon: Icon(Icons.inventory_2)),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _pdf,
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('تصدير PDF'),
            ),
            OutlinedButton.icon(
              onPressed: () => saveCsv(context, '$_title.csv', _csvRows(r)),
              icon: const Icon(Icons.table_chart),
              label: const Text('تصدير Excel'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        RepaintBoundary(
          key: _exportKey,
          child: Container(
            color: Theme.of(context).scaffoldBackgroundColor,
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${widget.store.data.settings.storeName} - $_title', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text('المدة: ${r.label}', style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                ..._kind == 'sales'
                    ? _sales(r)
                    : _kind == 'purchases'
                        ? _purchases(r)
                        : _item(r),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
