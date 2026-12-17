import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../export.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'invoice_page.dart' show invoiceWidth;
import 'thermal.dart';

/// حركة في كشف الحساب.
class StatementEntry {
  const StatementEntry(this.date, this.title, this.detail, {this.plus = 0, this.minus = 0});
  final DateTime date;
  final String title, detail;
  final double plus, minus; // plus = بيزوّد المبلغ المستحق، minus = بينقصه
}

class StatementData {
  const StatementData(this.entries, this.balance);
  final List<StatementEntry> entries; // الأقدم أولاً
  final double balance;
}

String _n(double v) => v.toStringAsFixed(2).replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+\.)'),
      (m) => '${m[1]},',
    );
String _m(double v) => '${_n(v)} ج.م';
String _shortDate(DateTime d) => arabicDigits('${d.day}/${d.month}/${d.year}');

/// حركات في كل صفحة. الكشف الطويل بيتقسم لصفحات بنفس المقاس (80mm الافتراضي أو A4).
const int statementRowsPerPage = 16;
const int statementRowsPerPageA4 = 16;
const int statementRowsFirstA4 = 11;

/// A4 بدقة 96dpi (794 × 1123 بكسل منطقي = 210 × 297 مم).
const double a4Width = 794, a4Height = 1123;

String _d(DateTime d) => arabicDigits('${d.day}/${d.month}/${d.year}');

class _Row {
  const _Row(this.e, this.running);
  final StatementEntry e;
  final double running;
}

/// كشف حساب بعرض 80mm بنفس تصميم الفاتورة.
/// [rows] هي حركات الصفحة دي بس، و[first]/[last] بيحددوا ظهور الرأس والإجماليات.
class StatementPage extends StatelessWidget {
  const StatementPage._({
    required this.settings,
    required this.logo,
    required this.docTitle,
    required this.partyLabel,
    required this.partyName,
    required this.phone,
    required this.balanceLabel,
    required this.rows,
    required this.first,
    required this.last,
    required this.pageNo,
    required this.pages,
    required this.entriesCount,
    required this.totalPlus,
    required this.totalMinus,
    required this.balance,
    required this.printedAt,
    required this.a4,
    required this.periodText,
    required this.balanceTitle,
    required this.opening,
  });

  final AppSettings settings;
  final Uint8List? logo;
  final String docTitle, partyLabel, partyName, phone, balanceLabel;
  final List<_Row> rows;
  final bool first, last;
  final int pageNo, pages, entriesCount;
  final double totalPlus, totalMinus, balance;
  final DateTime printedAt;

  /// true = ورقة A4، false = إيصال 80mm.
  final bool a4;

  /// نص الفترة (فاضي = كل الحركات)، وعنوان الرصيد النهائي.
  final String periodText, balanceTitle;

  /// رصيد أول الفترة (صفر لو مفيش فلتر تاريخ).
  final double opening;

  /// بيقسم الكشف لصفحات جاهزة للعرض/الطباعة.
  /// [from] و[to] فلتر التاريخ (شاملين اليومين). الحركات اللي قبل [from] بتتلخص في سطر «رصيد سابق».
  static List<StatementPage> paginate({
    required AppSettings settings,
    required Uint8List? logo,
    required String docTitle,
    required String partyLabel,
    required String partyName,
    required String phone,
    required String balanceLabel,
    required StatementData data,
    bool a4 = false,
    DateTime? from,
    DateTime? to,
  }) {
    final start = from == null ? null : DateTime(from.year, from.month, from.day);
    final end = to == null ? null : DateTime(to.year, to.month, to.day).add(const Duration(days: 1));
    final filtered = start != null || end != null;

    var carry = 0.0;
    final inRange = <StatementEntry>[];
    for (final e in data.entries) {
      if (start != null && e.date.isBefore(start)) {
        carry = money(carry + e.plus - e.minus);
      } else if (end != null && !e.date.isBefore(end)) {
        continue;
      } else {
        inRange.add(e);
      }
    }

    var running = carry;
    var plus = 0.0, minus = 0.0;
    final all = <_Row>[];
    if (start != null && carry.abs() > 0.004) {
      all.add(_Row(StatementEntry(DateTime(1970), 'رصيد سابق', 'حتى ${_d(start.subtract(const Duration(days: 1)))}'), carry));
    }
    for (final e in inRange) {
      running = money(running + e.plus - e.minus);
      plus += e.plus;
      minus += e.minus;
      all.add(_Row(e, running));
    }

    final perPage = a4 ? statementRowsPerPageA4 : statementRowsPerPage;
    final firstPer = a4 ? statementRowsFirstA4 : perPage;
    final pages = all.length <= firstPer ? 1 : 1 + ((all.length - firstPer) / perPage).ceil();
    List<_Row> slice(int i) => i == 0 ? all.take(firstPer).toList() : all.skip(firstPer + (i - 1) * perPage).take(perPage).toList();
    final now = DateTime.now();
    final period = !filtered
        ? ''
        : 'من ${start == null ? 'أول حركة' : _d(start)} إلى ${end == null ? 'اليوم' : _d(end.subtract(const Duration(days: 1)))}';
    // من غير فلتر الرصيد هو الرصيد الحالي، ومع الفلتر هو الرصيد في آخر الفترة
    final balance = filtered ? running : data.balance;
    final balanceTitle = !filtered
        ? balanceLabel
        : (end == null ? balanceLabel : '$balanceLabel (حتى ${_d(end.subtract(const Duration(days: 1)))})');
    return [
      for (var i = 0; i < pages; i++)
        StatementPage._(
          settings: settings,
          logo: logo,
          docTitle: docTitle,
          partyLabel: partyLabel,
          partyName: partyName,
          phone: phone,
          balanceLabel: balanceLabel,
          rows: slice(i),
          first: i == 0,
          last: i == pages - 1,
          pageNo: i + 1,
          pages: pages,
          entriesCount: inRange.length,
          totalPlus: money(plus),
          totalMinus: money(minus),
          balance: balance,
          printedAt: now,
          a4: a4,
          periodText: period,
          balanceTitle: balanceTitle,
          opening: carry,
        ),
    ];
  }

  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _rowLine = Color(0xFFF1F5F9);
  static const _red = Color(0xFFDC2626);
  static const _green = Color(0xFF15803D);

  Widget _kv(String k, String v, {Color? valueColor, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(color: _muted)),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                v,
                textAlign: TextAlign.left,
                style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: valueColor),
              ),
            ),
          ],
        ),
      );

  Widget _head(String t, int flex, TextAlign a) => Expanded(
        flex: flex,
        child: Text(t, textAlign: a, style: const TextStyle(color: _muted, fontWeight: FontWeight.w500)),
      );

  Widget _entryRow(_Row r) {
    final e = r.e;
    final hasDate = e.date.year > 1971;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rowLine))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5)),
                if (hasDate) Text(_shortDate(e.date), style: const TextStyle(fontSize: 10, color: _muted)),
                if (e.detail.isNotEmpty) Text(e.detail, style: const TextStyle(fontSize: 10, color: _muted)),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Column(
              children: [
                if (e.plus > 0)
                  Text('+${_n(e.plus)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: _red, fontSize: 11.5)),
                if (e.minus > 0)
                  Text('-${_n(e.minus)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: _green, fontSize: 11.5)),
                if (e.plus <= 0 && e.minus <= 0) const Text('—', textAlign: TextAlign.center),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              _n(r.running),
              textAlign: TextAlign.left,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- تصميم A4 (كشف حساب بجدول: مدين / دائن / رصيد) ----------
  static const _line = Color(0xFFCBD5E1);

  Widget _infoCell(String k, String v, {bool bold = false}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Text(k, style: const TextStyle(color: _muted, fontSize: 12)),
              const SizedBox(width: 8),
              Flexible(child: Text(v, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500))),
            ],
          ),
        ),
      );

  Widget _sumBox(String label, double value, {bool dark = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: dark ? _ink : Colors.white,
            border: Border.all(color: dark ? _ink : _line),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: dark ? Colors.white70 : _muted)),
              const SizedBox(height: 4),
              Text(
                _m(value),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: dark ? Colors.white : _ink),
              ),
            ],
          ),
        ),
      );

  Widget _a4Row(_Row r) {
    final e = r.e;
    final hasDate = e.date.year > 1971;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rowLine))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(hasDate ? _shortDate(e.date) : '', style: const TextStyle(fontSize: 12))),
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (e.detail.isNotEmpty) Text(e.detail, style: const TextStyle(fontSize: 10.5, color: _muted)),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(e.plus > 0 ? _n(e.plus) : '', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, color: _red)),
          ),
          Expanded(
            flex: 2,
            child: Text(e.minus > 0 ? _n(e.minus) : '', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, color: _green)),
          ),
          Expanded(flex: 2, child: Text(_n(r.running), textAlign: TextAlign.left, style: const TextStyle(fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  Widget _a4Table() => Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        color: const Color(0xFFF1F5F9),
        child: Row(
          children: [
            _head('التاريخ', 2, TextAlign.start),
            _head('البيان', 5, TextAlign.start),
            _head('مدين', 2, TextAlign.center),
            _head('دائن', 2, TextAlign.center),
            _head('الرصيد', 2, TextAlign.left),
          ],
        ),
      );


  /// شعار التطبيق (يمين) — الشعار الثابت بتاع Khalifa Tech.
  Widget _appLogo(double h) => Image.asset(
        'assets/logo.png',
        height: h,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );

  /// شعار المحل (النص) لو المحل رافع شعار.
  Widget _storeLogo(double h) => logo == null ? const SizedBox.shrink() : Image.memory(logo!, height: h, fit: BoxFit.contain);

  Widget _buildA4() {
    final thanks = settings.thanksText.replaceAll('\n', ' ').trim();
    return Container(
      width: a4Width,
      constraints: const BoxConstraints(minHeight: a4Height),
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(40, 40, 40, 28),
      child: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, color: _ink, height: 1.5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(width: 170, child: Align(alignment: AlignmentDirectional.centerStart, child: _appLogo(42))),
                Expanded(
                  child: Column(
                    children: [
                      if (logo != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: _storeLogo(48)),
                      Text(settings.storeName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text('كشف حساب', style: TextStyle(fontSize: first ? 26 : 18, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(height: 2, color: _ink),
            const SizedBox(height: 16),
            if (!first) ...[
              Text('$partyLabel $partyName', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: _muted)),
              const SizedBox(height: 10),
            ],
            if (first) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
                child: Column(
                  children: [
                    Row(children: [
                      _infoCell(partyLabel, partyName, bold: true),
                      phone.isNotEmpty ? _infoCell('الهاتف:', phone) : const Expanded(child: SizedBox()),
                    ]),
                    Row(children: [
                      _infoCell('الفترة:', periodText.isEmpty ? 'كل الحركات' : periodText),
                      _infoCell('تاريخ الطباعة:', arDateTime(printedAt)),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _sumBox('رصيد أول الفترة', opening),
                  const SizedBox(width: 10),
                  _sumBox('إجمالي مدين', totalPlus),
                  const SizedBox(width: 10),
                  _sumBox('إجمالي دائن', totalMinus),
                  const SizedBox(width: 10),
                  _sumBox(balanceLabel.replaceAll(':', ''), balance, dark: true),
                ],
              ),
              const SizedBox(height: 18),
            ],
            _a4Table(),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('لا توجد حركات', textAlign: TextAlign.center, style: TextStyle(color: _muted)),
              ),
            for (final r in rows) _a4Row(r),
            const SizedBox(height: 16),
            if (last) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(balanceTitle.replaceAll(':', ''),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                    const SizedBox(width: 8),
                    Text(_m(balance), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                thanks.isEmpty ? settings.storeName : '$thanks — ${settings.storeName}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: _muted),
              ),
              if (settings.storeAddress.isNotEmpty || settings.storePhone.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    [
                      if (settings.storeAddress.isNotEmpty) settings.storeAddress,
                      if (settings.storePhone.isNotEmpty) 'للتواصل: ${settings.storePhone}',
                    ].join('  •  '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                ),
            ] else
              const Text('يتبع في الصفحة التالية', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: _muted)),
            if (pages > 1) ...[
              const SizedBox(height: 6),
              Text('صفحة ${arabicDigits('$pageNo')} من ${arabicDigits('$pages')}',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: _muted)),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (a4) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: _buildA4(),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Container(
          width: a4 ? a4Width : invoiceWidth,
          constraints: BoxConstraints(minHeight: a4 ? a4Height : 0),
          color: Colors.white,
          padding: EdgeInsets.all(a4 ? 44 : 20),
          child: DefaultTextStyle(
            style: TextStyle(fontFamily: 'Cairo', fontSize: a4 ? 13 : 12, color: _ink, height: 1.5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (first) ...[
                  Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(width: 84, child: Align(alignment: AlignmentDirectional.centerStart, child: _appLogo(24))),
                          Expanded(child: Center(child: _storeLogo(44))),
                          const SizedBox(width: 84),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        settings.storeName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      Text(docTitle, style: const TextStyle(fontSize: 12, color: _muted)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const _Dashed(),
                  const SizedBox(height: 8),
                  _kv(partyLabel, partyName, bold: true),
                  if (phone.isNotEmpty) _kv('الهاتف:', phone),
                  if (periodText.isNotEmpty) _kv('الفترة:', periodText, bold: true),
                  _kv('تاريخ الكشف:', arDateTime(printedAt)),
                  _kv('عدد الحركات:', arabicDigits('$entriesCount')),
                  const SizedBox(height: 8),
                  const _Dashed(),
                  const SizedBox(height: 12),
                ] else ...[
                  Text(
                    '${settings.storeName} - $docTitle: $partyName',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                  const SizedBox(height: 8),
                ],
                Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
                    child: Row(
                      children: [
                        _head('البيان', 6, TextAlign.start),
                        _head('المبلغ', 3, TextAlign.center),
                        _head('الرصيد', 3, TextAlign.left),
                      ],
                    ),
                  ),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('لا توجد حركات', textAlign: TextAlign.center, style: TextStyle(color: _muted)),
                  ),
                for (final r in rows) _entryRow(r),
                const SizedBox(height: 12),
                const _Dashed(),
                const SizedBox(height: 8),
                if (last) ...[
                  _kv('إجمالي المسحوب / الفواتير:', _m(totalPlus)),
                  _kv('إجمالي المدفوع / المرتجع:', _m(totalMinus), valueColor: _green),
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.only(top: 8),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            '$balanceTitle:',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _m(balance),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: balance > 0 ? _red : _green,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const _Dashed(),
                  const SizedBox(height: 12),
                  Text(
                    '${settings.thanksText}\nنرحب بكم دائماً في ${settings.storeName}${settings.storeAddress.isEmpty ? '' : '\n${settings.storeAddress}'}${settings.storePhone.isEmpty ? '' : '\nللتواصل: ${settings.storePhone}'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: _muted, height: 1.7),
                  ),
                ] else
                  const Text(
                    'يتبع في الصفحة التالية',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: _muted),
                  ),
                if (pages > 1) ...[
                  const SizedBox(height: 6),
                  Text(
                    'صفحة ${arabicDigits('$pageNo')} من ${arabicDigits('$pages')}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, color: _muted),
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

class _Dashed extends StatelessWidget {
  const _Dashed();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final count = (c.maxWidth / 6).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [for (var i = 0; i < count; i++) Container(width: 3, height: 1, color: const Color(0xFFCBD5E1))],
          );
        },
      );
}

/// معاينة كشف الحساب بشكل الفاتورة مع اختيار المقاس (80mm الافتراضي أو A4) وفلتر التاريخ،
/// وطباعة / PDF / واتساب.
Future<void> showStatement(
  BuildContext context,
  PosStore store, {
  required String docTitle,
  required String partyLabel,
  required String partyName,
  required String phone,
  required String balanceLabel,
  required StatementData data,
}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatementPreview(
          store: store,
          docTitle: docTitle,
          partyLabel: partyLabel,
          partyName: partyName,
          phone: phone,
          balanceLabel: balanceLabel,
          data: data,
        ),
      ),
    );

class StatementPreview extends StatefulWidget {
  const StatementPreview({
    super.key,
    required this.store,
    required this.docTitle,
    required this.partyLabel,
    required this.partyName,
    required this.phone,
    required this.balanceLabel,
    required this.data,
  });
  final PosStore store;
  final String docTitle, partyLabel, partyName, phone, balanceLabel;
  final StatementData data;

  @override
  State<StatementPreview> createState() => _StatementPreviewState();
}

class _StatementPreviewState extends State<StatementPreview> {
  late final Uint8List? _logo =
      widget.store.data.settings.storeLogo.isEmpty ? null : base64Decode(widget.store.data.settings.storeLogo);

  /// المقاس الافتراضي A4.
  bool _a4 = true;
  DateTime? _from, _to;
  late List<StatementPage> _pages = _build();
  late List<GlobalKey> _keys = [for (final _ in _pages) GlobalKey()];
  bool _busy = false;

  Future<Uint8List>? _pdfFuture;

  /// الـ PDF بيتجهّز من أول ما المعاينة تظهر ويتخزّن، فالطباعة والواتساب بيبقوا فوريين.
  /// أي تغيير في المقاس أو الفترة بيلغيه ويجهّزه من جديد.
  Future<Uint8List> _pdfBytes() {
    final f = _pdfFuture ??= _buildPdf();
    return f.catchError((Object e) {
      _pdfFuture = null; // لو فشل نحاول من جديد في المرة الجاية
      throw e;
    });
  }

  void _prewarm() {
    _pdfFuture = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pdfBytes().then((_) {}, onError: (_) {});
    });
  }

  @override
  void initState() {
    super.initState();
    _prewarm();
  }

  List<StatementPage> _build() => StatementPage.paginate(
        settings: widget.store.data.settings,
        logo: _logo,
        docTitle: widget.docTitle,
        partyLabel: widget.partyLabel,
        partyName: widget.partyName,
        phone: widget.phone,
        balanceLabel: widget.balanceLabel,
        data: widget.data,
        a4: _a4,
        from: _from,
        to: _to,
      );

  void _refresh() {
    setState(() {
      _pages = _build();
      _keys = [for (final _ in _pages) GlobalKey()];
    });
    _prewarm();
  }

  Future<void> _pickDate({required bool from}) async {
    final now = DateTime.now();
    final first = widget.data.entries.where((e) => e.date.year > 1971).map((e) => e.date).fold<DateTime?>(
          null,
          (a, b) => a == null || b.isBefore(a) ? b : a,
        );
    final initial = (from ? _from : _to) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime((first ?? now).year - 1),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked == null || !mounted) return;
    if (from) {
      _from = picked;
      if (_to != null && _to!.isBefore(picked)) _to = picked;
    } else {
      _to = picked;
      if (_from != null && _from!.isAfter(picked)) _from = picked;
    }
    _refresh();
  }

  String get _fileName => 'كشف-حساب-${widget.partyName}.pdf';

  String get _message {
    final last = _pages.last;
    final st = widget.store.data.settings;
    final b = StringBuffer()
      ..writeln(st.storeName)
      ..writeln('${widget.docTitle}: ${widget.partyName}');
    if (last.periodText.isNotEmpty) b.writeln('الفترة: ${last.periodText}');
    b
      ..writeln('${last.balanceTitle}: ${egp(last.balance)}')
      ..write(st.thanksText);
    return b.toString();
  }

  /// كل صفحة بتتصوّر لصورة (علشان العربي يطلع مظبوط) وبتتحط في صفحة PDF:
  /// 80mm بطول على قد الصفحة، أو A4 ثابتة.
  Future<Uint8List> _buildPdf() async {
    final logo = _logo;
    await precacheImage(const AssetImage('assets/logo.png'), context);
    if (logo != null && mounted) await precacheImage(MemoryImage(logo), context);
    await WidgetsBinding.instance.endOfFrame;
    final doc = pw.Document();
    for (final k in _keys) {
      final boundary = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final logical = boundary.size;
      // 80mm على طابعة 203dpi يكفيه 2.1، وبنبعت البكسلات الخام بدل PNG علشان نوفّر الضغط وفك الضغط.
      final image = await boundary.toImage(pixelRatio: _a4 ? 2 : 2.1);
      final pw.ImageProvider picture;
      if (_a4) {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        picture = pw.MemoryImage(data!.buffer.asUint8List());
      } else {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        picture = pw.RawImage(bytes: data!.buffer.asUint8List(), width: image.width, height: image.height);
      }
      image.dispose();
      if (_a4) {
        // بنوسّع الصفحة لو الصفحة أطول من A4 (حركات فيها تفاصيل طويلة)، والعرض ثابت 210mm
        final w = PdfPageFormat.a4.width;
        final h = logical.height * (w / logical.width);
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat(w, h < PdfPageFormat.a4.height ? PdfPageFormat.a4.height : h),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Align(
              alignment: pw.Alignment.topCenter,
              child: pw.Image(picture, width: w, height: h, fit: pw.BoxFit.fill),
            ),
          ),
        );
      } else {
        final w = logical.width * 0.75, h = logical.height * 0.75;
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat(w, h),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Image(picture, width: w, height: h, fit: pw.BoxFit.fill),
          ),
        );
      }
    }
    return doc.save();
  }

  Future<void> _run(Future<void> Function(Uint8List bytes) action) async {
    setState(() => _busy = true);
    try {
      await action(await _pdfBytes());
    } catch (e) {
      if (mounted) toast(context, 'خطأ في توليد الكشف: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print() => _run((bytes) async {
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: _fileName);
      });

  Future<void> _savePdf() => _run((bytes) async {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
          final location = await getSaveLocation(suggestedName: _fileName);
          if (location == null) return;
          await XFile.fromData(bytes, mimeType: 'application/pdf').saveTo(location.path);
          if (mounted) toast(context, 'تم حفظ الكشف');
        } else {
          await Printing.sharePdf(bytes: bytes, filename: _fileName);
        }
      });

  Future<void> _whatsapp() => _run((bytes) => shareViaWhatsApp(
        context,
        pdf: bytes,
        fileName: _fileName,
        text: _message,
        phone: widget.phone,
      ));

  Widget _dateButton(String label, DateTime? value, bool from) => OutlinedButton.icon(
        onPressed: () => _pickDate(from: from),
        icon: const Icon(Icons.event, size: 16),
        label: Text(value == null ? label : '$label ${_d(value)}', style: const TextStyle(fontSize: 12.5)),
        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
      );

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'معاينة كشف الحساب — ${widget.partyName}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      backgroundColor: dark ? Brand.darkBg : Brand.slate100,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.surface,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: false, label: Text('إيصال 80mm'), icon: Icon(Icons.receipt_long, size: 16)),
                    ButtonSegment(value: true, label: Text('A4'), icon: Icon(Icons.description_outlined, size: 16)),
                  ],
                  selected: {_a4},
                  onSelectionChanged: (v) {
                    _a4 = v.first;
                    _refresh();
                  },
                ),
                _dateButton('من', _from, true),
                _dateButton('إلى', _to, false),
                if (_from != null || _to != null)
                  TextButton.icon(
                    onPressed: () {
                      _from = null;
                      _to = null;
                      _refresh();
                    },
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('كل الحركات'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      for (var i = 0; i < _pages.length; i++) ...[
                        if (i > 0) const SizedBox(height: 14),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 3))],
                          ),
                          child: RepaintBoundary(key: _keys[i], child: _a4 ? _pages[i] : ThermalBW(child: _pages[i])),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(top: BorderSide(color: cardBorder(context))),
          ),
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إغلاق')),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _savePdf,
                  icon: const Icon(Icons.picture_as_pdf, size: 18),
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('حفظ / مشاركة PDF')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _whatsapp,
                  icon: const Icon(Icons.share, size: 18),
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('واتساب')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _print,
                  icon: const Icon(Icons.print, size: 18),
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('طباعة الكشف')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
