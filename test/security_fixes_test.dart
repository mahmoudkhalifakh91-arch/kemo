import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/auth.dart';
import 'package:khalifa_pos/core/import_products.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('signOut removes any live session tokens from offline credential cache', () async {
    SharedPreferences.setMockInitialValues({
      'khalifa_fb_session_v1': jsonEncode({
        'uid': 'u1',
        'email': 'boss@shop.com',
        'idToken': 'live-id-token',
        'refreshToken': 'live-refresh-token',
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      }),
      'khalifa_auth_profile_v1': jsonEncode({
        'uid': 'u1',
        'username': 'boss',
        'role': 'manager',
        'active': true,
        'shopId': 'main',
      }),
      'khalifa_cred_cache_v1': jsonEncode({
        'boss@shop.com': {
          'salt': 'abc',
          'hash': 'xyz',
          'profile': {'uid': 'u1', 'username': 'boss', 'role': 'manager', 'active': true, 'shopId': 'main'},
          'session': {
            'uid': 'u1',
            'email': 'boss@shop.com',
            'idToken': 'live-id-token',
            'refreshToken': 'live-refresh-token',
            'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
          },
        },
      }),
    });

    final auth = await AuthService.init();
    await auth.signOut();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('khalifa_fb_session_v1'), isNull);
    expect(prefs.getString('khalifa_auth_profile_v1'), isNull);
    final rawCache = prefs.getString('khalifa_cred_cache_v1');
    expect(rawCache, isNotNull);
    final decoded = jsonDecode(rawCache!) as Map<String, dynamic>;
    final entry = decoded['boss@shop.com'] as Map<String, dynamic>;
    expect(entry.containsKey('session'), isFalse);
  });

  test('PosData blocks non-managers from manager-only mutations', () {
    final d = PosData.sample();
    d.actorIsManager = false;

    expect(
      () => d.saveProduct(
        const Product(id: 999, name: 'Test', category: 'C', stock: 1, buyPrice: 1, sellPrice: 2),
      ),
      throwsA(isA<PosException>()),
    );
    expect(() => d.deleteProduct(1), throwsA(isA<PosException>()));
    expect(() => d.addPurchase(1, 5, 10), throwsA(isA<PosException>()));
    expect(() => d.deleteCustomer(6), throwsA(isA<PosException>()));
    expect(() => d.addDebt(6, 100), throwsA(isA<PosException>()));
    expect(() => d.deleteExpense(1), throwsA(isA<PosException>()));
    expect(
      () => d.saveCustomer(const Customer(id: 6, name: 'أحمد محمد')),
      throwsA(isA<PosException>()),
    );
    expect(
      () => d.saveCustomer(const Customer(id: 500, name: 'New', openingBalance: 10)),
      throwsA(isA<PosException>()),
    );
    expect(
      () => d.saveCustomer(const Customer(id: 500, name: 'New', creditLimit: 500)),
      throwsA(isA<PosException>()),
    );
    // Allowed: adding a brand-new customer with zero openingBalance and creditLimit
    d.saveCustomer(const Customer(id: 501, name: 'Allowed Customer'));
    expect(d.customers.any((c) => c.id == 501), isTrue);
  });

  test('readTable rejects oversized payloads', () {
    final huge = Uint8List(10 * 1024 * 1024 + 1);
    expect(() => readTable(huge), throwsA(isA<PosException>()));
  });
}
