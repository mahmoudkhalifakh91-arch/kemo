import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../product_image.dart';
import '../store.dart';
import '../widgets.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  int? _product;
  String _unit = soldBag; // للمنتج بالشيكارة والكيلو: شراء بالشيكارة أو بالكيلو
  final _qty = TextEditingController(text: '1');
  final _price = TextEditingController();
  final _paid = TextEditingController();
  int? _supplier;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _paid.dispose();
    super.dispose();
  }

  void _add() {
    final p = widget.store.data.product(_product ?? -1);
    final ok = guard(
      context,
      () => widget.store.mutate(
        (d) => d.addPurchase(
          _product ?? -1,
          parseNum(_qty.text) ?? 0,
          parseNum(_price.text) ?? 0,
          unit: (p != null && p.isBulk) ? _unit : (p?.isMeter == true ? soldMeter : (p?.isKilo == true ? soldKilo : soldUnit)),
          supplierId: _supplier,
          paid: _paid.text.trim().isEmpty ? null : parseNum(_paid.text),
        ),
      ),
      'تمت إضافة المشتريات',
    );
    if (ok) {
      _qty.text = '1';
      _price.clear();
      _paid.clear();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.store.data;
    if (d.product(_product ?? -1) == null) _product = d.products.isEmpty ? null : d.products.first.id;
    final p = d.product(_product ?? -1);
    final bulk = p?.isBulk ?? false;
    final bag = bulk && _unit == soldBag;

    final qtyLabel = bag
        ? 'عدد الشكائر'
        : bulk
            ? 'الوزن (كجم)'
            : (p?.isMeter ?? false)
                ? 'الكمية (متر)'
                : (p?.isKilo ?? false)
                    ? 'الكمية (كجم)'
                    : 'الكمية';
    final priceLabel = bag
        ? 'سعر شراء الشيكارة'
        : bulk
            ? 'سعر شراء الكيلو'
            : (p?.isMeter ?? false)
                ? 'سعر شراء المتر'
                : (p?.isKilo ?? false)
                    ? 'سعر شراء الكيلو'
                    : 'سعر الشراء';
    final qty = parseNum(_qty.text);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SectionTitle('إضافة مشتريات جديدة'),
        if (p == null)
          const EmptyState('أضف منتج من شاشة المخزون أولاً')
        else ...[
          dropdown<int>(
            label: 'المنتج',
            value: p.id,
            items: [
              for (final x in d.products)
                DropdownMenuItem(
                  value: x.id,
                  child: Row(
                    children: [
                      ProductImage(image: x.image, width: 26, height: 26, radius: 6),
                      const SizedBox(width: 8),
                      Expanded(child: Text(x.name, overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _product = v),
          ),
          if (bulk)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: soldBag, label: Text('شراء بالشيكارة')),
                  ButtonSegment(value: soldKilo, label: Text('شراء بالكيلو')),
                ],
                selected: {_unit},
                onSelectionChanged: (s) => setState(() => _unit = s.first),
              ),
            ),
          field(_qty, qtyLabel, number: true, onChanged: (_) => setState(() {})),
          field(_price, priceLabel, number: true, onChanged: (_) => setState(() {})),
          dropdown<int?>(
            label: 'المورد (اختياري)',
            value: d.suppliers.any((x) => x.id == _supplier) ? _supplier : null,
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('بدون مورد')),
              for (final x in d.suppliers) DropdownMenuItem<int?>(value: x.id, child: Text(x.name)),
            ],
            onChanged: (v) => setState(() => _supplier = v),
          ),
          field(_paid, 'المبلغ المدفوع للمورد (سيبه فاضي لو دفعت بالكامل)', number: true, onSubmitted: (_) => _add()),
          if (bag && qty != null && qty > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'هيتضاف للمخزن: ${num2(qty * p.bagWeightKg)} كجم (وزن الشيكارة ${num2(p.bagWeightKg)} كجم)',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
              ),
            ),
          FilledButton(onPressed: _add, child: const Text('إضافة')),
        ],
        const SectionTitle('سجل المشتريات'),
        if (d.purchases.isEmpty) const EmptyState('لا توجد مشتريات مسجلة بعد'),
        for (final x in d.purchases.take(200))
          Card(
            child: ListTile(
              title: Text(x.productName),
              subtitle: Text(
                '${arDateTime(x.date)}\nالكمية: ${num2(x.quantity)} ${x.unitLabel} × ${egp(x.price)}'
                '${x.supplierId == null ? '' : '\nالمورد: ${d.suppliers.where((s) => s.id == x.supplierId).firstOrNull?.name ?? ''}'}'
                '${x.due > 0 ? '\nمتبقي للمورد: ${egp(x.due)}' : ''}',
              ),
              trailing: Text(
                egp(x.total),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
      ],
    );
  }
}
