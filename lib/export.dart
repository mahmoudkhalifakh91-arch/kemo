import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'platform_stub.dart' if (dart.library.js_interop) 'platform_web.dart' as platform;
import 'widgets.dart';

/// بيصوّر ويدجت (RepaintBoundary) ويطلعه PDF بصفحات A4 (بنفس أسلوب الفاتورة علشان العربي يطلع مظبوط).
Future<Uint8List> boundaryToPdf(GlobalKey key) async {
  await WidgetsBinding.instance.endOfFrame;
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2);
  const pageW = 595.0, pageH = 842.0, margin = 24.0;
  final scale = (pageW - margin * 2) / image.width; // نقطة لكل بكسل
  final rowsPerPage = ((pageH - margin * 2) / scale).floor();
  final doc = pw.Document();
  for (var top = 0; top < image.height; top += rowsPerPage) {
    final h = (image.height - top) < rowsPerPage ? image.height - top : rowsPerPage;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, image.width.toDouble(), h.toDouble()), Paint()..color = Colors.white);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, top.toDouble(), image.width.toDouble(), h.toDouble()),
      Rect.fromLTWH(0, 0, image.width.toDouble(), h.toDouble()),
      Paint(),
    );
    final piece = await recorder.endRecording().toImage(image.width, h);
    final data = await piece.toByteData(format: ui.ImageByteFormat.png);
    piece.dispose();
    final mem = pw.MemoryImage(data!.buffer.asUint8List());
    doc.addPage(
      pw.Page(
        pageFormat: const PdfPageFormat(pageW, pageH),
        margin: const pw.EdgeInsets.all(margin),
        build: (_) => pw.Align(
          alignment: pw.Alignment.topCenter,
          child: pw.Image(mem, width: image.width * scale, height: h * scale, fit: pw.BoxFit.fill),
        ),
      ),
    );
  }
  image.dispose();
  return doc.save();
}

Future<void> sharePdfBytes(BuildContext context, Uint8List bytes, String fileName) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    final location = await getSaveLocation(suggestedName: fileName);
    if (location == null) return;
    await XFile.fromData(bytes, mimeType: 'application/pdf').saveTo(location.path);
    if (context.mounted) toast(context, 'تم حفظ الملف');
  } else {
    await Printing.sharePdf(bytes: bytes, filename: fileName);
  }
}

String _csvCell(String v) {
  final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(v) ? "'$v" : v;
  return '"${safe.replaceAll('"', '""')}"';
}

/// ملف CSV بيتفتح في Excel (مع BOM علشان العربي يظهر صح).
Future<void> saveCsv(BuildContext context, String fileName, List<List<String>> rows) async {
  final text = '\uFEFF${rows.map((r) => r.map(_csvCell).join(',')).join('\r\n')}';
  final bytes = Uint8List.fromList(_utf8(text));
  if (kIsWeb) {
    await XFile.fromData(bytes, mimeType: 'text/csv', name: fileName).saveTo(fileName);
    if (context.mounted) toast(context, 'تم تحميل الملف');
  } else if (defaultTargetPlatform == TargetPlatform.windows) {
    final location = await getSaveLocation(suggestedName: fileName);
    if (location == null) return;
    await XFile.fromData(bytes, mimeType: 'text/csv').saveTo(location.path);
    if (context.mounted) toast(context, 'تم حفظ الملف');
  } else {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) toast(context, 'تم نسخ البيانات (الصقها في Excel)');
  }
}

List<int> _utf8(String s) => Uint8List.fromList(const Utf8Encoder().convert(s));

/// رقم واتساب بالصيغة الدولية (مصر افتراضياً).
String waNumber(String phone) {
  var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('0')) d = '20${d.substring(1)}';
  return d;
}

/// بيشارك ملف (واتساب...) لو المتصفح يدعم، وإلا بيفتح واتساب برسالة نصية.
Future<void> shareViaWhatsApp(
  BuildContext context, {
  required Uint8List? pdf,
  required String fileName,
  required String text,
  String phone = '',
}) async {
  if (pdf != null) {
    final r = await platform.shareFile(pdf, fileName, 'application/pdf', text);
    if (r == 'ok' || r == 'cancel') return;
  }
  final number = waNumber(phone);
  final url = 'https://wa.me/${number.isEmpty ? '' : number}?text=${Uri.encodeComponent(text)}';
  if (kIsWeb) {
    platform.openUrl(url);
  } else {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) toast(context, 'تم نسخ الرسالة، الصقها في واتساب');
  }
}
