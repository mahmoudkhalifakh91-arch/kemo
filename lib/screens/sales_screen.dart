import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../platform_stub.dart' if (dart.library.js_interop) '../platform_web.dart' as platform;
import '../invoice/invoice_preview.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'bulk_dialog.dart';
import 'sales_desk.dart';
import 'unit_dialog.dart';
import '../core/responsive.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  String? _category; // null = كل الأصناف
  bool _desk = true; // التصميم ذو الثلاث أقسام على الشاشات العريضة

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(Product p) {
    if (p.isBulk) {
      showBulkDialog(context, widget.store, p);
    } else if (p.hasUnits) {
      showUnitDialog(context, widget.store, p);
    } else {
      guard(context, () => widget.store.addToCart(p.id));
    }
  }

  /// قارئ الباركود USB بيكتب الكود وبعده Enter
  void _onSubmit(String value) {
    final code = value.trim();
    if (code.isEmpty) return;
    final matches = widget.store.data.products.where((p) => p.barcode == code || p.units.any((u) => u.barcode == code));
    if (matches.isNotEmpty) {
      final p = matches.first;
      final hit = p.hasUnits ? p.sellUnits.where((u) => u.barcode == code && !u.isBase).firstOrNull : null;
      if (hit != null) {
        // باركود وحدة معيّنة (القاروصة مثلاً): تتضاف مباشرة
        guard(context, () => widget.store.addUnitLine(p, hit, 1));
      } else {
        _add(p);
      }
      _search.clear();
      setState(() {});
    }
    _focus.requestFocus();
  }

  /// تسجيل البيع فعلاً. بيرجّع الفاتورة أو null لو فشل.
  Sale? _commit(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) {
    try {
      final sale = widget.store.checkout(
        discount: discount,
        customerId: customerId,
        customerName: name,
        customerPhone: phone,
        paid: paid,
        paymentMethod: payMethod,
        note: note,
      );
      toast(context, 'اكتملت عملية البيع');
      return sale;
    } catch (e) {
      toast(context, '$e', error: true);
      return null;
    }
  }

  /// طباعة: يسجّل البيع ويفتح الطباعة.
  Future<void> _checkout(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) async {
    final sale = _commit(discount, customerId, name, phone, paid, payMethod, note);
    if (sale == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => InvoicePreview(store: widget.store, sale: sale, autoPrint: true)),
    );
  }

  /// حفظ بدون طباعة.
  void _saveOnly(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) {
    _commit(discount, customerId, name, phone, paid, payMethod, note);
  }

  /// معاينة قبل الحفظ: مفيش بيع بيتسجّل غير من زراري الطباعة / الحفظ جوه المعاينة.
  Future<void> _preview(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) async {
    final Sale draft;
    try {
      draft = widget.store.previewCheckout(
        discount: discount,
        customerId: customerId,
        customerName: name,
        customerPhone: phone,
        paid: paid,
        paymentMethod: payMethod,
        note: note,
      );
    } catch (e) {
      toast(context, '$e', error: true);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreview(
          store: widget.store,
          sale: draft,
          onCommit: () async => _commit(discount, customerId, name, phone, paid, payMethod, note),
        ),
      ),
    );
  }

  Widget _pill(String label, bool selected, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: selected ? scheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(Product p) {
    final scheme = Theme.of(context).colorScheme;
    final out = p.stock <= 0;
    final stockColor = (out || p.isLow) ? Colors.red.shade600 : Colors.green.shade700;
    final hint = Theme.of(context).hintColor;

    Widget badge(String text, Color bg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
        );

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: out ? null : () => _add(p),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 84,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProductImage(image: p.image, radius: 0),
                  if (out)
                    Container(
                      color: Colors.black54,
                      alignment: Alignment.center,
                      child: const Text(
                        'نفدت الكمية',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                      ),
                    ),
                  if (p.category.isNotEmpty)
                    PositionedDirectional(
                      top: 6,
                      start: 6,
                      end: 6,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: badge(p.category, Brand.navy700.withAlpha(215)),
                      ),
                    ),
                  if (!out && p.isLow)
                    PositionedDirectional(
                      bottom: 6,
                      end: 6,
                      child: badge('مخزون منخفض', Colors.red.shade600),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.3),
                    ),
                    if (p.partLine.isNotEmpty)
                      Text(
                        p.partLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: hint),
                      ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: p.isBulk
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${p.bagName}: ${egp(p.bagPrice)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    Text(
                                      'كيلو: ${egp(p.sellPrice)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11.5, color: hint),
                                    ),
                                  ],
                                )
                              : p.hasUnits
                                  ? Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        for (final u in p.sellUnits.reversed.take(3))
                                          Text(
                                            '${u.name}: ${egp(u.price)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: u.isBase
                                                ? TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: scheme.primary)
                                                : TextStyle(fontSize: 11.5, color: hint),
                                          ),
                                      ],
                                    )
                                  : Text(
                                  p.isMeter ? '${egp(p.sellPrice)} / متر' : (p.isKilo ? '${egp(p.sellPrice)} / كجم' : egp(p.sellPrice)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                                ),
                        ),
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: out ? Theme.of(context).disabledColor : scheme.primary,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            p.isBulk ? Icons.scale : (p.hasUnits ? Icons.layers : Icons.add_shopping_cart),
                            size: 16,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      out ? 'نفدت الكمية' : 'متوفر: ${p.stockShort}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: stockColor),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _products() {
    final all = widget.store.data.products;
    final q = _search.text.trim().toLowerCase();
    final categories = <String>{
      for (final p in all)
        if (p.category.isNotEmpty) p.category,
    }.toList();
    if (_category != null && !categories.contains(_category)) _category = null;
    final list = all
        .where(
          (p) =>
              (_category == null || p.category == _category) &&
              p.searchText.contains(q),
        )
        .toList();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Card(
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _search,
                  focusNode: _focus,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: _onSubmit,
                  decoration: InputDecoration(
                    hintText: 'ابحث عن منتج أو امسح الباركود...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: platform.canScanBarcode
                        ? IconButton(
                            tooltip: 'مسح الباركود بالكاميرا',
                            icon: const Icon(Icons.qr_code_scanner),
                            onPressed: () async {
                              final code = await platform.scanBarcode();
                              if (code == null || !mounted) return;
                              _search.text = code;
                              _onSubmit(code);
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _pill('كل الأصناف', _category == null, () => setState(() => _category = null)),
                          for (final c in categories) _pill(c, _category == c, () => setState(() => _category = c)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const EmptyState('لا توجد منتجات')
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: scaledExtent(context, 232),
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: list.length,
                  itemBuilder: (context, i) => _tile(list[i]),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth >= Breakpoints.salesDesk) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('نموذج الفاتورة'), icon: Icon(Icons.receipt_long)),
                    ButtonSegment(value: false, label: Text('شبكة المنتجات'), icon: Icon(Icons.grid_view)),
                  ],
                  selected: {_desk},
                  onSelectionChanged: (v) => setState(() => _desk = v.first),
                ),
              ),
              Expanded(
                child: _desk
                    ? SalesDesk(store: store)
                    : Row(
                        children: [
                          Expanded(flex: 6, child: _products()),
                          Expanded(
                            flex: 5,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: CartPanel(store: store, onCheckout: _checkout, onSaveOnly: _saveOnly, onPreview: _preview),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          );
        }
        if (size.maxWidth >= Breakpoints.splitSales) {
          return Row(
            children: [
              Expanded(flex: 6, child: _products()),
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: CartPanel(store: store, onCheckout: _checkout, onSaveOnly: _saveOnly, onPreview: _preview),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: _products()),
            Padding(
              padding: const EdgeInsets.all(8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.shopping_cart, color: Brand.gold300),
                label: Text(
                  'السلة (${store.cartCount} بند)  -  ${egp(store.cartTotal)}',
                ),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (sheet) => Padding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.viewInsetsOf(sheet).bottom,
                    ),
                    child: FractionallySizedBox(
                      heightFactor: 0.9,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: ListenableBuilder(
                          listenable: store,
                          builder: (_, __) => CartPanel(
                            store: store,
                            onCheckout: (d, c, n, p, pd, pm, nt) {
                              Navigator.pop(sheet);
                              _checkout(d, c, n, p, pd, pm, nt);
                            },
                            onSaveOnly: (d, c, n, p, pd, pm, nt) {
                              Navigator.pop(sheet);
                              _saveOnly(d, c, n, p, pd, pm, nt);
                            },
                            onPreview: _preview,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QtyBtn extends StatelessWidget {
  const _QtyBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            border: Border.all(color: cardBorder(context)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 20,
            color: onTap == null ? Theme.of(context).disabledColor : null,
          ),
        ),
      );
}

class CartPanel extends StatefulWidget {
  const CartPanel({
    super.key,
    required this.store,
    required this.onCheckout,
    required this.onSaveOnly,
    required this.onPreview,
  });
  final PosStore store;

  /// طباعة: تسجيل البيع وفتح الطباعة.
  final void Function(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) onCheckout;

  /// حفظ بدون طباعة.
  final void Function(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) onSaveOnly;

  /// معاينة قبل التسجيل.
  final void Function(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) onPreview;
  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  static const _payMethods = ['نقدي', 'فيزا', 'تحويل بنكي', 'محفظة إلكترونية'];

  final _discount = TextEditingController();
  final _paid = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();
  final _nameFocus = FocusNode();
  Customer? _selectedCustomer;
  bool _credit = false; // نوع البيع: كاش / آجل
  String _payMethod = _payMethods.first;
  bool _hadItems = false;

  @override
  void dispose() {
    _discount.dispose();
    _paid.dispose();
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// العميل مربوط بس لو النص في الخانة لسه مطابق للي اخترناه؛ لو اتعدّل بيبقى عميل نقدي/جديد.
  int? get _customerId {
    final c = _selectedCustomer;
    return (c != null && c.name == _name.text.trim()) ? c.id : null;
  }

  void _clearForm() {
    _discount.clear();
    _paid.clear();
    _name.clear();
    _phone.clear();
    _note.clear();
    _selectedCustomer = null;
    _credit = false;
    _payMethod = _payMethods.first;
  }

  Future<void> _editQuantity(CartLine l, Product p) async {
    final unit = l.label(p);
    final c = TextEditingController(text: num2(l.quantity));
    final value = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(p.name),
        content: field(
          c,
          'الكمية ($unit)',
          number: true,
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(d, c.text),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    final q = parseNum(value);
    if (q == null) {
      toast(context, 'ادخل رقم صحيح', error: true);
    } else {
      guard(context, () => widget.store.setLineQuantity(l.id, q));
    }
  }

  /// بند في السلة: صورة + اسم + طريقة البيع + التحكم في الكمية.
  Widget _cartLine(CartLine l, Product p, Color border) {
    final store = widget.store;
    final hint = Theme.of(context).hintColor;
    final unit = l.label(p);
    final step = (l.soldAs == soldKilo || l.soldAs == soldMeter) ? 0.5 : 1.0;
    final bag = l.soldAs == soldBag;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProductImage(image: p.image, width: 44, height: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${egp(l.unitPrice)} / $unit${bag ? ' (${num2(l.bagWeightKg)} كجم)' : ''}${l.soldAs == soldPack ? ' (${num2(l.factor)} ${p.unitName})' : ''}',
                      style: TextStyle(fontSize: 11.5, color: hint),
                    ),
                    if (l.note.isNotEmpty)
                      Text(l.note, style: const TextStyle(fontSize: 11, color: Brand.gold700)),
                  ],
                ),
              ),
              InkWell(
                onTap: () => store.removeLine(l.id),
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.all(9),
                  child: Icon(Icons.delete_outline, size: 22, color: Colors.red),
                ),
              ),
            ],
          ),
          if (p.hasUnits) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final u in p.sellUnits.reversed)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${u.name} • ${egp(u.price)}', style: const TextStyle(fontSize: 12)),
                        selected: (l.stockFactor - u.factor).abs() < 0.0001,
                        onSelected: (l.stockFactor - u.factor).abs() < 0.0001
                            ? null
                            : (_) => guard(context, () => store.changeLineUnit(l.id, u)),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              _QtyBtn(
                icon: Icons.remove,
                onTap: () => guard(context, () => store.setLineQuantity(l.id, l.quantity - step)),
              ),
              InkWell(
                onTap: () => _editQuantity(l, p),
                child: Container(
                  width: 64,
                  height: 38,
                  alignment: Alignment.center,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    num2(l.quantity),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              _QtyBtn(
                icon: Icons.add,
                onTap: () => guard(context, () => store.setLineQuantity(l.id, l.quantity + step)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(unit, style: TextStyle(fontSize: 12, color: hint)),
              ),
              Text(
                egp(l.lineTotal),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final scheme = Theme.of(context).colorScheme;
    final border = cardBorder(context);
    final dark = isDark(context);

    // السلة اتفضّت (بيع اتسجّل بعد المعاينة): نفضّي خانات الخصم والمدفوع والعميل.
    if (_hadItems && store.cart.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(_clearForm);
      });
    }
    _hadItems = store.cart.isNotEmpty;

    Widget shell(Widget body) => Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PanelHeader(
                icon: Icons.shopping_cart,
                title: 'سلة المشتريات',
                trailing: store.cart.isEmpty
                    ? null
                    : Text(
                        '${store.cartCount} بند',
                        style: const TextStyle(
                          color: Brand.gold200,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              Expanded(child: body),
            ],
          ),
        );

    if (store.cart.isEmpty) return shell(const EmptyState('السلة فارغة'));

    final discount = _discount.text.trim().isEmpty ? 0.0 : parseNum(_discount.text);
    final valid = discount != null && discount >= 0 && discount <= store.cartTotal;
    final disc = valid ? discount : 0.0;
    final net = money(store.cartTotal - disc);
    final custId = _customerId;
    final prevDebt = custId == null ? 0.0 : store.data.customerDebt(custId);
    final finalTotal = money(net + prevDebt);
    final typed = parseNum(_paid.text);
    final paidNow = _paid.text.trim().isEmpty ? (_credit ? 0.0 : net) : (typed ?? 0);
    final remaining = money(finalTotal - paidNow);

    Widget line(String label, String value, {Color? color, double size = 14}) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontSize: size, color: color)),
            Text(
              value,
              style: TextStyle(
                fontSize: size,
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );

    // بيجهّز بيانات الفاتورة (زي نموذج الفاتورة)، أو بيرجّع null (مع رسالة) لو فيه حاجة ناقصة
    ({double d, double? paidV})? args() {
      final typedV = _paid.text.trim().isEmpty ? null : parseNum(_paid.text);
      if (_paid.text.trim().isNotEmpty && typedV == null) {
        toast(context, 'المبلغ المدفوع غير صحيح', error: true);
        return null;
      }
      // آجل: اللي اتدفع بس (أو صفر)، كاش: فاضي = دفع كامل
      final p = _credit ? (typedV ?? 0) : typedV;
      // دفع كامل بالظبط = null. لو دفع أكتر من الصافي نسيبه علشان الفايض يتحصّل من الدين السابق.
      final paidV = (p != null && p >= net && p <= net + 0.004) ? null : p;
      final owes = paidV != null && paidV < net - 0.004;
      if (owes && _customerId == null && _name.text.trim().isEmpty && _phone.text.trim().isEmpty) {
        toast(context, 'ادخل اسم العميل أو رقم هاتفه للبيع بالأجل', error: true);
        return null;
      }
      return (d: disc, paidV: paidV);
    }

    // [fn] بتتنادى بعد تجهيز البيانات؛ ولو كانت تسجيل فعلي بنفضّي الخانات بعدها
    void run(void Function(double, int?, String, String, double?, String, String) fn, {bool reset = false}) {
      final a = args();
      if (a == null) return;
      final id = _customerId;
      final name = id == null ? _name.text.trim() : '';
      final phone = id == null ? _phone.text.trim() : '';
      final pm = _payMethod, nt = _note.text;
      if (reset) setState(_clearForm);
      fn(a.d, id, name, phone, a.paidV, pm, nt);
    }

    // كل المحتوى في قائمة واحدة علشان يشتغل على الشاشات الصغيرة ومع ظهور الكيبورد
    return shell(
      ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final l in store.cart.toList())
            if (store.data.product(l.productId) case final Product p) _cartLine(l, p, border),
          const SizedBox(height: 8),
          Autocomplete<Customer>(
            textEditingController: _name,
            focusNode: _nameFocus,
            displayStringForOption: (c) => c.name,
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              if (q.isEmpty) return const Iterable<Customer>.empty();
              return store.data.customers.where((c) => c.name.toLowerCase().contains(q) || c.phone.contains(q)).take(20);
            },
            onSelected: (c) => setState(() {
              _selectedCustomer = c;
              _phone.text = c.phone;
            }),
            fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'العميل',
                hintText: 'اسم العميل أو الهاتف — لو جديد هيضاف تلقائي',
                prefixIcon: Icon(Icons.person_search, size: 20),
              ),
            ),
            optionsViewBuilder: (context, onSelected, options) => Align(
              alignment: AlignmentDirectional.topStart,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 230, maxWidth: 340),
                  child: ListView(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    children: [
                      for (final c in options)
                        Builder(builder: (_) {
                          final debt = store.data.customerDebt(c.id);
                          return ListTile(
                            dense: true,
                            title: Text(c.name),
                            subtitle: c.phone.isEmpty ? null : Text(c.phone),
                            trailing: debt > 0.004
                                ? Text(egp(debt), style: const TextStyle(color: Brand.gold700, fontWeight: FontWeight.w700))
                                : null,
                            onTap: () => onSelected(c),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (custId != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                prevDebt > 0.004 ? 'عميل محدد — عليه دين سابق ${egp(prevDebt)}' : 'عميل محدد — مفيش عليه دين',
                style: TextStyle(fontSize: 11.5, color: prevDebt > 0.004 ? Brand.gold700 : Colors.green.shade700),
              ),
            )
          else if (_name.text.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('مفيش عميل بالاسم ده — هيضاف كعميل جديد',
                  style: TextStyle(fontSize: 11.5, color: Theme.of(context).hintColor)),
            ),
          if (custId == null) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'رقم الهاتف (اختياري)'),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<bool>(
                  value: _credit,
                  decoration: const InputDecoration(labelText: 'نوع البيع'),
                  items: const [
                    DropdownMenuItem(value: false, child: Text('كاش')),
                    DropdownMenuItem(value: true, child: Text('آجل')),
                  ],
                  onChanged: (v) => setState(() => _credit = v ?? false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _payMethod,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: [for (final m in _payMethods) DropdownMenuItem(value: m, child: Text(m))],
                  onChanged: (v) => setState(() => _payMethod = v ?? _payMethods.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _discount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'خصم (ج.م)',
                    errorText: valid ? null : 'خصم غير صحيح',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _paid,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'المبلغ المدفوع',
                    hintText: _credit ? 'فارغ = آجل بالكامل' : 'فارغ = دفع كامل',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'ملاحظة'),
          ),
          const SizedBox(height: 12),
          line('عدد الأصناف:', '${store.cart.length}', size: 13),
          line('إجمالي الكمية:', num2(store.cart.fold<double>(0, (a, l) => a + l.quantity)), size: 13),
          line('ديون سابقة:', egp(prevDebt), color: prevDebt > 0 ? Brand.gold700 : null, size: 13),
          if (prevDebt > 0.004 && paidNow > net + 0.004)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'الفايض عن قيمة الفاتورة (${egp(money((paidNow - net).clamp(0, prevDebt)))}) هيتحصّل تلقائي من الدين السابق.',
                style: const TextStyle(fontSize: 11.5, color: Brand.gold700),
              ),
            ),
          line('إجمالي قبل الخصم:', egp(store.cartTotal), size: 13),
          line('إجمالي بعد الخصم:', egp(net), size: 13),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: dark ? Brand.navy800 : Brand.navy50,
              border: Border.all(color: dark ? Brand.darkBorder : Brand.navy200),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'الإجمالي النهائي:',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: scheme.primary),
                ),
                Text(
                  egp(finalTotal),
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: scheme.primary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (paidNow > finalTotal + 0.004)
            line('الباقي للعميل:', egp(money(paidNow - finalTotal)), color: Colors.green.shade700)
          else
            line(
              'المتبقي على العميل:',
              egp(remaining < 0 ? 0 : remaining),
              color: remaining > 0.004 ? Brand.gold700 : Colors.green.shade700,
            ),
          if (store.user?.isManager ?? false)
            line(
              'الربح المتوقع:',
              egp(money(store.cartProfit - disc)),
              color: Colors.green.shade700,
            ),
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                icon: const Icon(Icons.visibility_outlined, color: Brand.gold300),
                onPressed: valid ? () => run(widget.onPreview) : null,
                label: const Text('معاينة الفاتورة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                      icon: const Icon(Icons.print, size: 18),
                      onPressed: valid ? () => run(widget.onCheckout, reset: true) : null,
                      label: const FittedBox(fit: BoxFit.scaleDown, child: Text('طباعة')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                      onPressed: valid ? () => run(widget.onSaveOnly, reset: true) : null,
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('حفظ بدون طباعة')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
