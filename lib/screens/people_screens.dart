import 'package:flutter/material.dart';

import '../config.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/pos_data.dart' show PosException;
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'accounts_screens.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _page = TextEditingController();
  final _limit = TextEditingController();
  final _opening = TextEditingController();
  final _search = TextEditingController();
  Customer? _editing;

  /// بدون بحث بنعرض آخر عملاء بس (علشان الشاشة تفضل خفيفة لو العملاء كتير).
  static const _recent = 30;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _page.dispose();
    _limit.dispose();
    _opening.dispose();
    _search.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
        _editing = null;
        _name.clear();
        _phone.clear();
        _page.clear();
        _limit.clear();
        _opening.clear();
      });

  void _edit(Customer c) => setState(() {
        _editing = c;
        _name.text = c.name;
        _phone.text = c.phone;
        _page.text = c.page;
        _limit.text = c.creditLimit > 0 ? num2(c.creditLimit) : '';
        _opening.text = c.openingBalance > 0 ? num2(c.openingBalance) : '';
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
        (d) => d.saveCustomer(
          Customer(
            id: old?.id ?? d.newId(),
            name: _name.text.trim(),
            phone: _phone.text.trim(),
            page: _page.text.trim(),
            // الحد الأقصى والمديونية السابقة للمدير بس
            creditLimit: manager ? _amount(_limit) : (old?.creditLimit ?? 0),
            openingBalance: manager ? _amount(_opening) : (old?.openingBalance ?? 0),
          ),
          setOpening: manager,
        ),
      ),
      'تم حفظ العميل',
    );
    if (ok) _reset();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.store.data;
    final manager = widget.store.user?.isManager ?? false;
    final q = _search.text.trim().toLowerCase();
    final searching = q.length >= 2;
    final all = d.customers;
    final shown = searching
        ? all
            .where((c) => c.name.toLowerCase().contains(q) || c.phone.contains(q) || c.page.toLowerCase().contains(q))
            .take(100)
            .toList()
        : all.take(_recent).toList();

    Widget formField(Widget f, double w) => SizedBox(width: w, child: f);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        SectionTitle(_editing == null ? 'إضافة عميل' : 'تعديل عميل: ${_editing!.name}'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 12.0;
                final cols = box.maxWidth >= 760 ? 3 : (box.maxWidth >= 480 ? 2 : 1);
                final w = (box.maxWidth - gap * (cols - 1)) / cols;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: gap,
                      children: [
                        formField(field(_name, 'اسم العميل'), w),
                        formField(field(_phone, 'رقم الهاتف'), w),
                        formField(field(_page, 'رقم الصفحة (في الدفتر)'), w),
                        if (manager) ...[
                          formField(
                            field(_opening, 'مديونية سابقة على العميل', number: true, hint: 'لو عليه فلوس قبل البرنامج'),
                            w,
                          ),
                          formField(
                            field(_limit, 'الحد الأقصى للدين', number: true, hint: 'فاضي = من غير حد'),
                            w,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _save,
                          icon: Icon(_editing == null ? Icons.person_add_alt_1 : Icons.save),
                          label: Text(_editing == null ? 'إضافة العميل' : 'حفظ التعديل'),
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
        SectionTitle('العملاء (${all.length})  •  إجمالي الديون ${egp(d.totalCustomerDebts)}'),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'بحث عن عميل',
            hintText: 'اكتب حرفين أو أكتر من الاسم أو الهاتف أو رقم الصفحة',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 6),
        if (all.isEmpty) const EmptyState('لا يوجد عملاء بعد'),
        if (all.isNotEmpty && !searching && all.length > _recent)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'بنعرض آخر $_recent عميل. اكتب حرفين أو أكتر في البحث للوصول لباقي العملاء.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
          ),
        if (searching && shown.isEmpty) const EmptyState('مفيش عميل بالاسم ده'),
        for (final c in shown)
          _CustomerRow(
            key: ValueKey(c.id),
            store: widget.store,
            customer: c,
            manager: manager,
            onEdit: () => _edit(c),
            onDeleted: () {
              if (mounted && _editing?.id == c.id) _reset();
            },
          ),
      ],
    );
  }
}

/// صف عميل: بياناته والمديونية وسداد مباشر من غير ما تفتح شاشة تانية.
class _CustomerRow extends StatefulWidget {
  const _CustomerRow({
    super.key,
    required this.store,
    required this.customer,
    required this.manager,
    required this.onEdit,
    required this.onDeleted,
  });
  final PosStore store;
  final Customer customer;
  final bool manager;
  final VoidCallback onEdit, onDeleted;
  @override
  State<_CustomerRow> createState() => _CustomerRowState();
}

class _CustomerRowState extends State<_CustomerRow> {
  final _pay = TextEditingController();

  @override
  void dispose() {
    _pay.dispose();
    super.dispose();
  }

  void _collect() {
    final v = parseNum(_pay.text);
    if (v == null) {
      toast(context, 'ادخل مبلغ السداد', error: true);
      return;
    }
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.addPayment(widget.customer.id, v, cashier: widget.store.user?.username ?? ''),
      ),
      'تم تسجيل السداد',
    );
    if (ok) _pay.clear();
  }

  Future<void> _addDebt() async {
    final c = widget.customer;
    final r = await askAmount(
      context,
      'إضافة دين على ${c.name}',
      label: 'مبلغ الدين',
      noteLabel: 'السبب (مثلاً: فاتورة نسيت أسجل أجلها)',
    );
    if (r == null || !mounted) return;
    guard(
      context,
      () => widget.store.mutate(
        (d) => d.addDebt(c.id, r.amount, note: r.note, cashier: widget.store.user?.username ?? ''),
      ),
      'تم إضافة الدين',
    );
  }

  Widget _kv(String k, String v, {Color? color}) => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$k: ', style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5)),
            TextSpan(text: v, style: TextStyle(fontWeight: FontWeight.w700, color: color, fontSize: 13.5)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    final d = widget.store.data;
    final debt = d.customerDebt(c.id);
    final owes = debt > 0.004;
    final subtitle = [
      if (c.phone.isNotEmpty) c.phone,
      if (c.page.isNotEmpty) 'صفحة ${c.page}',
    ].join('  •  ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            if (subtitle.isNotEmpty)
              Text(subtitle, style: TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 18,
              runSpacing: 4,
              children: [
                _kv('على العميل', owes ? egp(debt) : 'لا يوجد', color: owes ? Colors.red.shade700 : Colors.green.shade700),
                if (c.creditLimit > 0) _kv('الحد الأقصى', egp(c.creditLimit)),
                _kv('إجمالي المشتريات', egp(d.customerTotal(c.id))),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (owes) ...[
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: _pay,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onSubmitted: (_) => _collect(),
                      decoration: const InputDecoration(labelText: 'مبلغ السداد', isDense: true),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
                    onPressed: _collect,
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('سداد'),
                  ),
                  TextButton(
                    onPressed: () => _pay.text = num2(debt),
                    child: const Text('المبلغ كله'),
                  ),
                ],
                if (widget.manager)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700),
                    onPressed: _addDebt,
                    icon: const Icon(Icons.add_circle_outline, size: 18),
                    label: const Text('إضافة دين'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => openCustomerStatement(context, widget.store, c),
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('كشف حساب'),
                ),
                if (widget.manager) ...[
                  IconButton(
                    tooltip: 'تعديل',
                    icon: const Icon(Icons.edit, color: Colors.orange),
                    onPressed: widget.onEdit,
                  ),
                  IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () async {
                      if (await confirm(context, 'حذف العميل "${c.name}"؟')) {
                        if (!context.mounted) return;
                        final ok = guard(context, () => widget.store.mutate((d) => d.deleteCustomer(c.id)), 'تم حذف العميل');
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

/// إدارة المستخدمين: المدير بس هو اللي يشوف الشاشة دي ويضيف / يعدّل / يحذف.
class UsersScreen extends StatelessWidget {
  const UsersScreen({super.key, required this.store});
  final PosStore store;

  void _open(BuildContext context, [AppUser? u]) => showDialog<void>(
        context: context,
        builder: (_) => _UserDialog(store: store, user: u),
      );

  @override
  Widget build(BuildContext context) {
    final users = store.data.users;
    final dark = isDark(context);
    final hint = Theme.of(context).hintColor;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(child: SectionTitle('المستخدمون (${users.length})')),
            FilledButton.icon(
              onPressed: () => _open(context),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('إضافة مستخدم'),
            ),
          ],
        ),
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: dark ? Brand.navy800 : Brand.navy50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: dark ? Brand.darkBorder : Brand.navy100),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 18, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'المدير: كل الصلاحيات (المخزون والمشتريات والتقارير والمستخدمين والإعدادات).\n'
                  'الموظف: البيع والفواتير والعملاء فقط، ومش بيشوف الأرباح.',
                  style: TextStyle(fontSize: 12.5, height: 1.6),
                ),
              ),
            ],
          ),
        ),
        for (final u in users)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: u.isManager ? Brand.gold400 : Brand.navy500,
                    child: Text(
                      u.username.isEmpty ? '?' : String.fromCharCode(u.username.runes.first).toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: u.isManager ? Brand.navy900 : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                u.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (u.id == store.user?.id) ...[
                              const SizedBox(width: 6),
                              Text('(أنت)', style: TextStyle(fontSize: 12, color: hint)),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                          decoration: BoxDecoration(
                            color: (u.isManager ? Brand.gold500 : Brand.navy500).withAlpha(30),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            u.role,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: u.isManager ? Brand.gold700 : Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'تعديل',
                    icon: const Icon(Icons.edit, color: Colors.orange),
                    onPressed: () => _open(context, u),
                  ),
                  if (u.id != store.user?.id)
                    IconButton(
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete, color: Colors.red),
                      onPressed: () async {
                        if (await confirm(context, 'هل تريد حذف المستخدم ${u.username}؟') && context.mounted) {
                          guard(
                            context,
                            () => store.mutate((d) => d.deleteUser(u.id)),
                            'تم حذف المستخدم',
                          );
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

class _UserDialog extends StatefulWidget {
  const _UserDialog({required this.store, this.user});
  final PosStore store;
  final AppUser? user;
  @override
  State<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<_UserDialog> {
  late final _name = TextEditingController(text: widget.user?.username);
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  late String _role = widget.user?.role ?? roleEmployee;
  bool _show = false;

  @override
  void dispose() {
    _name.dispose();
    _pass.dispose();
    _pass2.dispose();
    super.dispose();
  }

  void _save() {
    if (_pass.text != _pass2.text) {
      toast(context, 'كلمتا المرور غير متطابقتين', error: true);
      return;
    }
    final ok = guard(
      context,
      () => widget.store.saveUser(
        existing: widget.user,
        name: _name.text,
        password: _pass.text,
        role: _role,
      ),
      widget.user == null ? 'تمت إضافة المستخدم' : 'تم حفظ التعديلات',
    );
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.user != null;
    final eye = IconButton(
      tooltip: _show ? 'إخفاء' : 'إظهار',
      icon: Icon(_show ? Icons.visibility_off : Icons.visibility, size: 20),
      onPressed: () => setState(() => _show = !_show),
    );
    return AlertDialog(
      title: Text(editing ? 'تعديل المستخدم' : 'إضافة مستخدم جديد'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field(_name, 'اسم المستخدم'),
              field(
                _pass,
                editing ? 'كلمة مرور جديدة (اتركها فارغة بدون تغيير)' : 'كلمة المرور',
                password: !_show,
                suffix: eye,
              ),
              field(
                _pass2,
                'تأكيد كلمة المرور',
                password: !_show,
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 8),
              const Text('الصلاحية', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: roleEmployee, icon: Icon(Icons.badge_outlined), label: Text(roleEmployee)),
                  ButtonSegment(value: roleManager, icon: Icon(Icons.admin_panel_settings_outlined), label: Text(roleManager)),
                ],
                selected: {_role},
                onSelectionChanged: (s) => setState(() => _role = s.first),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _save, child: Text(editing ? 'حفظ' : 'إضافة')),
      ],
    );
  }
}

/// إدارة المستخدمين على السيرفر (Firebase). محتاجة نت.
class ServerUsersScreen extends StatefulWidget {
  const ServerUsersScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<ServerUsersScreen> createState() => _ServerUsersScreenState();
}

class _ServerUsersScreenState extends State<ServerUsersScreen> {
  List<Map<String, dynamic>> _users = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = widget.store.auth;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (auth == null) throw PosException('خدمة تسجيل الدخول غير متاحة');
      final users = await auth.listUsers();
      if (mounted) setState(() => _users = users);
    } on PosException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Map<String, dynamic> body, String success) async {
    try {
      await widget.store.auth!.manageUser(body);
      if (!mounted) return;
      toast(context, success);
      await _load();
    } on PosException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    }
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final pass = TextEditingController();
    var role = 'employee';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => AlertDialog(
          title: const Text('إضافة مستخدم جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                field(name, offlineMode ? 'اسم المستخدم' : 'اسم المستخدم (إنجليزي)'),
                field(pass, offlineMode ? 'كلمة المرور (4 على الأقل)' : 'كلمة المرور (6 على الأقل)', password: true),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'employee', label: Text(roleEmployee)),
                    ButtonSegment(value: 'manager', label: Text(roleManager)),
                  ],
                  selected: {role},
                  onSelectionChanged: (s) => setDialog(() => role = s.first),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('إضافة')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      {'action': 'create', 'username': name.text, 'password': pass.text, 'role': role},
      'تمت إضافة المستخدم',
    );
  }

  /// المدير يغيّر كلمة مرور موظف (نسخة الأوفلاين بس).
  Future<void> _resetPassword(String id, String username) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('كلمة مرور جديدة لـ $username'),
        content: field(pass, 'كلمة المرور الجديدة (4 على الأقل)', password: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run({'action': 'reset', 'id': id, 'password': pass.text}, 'تم تغيير كلمة المرور');
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.store.auth?.currentUid;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(child: SectionTitle('المستخدمون (${_users.length})')),
            IconButton(tooltip: 'تحديث', onPressed: _load, icon: const Icon(Icons.refresh)),
            FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('إضافة مستخدم'),
            ),
          ],
        ),
        if (_loading) const Center(child: CircularProgressIndicator()),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        for (final u in _users)
          Card(
            child: ListTile(
              title: Text('${u['username']}${u['id'] == myId ? ' (أنت)' : ''}'),
              subtitle: Text(
                '${u['role'] == 'manager' ? roleManager : roleEmployee}${u['active'] == true ? '' : ' - موقوف'}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (u['id'] == myId)
                    IconButton(
                      tooltip: 'تغيير كلمة المرور',
                      icon: const Icon(Icons.key, color: Colors.orange),
                      onPressed: () => changeMyPasswordDialog(context, widget.store),
                    ),
                  if (u['id'] != myId && offlineMode)
                    IconButton(
                      tooltip: 'تغيير كلمة المرور',
                      icon: const Icon(Icons.key, color: Colors.orange),
                      onPressed: () => _resetPassword('${u['id']}', '${u['username']}'),
                    ),
                  if (u['id'] != myId)
                    Switch(
                      value: u['active'] == true,
                      onChanged: (v) => _run(
                        {'action': 'active', 'id': u['id'], 'active': v},
                        v ? 'تم تفعيل الحساب' : 'تم إيقاف الحساب',
                      ),
                    ),
                  if (u['id'] != myId)
                    IconButton(
                      tooltip: 'حذف المستخدم',
                      icon: const Icon(Icons.delete, color: Colors.red),
                      onPressed: () async {
                        if (await confirm(context, 'هل متأكد انك عايز تحذف المستخدم \"${u['username']}\"؟ مش هيقدر يدخل التطبيق تاني.')) {
                          await _run({'action': 'delete', 'id': u['id']}, 'تم حذف المستخدم');
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            offlineMode
                ? 'ملحوظة: المستخدمين محفوظين على الجهاز ده بس. تقدر تغيّر كلمة مرور أي موظف بزرار المفتاح.'
                : 'ملحوظة: كل مستخدم بيغيّر كلمة مروره بنفسه من الإعدادات. لو موظف نسيها، أوقف حسابه واعمل له حساب جديد باسم تاني.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      ],
    );
  }
}

/// صفحة حساب المستخدم (لغير المدير): بياناته وتغيير كلمة المرور بتاعته بس.
class MyAccountScreen extends StatelessWidget {
  const MyAccountScreen({super.key, required this.store});
  final PosStore store;

  @override
  Widget build(BuildContext context) {
    final user = store.user;
    final name = user?.username ?? '';
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SectionTitle('حسابي'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: Brand.navy500,
                      child: Text(
                        name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          Text(
                            user?.isManager ?? false ? roleManager : roleEmployee,
                            style: TextStyle(color: Theme.of(context).hintColor),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (store.auth == null)
                  Text(
                    'تغيير كلمة المرور مش متاح دلوقتي (خدمة تسجيل الدخول غير متاحة).',
                    style: TextStyle(color: Theme.of(context).hintColor),
                  )
                else
                  FilledButton.icon(
                    onPressed: () => changeMyPasswordDialog(context, store),
                    icon: const Icon(Icons.key),
                    label: const Text('تغيير كلمة المرور'),
                  ),
                const SizedBox(height: 10),
                Text(
                  'تقدر تغيّر كلمة المرور بتاعتك بس. لو نسيتها كلّم المدير.',
                  style: TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// تغيير كلمة مرور المستخدم الحالي (بتطلب كلمة المرور الحالية).
Future<void> changeMyPasswordDialog(BuildContext context, PosStore store) async {
  final auth = store.auth;
  if (auth == null) return;
  final current = TextEditingController();
  final next = TextEditingController();
  final again = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('تغيير كلمة المرور'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field(current, 'كلمة المرور الحالية', password: true),
            field(next, offlineMode ? 'كلمة المرور الجديدة (4 على الأقل)' : 'كلمة المرور الجديدة (6 على الأقل)', password: true),
            field(again, 'تأكيد كلمة المرور الجديدة', password: true),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  if (next.text != again.text) {
    toast(context, 'كلمتين المرور مش زي بعض', error: true);
    return;
  }
  try {
    await auth.changeMyPassword(current.text, next.text);
    if (context.mounted) toast(context, 'تم تغيير كلمة المرور');
  } on PosException catch (e) {
    if (context.mounted) toast(context, e.message, error: true);
  }
}
