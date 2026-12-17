import 'dart:typed_data';

/// نسخة غير الويب: المشاركة والكاميرا مش متاحة (بنستخدم البدائل في التطبيق).
Future<String> shareFile(Uint8List bytes, String name, String mime, String text) async => 'unsupported';
void openUrl(String url) {}
Future<String?> scanBarcode() async => null;
bool get canScanBarcode => false;
