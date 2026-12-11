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
import '../core/pos_data.dart' show PosException;
import '../export.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'invoice_page.dart';
import 'thermal.dart';
import '../core/device_ids.dart';

/// معاينة فاتورة. لو [commit] اتبعتت تبقى الفاتورة لسه معاينة (مش متسجّلة)،
/// والبيع بيتم فعلاً لما المستخدم يختار طباعة أو حفظ أو مشاركة، وهنا بنستدعي [commit].
Future<void> showInvoice(BuildContext context, PosStore store, Sale sale, {Sale Function()? commit}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreview(store: store, sale: sale, commit: commit),
      ),
    );

class InvoicePreview extends StatefulWidget {
  const InvoicePreview({super.key, required this.store, required this.sale, this.commit});
  final PosStore store;
  final Sale sale;

  /// بيسجّل البيع فعلاً ويرجّع الفاتورة المتسجّلة. null = فاتورة متسجّلة أصلاً.
  final Sale Function()? commit;
  @override
  State<InvoicePreview> createState() => _InvoicePreviewState();
}

class _InvoicePreviewState extends State<InvoicePreview> {
  final _key = GlobalKey();
  late final Uint8List? _logo =
      widget.store.data.settings.storeLogo.isEmpty ? null : base64Decode(widget.store.data.settings.storeLogo);
  bool _busy = false;
  late Sale _sale = widget.sale;
  late bool _committed = widget.commit == null;
  Future<Uint8List>? _pdf; // الـ PDF بيتعمل مرة واحدة ويتستخدم للطباعة والواتساب والحفظ

  @override
  void initState() {
    super.initState();
    // نجهّز الـ PDF من أول ما المعاينة تظهر، علشان لما تدوس طباعة يبقى جاهز.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pdfBytes().then((_) {}, onError: (_) {});
    });
  }

  Future<Uint8List> _pdfBytes() {
    final f = _pdf ??= _buildPdf();
    return f.catchError((Object e) {
      _pdf = null; // لو فشل نحاول من جديد في المرة الجاية
      throw e;
    });
  }

  /// دين العميل قبل الفاتورة دي (فواتير آجلة - مرتجعات - دفعات قبل تاريخها + الرصيد المرحّل).
  double get _previousDebt {
    final id = _sale.customerId;
    if (id == null) return 0;
    final d = widget.store.data;
    final at = _sale.date;
    var debt = 0.0;
    for (final c in d.customers) {
      if (c.id == id) debt += c.openingBalance;
    }
    for (final s in d.sales) {
      if (s.customerId == id && s.number != _sale.number && s.date.isBefore(at)) debt += s.due;
    }
    for (final r in d.returns) {
      if (r.customerId == id && r.date.isBefore(at)) debt -= r.creditReduction;
    }
    for (final p in d.payments) {
      if (p.customerId == id && p.date.isBefore(at)) debt -= p.amount;
    }
    return debt < 0 ? 0 : double.parse(debt.toStringAsFixed(2));
  }

  String get _fileName => 'فاتورة-${invoiceLabel(_sale.number)}.pdf';

  String get _customerPhone {
    if (_sale.customerPhone.isNotEmpty) return _sale.customerPhone;
    final id = _sale.customerId;
    if (id == null) return '';
    for (final c in widget.store.data.customers) {
      if (c.id == id) return c.phone;
    }
    return '';
  }

  /// بنحوّل الفاتورة لصورة علشان العربي يطلع مظبوط 100% في الـ PDF.
  /// الصفحة بعرض 80mm وطولها على قد الفاتورة (رول طابعة الإيصالات).
  Future<Uint8List> _buildPdf() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final logical = boundary.size;
    // 80mm على طابعة 203dpi = حوالي 640 نقطة، يعني 2.1 كفاية (3 كانت بتبطّئ من غير فايدة).
    final image = await boundary.toImage(pixelRatio: 2.1);
    // بنبعت البكسلات الخام للـ PDF بدل PNG: بيوفّر ضغط وفك ضغط الصورة.
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final picture = pw.RawImage(
      bytes: data!.buffer.asUint8List(),
      width: image.width,
      height: image.height,
    );
    image.dispose();
    // 1 بكسل منطقي = 0.75 نقطة (96dpi → 72dpi)، يعني 302px = 80mm
    final w = logical.width * 0.75, h = logical.height * 0.75;
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(w, h),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(picture, width: w, height: h, fit: pw.BoxFit.fill),
      ),
    );
    return doc.save();
  }

  /// أول اختيار (طباعة / حفظ / مشاركة) هو اللي بيتم به البيع فعلاً.
  Future<bool> _ensureCommitted() async {
    final c = widget.commit;
    if (_committed || c == null) return true;
    try {
      final saved = c();
      _committed = true;
      if (saved.number != _sale.number) {
        _sale = saved; // لو الرقم اتغيّر نعيد تجهيز الـ PDF بالفاتورة الفعلية
        _pdf = null;
      }
      if (mounted) setState(() {});
      return true;
    } catch (e) {
      if (mounted) toast(context, e is PosException ? e.message : '$e', error: true);
      return false;
    }
  }

  /// حفظ البيع من غير طباعة.
  Future<void> _saveOnly() async {
    setState(() => _busy = true);
    try {
      if (await _ensureCommitted() && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(Future<void> Function(Uint8List bytes) action) async {
    setState(() => _busy = true);
    try {
      if (!await _ensureCommitted()) return;
      await action(await _pdfBytes());
    } catch (e) {
      if (mounted) toast(context, 'خطأ في توليد الفاتورة: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _message {
    final s = _sale;
    final st = widget.store.data.settings;
    final b = StringBuffer()
      ..writeln(st.storeName)
      ..writeln('فاتورة رقم ${invoiceLabel(s.number)} - ${arDateTime(s.date)}')
      ..writeln('الإجمالي: ${egp(s.total)}');
    if (s.isCredit) {
      b
        ..writeln('المدفوع: ${egp(s.paid)}')
        ..writeln('المتبقي: ${egp(s.due)}');
    }
    b.write(st.thanksText);
    return b.toString();
  }

  Future<void> _whatsapp() => _run((bytes) => shareViaWhatsApp(
        context,
        pdf: bytes,
        fileName: _fileName,
        text: _message,
        phone: _customerPhone,
      ));

  Future<void> _print() => _run((bytes) async {
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: _fileName,
        );
      });

  Future<void> _savePdf() => _run((bytes) async {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
          final location = await getSaveLocation(suggestedName: _fileName);
          if (location == null) return;
          await XFile.fromData(
            bytes,
            mimeType: 'application/pdf',
          ).saveTo(location.path);
          if (mounted) toast(context, 'تم حفظ الفاتورة');
        } else {
          await Printing.sharePdf(bytes: bytes, filename: _fileName);
        }
      });

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Icon(_committed ? Icons.check_circle_outline : Icons.visibility_outlined, size: 18, color: Brand.gold300),
            const SizedBox(width: 8),
            Text(
              _committed ? 'معاينة الفاتورة — ${invoiceLabel(_sale.number)}' : 'معاينة قبل البيع — ${invoiceLabel(_sale.number)}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      backgroundColor: dark ? Brand.darkBg : Brand.slate100,
      body: Column(
        children: [
          if (!_committed)
            Container(
              width: double.infinity,
              color: const Color(0xFFFEF3C7),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: const Text(
                'معاينة فقط: عملية البيع لم تتم بعد. راجع بيانات الفاتورة، وبعدها اختر طريقة الإتمام (طباعة، أو حفظ بدون طباعة، أو واتساب / PDF). للتعديل ارجع للخلف.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF78350F)),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 3)),
                ],
              ),
              child: RepaintBoundary(
                key: _key,
                child: ThermalBW(child: InvoicePage(
                  sale: _sale,
                  settings: widget.store.data.settings,
                  logo: _logo,
                  customerPhone: _customerPhone,
                  previousDebt: _previousDebt,
                )),
              ),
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_committed) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    onPressed: _busy ? null : _saveOnly,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('حفظ بدون طباعة (إتمام البيع)'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(_committed ? 'إغلاق' : 'رجوع للتعديل')),
                ),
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
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('طباعة الفاتورة')),
                ),
              ),
            ],
          ),
            ],
          ),
        ),
      ),
    );
  }
}
