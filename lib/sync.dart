import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'config.dart';
import 'core/firestore_codec.dart';
import 'core/models.dart';
import 'core/pos_data.dart';
import 'core/sync_diff.dart';

const _legacyStateKey = 'khalifa_sync_v1';
const _statePrefix = 'khalifa_sync_v2_';
const _root = 'projects/$firebaseProjectId/databases/(default)/documents';
// تقليل قراءات Firestore: الرفع فوري تقريباً، لكن السحب الدوري أهدى.
// كل سحب فاضي بيتحسب قراءة على الأقل، فالسحب كل 3 ثواني كان بياكل الحصة.
const _pollEvery = Duration(seconds: 10);
const _idlePollEvery = Duration(seconds: 60);
const _activeWindow = Duration(minutes: 1);
const _syncTick = Duration(seconds: 5);
const _pushDelay = Duration(milliseconds: 1500);
const _invoiceBlockSize = 25;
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

/// مزامنة بيانات المحل مع Firestore من غير حروف أجهزة.
///
/// نفس الحساب يقدر يفتح على أي عدد من الأجهزة والمتصفحات والتبويبات: مفيش
/// تسجيل جهاز ولا حد A-Z. الأرقام الجديدة عالمية وعشوائية (شوف global_ids)،
/// وكل نسخة شغالة ليها هوية مؤقتة في الذاكرة بس علشان تفرّق عملياتها عن
/// عمليات باقي النسخ وهي بتسحب. حالة الطابور منفصلة لكل حساب ومحل، فعمليات
/// حساب ما تترفعش تحت حساب تاني لو اتبدّل الدخول على نفس الجهاز.
///
/// التطبيق بيشتغل على نسخته المحلية دايماً (فشغال أوفلاين). بعد كل عملية
/// بنقارن البيانات بلقطة قديمة (SyncShadow) ونطلّع التغييرات في طابور محفوظ.
/// كل طلب فيه التغييرات + علامة عملية في ops بشرط إنها جديدة، فإعادة إرسال
/// نفس الطلب ما تنفذوش مرتين. المخزون بيتبعت increment مش رقم مطلق.

/// دمج طابور محفوظ مع الطابور الحالي من غير ما عملية اترفعت ترجع تاني.
///
/// قبل كده الدمج كان اتحاد بسيط: العملية تترفع وتتشال من الذاكرة، وبعدين
/// الحفظ يقرأ النسخة القديمة من التخزين ويرجّعها، فتفضل "مستنية الرفع: 1"
/// على طول وتتبعت كل مرة. [doneIds] هي أرقام العمليات اللي خلصت فعلاً.
List<Map<String, dynamic>> mergeSyncQueueItems(
  List<Map<String, dynamic>> saved,
  List<Map<String, dynamic>> current,
  Iterable<String> doneIds,
) {
  final done = doneIds.toSet();
  final byId = <String, Map<String, dynamic>>{};
  for (final item in [...saved, ...current]) {
    final id = '${item['id']}';
    if (!done.contains(id)) byId[id] = item;
  }
  return byId.values.toList();
}

List<String> mergeDoneSyncIds(
  Iterable<String> saved,
  Iterable<String> current,
) {
  final out = <String>[];
  for (final id in [...saved, ...current]) {
    if (id.isEmpty) continue;
    out.remove(id);
    out.add(id);
  }
  return out.length > 1000 ? out.sublist(out.length - 1000) : out;
}

Map<String, dynamic> _deepCopyMap(Map raw) =>
    (jsonDecode(jsonEncode(raw)) as Map).cast<String, dynamic>();

String _syncWritePath(Map<String, dynamic> write) {
  final update = write['update'];
  if (update is! Map) return '';
  final name = '${update['name'] ?? ''}';
  final marker = '/shops/';
  final index = name.indexOf(marker);
  if (index < 0) return name;
  final parts = name.substring(index + marker.length).split('/');
  return parts.length < 3 ? name : parts.sublist(1).join('/');
}

bool _isSoftDeleteWrite(Map<String, dynamic> write) {
  final mask = write['updateMask'];
  if (mask is! Map) return false;
  final paths = (mask['fieldPaths'] as List? ?? const [])
      .map((e) => '$e')
      .toList();
  return paths.length == 1 && paths.first == 'deleted';
}

bool _isFullWrite(Map<String, dynamic> write) => write['updateMask'] == null;

double _stockIncrementOf(Map<String, dynamic> write) {
  for (final raw in (write['updateTransforms'] as List? ?? const [])) {
    if (raw is! Map || raw['fieldPath'] != 'stock') continue;
    final increment = raw['increment'];
    if (increment is Map) {
      return double.tryParse(
            '${increment['doubleValue'] ?? increment['integerValue'] ?? 0}',
          ) ??
          0;
    }
  }
  return 0;
}

void _setStockIncrement(Map<String, dynamic> write, double delta) {
  final transforms = <Map<String, dynamic>>[
    for (final raw in (write['updateTransforms'] as List? ?? const []))
      if (raw is Map && raw['fieldPath'] != 'stock') _deepCopyMap(raw),
  ];
  if (!transforms.any((e) => e['fieldPath'] == 'updatedAt')) {
    transforms.insert(0, {
      'fieldPath': 'updatedAt',
      'setToServerValue': 'REQUEST_TIME',
    });
  }
  if (delta != 0) {
    transforms.add({
      'fieldPath': 'stock',
      'increment': {'doubleValue': delta},
    });
  }
  write['updateTransforms'] = transforms;
}

Map<String, dynamic>? _mergeSyncWrites(
  Map<String, dynamic> first,
  Map<String, dynamic> second,
) {
  final a = _deepCopyMap(first);
  final b = _deepCopyMap(second);
  final aUpdate = (a['update'] as Map).cast<String, dynamic>();
  final bUpdate = (b['update'] as Map).cast<String, dynamic>();
  final aFields = ((aUpdate['fields'] as Map?) ?? const {})
      .cast<String, dynamic>();
  final bFields = ((bUpdate['fields'] as Map?) ?? const {})
      .cast<String, dynamic>();
  final stockDelta = _stockIncrementOf(a) + _stockIncrementOf(b);

  // اتعمل واتحذف قبل ما يترفع أصلاً: لو الإنشاء مشروط إنه جديد،
  // مفيش داعي نكتب المستند على السيرفر من الأساس.
  if (_isFullWrite(a) && _isSoftDeleteWrite(b)) {
    final precondition = a['currentDocument'];
    if (precondition is Map && precondition['exists'] == false) return null;
    aFields.addAll(bFields);
    aUpdate['fields'] = aFields;
    _setStockIncrement(a, stockDelta);
    return a;
  }

  // آخر كتابة كاملة تكسب، مع الحفاظ على شرط الإنشاء لو موجود.
  if (_isFullWrite(b)) {
    if (b['currentDocument'] == null && a['currentDocument'] != null) {
      b['currentDocument'] = a['currentDocument'];
    }
    _setStockIncrement(b, _stockIncrementOf(b));
    return b;
  }

  // إنشاء كامل وبعده تعديل جزئي: ندمج التعديل في الإنشاء نفسه.
  if (_isFullWrite(a)) {
    aFields.addAll(bFields);
    if (stockDelta != 0 && aFields['stock'] is Map) {
      final stock = aFields['stock'] as Map;
      final current =
          double.tryParse(
            '${stock['doubleValue'] ?? stock['integerValue'] ?? 0}',
          ) ??
          0;
      aFields['stock'] = {'doubleValue': current + stockDelta};
      _setStockIncrement(a, 0);
    } else {
      _setStockIncrement(a, stockDelta);
    }
    aUpdate['fields'] = aFields;
    return a;
  }

  // حذف ناعم بعد تعديل: الحذف يكسب، لكن حركة المخزون تفضل محفوظة.
  if (_isSoftDeleteWrite(b)) {
    _setStockIncrement(b, stockDelta);
    return b;
  }

  // تعديلان جزئيان لنفس المستند: آخر قيمة لكل حقل، والمخزون يتجمع.
  final fields = {...aFields, ...bFields};
  final mask = <String>{
    for (final raw in [a, b])
      ...(((raw['updateMask'] as Map?)?['fieldPaths'] as List?) ?? const [])
          .map((e) => '$e'),
  }.toList();
  aUpdate['fields'] = fields;
  a['updateMask'] = {'fieldPaths': mask};
  _setStockIncrement(a, stockDelta);
  if (fields.isEmpty && stockDelta == 0) return null;
  return a;
}

List<Object?> syncBatchDoneIds(Map<String, dynamic> batch) => [
  batch['id'],
  ...((batch['mergedIds'] as List?) ?? const []),
];

/// دمج عمليات متتالية في الطابور قبل الرفع لتقليل الكتابات.
///
/// كل عملية لوحدها فيها علامة ops، وتعديل نفس المنتج/الفاتورة أكتر من مرة
/// بيكتب نفس المستند أكتر من مرة. الدمج بيخلي علامة واحدة وآخر حالة لكل
/// مستند، وبيجمع حركات المخزون بدل ما يضيعها.
List<Map<String, dynamic>> compactSyncBatches(
  List<Map<String, dynamic>> batches, {
  required String Function() newOpId,
  required Map<String, dynamic> Function(
    String opId,
    String uid,
    List<String> paths,
  )
  markerWrite,
}) {
  final out = <Map<String, dynamic>>[];
  var i = 0;
  while (i < batches.length) {
    final first = batches[i];
    final group = <Map<String, dynamic>>[first];
    var writeCount = ((first['writes'] as List?) ?? const []).length;
    i++;
    while (i < batches.length) {
      final next = batches[i];
      if (next['uid'] != first['uid'] ||
          next['shop'] != first['shop'] ||
          next['role'] != first['role']) {
        break;
      }
      final nextWrites = ((next['writes'] as List?) ?? const []).length;
      if (writeCount + nextWrites > _maxWrites + group.length) break;
      group.add(next);
      writeCount += nextWrites;
      i++;
    }
    if (group.length == 1) {
      out.add(first);
      continue;
    }

    final byPath = <String, Map<String, dynamic>>{};
    final order = <String>[];
    final stock = <String, double>{};
    for (final batch in group) {
      final batchStock = batch['stock'];
      if (batchStock is Map) {
        batchStock.forEach((k, v) {
          if (v is num) stock['$k'] = (stock['$k'] ?? 0) + v.toDouble();
        });
      }
      for (final raw in (batch['writes'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final write = _deepCopyMap(raw);
        final path = _syncWritePath(write);
        if (path.isEmpty || path.startsWith('ops/')) continue;
        final existing = byPath[path];
        if (existing == null) {
          byPath[path] = write;
          order.add(path);
        } else {
          final merged = _mergeSyncWrites(existing, write);
          if (merged == null) {
            byPath.remove(path);
            order.remove(path);
          } else {
            byPath[path] = merged;
          }
        }
      }
    }
    final writes = [for (final path in order) byPath[path]!];
    final paths = [for (final path in order) path];
    if (writes.isEmpty) continue;
    if (writes.length > _maxWrites || jsonEncode(writes).length > _maxBytes) {
      out.addAll(group);
      continue;
    }
    final opId = newOpId();
    final uid = '${first['uid'] ?? ''}';
    writes.add(markerWrite(opId, uid, paths));
    out.add({
      'id': opId,
      'mergedIds': [for (final batch in group) ...syncBatchDoneIds(batch)],
      'uid': first['uid'],
      'shop': first['shop'],
      'role': first['role'],
      'createdAt': first['createdAt'],
      'writes': writes,
      'paths': paths,
      'stock': stock,
    });
  }
  return out;
}

class SyncEngine extends ChangeNotifier {
  SyncEngine(this._prefs, this._auth, this._host) : _inst = _newInstanceId() {
    final uid = _auth.currentUid;
    final shop = _auth.cachedShopId;
    if (uid != null && shop != null) _loadStateFor(uid, shop);
  }

  final SharedPreferences _prefs;
  final AuthService _auth;
  final SyncHost _host;
  final SyncShadow _shadow = SyncShadow();

  /// هوية نسخة التشغيل الحالية فقط. مش بتتحفظ ومش بتتسجل على السيرفر،
  /// فكل تبويب/متصفح/جهاز جديد يقدر يشتغل فوراً من غير أي حجز.
  final String _inst;

  String? _uid;
  String? _shop;
  String? _stateKey;
  String? _role;
  bool _ready = false;
  String _cursor = '';
  String _settingsJson = '';
  List<Map<String, dynamic>> _outbox = [];
  List<Map<String, dynamic>> _rejected = [];
  List<String> _doneOutboxIds = [];
  List<String> _doneRejectedIds = [];
  List<String> _seen = [];
  bool _shadowReady = false;

  Timer? _timer;
  Timer? _debounce;
  bool _busy = false;
  bool _again = false;
  bool _started = false;
  bool _conflict = false;
  bool _waiting = false;
  bool _forcePull = false;
  bool _foreground = true;
  int? _invoiceBlockNext;
  int? _invoiceBlockEnd;
  bool _reservingInvoiceBlock = false;
  int _generation = 0;
  DateTime? _lastActivity;
  DateTime? _lastPullAt;
  DateTime? _lastSetupTry;
  DateTime? _rateLimitedUntil;
  DateTime? _invoiceBlockRetryAt;
  String? _roleChangeHandledFor;
  String? _preparedIdentityKey;
  Set<String> _pendingSet = {};
  Map<int, double> _pendingStockMap = {};

  String? lastError;
  DateTime? lastOk;

  static String _newInstanceId() {
    final r = Random.secure();
    return 'i${r.nextInt(1 << 30).toRadixString(36)}${r.nextInt(1 << 30).toRadixString(36)}';
  }

  // ---------- الحالة ----------
  bool get enabled => _ready && _uid != null && _shop != null;
  String? get shopId => _shop;

  /// الجهاز عليه عمليات مش على السيرفر والسيرفر فيه بيانات: محتاج قرار المستخدم.
  bool get conflict => _conflict;

  /// السيرفر لسه فاضي ومستني المدير يشغّل أول جهاز.
  bool get waiting => _waiting;
  String? get preSyncBackup => _prefs.getString(_backupKey);
  int get pending => _outbox.length;
  int get heldCount => _outbox.where((b) => !_canPush(b)).length;
  int get rejectedCount => _rejected.length;
  Map<String, dynamic>? get lastRejected =>
      _rejected.isEmpty ? null : _rejected.last;
  bool get busy => _busy;
  bool get _isManager => _host.user?.isManager ?? false;
  String get _currentRole => _isManager ? 'manager' : 'employee';

  List<Map<String, dynamic>> _maps(Object? raw) => ((raw as List?) ?? const [])
      .whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .toList();

  List<String> _strings(Object? raw) =>
      ((raw as List?) ?? const []).map((e) => '$e').toList();

  void _rememberDone(List<String> done, Iterable<Object?> ids) {
    final merged = mergeDoneSyncIds(done, ids.map((e) => '${e ?? ''}'));
    done
      ..clear()
      ..addAll(merged);
  }

  void _discardQueues({
    bool outbox = true,
    bool rejected = true,
    bool seen = false,
  }) {
    if (outbox) {
      _rememberDone(_doneOutboxIds, _outbox.map((e) => e['id']));
      _outbox = [];
    }
    if (rejected) {
      _rememberDone(_doneRejectedIds, _rejected.map((e) => e['id']));
      _rejected = [];
    }
    if (seen) _seen = [];
  }

  void _loadStateFor(String uid, String shop) {
    _uid = uid;
    _shop = shop;
    _stateKey =
        '$_statePrefix${Uri.encodeComponent(uid)}_${Uri.encodeComponent(shop)}';
    _ready = false;
    _cursor = '';
    _outbox = [];
    _rejected = [];
    _doneOutboxIds = [];
    _doneRejectedIds = [];
    _seen = [];
    _invoiceBlockNext = null;
    _invoiceBlockEnd = null;
    _role = null;
    _conflict = false;
    _waiting = false;
    _shadowReady = false;
    _roleChangeHandledFor = null;
    _preparedIdentityKey = null;

    var raw = _prefs.getString(_stateKey!);
    var migrated = false;
    if (raw == null) {
      final legacy = _prefs.getString(_legacyStateKey);
      if (legacy != null) {
        try {
          final m = jsonDecode(legacy) as Map<String, dynamic>;
          if (m['shop'] == shop) {
            raw = legacy;
            migrated = true;
          }
        } catch (_) {}
      }
    }
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _ready = m['ready'] == true;
      _cursor = m['cursor'] as String? ?? '';
      _doneOutboxIds = mergeDoneSyncIds(const [], _strings(m['doneOutbox']));
      _doneRejectedIds = mergeDoneSyncIds(
        const [],
        _strings(m['doneRejected']),
      );
      _outbox = mergeSyncQueueItems(
        _maps(m['outbox']),
        const [],
        _doneOutboxIds,
      );
      _rejected = mergeSyncQueueItems(
        _maps(m['rejected']),
        const [],
        _doneRejectedIds,
      );
      _seen = _strings(m['seen']);
      _invoiceBlockNext = (m['invoiceBlockNext'] as num?)?.toInt();
      _invoiceBlockEnd = (m['invoiceBlockEnd'] as num?)?.toInt();
      _role = m['role'] as String?;
    } catch (_) {
      _ready = false;
      _cursor = '';
      _discardQueues(seen: true);
      _role = null;
    }
    if (migrated) {
      _persist(merge: false);
      unawaited(_prefs.remove(_legacyStateKey));
    }
  }

  void _persist({bool merge = true}) {
    final key = _stateKey;
    if (key == null) return;
    if (merge) {
      // نفس الحساب ممكن يكون مفتوح في أكتر من تبويب على نفس المتصفح.
      // بندمج الطابور المحفوظ بدل ما تبويب يمسح عمليات تبويب تاني لسه ما اترفعتش.
      try {
        final raw = _prefs.getString(key);
        if (raw != null) {
          final m = jsonDecode(raw) as Map<String, dynamic>;
          if (m['uid'] == null || m['uid'] == _uid) {
            _doneOutboxIds = mergeDoneSyncIds(
              _strings(m['doneOutbox']),
              _doneOutboxIds,
            );
            _doneRejectedIds = mergeDoneSyncIds(
              _strings(m['doneRejected']),
              _doneRejectedIds,
            );
            _outbox = mergeSyncQueueItems(
              _maps(m['outbox']),
              _outbox,
              _doneOutboxIds,
            );
            _rejected = mergeSyncQueueItems(
              _maps(m['rejected']),
              _rejected,
              _doneRejectedIds,
            );
            _seen = {..._strings(m['seen']), ..._seen}.toList();
            final savedCursor = m['cursor'] as String? ?? '';
            if (savedCursor.compareTo(_cursor) > 0) _cursor = savedCursor;
            _ready = _ready || m['ready'] == true;
            _role ??= m['role'] as String?;
          }
        }
      } catch (_) {}
    }
    _outbox = mergeSyncQueueItems(const [], _outbox, _doneOutboxIds);
    _rejected = mergeSyncQueueItems(const [], _rejected, _doneRejectedIds);
    if (_seen.length > 400) _seen = _seen.sublist(_seen.length - 400);
    unawaited(
      _prefs.setString(
        key,
        jsonEncode({
          'uid': _uid,
          'shop': _shop,
          'role': _role,
          'ready': _ready,
          'cursor': _cursor,
          'outbox': _outbox,
          'rejected': _rejected,
          'doneOutbox': _doneOutboxIds,
          'doneRejected': _doneRejectedIds,
          'seen': _seen,
          'invoiceBlockNext': _invoiceBlockNext,
          'invoiceBlockEnd': _invoiceBlockEnd,
        }),
      ),
    );
  }

  void _snapshot() {
    final d = _host.data;
    _shadow.snapshot(d, isManager: _isManager);
    _settingsJson = jsonEncode(syncSettingsJson(d.settings));
    _shadowReady = true;
  }

  // ---------- تشغيل وإيقاف ----------
  void start() {
    if (_started) {
      unawaited(syncNow(forcePull: true));
      return;
    }
    _started = true;
    _forcePull = true;
    _lastActivity = DateTime.now();
    final uid = _auth.currentUid;
    final shop = _auth.cachedShopId;
    if (uid != null && shop != null && (_uid != uid || _shop != shop)) {
      _loadStateFor(uid, shop);
    }
    _bindInvoiceAllocator();
    if (enabled) _snapshot();
    _timer?.cancel();
    _timer = Timer.periodic(_syncTick, (_) => unawaited(syncNow()));
    unawaited(syncNow(forcePull: true));
  }

  void stop() {
    _started = false;
    _generation++;
    _timer?.cancel();
    _debounce?.cancel();
    _timer = null;
    _debounce = null;
  }

  /// بنناديها بعد كل عملية على البيانات: بتطلّع التغييرات وتحطها في الطابور.
  void capture({bool forceSettings = false}) {
    _bindInvoiceAllocator();
    if (!_started || !enabled) return;
    if (!_shadowReady) {
      _snapshot();
      return;
    }
    try {
      final d = _host.data;
      final changes = _shadow.capture(d, isManager: _isManager);
      final settingsNow = jsonEncode(syncSettingsJson(d.settings));
      final settingsChanged =
          _isManager && (forceSettings || settingsNow != _settingsJson);
      _settingsJson = settingsNow;
      if (changes.isEmpty && !settingsChanged) return;
      _outbox.addAll(
        _buildBatches(
          changes,
          settingsChanged ? syncSettingsJson(d.settings) : null,
        ),
      );
      _lastActivity = DateTime.now();
      _persist();
      notifyListeners();
      _schedulePush();
    } catch (e) {
      lastError = 'المزامنة متوقفة مؤقتاً. الشغل محفوظ وهيتزامن تلقائياً';
      notifyListeners();
    }
  }

  void _schedulePush() {
    // مهلة قصيرة من أول عملية علشان العمليات المتتالية تتجمع في طلبات أقل،
    // من غير ما كل عملية جديدة تأجل الرفع على طول.
    if (_debounce?.isActive == true) return;
    _debounce = Timer(_pushDelay, () => unawaited(syncNow()));
  }

  void setForeground(bool value) {
    _foreground = value;
    if (value && _started) unawaited(syncNow(forcePull: true));
  }

  void _bindInvoiceAllocator() {
    _host.data.invoiceNumberAllocator = _takeReservedInvoiceNumber;
  }

  int? _takeReservedInvoiceNumber() {
    final next = _invoiceBlockNext;
    final end = _invoiceBlockEnd;
    if (next == null || end == null || next > end) {
      unawaited(ensureInvoiceBlock());
      return null;
    }
    _invoiceBlockNext = next + 1;
    if (end - next < 5) unawaited(ensureInvoiceBlock());
    _persist();
    return next;
  }

  /// حجز بلوك أرقام فواتير قصيرة من عدّاد السيرفر.
  ///
  /// قراءة وكتابة واحدة كل 25 فاتورة بدل قراءة وكتابة لكل فاتورة، وكل
  /// جهاز/متصفح بياخد نطاق مختلف فمفيش تكرار حتى لو اشتغلوا في نفس الوقت.
  Future<void> ensureInvoiceBlock() async {
    if (!_started || !enabled || _reservingInvoiceBlock) return;
    if (_invoiceBlockRetryAt != null && DateTime.now().isBefore(_invoiceBlockRetryAt!)) return;
    final next = _invoiceBlockNext;
    final end = _invoiceBlockEnd;
    if (next != null && end != null && end - next >= 5) return;
    _reservingInvoiceBlock = true;
    try {
      for (var attempt = 0; attempt < 5; attempt++) {
        final seed = _host.data.invoiceCounterSeed;
        int start;
        String? updateTime;
        var exists = true;
        try {
          final response = await _auth.fsRequest(
            'GET',
            '/shops/$_shop/counters/invoice',
          );
          final doc = (response as Map).cast<String, dynamic>();
          updateTime = doc['updateTime'] as String?;
          final fields = decodeFields((doc['fields'] as Map?) ?? const {});
          final serverNext = (fields['next'] as num?)?.toInt() ?? seed;
          start = serverNext > seed ? serverNext : seed;
        } on FsException catch (e) {
          if (e.status != 404) rethrow;
          exists = false;
          start = seed;
        }
        // لو لسه عندنا باقي بلوك، الحجز الجديد يكمل بعده من غير فجوة.
        if (end != null && end + 1 > start) start = end + 1;
        final newEnd = start + _invoiceBlockSize - 1;
        try {
          await _auth.fsRequest('POST', ':commit', {
            'writes': [
              {
                'update': {
                  'name': '$_root/shops/$_shop/counters/invoice',
                  'fields': {
                    'next': {'integerValue': '${newEnd + 1}'},
                  },
                },
                'updateMask': {
                  'fieldPaths': ['next'],
                },
                'updateTransforms': [
                  {
                    'fieldPath': 'updatedAt',
                    'setToServerValue': 'REQUEST_TIME',
                  },
                ],
                'currentDocument': exists
                    ? {'updateTime': updateTime}
                    : {'exists': false},
              },
            ],
          });
        } on FsException catch (e) {
          if (e.code == 'FAILED_PRECONDITION' || e.code == 'ALREADY_EXISTS') {
            continue;
          }
          rethrow;
        }
        if (next == null || end == null || next > end) {
          _invoiceBlockNext = start;
        }
        _invoiceBlockEnd = newEnd;
        _persist();
        return;
      }
    } on FsException catch (e) {
      _invoiceBlockRetryAt = DateTime.now().add(
        e.status == 429 || e.code == 'RESOURCE_EXHAUSTED'
            ? const Duration(minutes: 15)
            : const Duration(minutes: 1),
      );
      if (e.status == 429 || e.code == 'RESOURCE_EXHAUSTED') {
        _rateLimitedUntil = _invoiceBlockRetryAt;
        lastError = 'المزامنة متوقفة مؤقتاً. الشغل محفوظ وهيتزامن تلقائياً';
        notifyListeners();
      }
    } catch (_) {
      _invoiceBlockRetryAt = DateTime.now().add(const Duration(minutes: 1));
      // لو الحجز فشل البيع يكمل برقم محلي مؤقتاً، وهنحاول بعدين.
    } finally {
      _reservingInvoiceBlock = false;
    }
  }

  Future<bool> _prepareIdentity() async {
    final uid = _auth.currentUid;
    if (uid == null) return false;
    final shop = _auth.cachedShopId ?? await _auth.syncShopId();
    if (_uid != uid || _shop != shop || _stateKey == null) {
      _loadStateFor(uid, shop);
    }
    final role = _currentRole;
    final identityKey = '$uid|$shop|$role';
    if (_preparedIdentityKey == identityKey && _uid == uid && _shop == shop) {
      if (enabled && !_shadowReady) _snapshot();
      if (enabled) unawaited(ensureInvoiceBlock());
      return true;
    }
    if (_ready &&
        _role != null &&
        _role != role &&
        _roleChangeHandledFor != role) {
      if (_outbox.isEmpty && _rejected.isEmpty) {
        // اترقّى لمدير أو نزل لموظف: نسحب نسخة السيرفر المسموحة للصلاحية الجديدة.
        await _adoptAll(shop);
      } else {
        lastError = 'اتغيرت صلاحية الحساب وفيه عمليات معلقة. العمليات دي هتفضل محفوظة ومش هتترفع بصلاحية غلط';
      }
      _roleChangeHandledFor = role;
    }
    _role = role;
    if (enabled && !_shadowReady) _snapshot();
    _persist();
    _preparedIdentityKey = identityKey;
    if (enabled) unawaited(ensureInvoiceBlock());
    return true;
  }

  bool _shouldPull() {
    if (!_foreground) return false;
    if (_forcePull || _lastPullAt == null) return true;
    final now = DateTime.now();
    final sincePull = now.difference(_lastPullAt!);
    final active =
        _lastActivity != null && now.difference(_lastActivity!) < _activeWindow;
    return active ? sincePull >= _pollEvery : sincePull >= _idlePollEvery;
  }

  /// دورة مزامنة: رفع الطابور ثم سحب التغييرات الجديدة.
  ///
  /// الرفع بعد حوالي ثانية ونص من أول عملية علشان العمليات المتتالية تتجمع.
  /// السحب كل 10 ثواني وانت شغال، وكل دقيقة في الخمول، ومفيش سحب دوري
  /// والتطبيق في الخلفية؛ الرجوع له أو «مزامنة الآن» بيسحب فوراً.
  Future<void> syncNow({bool forcePull = false}) async {
    if (!_started) return;
    if (_rateLimitedUntil != null &&
        DateTime.now().isBefore(_rateLimitedUntil!)) {
      lastError = 'المزامنة متوقفة مؤقتاً. الشغل محفوظ وهيتزامن تلقائياً';
      notifyListeners();
      return;
    }
    if (forcePull) _forcePull = true;
    if (_busy) {
      _again = true;
      return;
    }
    final generation = _generation;
    _busy = true;
    notifyListeners();
    try {
      if (!await _prepareIdentity()) return;
      if (generation != _generation || !_started) return;
      if (!enabled) {
        await _maybeAutoSetup();
        return;
      }
      var didWork = false;
      final pushed = await _push(generation);
      didWork = pushed > 0;
      if (generation != _generation || !_started) return;
      if (_shouldPull()) {
        await _pull(generation);
        didWork = true;
      }
      if (didWork) lastOk = DateTime.now();
      if (heldCount > 0) {
        lastError =
            'فيه $heldCount عملية معلقة لحد ما ترجع بنفس الحساب والصلاحية اللي عملتها';
      } else if (lastError?.startsWith('فيه ') == true &&
          lastError!.contains('عملية معلقة')) {
        lastError = null;
      }
    } on FsException catch (e) {
      if (e.status == 429 || e.code == 'RESOURCE_EXHAUSTED') {
        _rateLimitedUntil = DateTime.now().add(const Duration(minutes: 15));
      }
      lastError = _explain(e);
    } on PosException catch (e) {
      lastError = e.message;
    } catch (_) {
      lastError = 'المزامنة متوقفة مؤقتاً. الشغل محفوظ وهيتزامن تلقائياً';
    } finally {
      _busy = false;
      notifyListeners();
    }
    if (_again && _started) {
      _again = false;
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 300), syncNow),
      );
    }
  }

  String _explain(FsException e) {
    if (e.offline) return 'مفيش اتصال بالنت. التغييرات محفوظة وهتترفع لما يرجع';
    if (e.code == 'RESOURCE_EXHAUSTED' || e.status == 429) {
      return 'المزامنة متوقفة مؤقتاً. الشغل محفوظ وهيتزامن تلقائياً لما الخدمة ترجع';
    }
    if (e.code == 'PERMISSION_DENIED') {
      return 'المزامنة متوقفة مؤقتاً. الشغل محفوظ، وكلم مسؤول النظام لو استمرت المشكلة';
    }
    if (e.status == 401) return 'سجّل دخول تاني';
    return 'المزامنة متوقفة مؤقتاً. الشغل محفوظ وهيتزامن تلقائياً';
  }

  // ---------- بناء الطلبات ----------
  static const Map<String, dynamic> _stamp = {
    'fieldPath': 'updatedAt',
    'setToServerValue': 'REQUEST_TIME',
  };

  String _newOpId() =>
      '$_inst-${DateTime.now().millisecondsSinceEpoch}-${Random.secure().nextInt(1 << 30).toRadixString(36)}';

  Map<String, dynamic>? _writeFor(SyncChange c, String uid) {
    final name = '$_root/shops/$_shop/${c.collection.name}/${c.id}';
    switch (c.kind) {
      case ChangeKind.create:
        final isLog = c.collection.name == 'logs';
        final logActorUid = isLog && '${c.json!['userUid'] ?? ''}'.isNotEmpty
            ? '${c.json!['userUid']}'
            : uid;
        final j = <String, dynamic>{
          ...c.json!,
          if (isLog) 'userUid': logActorUid,
          if (c.collection.attributed) 'cashierUid': isLog ? logActorUid : uid,
          'deleted': false,
        };
        // السجلات اللي ما ينفعش تتكتب فوق بعضها بتتشرط إنها جديدة.
        // الأصناف والعملاء والموردين ممكن يرجعوا من حذف ناعم بنفس الرقم.
        final mustBeNew =
            c.collection.appendOnly ||
            c.collection.attributed ||
            c.collection.managerOnly;
        return {
          'update': {'name': name, 'fields': encodeFields(j)},
          'updateTransforms': [_stamp],
          if (mustBeNew) 'currentDocument': {'exists': false},
        };
      case ChangeKind.update:
        final isProduct = c.collection.name == 'products';
        final changed = <String>[];
        for (final k in c.json!.keys) {
          if (isProduct && k == 'stock') continue;
          if (jsonEncode(c.json![k]) != jsonEncode(c.prevJson?[k]))
            changed.add(k);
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
    'update': {
      'name': '$_root/shops/$_shop/settings/main',
      'fields': encodeFields(s),
    },
    'updateTransforms': [_stamp],
  };

  Map<String, dynamic> _markerWrite(
    String opId,
    String uid,
    List<String> paths,
  ) => {
    'update': {
      'name': '$_root/shops/$_shop/ops/$opId',
      'fields': {
        // اسم الحقل قديم للتوافق مع القواعد، وقيمته دلوقتي هوية نسخة التشغيل.
        'device': {'stringValue': _inst},
        'uid': {'stringValue': uid},
        'paths': encodeValue(paths),
      },
    },
    'updateTransforms': [
      {'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'},
    ],
    'currentDocument': {'exists': false},
  };

  /// بيقسّم التغييرات لطلبات. كل طلب مربوط بالحساب والمحل والصلاحية اللي عملوه.
  List<Map<String, dynamic>> _buildBatches(
    List<SyncChange> changes,
    Map<String, dynamic>? settings,
  ) {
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
      out.add({
        'id': opId,
        'uid': uid,
        'shop': _shop,
        'role': _currentRole,
        'createdAt': DateTime.now().toIso8601String(),
        'writes': writes,
        'paths': paths,
        'stock': stock,
      });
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

  bool _canPush(Map<String, dynamic> batch) {
    if (_uid == null || _shop == null) return false;
    final shop = batch['shop'];
    if (shop != null && shop != _shop) return false;
    final uid = batch['uid'];
    if (uid != null && uid != _uid) return false;
    if (uid == null) {
      // طابور قديم من قبل ربط العمليات بالحساب: نستنتج صاحبها من cashierUid.
      for (final write in _maps(batch['writes'])) {
        final update = write['update'];
        if (update is! Map) continue;
        final fields = update['fields'];
        if (fields is! Map) continue;
        final cashier = fields['cashierUid'];
        if (cashier is Map &&
            cashier['stringValue'] != null &&
            cashier['stringValue'] != _uid) {
          return false;
        }
      }
    }
    if (!_isManager) {
      if (batch['role'] == 'manager') return false;
      for (final path in (batch['paths'] as List? ?? const [])) {
        final collection = '$path'.split('/').first;
        if (collection == 'settings' ||
            syncCollectionByName(collection)?.managerOnly == true) {
          return false;
        }
      }
    }
    return true;
  }

  // ---------- الرفع ----------
  Future<void> _commit(Map<String, dynamic> batch) async {
    try {
      await _auth.fsRequest('POST', ':commit', {'writes': batch['writes']});
    } on FsException catch (e) {
      if (e.code != 'ALREADY_EXISTS') rethrow;
      // ALREADY_EXISTS ممكن تكون علامة العملية (الطلب نجح قبل كده) أو سجل
      // بنفس الرقم. ما نعتبرهاش نجاح غير لو علامة العملية نفسها موجودة.
      try {
        await _auth.fsRequest('GET', '/shops/$_shop/ops/${batch['id']}');
      } on FsException catch (check) {
        if (check.status == 404) rethrow;
        throw e;
      }
    }
  }

  Future<int> _push(int generation) async {
    final compacted = compactSyncBatches(
      _outbox,
      newOpId: _newOpId,
      markerWrite: (opId, uid, paths) => _markerWrite(opId, uid, paths),
    );
    if (compacted.length != _outbox.length) {
      _outbox = compacted;
      _persist();
      notifyListeners();
    }
    var pushed = 0;
    for (final batch in List.of(_outbox)) {
      if (generation != _generation || !_started) break;
      if (!_canPush(batch)) continue;
      try {
        await _commit(batch);
        _rememberDone(_doneOutboxIds, syncBatchDoneIds(batch));
        _outbox.removeWhere((b) => b['id'] == batch['id']);
        pushed++;
        _lastActivity = DateTime.now();
        _persist();
        notifyListeners();
      } on FsException catch (e) {
        final permanent =
            e.status == 400 ||
            e.status == 404 ||
            e.code == 'PERMISSION_DENIED' ||
            e.code == 'FAILED_PRECONDITION';
        if (!permanent) rethrow; // نت / حصة / سيرفر: نحاول بعدين
        // بنحتفظ بالطلب كله ورسالة السيرفر، فتقدر تعيد المحاولة بعد إصلاح السبب
        // بدل ما العملية تضيع أو تفضل تلف في الطابور وتمنع اللي بعدها.
        _rejected.add({
          'id': batch['id'],
          'paths': batch['paths'],
          'error': e.code,
          'status': e.status,
          'message': e.message,
          'batch': batch,
          'rejectedAt': DateTime.now().toIso8601String(),
        });
        _rememberDone(_doneOutboxIds, syncBatchDoneIds(batch));
        _outbox.removeWhere((b) => b['id'] == batch['id']);
        _persist();
        notifyListeners();
      }
    }
    return pushed;
  }

  // ---------- السحب ----------
  DateTime? _parseTs(String s) {
    final m = RegExp(r'^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(\.\d+)?Z$')
        .firstMatch(s);
    if (m == null) return null;
    var frac = m.group(2) ?? '';
    if (frac.length > 7) frac = frac.substring(0, 7);
    return DateTime.tryParse('${m.group(1)}${frac}Z');
  }

  List<Map<String, dynamic>> _docsOf(Object? r) {
    final out = <Map<String, dynamic>>[];
    if (r is List) {
      for (final e in r) {
        if (e is Map && e['document'] is Map)
          out.add((e['document'] as Map).cast<String, dynamic>());
      }
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> _queryOps(
    DateTime after, {
    int limit = 1000,
  }) async {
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
    return _docsOf(
      await _auth.fsRequest('POST', '/shops/$_shop:runQuery', body),
    );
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
    final docs = _docsOf(
      await _auth.fsRequest('POST', '/shops/$shop:runQuery', body),
    );
    if (docs.isEmpty) return null;
    final f = decodeFields((docs.first['fields'] as Map?) ?? const {});
    return _parseTs('${f['at']}');
  }

  void _computePending() {
    _pendingSet = {};
    _pendingStockMap = {};
    void addBatch(Map<String, dynamic> batch) {
      for (final p in (batch['paths'] as List? ?? const [])) {
        _pendingSet.add('$p');
      }
      final stock = batch['stock'];
      if (stock is Map) {
        stock.forEach((k, v) {
          final id = int.tryParse('$k');
          if (id != null && v is num) {
            _pendingStockMap[id] = (_pendingStockMap[id] ?? 0) + v.toDouble();
          }
        });
      }
    }

    for (final batch in _outbox) {
      addBatch(batch);
    }
    // عمليات حساب تاني على نفس الجهاز والمحل لسه معلقة: نحميها من السحب برضه.
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(_statePrefix) || key == _stateKey) continue;
      try {
        final raw = _prefs.getString(key);
        if (raw == null) continue;
        final m = jsonDecode(raw) as Map<String, dynamic>;
        if (m['shop'] != _shop) continue;
        for (final batch in _maps(m['outbox'])) {
          addBatch(batch);
        }
      } catch (_) {}
    }
  }

  double _round3(double v) => (v * 1000).round() / 1000;

  bool _isOwnOp(String opId, Map<String, dynamic> fields) =>
      opId.startsWith('$_inst-') || fields['device'] == _inst;

  Future<void> _pull(int generation) async {
    _lastPullAt = DateTime.now();
    _forcePull = false;
    final cursor = DateTime.tryParse(_cursor);
    var after = cursor == null
        ? DateTime.utc(1970)
        : cursor.subtract(const Duration(seconds: 1));
    var newest = cursor;
    final fetch = <String>{};
    final newSeen = <String>[];
    while (true) {
      final rows = await _queryOps(after);
      if (generation != _generation || !_started) return;
      if (rows.isEmpty) break;
      DateTime? last;
      for (final doc in rows) {
        final opId = '${doc['name']}'.split('/').last;
        final fields = decodeFields((doc['fields'] as Map?) ?? const {});
        final at = _parseTs('${fields['at']}');
        if (at != null && (last == null || at.isAfter(last))) last = at;
        if (_seen.contains(opId) || newSeen.contains(opId)) continue;
        newSeen.add(opId);
        if (_isOwnOp(opId, fields)) continue;
        for (final path in (fields['paths'] as List? ?? const [])) {
          fetch.add('$path');
        }
      }
      if (last == null) break;
      if (newest == null || last.isAfter(newest)) newest = last;
      if (rows.length < 1000) break;
      after = last;
    }

    if (fetch.isNotEmpty) {
      _computePending();
      final result = await _fetchAndApply(fetch);
      if (generation != _generation || !_started) return;
      if (result.applied) _afterApply();
      if (!result.complete) {
        // ما نقدّمش المؤشر ولا نعلّم العمليات كمقروءة، علشان المستند اللي
        // فشل تطبيقه يتحاول تاني بدل ما يضيع لحد سحب كامل.
        lastError = 'فيه بيانات من السيرفر لسه ما اتطبقتش على الجهاز، وهنحاول تاني تلقائياً';
        _lastActivity = null; // إعادة المحاولة بعد فترة الخمول، مش كل شوية
        _persist();
        return;
      }
      _lastActivity = DateTime.now();
    }
    if (newest != null) _cursor = newest.toUtc().toIso8601String();
    _seen.addAll(newSeen);
    if (_seen.length > 400) _seen = _seen.sublist(_seen.length - 400);
    _persist();
  }

  Future<({bool applied, bool complete})> _fetchAndApply(
    Set<String> paths,
  ) async {
    final wanted = <String>[];
    for (final path in paths) {
      final parts = path.split('/');
      if (parts.length != 2) continue;
      if (parts[0] != 'settings') {
        final collection = syncCollectionByName(parts[0]);
        if (collection == null) continue;
        if ((collection.managerOnly || collection.managerRead) && !_isManager)
          continue;
      }
      wanted.add(path);
    }
    var applied = false;
    var complete = true;
    for (var i = 0; i < wanted.length; i += 100) {
      final slice = wanted.sublist(i, min(i + 100, wanted.length));
      final response = await _auth.fsRequest('POST', ':batchGet', {
        'documents': [for (final path in slice) '$_root/shops/$_shop/$path'],
      });
      if (response is! List) {
        complete = false;
        continue;
      }
      final found = <String>{};
      for (final entry in response) {
        if (entry is Map && entry['found'] is Map) {
          final doc = (entry['found'] as Map).cast<String, dynamic>();
          final marker = '/shops/$_shop/';
          final name = '${doc['name']}';
          final index = name.indexOf(marker);
          if (index >= 0) found.add(name.substring(index + marker.length));
          final result = _applyDoc(doc);
          if (result > 0) applied = true;
          if (result < 0) complete = false;
        }
      }
      if (found.length < slice.length) complete = false;
    }
    return (applied: applied, complete: complete);
  }

  /// 1 = اتطبق، 0 = تجاهل مقصود، -1 = فشل ولازم يتحاول تاني.
  int _applyDoc(Map<String, dynamic> doc) {
    final marker = '/shops/$_shop/';
    final name = '${doc['name']}';
    final index = name.indexOf(marker);
    if (index < 0) return -1;
    final rel = name.substring(index + marker.length);
    final fields = decodeFields((doc['fields'] as Map?) ?? const {});
    final data = _host.data;
    if (rel == 'settings/main') {
      applySyncSettings(data.settings, fields);
      _settingsJson = jsonEncode(syncSettingsJson(data.settings));
      return 1;
    }
    final parts = rel.split('/');
    if (parts.length != 2) return -1;
    final collection = syncCollectionByName(parts[0]);
    final id = int.tryParse(parts[1]);
    if (collection == null || id == null) return -1;
    final deleted = fields['deleted'] == true;
    fields.remove('deleted');
    fields.remove('updatedAt');
    // السجلات القديمة مفيهاش userUid، لكن cashierUid كان بيتحفظ على السيرفر
    // وهو UID منفّذ العملية الحقيقي، فنرجّعه للسجل بدل ما نرميه.
    if (parts[0] == 'logs' && '${fields['userUid'] ?? ''}'.isEmpty) {
      fields['userUid'] = fields['cashierUid'];
    }
    fields.remove('cashierUid');
    final pending = _pendingSet.contains(rel);
    try {
      if (deleted) {
        if (pending || collection.appendOnly) return 0;
        collection.remove(data, id);
        return 1;
      }
      if (collection.name == 'products') {
        final stock = _round3(
          ((fields['stock'] as num?)?.toDouble() ?? 0) +
              (_pendingStockMap[id] ?? 0),
        );
        fields['stock'] = stock;
        if (pending) {
          final i = data.products.indexWhere((p) => p.id == id);
          if (i < 0) return -1;
          data.products[i] = data.products[i].copyWith(stock: stock);
          return 1;
        }
      } else if (pending) {
        return 0; // تعديلنا المحلي لسه مترفعش، يكسب
      }
      collection.upsert(data, fields);
      return 1;
    } catch (_) {
      return -1;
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
    _host.data.normalizeInvoiceNumbers();
    _sortAll();
    _snapshot();
    _host.remoteApplied();
  }

  // ---------- الإعداد الأول ----------
  Future<void> _maybeAutoSetup() async {
    if (_conflict) return;
    final now = DateTime.now();
    final active =
        _lastActivity != null && now.difference(_lastActivity!) < _activeWindow;
    final retryEvery = active ? _pollEvery : _idlePollEvery;
    if (!_forcePull &&
        _lastSetupTry != null &&
        now.difference(_lastSetupTry!) < retryEvery) {
      return;
    }
    _lastSetupTry = now;
    _forcePull = false;
    await _autoSetup();
  }

  /// الإعداد التلقائي بعد تسجيل الدخول:
  /// - السيرفر فاضي والمدير داخل: يرفع بيانات الجهاز.
  /// - السيرفر فاضي والموظف داخل: يستنى المدير.
  /// - السيرفر فيه بيانات والجهاز فاضي: يسحب نفس البيانات فوراً.
  /// - الاتنين فيهم شغل مستقل: يسأل المستخدم مرة واحدة بدل ما يضيّع بيانات.
  Future<void> _autoSetup() async {
    final shop = _shop;
    if (shop == null) return;
    final hasData = await _newestOp(shop) != null;
    final d = _host.data;
    final hasLocalWork =
        d.products.isNotEmpty ||
        d.customers.isNotEmpty ||
        d.suppliers.isNotEmpty ||
        d.sales.isNotEmpty ||
        d.payments.isNotEmpty ||
        d.debtAdds.isNotEmpty ||
        d.supplierPayments.isNotEmpty ||
        d.supplierDebtAdds.isNotEmpty ||
        d.expenses.isNotEmpty ||
        d.purchases.isNotEmpty ||
        d.returns.isNotEmpty ||
        d.shifts.isNotEmpty ||
        jsonEncode(syncSettingsJson(d.settings)) !=
            jsonEncode(syncSettingsJson(AppSettings()));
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
    lastOk = DateTime.now();
  }

  Future<void> _runSetup(
    String shop, {
    required bool upload,
    bool discardPending = false,
  }) async {
    _waiting = false;
    if (discardPending) {
      _discardQueues(seen: true);
    }
    if (upload) {
      final tmp = SyncShadow();
      final d = _host.data;
      _rememberDone(_doneOutboxIds, _outbox.map((e) => e['id']));
      _outbox = _buildBatches(
        tmp.capture(d, isManager: true),
        syncSettingsJson(d.settings),
      );
      _ready = true;
      _role = _currentRole;
      _snapshot();
      _persist(merge: false);
      await _push(_generation);
      await _pull(_generation);
    } else {
      await _adoptAll(shop);
      _ready = true;
      _role = _currentRole;
      _persist();
      await _push(_generation);
      await _pull(_generation);
    }
    _host.remoteApplied();
  }

  /// حل التعارض: نسخة احتياطية تلقائية من بيانات الجهاز، وبعدها سحب بيانات السيرفر.
  Future<void> resolveConflictAdopt() async {
    if (_busy) throw PosException('المزامنة شغالة، استنى لحظة');
    _busy = true;
    notifyListeners();
    try {
      await _prefs.setString(_backupKey, jsonEncode(_host.data.toJson()));
      if (!await _prepareIdentity()) throw PosException('سجّل دخول الأول');
      await _runSetup(_shop!, upload: false, discardPending: true);
      _conflict = false;
      lastError = null;
      lastOk = DateTime.now();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// بيستبدل بيانات الجهاز ببيانات السيرفر المسموحة لصلاحية الحساب الحالي.
  Future<void> _adoptAll(String shop) async {
    final newest = await _newestOp(shop);
    final loaded = <SyncCollection, List<Map<String, dynamic>>>{};
    for (final collection in syncCollections) {
      if ((collection.managerOnly || collection.managerRead) && !_isManager)
        continue;
      loaded[collection] = await _listAll(shop, collection.name);
    }
    Map<String, dynamic>? settings;
    try {
      final response = await _auth.fsRequest(
        'GET',
        '/shops/$shop/settings/main',
      );
      settings = decodeFields(
        ((response as Map)['fields'] as Map?) ?? const {},
      );
    } on FsException catch (e) {
      if (e.status != 404) rethrow;
    }
    final d = _host.data;
    // نمسح الكل الأول، فلو الصلاحية نزلت من مدير لموظف بيانات المدير ما تفضلش محلياً.
    for (final collection in syncCollections) {
      collection.clear(d);
    }
    for (final entry in loaded.entries) {
      for (final json in entry.value) {
        try {
          entry.key.upsert(d, json);
        } catch (_) {
          // مستند تالف: نتجاهله بدل ما نوقف سحب باقي البيانات
        }
      }
    }
    if (settings != null) applySyncSettings(d.settings, settings);
    _cursor = newest == null ? '' : newest.toUtc().toIso8601String();
    _sortAll();
    _snapshot();
  }

  Future<List<Map<String, dynamic>>> _listAll(
    String shop,
    String collection,
  ) async {
    final out = <Map<String, dynamic>>[];
    String? token;
    do {
      final query = token == null
          ? 'pageSize=300'
          : 'pageSize=300&pageToken=${Uri.encodeQueryComponent(token)}';
      final response = await _auth.fsRequest(
        'GET',
        '/shops/$shop/$collection?$query',
      );
      if (response is! Map) break;
      for (final doc in (response['documents'] as List? ?? const [])) {
        final fields = decodeFields(
          ((doc as Map)['fields'] as Map?) ?? const {},
        );
        if (fields['deleted'] == true) continue;
        fields.remove('deleted');
        fields.remove('updatedAt');
        if (collection == 'logs' && '${fields['userUid'] ?? ''}'.isEmpty) {
          fields['userUid'] = fields['cashierUid'];
        }
        fields.remove('cashierUid');
        out.add(fields);
      }
      token = response['nextPageToken'] as String?;
    } while (token != null);
    return out;
  }

  /// إصلاح: سحب كل البيانات من السيرفر وتجاهل العمليات المعلقة أو المرفوضة على الجهاز ده.
  Future<void> resyncFromServer() async {
    if (!enabled) return;
    if (_busy) throw PosException('المزامنة شغالة، استنى لحظة');
    _busy = true;
    notifyListeners();
    try {
      await _adoptAll(_shop!);
      _discardQueues(seen: true);
      _persist(merge: false);
      _host.remoteApplied();
      lastOk = DateTime.now();
      lastError = null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void retryRejected() {
    if (_rejected.isEmpty) return;
    final batches = <Map<String, dynamic>>[];
    for (final rejected in _rejected) {
      _rememberDone(_doneRejectedIds, [rejected['id']]);
      final rawBatch = rejected['batch'];
      if (rawBatch is! Map) continue;
      // رقم عملية جديد للمحاولة، علشان رقم العملية المرفوضة القديم ما يرجعش
      // من التخزين ولا يتلخبط مع علامة العملية على السيرفر.
      final batch = (jsonDecode(jsonEncode(rawBatch)) as Map)
          .cast<String, dynamic>();
      final oldId = '${batch['id']}';
      final newId = _newOpId();
      batch['id'] = newId;
      for (final write in _maps(batch['writes'])) {
        final update = write['update'];
        if (update is Map && '${update['name']}'.endsWith('/ops/$oldId')) {
          update['name'] = '${update['name']}'.replaceFirst(
            '/ops/$oldId',
            '/ops/$newId',
          );
        }
      }
      batches.add(batch);
    }
    _outbox.addAll(batches);
    _rejected = [];
    _persist();
    notifyListeners();
    unawaited(syncNow(forcePull: true));
  }

  void clearRejected() {
    _discardQueues(outbox: false);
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
    info(
      'نفس الحساب يقدر يفتح على أي عدد أجهزة ومتصفحات وتبويبات، من غير حروف أجهزة',
    );

    String shop;
    try {
      shop = await _auth.syncShopId();
      info('كود المحل المحفوظ على الجهاز: $shop');
    } catch (_) {
      bad('الحساب مش مربوط بمحل. صف الحساب في users مفيهوش shopId');
      return out;
    }

    try {
      final response = await _auth.fsRequest('GET', '/users/$uid');
      final fields = decodeFields(
        ((response as Map)['fields'] as Map?) ?? const {},
      );
      if ('${fields['shopId']}' != shop) {
        bad(
          'كود المحل على السيرفر (${fields['shopId']}) غير المحفوظ على الجهاز. اعمل تسجيل خروج ودخول',
        );
      } else {
        ok('الحساب مربوط بنفس المحل');
      }
      if (fields['active'] != true) bad('الحساب موقوف (active مش true)');
      info('الصلاحية على السيرفر: ${fields['role']}');
    } on FsException catch (e) {
      if (e.offline) {
        bad('مفيش اتصال بالنت');
      } else if (e.status == 404) {
        bad('مفيش صف للحساب ده في مجموعة users (رقمه $uid)');
      } else if (e.code == 'PERMISSION_DENIED') {
        bad(
          'تعذّرت قراءة بيانات الحساب. كلم مسؤول النظام',
        );
      } else {
        bad('تعذّر الاتصال بالخدمة مؤقتاً. جرّب الفحص بعد شوية');
      }
      return out;
    }

    try {
      final newest = await _newestOp(shop);
      ok('القواعد بتسمح بقراءة بيانات المحل');
      if (newest == null) {
        info('السيرفر لسه فاضي. أول مدير يفتح التطبيق هيرفع بياناته');
      } else {
        ok('السيرفر فيه بيانات. آخر عملية: ${newest.toLocal()}');
      }
    } on FsException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        bad(
          'تعذّرت قراءة بيانات المحل. كلم مسؤول النظام',
        );
      } else {
        bad('تعذّر الاتصال بالخدمة مؤقتاً. جرّب الفحص بعد شوية');
      }
      return out;
    }

    if (_isManager) {
      try {
        final users = await _auth.listUsers();
        ok('المستخدمين المربوطين بالمحل ده: ${users.length}');
        for (final user in users) {
          out.add(
            '     - ${user['username']} (${user['role']})${user['active'] == true ? '' : ' [موقوف]'}',
          );
        }
        info(
          'أي مستخدم مش ظاهر هنا مربوط بمحل مختلف',
        );
      } catch (_) {
        info('تعذّر تحميل قائمة المستخدمين');
      }
    }

    if (!enabled) {
      if (_conflict) {
        bad(
          'الجهاز فيه عمليات مش على السيرفر والسيرفر فيه بيانات. محتاج قرارك (حل التعارض)',
        );
      } else if (_waiting) {
        info('في انتظار المدير يشغّل أول جهاز');
      } else {
        info('المزامنة لسه بتتجهز تلقائياً. اضغط "مزامنة الآن" لو النت شغال');
      }
    } else {
      ok('المزامنة مفعّلة للحساب والمحل الحاليين');
      info(
        'عمليات مستنية الرفع: $pending | معلقة لحساب/صلاحية تانية: $heldCount | مرفوضة: $rejectedCount',
      );
      final rejected = lastRejected;
      if (rejected != null) {
bad('فيه عملية محفوظة لم تُقبل بعد. اضغط «إعادة محاولة المرفوضة» بعد شوية');
      }
      if (lastError != null) bad(lastError!);
    }
    return out;
  }

  /// مسح كل بيانات المحل من السيرفر (للمدير بس). الإعدادات بتفضل.
  /// الأجهزة التانية لازم تعمل "سحب كل البيانات من السيرفر" بعد المسح.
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
        throw PosException(
          'مش مسموح بمسح البيانات. كلم مسؤول النظام',
        );
      }
      throw PosException('تعذّر مسح البيانات مؤقتاً. جرّب بعد شوية');
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _deleteAllDocs(String shop, String collection) async {
    while (true) {
      final response = await _auth.fsRequest(
        'GET',
        '/shops/$shop/$collection?pageSize=300&mask.fieldPaths=deleted',
      );
      final docs =
          (response is Map ? response['documents'] as List? : null) ?? const [];
      if (docs.isEmpty) return;
      final names = [for (final doc in docs) (doc as Map)['name'] as String];
      for (var i = 0; i < names.length; i += 200) {
        await _auth.fsRequest('POST', ':commit', {
          'writes': [
            for (final name in names.skip(i).take(200)) {'delete': name},
          ],
        });
      }
    }
  }

  /// بعد مسح البيانات المحلية والسيرفر: نصفّر الطابور واللقطة علشان المسح ميتبعتش كأنه حذف.
  void afterLocalWipe() {
    _discardQueues(seen: true);
    _cursor = '';
    _snapshot();
    _persist(merge: false);
    notifyListeners();
  }

  /// إلغاء المزامنة للحساب والمحل الحاليين على الجهاز ده.
  void disable() {
    stop();
    _ready = false;
    _discardQueues(seen: true);
    _cursor = '';
    _shadowReady = false;
    lastError = null;
    _persist(merge: false);
    notifyListeners();
  }
}
