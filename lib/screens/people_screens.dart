import 'package:flutter/material.dart';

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
  Customer? _editing;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
        _editing = null;
        _name.clear();
        _phone.clear();
      });

  void _save() {
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.saveCustomer(
          Customer(
            id: _editing?.id ?? d.newId(),
            name: _name.text.trim(),
            phone: _phone.text.trim(),
          ),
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
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SectionTitle('إضافة / تعديل عميل'),
        field(_name, 'اسم العميل'),
        field(_phone, 'رقم الهاتف', onSubmitted: (_) => _save()),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(onPressed: _save, child: const Text('حفظ')),
            if (_editing != null) OutlinedButton(onPressed: _reset, child: const Text('إلغاء')),
          ],
        ),
        SectionTitle('قائمة العملاء (إجمالي الديون ${egp(d.totalCustomerDebts)})'),
        if (d.customers.isEmpty) const EmptyState('لا يوجد عملاء بعد'),
        for (final c in d.customers)
          Card(
            child: ListTile(
              onTap: () => openCustomerStatement(context, widget.store, c),
              title: Text(c.name),
              subtitle: Text(
                '${c.phone}  •  إجمالي المشتريات: ${egp(d.customerTotal(c.id))}'
                '${d.customerDebt(c.id) > 0 ? '\nمديونية: ${egp(d.customerDebt(c.id))}' : ''}',
                style: TextStyle(color: d.customerDebt(c.id) > 0 ? Colors.red.shade700 : null),
              ),
              isThreeLine: d.customerDebt(c.id) > 0,
              trailing: manager
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'كشف حساب',
                          icon: const Icon(Icons.receipt_long),
                          onPressed: () => openCustomerStatement(context, widget.store, c),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit, color: Colors.orange),
                          onPressed: () => setState(() {
                            _editing = c;
                            _name.text = c.name;
                            _phone.text = c.phone;
                          }),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () async {
                            if (await confirm(
                              context,
                              'حذف العميل "${c.name}"؟',
                            )) {
                              if (!context.mounted) return;
                              final ok = guard(context, () => widget.store.mutate((d) => d.deleteCustomer(c.id)), 'تم حذف العميل');
                              if (ok && mounted && _editing?.id == c.id) _reset();
                            }
                          },
                        ),
                      ],
                    )
                  : null,
            ),
          ),
      ],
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
                field(name, 'اسم المستخدم (إنجليزي)'),
                field(pass, 'كلمة المرور (6 على الأقل)', password: true),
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
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'ملحوظة: كل مستخدم بيغيّر كلمة مروره بنفسه من الإعدادات. لو موظف نسيها، أوقف حسابه واعمل له حساب جديد باسم تاني.',
            style: TextStyle(color: Colors.grey),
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
            field(next, 'كلمة المرور الجديدة (6 على الأقل)', password: true),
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
