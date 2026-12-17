import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';

/// نافذة البيع بالكيلو أو بالشيكارة أو بالمبلغ (زي كاشير السباكة).
Future<void> showBulkDialog(BuildContext context, PosStore store, Product p) => showDialog<void>(
      context: context,
      builder: (_) => _BulkDialog(store: store, product: p),
    );

class _Calc {
  const _Calc({
    required this.soldAs,
    required this.qty,
    required this.kg,
    required this.unitPrice,
    required this.unitCost,
    required this.total,
    this.note = '',
  });
  final String soldAs, note;
  final double qty, kg, unitPrice, unitCost, total;
}

class _BulkDialog extends StatefulWidget {
  const _BulkDialog({required this.store, required this.product});
  final PosStore store;
  final Product product;
  @override
  State<_BulkDialog> createState() => _BulkDialogState();
}

class _BulkDialogState extends State<_BulkDialog> {
  int _mode = 0; // 0 بالكيلو، 1 بالشيكارة، 2 بالمبلغ
  final _kilo = TextEditingController(text: '5');
  final _bag = TextEditingController(text: '1');
  final _amount = TextEditingController(text: '50');

  Product get p => widget.product;
  double get _bagW => p.bagWeightKg > 0 ? p.bagWeightKg : 50.0;

  @override
  void dispose() {
    _kilo.dispose();
    _bag.dispose();
    _amount.dispose();
    super.dispose();
  }

  _Calc _calc() {
    if (_mode == 1) {
      final v = parseNum(_bag.text) ?? 0;
      final qty = (v > 0 && v == v.roundToDouble()) ? v : 0.0;
      return _Calc(
        soldAs: soldBag,
        qty: qty,
        kg: qty * _bagW,
        unitPrice: p.bagPrice,
        unitCost: p.bagCost,
        total: money(qty * p.bagPrice),
      );
    }
    if (_mode == 2) {
      final v = parseNum(_amount.text) ?? 0;
      final amount = v > 0 ? v : 0.0;
      final qty = p.sellPrice > 0 ? money(amount / p.sellPrice) : 0.0;
      final total = money(amount);
      return _Calc(
        soldAs: soldKilo,
        qty: qty,
        kg: qty,
        unitPrice: qty > 0 ? (total / qty * 10000).round() / 10000 : p.sellPrice,
        unitCost: p.buyPrice,
        total: total,
        note: 'بيع بالمبلغ (${egp(total)})',
      );
    }
    final v = parseNum(_kilo.text) ?? 0;
    final qty = v > 0 ? money(v) : 0.0;
    return _Calc(
      soldAs: soldKilo,
      qty: qty,
      kg: qty,
      unitPrice: p.sellPrice,
      unitCost: p.buyPrice,
      total: money(qty * p.sellPrice),
    );
  }

  TextEditingController get _ctrl => _mode == 0 ? _kilo : (_mode == 1 ? _bag : _amount);

  List<double> get _presets {
    if (_mode == 1) return const [1, 2, 3, 5, 10, 20];
    if (_mode == 2) return const [15, 25, 30, 50, 100, 150];
    final out = <double>[1, 2, 5, 10, money(_bagW / 4), money(_bagW / 2)];
    final seen = <double>{};
    return [
      for (final v in out)
        if (v > 0 && seen.add(v)) v,
    ];
  }

  String _presetLabel(double v) {
    if (_mode == 1) return '${num2(v)} ${v == 1 ? 'شيكارة' : 'شكائر'}';
    if (_mode == 2) return '${num2(v)} ج.م';
    if (v == money(_bagW / 2)) return '${num2(v)} كجم (نصف شيكارة)';
    if (v == money(_bagW / 4)) return '${num2(v)} كجم (ربع شيكارة)';
    return '${num2(v)} كجم';
  }

  void _confirm(_Calc c) {
    final ok = guard(
      context,
      () => widget.store.addBulkLine(
        p,
        c.soldAs,
        c.qty,
        unitPrice: _mode == 2 ? c.unitPrice : null,
        note: c.note,
      ),
    );
    if (ok) Navigator.pop(context);
  }

  Widget _tab(int i, IconData icon, String label) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _mode == i;
    return Expanded(
      child: Material(
        color: selected ? scheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _mode = i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = isDark(context);
    final hint = Theme.of(context).hintColor;
    final c = _calc();
    final double available = (p.stock - widget.store.reservedStock(p.id)).clamp(0.0, double.infinity).toDouble();
    final exceeds = c.kg > available + 0.001;
    final valid = c.qty > 0 && c.total > 0;
    final remaining = money((available - c.kg).clamp(0.0, double.infinity));

    final unitText = _mode == 1 ? 'شيكارة (${num2(_bagW)} كجم)' : (_mode == 2 ? 'ج.م' : 'كجم');
    final label = _mode == 1
        ? 'عدد الشكائر المطلوبة'
        : (_mode == 2 ? 'المبلغ اللي العميل عايز يشتري بيه' : 'الوزن المطلوب بالكيلو');

    Widget priceBox(String title, String value, {Color? color}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 11, color: hint)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color),
                ),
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
                  style: TextStyle(
                    fontSize: big ? 22 : 13,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        );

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
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'المتاح: ${bagStockText(available, _bagW)}',
                            maxLines: 1,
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
                      child: Row(
                        children: [
                          priceBox('سعر الشيكارة (${num2(_bagW)} كجم)', egp(p.bagPrice)),
                          Container(width: 1, height: 38, color: cardBorder(context)),
                          priceBox('سعر الكيلو (فرط)', egp(p.sellPrice), color: scheme.primary),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          _tab(0, Icons.scale, 'بالكيلو'),
                          _tab(1, Icons.inventory_2_outlined, 'بالشيكارة'),
                          _tab(2, Icons.payments_outlined, 'بالمبلغ'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: ValueKey(_mode),
                            controller: _ctrl,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            unitText,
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
                        for (final v in _presets)
                          ChoiceChip(
                            label: Text(_presetLabel(v), style: const TextStyle(fontSize: 12)),
                            selected: parseNum(_ctrl.text) == v,
                            onSelected: (_) => setState(() => _ctrl.text = num2(v)),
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
                            _mode == 1
                                ? '${num2(c.qty)} شيكارة (${num2(c.kg)} كجم)'
                                : '${num2(c.qty)} كجم',
                          ),
                          sumRow('المتبقي بعد البيع', bagStockText(remaining, _bagW)),
                          const Divider(height: 10),
                          sumRow('الإجمالي', egp(c.total), big: true, color: scheme.primary),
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
                    if (_mode == 1 && _bag.text.trim().isNotEmpty && parseNum(_bag.text) != null && !valid)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'عدد الشكائر لازم يكون رقم صحيح (للكسور استخدم البيع بالكيلو)',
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
                            onPressed: valid && !exceeds ? () => _confirm(c) : null,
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
