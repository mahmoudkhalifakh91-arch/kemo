import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('سجل النشاط بيحفظ اسم وUID وصلاحية منفّذ العملية', () {
    final d = PosData.empty()
      ..actor = 'employee1'
      ..actorUid = 'uid-employee'
      ..actorRole = roleEmployee;

    d.addLog('تحصيل من عميل', 'عميل: 100');

    final log = d.logs.single;
    expect(log.user, 'employee1');
    expect(log.userUid, 'uid-employee');
    expect(log.actorRole, roleEmployee);

    final restored = LogEntry.fromJson(log.toJson());
    expect(restored.user, 'employee1');
    expect(restored.userUid, 'uid-employee');
    expect(restored.actorRole, roleEmployee);
  });

  test('السجل القديم بيتعرض باسم صاحب cashierUid مش اللي فاتح الشاشة', () {
    final legacy = LogEntry.fromJson({
      'id': 123,
      'date': '2026-12-19T10:00:00.000',
      'user': 'manager-open-now',
      'cashierUid': 'uid-employee',
      'action': 'مصروف',
      'details': 'نقل: 50',
    });

    expect(legacy.userUid, 'uid-employee');
    expect(
      legacy.displayUser({'uid-employee': 'employee1', 'uid-manager': 'manager-open-now'}),
      'employee1',
    );
  });

  test('store.mutate بيثبّت هوية المستخدم المنفّذ قبل العملية', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = PosStore.forTest(
      prefs,
      PosData.empty(),
      user: const AppUser(
        id: 7,
        username: 'employee1',
        role: roleEmployee,
        salt: '',
        hash: '',
      ),
    );

    store.mutate((d) => d.addLog('مصروف', 'نقل: 50'));

    final log = store.data.logs.single;
    expect(log.user, 'employee1');
    expect(log.userUid, 'local:7');
    expect(log.actorRole, roleEmployee);
  });
}
