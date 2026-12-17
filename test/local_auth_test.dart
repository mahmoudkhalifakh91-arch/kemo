import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/pos_data.dart' show PosException;
import 'package:khalifa_pos/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('أول تشغيل: محتاج إنشاء مدير، وبعدها الدخول بكلمة المرور الصح بس', () async {
    var a = await LocalAuthService.init();
    expect(a.needsSetup, isTrue);
    final u = await a.setupManager('Owner', 'pass1234');
    expect(u.isManager, isTrue);
    expect(a.needsSetup, isFalse);
    // إعادة فتح التطبيق: الجلسة والمستخدمين متحفظين
    a = await LocalAuthService.init();
    expect(a.restoreUser()?.username, 'owner');
    await a.signOut();
    expect(a.restoreUser(), isNull);
    await expectLater(a.signIn('owner', 'غلط'), throwsA(isA<PosException>()));
    expect((await a.signIn('OWNER', 'pass1234')).username, 'owner');
  });

  test('المدير يضيف موظف ويوقفه ويغيّر كلمة مروره، والموظف مايديرش مستخدمين', () async {
    final a = await LocalAuthService.init();
    await a.setupManager('boss', 'pass1234');
    await a.manageUser({'action': 'create', 'username': 'ali', 'password': '1234', 'role': 'employee'});
    await expectLater(
      a.manageUser({'action': 'create', 'username': 'ALI', 'password': '1234'}),
      throwsA(isA<PosException>()),
    );
    final ali = (await a.listUsers()).firstWhere((u) => u['username'] == 'ali');
    await a.manageUser({'action': 'reset', 'id': ali['id'], 'password': 'newpass'});
    await a.manageUser({'action': 'active', 'id': ali['id'], 'active': false});
    await expectLater(a.signIn('ali', 'newpass'), throwsA(isA<PosException>())); // موقوف
    await a.manageUser({'action': 'active', 'id': ali['id'], 'active': true});
    expect((await a.signIn('ali', 'newpass')).isManager, isFalse);
    await expectLater(a.manageUser({'action': 'delete', 'id': ali['id']}), throwsA(isA<PosException>())); // الجلسة بقت للموظف، فمش مسموح له يدير مستخدمين
  });

  test('مينفعش المدير يحذف أو يوقف نفسه، وتغيير كلمة مروري بيطلب الحالية', () async {
    final a = await LocalAuthService.init();
    await a.setupManager('boss', 'pass1234');
    final id = a.currentUid!;
    await expectLater(a.manageUser({'action': 'delete', 'id': id}), throwsA(isA<PosException>()));
    await expectLater(a.manageUser({'action': 'active', 'id': id, 'active': false}), throwsA(isA<PosException>()));
    await expectLater(a.changeMyPassword('غلط', 'newpass'), throwsA(isA<PosException>()));
    await a.changeMyPassword('pass1234', 'newpass');
    await a.signOut();
    expect((await a.signIn('boss', 'newpass')).isManager, isTrue);
  });
}
