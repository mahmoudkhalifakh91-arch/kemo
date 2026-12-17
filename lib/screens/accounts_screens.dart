import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/pos_data.dart';
import '../export.dart';
import '../invoice/statement_page.dart';
import '../store.dart';
import '../widgets.dart';
import '../core/device_ids.dart';

typedef AmountResult = ({double amount, String note});

Future<AmountResult?> askAmount(BuildContext context, String title,
        {String label = 'المبلغ', double? due, String noteLabel = 'ملاحظة (اختياري)'}) =>
    showDialog<AmountResult>(
      context: context,
      builder: (_) => _AmountDialog(title: title, label: label, due: due, noteLabel: noteLabel),
    );

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.label, this.due, this.noteLabel = 'ملاحظة (اختياري)'});
  final String title, label, noteLabel;
  final double? due;
  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _amount = TextEditingController(text: widget.due == null ? '' : num2(widget.due!));
  final _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.due != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('المستحق: ${egp(widget.due!)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            field(_amount, widget.label, number: true),
            field(_note, widget.noteLabel),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop<AmountResult>(context, (amount: parseNum(_amount.text) ?? 0, note: _note.text)),
            child: const Text('تأكيد'),
          ),
        ],
      );
}

// ======================= كشف الحساب (عملاء وموردين) =======================

class StatementScreen extends StatefulWidget {
  const StatementScreen({
    super.key,
    required this.store,
    required this.title,
    required this.phone,
    required this.balanceLabel,
    required this.payLabel,
    required this.build,
    required this.onPay,
    this.reminderText,
    this.docTitle = 'كشف حساب عميل',
    this.partyLabel = 'العميل:',
  });
  final PosStore store;
  final String title, phone, balanceLabel, payLabel;
  final StatementData Function() build;
  final Future<void> Function(BuildContext context) onPay;
  final String Function(double balance)? reminderText;
  final String docTitle, partyLabel;

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  void _preview(StatementData data) => showStatement(
        context,
        widget.store,
        docTitle: widget.docTitle,
        partyLabel: widget.partyLabel,
        partyName: widget.title,
        phone: widget.phone,
        balanceLabel: widget.balanceLabel,
        data: data,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('كشف حساب - ${widget.title}')),
        body: ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) {
            final data = widget.build();
            var running = 0.0;
            final rows = <Widget>[];
            for (final e in data.entries) {
              running = money(running + e.plus - e.minus);
              rows.add(
                ListTile(
                  dense: true,
                  title: Text(e.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${arDateTime(e.date)}${e.detail.isEmpty ? '' : '\n${e.detail}'}'),
                  isThreeLine: e.detail.isNotEmpty,
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (e.plus > 0) Text('+ ${egp(e.plus)}', style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w700)),
                      if (e.minus > 0) Text('- ${egp(e.minus)}', style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w700)),
                      Text('الرصيد ${egp(running)}', style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                RepaintBoundary(
                  child: Container(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(widget.store.data.settings.storeName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        Text('كشف حساب: ${widget.title}${widget.phone.isEmpty ? '' : ' - ${widget.phone}'}'),
                        Text('بتاريخ ${arDateTime(DateTime.now())}', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
                        const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: data.balance > 0 ? () => widget.onPay(context) : null,
                            icon: const Icon(Icons.payments),
                            label: Text(widget.payLabel),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => _preview(data),
                            icon: const Icon(Icons.print),
                            label: const Text('طباعة / PDF'),
                          ),
                          if (widget.reminderText != null && data.balance > 0)
                            OutlinedButton.icon(
                              onPressed: () => shareViaWhatsApp(
                                context,
                                pdf: null,
                                fileName: '',
                                text: widget.reminderText!(data.balance),
                                phone: widget.phone,
                              ),
                              icon: const Icon(Icons.share),
                              label: const Text('تذكير واتساب'),
                            ),
                        ],
                      ),
                        const SizedBox(height: 8),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(widget.balanceLabel, style: const TextStyle(fontSize: 15)),
                                Text(
                                  egp(data.balance),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: data.balance > 0 ? Colors.red.shade700 : Colors.green.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (rows.isEmpty) const EmptyState('لا توجد حركات'),
                        Card(child: Column(children: rows)),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
}

/// فتح كشف حساب عميل.
void openCustomerStatement(BuildContext context, PosStore store, Customer c) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StatementScreen(
        store: store,
        title: c.name,
        phone: c.phone,
        balanceLabel: 'المستحق على العميل',
        payLabel: 'تحصيل دفعة',
        build: () {
          final d = store.data;
          final list = <StatementEntry>[];
          for (final s in d.sales.where((s) => s.customerId == c.id)) {
            list.add(StatementEntry(
              s.date,
              'فاتورة #${invoiceLabel(s.number)}',
              'الإجمالي ${egp(s.total)} • المدفوع ${egp(s.paid)}',
              plus: s.due,
            ));
          }
          for (final r in d.returns.where((r) => r.customerId == c.id)) {
            list.add(StatementEntry(
              r.date,
              'مرتجع من فاتورة #${invoiceLabel(r.saleNumber)}',
              'قيمة المرتجع ${egp(r.refund)}',
              minus: r.creditReduction,
            ));
          }
          for (final p in d.payments.where((p) => p.customerId == c.id)) {
            list.add(StatementEntry(p.date, 'دفعة', p.note, minus: p.amount));
          }
          for (final a in d.debtAdds.where((a) => a.customerId == c.id)) {
            list.add(StatementEntry(a.date, 'دين مضاف', a.note, plus: a.amount));
          }
          final open = d.customers.where((x) => x.id == c.id).firstOrNull?.openingBalance ?? 0;
          if (open.abs() > 0.004) {
            list.add(StatementEntry(
              DateTime(1970),
              'رصيد مرحّل',
              'من فواتير قديمة اتأرشفت',
              plus: open > 0 ? open : 0,
              minus: open < 0 ? -open : 0,
            ));
          }
          list.sort((a, b) => a.date.compareTo(b.date));
          return StatementData(list, d.customerDebt(c.id));
        },
        onPay: (ctx) async {
          final debt = store.data.customerDebt(c.id);
          final r = await askAmount(ctx, 'تحصيل من ${c.name}', label: 'المبلغ المحصّل', due: debt);
          if (r == null || !ctx.mounted) return;
          guard(
            ctx,
            () => store.mutate((d) => d.addPayment(c.id, r.amount, note: r.note, cashier: store.user?.username ?? '')),
            'تم تسجيل الدفعة',
          );
        },
        reminderText: (b) =>
            'مرحباً ${c.name}، المتبقي عليك ${egp(b)} لدى ${store.data.settings.storeName}. شكراً لتعاملك معنا.',
      ),
    ),
  );
}

// ============================== الموردين ==============================

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _opening = TextEditingController();
  final _search = TextEditingController();
  Supplier? _editing;

  /// بدون بحث بنعرض آخر موردين بس (علشان الشاشة تفضل خفيفة لو الموردين كتير).
  static const _recent = 30;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _opening.dispose();
    _search.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
        _editing = null;
        _name.clear();
        _phone.clear();
        _opening.clear();
      });

  void _edit(Supplier s) => setState(() {
        _editing = s;
        _name.text = s.name;
        _phone.text = s.phone;
        _opening.text = s.openingBalance > 0 ? num2(s.openingBalance) : '';
      });

  double _amount(TextEditingController c) {
    if (c.text.trim().isEmpty) return 0;
    final v = parseNum(c.text);
    if (v == null) throw PosException('اكتب رقم صحيح');
    return v;
  }

  void _save() {
    final manager = widget.store.user?.isManager ?? false;
    final old = _editing;
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.saveSupplier(
          Supplier(
            id: old?.id ?? d.newId(),
            name: _name.text.trim(),
            phone: _phone.text.trim(),
            // المبلغ المستحق سابقًا للمدير بس
            openingBalance: manager ? _amount(_opening) : (old?.openingBalance ?? 0),
          ),
          setOpening: manager,
        ),
      ),
      'تم حفظ المورد',
    );
    if (ok) _reset();
  }

  void _openStatement(Supplier s) {
    final store = widget.store;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatementScreen(
          store: store,
          title: s.name,
          phone: s.phone,
          balanceLabel: 'المستحق للمورد (عليك)',
          payLabel: 'دفع للمورد',
          docTitle: 'كشف حساب مورد',
          partyLabel: 'المورد:',
          build: () {
            final d = store.data;
            final list = <StatementEntry>[];
            for (final p in d.purchases.where((p) => p.supplierId == s.id)) {
              list.add(StatementEntry(
                p.date,
                'مشتريات: ${p.productName}',
                '${num2(p.quantity)} ${p.unitLabel} • الإجمالي ${egp(p.total)} • المدفوع ${egp(p.paid)}',
                plus: p.due,
              ));
            }
            for (final p in d.supplierPayments.where((p) => p.supplierId == s.id)) {
              list.add(StatementEntry(p.date, 'دفعة للمورد', p.note, minus: p.amount));
            }
            for (final a in d.supplierDebtAdds.where((a) => a.supplierId == s.id)) {
              list.add(StatementEntry(a.date, 'دين مضاف', a.note, plus: a.amount));
            }
            final open = d.suppliers.where((x) => x.id == s.id).firstOrNull?.openingBalance ?? 0;
            if (open.abs() > 0.004) {
              list.add(StatementEntry(
                DateTime(1970),
                'رصيد مرحّل',
                'من مشتريات قديمة اتأرشفت',
                plus: open > 0 ? open : 0,
                minus: open < 0 ? -open : 0,
              ));
            }
            list.sort((a, b) => a.date.compareTo(b.date));
            return StatementData(list, d.supplierBalance(s.id));
          },
          onPay: (ctx) async {
            final bal = store.data.supplierBalance(s.id);
            final r = await askAmount(ctx, 'دفع لـ ${s.name}', label: 'المبلغ المدفوع', due: bal);
            if (r == null || !ctx.mounted) return;
            guard(
              ctx,
              () => store.mutate((d) => d.addSupplierPayment(s.id, r.amount, note: r.note, cashier: store.user?.username ?? '')),
              'تم تسجيل الدفعة',
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.store.data;
    final manager = widget.store.user?.isManager ?? false;
    final q = _search.text.trim().toLowerCase();
    final searching = q.length >= 2;
    final all = d.suppliers;
    final shown = searching
        ? all.where((s) => s.name.toLowerCase().contains(q) || s.phone.contains(q)).take(100).toList()
        : all.take(_recent).toList();

    Widget formField(Widget f, double w) => SizedBox(width: w, child: f);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        SectionTitle(_editing == null ? 'إضافة مورد' : 'تعديل مورد: ${_editing!.name}'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 12.0;
                final cols = box.maxWidth >= 600 ? 3 : (box.maxWidth >= 400 ? 2 : 1);
                final w = (box.maxWidth - gap * (cols - 1)) / cols;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: gap,
                      children: [
                        formField(field(_name, 'اسم المورد'), w),
                        formField(field(_phone, 'رقم الهاتف'), w),
                        if (manager)
                          formField(
                            field(_opening, 'له عندي مبلغ سابق قد ايه', number: true, hint: 'لو عليك فلوس له قبل البرنامج'),
                            w,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _save,
                          icon: Icon(_editing == null ? Icons.local_shipping_outlined : Icons.save),
                          label: Text(_editing == null ? 'إضافة المورد' : 'حفظ التعديل'),
                        ),
                        if (_editing != null) OutlinedButton(onPressed: _reset, child: const Text('إلغاء')),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        SectionTitle('الموردين (${all.length})  •  إجمالي المستحق ${egp(d.totalSupplierDebts)}'),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'بحث عن مورد',
            hintText: 'اكتب حرفين أو أكتر من الاسم أو الهاتف',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 6),
        if (all.isEmpty) const EmptyState('لا يوجد موردين بعد'),
        if (all.isNotEmpty && !searching && all.length > _recent)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'بنعرض آخر $_recent مورد. اكتب حرفين أو أكتر في البحث للوصول لباقي الموردين.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
          ),
        if (searching && shown.isEmpty) const EmptyState('مفيش مورد بالاسم ده'),
        for (final s in shown)
          _SupplierRow(
            key: ValueKey(s.id),
            store: widget.store,
            supplier: s,
            manager: manager,
            onEdit: () => _edit(s),
            onStatement: () => _openStatement(s),
            onDeleted: () {
              if (mounted && _editing?.id == s.id) _reset();
            },
          ),
      ],
    );
  }
}

/// صف مورد: بياناته والمستحق له وسداد مباشر من غير ما تفتح شاشة تانية.
class _SupplierRow extends StatefulWidget {
  const _SupplierRow({
    super.key,
    required this.store,
    required this.supplier,
    required this.manager,
    required this.onEdit,
    required this.onStatement,
    required this.onDeleted,
  });
  final PosStore store;
  final Supplier supplier;
  final bool manager;
  final VoidCallback onEdit, onStatement, onDeleted;
  @override
  State<_SupplierRow> createState() => _SupplierRowState();
}

class _SupplierRowState extends State<_SupplierRow> {
  final _pay = TextEditingController();

  @override
  void dispose() {
    _pay.dispose();
    super.dispose();
  }

  Future<void> _addDebt() async {
    final s = widget.supplier;
    final r = await askAmount(
      context,
      'إضافة دين للمورد ${s.name}',
      label: 'مبلغ الدين',
      noteLabel: 'السبب (مثلاً: مشتريات نسيت أسجل أجلها)',
    );
    if (r == null || !mounted) return;
    guard(
      context,
      () => widget.store.mutate(
        (d) => d.addSupplierDebt(s.id, r.amount, note: r.note, cashier: widget.store.user?.username ?? ''),
      ),
      'تم إضافة الدين',
    );
  }

  void _collect() {
    final v = parseNum(_pay.text);
    if (v == null) {
      toast(context, 'ادخل مبلغ الدفعة', error: true);
      return;
    }
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.addSupplierPayment(widget.supplier.id, v, cashier: widget.store.user?.username ?? ''),
      ),
      'تم تسجيل الدفعة',
    );
    if (ok) _pay.clear();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.supplier;
    final d = widget.store.data;
    final bal = d.supplierBalance(s.id);
    final owed = bal > 0.004;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            if (s.phone.isNotEmpty) Text(s.phone, style: TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor)),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'المستحق له: ', style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5)),
                  TextSpan(
                    text: owed ? egp(bal) : 'لا يوجد',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: owed ? Colors.red.shade700 : Colors.green.shade700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (owed) ...[
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: _pay,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onSubmitted: (_) => _collect(),
                      decoration: const InputDecoration(labelText: 'مبلغ الدفعة', isDense: true),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
                    onPressed: _collect,
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('دفع'),
                  ),
                  TextButton(onPressed: () => _pay.text = num2(bal), child: const Text('المبلغ كله')),
                ],
                if (widget.manager)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700),
                    onPressed: _addDebt,
                    icon: const Icon(Icons.add_circle_outline, size: 18),
                    label: const Text('إضافة دين'),
                  ),
                OutlinedButton.icon(
                  onPressed: widget.onStatement,
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('كشف حساب'),
                ),
                if (widget.manager) ...[
                  IconButton(tooltip: 'تعديل', icon: const Icon(Icons.edit, color: Colors.orange), onPressed: widget.onEdit),
                  IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () async {
                      if (await confirm(context, 'حذف المورد "${s.name}"؟')) {
                        if (!context.mounted) return;
                        final ok = guard(context, () => widget.store.mutate((d) => d.deleteSupplier(s.id)), 'تم حذف المورد');
                        if (ok) widget.onDeleted();
                      }
                    },
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ============================== المصروفات ==============================

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const _cats = ['إيجار', 'كهرباء', 'مياه', 'عمال / رواتب', 'نقل', 'صيانة', 'أخرى'];
  final _cat = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _cat.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _add() {
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.addExpense(_cat.text, parseNum(_amount.text) ?? 0, note: _note.text, cashier: widget.store.user?.username ?? ''),
      ),
      'تم تسجيل المصروف',
    );
    if (ok) {
      _cat.clear();
      _amount.clear();
      _note.clear();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.store.data;
    final manager = widget.store.user?.isManager ?? false;
    final now = DateTime.now();
    final today = d.expenses.where((e) => e.date.year == now.year && e.date.month == now.month && e.date.day == now.day);
    final month = d.expenses.where((e) => e.date.year == now.year && e.date.month == now.month);
    double sum(Iterable<Expense> l) => money(l.fold<double>(0, (a, e) => a + e.amount));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SectionTitle('تسجيل مصروف'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in _cats)
              ActionChip(label: Text(c), onPressed: () => setState(() => _cat.text = c)),
          ],
        ),
        field(_cat, 'نوع المصروف'),
        field(_amount, 'المبلغ', number: true),
        field(_note, 'ملاحظة (اختياري)', onSubmitted: (_) => _add()),
        FilledButton(onPressed: _add, child: const Text('إضافة')),
        SectionTitle('مصروفات اليوم ${egp(sum(today))} • مصروفات الشهر ${egp(sum(month))}'),
        if (d.expenses.isEmpty) const EmptyState('لا توجد مصروفات مسجلة'),
        for (final e in d.expenses.take(200))
          Card(
            child: ListTile(
              title: Text(e.category),
              subtitle: Text('${arDateTime(e.date)}${e.note.isEmpty ? '' : '\n${e.note}'}${e.cashier.isEmpty ? '' : '\nبواسطة ${e.cashier}'}'),
              isThreeLine: e.note.isNotEmpty || e.cashier.isNotEmpty,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(egp(e.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (manager)
                    IconButton(
                      icon: const Icon(Icons.delete, color: Colors.red),
                      onPressed: () async {
                        if (await confirm(context, 'حذف المصروف؟')) {
                          widget.store.mutate((d) => d.deleteExpense(e.id));
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ============================ قفل الوردية ============================

class ShiftScreen extends StatefulWidget {
  const ShiftScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  final _opening = TextEditingController();
  final _counted = TextEditingController();
  final _note = TextEditingController();
  bool _openingEdited = false;

  @override
  void dispose() {
    _opening.dispose();
    _counted.dispose();
    _note.dispose();
    super.dispose();
  }

  void _close(String cashier, double opening) {
    final counted = parseNum(_counted.text);
    if (counted == null) {
      toast(context, 'ادخل المبلغ الموجود فعلياً في الدرج', error: true);
      return;
    }
    final ok = guard(
      context,
      () => widget.store.mutate((d) => d.closeShift(cashier, opening: opening, counted: counted, note: _note.text)),
      'تم قفل الوردية',
    );
    if (ok) {
      _counted.clear();
      _note.clear();
      _openingEdited = false;
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final d = store.data;
    final user = store.user;
    if (user == null) return const EmptyState('سجل الدخول الأول');
    final manager = user.isManager;
    final last = d.lastShift(user.username);
    if (!_openingEdited) _opening.text = num2(last?.counted ?? 0);
    final opening = parseNum(_opening.text) ?? 0;
    final sm = d.shiftSummary(user.username, opening: opening);
    final counted = parseNum(_counted.text);
    Widget line(String l, String v, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(l),
              Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
            ],
          ),
        );
    final shifts = manager ? d.shifts : d.shifts.where((s) => s.cashier == user.username).toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        SectionTitle('قفل وردية: ${user.username}'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  last == null ? 'أول وردية: الحركة من البداية' : 'الحركة من آخر قفل: ${arDateTime(last.to)}',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                ),
                field(_opening, 'رصيد أول الوردية (الموجود في الدرج وقت البدء)', number: true, onChanged: (_) => setState(() => _openingEdited = true)),
                line('مبيعات (المدفوع كاش)', egp(sm.cashSales)),
                line('تحصيل من عملاء', egp(sm.collections)),
                line('مرتجعات كاش', '- ${egp(sm.refunds)}', color: Colors.red.shade700),
                line('مصروفات', '- ${egp(sm.expenses)}', color: Colors.red.shade700),
                line('دفعات للموردين', '- ${egp(sm.supplierPaid)}', color: Colors.red.shade700),
                const Divider(),
                line('المتوقع في الدرج', egp(sm.expected), bold: true),
                field(_counted, 'الموجود فعلياً في الدرج', number: true, onChanged: (_) => setState(() {})),
                if (counted != null)
                  line(
                    'الفرق',
                    '${egp(money(counted - sm.expected))} ${counted == sm.expected ? '' : (counted > sm.expected ? '(زيادة)' : '(عجز)')}',
                    color: counted == sm.expected ? Colors.green.shade700 : Colors.red.shade700,
                    bold: true,
                  ),
                field(_note, 'ملاحظة (اختياري)'),
                FilledButton.icon(
                  onPressed: () => _close(user.username, opening),
                  icon: const Icon(Icons.lock_clock),
                  label: const Text('قفل الوردية'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'ملحوظة: المشتريات النقدية من الموردين مش داخلة في حساب الدرج. سجّلها كدفعة للمورد أو كمصروف علشان تتحسب.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SectionTitle('الورديات السابقة'),
        if (shifts.isEmpty) const EmptyState('لا توجد ورديات مقفولة'),
        for (final s in shifts.take(100))
          Card(
            child: ListTile(
              title: Text('${s.cashier} • ${arDateTime(s.to)}'),
              subtitle: Text(
                'مبيعات ${egp(s.cashSales)} • تحصيل ${egp(s.collections)} • مصروفات ${egp(s.expenses + s.supplierPaid)} • مرتجع ${egp(s.refunds)}\n'
                'المتوقع ${egp(s.expected)} • الفعلي ${egp(s.counted)}${s.note.isEmpty ? '' : '\n${s.note}'}',
              ),
              isThreeLine: true,
              trailing: Text(
                s.difference == 0 ? 'مظبوط' : (s.difference > 0 ? '+${egp(s.difference)}' : egp(s.difference)),
                style: TextStyle(fontWeight: FontWeight.w800, color: s.difference == 0 ? Colors.green.shade700 : Colors.red.shade700),
              ),
            ),
          ),
      ],
    );
  }
}

// ============================== سجل النشاط ==============================

class LogScreen extends StatefulWidget {
  const LogScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final logs = widget.store.data.logs.where((l) => _q.isEmpty || '${l.user} ${l.action} ${l.details}'.contains(_q)).toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          onChanged: (v) => setState(() => _q = v.trim()),
          decoration: const InputDecoration(hintText: 'ابحث في السجل (مستخدم / عملية / تفاصيل)', prefixIcon: Icon(Icons.search)),
        ),
        const SectionTitle('سجل النشاط (آخر 500 عملية)'),
        if (logs.isEmpty) const EmptyState('لا توجد عمليات مسجلة'),
        for (final l in logs)
          Card(
            child: ListTile(
              dense: true,
              title: Text('${l.action}${l.user.isEmpty ? '' : ' • ${l.user}'}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${arDateTime(l.date)}${l.details.isEmpty ? '' : '\n${l.details}'}'),
              isThreeLine: l.details.isNotEmpty,
            ),
          ),
      ],
    );
  }
}
