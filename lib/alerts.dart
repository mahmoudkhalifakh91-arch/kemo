import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'core/format.dart';
import 'core/models.dart';
import 'core/pos_data.dart';
import 'remote_alerts.dart';
import 'notify_stub.dart' if (dart.library.js_interop) 'notify_web.dart' as notify;

const _alertKey = 'khalifa_pos_alert_state_v1';
const _remoteKey = 'khalifa_pos_remote_alert_state_v1';

String limitText(Product p, double v) => p.isBulk ? bagStockText(v, p.bagWeightKg, withTotal: true, bag: p.bagName) : p.qtyText(v, withTotal: true);

/// منطق إشعارات المخزون:
/// - الحد الأقصى: إشعار مرة واحدة لما الصنف يوصله، ولا يتكرر إلا لو نزل تحته ووصله تاني.
/// - الحد الأدنى: إشعار يومي لكل صنف تحت الحد، بعد الساعة المحددة في الإعدادات.
/// على أندرويد فيه ملخص يومي مجدول بيوصل والتطبيق مقفول. التنبيهات جوه التطبيق (الجرس) شغالة دايماً.
class AlertEngine {
  AlertEngine(this._prefs, {AlertSender? sender, bool Function()? canSend})
      : _send = sender ?? sendShopAlerts,
        _canSend = canSend ?? (() => false) {
    _load();
    _loadRemote();
  }
  final SharedPreferences _prefs;
  final AlertSender _send;
  final bool Function() _canSend;
  final Set<int> _maxSent = {};
  final Set<int> _minSent = {};
  String _lastMinDay = '';
  String? _scheduled;
  bool _busy = false;

  void _load() {
    final raw = _prefs.getString(_alertKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _maxSent
        ..clear()
        ..addAll((m['maxSent'] as List? ?? const []).map((e) => (e as num).toInt()));
      _minSent
        ..clear()
        ..addAll((m['minSent'] as List? ?? const []).map((e) => (e as num).toInt()));
      _lastMinDay = m['lastMinDay'] as String? ?? '';
    } catch (_) {}
  }

  Future<void> _persist() =>
      _prefs.setString(_alertKey, jsonEncode({'maxSent': _maxSent.toList(), 'minSent': _minSent.toList(), 'lastMinDay': _lastMinDay}));

  // ---------- Push لباقي أجهزة المدير (متوقف على الخطة المجانية Spark) ----------
  // بتتبعت مرة واحدة بس لما الصنف يعدّي الحد (مش كل بيعة)، علشان استهلاك الباقة المجانية يفضل صفر تقريباً.
  // أول مرة بنسجّل الوضع الحالي من غير ما نبعت، فمفيش سيل إشعارات وقت التفعيل.
  final Set<int> _rMax = {}, _rMin = {};
  bool _rInit = false, _rBusy = false;
  DateTime? _rRetryAt;

  void _loadRemote() {
    final raw = _prefs.getString(_remoteKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _rMax.addAll((m['max'] as List? ?? const []).map((e) => (e as num).toInt()));
      _rMin.addAll((m['min'] as List? ?? const []).map((e) => (e as num).toInt()));
      _rInit = m['init'] == true;
    } catch (_) {}
  }

  Future<void> _persistRemote() =>
      _prefs.setString(_remoteKey, jsonEncode({'init': _rInit, 'max': _rMax.toList(), 'min': _rMin.toList()}));

  Future<void> checkRemote(PosData d, {DateTime? now}) async {
    if (_rBusy || !d.settings.alertsOn || !_canSend()) return;
    final t = now ?? DateTime.now();
    final retry = _rRetryAt;
    if (retry != null && t.isBefore(retry)) return;
    _rBusy = true;
    try {
      final high = d.highProducts;
      final low = d.lowProducts;
      final highIds = {for (final p in high) p.id};
      final lowIds = {for (final p in low) p.id};
      final before = _rMax.length + _rMin.length;
      _rMax.retainWhere(highIds.contains);
      _rMin.retainWhere(lowIds.contains);
      var changed = before != _rMax.length + _rMin.length;
      if (!_rInit) {
        _rMax.addAll(highIds);
        _rMin.addAll(lowIds);
        _rInit = true;
        await _persistRemote();
        return;
      }
      final fresh = <({int id, bool isMax, AlertEvent event})>[
        for (final p in high)
          if (!_rMax.contains(p.id))
            (
              id: p.id,
              isMax: true,
              event: AlertEvent(
                'وصل للحد الأقصى: ${p.name}',
                'المخزون ${p.stockText} (الحد الأقصى ${limitText(p, p.maxStock)})',
                'max-${p.id}',
              ),
            ),
        for (final p in low)
          if (!_rMin.contains(p.id))
            (
              id: p.id,
              isMax: false,
              event: AlertEvent(
                'وصل للحد الأدنى: ${p.name}',
                'المتبقي ${p.stockText} (الحد الأدنى ${limitText(p, p.minStock)})',
                'min-${p.id}',
              ),
            ),
      ];
      if (fresh.isNotEmpty) {
        final batch = fresh.take(10).toList(); // طلب واحد لكل دفعة، والباقي في الدورة اللي بعدها
        if (await _send([for (final f in batch) f.event])) {
          for (final f in batch) {
            (f.isMax ? _rMax : _rMin).add(f.id);
          }
          _rRetryAt = null;
          changed = true;
        } else {
          _rRetryAt = t.add(const Duration(minutes: 2));
        }
      }
      if (changed) await _persistRemote();
    } finally {
      _rBusy = false;
    }
  }

  Future<void> check(PosData d, {DateTime? now}) async {
    unawaited(checkRemote(d, now: now));
    if (_busy) return;
    _busy = true;
    try {
      final s = d.settings;
      if (!s.alertsOn) {
        if (_scheduled != '' && await notify.notifyDaily('', null, s.alertHour)) _scheduled = '';
        return;
      }
      // مفيش علامة "اتبعت" إلا لو الإشعار فعلاً اتبعت (الإذن ممنوح)
      if (await notify.notifyPermission() != 'granted') return;
      final t = now ?? DateTime.now();
      var changed = false;

      // الحد الأقصى: مرة واحدة
      final highIds = {for (final p in d.products) if (p.isHigh) p.id};
      for (final id in _maxSent.where((id) => !highIds.contains(id)).toList()) {
        _maxSent.remove(id);
        changed = true;
      }
      for (final p in d.products) {
        if (p.isHigh && !_maxSent.contains(p.id)) {
          _maxSent.add(p.id);
          changed = true;
          await notify.notifyShow(
            'وصل للحد الأقصى: ${p.name}',
            'المخزون ${p.stockText} (الحد الأقصى ${limitText(p, p.maxStock)})',
            'max-${p.id}',
          );
        }
      }

      // الحد الأدنى: إشعار فوري أول ما الصنف يوصل للحد
      final lowIds = {for (final p in d.lowProducts) p.id};
      for (final id in _minSent.where((id) => !lowIds.contains(id)).toList()) {
        _minSent.remove(id);
        changed = true;
      }
      final newLow = [for (final p in d.lowProducts) if (!_minSent.contains(p.id)) p];
      for (final p in newLow) {
        _minSent.add(p.id);
        changed = true;
      }
      for (final p in newLow.take(6)) {
        await notify.notifyShow(
          'وصل للحد الأدنى: ${p.name}',
          'المتبقي ${p.stockText} (الحد الأدنى ${limitText(p, p.minStock)})',
          'min-${p.id}',
        );
      }

      // ملخص يومي مجدول بيوصل حتى لو التطبيق مقفول
      final summary = d.lowProducts.isEmpty
          ? null
          : d.lowProducts.take(5).map((p) => '${p.name}: ${p.stockText}').join('، ') +
              (d.lowProducts.length > 5 ? ' و ${d.lowProducts.length - 5} تانيين' : '');
      final key = summary == null ? '' : '${s.alertHour}|$summary';
      if (_scheduled != key && await notify.notifyDaily('أصناف تحت الحد الأدنى', summary, s.alertHour)) {
        _scheduled = key;
      }

      // الحد الأدنى: كل يوم بعد الساعة المحددة
      final today = '${t.year}-${t.month}-${t.day}';
      if (t.hour >= s.alertHour && _lastMinDay != today) {
        _lastMinDay = today;
        changed = true;
        final low = d.lowProducts;
        for (final p in low.take(6)) {
          await notify.notifyShow(
            'وصل للحد الأدنى: ${p.name}',
            'المتبقي ${p.stockText} (الحد الأدنى ${limitText(p, p.minStock)})',
            'min-${p.id}',
          );
        }
        if (low.length > 6) {
          await notify.notifyShow('أصناف أخرى وصلت للحد الأدنى', 'و ${low.length - 6} أصناف تانية، افتح التطبيق لعرضها', 'min-more');
        }
      }
      if (changed) await _persist();
    } finally {
      _busy = false;
    }
  }

  Future<String> permission() => notify.notifyPermission();
  Future<String> requestPermission() => notify.notifyRequest();
  Future<void> test() => notify.notifyShow('تجربة الإشعارات', 'الإشعارات شغالة تمام ✅', 'test');
}
