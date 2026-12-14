import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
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
  final _supplierName = TextEditingController();
  final _supplierFocus = FocusNode();

  @override
  void dispose() {
    _supplierName.dispose();
    _supplierFocus.dispose();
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
          supplierName: _supplierName.text,
          paid: _paid.text.trim().isEmpty ? null : parseNum(_paid.text),
        ),
      ),
      'تمت إضافة المشتريات',
    );
    if (ok) {
      _qty.text = '1';
      _price.clear();
      _paid.clear();
      _supplierName.clear();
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
    // المورد المكتوب اسمه، وحساب الفايض اللي هيتسدّد من دينه السابق.
    final typedSupplierName = _supplierName.text.trim();
    final matchedSupplier = d.findSupplier(typedSupplierName);
    final supplierPrevDebt = matchedSupplier == null ? 0.0 : d.supplierBalance(matchedSupplier.id);
    final purchaseTotal = money((parseNum(_price.text) ?? 0) * (qty ?? 0));
    final paidNow = _paid.text.trim().isEmpty ? null : parseNum(_paid.text);
    final supplierCollected = (paidNow != null && paidNow > purchaseTotal + 0.004 && supplierPrevDebt > 0.004)
        ? money((paidNow - purchaseTotal) > supplierPrevDebt ? supplierPrevDebt : paidNow - purchaseTotal)
        : 0.0;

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
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: RawAutocomplete<Supplier>(
              textEditingController: _supplierName,
              focusNode: _supplierFocus,
              displayStringForOption: (x) => x.name,
              optionsBuilder: (v) {
                final q = v.text.trim();
                if (q.isEmpty) return const Iterable<Supplier>.empty();
                return d.suppliers.where((x) => x.name.contains(q) || (x.phone.isNotEmpty && x.phone.contains(q))).take(6);
              },
              onSelected: (x) => setState(() => _supplierName.text = x.name),
              fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => onSubmit(),
                decoration: InputDecoration(
                  labelText: 'المورد (اختياري)',
                  helperText: typedSupplierName.isNotEmpty && matchedSupplier == null
                      ? 'مورد جديد — هيتضاف تلقائي عند الحفظ'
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
                    constraints: const BoxConstraints(maxWidth: 320, maxHeight: 240),
                    child: ListView(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      children: [
                        for (final x in options)
                          ListTile(
                            dense: true,
                            title: Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: x.phone.isEmpty ? null : Text(x.phone),
                            trailing: d.supplierBalance(x.id) > 0.004
                                ? Text(
                                    'له ${egp(d.supplierBalance(x.id))}',
                                    style: TextStyle(fontSize: 11, color: Brand.gold700, fontWeight: FontWeight.w700),
                                  )
                                : null,
                            onTap: () => onSelected(x),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          field(_paid, 'المبلغ المدفوع للمورد (سيبه فاضي لو دفعت بالكامل)', number: true, onChanged: (_) => setState(() {}), onSubmitted: (_) => _add()),
          if (supplierPrevDebt > 0.004)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'مستحق للمورد من قبل: ${egp(supplierPrevDebt)}',
                style: TextStyle(fontSize: 12, color: Brand.gold700, fontWeight: FontWeight.w700),
              ),
            ),
          if (supplierCollected > 0.004)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'الفايض عن قيمة المشتريات (${egp(supplierCollected)}) هيتسدّد تلقائي من الدين السابق.',
                style: TextStyle(fontSize: 12, color: Brand.gold700),
              ),
            ),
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
