import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/statement.dart';
import '../export.dart';
import '../theme.dart';
import '../widgets.dart';
import 'statement_page.dart';
import 'thermal.dart';

Future<void> showStatementPreview(BuildContext context, StatementDoc doc) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => StatementPreview(doc: doc)),
    );

/// معاينة كشف الحساب قبل الطباعة: 80mm (الافتراضي، زي الفواتير) أو A4.
class StatementPreview extends StatefulWidget {
  const StatementPreview({super.key, required this.doc});
  final StatementDoc doc;
  @override
  State<StatementPreview> createState() => _StatementPreviewState();
}

class _StatementPreviewState extends State<StatementPreview> {
  final _receiptKey = GlobalKey();
  final List<GlobalKey> _pageKeys = [];
  StatementPaper _paper = StatementPaper.mm80;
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

  int get _pageCount => a4PageSizes(widget.doc.view.rows.length).length;

  String get _fileName => 'كشف-حساب-${widget.doc.partyName}.pdf';

  void _ensureKeys(int n) {
    while (_pageKeys.length < n) {
      _pageKeys.add(GlobalKey());
    }
  }

  Future<({Uint8List png, Size size})> _capture(GlobalKey key, double ratio) async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final size = boundary.size;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return (png: data!.buffer.asUint8List(), size: size);
  }

  /// بنحوّل الكشف لصورة علشان العربي يطلع مظبوط 100% في الـ PDF (زي الفاتورة).
  Future<Uint8List> _buildPdf() async {
    final logo = widget.doc.logo;
    await precacheImage(const AssetImage('assets/logo.png'), context);
    if (logo != null && mounted) await precacheImage(MemoryImage(logo), context);
    await WidgetsBinding.instance.endOfFrame;
    final pdf = pw.Document();
    if (_paper == StatementPaper.mm80) {
      // صفحة واحدة بعرض 80mm وطولها على قد الكشف (رول طابعة الإيصالات).
      // 1 بكسل منطقي = 0.75 نقطة (96dpi → 72dpi)، يعني 302px = 80mm
      // 2.1 كفاية لطابعة 203dpi، والبكسلات الخام أسرع من PNG.
      final boundary = _receiptKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final size = boundary.size;
      final raw = await boundary.toImage(pixelRatio: 2.1);
      final rawData = await raw.toByteData(format: ui.ImageByteFormat.rawRgba);
      final img = pw.RawImage(bytes: rawData!.buffer.asUint8List(), width: raw.width, height: raw.height);
      raw.dispose();
      final w = size.width * 0.75, h = size.height * 0.75;
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(w, h),
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(img, width: w, height: h, fit: pw.BoxFit.fill),
        ),
      );
    } else {
      const fmt = PdfPageFormat.a4;
      for (var i = 0; i < _pageCount; i++) {
        final c = await _capture(_pageKeys[i], 2);
        final img = pw.MemoryImage(c.png);
        pdf.addPage(
          pw.Page(
            pageFormat: fmt,
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Image(img, width: fmt.width, height: fmt.height, fit: pw.BoxFit.fill),
          ),
        );
      }
    }
    return pdf.save();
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

  Future<void> _savePdf() => _run((bytes) => sharePdfBytes(context, bytes, _fileName));

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    _ensureKeys(_pageCount);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.receipt_long, size: 18, color: Brand.gold300),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'معاينة كشف الحساب — ${widget.doc.partyName}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      backgroundColor: dark ? Brand.darkBg : Brand.slate100,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                const Text('حجم الورق:', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 12),
                Expanded(
                  child: SegmentedButton<StatementPaper>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: StatementPaper.mm80,
                        label: Text('80mm'),
                        icon: Icon(Icons.receipt_long, size: 18),
                      ),
                      ButtonSegment(
                        value: StatementPaper.a4,
                        label: Text('A4'),
                        icon: Icon(Icons.description_outlined, size: 18),
                      ),
                    ],
                    selected: {_paper},
                    onSelectionChanged: (s) {
                      setState(() => _paper = s.first);
                      _prewarm();
                    },
                  ),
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
                  child: _paper == StatementPaper.mm80
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: const [
                              BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 3)),
                            ],
                          ),
                          child: RepaintBoundary(
                            key: _receiptKey,
                            child: ThermalBW(child: StatementReceipt(doc: widget.doc)),
                          ),
                        )
                      : StatementA4Pages(doc: widget.doc, pageKeys: _pageKeys),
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
