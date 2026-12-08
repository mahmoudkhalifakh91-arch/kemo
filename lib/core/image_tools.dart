import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'pos_data.dart';

const _maxSide = 360;

/// بيصغّر الصورة ويحوّلها JPEG علشان مساحة التخزين (خصوصاً في نسخة المتصفح).
/// الصورة بتطلع عادةً من 15 لـ 40 كيلوبايت.
Uint8List? _compress(Uint8List bytes) {
  var src = img.decodeImage(bytes);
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
  if (bytes.length > 15 * 1024 * 1024) throw PosException('الصورة كبيرة جداً (الحد 15 ميجا)');
  final out = await compute(_compress, bytes);
  if (out == null) throw PosException('تعذر قراءة الصورة، جرّب صورة JPG أو PNG');
  return base64Encode(out);
}
