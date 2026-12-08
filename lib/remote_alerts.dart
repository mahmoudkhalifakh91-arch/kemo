/// أحداث المخزون لباقي أجهزة المدير. على الخطة المجانية (Spark) مفيش سيرفر يبعت Push،
/// فالإرسال متوقف (sendShopAlerts بترجع false) والتنبيهات المحلية على كل جهاز شغالة عادي.
class AlertEvent {
  const AlertEvent(this.title, this.body, this.tag);
  final String title, body, tag;
  Map<String, String> toJson() => {'title': title, 'body': body, 'tag': tag};
}

typedef AlertSender = Future<bool> Function(List<AlertEvent> events);

Future<bool> sendShopAlerts(List<AlertEvent> events) async => false;
