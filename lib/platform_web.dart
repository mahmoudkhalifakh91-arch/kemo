import 'dart:js_interop';
import 'dart:typed_data';

@JS('khalifaShareFile')
external JSPromise<JSString> _shareFile(JSUint8Array bytes, JSString name, JSString mime, JSString text);

@JS('khalifaOpenUrl')
external void _openUrl(JSString url);

@JS('khalifaScanBarcode')
external JSPromise<JSString> _scan();

/// بيفتح قائمة المشاركة في المتصفح (واتساب وغيره). النتيجة: ok / cancel / fail / unsupported
Future<String> shareFile(Uint8List bytes, String name, String mime, String text) async {
  try {
    return (await _shareFile(bytes.toJS, name.toJS, mime.toJS, text.toJS).toDart).toDart;
  } catch (_) {
    return 'unsupported';
  }
}

void openUrl(String url) {
  try {
    _openUrl(url.toJS);
  } catch (_) {}
}

/// بيفتح الكاميرا ويقرا باركود. بيرجع null لو اتلغى أو فشل.
Future<String?> scanBarcode() async {
  try {
    final r = (await _scan().toDart).toDart;
    return r.isEmpty ? null : r;
  } catch (_) {
    return null;
  }
}

bool get canScanBarcode => true;
