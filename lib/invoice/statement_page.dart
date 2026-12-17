import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/statement.dart';
import 'invoice_page.dart' show invoiceWidth;

/// حجم ورق الطباعة. الافتراضي 80mm (رول الإيصالات) زي الفواتير.
enum StatementPaper { mm80, a4 }

/// A4 بعرض 96dpi (210mm × 297mm).
const double a4PageWidth = 794;
const double a4PageHeight = 1123;

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _line = Color(0xFFCBD5E1);
const _rowLine = Color(0xFFF1F5F9);
const _plusColor = Color(0xFFB91C1C);
const _minusColor = Color(0xFF15803D);

String _n(double v) => v.toStringAsFixed(2).replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+\.)'),
      (m) => '${m[1]},',
    );
String _m(double v) => '${_n(v)} ج.م';
String _shortDate(DateTime d) => arabicDigits('${d.day}/${d.month}/${d.year}');

/// رقم بترتيب شمال-لليمين (علشان علامة + و - تفضل على شمال الرقم حتى جوه نص عربي).
Widget _ltr(String s, {double size = 11.5, FontWeight weight = FontWeight.w600, Color? color, TextAlign align = TextAlign.left}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        s,
        textAlign: align,
        style: TextStyle(fontSize: size, fontWeight: weight, color: color),
      ),
    );

/// شعار التطبيق (Khalifa Tech) — بيظهر على اليمين في رأس الكشف.
Widget _appLogo(double h) => Image.asset(
      'assets/logo.png',
      height: h,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );

Widget _kv(String k, String v, {bool bold = false}) => Padding(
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
              style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
        ],
      ),
    );

/// خط متقطع زي حدود الإيصال.
class _Dashed extends StatelessWidget {
  const _Dashed();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final count = (c.maxWidth / 6).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < count; i++) Container(width: 3, height: 1, color: _line),
            ],
          );
        },
      );
}

// =============================== 80mm ===============================

/// كشف حساب بعرض 80mm بنفس تصميم الفاتورة (الطول حسب عدد الحركات).
class StatementReceipt extends StatelessWidget {
  const StatementReceipt({super.key, required this.doc});
  final StatementDoc doc;

  Widget _amount(StatementEntry e) {
    if (e.plus > 0.004) return _ltr('+${_n(e.plus)}', color: _plusColor, align: TextAlign.center);
    if (e.minus > 0.004) return _ltr('-${_n(e.minus)}', color: _minusColor, align: TextAlign.center);
    return const Text('—', textAlign: TextAlign.center, style: TextStyle(color: _muted));
  }

  Widget _row(StatementRow r) {
    final e = r.entry;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rowLine))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5)),
                Text(_shortDate(e.date), style: const TextStyle(fontSize: 10, color: _muted)),
                if (e.detail.isNotEmpty) Text(e.detail, style: const TextStyle(fontSize: 10, color: _muted)),
              ],
            ),
          ),
          Expanded(flex: 3, child: _amount(e)),
          Expanded(flex: 3, child: _ltr(_n(r.balance), weight: FontWeight.w700)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = doc.view;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Container(
          width: invoiceWidth,
          color: Colors.white,
          padding: const EdgeInsets.all(20),
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _ink, height: 1.5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // رأس الكشف
                Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(width: 84, child: Align(alignment: AlignmentDirectional.centerStart, child: _appLogo(24))),
                        Expanded(
                          child: Center(
                            child: doc.logo == null ? const SizedBox.shrink() : Image.memory(doc.logo!, height: 44, fit: BoxFit.contain),
                          ),
                        ),
                        const SizedBox(width: 84),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      doc.storeName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    const Text('كشف حساب', style: TextStyle(fontSize: 12, color: _muted)),
                  ],
                ),
                const SizedBox(height: 12),
                const _Dashed(),
                const SizedBox(height: 8),
                _kv('${doc.partyLabel}:', doc.partyName, bold: true),
                if (doc.phone.isNotEmpty) _kv('الهاتف:', doc.phone),
                _kv('الفترة:', doc.periodText),
                _kv('تاريخ الطباعة:', arDateTime(doc.printedAt)),
                const SizedBox(height: 8),
                const _Dashed(),
                const SizedBox(height: 12),
                // الحركات
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
                  child: const Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text('البيان', style: TextStyle(color: _muted, fontWeight: FontWeight.w500)),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'المبلغ',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _muted, fontWeight: FontWeight.w500),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'الرصيد',
                          textAlign: TextAlign.left,
                          style: TextStyle(color: _muted, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                if (doc.filtered)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rowLine))),
                    child: Row(
                      children: [
                        const Expanded(
                          flex: 8,
                          child: Text('رصيد أول الفترة', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5)),
                        ),
                        Expanded(flex: 3, child: _ltr(_n(v.opening), weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                if (v.rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'لا توجد حركات',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _muted),
                    ),
                  ),
                for (final r in v.rows) _row(r),
                const SizedBox(height: 12),
                const _Dashed(),
                const SizedBox(height: 8),
                // الإجماليات
                _kv('إجمالي ${doc.plusLabel}:', _m(v.totalPlus)),
                _kv('إجمالي ${doc.minusLabel}:', _m(v.totalMinus)),
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.only(top: 8),
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${doc.closingLabel}:',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(_m(v.closing), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const _Dashed(),
                const SizedBox(height: 12),
                Text(
                  '${doc.thanksText}\nنرحب بكم دائماً في ${doc.storeName}${doc.storeAddress.isEmpty ? '' : '\n${doc.storeAddress}'}${doc.storePhone.isEmpty ? '' : '\nللتواصل: ${doc.storePhone}'}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: _muted, height: 1.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ================================ A4 ================================

/// ارتفاع ثابت لصف الحركة في A4 (علشان تقسيم الصفحات يبقى مضمون).
const double _a4RowHeight = 48;

/// كشف حساب A4: صفحات بحجم ثابت، كل صفحة جوه RepaintBoundary بمفتاحها ([pageKeys]).
/// عدد المفاتيح لازم يكون على الأقل بعدد الصفحات (a4PageSizes).
class StatementA4Pages extends StatelessWidget {
  const StatementA4Pages({super.key, required this.doc, required this.pageKeys});
  final StatementDoc doc;
  final List<GlobalKey> pageKeys;

  static const _shadow = [
    BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 3)),
  ];

  @override
  Widget build(BuildContext context) {
    final sizes = a4PageSizes(doc.view.rows.length);
    var from = 0;
    final pages = <Widget>[];
    for (var i = 0; i < sizes.length; i++) {
      final rows = doc.view.rows.sublist(from, from + sizes[i]);
      from += sizes[i];
      pages.add(
        Padding(
          padding: EdgeInsets.only(bottom: i == sizes.length - 1 ? 0 : 16),
          child: DecoratedBox(
            decoration: const BoxDecoration(boxShadow: _shadow),
            child: RepaintBoundary(
              key: pageKeys[i],
              child: _page(i, sizes.length, rows),
            ),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Column(mainAxisSize: MainAxisSize.min, children: pages),
      ),
    );
  }

  Widget _page(int index, int count, List<StatementRow> rows) {
    final first = index == 0;
    final last = index == count - 1;
    return Container(
      width: a4PageWidth,
      height: a4PageHeight,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 20),
      child: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _ink, height: 1.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (first) ..._firstHeader() else ..._slimHeader(),
            _tableHeader(),
            if (first && doc.filtered) _openingRow(),
            if (rows.isEmpty && first)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('لا توجد حركات', textAlign: TextAlign.center, style: TextStyle(color: _muted)),
              ),
            for (final r in rows) _row(r),
            if (last) _footer(),
            const Spacer(),
            Text(
              'صفحة ${arabicDigits('${index + 1}')} من ${arabicDigits('$count')}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10, color: _muted),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _firstHeader() {
    final v = doc.view;
    return [
      SizedBox(
        height: 60,
        child: Row(
          children: [
            // يمين: شعار التطبيق
            SizedBox(width: 170, child: Align(alignment: AlignmentDirectional.centerStart, child: _appLogo(44))),
            // النص: شعار المحل + اسمه
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (doc.logo != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 10),
                      child: Image.memory(doc.logo!, height: 52, fit: BoxFit.contain),
                    ),
                  Flexible(
                    child: Text(
                      doc.storeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            // شمال: عنوان الكشف
            const SizedBox(
              width: 170,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text('كشف حساب', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Container(height: 2, color: _ink),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _kv('${doc.partyLabel}:', doc.partyName, bold: true)),
                const SizedBox(width: 24),
                Expanded(
                  child: doc.phone.isEmpty ? const SizedBox() : _kv('الهاتف:', doc.phone),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: _kv('الفترة:', doc.periodText)),
                const SizedBox(width: 24),
                Expanded(child: _kv('تاريخ الطباعة:', arDateTime(doc.printedAt))),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(child: _statBox('رصيد أول الفترة', _m(v.opening))),
          const SizedBox(width: 8),
          Expanded(child: _statBox('إجمالي ${doc.plusLabel}', _m(v.totalPlus))),
          const SizedBox(width: 8),
          Expanded(child: _statBox('إجمالي ${doc.minusLabel}', _m(v.totalMinus))),
          const SizedBox(width: 8),
          Expanded(child: _statBox(doc.closingLabel, _m(v.closing), strong: true)),
        ],
      ),
      const SizedBox(height: 14),
    ];
  }

  Widget _statBox(String label, String value, {bool strong = false}) => Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: strong ? _ink : const Color(0xFFF8FAFC),
          border: Border.all(color: strong ? _ink : _line),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: strong ? Colors.white70 : _muted),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: strong ? Colors.white : _ink,
                ),
              ),
            ),
          ],
        ),
      );

  List<Widget> _slimHeader() => [
        SizedBox(
          height: 36,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(doc.storeName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              Flexible(
                child: Text(
                  'كشف حساب ${doc.partyLabel}: ${doc.partyName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: _muted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(height: 2, color: _ink),
        const SizedBox(height: 8),
      ];

  // أعمدة الجدول: التاريخ | البيان | زيادة | نقص | الرصيد
  static const double _dateW = 96, _plusW = 104, _minusW = 104, _balW = 112;

  Widget _tableHeader() {
    const s = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _muted);
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: const BoxDecoration(
        color: Color(0xFFF1F5F9),
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          const SizedBox(width: _dateW, child: Text('التاريخ', style: s)),
          const Expanded(child: Text('البيان', style: s)),
          SizedBox(width: _plusW, child: Text(doc.plusLabel, textAlign: TextAlign.left, style: s)),
          SizedBox(width: _minusW, child: Text(doc.minusLabel, textAlign: TextAlign.left, style: s)),
          const SizedBox(width: _balW, child: Text('الرصيد', textAlign: TextAlign.left, style: s)),
        ],
      ),
    );
  }

  Widget _openingRow() => Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rowLine))),
        child: Row(
          children: [
            const Expanded(
              child: Text('رصيد أول الفترة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            ),
            SizedBox(width: _balW, child: _ltr(_n(doc.view.opening), size: 12, weight: FontWeight.w700)),
          ],
        ),
      );

  Widget _row(StatementRow r) {
    final e = r.entry;
    return Container(
      height: _a4RowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rowLine))),
      child: Row(
        children: [
          SizedBox(width: _dateW, child: Text(_shortDate(e.date), style: const TextStyle(fontSize: 11))),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3),
                ),
                if (e.detail.isNotEmpty)
                  Text(
                    e.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9.5, color: _muted, height: 1.3),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: _plusW,
            child: e.plus > 0.004 ? _ltr(_n(e.plus), size: 12, color: _plusColor) : const SizedBox(),
          ),
          SizedBox(
            width: _minusW,
            child: e.minus > 0.004 ? _ltr(_n(e.minus), size: 12, color: _minusColor) : const SizedBox(),
          ),
          SizedBox(width: _balW, child: _ltr(_n(r.balance), size: 12, weight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _footer() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(6)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  doc.closingLabel,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                Text(
                  _m(doc.view.closing),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${doc.thanksText} — ${doc.storeName}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: _muted),
          ),
          if (doc.storeAddress.isNotEmpty || doc.storePhone.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                [
                  if (doc.storeAddress.isNotEmpty) doc.storeAddress,
                  if (doc.storePhone.isNotEmpty) 'للتواصل: ${doc.storePhone}',
                ].join('  •  '),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: _muted),
              ),
            ),
        ],
      );
}
