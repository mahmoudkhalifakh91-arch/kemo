import 'dart:async';

import 'package:flutter/material.dart';

import 'alerts.dart' show limitText;
import 'core/format.dart';
import 'core/models.dart';
import 'core/pos_data.dart';
import 'store.dart';
import 'theme.dart';
import 'screens/sync_badge.dart';
import 'core/responsive.dart';

void toast(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}

/// ينفذ العملية ويعرض رسالة الخطأ لو فشلت.
bool guard(BuildContext context, void Function() action, [String? success]) {
  try {
    action();
    if (success != null) toast(context, success);
    return true;
  } on PosException catch (e) {
    toast(context, e.message, error: true);
    return false;
  }
}

Future<bool> confirm(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    ) ??
    false;

/// حقل أرقام بيحدد قيمته كلها أول ما يتضغط عليه أو ياخد التركيز، فالكتابة أو
/// المسح يستبدل الرقم القديم علطول من غير ما المستخدم يحرّك المؤشر لآخر الرقم.
class NumberTextField extends StatefulWidget {
  const NumberTextField({
    super.key,
    required this.controller,
    this.decoration,
    this.onChanged,
    this.onSubmitted,
    this.style,
    this.autofocus = false,
    this.decimal = true,
    this.textInputAction,
  });

  final TextEditingController controller;
  final InputDecoration? decoration;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextStyle? style;
  final bool autofocus;
  final bool decimal;
  final TextInputAction? textInputAction;

  @override
  State<NumberTextField> createState() => _NumberTextFieldState();
}

class _NumberTextFieldState extends State<NumberTextField> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) _selectAll();
  }

  void _selectAll() {
    // بعد ما Flutter يحط المؤشر مكان الضغطة، نرجّع التحديد للرقم كله.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focusNode.hasFocus) return;
      final text = widget.controller.text;
      if (text.isEmpty) return;
      widget.controller.selection = TextSelection(baseOffset: 0, extentOffset: text.length);
    });
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
        textInputAction: widget.textInputAction,
        onTap: _selectAll,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: widget.style,
        decoration: widget.decoration,
      );
}

Widget field(
  TextEditingController c,
  String label, {
  bool number = false,
  bool password = false,
  bool autofocus = false,
  ValueChanged<String>? onSubmitted,
  ValueChanged<String>? onChanged,
  Widget? suffix,
  String? hint,
}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: number
          ? NumberTextField(
              controller: c,
              autofocus: autofocus,
              onSubmitted: onSubmitted,
              onChanged: onChanged,
              decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix),
            )
          : TextField(
              controller: c,
              obscureText: password,
              autofocus: autofocus,
              onSubmitted: onSubmitted,
              onChanged: onChanged,
              decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix),
            ),
    );

Widget dropdown<T>({
  required String label,
  required T value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            items: items,
            onChanged: onChanged,
            isExpanded: true,
            isDense: true,
          ),
        ),
      ),
    );

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: Brand.gold500,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(text, style: TextStyle(color: Theme.of(context).hintColor)),
        ),
      );
}

/// شريط عنوان كحلي بأيقونة دهبي (زي هيدر السلة والمودال في كاشير السباكة).
class PanelHeader extends StatelessWidget {
  const PanelHeader({super.key, required this.icon, required this.title, this.trailing});
  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        color: isDark(context) ? Brand.navy600 : Brand.navy700,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 18, color: Brand.gold300),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// الهيدر الثابت: لوجو Khalifa Tech + عنوان القسم + خط دهبي سفلي.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key, required this.store, this.title, this.onMenu});
  final PosStore store;
  final String? title;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 700;
    final phone = width < Breakpoints.phone;
    final fullLogo = width >= Breakpoints.compactLogo;
    final scheme = Theme.of(context).colorScheme;
    final dark = store.data.settings.darkMode;
    void toggleTheme() => store.mutate((d) => d.settings.darkMode = !d.settings.darkMode);
    final alertCount = store.data.lowCount + store.data.highProducts.length;

    final alertsButton = IconButton(
      tooltip: 'تنبيهات المخزون',
      onPressed: () => showAlertsDialog(context, store),
      icon: Badge.count(
        count: alertCount,
        isLabelVisible: alertCount > 0,
        child: Icon(Icons.notifications_outlined, color: scheme.primary),
      ),
    );

    return Material(
      color: scheme.surface,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Brand.gold500, width: 2)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 6, vertical: 6),
            child: Row(
              children: [
                if (onMenu != null)
                  IconButton(
                    tooltip: 'القائمة',
                    onPressed: onMenu,
                    icon: Icon(Icons.menu, color: scheme.primary),
                  ),
                // خلفية بيضاء ثابتة علشان اللوجو يبان في الوضع الليلي.
                // على الموبايل الضيق بنستخدم أيقونة صغيرة علشان العنوان ياخد مساحته.
                if (fullLogo) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Image.asset('assets/logo.png', height: wide ? 40 : 28),
                  ),
                  const SizedBox(width: 10),
                  Container(width: 1, height: 24, color: Brand.gold400),
                  const SizedBox(width: 10),
                ] else ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.asset('assets/icon.png', height: 28, width: 28, cacheWidth: 96),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title ?? store.data.settings.storeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: wide ? 18 : 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
                if (wide) const _Clock(),
                SyncBadge(store: store),
                if (phone) ...[
                  if (store.user != null) alertsButton,
                  // على الموبايل: الوضع الليلي وتسجيل الخروج في قائمة واحدة علشان الشريط ميزدحمش
                  PopupMenuButton<String>(
                    tooltip: 'المزيد',
                    icon: Icon(Icons.more_vert, color: scheme.primary),
                    onSelected: (v) {
                      if (v == 'theme') toggleTheme();
                      if (v == 'logout') store.logout();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'theme', child: Text(dark ? 'الوضع الفاتح' : 'الوضع الليلي')),
                      if (store.user != null) const PopupMenuItem(value: 'logout', child: Text('تسجيل خروج')),
                    ],
                  ),
                ] else ...[
                  IconButton(
                    tooltip: 'تبديل الوضع',
                    onPressed: toggleTheme,
                    icon: Icon(dark ? Icons.light_mode : Icons.dark_mode, color: scheme.primary),
                  ),
                  if (store.user != null) alertsButton,
                  if (store.user != null)
                    IconButton(
                      tooltip: 'تسجيل خروج',
                      onPressed: store.logout,
                      icon: const Icon(Icons.logout, color: Colors.red),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );
  @override
  void initState() {
    super.initState();
    _timer; // بدء المؤقت
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text(arClock(DateTime.now()), style: const TextStyle(fontSize: 12)),
      );
}

class AppFooter extends StatelessWidget {
  const AppFooter({super.key});
  @override
  Widget build(BuildContext context) => isShortScreen(context)
      ? const SizedBox.shrink() // موبايل بالعرض: نوفّر المساحة
      : _footer(context);

  Widget _footer(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Text(
            '© Khalifa Tech | جميع الحقوق محفوظة',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor),
          ),
        ),
      );
}

/// نافذة تنبيهات المخزون: الأصناف اللي وصلت للحد الأدنى أو الحد الأقصى.
Future<void> showAlertsDialog(BuildContext context, PosStore store) => showDialog<void>(
      context: context,
      builder: (ctx) {
        final low = store.data.lowProducts, high = store.data.highProducts;
        Widget tile(Product p, double limit, String label, Color c) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('المتوفر: ${p.stockText}  •  $label: ${limitText(p, limit)}'),
              trailing: Icon(Icons.circle, size: 12, color: c),
            );
        return AlertDialog(
          title: const Text('تنبيهات المخزون'),
          content: SizedBox(
            width: 440,
            child: (low.isEmpty && high.isEmpty)
                ? const Padding(padding: EdgeInsets.all(12), child: Text('لا توجد تنبيهات حالياً'))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      if (low.isNotEmpty) ...[
                        Text('وصلت للحد الأدنى (${low.length})', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.red.shade700)),
                        for (final p in low) tile(p, p.minStock, 'الحد الأدنى', Colors.red.shade600),
                        const SizedBox(height: 8),
                      ],
                      if (high.isNotEmpty) ...[
                        Text('وصلت للحد الأقصى (${high.length})', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.blue.shade700)),
                        for (final p in high) tile(p, p.maxStock, 'الحد الأقصى', Colors.blue.shade600),
                      ],
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        );
      },
    );
