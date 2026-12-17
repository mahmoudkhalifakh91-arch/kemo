import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'core/models.dart';
import 'core/pos_data.dart' show PosException;

const _usersKey = 'khalifa_local_users_v1';
const _sessionKey = 'khalifa_local_session_v1';

/// تسجيل دخول ومستخدمين محليين على الجهاز (نسخة الأوفلاين): من غير Firebase ومن غير نت خالص.
/// نفس واجهة [AuthService] علشان باقي التطبيق ميتغيرش. كلمات المرور بتتخزن مشفّرة (SHA-256 مع salt).
/// المستخدمين موجودين على الجهاز ده بس، وكل جهاز له مستخدميه.
class LocalAuthService implements AuthService {
  LocalAuthService._(this._prefs, this._users, this._sessionId);
  final SharedPreferences _prefs;
  final List<Map<String, dynamic>> _users;
  String? _sessionId;

  static Future<LocalAuthService> init() async {
    final prefs = await SharedPreferences.getInstance();
    final users = <Map<String, dynamic>>[];
    final raw = prefs.getString(_usersKey);
    if (raw != null) {
      try {
        for (final e in (jsonDecode(raw) as List)) {
          users.add((e as Map).cast<String, dynamic>());
        }
      } catch (_) {
        // ملف المستخدمين تالف: نبدأ من الأول (هيطلب إنشاء مدير جديد)
        users.clear();
      }
    }
    return LocalAuthService._(prefs, users, prefs.getString(_sessionKey));
  }

  // ---------- أدوات داخلية ----------

  static String _salt() {
    final r = Random.secure();
    return base64UrlEncode(List<int>.generate(16, (_) => r.nextInt(256)));
  }

  static String _hash(String salt, String password) => sha256.convert(utf8.encode('$salt:$password')).toString();

  static String _newId() {
    final r = Random.secure();
    return '${DateTime.now().microsecondsSinceEpoch}${r.nextInt(1 << 20)}';
  }

  Future<void> _persist() => _prefs.setString(_usersKey, jsonEncode(_users));

  Future<void> _setSession(String? id) async {
    _sessionId = id;
    if (id == null) {
      await _prefs.remove(_sessionKey);
    } else {
      await _prefs.setString(_sessionKey, id);
    }
  }

  Map<String, dynamic>? _byId(String? id) {
    if (id == null) return null;
    for (final u in _users) {
      if (u['id'] == id) return u;
    }
    return null;
  }

  Map<String, dynamic>? _byName(String name) {
    final n = name.trim().toLowerCase();
    for (final u in _users) {
      if ('${u['username']}'.toLowerCase() == n) return u;
    }
    return null;
  }

  bool _isManager(Map<String, dynamic> u) => u['role'] == 'manager';

  bool _isActive(Map<String, dynamic> u) => u['active'] == true;

  int _activeManagers() => _users.where((u) => _isManager(u) && _isActive(u)).length;

  AppUser _toUser(Map<String, dynamic> u) => AppUser(
        id: 0,
        username: '${u['username']}',
        role: _isManager(u) ? roleManager : roleEmployee,
        salt: '',
        hash: '',
      );

  void _checkName(String username) {
    if (username.length < 3) throw PosException('اسم المستخدم 3 حروف على الأقل');
    if (username.contains(RegExp(r'\s'))) throw PosException('اسم المستخدم من غير مسافات');
  }

  void _checkPassword(String password) {
    if (password.length < 4) throw PosException('كلمة المرور 4 حروف على الأقل');
  }

  Map<String, dynamic> _newUser(String username, String password, String role) {
    final salt = _salt();
    return {
      'id': _newId(),
      'username': username,
      'role': role,
      'active': true,
      'salt': salt,
      'hash': _hash(salt, password),
    };
  }

  // ---------- الإعداد الأول ----------

  @override
  bool get needsSetup => _users.isEmpty;

  @override
  Future<AppUser> setupManager(String username, String password) async {
    if (_users.isNotEmpty) throw PosException('الحساب اتعمل قبل كده');
    final name = username.trim().toLowerCase();
    _checkName(name);
    _checkPassword(password);
    final u = _newUser(name, password, 'manager');
    _users.add(u);
    await _persist();
    await _setSession('${u['id']}');
    return _toUser(u);
  }

  // ---------- الجلسة ----------

  @override
  String? get currentUid => _sessionId;

  @override
  AppUser? restoreUser() {
    final u = _byId(_sessionId);
    if (u == null || !_isActive(u)) return null;
    return _toUser(u);
  }

  @override
  Future<AppUser> signIn(String identifier, String password) async {
    if (identifier.trim().isEmpty || password.isEmpty) {
      throw PosException('ادخل اسم المستخدم وكلمة المرور');
    }
    final u = _byName(identifier);
    if (u == null || _hash('${u['salt']}', password) != u['hash']) {
      throw PosException('بيانات الدخول غير صحيحة');
    }
    if (!_isActive(u)) throw PosException('الحساب ده موقوف، كلم المدير');
    await _setSession('${u['id']}');
    return _toUser(u);
  }

  @override
  Future<({AppUser? user, bool revoked})> verify() async {
    final u = _byId(_sessionId);
    if (u == null || !_isActive(u)) return (user: null, revoked: true);
    return (user: _toUser(u), revoked: false);
  }

  @override
  Future<void> signOut() => _setSession(null);

  // ---------- إدارة المستخدمين ----------

  @override
  Future<List<Map<String, dynamic>>> listUsers() async {
    final rows = [
      for (final u in _users)
        {
          'id': '${u['id']}',
          'username': '${u['username']}',
          'role': '${u['role']}',
          'active': _isActive(u),
          'shopId': 'local',
        }
    ];
    rows.sort((a, b) => '${a['username']}'.compareTo('${b['username']}'));
    return rows;
  }

  @override
  Future<void> manageUser(Map<String, dynamic> body) async {
    final me = _byId(_sessionId);
    if (me == null || !_isManager(me)) throw PosException('المدير بس يقدر يدير المستخدمين');
    final id = '${body['id'] ?? ''}';
    switch (body['action']) {
      case 'create':
        final name = '${body['username'] ?? ''}'.trim().toLowerCase();
        final password = '${body['password'] ?? ''}';
        _checkName(name);
        _checkPassword(password);
        if (_byName(name) != null) throw PosException('اسم المستخدم مستخدم قبل كده. اختار اسم تاني');
        _users.add(_newUser(name, password, body['role'] == 'manager' ? 'manager' : 'employee'));
        break;
      case 'active':
        if (id == _sessionId) throw PosException('مينفعش توقف حسابك');
        final u = _byId(id);
        if (u == null) throw PosException('المستخدم مش موجود');
        final next = body['active'] == true;
        if (!next && _isManager(u) && _isActive(u) && _activeManagers() <= 1) {
          throw PosException('لازم يفضل مدير واحد شغال على الأقل');
        }
        u['active'] = next;
        break;
      case 'delete':
        if (id == _sessionId) throw PosException('مينفعش تحذف حسابك');
        final u = _byId(id);
        if (u == null) throw PosException('المستخدم مش موجود');
        if (_isManager(u) && _isActive(u) && _activeManagers() <= 1) {
          throw PosException('لازم يفضل مدير واحد شغال على الأقل');
        }
        _users.remove(u);
        break;
      case 'reset':
        // المدير يغيّر كلمة مرور أي مستخدم (متاح في الأوفلاين لأن مفيش سيرفر يسترجعها)
        final u = _byId(id);
        if (u == null) throw PosException('المستخدم مش موجود');
        final password = '${body['password'] ?? ''}';
        _checkPassword(password);
        final salt = _salt();
        u['salt'] = salt;
        u['hash'] = _hash(salt, password);
        break;
      default:
        throw PosException('عملية غير معروفة');
    }
    await _persist();
  }

  @override
  Future<void> changeMyPassword(String current, String next) async {
    final u = _byId(_sessionId);
    if (u == null) throw PosException('سجل دخول الأول');
    _checkPassword(next);
    if (_hash('${u['salt']}', current) != u['hash']) throw PosException('كلمة المرور الحالية غلط');
    final salt = _salt();
    u['salt'] = salt;
    u['hash'] = _hash(salt, next);
    await _persist();
  }

  @override
  Future<void> sendResetCode(String identifier) async =>
      throw PosException('النسخة دي أوفلاين. كلم المدير يغيّر لك كلمة المرور من تبويب المستخدمين');

  // ---------- مش مستخدمين في الأوفلاين (المزامنة مقفولة) ----------

  @override
  Future<String> syncShopId() async => 'local';

  @override
  Future<Object?> fsRequest(String method, String path, [Object? body]) async =>
      throw FsException(0, 'OFFLINE');
}
