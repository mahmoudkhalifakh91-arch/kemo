/// إشعارات أندرويد. باقي المنصات (ويندوز) التنبيهات فيها جوه التطبيق بس.
import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

const _dailyId = 1;
final _plugin = FlutterLocalNotificationsPlugin();
Future<void>? _ready;

const _details = NotificationDetails(
  android: AndroidNotificationDetails(
    'stock_alerts',
    'تنبيهات المخزون',
    channelDescription: 'الأصناف اللي وصلت للحد الأدنى أو الأقصى',
    importance: Importance.high,
    priority: Priority.high,
  ),
);

Future<void> _init() => _ready ??= _initOnce();

Future<void> _initOnce() async {
  await _plugin.initialize(
    const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
  );
  // القناة لازم تكون موجودة قبل ما يوصل أي Push علشان يظهر بنفس الأهمية العالية.
  await _android?.createNotificationChannel(
    const AndroidNotificationChannel(
      'stock_alerts',
      'تنبيهات المخزون',
      description: 'الأصناف اللي وصلت للحد الأدنى أو الأقصى',
      importance: Importance.high,
    ),
  );
}

AndroidFlutterLocalNotificationsPlugin? get _android =>
    _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

/// رقم ثابت لكل tag علشان نفس الصنف ما يتكررش في قايمة الإشعارات.
int _id(String tag) => tag.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x3fffffff) + 100;

Future<String> notifyPermission() async {
  if (!Platform.isAndroid) return 'unsupported';
  try {
    await _init();
    return (await _android?.areNotificationsEnabled()) == true ? 'granted' : 'default';
  } catch (_) {
    return 'unsupported';
  }
}

Future<String> notifyRequest() async {
  if (!Platform.isAndroid) return 'unsupported';
  try {
    await _init();
    return (await _android?.requestNotificationsPermission()) == true ? 'granted' : 'denied';
  } catch (_) {
    return 'unsupported';
  }
}

Future<void> notifyShow(String title, String body, String tag) async {
  if (!Platform.isAndroid) return;
  try {
    await _init();
    await _plugin.show(_id(tag), title, body, _details);
  } catch (_) {}
}

/// إشعار يومي مجدول بيوصل حتى لو التطبيق مقفول. [body] = null بيلغيه.
Future<bool> notifyDaily(String title, String? body, int hour) async {
  if (!Platform.isAndroid) return true;
  try {
    await _init();
    await _plugin.cancel(_dailyId);
    if (body == null) return true;
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day, hour);
    if (!next.isAfter(now)) next = DateTime(now.year, now.month, now.day + 1, hour);
    await _plugin.zonedSchedule(
      _dailyId,
      title,
      body,
      tz.TZDateTime.from(next, tz.UTC),
      _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    return true;
  } catch (_) {
    return false;
  }
}
