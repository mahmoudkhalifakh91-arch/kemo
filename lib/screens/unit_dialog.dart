import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';

/// نافذة اختيار وحدة البيع لمنتج له أكتر من وحدة (فرط / علبة / قاروصة...).
/// نفس شكل نافذة الفحم: تبويبات للوحدات + اختصارات للعدد + ملخص قبل الإضافة للسلة.
Future<void> showUnitDialog(BuildContext context, PosStore store, Product p, {SellUnit? initial}) => showDialog<void>(
      context: context,
      builder: (_) => _UnitDialog(store: store, product: p, initial: initial),
    );

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({required this.store, required this.product, this.initial});
  final PosStore store;
  final Product product;
  final SellUnit? initial;
  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late int _index = _initialIndex();
  final _qty = TextEditingController(text: '1');

  Product get p => widget.product;

  /// كل الوحدات من الأصغر (الفرط) للأكبر.
  List<SellUnit> get _units => p.sellUnits;
  SellUnit get _unit => _units[_index];

  int _initialIndex() {
    final list = widget.product.sellUnits;
    final want = widget.initial;
    if (want != null) {
      final i = list.indexWhere((u) => u.factor == want.factor);
      if (i >= 0) return i;
    }
    // الافتراضي: العلبة لو فيه 3 وحدات (فرط / علبة / قاروصة)، وإلا الوحدة الأساسية
    return list.length >= 3 ? 1 : 0;
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  double get _available => (p.stock - widget.store.reservedStock(p.id)).clamp(0.0, double.infinity).toDouble();

  int get _count {
    final v = parseNum(_qty.text) ?? 0;
    return (v > 0 && v == v.roundToDouble()) ? v.toInt() : 0;
  }

  void _confirm() {
    final ok = guard(context, () => widget.store.addUnitLine(p, _unit, _count.toDouble()));
    if (ok) Navigator.pop(context);
  }

  String _tabLabel(SellUnit u) => u.isBase ? 'فرط (${u.name})' : 'بال${u.name}';

  String _priceTitle(SellUnit u) => u.isBase ? 'سعر ${u.name} (فرط)' : 'سعر ${u.name} (${num2(u.factor)} ${p.unitName})';

  String _presetLabel(int v) => '$v ${v == 1 ? _unit.name : pluralOf(_unit.name)}';

  Widget _tab(int i) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _index == i;
    final u = _units[i];
    final canSell = (_available / u.factor + 0.0000001).floor();
    return Expanded(
      child: Opacity(
        opacity: canSell < 1 && !selected ? 0.45 : 1,
        child: Material(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() => _index = i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    u.isBase ? Icons.scale : Icons.inventory_2_outlined,
                    size: 16,
                    color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      _tabLabel(u),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = isDark(context);
    final hint = Theme.of(context).hintColor;
    final u = _unit;
    final use = _count * u.factor;
    final exceeds = use > _available + 0.0001;
    final valid = _count > 0 && !exceeds;
    final total = money(_count * u.price);
    final left = money((_available - use).clamp(0.0, double.infinity));
    final typed = parseNum(_qty.text);
    final badNumber = _qty.text.trim().isNotEmpty && typed != null && _count == 0;

    Widget priceBox(String title, String value, {Color? color}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: hint)),
                const SizedBox(height: 2),
                Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
              ],
            ),
          ),
        );

    Widget sumRow(String k, String v, {bool big = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(k, style: TextStyle(fontSize: big ? 15 : 13, fontWeight: big ? FontWeight.w800 : null)),
              Flexible(
                child: Text(
                  v,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: big ? 22 : 13, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ],
          ),
        );

    // أسعار كل الوحدات: الأكبر أولاً
    final priceBoxes = <Widget>[];
    final desc = _units.reversed.toList();
    for (var i = 0; i < desc.length; i++) {
      if (i > 0) priceBoxes.add(Container(width: 1, height: 38, color: cardBorder(context)));
      final x = desc[i];
      priceBoxes.add(priceBox(_priceTitle(x), egp(x.price), color: x.factor == u.factor ? scheme.primary : null));
    }

    final presets = const [1, 2, 3, 5, 10, 20];

    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: dark ? Brand.navy600 : Brand.navy700,
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Brand.gold300, width: 1.5),
                      ),
                      child: ProductImage(image: p.image, width: 52, height: 52, radius: 8),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'المتاح: ${p.qtyText(_available)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Brand.gold200, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: dark ? Brand.darkBg : Brand.slate50,
                        border: Border.all(color: cardBorder(context)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(children: priceBoxes),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(children: [for (var i = 0; i < _units.length; i++) _tab(i)]),
                    ),
                    const SizedBox(height: 14),
                    Text('العدد المطلوب (${u.name})', style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: ValueKey(_index),
                            controller: _qty,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: false),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) {
                              if (valid) _confirm();
                            },
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            u.isBase ? u.name : '${u.name} (${num2(u.factor)} ${p.unitName})',
                            style: TextStyle(fontWeight: FontWeight.w600, color: hint),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final v in presets)
                          ChoiceChip(
                            label: Text(_presetLabel(v), style: const TextStyle(fontSize: 12)),
                            selected: _count == v,
                            onSelected: v * u.factor > _available + 0.0001 ? null : (_) => setState(() => _qty.text = '$v'),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: dark ? Brand.navy800 : Brand.navy50,
                        border: Border.all(color: dark ? Brand.darkBorder : Brand.navy200),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          sumRow(
                            'الكمية',
                            u.isBase ? '$_count ${u.name}' : '$_count ${u.name} (${num2(use)} ${p.unitName})',
                          ),
                          sumRow('المتبقي بعد البيع', exceeds ? '—' : p.qtyText(left)),
                          if (widget.store.user?.isManager ?? false)
                            sumRow('الربح', egp(money(total - u.cost * _count)), color: Colors.green.shade700),
                          const Divider(height: 10),
                          sumRow('الإجمالي', egp(total), big: true, color: scheme.primary),
                        ],
                      ),
                    ),
                    if (exceeds)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'الكمية أكبر من المتاح في المخزن',
                          style: TextStyle(color: Colors.red.shade600, fontWeight: FontWeight.w600),
                        ),
                      ),
                    if (badNumber)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'العدد لازم يكون رقم صحيح أكبر من صفر',
                          style: TextStyle(color: Colors.red.shade600, fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('إلغاء'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                            onPressed: valid ? _confirm : null,
                            icon: const Icon(Icons.add_shopping_cart, size: 18, color: Brand.gold300),
                            label: const Text('إضافة للسلة'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
