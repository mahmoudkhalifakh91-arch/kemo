import 'package:flutter/material.dart';

import '../core/auto_parts.dart';
import '../core/format.dart';
import '../core/image_tools.dart';
import '../core/models.dart';
import '../platform_stub.dart' if (dart.library.js_interop) '../platform_web.dart' as platform;
import '../core/pos_data.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'import_dialog.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String _query = '';

  PosStore get store => widget.store;

  void _open([Product? p]) => showDialog<void>(
        context: context,
        builder: (_) => _ProductDialog(store: store, product: p),
      );

  Widget _stat(String title, String value, IconData icon, {bool warn = false}) {
    final dark = isDark(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: warn ? (dark ? const Color(0xFF2A2210) : Brand.gold50) : scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: warn ? Brand.gold200 : cardBorder(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Brand.gold500),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: warn ? Brand.gold700 : scheme.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card(Product p) {
    final hint = Theme.of(context).hintColor;
    final scheme = Theme.of(context).colorScheme;
    final low = p.isLow;
    final lowColor = Colors.red.shade600;

    final lines = <String>[];
    if (p.isBulk) {
      lines.add('الشيكارة (${num2(p.bagWeightKg)} كجم): ${egp(p.bagPrice)}  •  الكيلو: ${egp(p.sellPrice)}');
      lines.add('تكلفة الشيكارة: ${egp(p.bagCost)}  •  ربح الشيكارة: ${egp(p.bagProfit)}');
    } else {
      final unit = p.isMeter ? 'المتر' : (p.isKilo ? 'الكيلو' : 'الوحدة');
      lines.add('شراء: ${egp(p.buyPrice)}  •  بيع: ${egp(p.sellPrice)}');
      lines.add('الربح/$unit: ${egp(money(p.sellPrice - p.buyPrice))}');
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductImage(image: p.image, width: 78, height: 78, radius: 10),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: (low ? lowColor : (p.isHigh ? Colors.blue.shade700 : Colors.green.shade700)).withAlpha(28),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          low ? 'منخفض' : (p.isHigh ? 'حد أقصى' : 'جيد'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: low ? lowColor : (p.isHigh ? Colors.blue.shade700 : Colors.green.shade700),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    [
                      if (p.category.isNotEmpty) p.category,
                      if (p.condition.isNotEmpty) p.condition,
                      if (p.isBulk) 'بالشيكارة والكيلو',
                      if (p.isMeter) 'بالمتر',
                      if (p.isKilo) 'بالكيلو',
                      if (p.barcode.isNotEmpty) p.barcode,
                    ].join('  •  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: hint),
                  ),
                  if (p.partLine.isNotEmpty)
                    Text(
                      p.partLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  if (p.fitment.isNotEmpty)
                    Text(
                      'تركب على: ${p.fitment}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: hint),
                    ),
                  if (p.shelf.isNotEmpty)
                    Text('الرف: ${p.shelf}', style: TextStyle(fontSize: 11.5, color: hint)),
                  const SizedBox(height: 4),
                  for (final l in lines) Text(l, style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(
                    'المخزون: ${p.stockText}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: low ? lowColor : scheme.primary,
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: 'تعديل',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _open(p),
                        icon: const Icon(Icons.edit, size: 20, color: Colors.orange),
                      ),
                      IconButton(
                        tooltip: 'حذف',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                        onPressed: () async {
                          if (await confirm(context, 'هل متأكد انك عايز تحذف الصنف "${p.name}"؟')) {
                            store.mutate((d) => d.deleteProduct(p.id));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = store.data;
    final low = d.products.where((p) => p.isLow).toList();
    final q = _query.trim().toLowerCase();
    final list = d.products
        .where((p) => p.searchText.contains(q))
        .toList();

    return LayoutBuilder(
      builder: (context, size) {
        final cols = size.maxWidth >= 1100 ? 3 : (size.maxWidth >= 700 ? 2 : 1);
        final w = (size.maxWidth - 24 - (cols - 1) * 10) / cols;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _open,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة منتج جديد'),
                ),
                OutlinedButton.icon(
                  onPressed: () => showImportProductsDialog(context, store),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('استيراد من Excel'),
                ),
                _stat('عدد الأصناف', '${d.products.length}', Icons.inventory_2),
                _stat('قيمة المخزون', egp(d.stockValue), Icons.account_balance_wallet_outlined),
                if (low.isNotEmpty) _stat('نواقص', '${low.length}', Icons.warning_amber, warn: true),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'ابحث بالاسم أو الفئة أو الباركود...',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            if (low.isNotEmpty) ...[
              const SectionTitle('⚠ تحذير: منتجات بحاجة لإعادة طلب'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in low)
                    Chip(
                      avatar: ProductImage(image: p.image, width: 22, height: 22, radius: 11),
                      label: Text(
                        '${p.name} (${p.stockShort} متبقي)',
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
            ],
            const SectionTitle('المخزون'),
            if (list.isEmpty) const EmptyState('لا توجد منتجات'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final p in list) SizedBox(width: w, child: _card(p)),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ProductDialog extends StatefulWidget {
  const _ProductDialog({required this.store, this.product});
  final PosStore store;
  final Product? product;
  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  Product? get p => widget.product;
  bool get _wasBulk => p?.isBulk ?? false;
  double get _w0 => (_wasBulk && p!.bagWeightKg > 0) ? p!.bagWeightKg : 50.0;

  late String _mode = p?.sellMode ?? modeUnit;
  late String _image = p?.image ?? '';
  late bool _kiloTouched = _wasBulk; // لو لسه ما عدّلتش سعر الكيلو بإيدك، بنحسبه من سعر الشيكارة

  late final _name = TextEditingController(text: p?.name);
  late final _category = TextEditingController(text: p?.category);
  late final _barcode = TextEditingController(text: p?.barcode);

  // قطع غيار كهرباء السيارات
  late final _brand = TextEditingController(text: p?.brand);
  late final _partNo = TextEditingController(text: p?.partNo);
  late final _fitment = TextEditingController(text: p?.fitment);
  late final _spec = TextEditingController(text: p?.spec);
  late final _shelf = TextEditingController(text: p?.shelf);
  late final _warranty = TextEditingController(text: (p?.warrantyDays ?? 0) > 0 ? '${p!.warrantyDays}' : '');
  late String _condition = autoConditions.contains(normalizeCondition(p?.condition)) ? normalizeCondition(p?.condition) : '';

  // بالقطعة / بالمتر
  late final _unit = TextEditingController(text: (p != null && !_wasBulk && !p!.isMeter && !p!.isKilo) ? p!.unitLabel : '');
  late final _stock = TextEditingController(text: num2(_wasBulk ? 0 : (p?.stock ?? 0)));
  late final _buy = TextEditingController(text: num2(_wasBulk ? 0 : (p?.buyPrice ?? 0)));
  late final _sell = TextEditingController(text: num2(_wasBulk ? 0 : (p?.sellPrice ?? 0)));
  late final _min = TextEditingController(text: num2(_wasBulk ? 1 : (p?.minStock ?? 1)));
  late final _max = TextEditingController(text: num2(_wasBulk ? 0 : (p?.maxStock ?? 0)));

  // بالشيكارة والكيلو
  late final _bagWeight = TextEditingController(text: num2(_w0));
  late final _bagPrice = TextEditingController(text: _wasBulk ? num2(p!.bagPrice) : '');
  late final _kiloPrice = TextEditingController(text: _wasBulk ? num2(p!.sellPrice) : '');
  late final _bagCost = TextEditingController(text: _wasBulk ? num2(p!.bagCost) : '');
  late final _stockBags = TextEditingController(text: _wasBulk ? '${(p!.stock / _w0).floor()}' : '0');
  late final _stockLoose = TextEditingController(
    text: _wasBulk ? num2(money(p!.stock - (p!.stock / _w0).floor() * _w0)) : '0',
  );
  late final _minKg = TextEditingController(text: _wasBulk ? num2(p!.minStock) : '100');
  late final _maxKg = TextEditingController(text: _wasBulk ? num2(p!.maxStock) : '0');

  @override
  void dispose() {
    for (final c in [
      _name, _category, _barcode, _brand, _partNo, _fitment, _spec, _shelf, _warranty, //
      _unit, _stock, _buy, _sell, _min,
      _bagWeight, _bagPrice, _kiloPrice, _bagCost, _stockBags, _stockLoose, _minKg, _max, _maxKg,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _suggestKilo() {
    if (_kiloTouched) return;
    final bp = parseNum(_bagPrice.text), w = parseNum(_bagWeight.text);
    if (bp != null && w != null && w > 0) _kiloPrice.text = num2(money(bp / w));
  }

  Future<void> _pick() async {
    try {
      final v = await pickProductImage();
      if (v != null && mounted) setState(() => _image = v);
    } on PosException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, 'تعذر اختيار الصورة: $e', error: true);
    }
  }

  Product _build(int id) {
    final name = _name.text.trim(), category = _category.text.trim(), barcode = _barcode.text.trim();
    final partNo = _partNo.text.trim(), brand = _brand.text.trim(), fitment = _fitment.text.trim();
    final spec = _spec.text.trim(), shelf = _shelf.text.trim();
    final warrantyDays = (parseNum(_warranty.text) ?? 0).round();
    if (warrantyDays < 0) throw PosException('مدة الضمان لا يمكن أن تكون سالبة');
    if (_mode == modeBulk) {
      final w = parseNum(_bagWeight.text), bp = parseNum(_bagPrice.text), kp = parseNum(_kiloPrice.text);
      final bc = parseNum(_bagCost.text), bags = parseNum(_stockBags.text), loose = parseNum(_stockLoose.text);
      final min = parseNum(_minKg.text), maxS = parseNum(_maxKg.text);
      if (w == null || bp == null || kp == null || bc == null || bags == null || loose == null || min == null || maxS == null) {
        throw PosException('تأكد من الأرقام المدخلة');
      }
      if (w <= 0) throw PosException('وزن الشيكارة لازم يكون أكبر من صفر');
      return Product(
        id: id,
        name: name,
        category: category,
        barcode: barcode,
        image: _image,
        sellMode: modeBulk,
        unitLabel: 'كجم',
        partNo: partNo,
        brand: brand,
        fitment: fitment,
        spec: spec,
        condition: _condition,
        shelf: shelf,
        warrantyDays: warrantyDays,
        stock: money(bags * w + loose),
        minStock: min,
        maxStock: maxS,
        buyPrice: bc / w,
        sellPrice: kp,
        bagWeightKg: w,
        bagPrice: bp,
      );
    }
    final stock = parseNum(_stock.text), min = parseNum(_min.text), maxS = parseNum(_max.text);
    final buy = parseNum(_buy.text), sell = parseNum(_sell.text);
    if (stock == null || min == null || maxS == null || buy == null || sell == null) {
      throw PosException('تأكد من الأرقام المدخلة');
    }
    return Product(
      id: id,
      name: name,
      category: category,
      barcode: barcode,
      image: _image,
      sellMode: _mode,
      unitLabel: _mode == modeMeter ? 'متر' : (_mode == modeKilo ? 'كجم' : _unit.text.trim()),
      partNo: partNo,
      brand: brand,
      fitment: fitment,
      spec: spec,
      condition: _condition,
      shelf: shelf,
      warrantyDays: warrantyDays,
      stock: stock,
      minStock: min,
      maxStock: maxS,
      buyPrice: buy,
      sellPrice: sell,
    );
  }

  void _save() {
    final Product built;
    try {
      built = _build(p?.id ?? widget.store.data.newId());
    } on PosException catch (e) {
      toast(context, e.message, error: true);
      return;
    }
    final ok = guard(
      context,
      () => widget.store.mutate((d) => d.saveProduct(built)),
      p == null ? 'تم إضافة المنتج' : 'تم تعديل المنتج',
    );
    if (ok) Navigator.pop(context);
  }

  Widget _imageSection() {
    final hint = Theme.of(context).hintColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProductImage(image: _image, width: 84, height: 84, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pick,
                    icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                    label: Text(_image.isEmpty ? 'إضافة صورة' : 'تغيير الصورة'),
                  ),
                  if (_image.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => _image = ''),
                      child: const Text('إزالة', style: TextStyle(color: Colors.red)),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text('أو اختار صورة جاهزة', style: TextStyle(fontSize: 12, color: hint)),
        const SizedBox(height: 6),
        SizedBox(
          height: 60,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final pr in productPresets)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Tooltip(
                    message: pr.label,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _image = 'asset:${pr.key}'),
                      child: Container(
                        width: 60,
                        height: 60,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _image == 'asset:${pr.key}' ? Brand.gold500 : cardBorder(context),
                            width: _image == 'asset:${pr.key}' ? 2.5 : 1,
                          ),
                        ),
                        child: ProductImage(image: 'asset:${pr.key}', radius: 7),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bulkSection() {
    final dark = isDark(context);
    final w = parseNum(_bagWeight.text);
    final bp = parseNum(_bagPrice.text), bc = parseNum(_bagCost.text);
    final profit = (bp != null && bc != null) ? 'ربح الشيكارة: ${egp(money(bp - bc))}' : null;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2A2210) : Brand.gold50,
        border: Border.all(color: Brand.gold200),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'بيانات البيع بالشيكارة والكيلو',
            style: TextStyle(fontWeight: FontWeight.w800, color: dark ? Brand.gold200 : Brand.gold700),
          ),
          field(_bagWeight, 'وزن الشيكارة (كجم)', number: true, onChanged: (_) => setState(_suggestKilo)),
          field(_bagPrice, 'سعر بيع الشيكارة كاملة', number: true, onChanged: (_) => setState(_suggestKilo)),
          field(
            _kiloPrice,
            'سعر بيع الكيلو (فرط)',
            number: true,
            hint: (bp != null && w != null && w > 0) ? 'المقترح: ${num2(money(bp / w))}' : null,
            onChanged: (_) => _kiloTouched = true,
          ),
          field(_bagCost, 'سعر شراء الشيكارة (التكلفة)', number: true, onChanged: (_) => setState(() {})),
          if (profit != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Text(profit, style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w700)),
            ),
          Row(
            children: [
              Expanded(child: field(_stockBags, 'عدد الشكائر', number: true)),
              const SizedBox(width: 8),
              Expanded(child: field(_stockLoose, 'فرط (كجم)', number: true)),
            ],
          ),
          field(_minKg, 'الحد الأدنى (كجم)', number: true),
          field(_maxKg, 'الحد الأقصى (كجم) - 0 معناها بدون حد', number: true),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(p == null ? 'إضافة منتج' : 'تعديل المنتج'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _imageSection(),
                const SizedBox(height: 8),
                field(_name, 'اسم المنتج'),
                field(_category, 'الفئة'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Wrap(
                    spacing: 6,
                    children: [
                      for (final c in autoCategories)
                        ActionChip(
                          label: Text(c, style: const TextStyle(fontSize: 12)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _category.text = c),
                        ),
                    ],
                  ),
                ),
                field(_partNo, 'رقم القطعة (OEM / رقم الموديل)'),
                Row(
                  children: [
                    Expanded(child: field(_brand, 'الماركة', hint: 'Bosch, Valeo, Denso...')),
                    const SizedBox(width: 8),
                    Expanded(child: field(_spec, 'المواصفات', hint: '12V 90A / 1.4kW')),
                  ],
                ),
                field(_fitment, 'السيارات المتوافقة', hint: 'مثال: لانسر 2008-2015، كيا سيراتو'),
                dropdown<String>(
                  label: 'الحالة',
                  value: _condition,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('غير محدد')),
                    for (final c in autoConditions) DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => _condition = v ?? ''),
                ),
                Row(
                  children: [
                    Expanded(child: field(_warranty, 'الضمان (أيام)', number: true)),
                    const SizedBox(width: 8),
                    Expanded(child: field(_shelf, 'مكان التخزين (رف)')),
                  ],
                ),
                field(
                  _barcode,
                  'الباركود (اختياري)',
                  suffix: platform.canScanBarcode
                      ? IconButton(
                          tooltip: 'مسح بالكاميرا',
                          icon: const Icon(Icons.qr_code_scanner),
                          onPressed: () async {
                            final code = await platform.scanBarcode();
                            if (code != null) setState(() => _barcode.text = code);
                          },
                        )
                      : null,
                ),
                dropdown<String>(
                  label: 'طريقة البيع',
                  value: _mode,
                  // البيع بالكيلو والشيكارة مش مطلوب لقطع الغيار، فبيظهر بس للأصناف القديمة اللي بتستخدمه.
                  items: [
                    const DropdownMenuItem(value: modeUnit, child: Text('بالقطعة')),
                    const DropdownMenuItem(value: modeMeter, child: Text('بالمتر (كابلات)')),
                    if (p?.isKilo ?? false) const DropdownMenuItem(value: modeKilo, child: Text('بالكيلو')),
                    if (p?.isBulk ?? false) const DropdownMenuItem(value: modeBulk, child: Text('بالشيكارة والكيلو')),
                  ],
                  onChanged: (v) => setState(() => _mode = v ?? modeUnit),
                ),
                if (_mode == modeBulk)
                  _bulkSection()
                else ...[
                  if (_mode == modeUnit) field(_unit, 'اسم الوحدة (قطعة، علبة، لفة...)'),
                  field(_stock, _mode == modeMeter ? 'الكمية (متر)' : (_mode == modeKilo ? 'الكمية (كجم)' : 'الكمية'), number: true),
                  field(_buy, _mode == modeMeter ? 'سعر شراء المتر' : (_mode == modeKilo ? 'سعر شراء الكيلو' : 'سعر الشراء'), number: true),
                  field(_sell, _mode == modeMeter ? 'سعر بيع المتر' : (_mode == modeKilo ? 'سعر بيع الكيلو' : 'سعر البيع'), number: true),
                  field(_min, 'الحد الأدنى', number: true),
                  field(_max, 'الحد الأقصى (0 معناها بدون حد)', number: true),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(onPressed: _save, child: const Text('حفظ المنتج')),
        ],
      );
}
