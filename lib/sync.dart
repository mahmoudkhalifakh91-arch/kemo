import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'config.dart';
import 'core/device_ids.dart';
import 'core/firestore_codec.dart';
import 'core/models.dart';
import 'core/pos_data.dart';
import 'core/sync_diff.dart';

const _stateKey = 'khalifa_sync_v1';
const _root = 'projects/$firebaseProjectId/databases/(default)/documents';
const _pollEvery = Duration(seconds: 15);
const _backupKey = 'khalifa_pre_sync_backup_v1';
const _maxWrites = 150; // أقصى عدد كتابات في الطلب الواحد (غير علامة العملية)
const _maxBytes = 1500000; // وأقصى حجم تقريبي للطلب

/// اللي المحرّك محتاجه من التطبيق (PosStore بيطبّقه).
abstract class SyncHost {
  PosData get data;
  AppUser? get user;

  /// البيانات اتغيّرت من السيرفر: حدّث الشاشات واحفظ.
  void remoteApplied();
}

/// مزامنة بيانات المحل مع Firestore.
///
/// الفكرة: التطبيق بيشتغل على نسخته المحلية دايماً (فشغال أوفلاين)، وبعد كل عملية بنقارن
/// البيانات بلقطة قديمة (SyncShadow) ونطلّع التغييرات في طابور (outbox). الطابور بيترفع
/// لما فيه نت: كل طلب فيه التغييرات + "علامة عملية" في مجموعة ops بشرط إنها جديدة، فلو
/// الطلب اتبعت مرتين مبيتنفذش مرتين. المخزون بيتبعت كـ increment مش رقم جديد.
/// وكل دقيقة بنسأل عن العمليات الجديدة (ops) وبنسحب المستندات اللي اتغيّرت بس.
class SyncEngine extends ChangeNotifier {
  SyncEngine(this._prefs, this._auth, this._host) {
    _load();
  }

  final SharedPreferences _prefs;
  final AuthService _auth;
  final SyncHost _host;
  final SyncShadow _shadow = SyncShadow();

  String? _letter;
  // هوية التثبيت (المتصفح/الجهاز ده): بتتحفظ محلياً، وبتفرّق عمليات الأجهزة اللي بتشارك نفس الحرف.
  String? _inst;
  String get _instId => _inst ??= 'i${Random().nextInt(1 << 30).toRadixString(36)}';
  String? _shop;
  bool _ready = false;
  String _cursor = '';
  String _settingsJson = '';
  List<Map<String, dynamic>> _outbox = [];
  List<Map<String, dynamic>> _rejected = [];
  List<String> _seen = [];

  Timer? _timer;
  Timer? _debounce;
  bool _busy = false;
  bool _again = false;
  bool _started = false;
  bool _conflict = false;
  bool _waiting = false;
  Set<String> _pendingSet = {};
  Map<int, double> _pendingStockMap = {};

  String? lastError;
  DateTime? lastOk;

  // ---------- الحالة ----------
  bool get enabled => _ready && _letter != null && _shop != null;
  String get letter => _letter ?? '';
  String? get shopId => _shop;

  /// الجهاز عليه فواتير مش على السيرفر والسيرفر فيه بيانات: محتاج قرار المستخدم (مرة واحدة).
  bool get conflict => _conflict;

  /// السيرفر لسه فاضي ومستني المدير يشغّل أول جهاز.
  bool get waiting => _waiting;
  String? get preSyncBackup => _prefs.getString(_backupKey);
  int get deviceNo => deviceNoOfLetter(_letter ?? '');
  int get pending => _outbox.length;
  int get rejectedCount => _rejected.length;
  bool get busy => _busy;
  bool get _isManager => _host.user?.isManager ?? false;

  void _load() {
    final raw = _prefs.getString(_stateKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _letter = m['letter'] as String?;
      _inst = m['inst'] as String?;
      _shop = m['shop'] as String?;
      _ready = m['ready'] == true;
      _cursor = m['cursor'] as String? ?? '';
      _outbox = _maps(m['outbox']);
      _rejected = _maps(m['rejected']);
      _seen = ((m['seen'] as List?) ?? const []).map((e) => '$e').toList();
    } catch (_) {
      // حالة تالفة: نبدأ من الأول (البيانات المحلية سليمة)
    }
  }

  List<Map<String, dynamic>> _maps(Object? raw) =>
      ((raw as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  void _persist() {
    unawaited(
      _prefs.setString(
        _stateKey,
        jsonEncode({
          'letter': _letter,
          'inst': _inst,
          'shop': _shop,
          'ready': _ready,
          'cursor': _cursor,
          'outbox': _outbox,
          'rejected': _rejected,
          'seen': _seen,
        }),
      ),
    );
  }

  // ---------- تشغيل وإيقاف ----------
  /// بيشتغل بعد تسجيل الدخول: لو المزامنة لسه مش مجهّزة بيجهّزها لوحده، وبعدين بيرفع ويسحب باستمرار.
  void start() {
    if (_started) return;
    _started = true;
    if (enabled) {
      final d = _host.data;
      _shadow.snapshot(d, isManager: _isManager);
      _settingsJson = jsonEncode(syncSettingsJson(d.settings));
      final before = '${d.nextId}/${d.nextInvoice}';
      _recoverCounters();
      if (before != '${d.nextId}/${d.nextInvoice}') _host.remoteApplied();
    }
    _timer = Timer.periodic(_pollEvery, (_) => unawaited(syncNow()));
    unawaited(syncNow());
  }

  void stop() {
    _timer?.cancel();
    _debounce?.cancel();
    _timer = null;
    _started = false;
  }

  /// بنناديها بعد كل عملية على البيانات: بتطلّع التغييرات وتحطها في الطابور.
  void capture() {
    if (!_started || !enabled) return;
    try {
      final d = _host.data;
      final changes = _shadow.capture(d, isManager: _isManager);
      final settingsNow = jsonEncode(syncSettingsJson(d.settings));
      final settingsChanged = _isManager && settingsNow != _settingsJson;
      _settingsJson = settingsNow;
      if (changes.isEmpty && !settingsChanged) return;
      _outbox.addAll(_buildBatches(changes, settingsChanged ? syncSettingsJson(d.settings) : null));
      _persist();
      notifyListeners();
      _schedulePush();
    } catch (_) {
      lastError = 'تعذّر تجهيز التغييرات للمزامنة';
      notifyListeners();
    }
  }

  void _schedulePush() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(syncNow()));
  }

  /// دورة مزامنة: رفع الطابور ثم سحب التغييرات الجديدة.
  Future<void> syncNow() async {
    if (!_started) return;
    if (_busy) {
      _again = true;
      return;
    }
    if (!enabled) {
      await _autoSetup();
      return;
    }
    _busy = true;
    lastError = null;
    notifyListeners();
    try {
      await _push();
      await _pull();
      lastOk = DateTime.now();
    } on FsException catch (e) {
      lastError = _explain(e);
    } catch (_) {
      lastError = 'تعذّرت المزامنة';
    } finally {
      _busy = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      unawaited(Future<void>.delayed(const Duration(milliseconds: 300), syncNow));
    }
  }

  String _explain(FsException e) {
    if (e.offline) return 'مفيش اتصال بالنت. التغييرات محفوظة وهتترفع لما يرجع';
    if (e.code == 'RESOURCE_EXHAUSTED' || e.status == 429) {
      return 'حصة Firebase اليومية خلصت. المزامنة هتكمل بعد التجديد والتطبيق شغال عادي';
    }
    if (e.code == 'PERMISSION_DENIED') return 'مفيش صلاحية. راجع قواعد Firestore (firestore.rules)';
    if (e.status == 401) return 'سجّل دخول تاني';
    return 'خطأ من السيرفر: ${e.code}';
  }

  // ---------- بناء الطلبات ----------
  static const Map<String, dynamic> _stamp = {'fieldPath': 'updatedAt', 'setToServerValue': 'REQUEST_TIME'};

  String _newOpId() => '${_letter ?? 'X'}-$_instId-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30).toRadixString(36)}';

  Map<String, dynamic>? _writeFor(SyncChange c, String uid) {
    final name = '$_root/shops/$_shop/${c.collection.name}/${c.id}';
    switch (c.kind) {
      case ChangeKind.create:
        final j = <String, dynamic>{...c.json!, if (c.collection.attributed) 'cashierUid': uid};
        return {
          'update': {'name': name, 'fields': encodeFields(j)},
          'updateTransforms': [_stamp],
        };
      case ChangeKind.update:
        final isProduct = c.collection.name == 'products';
        final changed = <String>[];
        for (final k in c.json!.keys) {
          if (isProduct && k == 'stock') continue;
          if (jsonEncode(c.json![k]) != jsonEncode(c.prevJson?[k])) changed.add(k);
        }
        final delta = c.stockDelta;
        if (changed.isEmpty && delta == 0) return null;
        return {
          'update': {
            'name': name,
            'fields': encodeFields({for (final k in changed) k: c.json![k]}),
          },
          'updateMask': {'fieldPaths': changed},
          'updateTransforms': [
            _stamp,
            if (delta != 0)
              {
                'fieldPath': 'stock',
                'increment': {'doubleValue': delta},
              },
          ],
        };
      case ChangeKind.delete:
        return {
          'update': {
            'name': name,
            'fields': {
              'deleted': {'booleanValue': true},
            },
          },
          'updateMask': {
            'fieldPaths': ['deleted'],
          },
          'updateTransforms': [_stamp],
        };
    }
  }

  Map<String, dynamic> _settingsWrite(Map<String, dynamic> s) => {
        'update': {'name': '$_root/shops/$_shop/settings/main', 'fields': encodeFields(s)},
        'updateTransforms': [_stamp],
      };

  Map<String, dynamic> _markerWrite(String opId, String uid, List<String> paths) => {
        'update': {
          'name': '$_root/shops/$_shop/ops/$opId',
          'fields': {
            'device': {'stringValue': _letter ?? ''},
            'uid': {'stringValue': uid},
            'paths': encodeValue(paths),
          },
        },
        'updateTransforms': [
          {'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'},
        ],
        'currentDocument': {'exists': false},
      };

  /// بيقسّم التغييرات لطلبات (كل طلب = commit واحد atomic فيه علامة العملية).
  List<Map<String, dynamic>> _buildBatches(List<SyncChange> changes, Map<String, dynamic>? settings) {
    final uid = _auth.currentUid ?? '';
    final out = <Map<String, dynamic>>[];
    var writes = <Map<String, dynamic>>[];
    var paths = <String>[];
    var stock = <String, double>{};
    var bytes = 0;

    void flush() {
      if (writes.isEmpty) return;
      final opId = _newOpId();
      writes.add(_markerWrite(opId, uid, paths));
      out.add({'id': opId, 'writes': writes, 'paths': paths, 'stock': stock});
      writes = <Map<String, dynamic>>[];
      paths = <String>[];
      stock = <String, double>{};
      bytes = 0;
    }

    void add(Map<String, dynamic> w, String path) {
      writes.add(w);
      paths.add(path);
      bytes += jsonEncode(w).length;
      if (writes.length >= _maxWrites || bytes >= _maxBytes) flush();
    }

    if (settings != null) add(_settingsWrite(settings), 'settings/main');
    for (final c in changes) {
      final w = _writeFor(c, uid);
      if (w == null) continue;
      if (c.kind == ChangeKind.update && c.stockDelta != 0) {
        stock['${c.id}'] = (stock['${c.id}'] ?? 0) + c.stockDelta;
      }
      add(w, c.path);
    }
    flush();
    return out;
  }

  // ---------- الرفع ----------
  Future<void> _commit(Map<String, dynamic> batch) async {
    try {
      await _auth.fsRequest('POST', ':commit', {'writes': batch['writes']});
    } on FsException catch (e) {
      if (e.code != 'ALREADY_EXISTS') rethrow; // العملية اتنفذت قبل كده
    }
  }

  Future<void> _push() async {
    while (_outbox.isNotEmpty) {
      final b = _outbox.first;
      try {
        await _commit(b);
        _outbox.removeAt(0);
        _persist();
        notifyListeners();
      } on FsException catch (e) {
        final permanent = e.status == 400 || e.status == 404 || e.code == 'PERMISSION_DENIED' || e.code == 'FAILED_PRECONDITION';
        if (!permanent) rethrow; // نت / حصة / سيرفر: نحاول بعدين
        _rejected.add({'id': b['id'], 'paths': b['paths'], 'error': e.code});
        _outbox.removeAt(0);
        _persist();
        notifyListeners();
      }
    }
  }

  // ---------- السحب ----------
  DateTime? _parseTs(String s) {
    final m = RegExp(r'^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(\.\d+)?Z$').firstMatch(s);
    if (m == null) return null;
    var frac = m.group(2) ?? '';
    if (frac.length > 7) frac = frac.substring(0, 7);
    return DateTime.tryParse('${m.group(1)}${frac}Z');
  }

  List<Map<String, dynamic>> _docsOf(Object? r) {
    final out = <Map<String, dynamic>>[];
    if (r is List) {
      for (final e in r) {
        if (e is Map && e['document'] is Map) out.add((e['document'] as Map).cast<String, dynamic>());
      }
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> _queryOps(DateTime after, {int limit = 200}) async {
    final body = {
      'structuredQuery': {
        'from': [
          {'collectionId': 'ops'},
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'at'},
            'op': 'GREATER_THAN',
            'value': {'timestampValue': after.toUtc().toIso8601String()},
          },
        },
        'orderBy': [
          {
            'field': {'fieldPath': 'at'},
            'direction': 'ASCENDING',
          },
        ],
        'limit': limit,
      },
    };
    return _docsOf(await _auth.fsRequest('POST', '/shops/$_shop:runQuery', body));
  }

  /// وقت آخر عملية على السيرفر (null = السيرفر فاضي).
  Future<DateTime?> _newestOp(String shop) async {
    final body = {
      'structuredQuery': {
        'from': [
          {'collectionId': 'ops'},
        ],
        'orderBy': [
          {
            'field': {'fieldPath': 'at'},
            'direction': 'DESCENDING',
          },
        ],
        'limit': 1,
      },
    };
    final docs = _docsOf(await _auth.fsRequest('POST', '/shops/$shop:runQuery', body));
    if (docs.isEmpty) return null;
    final f = decodeFields((docs.first['fields'] as Map?) ?? const {});
    return _parseTs('${f['at']}');
  }

  void _computePending() {
    _pendingSet = {};
    _pendingStockMap = {};
    for (final b in _outbox) {
      for (final p in (b['paths'] as List? ?? const [])) {
        _pendingSet.add('$p');
      }
      final st = b['stock'];
      if (st is Map) {
        st.forEach((k, v) {
          final id = int.tryParse('$k');
          if (id != null) _pendingStockMap[id] = (_pendingStockMap[id] ?? 0) + (v as num).toDouble();
        });
      }
    }
  }

  double _round3(double v) => (v * 1000).round() / 1000;

  /// العملية دي طلعت من التثبيت ده؟ (حرف الجهاز بقى مرتبط بالمستخدم، فممكن أكتر من متصفح يشاركوا نفس الحرف،
  /// فبنفرّق بهوية التثبيت. العمليات القديمة (من غير هوية) كان حرفها لجهاز واحد بس.)
  bool _isOwnOp(String opId, Map<String, dynamic> f) {
    final parts = opId.split('-');
    if (parts.length >= 4 && parts[1].startsWith('i')) return parts[1] == _inst;
    return f['device'] == _letter;
  }

  Future<void> _pull() async {
    final c = DateTime.tryParse(_cursor);
    var after = c == null ? DateTime.utc(1970) : c.subtract(const Duration(seconds: 3));
    var newest = c;
    final fetch = <String>{};
    final newSeen = <String>[];
    while (true) {
      final rows = await _queryOps(after);
      if (rows.isEmpty) break;
      DateTime? last;
      for (final doc in rows) {
        final opId = '${doc['name']}'.split('/').last;
        final f = decodeFields((doc['fields'] as Map?) ?? const {});
        final at = _parseTs('${f['at']}');
        if (at != null && (last == null || at.isAfter(last))) last = at;
        if (_seen.contains(opId) || newSeen.contains(opId)) continue;
        newSeen.add(opId);
        if (_isOwnOp(opId, f)) continue; // عملياتنا إحنا
        for (final p in (f['paths'] as List? ?? const [])) {
          fetch.add('$p');
        }
      }
      if (last == null) break;
      if (newest == null || last.isAfter(newest)) newest = last;
      if (rows.length < 200) break;
      after = last;
    }
    if (fetch.isNotEmpty) {
      _computePending();
      final applied = await _fetchAndApply(fetch);
      if (applied) _afterApply();
    }
    if (newest != null) _cursor = newest.toUtc().toIso8601String();
    _seen.addAll(newSeen);
    if (_seen.length > 400) _seen = _seen.sublist(_seen.length - 400);
    _persist();
  }

  Future<bool> _fetchAndApply(Set<String> paths) async {
    final wanted = <String>[];
    for (final p in paths) {
      final parts = p.split('/');
      if (parts.length != 2) continue;
      if (parts[0] != 'settings') {
        final c = syncCollectionByName(parts[0]);
        if (c == null) continue;
        if ((c.managerOnly || c.managerRead) && !_isManager) continue;
      }
      wanted.add(p);
    }
    var applied = false;
    for (var i = 0; i < wanted.length; i += 100) {
      final slice = wanted.sublist(i, min(i + 100, wanted.length));
      final r = await _auth.fsRequest('POST', ':batchGet', {
        'documents': [for (final p in slice) '$_root/shops/$_shop/$p'],
      });
      if (r is! List) continue;
      for (final e in r) {
        if (e is Map && e['found'] is Map) {
          if (_applyDoc((e['found'] as Map).cast<String, dynamic>())) applied = true;
        }
      }
    }
    return applied;
  }

  bool _applyDoc(Map<String, dynamic> doc) {
    final marker = '/shops/$_shop/';
    final name = '${doc['name']}';
    final idx = name.indexOf(marker);
    if (idx < 0) return false;
    final rel = name.substring(idx + marker.length);
    final f = decodeFields((doc['fields'] as Map?) ?? const {});
    final data = _host.data;
    if (rel == 'settings/main') {
      applySyncSettings(data.settings, f);
      _settingsJson = jsonEncode(syncSettingsJson(data.settings));
      return true;
    }
    final parts = rel.split('/');
    if (parts.length != 2) return false;
    final c = syncCollectionByName(parts[0]);
    final id = int.tryParse(parts[1]);
    if (c == null || id == null) return false;
    final deleted = f['deleted'] == true;
    f.remove('deleted');
    f.remove('updatedAt');
    f.remove('cashierUid');
    final pending = _pendingSet.contains(rel);
    try {
      if (deleted) {
        if (pending || c.appendOnly) return false;
        c.remove(data, id);
        return true;
      }
      if (c.name == 'products') {
        // المخزون على السيرفر + اللي لسه مترفعش من عندنا
        final stock = _round3(((f['stock'] as num?)?.toDouble() ?? 0) + (_pendingStockMap[id] ?? 0));
        f['stock'] = stock;
        if (pending) {
          final i = data.products.indexWhere((p) => p.id == id);
          if (i < 0) return false;
          data.products[i] = data.products[i].copyWith(stock: stock);
          return true;
        }
      } else if (pending) {
        return false; // تعديلنا المحلي لسه مترفعش، يكسب
      }
      c.upsert(data, f);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _sortAll() {
    final d = _host.data;
    d.sales.sort((a, b) => b.date.compareTo(a.date));
    d.logs.sort((a, b) => b.date.compareTo(a.date));
    if (d.logs.length > 500) d.logs.removeRange(500, d.logs.length);
    d.shifts.sort((a, b) => b.to.compareTo(a.to));
    d.payments.sort((a, b) => b.date.compareTo(a.date));
    d.debtAdds.sort((a, b) => b.date.compareTo(a.date));
    d.expenses.sort((a, b) => b.date.compareTo(a.date));
    d.returns.sort((a, b) => b.date.compareTo(a.date));
    d.purchases.sort((a, b) => b.date.compareTo(a.date));
    d.supplierPayments.sort((a, b) => b.date.compareTo(a.date));
    d.supplierDebtAdds.sort((a, b) => b.date.compareTo(a.date));
  }

  void _afterApply() {
    _sortAll();
    _recoverCounters();
    _shadow.snapshot(_host.data, isManager: _isManager);
    _host.remoteApplied();
  }

  /// نضمن إن عدّادات الأرقام عندنا أكبر من أي رقم طلّعه الجهاز ده قبل كده (مهم بعد إعادة التثبيت).
  void _recoverCounters() {
    final no = deviceNo;
    if (no == 0) return;
    final d = _host.data;
    var maxId = idBase(no);
    var maxInv = invoiceStart(no) - 1;
    for (final c in syncCollections) {
      if (c.name == 'sales') continue;
      for (final e in c.entities(d)) {
        final v = c.idOf(e);
        if (deviceNoOfId(v) == no && v > maxId) maxId = v;
      }
    }
    for (final s in d.sales) {
      if (deviceNoOfInvoice(s.number) == no && s.number > maxInv) maxInv = s.number;
    }
    if (d.nextId <= maxId) d.nextId = maxId + 1;
    if (d.nextInvoice <= maxInv) d.nextInvoice = maxInv + 1;
  }

  // ---------- الإعداد الأول ----------
  /// الحروف اللي اتسجّلت لأجهزة المحل.
  Future<List<String>> usedLetters() async {
    final shop = await _auth.syncShopId();
    final r = await _auth.fsRequest('GET', '/shops/$shop/devices?pageSize=50');
    final out = <String>[];
    if (r is Map) {
      for (final doc in (r['documents'] as List? ?? const [])) {
        out.add('${(doc as Map)['name']}'.split('/').last);
      }
    }
    out.sort();
    return out;
  }

  Future<void> _claim(String shop, String letter, String uid, bool reclaim) async {
    final write = {
      'update': {
        'name': '$_root/shops/$shop/devices/$letter',
        'fields': {
          'uid': {'stringValue': uid},
        },
      },
      'updateTransforms': [
        {'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'},
      ],
      'currentDocument': {'exists': false},
    };
    try {
      await _auth.fsRequest('POST', ':commit', {
        'writes': [write],
      });
    } on FsException catch (e) {
      if (e.code != 'ALREADY_EXISTS') rethrow;
      if (!reclaim) throw PosException('الحرف $letter مستخدم لجهاز تاني. اختار حرف غيره');
      final r = await _auth.fsRequest('GET', '/shops/$shop/devices/$letter');
      final f = decodeFields(((r as Map)['fields'] as Map?) ?? const {});
      if (f['uid'] != uid) throw PosException('الحرف $letter متسجّل بحساب تاني');
    }
  }

  /// الإعداد التلقائي: بيشتغل لوحده بعد تسجيل الدخول لحد ما يخلص (ويتعاد لو مفيش نت).
  /// - السيرفر فاضي والمستخدم مدير: بيرفع بيانات الجهاز.
  /// - السيرفر فاضي والمستخدم موظف: بيستنى المدير.
  /// - السيرفر فيه بيانات والجهاز مفيهوش عمليات: بيسحب البيانات.
  /// - السيرفر فيه بيانات والجهاز فيه عمليات: بيسأل المستخدم (مرة واحدة).
  Future<void> _autoSetup() async {
    if (_busy || _conflict) return;
    _busy = true;
    lastError = null;
    notifyListeners();
    try {
      final shop = await _auth.syncShopId();
      _shop = shop;
      final hasData = await _newestOp(shop) != null;
      final d = _host.data;
      final hasLocalWork = d.sales.isNotEmpty ||
          d.payments.isNotEmpty ||
          d.debtAdds.isNotEmpty ||
          d.supplierDebtAdds.isNotEmpty ||
          d.expenses.isNotEmpty ||
          d.purchases.isNotEmpty ||
          d.returns.isNotEmpty;
      if (!hasData && !_isManager) {
        _waiting = true;
        return;
      }
      if (hasData && hasLocalWork) {
        _conflict = true;
        return;
      }
      _waiting = false;
      await _runSetup(shop, upload: !hasData);
    } on FsException catch (e) {
      lastError = _explain(e);
    } on PosException catch (e) {
      lastError = e.message;
    } catch (_) {
      lastError = 'تعذّر الإعداد التلقائي للمزامنة';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// الحرف المحجوز قبل كده للمستخدم ده (لو ليه أكتر من حرف بنرجّع الأقل).
  Future<String?> _ownLetter(String shop, String uid) async {
    if (uid.isEmpty) return null;
    final r = await _auth.fsRequest('GET', '/shops/$shop/devices?pageSize=50');
    String? best;
    if (r is Map) {
      for (final doc in (r['documents'] as List? ?? const [])) {
        final m = doc as Map;
        final f = decodeFields((m['fields'] as Map?) ?? const {});
        if (f['uid'] != uid) continue;
        final l = '${m['name']}'.split('/').last;
        if (best == null || l.compareTo(best) < 0) best = l;
      }
    }
    return best;
  }

  /// بيرجّع حرف المستخدم لو كان حاجزه قبل كده (من أي متصفح)، وإلا بيحجز حرف جديد فاضي (A، B، C...).
  Future<String> _claimFree(String shop, String uid) async {
    final mine = await _ownLetter(shop, uid);
    if (mine != null) return mine;
    final used = await usedLetters();
    for (final l in deviceLetters.split('')) {
      if (used.contains(l)) continue;
      try {
        await _claim(shop, l, uid, false);
        return l;
      } on PosException {
        continue; // اتاخد في نفس اللحظة
      }
    }
    throw PosException('كل حروف الأجهزة (A إلى Z) مستخدمة');
  }

  Future<void> _runSetup(String shop, {required bool upload}) async {
    final uid = _auth.currentUid ?? '';
    try {
      _letter = await _claimFree(shop, uid);
      _inst = _instId; // يتولّد ويتحفظ مع حالة المزامنة
      _outbox = [];
      _rejected = [];
      _seen = [];
      if (upload) {
        _recoverCounters();
        final tmp = SyncShadow();
        final d = _host.data;
        var batches = _buildBatches(tmp.capture(d, isManager: true), syncSettingsJson(d.settings));
        for (final b in batches) {
          await _commit(b);
        }
        // اللي اتغيّر أثناء الرفع
        final more = tmp.capture(d, isManager: true);
        if (more.isNotEmpty) {
          batches = _buildBatches(more, null);
          for (final b in batches) {
            await _commit(b);
          }
        }
        _cursor = '';
      } else {
        await _adoptAll(shop);
      }
      _ready = true;
      _persist();
      _host.remoteApplied();
    } catch (_) {
      _letter = null;
      _ready = false;
      rethrow;
    }
    final d = _host.data;
    _shadow.snapshot(d, isManager: _isManager);
    _settingsJson = jsonEncode(syncSettingsJson(d.settings));
    unawaited(Future<void>.delayed(const Duration(milliseconds: 200), syncNow));
  }

  /// حل التعارض: نسخة احتياطية تلقائية من بيانات الجهاز، وبعدها سحب بيانات السيرفر.
  Future<void> resolveConflictAdopt() async {
    if (_busy) throw PosException('المزامنة شغالة، استنى لحظة');
    _busy = true;
    notifyListeners();
    try {
      await _prefs.setString(_backupKey, jsonEncode(_host.data.toJson()));
      final shop = await _auth.syncShopId();
      _shop = shop;
      await _runSetup(shop, upload: false);
      _conflict = false;
      lastError = null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// بيستبدل بيانات الجهاز ببيانات السيرفر بالكامل (لو فشل التحميل البيانات المحلية بتفضل زي ما هي).
  Future<void> _adoptAll(String shop) async {
    final newest = await _newestOp(shop);
    final loaded = <SyncCollection, List<Map<String, dynamic>>>{};
    for (final c in syncCollections) {
      if ((c.managerOnly || c.managerRead) && !_isManager) continue;
      loaded[c] = await _listAll(shop, c.name);
    }
    Map<String, dynamic>? settings;
    try {
      final r = await _auth.fsRequest('GET', '/shops/$shop/settings/main');
      settings = decodeFields(((r as Map)['fields'] as Map?) ?? const {});
    } on FsException catch (e) {
      if (e.status != 404) rethrow;
    }
    final d = _host.data;
    for (final e in loaded.entries) {
      e.key.clear(d);
      for (final j in e.value) {
        try {
          e.key.upsert(d, j);
        } catch (_) {
          // مستند تالف: نتجاهله
        }
      }
    }
    if (settings != null) applySyncSettings(d.settings, settings);
    _cursor = newest == null ? '' : newest.toUtc().toIso8601String();
    _sortAll();
    _recoverCounters();
    _shadow.snapshot(d, isManager: _isManager);
    _settingsJson = jsonEncode(syncSettingsJson(d.settings));
  }

  Future<List<Map<String, dynamic>>> _listAll(String shop, String coll) async {
    final out = <Map<String, dynamic>>[];
    String? token;
    do {
      final q = token == null ? 'pageSize=300' : 'pageSize=300&pageToken=${Uri.encodeQueryComponent(token)}';
      final r = await _auth.fsRequest('GET', '/shops/$shop/$coll?$q');
      if (r is! Map) break;
      for (final doc in (r['documents'] as List? ?? const [])) {
        final f = decodeFields(((doc as Map)['fields'] as Map?) ?? const {});
        if (f['deleted'] == true) continue;
        f.remove('deleted');
        f.remove('updatedAt');
        f.remove('cashierUid');
        out.add(f);
      }
      token = r['nextPageToken'] as String?;
    } while (token != null);
    return out;
  }

  /// إصلاح: سحب كل البيانات من السيرفر وتجاهل أي عمليات معلّقة أو مرفوضة على الجهاز ده.
  Future<void> resyncFromServer() async {
    if (!enabled) return;
    if (_busy) throw PosException('المزامنة شغالة، استنى لحظة');
    _busy = true;
    notifyListeners();
    try {
      await _adoptAll(_shop!);
      _outbox = [];
      _rejected = [];
      _seen = [];
      _persist();
      _host.remoteApplied();
      lastOk = DateTime.now();
      lastError = null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void clearRejected() {
    _rejected = [];
    _persist();
    notifyListeners();
  }

  /// فحص شامل للإعدادات بيرجّع سطور مفهومة (✅ تمام، ❌ مشكلة، ℹ️ معلومة).
  Future<List<String>> diagnose() async {
    final out = <String>[];
    void ok(String m) => out.add('✅ $m');
    void bad(String m) => out.add('❌ $m');
    void info(String m) => out.add('ℹ️ $m');

    final uid = _auth.currentUid;
    if (uid == null) {
      bad('مفيش حساب مسجّل دخول');
      return out;
    }
    ok('داخل بحساب: ${_host.user?.username ?? ''} (${_host.user?.role ?? ''})');

    String shop;
    try {
      shop = await _auth.syncShopId();
      info('كود المحل المحفوظ على الجهاز: $shop');
    } catch (_) {
      bad('الحساب مش مربوط بمحل. صف الحساب في users مفيهوش shopId');
      return out;
    }

    // 1) صف الحساب على السيرفر دلوقتي
    try {
      final r = await _auth.fsRequest('GET', '/users/$uid');
      final f = decodeFields(((r as Map)['fields'] as Map?) ?? const {});
      if ('${f['shopId']}' != shop) {
        bad('كود المحل على السيرفر (${f['shopId']}) غير المحفوظ على الجهاز. اعمل تسجيل خروج ودخول');
      } else {
        ok('الحساب موجود في Firestore ومربوط بنفس المحل');
      }
      if (f['active'] != true) bad('الحساب موقوف (active مش true)');
      info('الصلاحية على السيرفر: ${f['role']}');
    } on FsException catch (e) {
      if (e.offline) {
        bad('مفيش اتصال بالنت');
        return out;
      }
      if (e.status == 404) {
        bad('مفيش صف للحساب ده في مجموعة users (رقمه $uid)');
      } else if (e.code == 'PERMISSION_DENIED') {
        bad('القواعد رافضة القراءة. انشر firebase/firestore.rules من Firestore > Rules');
      } else {
        bad('خطأ من السيرفر: ${e.code}');
      }
      return out;
    }

    // 2) قراءة بيانات المحل
    try {
      final letters = await usedLetters();
      ok('القواعد بتسمح بقراءة بيانات المحل');
      info(letters.isEmpty ? 'مفيش أجهزة مسجّلة لسه' : 'الأجهزة المسجّلة: ${letters.join(' ، ')}');
    } on FsException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        bad('القواعد مش بتسمح بقراءة shops/$shop. غالباً قواعد Firestore القديمة لسه منشورة، انشر firestore.rules الجديدة');
        return out;
      }
      bad('تعذّرت قراءة بيانات المحل: ${e.code}');
      return out;
    }

    // 3) مستخدمين نفس المحل (للمدير)
    if (_isManager) {
      try {
        final users = await _auth.listUsers();
        ok('المستخدمين المربوطين بالمحل ده: ${users.length}');
        for (final u in users) {
          out.add('     - ${u['username']} (${u['role']})${u['active'] == true ? '' : ' [موقوف]'}');
        }
        info('أي مستخدم مش ظاهر هنا shopId بتاعه مختلف. صلّحه من Firestore > users');
      } catch (_) {
        info('تعذّر تحميل قائمة المستخدمين');
      }
    }

    // 4) بيانات السيرفر
    try {
      final newest = await _newestOp(shop);
      if (newest == null) {
        info('السيرفر لسه فاضي. محدش رفع بيانات (فعّل المزامنة من الجهاز الأساسي)');
      } else {
        ok('السيرفر فيه بيانات. آخر عملية: ${newest.toLocal()}');
      }
    } on FsException catch (e) {
      bad('تعذّر فحص بيانات السيرفر: ${e.code}');
    }

    // 5) حالة المزامنة على الجهاز
    if (!enabled) {
      if (_conflict) {
        bad('الجهاز فيه فواتير مش على السيرفر والسيرفر فيه بيانات. محتاج قرارك (حل التعارض)');
      } else if (_waiting) {
        info('في انتظار المدير يشغّل أول جهاز');
      } else {
        info('المزامنة لسه بتتجهز تلقائياً. اضغط "مزامنة الآن" لو النت شغال');
      }
    } else {
      ok('المزامنة مفعّلة. حرف الجهاز: $letter');
      info('عمليات مستنية الرفع: $pending | مرفوضة: $rejectedCount');
      if (lastError != null) bad(lastError!);
    }
    return out;
  }

  /// مسح كل بيانات المحل من السيرفر (للمدير بس): الأصناف والفواتير والعملاء... وعلامات العمليات.
  /// الإعدادات وحروف الأجهزة بتفضل. الأجهزة التانية لازم تعمل \"سحب كل البيانات من السيرفر\".
  Future<void> wipeServer() async {
    if (!enabled) return;
    if (!_isManager) throw PosException('المدير بس يقدر يمسح كل البيانات');
    if (_busy) throw PosException('المزامنة شغالة، استنى لحظة');
    _busy = true;
    notifyListeners();
    try {
      for (final name in [for (final c in syncCollections) c.name, 'ops']) {
        await _deleteAllDocs(_shop!, name);
      }
    } on FsException catch (e) {
      if (e.status == 403 || e.code == 'PERMISSION_DENIED') {
        throw PosException('قواعد Firestore بتمنع المسح. الصق firestore.rules الجديدة في Rules واضغط Publish');
      }
      throw PosException('تعذّر المسح من السيرفر (${e.code})');
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _deleteAllDocs(String shop, String coll) async {
    while (true) {
      final r = await _auth.fsRequest('GET', '/shops/$shop/$coll?pageSize=300&mask.fieldPaths=deleted');
      final docs = (r is Map ? r['documents'] as List? : null) ?? const [];
      if (docs.isEmpty) return;
      final names = [for (final d in docs) (d as Map)['name'] as String];
      for (var i = 0; i < names.length; i += 200) {
        await _auth.fsRequest('POST', ':commit', {
          'writes': [
            for (final n in names.skip(i).take(200)) {'delete': n},
          ],
        });
      }
    }
  }

  /// بعد مسح البيانات المحلية والسيرفر: نصفّر الطابور واللقطة علشان المسح ميتبعتش كأنه حذف.
  void afterLocalWipe() {
    _outbox = [];
    _rejected = [];
    _seen = [];
    _cursor = '';
    _recoverCounters();
    _shadow.snapshot(_host.data, isManager: _isManager);
    _persist();
    notifyListeners();
  }

  /// بعد استرجاع نسخة احتياطية: نظبط العدّادات على نطاق الجهاز ده.
  void recoverCountersAfterRestore() => _recoverCounters();

  /// إلغاء المزامنة على الجهاز ده (البيانات المحلية بتفضل). الطابور اللي لسه مترفعش بيتمسح.
  void disable() {
    stop();
    _ready = false;
    _letter = null;
    _outbox = [];
    _rejected = [];
    _seen = [];
    _cursor = '';
    lastError = null;
    _persist();
    notifyListeners();
  }
}
