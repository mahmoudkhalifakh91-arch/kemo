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
      lines.add('${p.bagName} (${num2(p.bagWeightKg)} كجم): ${egp(p.bagPrice)}  •  الكيلو: ${egp(p.sellPrice)}');
      lines.add('تكلفة ال${p.bagName}: ${egp(p.bagCost)}  •  ربح ال${p.bagName}: ${egp(p.bagProfit)}');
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
                      if (p.isBulk) 'بال${p.bagName} والكيلو',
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

/// صف وحدة إضافية في نموذج المنتج (علبة، قاروصة...).
class _UnitRow {
  _UnitRow({String name = '', String per = '', String price = '', String barcode = '', String stock = '0'})
      : name = TextEditingController(text: name),
        per = TextEditingController(text: per),
        price = TextEditingController(text: price),
        barcode = TextEditingController(text: barcode),
        stock = TextEditingController(text: stock);
  final TextEditingController name, per, price, barcode, stock;
  bool priceTouched = false;

  bool get isEmpty => name.text.trim().isEmpty && per.text.trim().isEmpty && price.text.trim().isEmpty;

  void dispose() {
    for (final c in [name, per, price, barcode, stock]) {
      c.dispose();
    }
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

  late String _mode = (p?.sellMode == modeMeter || p?.sellMode == null) ? modeUnit : p!.sellMode;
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
  late String _condition = autoConditions.contains(p?.condition) ? p!.condition : '';

  // بالقطعة / بالمتر
  late final _unit = TextEditingController(text: (p != null && !_wasBulk && !p!.isMeter && !p!.isKilo) ? p!.unitLabel : '');
  late final _stock = TextEditingController(text: num2(_wasBulk ? 0 : (p?.stock ?? 0)));
  late final _buy = TextEditingController(text: num2(_wasBulk ? 0 : (p?.buyPrice ?? 0)));
  late final _sell = TextEditingController(text: num2(_wasBulk ? 0 : (p?.sellPrice ?? 0)));
  late final _min = TextEditingController(text: num2(_wasBulk ? 1 : (p?.minStock ?? 1)));
  late final _max = TextEditingController(text: num2(_wasBulk ? 0 : (p?.maxStock ?? 0)));

  // بالعبوة والكيلو (شيكارة فحم / علبة معسل)
  late final _bagLabel = TextEditingController(text: _wasBulk ? p!.bagName : 'شيكارة');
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

  // وحدات إضافية (مرتبة من الأصغر للأكبر): كل وحدة = عدد من الوحدة اللي قبلها
  final List<_UnitRow> _rows = [];
  int _costIdx = 0; // سعر الشراء مكتوب لأنهي وحدة (0 = الأساسية)

  @override
  void initState() {
    super.initState();
    final pr = p;
    if (pr != null && pr.hasUnits) {
      var prev = 1.0;
      for (final u in pr.units) {
        final per = u.factor / prev;
        _rows.add(
          _UnitRow(name: u.name, per: num2(per), price: num2(u.price), barcode: u.barcode)..priceTouched = true,
        );
        prev = u.factor;
      }
      // المخزون موزّع على الوحدات من الأكبر للأصغر
      var rest = pr.stock;
      for (var i = pr.units.length - 1; i >= 0; i--) {
        final n = (rest / pr.units[i].factor + 0.0000001).floor();
        _rows[i].stock.text = '$n';
        rest = money(rest - n * pr.units[i].factor);
      }
      _stock.text = num2(rest);
      _costIdx = _rows.length;
      _buy.text = num2(money(pr.buyPrice * pr.units.last.factor));
    }
  }

  /// معامل وحدة الصف [i] (0 = الأساسية) أو null لو بيانات الصفوف ناقصة.
  double? _factorAt(int i) {
    var f = 1.0;
    for (var k = 0; k < i; k++) {
      final per = parseNum(_rows[k].per.text);
      if (per == null || per <= 0) return null;
      f *= per;
    }
    return f;
  }

  void _setCostIdx(int idx) {
    final old = _factorAt(_costIdx), nw = _factorAt(idx);
    final cur = parseNum(_buy.text);
    if (old != null && nw != null && cur != null) {
      _buy.text = num2(money(cur / old * nw));
    }
    _costIdx = idx;
  }

  void _suggestUnitPrices() {
    final base = parseNum(_sell.text);
    if (base == null) return;
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final f = _factorAt(i + 1);
      if (!r.priceTouched && f != null) r.price.text = num2(money(base * f));
    }
  }

  void _addRow(String name) {
    setState(() {
      final prevName = _rows.isEmpty ? (_unit.text.trim().isEmpty ? 'قطعة' : _unit.text.trim()) : _rows.last.name.text;
      final per = name == 'قاروصة' && prevName == 'علبة' ? '10' : (name == 'علبة' ? '20' : '');
      _rows.add(_UnitRow(name: name, per: per));
      _suggestUnitPrices();
    });
  }

  void _removeRow(int i) {
    setState(() {
      if (_costIdx != 0) _setCostIdx(0);
      _rows.removeAt(i).dispose();
      _suggestUnitPrices();
    });
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    for (final c in [
      _name, _category, _barcode, _brand, _partNo, _fitment, _spec, _shelf, _warranty, //
      _unit, _stock, _buy, _sell, _min,
      _bagLabel, _bagWeight, _bagPrice, _kiloPrice, _bagCost, _stockBags, _stockLoose, _minKg, _max, _maxKg,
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
      final bagName = _bagLabel.text.trim().isEmpty ? 'شيكارة' : _bagLabel.text.trim();
      if (w <= 0) throw PosException('وزن ال$bagName لازم يكون أكبر من صفر');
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
        bagLabel: bagName == 'شيكارة' ? '' : bagName,
      );
    }
    final stockIn = parseNum(_stock.text);
    final min = parseNum(_min.text), maxS = parseNum(_max.text);
    final buyIn = parseNum(_buy.text);
    final sell = parseNum(_sell.text);
    if (stockIn == null || min == null || maxS == null || buyIn == null || sell == null) {
      throw PosException('تأكد من الأرقام المدخلة');
    }
    double stock = stockIn;
    double buy = buyIn;
    final units = <ProductUnit>[];
    if (_mode == modeUnit) {
      var f = 1.0;
      for (final r in _rows.where((r) => !r.isEmpty)) {
        final n = r.name.text.trim();
        final per = parseNum(r.per.text), price = parseNum(r.price.text), cnt = parseNum(r.stock.text);
        if (n.isEmpty) throw PosException('ادخل اسم كل وحدة');
        if (per == null || per <= 1 || per != per.roundToDouble()) {
          throw PosException('عدد الوحدات الصغيرة جوه \"$n\" لازم يكون رقم صحيح أكبر من 1');
        }
        if (price == null || price <= 0) throw PosException('ادخل سعر بيع \"$n\"');
        if (cnt == null || cnt < 0 || cnt != cnt.roundToDouble()) throw PosException('مخزون \"$n\" لازم يكون رقم صحيح');
        f *= per;
        units.add(ProductUnit(name: n, factor: f, price: price, barcode: r.barcode.text.trim()));
        stock = stock + cnt * f;
      }
      if (units.isNotEmpty) {
        if (_unit.text.trim().isEmpty) throw PosException('ادخل اسم الوحدة الأصغر (مثلاً سيجارة)');
        final costF = _costIdx == 0 ? 1.0 : (_costIdx <= units.length ? units[_costIdx - 1].factor : 1.0);
        buy = buy / costF; // سعر الشراء بيتخزن دايماً للوحدة الأساسية
      }
    }
    return Product(
      id: id,
      name: name,
      category: category,
      barcode: barcode,
      image: _image,
      sellMode: _mode,
      unitLabel: _mode == modeMeter ? 'متر' : (_mode == modeKilo ? 'كجم' : _unit.text.trim()),
      units: units,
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
        if (productPresets.isNotEmpty) ...[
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
      ],
    );
  }

  Widget _unitsSection() {
    final dark = isDark(context);
    final hint = Theme.of(context).hintColor;
    final baseName = _unit.text.trim().isEmpty ? 'قطعة' : _unit.text.trim();
    final baseSell = parseNum(_sell.text);

    // إجمالي المخزون بالوحدة الأساسية من كل الخانات
    var total = parseNum(_stock.text) ?? 0;
    for (var i = 0; i < _rows.length; i++) {
      final f = _factorAt(i + 1);
      final c = parseNum(_rows[i].stock.text);
      if (f != null && c != null) total += c * f;
    }

    final costNames = [baseName, for (final r in _rows) r.name.text.trim().isEmpty ? 'وحدة' : r.name.text.trim()];

    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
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
            'وحدات بيع إضافية (قاروصة، علبة...)',
            style: TextStyle(fontWeight: FontWeight.w800, color: dark ? Brand.gold200 : Brand.gold700),
          ),
          const SizedBox(height: 2),
          Text(
            'الوحدة الأساسية ($baseName) هي الأصغر. ضيف الوحدات من الأصغر للأكبر، وكل وحدة اكتب فيها '
            'كام وحدة من اللي قبلها بتحتوي. مثال: علبة = 20 $baseName، قاروصة = 10 علبة.',
            style: TextStyle(fontSize: 11.5, color: hint),
          ),
          for (var i = 0; i < _rows.length; i++) _unitRowCard(i, i == 0 ? baseName : (_rows[i - 1].name.text.trim().isEmpty ? 'الوحدة السابقة' : _rows[i - 1].name.text.trim()), baseSell),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final n in const ['علبة', 'قاروصة', 'كرتونة', 'باكو'])
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(n, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _addRow(n),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: const Text('وحدة أخرى', style: TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onPressed: () => _addRow(''),
              ),
            ],
          ),
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: 8),
            dropdown<int>(
              label: 'سعر الشراء اللي هتكتبه تحت هو لـ',
              value: _costIdx.clamp(0, _rows.length),
              items: [for (var i = 0; i < costNames.length; i++) DropdownMenuItem(value: i, child: Text(costNames[i]))],
              onChanged: (v) => setState(() => _setCostIdx(v ?? 0)),
            ),
            Text('إجمالي المخزون: ${num2(total)} $baseName', style: TextStyle(fontSize: 12, color: hint)),
          ],
        ],
      ),
    );
  }

  Widget _unitRowCard(int i, String prevName, double? baseSell) {
    final r = _rows[i];
    final f = _factorAt(i + 1);
    final baseName = _unit.text.trim().isEmpty ? 'قطعة' : _unit.text.trim();
    final buy = parseNum(_buy.text);
    final costF = _factorAt(_costIdx);
    double? cost; // تكلفة الوحدة دي
    if (buy != null && costF != null && f != null) cost = buy / costF * f;
    final price = parseNum(r.price.text);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
      decoration: BoxDecoration(
        border: Border.all(color: cardBorder(context)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: field(r.name, 'اسم الوحدة', onChanged: (_) => setState(() {}))),
              const SizedBox(width: 8),
              Expanded(
                child: field(
                  r.per,
                  'بتحتوي على كام $prevName',
                  number: true,
                  onChanged: (_) => setState(_suggestUnitPrices),
                ),
              ),
              IconButton(
                tooltip: 'حذف الوحدة',
                onPressed: () => _removeRow(i),
                icon: const Icon(Icons.delete_outline, color: Colors.red),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: field(
                  r.price,
                  'سعر بيع ${r.name.text.trim().isEmpty ? 'الوحدة' : r.name.text.trim()}',
                  number: true,
                  hint: (baseSell != null && f != null) ? 'المحسوب: ${num2(money(baseSell * f))}' : null,
                  onChanged: (_) => setState(() => r.priceTouched = true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: field(r.stock, 'المخزون (${r.name.text.trim().isEmpty ? 'عدد' : r.name.text.trim()})', number: true, onChanged: (_) => setState(() {}))),
            ],
          ),
          field(r.barcode, 'باركود الوحدة (اختياري)'),
          if (f != null)
            Text(
              '${r.name.text.trim().isEmpty ? 'الوحدة' : r.name.text.trim()} = ${num2(f)} $baseName'
              '${(cost != null && price != null) ? '  •  ربحها ${egp(money(price - cost))}' : ''}',
              style: TextStyle(fontSize: 11.5, color: (cost != null && price != null && price < cost) ? Colors.red.shade600 : Theme.of(context).hintColor),
            ),
        ],
      ),
    );
  }

  Widget _bulkSection() {
    final dark = isDark(context);
    final w = parseNum(_bagWeight.text);
    final bp = parseNum(_bagPrice.text), bc = parseNum(_bagCost.text);
    final bn = _bagLabel.text.trim().isEmpty ? 'شيكارة' : _bagLabel.text.trim();
    final profit = (bp != null && bc != null) ? 'ربح ال$bn: ${egp(money(bp - bc))}' : null;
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
            'بيانات البيع بالعبوة والكيلو (فحم بالشيكارة / معسل بالعلبة)',
            style: TextStyle(fontWeight: FontWeight.w800, color: dark ? Brand.gold200 : Brand.gold700),
          ),
          field(_bagLabel, 'اسم العبوة (شيكارة، علبة، كرتونة...)', onChanged: (_) => setState(() {})),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final n in const ['شيكارة', 'علبة', 'كرتونة', 'باكو'])
                ActionChip(
                  label: Text(n, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _bagLabel.text = n),
                ),
            ],
          ),
          field(_bagWeight, 'وزن ال$bn (كجم) - علبة 250 جم اكتب 0.25', number: true, onChanged: (_) => setState(_suggestKilo)),
          field(_bagPrice, 'سعر بيع ال$bn كاملة', number: true, onChanged: (_) => setState(_suggestKilo)),
          field(
            _kiloPrice,
            'سعر بيع الكيلو (فرط)',
            number: true,
            hint: (bp != null && w != null && w > 0) ? 'المقترح: ${num2(money(bp / w))}' : null,
            onChanged: (_) => _kiloTouched = true,
          ),
          field(_bagCost, 'سعر شراء ال$bn (التكلفة)', number: true, onChanged: (_) => setState(() {})),
          if (profit != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Text(profit, style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w700)),
            ),
          Row(
            children: [
              Expanded(child: field(_stockBags, 'عدد ال$bn', number: true)),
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
                Row(
                  children: [
                    Expanded(child: field(_brand, 'الماركة', hint: 'كليوباترا، مارلبورو، الفخامة...')),
                    const SizedBox(width: 8),
                    Expanded(child: field(_spec, 'النكهة / الحجم', hint: 'تفاحتين / 50 جم / 10 مل')),
                  ],
                ),
                field(_shelf, 'مكان التخزين (رف)'),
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
                  items: const [
                    DropdownMenuItem(value: modeUnit, child: Text('بالقطعة / العلبة / القاروصة / الكرتونة')),
                    DropdownMenuItem(value: modeKilo, child: Text('بالكيلو (معسل / تبغ فرط)')),
                    DropdownMenuItem(value: modeBulk, child: Text('بالعبوة والكيلو (فحم شيكارة / معسل علبة وسايب)')),
                  ],
                  onChanged: (v) => setState(() => _mode = v ?? modeUnit),
                ),
                if (_mode == modeBulk)
                  _bulkSection()
                else ...[
                  if (_mode == modeUnit) ...[
                    field(_unit, 'اسم الوحدة (الأصغر/الفرط): سيجارة، قطعة، علبة...', onChanged: (_) => setState(() {})),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final u in smokeUnits)
                            ActionChip(
                              label: Text(u, style: const TextStyle(fontSize: 12)),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() {
                                _unit.text = u;
                              }),
                            ),
                        ],
                      ),
                    ),
                  ],
                  field(
                    _stock,
                    _mode == modeKilo ? 'الكمية (كجم)' : (_rows.isNotEmpty ? 'فرط (${_unit.text.trim().isEmpty ? 'قطعة' : _unit.text.trim()})' : 'الكمية'),
                    number: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  field(
                    _buy,
                    _mode == modeKilo
                        ? 'سعر شراء الكيلو'
                        : (_rows.isNotEmpty ? 'سعر شراء ${_costIdx == 0 ? (_unit.text.trim().isEmpty ? 'القطعة' : _unit.text.trim()) : _rows[(_costIdx - 1).clamp(0, _rows.length - 1)].name.text.trim()}' : 'سعر الشراء'),
                    number: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  field(
                    _sell,
                    _mode == modeKilo
                        ? 'سعر بيع الكيلو'
                        : (_rows.isNotEmpty ? 'سعر بيع ${_unit.text.trim().isEmpty ? 'القطعة' : _unit.text.trim()} (الفرط)' : 'سعر البيع'),
                    number: true,
                    onChanged: (_) => setState(_suggestUnitPrices),
                  ),
                  if (_mode == modeUnit) _unitsSection(),
                  field(_min, _rows.isNotEmpty ? 'الحد الأدنى (بالوحدة الأصغر)' : 'الحد الأدنى', number: true),
                  field(_max, _rows.isNotEmpty ? 'الحد الأقصى (بالوحدة الأصغر) - 0 بدون حد' : 'الحد الأقصى (0 معناها بدون حد)', number: true),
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
