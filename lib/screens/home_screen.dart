import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/responsive.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'accounts_screens.dart';
import 'analysis_screen.dart';
import 'credit_screen.dart';
import 'inventory_screen.dart';
import 'people_screens.dart';
import 'purchases_screen.dart';
import 'reports_screen.dart';
import 'sales_screen.dart';
import 'settings_screen.dart';

class _Tab {
  const _Tab(this.id, this.label, this.icon, this.build);
  final String id, label;
  final IconData icon;
  final Widget Function() build;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _tab = 'sales';
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// بيسأل مرة واحدة في كل فتحة للتطبيق (لحد ما يتحدد السماح أو المنع).
  static bool _asked = false;

  int? _lastEditingSaleNumber;

  @override
  void initState() {
    super.initState();
    _lastEditingSaleNumber = widget.store.editingSaleNumber;
    widget.store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _askNotifications());
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    super.dispose();
  }

  /// فتح تعديل فاتورة يودّي لشبكة المنتجات، وحفظه أو إلغاؤه يرجّع للفواتير.
  /// بنتحرك بس عند تغيّر حالة التعديل، فالمستخدم يقدر يتنقل بحرية أثناء التعديل.
  void _onStoreChanged() {
    final current = widget.store.editingSaleNumber;
    if (current == _lastEditingSaleNumber) return;
    final previous = _lastEditingSaleNumber;
    _lastEditingSaleNumber = current;
    if (!mounted) return;
    setState(() => _tab = current != null ? 'sales' : (previous != null ? 'reports' : _tab));
  }

  Future<void> _askNotifications() async {
    if (_asked || !mounted) return;
    final store = widget.store;
    if (!store.data.settings.alertsOn) return;
    if (await store.alerts.permission() != 'default' || !mounted) return;
    _asked = true;
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تفعيل الإشعارات'),
        content: const Text(
          'عايزين نبعتلك إشعارات لما صنف يوصل للحد الأدنى أو الحد الأقصى في المخزون. تحب تسمح بالإشعارات؟',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقًا')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('السماح')),
        ],
      ),
    );
    if (allow != true) return;
    // طلب الإذن لازم يتم من ضغطة المستخدم علشان المتصفح يقبله
    final result = await store.alerts.requestPermission();
    if (result == 'granted') {
      await store.alerts.test();
    } else if (result == 'denied' && mounted) {
      toast(context, 'الإشعارات ممنوعة. تقدر تفعّلها من إعدادات الموقع في المتصفح', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final manager = store.user?.isManager ?? false;
    final tabs = <_Tab>[
      _Tab('sales', 'المبيعات', Icons.shopping_cart, () => SalesScreen(store: store)),
      if (manager) _Tab('purchases', 'المشتريات', Icons.add_box, () => PurchasesScreen(store: store)),
      if (manager) _Tab('inventory', 'المخزون', Icons.inventory_2, () => InventoryScreen(store: store)),
      _Tab(
        'reports',
        manager ? 'التقارير' : 'الفواتير',
        Icons.description,
        () => ReportsScreen(store: store, onOpenSales: () => setState(() => _tab = 'sales')),
      ),
      if (manager) _Tab('analysis', 'تقارير المدة', Icons.bar_chart, () => AnalysisScreen(store: store)),
      _Tab('customers', 'العملاء', Icons.groups, () => CustomersScreen(store: store)),
      _Tab('credit', 'حسابات الأجل', Icons.account_balance_wallet, () => CreditScreen(store: store)),
      if (manager) _Tab('suppliers', 'الموردين', Icons.local_shipping, () => SuppliersScreen(store: store)),
      _Tab('expenses', 'المصروفات', Icons.receipt, () => ExpensesScreen(store: store)),
      _Tab('shift', 'قفل الوردية', Icons.lock_clock, () => ShiftScreen(store: store)),
      if (manager) _Tab('log', 'سجل النشاط', Icons.history, () => LogScreen(store: store)),
      // المدير: إدارة المستخدمين. أي مستخدم تاني: صفحة حسابه (تغيير كلمة المرور بتاعته بس).
      _Tab(
        'users',
        manager ? 'المستخدمين' : 'حسابي',
        Icons.person,
        () => manager ? ServerUsersScreen(store: store) : MyAccountScreen(store: store),
      ),
      if (manager) _Tab('settings', 'الإعدادات', Icons.settings, () => SettingsScreen(store: store)),
    ];
    final current = tabs.firstWhere((t) => t.id == _tab, orElse: () => tabs.first);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= Breakpoints.desktop;

    Widget nav({bool closeDrawer = false}) => _NavPanel(
          store: store,
          tabs: tabs,
          currentId: current.id,
          onSelect: (id) {
            setState(() => _tab = id);
            if (closeDrawer) _scaffoldKey.currentState?.closeDrawer();
          },
        );

    return Scaffold(
      key: _scaffoldKey,
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: Brand.navy700,
              shape: const RoundedRectangleBorder(),
              child: SafeArea(child: nav(closeDrawer: true)),
            ),
      body: Row(
        children: [
          if (wide)
            SizedBox(
              width: 256,
              child: ColoredBox(
                color: Brand.navy700,
                child: SafeArea(child: nav()),
              ),
            ),
          Expanded(
            child: Column(
              children: [
                AppHeader(
                  store: store,
                  title: current.label,
                  onMenu: wide ? null : () => _scaffoldKey.currentState?.openDrawer(),
                ),
                if (store.saveError != null)
                  Container(
                    width: double.infinity,
                    color: Colors.red,
                    padding: const EdgeInsets.all(6),
                    child: Text(
                      store.saveError!,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                if (manager && size.width >= 900 && size.height >= 650) _Stats(store: store),
                // الشاشات العريضة جداً: نحدّد عرض المحتوى (ما عدا البيع اللي بياخد المساحة كلها)
                Expanded(child: current.id == 'sales' ? current.build() : ContentFrame(child: current.build())),
                const AppFooter(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// القائمة الجانبية الكحلي (سايدبار على الديسكتوب، ودرج على الموبايل).
class _NavPanel extends StatelessWidget {
  const _NavPanel({
    required this.store,
    required this.tabs,
    required this.currentId,
    required this.onSelect,
  });
  final PosStore store;
  final List<_Tab> tabs;
  final String currentId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final manager = store.user?.isManager ?? false;
    final low = store.data.lowCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Brand.navy600.withAlpha(180))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                store.data.settings.storeName,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'نظام إدارة المبيعات والمخزون',
                style: TextStyle(
                  color: Brand.gold300,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final t in tabs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: t.id == currentId ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onSelect(t.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        child: Row(
                          children: [
                            Icon(
                              t.icon,
                              size: 18,
                              color: t.id == currentId ? Brand.gold500 : Brand.navy200,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                t.label,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: t.id == currentId ? FontWeight.w700 : FontWeight.w500,
                                  color: t.id == currentId ? Brand.navy700 : Brand.navy100,
                                ),
                              ),
                            ),
                            if (t.id == 'inventory' && low > 0)
                              Text(
                                '$low نواقص',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: t.id == currentId ? Brand.gold700 : Brand.gold300,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (manager)
          Container(
            padding: const EdgeInsets.all(16),
            color: Brand.navy800.withAlpha(180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Builder(builder: (context) {
                  final now = DateTime.now();
                  final d = store.data;
                  Widget line(String label, String value, {Color? color, bool big = false}) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: TextStyle(color: Brand.navy100, fontSize: big ? 13 : 12, fontWeight: big ? FontWeight.w700 : FontWeight.w500),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerEnd,
                                child: Text(
                                  value,
                                  style: TextStyle(color: color ?? Brand.navy100, fontSize: big ? 16 : 13, fontWeight: big ? FontWeight.w800 : FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      line('إجمالي المبيعات اليوم', egp(d.grossSalesOfDay(now))),
                      line('مرتجعات اليوم', egp(d.returnsOfDay(now)), color: d.returnsOfDay(now) > 0 ? const Color(0xFFFFB4AB) : null),
                      const Divider(height: 10, color: Brand.navy100, thickness: 0.4),
                      line('المبيعات اليوم', egp(d.salesOfDay(now)), color: Brand.gold300, big: true),
                      line('الكمية', num2(d.qtyOfDay(now))),
                    ],
                  );
                }),
              ],
            ),
          ),
      ],
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.store});
  final PosStore store;

  @override
  Widget build(BuildContext context) {
    final d = store.data;
    // مبيعات وأرباح الوردية الحالية بس (بتتصفر وتبدأ من جديد كل ما تقفل وردية).
    final shift = d.shiftTotals(store.user?.username ?? '');
    final dark = isDark(context);
    final scheme = Theme.of(context).colorScheme;

    Widget card(String title, String value, IconData icon, {bool warn = false}) => Expanded(
          child: Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: warn ? (dark ? const Color(0xFF2A2210) : Brand.gold50) : scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: warn ? Brand.gold200 : (dark ? Brand.darkBorder : Brand.navy100),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          value,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: warn ? Brand.gold700 : scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: warn ? Brand.gold200.withAlpha(110) : scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: Brand.gold500, size: 22),
                ),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          card('مبيعات الوردية', egp(shift.sales), Icons.attach_money),
          card('أرباح الوردية', egp(shift.profit), Icons.trending_up),
          card('عدد المنتجات', '${d.products.length}', Icons.inventory_2),
          card('تحذير مخزون منخفض', '${d.lowCount}', Icons.warning_amber, warn: true),
        ],
      ),
    );
  }
}
