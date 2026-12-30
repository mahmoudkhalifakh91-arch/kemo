import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'pos_data.dart';

const _maxSide = 360;
const _maxRawBytes = 10 * 1024 * 1024;
const _maxPixels = 25 * 1000 * 1000;

/// بيصغّر الصورة ويحوّلها JPEG علشان مساحة التخزين (خصوصاً في نسخة المتصفح).
/// الصورة بتطلع عادةً من 15 لـ 40 كيلوبايت.
Uint8List? _compress(Uint8List bytes) {
  final decoder = img.findDecoderForData(bytes);
  if (decoder == null) return null;
  final info = decoder.startDecode(bytes);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width * info.height > _maxPixels) {
    return null;
  }
  var src = decoder.decodeFrame(0);
  if (src == null) return null;
  src = img.bakeOrientation(src);
  if (src.width > _maxSide || src.height > _maxSide) {
    src = src.width >= src.height
        ? img.copyResize(src, width: _maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(src, height: _maxSide, interpolation: img.Interpolation.average);
  }
  if (src.numChannels == 4) {
    // الشفافية بتبقى سودا في JPEG، فنحط خلفية بيضا
    final bg = img.Image(width: src.width, height: src.height, numChannels: 3);
    img.fill(bg, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(bg, src);
    src = bg;
  }
  return Uint8List.fromList(img.encodeJpg(src, quality: 78));
}

/// يفتح اختيار ملف صورة ويرجّع base64 للصورة المصغّرة، أو null لو اتلغى.
Future<String?> pickProductImage() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'images',
        extensions: ['png', 'jpg', 'jpeg', 'webp'],
        mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
      ),
    ],
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (bytes.length > _maxRawBytes) throw PosException('الصورة كبيرة جداً (الحد 10 ميجا)');
  final out = await compute(_compress, bytes);
  if (out == null) throw PosException('تعذر قراءة الصورة، جرّب صورة JPG أو PNG');
  return base64Encode(out);
}
