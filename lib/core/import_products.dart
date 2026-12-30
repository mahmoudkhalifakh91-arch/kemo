/// استيراد الأصناف من ملف Excel (xlsx) أو CSV. Dart صافي بدون Flutter علشان يتجرب بسهولة.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'auto_parts.dart';
import 'format.dart';
import 'models.dart';
import 'pos_data.dart';

/// عناوين أعمدة نموذج الاستيراد.
const importTemplateHeader = [
  'الاسم',
  'الفئة',
  'الباركود',
  'طريقة البيع',
  'الوحدة',
  'الكمية',
  'سعر الشراء',
  'سعر البيع',
  'الحد الأدنى',
  'الحد الأقصى',
  'وزن الشيكارة',
  'سعر الكيلو',
];

const importTemplateRows = [
  ['مفتاح كهرباء', 'كهرباء', '6221234567890', 'قطعة', 'قطعة', '50', '25', '40', '5', '0', '', ''],
  ['كابل نحاس 2.5', 'كهرباء', '', 'متر', '', '200', '12', '18', '20', '0', '', ''],
  ['مسامير 3 بوصة', 'حدايد', '', 'كيلو', '', '80', '30', '45', '10', '0', '', ''],
  ['أسمنت أسود', 'مواد بناء', '', 'شيكارة', '', '40', '180', '210', '5', '0', '50', ''],
];

// ---------------------------------------------------------------- قراءة الملف

const _maxImportBytes = 10 * 1024 * 1024; // 10 MB
const _maxZipEntries = 200;
const _maxZipUncompressed = 30 * 1024 * 1024; // 30 MB
const _maxXmlEntryBytes = 15 * 1024 * 1024; // 15 MB

/// بيقرا الملف (xlsx أو csv) ويرجّعه كجدول نصوص (صف = قائمة خلايا).
List<List<String>> readTable(Uint8List bytes) {
  if (bytes.length > _maxImportBytes) {
    throw PosException('حجم الملف كبير جداً (الحد الأقصى 10 ميجا)');
  }
  if (bytes.length >= 4 && bytes[0] == 0xD0 && bytes[1] == 0xCF) {
    throw PosException('الملف بصيغة xls القديمة. احفظه من Excel بصيغة xlsx أو csv وجرب تاني');
  }
  final isZip = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;
  final table = isZip ? _readXlsx(bytes) : _readCsv(bytes);
  return table.where((r) => r.any((c) => c.isNotEmpty)).toList();
}

String _safeCharFromCode(int? code) =>
    (code != null && code >= 0 && code <= 0x10FFFF) ? String.fromCharCode(code) : '';

String _unescape(String s) => s
    .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]{1,8});'), (m) => _safeCharFromCode(int.tryParse(m[1]!, radix: 16)))
    .replaceAllMapped(RegExp(r'&#([0-9]{1,8});'), (m) => _safeCharFromCode(int.tryParse(m[1]!)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _xmlText(String s) {
  final clean = s.replaceAll(RegExp(r'<rPh\b.*?</rPh>', dotAll: true), '');
  final b = StringBuffer();
  for (final m in RegExp(r'<t\b[^>]*?(?:/>|>(.*?)</t>)', dotAll: true).allMatches(clean)) {
    b.write(m.group(1) ?? '');
  }
  return _unescape(b.toString());
}

int _colIndex(String letters) {
  var n = 0;
  for (final u in letters.codeUnits) {
    n = n * 26 + (u - 64);
  }
  return n - 1;
}

String _numText(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '';
  final d = double.tryParse(t);
  if (d == null || !d.isFinite) return t;
  if (d == d.roundToDouble() && d.abs() < 1e15) return d.round().toString();
  return d.toString();
}

List<List<String>> _readXlsx(Uint8List bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw PosException('تعذر فتح الملف. تأكد إنه ملف Excel بصيغة xlsx');
  }
  if (archive.files.length > _maxZipEntries) {
    throw PosException('ملف Excel غير مدعوم أو يحتوي على عدد كبير جداً من الملفات الداخلية');
  }
  var totalUncompressed = 0;
  for (final f in archive.files) {
    if (!f.isFile) continue;
    totalUncompressed += f.size;
    if (totalUncompressed > _maxZipUncompressed) {
      throw PosException('حجم ملف Excel بعد فك الضغط كبير جداً');
    }
  }
  String? text(String name) {
    for (final f in archive.files) {
      if (f.isFile && f.name == name) {
        final raw = f.content as List<int>;
        if (raw.length > _maxXmlEntryBytes) {
          throw PosException('محتوى ملف Excel أكبر من الحد المسموح');
        }
        return utf8.decode(raw, allowMalformed: true);
      }
    }
    return null;
  }

  final shared = <String>[];
  final ss = text('xl/sharedStrings.xml');
  if (ss != null) {
    for (final m in RegExp(r'<si\b[^>]*?(?:/>|>(.*?)</si>)', dotAll: true).allMatches(ss)) {
      shared.add(_xmlText(m.group(1) ?? ''));
    }
  }

  final sheets = archive.files
      .where((f) => f.isFile && RegExp(r'^xl/worksheets/[^/]+\.xml$').hasMatch(f.name))
      .map((f) => f.name)
      .toList()
    ..sort();
  if (sheets.isEmpty) throw PosException('مفيش أوراق (Sheets) في الملف');
  final xml = text(sheets.first) ?? '';

  final rows = <List<String>>[];
  for (final r in RegExp(r'<row\b[^>]*?(?:/>|>(.*?)</row>)', dotAll: true).allMatches(xml)) {
    final body = r.group(1);
    if (body == null) continue;
    final cells = <int, String>{};
    var maxCol = -1, seq = 0;
    for (final c in RegExp(r'<c\b([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true).allMatches(body)) {
      final attrs = c.group(1) ?? '';
      final inner = c.group(2) ?? '';
      final ref = RegExp(r'\sr="([A-Za-z]+)[0-9]*"').firstMatch(attrs)?.group(1);
      final col = ref == null ? seq : _colIndex(ref.toUpperCase());
      seq = col + 1;
      final t = RegExp(r'\st="([^"]*)"').firstMatch(attrs)?.group(1) ?? 'n';
      var v = '';
      if (t == 'inlineStr') {
        v = _xmlText(inner);
      } else {
        final raw = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(inner)?.group(1) ?? '';
        if (t == 's') {
          final i = int.tryParse(raw.trim());
          v = (i != null && i >= 0 && i < shared.length) ? shared[i] : '';
        } else if (t == 'str' || t == 'e') {
          v = _unescape(raw);
        } else if (t == 'b') {
          v = raw.trim() == '1' ? '1' : '0';
        } else {
          v = _numText(raw);
        }
      }
      cells[col] = v.trim();
      if (col > maxCol) maxCol = col;
    }
    rows.add([for (var i = 0; i <= maxCol; i++) cells[i] ?? '']);
  }
  return rows;
}

List<List<String>> _readCsv(Uint8List bytes) {
  var s = utf8.decode(bytes, allowMalformed: true);
  if (s.startsWith('\uFEFF')) s = s.substring(1);
  final firstLine = s.split('\n').first;
  var delim = ',';
  var best = -1;
  for (final d in [',', ';', '\t']) {
    final n = d.allMatches(firstLine).length;
    if (n > best) {
      best = n;
      delim = d;
    }
  }
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;
  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == delim) {
      endCell();
    } else if (ch == '\n') {
      endRow();
    } else if (ch != '\r') {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

// ---------------------------------------------------------------- فهم الأعمدة

String _norm(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
  t = t.replaceAll(RegExp('[\u0623\u0625\u0622]'), '\u0627'); // أ إ آ -> ا
  t = t.replaceAll('\u0629', '\u0647'); // ة -> ه
  t = t.replaceAll('\u0649', '\u064A'); // ى -> ي
  t = t.replaceAll(RegExp(r'[\s()\[\]/\\\-_.:*]+'), '');
  return t;
}

const _synonyms = <String, List<String>>{
  'name': ['الاسم', 'اسم الصنف', 'اسم المنتج', 'الصنف', 'المنتج', 'اسم', 'name', 'product', 'item'],
  'category': ['الفئة', 'القسم', 'التصنيف', 'category'],
  'barcode': ['الباركود', 'باركود', 'الكود', 'كود', 'barcode', 'code'],
  'mode': ['طريقة البيع', 'نوع البيع', 'النوع', 'mode', 'type'],
  'unit': ['الوحدة', 'وحدة القياس', 'unit'],
  'stock': ['الكمية', 'كمية المخزون', 'المخزون', 'الرصيد', 'stock', 'qty', 'quantity'],
  'buy': ['سعر الشراء', 'الشراء', 'التكلفة', 'سعر التكلفة', 'سعر الجملة', 'buy', 'cost'],
  'sell': ['سعر البيع', 'سعر الجمهور', 'السعر', 'sell', 'price'],
  'min': ['الحد الأدنى', 'حد الطلب', 'حد أدنى', 'min', 'minstock'],
  'max': ['الحد الأقصى', 'حد أقصى', 'max', 'maxstock'],
  'bagWeight': ['وزن الشيكارة', 'وزن الشكارة', 'وزن الشيكاره', 'bagweight', 'weight'],
  'kiloPrice': ['سعر الكيلو', 'kiloprice'],
  'partNo': ['رقم القطعة', 'رقم الموديل', 'رقم الصنف', 'رقم الاوريجينال', 'partno', 'partnumber', 'oem'],
  'brand': ['الماركة', 'ماركة', 'الشركة المصنعة', 'brand', 'make'],
  'fitment': ['السيارات', 'السيارات المتوافقة', 'تركب على', 'التوافق', 'fitment', 'cars'],
  'spec': ['المواصفات', 'المواصفة', 'الجهد والامبير', 'spec', 'specs'],
  'condition': ['الحالة', 'condition'],
  'shelf': ['الرف', 'مكان التخزين', 'الموقع', 'shelf', 'location'],
  'warranty': ['الضمان', 'الضمان بالايام', 'مدة الضمان', 'warranty'],
};

const _colLabels = <String, String>{
  'stock': 'الكمية',
  'buy': 'سعر الشراء',
  'sell': 'سعر البيع',
  'min': 'الحد الأدنى',
  'max': 'الحد الأقصى',
  'bagWeight': 'وزن الشيكارة',
  'kiloPrice': 'سعر الكيلو',
  'warranty': 'الضمان',
};

// ---------------------------------------------------------------- المعاينة والاستيراد

typedef ProductBuilder = Product Function(int id, String image);

class ImportRow {
  ImportRow.ok({required this.line, required this.name, required this.barcode, required this.build}) : error = null;
  ImportRow.bad({required this.line, required this.error})
      : name = '',
        barcode = '',
        build = null;
  final int line;
  final String name, barcode;
  final String? error;
  final ProductBuilder? build;
  bool get ok => build != null;
}

class ImportPreview {
  ImportPreview(this.rows, this.addCount, this.updateCount);
  final List<ImportRow> rows;
  final int addCount, updateCount;
  List<ImportRow> get good => rows.where((r) => r.ok).toList();
  List<ImportRow> get bad => rows.where((r) => !r.ok).toList();
}

class ImportResult {
  ImportResult(this.added, this.updated, this.failed);
  final int added, updated;
  final List<String> failed;
}

Product? _find(PosData d, String name, String barcode) {
  if (barcode.isNotEmpty) {
    for (final p in d.products) {
      if (p.barcode == barcode) return p;
    }
  }
  final n = _norm(name);
  for (final p in d.products) {
    if (_norm(p.name) == n) return p;
  }
  return null;
}

/// بيحوّل الجدول لأصناف جاهزة للاستيراد (من غير ما يغيّر في البيانات).
ImportPreview parseProducts(List<List<String>> table, PosData data) {
  final lookup = <String, String>{
    for (final e in _synonyms.entries)
      for (final s in e.value) _norm(s): e.key,
  };

  var headerAt = -1;
  var cols = <String, int>{};
  for (var i = 0; i < table.length && i < 10; i++) {
    final m = <String, int>{};
    for (var c = 0; c < table[i].length; c++) {
      final key = lookup[_norm(table[i][c])];
      if (key != null && !m.containsKey(key)) m[key] = c;
    }
    if (m.containsKey('name')) {
      headerAt = i;
      cols = m;
      break;
    }
  }
  if (headerAt < 0) {
    throw PosException('مش لاقي عمود "الاسم" في الصف الأول. حمّل النموذج واتبع نفس العناوين');
  }

  String cell(List<String> r, String key) {
    final c = cols[key];
    return (c == null || c >= r.length) ? '' : r[c].trim();
  }

  final rows = <ImportRow>[];
  var add = 0, upd = 0;
  for (var i = headerAt + 1; i < table.length; i++) {
    final r = table[i];
    final line = i + 1;
    final name = cell(r, 'name');
    if (name.isEmpty) {
      rows.add(ImportRow.bad(line: line, error: 'سطر $line: الاسم فاضي'));
      continue;
    }
    try {
      double numCol(String key, double def) {
        final v = cell(r, key);
        if (v.isEmpty) return def;
        final n = parseNum(v);
        if (n == null) throw PosException('سطر $line ($name): قيمة غير صحيحة في "${_colLabels[key]}"');
        return n;
      }

      final category = cell(r, 'category');
      final barcode = cell(r, 'barcode');
      final partNo = cell(r, 'partNo'), brand = cell(r, 'brand'), fitment = cell(r, 'fitment');
      final spec = cell(r, 'spec'), condition = cell(r, 'condition'), shelf = cell(r, 'shelf');
      final warrantyDays = numCol('warranty', 0).round();
      final modeText = _norm(cell(r, 'mode'));
      String mode;
      if (modeText.isEmpty || modeText.contains('قطع') || modeText.contains('وحد') || modeText == 'unit' || modeText == 'piece') {
        mode = modeUnit;
      } else if (modeText.contains('متر') || modeText == 'meter') {
        mode = modeMeter;
      } else if (modeText.contains('شيكار') || modeText.contains('شكار') || modeText == 'bulk' || modeText == 'bag') {
        mode = modeBulk;
      } else if (modeText.contains('كيلو') || modeText.contains('كجم') || modeText.contains('وزن') || modeText == 'kilo' || modeText == 'kg') {
        mode = modeKilo;
      } else {
        throw PosException('سطر $line ($name): طريقة البيع "${cell(r, 'mode')}" مش مفهومة (قطعة / متر / شيكارة)');
      }

      ProductBuilder build;
      if (mode == modeBulk) {
        final w = numCol('bagWeight', 50);
        if (w <= 0) throw PosException('سطر $line ($name): وزن الشيكارة لازم يكون أكبر من صفر');
        final bags = numCol('stock', 0);
        final bagCost = numCol('buy', 0);
        final bagPrice = numCol('sell', 0);
        final kilo = numCol('kiloPrice', 0);
        final minBags = numCol('min', 1);
        final maxBags = numCol('max', 0);
        build = (id, image) => Product(
              id: id,
              name: name,
              category: category,
              barcode: barcode,
              image: image,
              sellMode: modeBulk,
              unitLabel: 'كجم',
              partNo: partNo,
              brand: brand,
              fitment: fitment,
              spec: spec,
              condition: normalizeCondition(condition),
              shelf: shelf,
              warrantyDays: warrantyDays,
              stock: money(bags * w),
              minStock: money(minBags * w),
              maxStock: money(maxBags * w),
              buyPrice: bagCost / w,
              sellPrice: kilo > 0 ? kilo : money(bagPrice / w),
              bagWeightKg: w,
              bagPrice: bagPrice,
            );
      } else {
        final unit = cell(r, 'unit');
        final stock = numCol('stock', 0);
        final buy = numCol('buy', 0);
        final sell = numCol('sell', 0);
        final min = numCol('min', 1);
        final max = numCol('max', 0);
        build = (id, image) => Product(
              id: id,
              name: name,
              category: category,
              barcode: barcode,
              image: image,
              sellMode: mode,
              unitLabel: mode == modeMeter ? 'متر' : (mode == modeKilo ? 'كجم' : unit),
              partNo: partNo,
              brand: brand,
              fitment: fitment,
              spec: spec,
              condition: normalizeCondition(condition),
              shelf: shelf,
              warrantyDays: warrantyDays,
              stock: stock,
              minStock: min,
              maxStock: max,
              buyPrice: buy,
              sellPrice: sell,
            );
      }
      rows.add(ImportRow.ok(line: line, name: name, barcode: barcode, build: build));
      if (_find(data, name, barcode) == null) {
        add++;
      } else {
        upd++;
      }
    } on PosException catch (e) {
      rows.add(ImportRow.bad(line: line, error: e.message));
    }
  }
  if (rows.isEmpty) throw PosException('الملف مفيهوش أصناف تحت صف العناوين');
  return ImportPreview(rows, add, upd);
}

/// بيطبّق الاستيراد: الصنف الموجود (بنفس الباركود أو الاسم) بيتحدّث وصورته بتفضل، والجديد بيتضاف.
ImportResult importProducts(PosData d, ImportPreview preview) {
  var added = 0, updated = 0;
  final failed = <String>[for (final r in preview.bad) r.error!];
  for (final r in preview.good) {
    final ex = _find(d, r.name, r.barcode);
    final p = r.build!(ex?.id ?? d.newId(), ex?.image ?? '');
    try {
      d.saveProduct(p);
      if (ex == null) {
        added++;
      } else {
        updated++;
      }
    } on PosException catch (e) {
      failed.add('سطر ${r.line} (${r.name}): ${e.message}');
    }
  }
  if (added + updated > 0) d.addLog('استيراد أصناف', 'جديد $added، تحديث $updated');
  return ImportResult(added, updated, failed);
}
