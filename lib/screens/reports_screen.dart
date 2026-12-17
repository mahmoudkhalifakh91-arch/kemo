import 'dart:math';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../invoice/invoice_preview.dart';
import '../store.dart';
import '../widgets.dart';
import 'stock_alerts_screen.dart';
import '../core/device_ids.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _query = '';
  DateTimeRange? _range;
  int _limit = 50;

  static String _dText(DateTime d) => arabicDigits('${d.day}/${d.month}/${d.year}');

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day + 1),
      initialDateRange: _range,
      helpText: 'اختار الفترة',
      saveText: 'تطبيق',
    );
    if (picked != null) {
      setState(() {
        _range = picked;
        _limit = 50;
      });
    }
  }

  Widget _summary(String title, Color color, Map<String, String> rows) => SizedBox(
        width: 340,
        child: Card(
          color: color.withAlpha(30),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(title),
                for (final e in rows.entries)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${e.key}:'),
                      Text(
                        e.value,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );

  /// كارت تنبيهات المخزون: بيفتح شاشة الأصناف عند الحد الأدنى والأقصى مع اقتراح الشراء.
  Widget _alertsCard() {
    final d = widget.store.data;
    final low = d.lowCount, high = d.highProducts.length;
    Widget chip(String text, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
        );
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => StockAlertsScreen(store: widget.store, initialTab: (low == 0 && high > 0) ? 1 : 0),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                (low + high) > 0 ? Icons.notifications_active : Icons.notifications_none,
                color: (low + high) > 0 ? Colors.orange.shade800 : Colors.green.shade700,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('تنبيهات المخزون', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    if (low + high == 0)
                      Text('مفيش أصناف عند الحد الأدنى أو الأقصى', style: TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor))
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          chip('عند الحد الأدنى: $low', Colors.red.shade600),
                          chip('عند الحد الأقصى: $high', Colors.blue.shade700),
                        ],
                      ),
                    const SizedBox(height: 4),
                    Text('اضغط لعرض الأصناف واقتراح كمية الشراء', style: TextStyle(fontSize: 11.5, color: Theme.of(context).hintColor)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chart() {
    final now = DateTime.now();
    final days = [
      for (var i = 6; i >= 0; i--) DateTime(now.year, now.month, now.day - i),
    ];
    final values = [for (final day in days) widget.store.data.salesOfDay(day)];
    final top = values.fold<double>(1, max);
    return SizedBox(
      height: 180,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FittedBox(
                    child: Text(
                      num2(values[i]),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  Container(
                    height: 120 * values[i] / top + 2,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  FittedBox(
                    child: Text(
                      dayName(days[i]),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final d = store.data;
    final manager = store.user?.isManager ?? false;
    final q = _query.toLowerCase();
    final range = _range;
    final from = range == null ? null : DateTime(range.start.year, range.start.month, range.start.day);
    final to = range == null ? null : DateTime(range.end.year, range.end.month, range.end.day + 1);
    final matched = d.sales.where((s) {
      if (from != null && s.date.isBefore(from)) return false;
      if (to != null && !s.date.isBefore(to)) return false;
      if (q.isEmpty) return true;
      return invoiceLabel(s.number).toLowerCase().contains(q) ||
          '${s.number}'.contains(q) ||
          s.customerName.toLowerCase().contains(q) ||
          s.customerPhone.contains(q);
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final invoices = matched.take(_limit).toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _alertsCard(),
        if (manager) ...[
          Wrap(
            children: [
              _summary('ملخص المبيعات', Colors.green, {
                'المبيعات اليوم': egp(d.salesOfDay(DateTime.now())),
                'عدد الفواتير': '${d.sales.length}',
                'إجمالي المبيعات': egp(d.totalSales),
                'إجمالي الأرباح': egp(d.totalProfit),
                'متوسط الفاتورة': egp(
                  d.sales.isEmpty ? 0 : money(d.totalSales / d.sales.length),
                ),
              }),
              _summary('ملخص المخزون', Colors.blue, {
                'عدد المنتجات': '${d.products.length}',
                'إجمالي القطع والأمتار': num2(d.totalQuantity),
                if (d.hasBulk) 'إجمالي وزن المنتجات (كجم)': num2(d.totalBulkKg),
                'قيمة المخزون': egp(d.stockValue),
                'تحذيرات مخزون': '${d.lowCount}',
              }),
            ],
          ),
          const SectionTitle('مخطط المبيعات (آخر 7 أيام)'),
          _chart(),
        ],
        const SectionTitle('سجل الفواتير'),
        TextField(
          onChanged: (v) => setState(() {
            _query = v.trim();
            _limit = 50;
          }),
          decoration: const InputDecoration(
            hintText: 'بحث برقم الفاتورة أو اسم العميل أو رقم التليفون',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _pickRange,
              icon: const Icon(Icons.date_range),
              label: Text(range == null ? 'بحث بالتاريخ (اختار الفترة)' : '${_dText(range.start)}  -  ${_dText(range.end)}'),
            ),
            if (range != null)
              TextButton.icon(
                onPressed: () => setState(() {
                  _range = null;
                  _limit = 50;
                }),
                icon: const Icon(Icons.close),
                label: const Text('مسح التاريخ'),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'عدد الفواتير: ${matched.length}  •  إجمالي: ${egp(matched.fold<double>(0, (a, s) => a + s.total))}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        if (invoices.isEmpty) const EmptyState('لا توجد فواتير'),
        for (final s in invoices)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'فاتورة #${invoiceLabel(s.number)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        egp(s.total),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${arDateTime(s.date)}  •  ${s.items.length} منتج'
                    '${s.customerName.isEmpty ? '' : '  •  ${s.customerName}'}  •  الكاشير: ${s.cashier}',
                  ),
                  if (manager)
                    Text(
                      'ربح: ${egp(s.profit)}',
                      style: const TextStyle(color: Colors.green),
                    ),
                  if (s.editOpen)
                    Text(
                      'التعديل مفتوح للموظفين على الفاتورة دي',
                      style: TextStyle(color: Colors.blue.shade800, fontWeight: FontWeight.w700),
                    ),
                  if (s.isCredit)
                    Text(
                      'آجل: المدفوع ${egp(s.paid)} • المتبقي ${egp(s.due)}',
                      style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.w700),
                    ),
                  if (store.data.returnsOfSale(s.number) > 0)
                    Text(
                      'مرتجع: ${egp(store.data.returnsOfSale(s.number))}',
                      style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w700),
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: () => showInvoice(context, store, s),
                        icon: const Icon(Icons.receipt_long),
                        label: const Text('فتح الفاتورة / طباعة'),
                      ),
                      if (!manager)
                        TextButton.icon(
                          icon: Icon(s.editOpen ? Icons.edit : Icons.lock_outline),
                          label: Text(s.editOpen ? 'تعديل (مفتوح من المدير)' : 'التعديل للمدير بس'),
                          onPressed: s.editOpen
                              ? () => showDialog<void>(
                                    context: context,
                                    builder: (_) => _EditInvoiceDialog(store: store, sale: s),
                                  )
                              : () => toast(context, 'اطلب من المدير يفتح لك تعديل الفاتورة دي'),
                        ),
                      if (manager) ...[
                        TextButton.icon(
                          icon: Icon(s.editOpen ? Icons.lock_open : Icons.lock_outline),
                          label: Text(s.editOpen ? 'قفل التعديل' : 'فتح تعديل للموظفين'),
                          onPressed: () => guard(
                            context,
                            () => store.mutate((d) => d.setSaleEditOpen(s.number, !s.editOpen)),
                            s.editOpen ? 'تم قفل التعديل' : 'تم فتح التعديل للموظفين على الفاتورة دي',
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.assignment_return),
                          label: const Text('مرتجع'),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => _ReturnDialog(store: store, sale: s),
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.edit),
                          label: const Text('تعديل'),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => _EditInvoiceDialog(store: store, sale: s),
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          label: const Text('حذف'),
                          onPressed: () async {
                            final retValue = store.data.returnsOfSale(s.number);
                            if (await confirm(
                              context,
                              retValue > 0
                                  ? 'الفاتورة عليها مرتجعات بقيمة ${egp(retValue)}. هيتحذف الاتنين مع بعض نهائيًا، '
                                      'وهترجع للمخزن الكميات اللي لسه مع العميل بس (المباع - المرتجع). متأكد؟'
                                  : 'هل تريد حذف هذه الفاتورة نهائيًا؟ سترجع الكميات للمخزن.',
                            )) {
                              guard(context, () => store.mutate((d) => d.deleteSale(s.number)), 'تم حذف الفاتورة');
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (matched.length > invoices.length)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: OutlinedButton(
                onPressed: () => setState(() => _limit += 50),
                child: Text('عرض المزيد (${matched.length - invoices.length} فاتورة كمان)'),
              ),
            ),
          ),
      ],
    );
  }
}

/// المخزون ما بيتغيرش إلا لما تضغط حفظ.
class _EditInvoiceDialog extends StatefulWidget {
  const _EditInvoiceDialog({required this.store, required this.sale});
  final PosStore store;
  final Sale sale;
  @override
  State<_EditInvoiceDialog> createState() => _EditInvoiceDialogState();
}

class _EditInvoiceDialogState extends State<_EditInvoiceDialog> {
  late final _qty = [
    for (final i in widget.sale.items) TextEditingController(text: num2(i.quantity)),
  ];
  late final _discount = TextEditingController(
    text: num2(widget.sale.discount),
  );

  @override
  void dispose() {
    for (final c in _qty) {
      c.dispose();
    }
    _discount.dispose();
    super.dispose();
  }

  void _save() {
    final quantities = _qty.map((c) => parseNum(c.text)).toList();
    final discount = parseNum(_discount.text);
    if (discount == null || quantities.contains(null)) {
      toast(context, 'تأكد من الأرقام المدخلة', error: true);
      return;
    }
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.editSale(
          widget.sale.number,
          quantities.cast<double>(),
          discount,
          byManager: widget.store.user?.isManager ?? false,
        ),
      ),
      'تم حفظ تعديلات الفاتورة',
    );
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('تعديل الفاتورة #${invoiceLabel(widget.sale.number)}'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('اكتب 0 لحذف البند'),
                for (var i = 0; i < _qty.length; i++)
                  field(
                    _qty[i],
                    '${widget.sale.items[i].name} (${egp(widget.sale.items[i].sellPrice)}'
                    '${widget.sale.items[i].unitLabel.isEmpty ? '' : ' / ${widget.sale.items[i].unitLabel}'})',
                    number: true,
                  ),
                field(_discount, 'الخصم', number: true),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(onPressed: _save, child: const Text('حفظ التغييرات')),
        ],
      );
}

/// مرتجع من فاتورة: بيرجّع الكميات للمخزن، وبينقص المبيعات والأرباح، ولو الفاتورة آجل بينزّل من الدين الأول.
class _ReturnDialog extends StatefulWidget {
  const _ReturnDialog({required this.store, required this.sale});
  final PosStore store;
  final Sale sale;
  @override
  State<_ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<_ReturnDialog> {
  late final List<TextEditingController> _ctrls = [for (final _ in widget.sale.items) TextEditingController(text: '0')];
  final _note = TextEditingController();

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final qs = [for (final c in _ctrls) parseNum(c.text) ?? 0.0];
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.addReturn(widget.sale.number, qs, note: _note.text, cashier: widget.store.user?.username ?? ''),
      ),
      'تم تسجيل المرتجع',
    );
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.store.data;
    final s = widget.sale;
    return AlertDialog(
      title: Text('مرتجع من فاتورة #${invoiceLabel(s.number)}'),
      content: SizedBox(
        width: 440,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (var k = 0; k < s.items.length; k++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.items[k].name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                            'المتاح للمرتجع: ${num2(money(s.items[k].quantity - d.returnedQty(s.number, k)))} ${s.items[k].unitLabel}',
                            style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 90, child: field(_ctrls[k], 'الكمية', number: true)),
                  ],
                ),
              ),
            field(_note, 'سبب المرتجع (اختياري)'),
            const Text(
              'سعر المرتجع بيتحسب بنفس سعر البيع بعد الخصم. لو الفاتورة آجل بينزل من الدين الأول والباقي كاش.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _save, child: const Text('تسجيل المرتجع')),
      ],
    );
  }
}
