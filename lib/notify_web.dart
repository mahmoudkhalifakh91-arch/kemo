import 'dart:js_interop';

@JS('khalifaNotifyPermission')
external JSString _permission();

@JS('khalifaNotifyRequest')
external JSPromise<JSString> _request();

@JS('khalifaNotify')
external void _show(JSString title, JSString body, JSString tag);

/// granted / denied / default / unsupported
Future<String> notifyPermission() async {
  try {
    return _permission().toDart;
  } catch (_) {
    return 'unsupported';
  }
}

Future<String> notifyRequest() async {
  try {
    return (await _request().toDart).toDart;
  } catch (_) {
    return 'unsupported';
  }
}

Future<void> notifyShow(String title, String body, String tag) async {
  try {
    _show(title.toJS, body.toJS, tag.toJS);
  } catch (_) {}
}

/// المتصفح مفيهوش جدولة وهو مقفول.
Future<bool> notifyDaily(String title, String? body, int hour) async => true;
