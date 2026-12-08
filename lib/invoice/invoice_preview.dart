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
import 'invoice_page.dart';
import '../core/device_ids.dart';

Future<void> showInvoice(BuildContext context, PosStore store, Sale sale) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreview(store: store, sale: sale),
      ),
    );

class InvoicePreview extends StatefulWidget {
  const InvoicePreview({super.key, required this.store, required this.sale});
  final PosStore store;
  final Sale sale;
  @override
  State<InvoicePreview> createState() => _InvoicePreviewState();
}

class _InvoicePreviewState extends State<InvoicePreview> {
  final _key = GlobalKey();
  late final Uint8List? _logo =
      widget.store.data.settings.storeLogo.isEmpty ? null : base64Decode(widget.store.data.settings.storeLogo);
  bool _busy = false;

  String get _fileName => 'فاتورة-${invoiceLabel(widget.sale.number)}.pdf';

  String get _customerPhone {
    if (widget.sale.customerPhone.isNotEmpty) return widget.sale.customerPhone;
    final id = widget.sale.customerId;
    if (id == null) return '';
    for (final c in widget.store.data.customers) {
      if (c.id == id) return c.phone;
    }
    return '';
  }

  /// بنحوّل الفاتورة لصورة علشان العربي يطلع مظبوط 100% في الـ PDF.
  /// الصفحة بعرض 80mm وطولها على قد الفاتورة (رول طابعة الإيصالات).
  Future<Uint8List> _buildPdf() async {
    final logo = _logo;
    if (logo != null) await precacheImage(MemoryImage(logo), context);
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final logical = boundary.size;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final picture = pw.MemoryImage(data!.buffer.asUint8List());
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

  Future<void> _run(Future<void> Function(Uint8List bytes) action) async {
    setState(() => _busy = true);
    try {
      await action(await _buildPdf());
    } catch (e) {
      if (mounted) toast(context, 'خطأ في توليد الفاتورة: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _message {
    final s = widget.sale;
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
            const Icon(Icons.check_circle_outline, size: 18, color: Brand.gold300),
            const SizedBox(width: 8),
            Text(
              'معاينة الفاتورة — ${invoiceLabel(widget.sale.number)}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      backgroundColor: dark ? Brand.darkBg : Brand.slate100,
      body: SingleChildScrollView(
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
                child: InvoicePage(
                  sale: widget.sale,
                  settings: widget.store.data.settings,
                  logo: _logo,
                  customerPhone: _customerPhone,
                ),
              ),
            ),
          ),
        ),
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
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('إغلاق'),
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
        ),
      ),
    );
  }
}
