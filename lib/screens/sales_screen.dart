import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/global_ids.dart';
import '../core/models.dart';
import '../platform_stub.dart' if (dart.library.js_interop) '../platform_web.dart' as platform;
import '../invoice/invoice_preview.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'bulk_dialog.dart';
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

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(Product p) {
    if (p.isBulk) {
      showBulkDialog(context, widget.store, p);
    } else {
      guard(context, () => widget.store.addToCart(p.id));
    }
  }

  /// قارئ الباركود USB بيكتب الكود وبعده Enter
  void _onSubmit(String value) {
    final code = value.trim();
    if (code.isEmpty) return;
    final matches = widget.store.data.products.where((p) => p.barcode == code);
    if (matches.isNotEmpty) {
      _add(matches.first);
      _search.clear();
      setState(() {});
    }
    _focus.requestFocus();
  }

  /// تسجيل البيع فعلاً. بيرجّع الفاتورة أو null لو فشل.
  Sale? _commit(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) {
    try {
      final editing = widget.store.isEditingSale;
      final sale = editing
          ? widget.store.saveEditedSale(
              discount: discount,
              customerId: customerId,
              customerName: name,
              customerPhone: phone,
              paid: paid,
              paymentMethod: payMethod,
              note: note,
            )
          : widget.store.checkout(
              discount: discount,
              customerId: customerId,
              customerName: name,
              customerPhone: phone,
              paid: paid,
              paymentMethod: payMethod,
              note: note,
            );
      toast(context, editing ? 'تم حفظ تعديل الفاتورة' : 'اكتملت عملية البيع');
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
      draft = widget.store.isEditingSale
          ? widget.store.previewEditedSale(
              discount: discount,
              customerId: customerId,
              customerName: name,
              customerPhone: phone,
              paid: paid,
              paymentMethod: payMethod,
              note: note,
            )
          : widget.store.previewCheckout(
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
    final available = widget.store.availableStockFor(p.id);
    final out = available <= 0;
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
                                      'شيكارة: ${egp(p.bagPrice)}',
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
                            p.isBulk ? Icons.scale : Icons.add_shopping_cart,
                            size: 16,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      out
                          ? 'نفدت الكمية'
                          : (widget.store.isEditingSale ? 'متاح للتعديل: ${num2(available)} ${p.unitName}' : 'متوفر: ${p.stockShort}'),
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
        if (size.maxWidth >= Breakpoints.splitSales) {
          return Row(
            children: [
              Expanded(flex: 6, child: _products()),
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: CartPanel(
                    key: ValueKey('cart-${store.invoiceDraftVersion}'),
                    store: store,
                    onCheckout: _checkout,
                    onSaveOnly: _saveOnly,
                    onPreview: _preview,
                  ),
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
                icon: Icon(store.isEditingSale ? Icons.edit_note : Icons.shopping_cart, color: Brand.gold300),
                label: Text(
                  store.isEditingSale
                      ? 'تعديل الفاتورة (${store.cartCount} بند)  -  ${egp(store.cartTotal)}'
                      : 'السلة (${store.cartCount} بند)  -  ${egp(store.cartTotal)}',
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
                            key: ValueKey('cart-sheet-${store.invoiceDraftVersion}'),
                            store: store,
                            onCheckout: (d, c, n, p, pd, pm, nt) async {
                              final wasEditing = store.isEditingSale;
                              if (!wasEditing) Navigator.pop(sheet);
                              await _checkout(d, c, n, p, pd, pm, nt);
                              if (wasEditing && !store.isEditingSale && sheet.mounted) Navigator.pop(sheet);
                            },
                            onSaveOnly: (d, c, n, p, pd, pm, nt) {
                              final wasEditing = store.isEditingSale;
                              _saveOnly(d, c, n, p, pd, pm, nt);
                              if ((wasEditing && !store.isEditingSale) || (!wasEditing && store.cart.isEmpty)) {
                                Navigator.pop(sheet);
                              }
                            },
                            onPreview: (d, c, n, p, pd, pm, nt) async {
                              final wasEditing = store.isEditingSale;
                              await _preview(d, c, n, p, pd, pm, nt);
                              if (wasEditing && !store.isEditingSale && sheet.mounted) Navigator.pop(sheet);
                            },
                            onCancelEdit: () {
                              store.cancelEditSale();
                              Navigator.pop(sheet);
                            },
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
    this.onCancelEdit,
  });
  final PosStore store;

  /// طباعة: تسجيل البيع وفتح الطباعة.
  final void Function(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) onCheckout;

  /// حفظ بدون طباعة.
  final void Function(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) onSaveOnly;

  /// معاينة قبل التسجيل.
  final void Function(double discount, int? customerId, String name, String phone, double? paid, String payMethod, String note) onPreview;

  /// إلغاء تعديل الفاتورة. في شاشة الموبايل بيقفل درج السلة كمان.
  final VoidCallback? onCancelEdit;
  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  late final _discount = TextEditingController(text: widget.store.invoiceDraft.discountText);
  late final _paid = TextEditingController(text: widget.store.invoiceDraft.paidText);
  late final _name = TextEditingController(text: widget.store.invoiceDraft.customerName);
  late final _phone = TextEditingController(text: widget.store.invoiceDraft.customerPhone);
  late final _note = TextEditingController(text: widget.store.invoiceDraft.note);
  final _nameFocus = FocusNode();
  static const _payMethods = ['نقدي', 'فيزا', 'تحويل بنكي', 'محفظة إلكترونية'];
  Customer? _selectedCustomer;
  late bool _credit = widget.store.invoiceDraft.credit; // نوع البيع: كاش / آجل
  late String _payMethod = widget.store.invoiceDraft.paymentMethod;
  bool _hadItems = false;

  @override
  void initState() {
    super.initState();
    final id = widget.store.invoiceDraft.customerId;
    if (id != null) {
      _selectedCustomer = widget.store.data.customers.where((c) => c.id == id).firstOrNull;
    }
  }

  List<String> get _payMethodOptions =>
      _payMethods.contains(_payMethod) ? _payMethods : [..._payMethods, _payMethod];

  int? get _customerId {
    final c = _selectedCustomer;
    if (c == null) return null;
    // لو الاسم أو الهاتف اتغيّروا عن العميل المختار، ما نربطش الفاتورة بيه غصب.
    if (_name.text.trim() != c.name) return null;
    if (_phone.text.trim().isNotEmpty && c.phone.isNotEmpty && _phone.text.trim() != c.phone) return null;
    return c.id;
  }

  void _saveDraft() {
    widget.store.updateInvoiceDraft(
      InvoiceDraft(
        customerId: _customerId,
        customerName: _name.text,
        customerPhone: _phone.text,
        credit: _credit,
        discountText: _discount.text,
        paidText: _paid.text,
        paymentMethod: _payMethod,
        note: _note.text,
      ),
    );
  }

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

  void _clearForm() {
    _discount.clear();
    _paid.clear();
    _name.clear();
    _phone.clear();
    _note.clear();
    _selectedCustomer = null;
    _credit = false;
    _payMethod = _payMethods.first;
    widget.store.invoiceDraft.reset();
  }

  Future<void> _editQuantity(CartLine l, Product? p) async {
    final unit = l.displayLabel(p);
    final c = TextEditingController(text: num2(l.quantity));
    final value = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(l.displayName(p)),
        content: field(
          c,
          'الكمية ($unit)',
          number: true,
          autofocus: true,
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
  Widget _cartLine(CartLine l, Product? p, Color border) {
    final store = widget.store;
    final hint = Theme.of(context).hintColor;
    final unit = l.displayLabel(p);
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
              ProductImage(image: p?.image ?? '', width: 44, height: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.displayName(p),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${egp(l.unitPrice)} / $unit${bag ? ' (${num2(l.bagWeightKg)} كجم)' : ''}${l.partNo.isNotEmpty ? ' • ${l.partNo}' : ''}',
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
    if (_hadItems && store.cart.isEmpty && !store.isEditingSale) {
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
                icon: store.isEditingSale ? Icons.edit_note : Icons.shopping_cart,
                title: store.isEditingSale ? 'تعديل فاتورة #${invoiceLabel(store.editingSaleNumber!, store.editingSale?.invoiceNo)}' : 'سلة المشتريات',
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

    if (store.cart.isEmpty) {
      if (!store.isEditingSale) return shell(const EmptyState('السلة فارغة'));
      return shell(
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.edit_off_outlined, size: 44),
              const SizedBox(height: 10),
              const Text(
                'شلت كل بنود الفاتورة. ضيف منتج من شبكة المنتجات أو ألغي التعديل.',
                textAlign: TextAlign.center,
                style: TextStyle(height: 1.6),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: widget.onCancelEdit ?? store.cancelEditSale,
                icon: const Icon(Icons.close),
                label: const Text('إلغاء التعديل والرجوع للفواتير'),
              ),
            ],
          ),
        ),
      );
    }

    final discount = _discount.text.trim().isEmpty ? 0.0 : parseNum(_discount.text);
    final valid = discount != null && discount >= 0 && discount <= store.cartTotal;
    final net = money(store.cartTotal - (valid ? discount : 0));
    // دين سابق على العميل المكتوب اسمه/هاتفه، والفايض اللي هيتحصّل منه تلقائي.
    final selected = _customerId == null ? null : store.data.customers.where((c) => c.id == _customerId).firstOrNull;
    final typed = selected ?? store.data.findCustomer(_name.text, _phone.text);
    final prevDebt = typed == null ? 0.0 : store.customerDebtForForm(typed.id);
    final typedPaid = parseNum(_paid.text);
    final paidNow = _paid.text.trim().isEmpty ? (_credit ? 0.0 : net) : (typedPaid ?? 0);
    final collected = (!store.isEditingSale && paidNow > net + 0.004 && prevDebt > 0.004)
        ? money((paidNow - net) > prevDebt ? prevDebt : paidNow - net)
        : 0.0;
    final finalTotal = money(net + prevDebt);
    final remaining = money(finalTotal - paidNow);

    Widget line(String label, String value, {Color? color, double size = 14}) => Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: size, color: color))),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: size,
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        );

    // كل المحتوى في قائمة واحدة علشان يشتغل على الشاشات الصغيرة ومع ظهور الكيبورد
    return shell(
      ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (store.isEditingSale) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 18, color: scheme.onPrimaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'إنت بتعدّل فاتورة موجودة من شبكة المنتجات. الرقم والتاريخ ثابتين، والحفظ هيحدّث نفس الفاتورة.',
                      style: TextStyle(fontSize: 12, height: 1.5, color: scheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          for (final l in store.cart.toList()) _cartLine(l, store.data.product(l.productId), border),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: RawAutocomplete<Customer>(
                  textEditingController: _name,
                  focusNode: _nameFocus,
                  displayStringForOption: (c) => c.name,
                  optionsBuilder: (v) {
                    final q = v.text.trim();
                    if (q.isEmpty) return const Iterable<Customer>.empty();
                    return store.data.customers
                        .where((c) => c.name.contains(q) || (c.phone.isNotEmpty && c.phone.contains(q)))
                        .take(6);
                  },
                  onSelected: (c) => setState(() {
                    _selectedCustomer = c;
                    _name.text = c.name;
                    _phone.text = c.phone;
                    _saveDraft();
                  }),
                  fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
                    controller: controller,
                    focusNode: focusNode,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(_saveDraft),
                    onSubmitted: (_) => onSubmit(),
                    decoration: InputDecoration(
                      labelText: 'اسم العميل (اختياري)',
                      helperText: controller.text.trim().isNotEmpty && typed == null && _phone.text.trim().isEmpty
                          ? 'عميل جديد — هيتضاف تلقائي عند الحفظ'
                          : null,
                      helperStyle: TextStyle(color: Colors.green.shade700, fontSize: 11),
                    ),
                  ),
                  optionsViewBuilder: (context, onSelected, options) => Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 240),
                        child: ListView(
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          children: [
                            for (final c in options)
                              ListTile(
                                dense: true,
                                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: c.phone.isEmpty ? null : Text(c.phone),
                                trailing: store.customerDebtForForm(c.id) > 0.004
                                    ? Text(
                                        'عليه ${egp(store.customerDebtForForm(c.id))}',
                                        style: TextStyle(fontSize: 11, color: Brand.gold700, fontWeight: FontWeight.w700),
                                      )
                                    : null,
                                onTap: () => onSelected(c),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  onChanged: (_) => setState(_saveDraft),
                  decoration: const InputDecoration(labelText: 'رقم الهاتف (اختياري)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<bool>(
                  isExpanded: true,
                  value: _credit,
                  decoration: const InputDecoration(labelText: 'نوع البيع'),
                  items: const [
                    DropdownMenuItem(value: false, child: Text('كاش')),
                    DropdownMenuItem(value: true, child: Text('آجل')),
                  ],
                  onChanged: (v) => setState(() {
                    _credit = v ?? false;
                    _saveDraft();
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _payMethod,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: [for (final m in _payMethodOptions) DropdownMenuItem(value: m, child: Text(m))],
                  onChanged: (v) => setState(() {
                    _payMethod = v ?? _payMethods.first;
                    _saveDraft();
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: NumberTextField(
                  controller: _discount,
                  onChanged: (_) => setState(_saveDraft),
                  decoration: InputDecoration(
                    labelText: 'خصم (ج.م)',
                    errorText: valid ? null : 'خصم غير صحيح',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NumberTextField(
                  controller: _paid,
                  onChanged: (_) => setState(_saveDraft),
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
            onChanged: (_) => _saveDraft(),
            decoration: const InputDecoration(labelText: 'ملاحظة'),
          ),
          const SizedBox(height: 12),
          line('عدد الأصناف:', '${store.cart.length}', size: 13),
          line('إجمالي الكمية:', num2(store.cart.fold<double>(0, (a, l) => a + l.quantity)), size: 13),
          line('ديون سابقة:', egp(prevDebt), color: prevDebt > 0 ? Brand.gold700 : null, size: 13),
          if (collected > 0.004)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'الفايض عن قيمة الفاتورة (${egp(collected)}) هيتحصّل تلقائي من الدين السابق.',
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
              egp(money(store.cartProfit - (valid ? discount : 0))),
              color: Colors.green.shade700,
            ),
          const SizedBox(height: 12),
          Builder(builder: (context) {
            // بيجهّز بيانات الفاتورة، أو بيرجّع null (مع رسالة) لو فيه حاجة ناقصة
            ({double d, int? cid, String n, String ph, double? paidV, String pm, String nt})? args() {
              final n = _name.text.trim(), ph = _phone.text.trim();
              final typedV = _paid.text.trim().isEmpty ? null : parseNum(_paid.text);
              if (_paid.text.trim().isNotEmpty && typedV == null) {
                toast(context, 'المبلغ المدفوع غير صحيح', error: true);
                return null;
              }
              // آجل: اللي اتدفع بس (أو صفر)، كاش: فاضي = دفع كامل
              final p = _credit ? (typedV ?? 0) : typedV;
              // دفع كامل بالظبط = null. في فاتورة جديدة لو دفع أكتر نسيبه علشان
              // الفايض يتحصّل من الدين السابق. في تعديل فاتورة قديمة أي فايض
              // فوق قيمتها يعتبر دفع كامل بس، من غير تحصيل دين سابق مرة تانية.
              final paidV = (p != null && p >= net && (store.isEditingSale || p <= net + 0.004)) ? null : p;
              // دفع أقل من الإجمالي = بيع بالأجل، ولازم نعرف العميل علشان الدين
              if (paidV != null && paidV < net - 0.004 && _customerId == null && n.isEmpty && ph.isEmpty) {
                toast(context, 'ادخل اسم العميل أو رقم هاتفه للبيع بالأجل', error: true);
                return null;
              }
              return (d: discount ?? 0.0, cid: _customerId, n: n, ph: ph, paidV: paidV, pm: _payMethod, nt: _note.text);
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: const Icon(Icons.visibility_outlined, color: Brand.gold300),
                  onPressed: valid
                      ? () {
                          final a = args();
                          if (a != null) widget.onPreview(a.d, a.cid, a.n, a.ph, a.paidV, a.pm, a.nt);
                        }
                      : null,
                  label: const Text('معاينة الفاتورة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                        icon: const Icon(Icons.print, size: 18),
                        onPressed: valid
                            ? () {
                                final a = args();
                                if (a == null) return;
                                widget.onCheckout(a.d, a.cid, a.n, a.ph, a.paidV, a.pm, a.nt);
                              }
                            : null,
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text(store.isEditingSale ? 'حفظ وطباعة' : 'طباعة')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                        onPressed: valid
                            ? () {
                                final a = args();
                                if (a == null) return;
                                widget.onSaveOnly(a.d, a.cid, a.n, a.ph, a.paidV, a.pm, a.nt);
                              }
                            : null,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(store.isEditingSale ? 'حفظ تعديل الفاتورة' : 'حفظ بدون طباعة'),
                        ),
                      ),
                    ),
                  ],
                ),
                if (store.isEditingSale) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                    icon: const Icon(Icons.close),
                    onPressed: widget.onCancelEdit ?? store.cancelEditSale,
                    label: const Text('إلغاء التعديل والرجوع للفواتير'),
                  ),
                ],
              ],
            );
          }),
        ],
      ),
    );
  }
}
