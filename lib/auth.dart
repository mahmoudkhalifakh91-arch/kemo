import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show Hmac, sha256;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'core/login_email.dart';
import 'core/models.dart';
import 'core/pos_data.dart' show PosException;

const _profileKey = 'khalifa_auth_profile_v1';
const _sessionKey = 'khalifa_fb_session_v1';
const _credKey = 'khalifa_cred_cache_v1'; // نسخة محلية للدخول وإنت أوفلاين (هاش كلمة المرور بس)
const _timeout = Duration(seconds: 20);
const _fs =
    'https://firestore.googleapis.com/v1/projects/$firebaseProjectId/databases/(default)/documents';

/// خطأ راجع من Firebase (كود زي EMAIL_EXISTS أو حالة HTTP).
class _FbError implements Exception {
  _FbError(this.code, this.status);
  final String code;
  final int status;
}

/// خطأ من Firestore في طبقة المزامنة. status = 0 معناه مفيش اتصال.
class FsException implements Exception {
  FsException(this.status, this.code, [this.message = '']);
  final int status;

  /// زي ALREADY_EXISTS أو PERMISSION_DENIED أو RESOURCE_EXHAUSTED أو OFFLINE.
  final String code;
  final String message;
  bool get offline => status == 0;
  @override
  String toString() => 'FsException($status, $code, $message)';
}

/// Firebase وقّف المحاولات مؤقتاً (429) بسبب كثرة الطلبات/المحاولات.
bool isFirebaseRateLimit(int status, String code) =>
    status == 429 ||
    code == 'HTTP_429' ||
    code == 'TOO_MANY_ATTEMPTS_TRY_LATER' ||
    code == 'RESOURCE_EXHAUSTED';

/// مفيش اتصال بالإنترنت.
class _Offline implements Exception {
  const _Offline();
}

/// مفيش جلسة صالحة (اتشالت أو الحساب اتقفل من Firebase).
class _NoSession implements Exception {
  const _NoSession();
}

class _Session {
  _Session(
    this.uid,
    this.email,
    this.idToken,
    this.refreshToken,
    this.expiresAt,
  );
  final String uid, email, idToken, refreshToken;
  final DateTime expiresAt;

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'email': email,
    'idToken': idToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.millisecondsSinceEpoch,
  };

  static _Session? decode(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return _Session(
        m['uid'] as String,
        m['email'] as String,
        m['idToken'] as String,
        m['refreshToken'] as String,
        DateTime.fromMillisecondsSinceEpoch(m['expiresAt'] as int),
      );
    } catch (_) {
      return null;
    }
  }

  /// من رد signIn / signUp / update بتاع Firebase Auth.
  static _Session fromAuth(Map<String, dynamic> r, String email) => _Session(
    '${r['localId']}',
    email,
    '${r['idToken']}',
    '${r['refreshToken']}',
    DateTime.now().add(
      Duration(seconds: int.tryParse('${r['expiresIn']}') ?? 3600),
    ),
  );
}

/// تسجيل الدخول عن طريق Firebase Authentication، وبيانات المستخدم (الاسم والصلاحية والمحل)
/// في Firestore (مجموعة users). بنكلم Firebase بواجهة REST العادية، فنفس الكود شغال على
/// أندرويد وويندوز والويب من غير مكتبات Firebase الثقيلة.
/// الجلسة بتتحفظ على الجهاز، ونسخة من بيانات المستخدم علشان التطبيق يفتح من غير نت.
/// مصدر الصلاحيات الحقيقي هو Firestore (قواعد firebase/firestore.rules)، والنسخة المحلية للعرض بس.
class AuthService {
  AuthService._(this._prefs, this._session);
  final SharedPreferences _prefs;
  _Session? _session;
  List<Map<String, dynamic>>? _usersCache;
  DateTime? _usersCacheAt;
  String? _usersCacheKey;

  static Future<AuthService> init() async {
    if (firebaseApiKey.startsWith('PUT_') ||
        firebaseProjectId.startsWith('PUT_')) {
      throw StateError('Firebase config missing in lib/config.dart');
    }
    final prefs = await SharedPreferences.getInstance();
    return AuthService._(prefs, _Session.decode(prefs.getString(_sessionKey)));
  }

  // ---------- طبقة الشبكة ----------

  Future<Object?> _call(Future<http.Response> Function() request) async {
    final http.Response r;
    try {
      r = await request().timeout(_timeout);
    } catch (_) {
      throw const _Offline();
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (r.statusCode >= 400) {
      var msg = '';
      if (body is Map && body['error'] is Map) {
        final e = body['error'] as Map;
        msg = '${e['message'] ?? e['status'] ?? ''}';
      }
      var code =
          RegExp(r'[A-Z][A-Z0-9_]+').firstMatch(msg)?.group(0) ??
          'HTTP_${r.statusCode}';
      if (msg.contains('API key')) code = 'API_KEY_INVALID';
      if (msg.contains('blocked') || msg.contains('referer'))
        code = 'KEY_RESTRICTED';
      throw _FbError(code, r.statusCode);
    }
    return body;
  }

  Map<String, String> _json([String? token]) => {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<Map<String, dynamic>> _auth(
    String method,
    Map<String, dynamic> body,
  ) async {
    final uri = Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:$method?key=$firebaseApiKey',
    );
    final r = await _call(
      () => http.post(uri, headers: _json(), body: jsonEncode(body)),
    );
    return (r as Map).cast<String, dynamic>();
  }

  Future<void> _saveSession(_Session? s) async {
    _session = s;
    if (s == null) {
      await _prefs.remove(_sessionKey);
    } else {
      await _prefs.setString(_sessionKey, jsonEncode(s.toJson()));
    }
  }

  /// توكن صالح (بيتجدد لوحده قبل ما ينتهي). بيرمي _NoSession لو الحساب اتقفل أو اتشال.
  Future<String> _token() async {
    final s = _session;
    if (s == null) throw const _NoSession();
    if (s.expiresAt.isAfter(DateTime.now().add(const Duration(minutes: 1))))
      return s.idToken;
    try {
      final uri = Uri.parse(
        'https://securetoken.googleapis.com/v1/token?key=$firebaseApiKey',
      );
      final r = (await _call(
        () => http.post(
          uri,
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': s.refreshToken,
          },
        ),
      ) as Map).cast<String, dynamic>();
      final next = _Session(
        s.uid,
        s.email,
        '${r['id_token']}',
        '${r['refresh_token'] ?? s.refreshToken}',
        DateTime.now().add(
          Duration(seconds: int.tryParse('${r['expires_in']}') ?? 3600),
        ),
      );
      await _saveSession(next);
      return next.idToken;
    } on _FbError catch (e) {
      if (e.status == 400 || e.status == 401) {
        await _dropCred(s.email);
        await _saveSession(null);
        throw const _NoSession();
      }
      rethrow;
    }
  }

  // ---------- بيانات المستخدم (Firestore) ----------

  Map<String, dynamic> _readDoc(Map doc) {
    final f = (doc['fields'] as Map?) ?? const {};
    String str(String k) => '${(f[k] as Map?)?['stringValue'] ?? ''}';
    return {
      'id': '${doc['name']}'.split('/').last,
      'username': str('username'),
      'role': str('role'),
      'active': (f['active'] as Map?)?['booleanValue'] == true,
      'shopId': str('shopId'),
    };
  }

  /// null = مفيش صف للمستخدم (مش مربوط بمحل).
  Future<Map<String, dynamic>?> _fetchProfile() async {
    final uid = _session?.uid;
    if (uid == null) throw const _NoSession();
    final token = await _token();
    try {
      final r = await _call(
        () => http.get(Uri.parse('$_fs/users/$uid'), headers: _json(token)),
      );
      return _readDoc(r as Map);
    } on _FbError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  Future<String> _shopId() async {
    final cached = cachedShopId;
    if (cached != null) return cached;
    final p = await _fetchProfile();
    final s = p?['shopId'];
    if (s is String && s.isNotEmpty) return s;
    throw PosException('الحساب مش مربوط بمحل، كلم المدير');
  }

  /// معرّف المستخدم الحالي على السيرفر.
  String? get currentUid => _session?.uid;

  Map<String, dynamic>? get _cachedProfile {
    final raw = _prefs.getString(_profileKey);
    if (raw == null) return null;
    try {
      final profile = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final uid = profile['uid'];
      if (uid != null && _session != null && uid != _session!.uid) return null;
      return profile;
    } catch (_) {
      return null;
    }
  }

  /// المحل المحفوظ من آخر دخول، من غير ما نكلم السيرفر.
  String? get cachedShopId {
    final shop = _cachedProfile?['shopId'];
    return shop is String && shop.isNotEmpty ? shop : null;
  }

  /// الصلاحية المحفوظة من آخر دخول: manager / employee.
  String? get cachedRole {
    final role = _cachedProfile?['role'];
    return role is String && role.isNotEmpty ? role : null;
  }

  /// معرّف المحل (بتستخدمه المزامنة).
  Future<String> syncShopId() => _shopId();

  /// طلب Firestore REST للمزامنة. [path] بيتضاف على .../documents
  /// (مثلاً '/shops/x/ops' أو ':commit'). بيرمي FsException.
  Future<Object?> fsRequest(String method, String path, [Object? body]) async {
    final String token;
    try {
      token = await _token();
    } on _Offline {
      throw FsException(0, 'OFFLINE');
    } on _NoSession {
      throw FsException(401, 'NO_SESSION');
    } on _FbError catch (e) {
      throw FsException(e.status, e.code);
    }
    final uri = Uri.parse('$_fs$path');
    final http.Response r;
    try {
      final headers = _json(token);
      final Future<http.Response> req = method == 'GET'
          ? http.get(uri, headers: headers)
          : http.post(
              uri,
              headers: headers,
              body: jsonEncode(body ?? const <String, dynamic>{}),
            );
      r = await req.timeout(const Duration(seconds: 40));
    } catch (_) {
      throw FsException(0, 'OFFLINE');
    }
    Object? parsed;
    try {
      parsed = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      parsed = null;
    }
    if (r.statusCode >= 400) {
      var code = 'HTTP_${r.statusCode}';
      var msg = '';
      Object? err = parsed is Map ? parsed['error'] : null;
      if (err is Map) {
        code = '${err['status'] ?? code}';
        msg = '${err['message'] ?? ''}';
      }
      throw FsException(r.statusCode, code, msg);
    }
    return parsed;
  }

  /// مستخدمين المحل (القواعد بترجّع محلك بس، والمدير بس هو اللي يقدر).
  Future<List<Map<String, dynamic>>> listUsers() async {
    try {
      final shop = await _shopId();
      final cacheKey = '${currentUid}|$shop';
      final cachedAt = _usersCacheAt;
      if (_usersCache != null &&
          _usersCacheKey == cacheKey &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt) < const Duration(minutes: 10)) {
        return [for (final user in _usersCache!) Map<String, dynamic>.of(user)];
      }
      final token = await _token();
      final query = {
        'structuredQuery': {
          'from': [
            {'collectionId': 'users'},
          ],
          'where': {
            'fieldFilter': {
              'field': {'fieldPath': 'shopId'},
              'op': 'EQUAL',
              'value': {'stringValue': shop},
            },
          },
        },
      };
      final r = await _call(
        () => http.post(
          Uri.parse('$_fs:runQuery'),
          headers: _json(token),
          body: jsonEncode(query),
        ),
      );
      final rows = <Map<String, dynamic>>[];
      for (final e in (r as List)) {
        final doc = (e as Map)['document'];
        if (doc is Map) rows.add(_readDoc(doc));
      }
      // حساب المطوّر مخفي عن كل المستخدمين (حتى المدير)
      rows.removeWhere(
        (r) =>
            isDeveloperAccount('${r['username']}') ||
            isDeveloperAccount('${r['email'] ?? ''}'),
      );
      rows.sort((a, b) => '${a['username']}'.compareTo('${b['username']}'));
      _usersCache = rows;
      _usersCacheAt = DateTime.now();
      _usersCacheKey = cacheKey;
      return [for (final user in rows) Map<String, dynamic>.of(user)];
    } on PosException {
      rethrow;
    } catch (_) {
      throw PosException('تعذّر تحميل المستخدمين، راجع النت');
    }
  }

  /// إضافة مستخدم / إيقاف وتفعيل. (تغيير كلمة مرور موظف آخر مش متاح في الخطة المجانية.)
  Future<void> manageUser(Map<String, dynamic> body) async {
    try {
      switch (body['action']) {
        case 'create':
          await _createUser(body);
          break;
        case 'active':
          await _setActive('${body['id']}', body['active'] == true);
          break;
        case 'delete':
          await _deleteUser('${body['id']}');
          break;
        default:
          throw PosException('عملية غير معروفة');
      }
      _usersCache = null;
      _usersCacheAt = null;
      _usersCacheKey = null;
    } on PosException {
      rethrow;
    } on _Offline {
      throw PosException('تعذّر الاتصال بالإنترنت');
    } on _NoSession {
      throw PosException('سجل دخول الأول');
    } on _FbError catch (e) {
      if (e.status == 403) throw PosException('المدير بس يقدر يدير المستخدمين');
      throw PosException('تعذّر تنفيذ العملية (${e.code})');
    }
  }

  PosException _signUpError(String code) {
    switch (code) {
      case 'EMAIL_EXISTS':
        return PosException(
          'اسم المستخدم مستخدم قبل كده (حتى لو اتحذف). اختار اسم تاني',
        );
      case 'WEAK_PASSWORD':
        return PosException('كلمة المرور 6 حروف على الأقل');
      case 'OPERATION_NOT_ALLOWED':
        return PosException('تعذّر إنشاء الحساب. كلم مسؤول النظام');
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return PosException('محاولات كتير، جرّب بعد شوية');
      default:
        return PosException('تعذّر إنشاء الحساب ($code)');
    }
  }

  Future<void> _createUser(Map<String, dynamic> body) async {
    final username = '${body['username'] ?? ''}'.trim().toLowerCase();
    final password = '${body['password'] ?? ''}';
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{2,29}$').hasMatch(username)) {
      throw PosException(
        'اسم المستخدم 3 حروف إنجليزي أو أرقام على الأقل، من غير مسافات',
      );
    }
    if (password.length < 6) throw PosException('كلمة المرور 6 حروف على الأقل');
    final role = body['role'] == 'manager' ? 'manager' : 'employee';
    final shop = await _shopId();
    final managerToken = await _token();

    // 1) حساب الدخول (من غير ما يأثر على جلسة المدير)
    final Map<String, dynamic> created;
    try {
      created = await _auth('signUp', {
        'email': '$username@$employeeEmailDomain',
        'password': password,
        'returnSecureToken': true,
      });
    } on _FbError catch (e) {
      throw _signUpError(e.code);
    }
    final newUid = '${created['localId']}';

    // 2) صف المستخدم في Firestore بصلاحية المدير. لو فشل نمسح الحساب علشان ميفضلش حساب يتيم.
    final doc = {
      'fields': {
        'username': {'stringValue': username},
        'role': {'stringValue': role},
        'active': {'booleanValue': true},
        'shopId': {'stringValue': shop},
      },
    };
    try {
      await _call(
        () => http.patch(
          Uri.parse('$_fs/users/$newUid'),
          headers: _json(managerToken),
          body: jsonEncode(doc),
        ),
      );
    } catch (_) {
      try {
        await _auth('delete', {'idToken': created['idToken']});
      } catch (_) {}
      throw PosException('تعذّر ربط الحساب بالمحل');
    }
  }

  /// حذف مستخدم من المحل (بيتمسح ملفه من Firestore فمايقدرش يدخل تاني). حساب Firebase Authentication
  /// نفسه بيفضل (حذفه محتاج سيرفر)، فاسم المستخدم ده مينفعش يتعمل بيه حساب جديد.
  Future<void> _deleteUser(String id) async {
    if (id == currentUid) throw PosException('مينفعش تحذف حسابك');
    final token = await _token();
    try {
      await _call(
        () => http.delete(Uri.parse('$_fs/users/$id'), headers: _json(token)),
      );
    } on _FbError catch (e) {
      if (e.status == 403) {
        throw PosException(
          'مش مسموح بتنفيذ العملية دي',
        );
      }
      if (e.status == 404) throw PosException('المستخدم مش موجود');
      rethrow;
    }
  }

  Future<void> _setActive(String id, bool active) async {
    if (id == currentUid) throw PosException('مينفعش توقف حسابك');
    final token = await _token();
    final uri = Uri.parse('$_fs/users/$id?updateMask.fieldPaths=active');
    final doc = {
      'fields': {
        'active': {'booleanValue': active},
      },
    };
    try {
      await _call(
        () => http.patch(uri, headers: _json(token), body: jsonEncode(doc)),
      );
    } on _FbError catch (e) {
      if (e.status == 403 || e.status == 404)
        throw PosException('تعذّر تغيير حالة الحساب');
      rethrow;
    }
  }

  // ---------- كلمة المرور ----------

  /// إرسال رابط استرجاع كلمة المرور على الإيميل (للحسابات اللي بإيميل حقيقي بس).
  Future<void> sendResetCode(String identifier) async {
    final email = identifier.trim();
    if (!email.contains('@') ||
        email.toLowerCase().endsWith('@$employeeEmailDomain')) {
      throw PosException('اكتب إيميلك الأول. لو بتدخل باسم مستخدم، كلم المدير');
    }
    try {
      await _auth('sendOobCode', {
        'requestType': 'PASSWORD_RESET',
        'email': email,
      });
    } on _FbError catch (e) {
      switch (e.code) {
        case 'EMAIL_NOT_FOUND':
          // رسالة موحدة لمنع معرفة الإيميلات المسجلة
          return;
        case 'INVALID_EMAIL':
          throw PosException('الإيميل مكتوب غلط');
        case 'TOO_MANY_ATTEMPTS_TRY_LATER':
          throw PosException('محاولات كتير، جرّب بعد شوية');
        default:
          throw PosException(isFirebaseRateLimit(e.status, e.code) ? 'محاولات كتير، استنى 15-30 دقيقة وجرّب تاني' : 'تعذّر إرسال الرابط مؤقتاً. جرّب بعد شوية');
      }
    } on _Offline {
      throw PosException('تعذّر الاتصال بالإنترنت');
    }
  }

  /// تغيير كلمة مرور المستخدم الحالي (لازم كلمة المرور الحالية).
  Future<void> changeMyPassword(String current, String next) async {
    if (next.length < 6)
      throw PosException('كلمة المرور الجديدة 6 حروف على الأقل');
    final s = _session;
    if (s == null) throw PosException('سجل دخول الأول');
    try {
      final fresh = await _auth('signInWithPassword', {
        'email': s.email,
        'password': current,
        'returnSecureToken': true,
      });
      final r = await _auth('update', {
        'idToken': fresh['idToken'],
        'password': next,
        'returnSecureToken': true,
      });
      await _saveSession(
        _Session.fromAuth({...r, 'localId': r['localId'] ?? s.uid}, s.email),
      );
      final rawProfile = _prefs.getString(_profileKey);
      if (rawProfile != null) {
        try {
          await _cacheCred(
            s.email,
            next,
            (jsonDecode(rawProfile) as Map).cast<String, dynamic>(),
          );
        } catch (_) {}
      }
    } on _FbError catch (e) {
      switch (e.code) {
        case 'INVALID_LOGIN_CREDENTIALS':
        case 'INVALID_PASSWORD':
          throw PosException('كلمة المرور الحالية غلط');
        case 'WEAK_PASSWORD':
          throw PosException('كلمة المرور الجديدة 6 حروف على الأقل');
        default:
          throw PosException(isFirebaseRateLimit(e.status, e.code) ? 'محاولات كتير، استنى 15-30 دقيقة وجرّب تاني' : 'تعذّر تغيير كلمة المرور مؤقتاً. جرّب بعد شوية');
      }
    } on _Offline {
      throw PosException('تعذّر الاتصال بالإنترنت');
    }
  }

  // ---------- الدخول من غير نت (بعد ما تكون دخلت على الجهاز ده أونلاين قبل كده) ----------

  static const int _pbkdf2Iterations = 50000;
  static const Duration _offlineCacheMaxAge = Duration(days: 3);
  static const Duration _rateLimitCacheMaxAge = Duration(hours: 24);

  static String _ck(String email) => email.trim().toLowerCase();

  /// PBKDF2-HMAC-SHA256 (مشتق من كلمة المرور مع salt) لتصعيب كسر كلمات المرور محلياً.
  static String _pbkdf2Hash(String salt, String password, int iterations) {
    final hmac = Hmac(sha256, utf8.encode(password));
    // block index 1 (big-endian uint32)
    final saltBlock = [...utf8.encode(salt), 0, 0, 0, 1];
    var u = hmac.convert(saltBlock).bytes;
    final dk = List<int>.from(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < dk.length; j++) {
        dk[j] ^= u[j];
      }
    }
    return base64UrlEncode(dk);
  }

  static String _legacyCredHash(String salt, String password) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

  static bool _constantTimeEquals(String a, String b) {
    final ab = utf8.encode(a);
    final bb = utf8.encode(b);
    if (ab.length != bb.length) return false;
    var diff = 0;
    for (var i = 0; i < ab.length; i++) {
      diff |= ab[i] ^ bb[i];
    }
    return diff == 0;
  }

  Map<String, dynamic> _creds() {
    final raw = _prefs.getString(_credKey);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return {};
    }
  }

  /// بعد كل دخول ناجح أونلاين: نحفظ هاش PBKDF2 لكلمة المرور (مش الكلمة ولا الـ refreshToken)
  /// وبيانات العرض فقط، علشان لو المستخدم عمل خروج ما يفضلش توكن حي محفوظ على الجهاز.
  Future<void> _cacheCred(
    String email,
    String password,
    Map<String, dynamic> profile,
  ) async {
    final s = _session;
    if (s == null) return;
    final r = Random.secure();
    final salt = base64UrlEncode(List<int>.generate(16, (_) => r.nextInt(256)));
    final all = _creds();
    all[_ck(email)] = {
      'salt': salt,
      'hash': _pbkdf2Hash(salt, password, _pbkdf2Iterations),
      'iter': _pbkdf2Iterations,
      'cachedAt': DateTime.now().millisecondsSinceEpoch,
      'profile': {...profile, 'uid': s.uid},
    };
    await _prefs.setString(_credKey, jsonEncode(all));
  }

  Future<void> _dropCred(String email) async {
    final all = _creds();
    if (all.remove(_ck(email)) != null)
      await _prefs.setString(_credKey, jsonEncode(all));
  }

  /// دخول من غير نت: بنتأكد من كلمة المرور على النسخة المحلية (مع مدة صلاحية)،
  /// ومبنحفظش أو بنرجّع refreshToken بعد الخروج. عند رجوع النت/انتهاء التوقف المستخدم يدخل أونلاين للمزامنة.
  Future<AppUser> _offlineSignIn(
    String email,
    String password, {
    Duration maxAge = _offlineCacheMaxAge,
  }) async {
    final noCache = PosException(
      'تعذّر الاتصال بالإنترنت. أول تسجيل دخول على الجهاز يحتاج نت',
    );
    final c = _creds()[_ck(email)];
    if (c is! Map) throw noCache;
    try {
      final cachedAtMs = (c['cachedAt'] as num?)?.toInt();
      if (cachedAtMs != null) {
        final age = DateTime.now().difference(
          DateTime.fromMillisecondsSinceEpoch(cachedAtMs),
        );
        if (age > maxAge) {
          throw PosException('انتهت صلاحية الدخول الأوفلاين، اتصل بالإنترنت وسجّل دخول');
        }
      }
      final salt = '${c['salt'] ?? ''}';
      final expected = '${c['hash'] ?? ''}';
      final iter = (c['iter'] as num?)?.toInt();
      final computed = (iter != null && iter > 1)
          ? _pbkdf2Hash(salt, password, iter)
          : _legacyCredHash(salt, password);
      if (!_constantTimeEquals(computed, expected))
        throw PosException('بيانات الدخول غير صحيحة');
      final profile = (c['profile'] as Map).cast<String, dynamic>();
      await _prefs.setString(_profileKey, jsonEncode(profile));
      return _toUser(profile);
    } on PosException {
      rethrow;
    } catch (_) {
      throw noCache;
    }
  }

  // ---------- نسخة الأوفلاين (بتتعمل override في LocalAuthService) ----------

  /// true = مفيش أي مستخدم لسه، ولازم يتعمل حساب المدير الأول.
  bool get needsSetup => false;

  /// إنشاء حساب المدير الأول (نسخة الأوفلاين بس).
  Future<AppUser> setupManager(String username, String password) async =>
      throw PosException('غير متاح في النسخة دي');

  // ---------- الجلسة ----------

  AppUser _toUser(Map<String, dynamic> p) => AppUser(
    id: 0,
    username: p['username'] as String,
    role: p['role'] == 'manager' ? roleManager : roleEmployee,
    salt: '',
    hash: '',
  );

  /// المستخدم المحفوظ من آخر دخول (من غير اتصال). null = لازم يسجل دخول.
  AppUser? restoreUser() {
    final session = _session;
    final raw = _prefs.getString(_profileKey);
    if (session == null || raw == null) return null;
    try {
      final p = jsonDecode(raw) as Map<String, dynamic>;
      if (p['uid'] != session.uid) return null;
      return _toUser(p);
    } catch (_) {
      return null;
    }
  }

  /// تسجيل دخول. بيرمي PosException برسالة عربي مفهومة.
  Future<AppUser> signIn(String identifier, String password) async {
    if (identifier.trim().isEmpty || password.isEmpty) {
      throw PosException('ادخل اسم المستخدم وكلمة المرور');
    }
    final email = loginEmail(identifier);
    try {
      final res = await _auth('signInWithPassword', {
        'email': email,
        'password': password,
        'returnSecureToken': true,
      });
      await _saveSession(_Session.fromAuth(res, email));
      final p = await _fetchProfile();
      if (p == null) {
        await signOut();
        await _dropCred(email);
        throw PosException('الحساب مش مربوط بمحل، كلم المدير');
      }
      if (p['active'] != true) {
        await signOut();
        await _dropCred(email);
        throw PosException('الحساب ده موقوف، كلم المدير');
      }
      await _prefs.setString(
        _profileKey,
        jsonEncode({...p, 'uid': _session!.uid}),
      );
      await _cacheCred(email, password, p);
      return _toUser(p);
    } on PosException {
      rethrow;
    } on _FbError catch (e) {
      final stored = _session != null; // الدخول نجح لكن قراءة الصف فشلت
      if (isFirebaseRateLimit(e.status, e.code)) {
        // لو كلمة المرور اتأكدت وقراءة الصف بس اتوقفت، كمّل بالصف المحفوظ.
        final cached = _cachedProfile;
        if (stored &&
            cached != null &&
            cached['uid'] == _session!.uid &&
            cached['active'] == true) {
          await _prefs.setString(_profileKey, jsonEncode(cached));
          await _cacheCred(email, password, cached);
          return _toUser(cached);
        }
        // ولو الدخول نفسه اتوقف مؤقتاً، ادخل بالنسخة المحلية لو الجهاز
        // ده سجّل دخول بنجاح قبل كده وكلمة المرور مطابقة.
        try {
          return await _offlineSignIn(
            email,
            password,
            maxAge: _rateLimitCacheMaxAge,
          );
        } on PosException {
          if (stored) await signOut();
          throw PosException(
            'تسجيل الدخول متوقف مؤقتاً بسبب كثرة المحاولات. استنى 15-30 دقيقة من غير ما تكرر المحاولة، أو ادخل من جهاز مسجل دخول بالفعل',
          );
        }
      }
      if (stored) await signOut();
      if (e.code == 'INVALID_LOGIN_CREDENTIALS' ||
          e.code == 'INVALID_PASSWORD' ||
          e.code == 'EMAIL_NOT_FOUND') {
        await _dropCred(
          email,
        ); // الباسورد اتغيّر أو الحساب اتشال: النسخة المحلية القديمة متنفعش
      }
      switch (e.code) {
        case 'INVALID_LOGIN_CREDENTIALS':
        case 'INVALID_PASSWORD':
        case 'EMAIL_NOT_FOUND':
        case 'INVALID_EMAIL':
          throw PosException('بيانات الدخول غير صحيحة');
        case 'USER_DISABLED':
          throw PosException('الحساب ده موقوف، كلم المدير');
        case 'TOO_MANY_ATTEMPTS_TRY_LATER':
          throw PosException('محاولات كتير، جرّب بعد شوية');
        case 'OPERATION_NOT_ALLOWED':
          throw PosException(
            'تعذّر تسجيل الدخول. كلم مسؤول النظام',
          );
        case 'API_KEY_INVALID':
          throw PosException('تعذّر تسجيل الدخول. كلم مسؤول النظام');
        case 'KEY_RESTRICTED':
          throw PosException(
            'تعذّر تسجيل الدخول. كلم مسؤول النظام',
          );
        case 'HTTP_403':
          throw PosException('الحساب مش مربوط بمحل، كلم المدير');
        default:
          throw PosException('تعذّر تسجيل الدخول مؤقتاً. جرّب بعد شوية');
      }
    } on _NoSession {
      throw PosException('تعذّر تسجيل الدخول');
    } on _Offline {
      return _offlineSignIn(email, password);
    }
  }

  /// مراجعة الحساب مع السيرفر (لو فيه نت). null = مفيش تغيير أو مفيش اتصال.
  /// بيرجّع [revoked] = true لو الحساب اتوقف أو اتشال.
  Future<({AppUser? user, bool revoked})> verify() async {
    final s = _session;
    if (s == null) return (user: null, revoked: true);
    try {
      final p = await _fetchProfile();
      if (p == null || p['active'] != true) {
        await _dropCred(s.email);
        return (user: null, revoked: true);
      }
      await _prefs.setString(
        _profileKey,
        jsonEncode({...p, 'uid': _session!.uid}),
      );
      return (user: _toUser(p), revoked: false);
    } on _NoSession {
      await _dropCred(s.email);
      return (user: null, revoked: true);
    } catch (_) {
      return (user: null, revoked: false); // مفيش نت: كمّل بالنسخة المحفوظة
    }
  }

  Future<void> signOut() async {
    // نشيل أي توكنات قديمة (session/refreshToken) محفوظة جوه كاش الأوفلاين
    // علشان بعد تسجيل الخروج ما يفضلش أي توكن حي على الجهاز/المتصفح.
    final all = _creds();
    var changed = false;
    all.forEach((k, v) {
      if (v is Map && v.containsKey('session')) {
        final copy = Map<String, dynamic>.of(v.cast<String, dynamic>());
        copy.remove('session');
        all[k] = copy;
        changed = true;
      }
    });
    if (changed) {
      await _prefs.setString(_credKey, jsonEncode(all));
    }
    await _prefs.remove(_profileKey);
    await _saveSession(null);
  }
}
