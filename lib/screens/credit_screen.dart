import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../export.dart';
import '../store.dart';
import '../widgets.dart';
import 'accounts_screens.dart';

/// عميل عليه أجل: المبلغ، وتاريخ أقدم فاتورة لسه متسدّدتش (بالأقدمية FIFO)، وآخر دفعة.
class _Debtor {
  const _Debtor(this.customer, this.debt, this.oldest, this.lastPayment, {this.legacy = false});
  final Customer customer;
  final double debt;
  final DateTime? oldest, lastPayment;

  /// جزء من الدين مرحّل من فواتير اتأرشفت (أقدم من أي فاتورة موجودة).
  final bool legacy;

  int ageDays(DateTime now) => legacy ? 999 : (oldest == null ? 0 : now.difference(oldest!).inDays);
}

/// شاشة حسابات الأجل: إجمالي المديونية، العملاء المدينين مرتبين، التأخير بالأيام، وتحصيل وتذكير بضغطة.
class CreditScreen extends StatefulWidget {
  const CreditScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<CreditScreen> createState() => _CreditScreenState();
}

class _CreditScreenState extends State<CreditScreen> {
  final _search = TextEditingController();
  int _minAge = 0; // 0 = الكل، 30، 60
  bool _byAge = false; // false = الأكبر مبلغاً، true = الأقدم

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_Debtor> _debtors() {
    final d = widget.store.data;
    final out = <_Debtor>[];
    for (final c in d.customers) {
      final debt = d.customerDebt(c.id);
      if (debt <= 0.004) continue;
      // الدفعات بتسدّد الأقدم الأول، فالباقي بيتوزع على الأحدث ونوقف عند أقدم فاتورة لسه عليها حاجة.
      final credit = d.sales.where((s) => s.customerId == c.id && s.due > 0.004).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      var rem = debt;
      DateTime? oldest;
      for (final s in credit) {
        if (rem <= 0.004) break;
        rem -= s.due;
        oldest = s.date;
      }
      DateTime? last;
      for (final p in d.payments) {
        if (p.customerId == c.id && (last == null || p.date.isAfter(last))) last = p.date;
      }
      out.add(_Debtor(c, debt, oldest, last, legacy: rem > 0.004));
    }
    return out;
  }

  Future<void> _collect(Customer c) async {
    final store = widget.store;
    final debt = store.data.customerDebt(c.id);
    final r = await askAmount(context, 'تحصيل من ${c.name}', label: 'المبلغ المحصّل', due: debt);
    if (r == null || !mounted) return;
    guard(
      context,
      () => store.mutate((d) => d.addPayment(c.id, r.amount, note: r.note, cashier: store.user?.username ?? '')),
      'تم تسجيل الدفعة',
    );
  }

  void _remind(_Debtor x) {
    shareViaWhatsApp(
      context,
      pdf: null,
      fileName: '',
      text: 'مرحباً ${x.customer.name}، المتبقي عليك ${egp(x.debt)} لدى ${widget.store.data.settings.storeName}. شكراً لتعاملك معنا.',
      phone: x.customer.phone,
    );
  }

  Color _ageColor(int days) =>
      days >= 60 ? Colors.red.shade700 : (days >= 30 ? Colors.orange.shade800 : Colors.green.shade700);

  Widget _stat(String label, String value, Color color) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Column(
              children: [
                Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 4),
                FittedBox(
                  child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final all = _debtors();
    final total = money(all.fold<double>(0, (a, x) => a + x.debt));
    final overdue = money(all.where((x) => x.ageDays(now) >= 30).fold<double>(0, (a, x) => a + x.debt));
    final q = _search.text.trim().toLowerCase();
    final list = all
        .where((x) =>
            x.ageDays(now) >= _minAge &&
            (q.isEmpty || x.customer.name.toLowerCase().contains(q) || x.customer.phone.contains(q)))
        .toList()
      ..sort((a, b) => _byAge ? b.ageDays(now).compareTo(a.ageDays(now)) : b.debt.compareTo(a.debt));
    final hint = Theme.of(context).hintColor;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            _stat('إجمالي الأجل', egp(total), Colors.red.shade700),
            _stat('عملاء عليهم أجل', '${all.length}', Theme.of(context).colorScheme.primary),
            _stat('متأخر +30 يوم', egp(overdue), Colors.orange.shade800),
          ],
        ),
        field(_search, 'بحث بالاسم أو الهاتف', onChanged: (_) => setState(() {})),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(label: const Text('الكل'), selected: _minAge == 0, onSelected: (_) => setState(() => _minAge = 0)),
            ChoiceChip(label: const Text('+30 يوم'), selected: _minAge == 30, onSelected: (_) => setState(() => _minAge = 30)),
            ChoiceChip(label: const Text('+60 يوم'), selected: _minAge == 60, onSelected: (_) => setState(() => _minAge = 60)),
            ChoiceChip(
              avatar: const Icon(Icons.sort, size: 16),
              label: Text(_byAge ? 'ترتيب: الأقدم' : 'ترتيب: الأكبر مبلغاً'),
              selected: false,
              onSelected: (_) => setState(() => _byAge = !_byAge),
            ),
          ],
        ),
        SectionTitle('حسابات الأجل (${list.length})'),
        if (list.isEmpty) EmptyState(all.isEmpty ? 'مفيش أجل على أي عميل' : 'لا توجد نتائج'),
        for (final x in list)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(x.customer.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                      Text(
                        egp(x.debt),
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.red.shade700),
                      ),
                    ],
                  ),
                  if (x.customer.phone.isNotEmpty)
                    Text(x.customer.phone, style: TextStyle(fontSize: 12, color: hint)),
                  const SizedBox(height: 2),
                  Text(
                    x.legacy
                        ? 'فيه رصيد قديم من فواتير مؤرشفة'
                        : (x.oldest == null ? 'رصيد قديم' : 'متأخر من ${x.ageDays(now)} يوم'),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _ageColor(x.ageDays(now))),
                  ),
                  if (x.lastPayment != null)
                    Text('آخر دفعة: ${arDateTime(x.lastPayment!)}', style: TextStyle(fontSize: 12, color: hint)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _collect(x.customer),
                        icon: const Icon(Icons.payments, size: 18),
                        label: const Text('تحصيل'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => openCustomerStatement(context, widget.store, x.customer),
                        icon: const Icon(Icons.receipt_long, size: 18),
                        label: const Text('كشف حساب'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _remind(x),
                        icon: const Icon(Icons.share, size: 18),
                        label: const Text('تذكير واتساب'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
