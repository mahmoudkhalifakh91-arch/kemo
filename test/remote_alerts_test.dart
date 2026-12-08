import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/alerts.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/remote_alerts.dart';
import 'package:shared_preferences/shared_preferences.dart';

PosData withStock(double stock) =>
    PosData(products: [Product(id: 1, name: 'صنف', stock: stock, minStock: 5, maxStock: 100)]);

void main() {
  test('Push بيتبعت مرة واحدة لكل عبور للحد، ومفيش سيل وقت التفعيل', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sent = <List<AlertEvent>>[];
    final engine = AlertEngine(prefs, sender: (e) async {
      sent.add(e);
      return true;
    }, canSend: () => true);

    await engine.checkRemote(withStock(20)); // تسجيل الوضع الأول من غير إرسال
    expect(sent, isEmpty);

    await engine.checkRemote(withStock(3)); // نزل تحت الحد الأدنى
    expect(sent.length, 1);
    expect(sent.last.single.tag, 'min-1');

    await engine.checkRemote(withStock(2)); // لسه تحته: مفيش تكرار
    expect(sent.length, 1);

    await engine.checkRemote(withStock(20)); // رجع لطبيعته
    await engine.checkRemote(withStock(3)); // نزل تاني: إشعار جديد
    expect(sent.length, 2);

    await engine.checkRemote(withStock(100)); // وصل للحد الأقصى
    expect(sent.length, 3);
    expect(sent.last.single.tag, 'max-1');
  });

  test('لو الإرسال فشل مفيش علامة "اتبعت"، وبيحاول تاني بعد دقيقتين', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var ok = false;
    var calls = 0;
    final engine = AlertEngine(prefs, sender: (e) async {
      calls++;
      return ok;
    }, canSend: () => true);
    final t0 = DateTime(2026, 12, 5, 12);

    await engine.checkRemote(withStock(20), now: t0);
    await engine.checkRemote(withStock(3), now: t0);
    expect(calls, 1);
    await engine.checkRemote(withStock(3), now: t0.add(const Duration(seconds: 30))); // لسه في فترة الانتظار
    expect(calls, 1);
    ok = true;
    await engine.checkRemote(withStock(3), now: t0.add(const Duration(minutes: 3)));
    expect(calls, 2);
    await engine.checkRemote(withStock(3), now: t0.add(const Duration(minutes: 6)));
    expect(calls, 2);
  });

  test('من غير مستخدم داخل مفيش إرسال ولا تسجيل للوضع', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var calls = 0;
    final engine = AlertEngine(prefs, sender: (e) async {
      calls++;
      return true;
    }); // canSend الافتراضي = false
    await engine.checkRemote(withStock(3));
    await engine.checkRemote(withStock(3));
    expect(calls, 0);
  });
}
