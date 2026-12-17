import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alerts.dart';
import 'auth.dart';
import 'config.dart';
import 'core/format.dart' show num2;
import 'core/models.dart';
import 'core/pos_data.dart';
import 'push.dart';
import 'sync.dart';

const _dataKey = 'khalifa_pos_data_v1';

class PosStore extends ChangeNotifier implements SyncHost {
  PosStore._(this._prefs, this.data, this.loadError);

  /// تحميل البيانات المحفوظة (أو بيانات فاضية لو أول تشغيل).
  static Future<PosStore> load({AuthService? auth}) async {
    final prefs = await SharedPreferences.getInstance();
    PosData data;
    String? error;
    final raw = prefs.getString(_dataKey);
    if (raw == null) {
      data = PosData.empty();
    } else {
      try {
        data = PosData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        data = PosData.empty();
        error = 'تعذّر قراءة البيانات المحفوظة، تم تحميل بيانات جديدة';
      }
    }
    final store = PosStore._(prefs, data, error);
    store.auth = auth;
    if (auth != null && !offlineMode) store.sync = SyncEngine(prefs, auth, store);
    // المستخدم المحفوظ من آخر دخول (بيشتغل من غير نت)، وبنراجعه مع السيرفر في الخلفية.
    store.user = auth?.restoreUser();
    if (store.user != null) {
      unawaited(store._verifyUser());
      store.sync?.start();
    }
    store._startAlerts();
    return store;
  }

  /// فحص التنبيهات كل دقيقة والتطبيق مفتوح.
  void _startAlerts() {
    unawaited(alerts.check(data));
    _syncPush();
    _alertTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(alerts.check(data));
      _syncPush();
    });
  }

  /// تسجيل الجهاز لاستقبال Push لما المستخدم يكون داخل والتنبيهات شغالة (أندرويد بس، ورخيصة لو مفيش تغيير).
  void _syncPush() => unawaited(syncPush(user != null && data.settings.alertsOn));

  /// حفظ البيانات في التخزين المحلي للمتصفح.
  Future<void> _save() async {
    try {
      await _prefs.setString(_dataKey, jsonEncode(data.toJson()));
      if (saveError != null) {
        saveError = null;
        notifyListeners();
      }
    } catch (_) {
      saveError = 'تعذّر حفظ البيانات، تأكد من مساحة التخزين';
      notifyListeners();
    }
  }

  final SharedPreferences _prefs;
  late final AlertEngine alerts = AlertEngine(_prefs, canSend: () => false); // Push بعيد متوقف على Spark
  Timer? _alertTimer;
  @override
  PosData data;
  String? loadError;
  String? saveError;
  @override
  AppUser? user;
  AuthService? auth;

  /// مزامنة بيانات المحل مع Firestore (null لو Firebase مش متوصل).
  SyncEngine? sync;

  /// بيانات اتغيّرت من السيرفر (بتناديها المزامنة).
  @override
  void remoteApplied() {
    _trimCart();
    notifyListeners();
    unawaited(_save());
    unawaited(alerts.check(data));
  }

  T mutate<T>(T Function(PosData d) action) {
    data.actor = user?.username ?? '';
    data.actorIsManager = user?.isManager ?? false;
    final result = action(data);
    _trimCart();
    sync?.capture();
    notifyListeners();
    _save();
    unawaited(alerts.check(data));
    _syncPush();
    return result;
  }

  // ---------- السلة ----------
  /// بنود السلة. كل بند = منتج + طريقة بيع، فنفس المنتج ممكن يظهر مرتين (شيكارة وكيلو).
  final List<CartLine> cart = [];
  int _lineSeq = 0;

  CartLine? _lineById(int id) {
    for (final l in cart) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// الكمية المحجوزة في السلة من مخزون منتج (بوحدة التخزين: قطعة / متر / كجم).
  double reservedStock(int productId, {int? exceptLine}) => cart
      .where((l) => l.productId == productId && l.id != exceptLine)
      .fold<double>(0, (a, l) => a + l.stockUse);

  void _ensureStock(Product p, double needed) {
    if (needed > p.stock + 0.0001) throw PosException('الكمية غير كافية في المخزن');
  }

  void _trimCart() {
    final left = <int, double>{};
    for (final l in cart.toList()) {
      final p = data.product(l.productId);
      if (p == null) {
        cart.remove(l);
        continue;
      }
      final remaining = left[p.id] ?? p.stock;
      if (remaining <= 0) {
        cart.remove(l);
        continue;
      }
      if (l.stockUse > remaining + 0.0001) {
        final q = l.stockFactor != 1
            ? (l.stockFactor > 0 ? (remaining / l.stockFactor + 0.0000001).floorToDouble() : 0.0)
            : money(remaining);
        if (q <= 0) {
          cart.remove(l);
          continue;
        }
        l.quantity = q;
      }
      left[p.id] = money(remaining - l.stockUse);
    }
  }

  /// تغيير كمية بند، والصفر أو أقل يحذفه.
  void setLineQuantity(int lineId, double quantity) {
    final l = _lineById(lineId);
    if (l == null) return;
    if (quantity <= 0) {
      cart.remove(l);
    } else {
      final q = money(quantity);
      if (!l.quantityOk(q)) {
        throw PosException(l.soldAs == soldPack ? 'الكمية دي مينفعش (لازم تطلع قطع كاملة)' : 'الكمية لازم تكون رقم صحيح');
      }
      final p = data.product(l.productId);
      if (p == null) {
        cart.remove(l);
      } else {
        final use = q * l.stockFactor;
        _ensureStock(p, reservedStock(p.id, exceptLine: l.id) + use);
        l.quantity = q;
      }
    }
    notifyListeners();
  }

  void removeLine(int lineId) => setLineQuantity(lineId, 0);

  /// إضافة قطعة (أو متر أو كيلو) واحدة لمنتج مش بالشيكارة.
  void addToCart(int productId) {
    final p = data.product(productId);
    if (p == null) return;
    if (p.isBulk) throw PosException('حدد الوزن أو عدد العبوات أولاً');
    if (p.hasUnits) {
      addUnitLine(p, p.sellUnits.first, 1);
      return;
    }
    final soldAs = p.isMeter ? soldMeter : (p.isKilo ? soldKilo : soldUnit);
    _ensureStock(p, reservedStock(p.id) + 1);
    final existing = cart.where((l) => l.productId == p.id && l.soldAs == soldAs).firstOrNull;
    if (existing != null) {
      existing.quantity = money(existing.quantity + 1);
    } else {
      cart.add(
        CartLine(
          id: ++_lineSeq,
          productId: p.id,
          soldAs: soldAs,
          quantity: 1,
          unitPrice: p.sellPrice,
          unitCost: p.buyPrice,
        ),
      );
    }
    notifyListeners();
  }

  /// إضافة بند بوحدة بيع معيّنة من وحدات المنتج (قاروصة / علبة / سيجارة).
  /// [unit] معاملها 1 = الوحدة الأساسية.
  void addUnitLine(Product p, SellUnit unit, double qty) {
    if (!qty.isFinite || qty <= 0) throw PosException('ادخل كمية صحيحة');
    qty = money(qty);
    // القطع بتتباع أعداد صحيحة، والعلبة/القاروصة تقبل نص وربع بشرط يطلع عدد قطع كامل
    final use = qty * unit.factor;
    if ((use - use.roundToDouble()).abs() > 0.000001) {
      throw PosException(unit.isBase
          ? 'ادخل كمية صحيحة (عدد صحيح)'
          : 'الكمية دي مينفعش بـ${unit.name} (لازم تطلع قطع كاملة: ${num2(unit.factor)} ${p.unitName} في ال${unit.name})');
    }
    _ensureStock(p, reservedStock(p.id) + qty * unit.factor);
    final soldAs = unit.isBase ? soldUnit : soldPack;
    final existing = cart
        .where((l) => l.productId == p.id && l.soldAs == soldAs && l.stockFactor == unit.factor && l.note.isEmpty)
        .firstOrNull;
    if (existing != null) {
      existing.quantity = money(existing.quantity + qty);
    } else {
      cart.add(
        CartLine(
          id: ++_lineSeq,
          productId: p.id,
          soldAs: soldAs,
          quantity: qty,
          unitPrice: unit.price,
          unitCost: unit.cost,
          factor: unit.isBase ? 1 : unit.factor,
          unitLabel: unit.name,
        ),
      );
    }
    notifyListeners();
  }

  /// تغيير وحدة بند في السلة (مثلاً من علبة لقاروصة) مع الاحتفاظ بنفس العدد.
  void changeLineUnit(int lineId, SellUnit unit) {
    final l = _lineById(lineId);
    if (l == null) return;
    final p = data.product(l.productId);
    if (p == null) return;
    final idx = cart.indexOf(l);
    final useQ = l.quantity * unit.factor;
    if ((useQ - useQ.roundToDouble()).abs() > 0.000001) {
      throw PosException('الكمية ${num2(l.quantity)} مينفعش تتحول لـ${unit.name} (لازم تطلع قطع كاملة)');
    }
    final reserved = reservedStock(p.id, exceptLine: l.id);
    _ensureStock(p, reserved + l.quantity * unit.factor);
    final soldAs = unit.isBase ? soldUnit : soldPack;
    cart[idx] = CartLine(
      id: l.id,
      productId: p.id,
      soldAs: soldAs,
      quantity: l.quantity,
      unitPrice: unit.price,
      unitCost: unit.cost,
      factor: unit.isBase ? 1 : unit.factor,
      unitLabel: unit.name,
    );
    // لو فيه بند تاني بنفس الوحدة ندمجهم
    final other = cart.where((x) => x.id != l.id && x.productId == p.id && x.soldAs == soldAs && x.stockFactor == unit.factor && x.note.isEmpty).firstOrNull;
    if (other != null) {
      other.quantity = money(other.quantity + l.quantity);
      cart.removeAt(idx);
    }
    notifyListeners();
  }

  /// إضافة بند بالكيلو أو بالشيكارة. [unitPrice] للبيع بالمبلغ (سعر كيلو محسوب).
  void addBulkLine(
    Product p,
    String soldAs,
    double qty, {
    double? unitPrice,
    String note = '',
  }) {
    if (!qty.isFinite || qty <= 0) throw PosException('ادخل كمية صحيحة');
    final bag = soldAs == soldBag;
    final use = bag ? qty * p.bagWeightKg : qty;
    _ensureStock(p, reservedStock(p.id) + use);
    final existing = (unitPrice == null && note.isEmpty)
        ? cart.where((l) => l.productId == p.id && l.soldAs == soldAs && l.note.isEmpty).firstOrNull
        : null;
    if (existing != null) {
      existing.quantity = money(existing.quantity + qty);
    } else {
      cart.add(
        CartLine(
          id: ++_lineSeq,
          productId: p.id,
          soldAs: soldAs,
          quantity: money(qty),
          unitPrice: unitPrice ?? (bag ? p.bagPrice : p.sellPrice),
          unitCost: bag ? p.bagCost : p.buyPrice,
          bagWeightKg: bag ? p.bagWeightKg : 0,
          note: note,
        ),
      );
    }
    notifyListeners();
  }

  double get cartTotal => money(cart.fold<double>(0, (a, l) => a + l.lineTotal));
  double get cartProfit => money(cart.fold<double>(0, (a, l) => a + l.lineTotal - l.unitCost * l.quantity));

  /// عدد بنود السلة.
  int get cartCount => cart.length;

  /// معاينة الفاتورة قبل الحفظ: ما بتغيّر مخزون ولا بتمسح السلة.
  Sale previewCheckout({
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String paymentMethod = '',
    String note = '',
  }) =>
      data.previewSale(
        cart,
        discount: discount,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        paid: paid,
        cashier: user?.username ?? '',
        paymentMethod: paymentMethod,
        note: note,
      );

  Sale checkout({
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String paymentMethod = '',
    String note = '',
  }) {
    final sale = mutate(
      (d) => d.completeSale(
        List.of(cart),
        discount: discount,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        paid: paid,
        cashier: user?.username ?? '',
        paymentMethod: paymentMethod,
        note: note,
      ),
    );
    cart.clear();
    notifyListeners();
    return sale;
  }

  // ---------- المستخدمين ----------
  static String _hash(String password, String salt) {
    var bytes = utf8.encode('$salt:$password');
    for (var i = 0; i < 5000; i++) {
      bytes = Uint8List.fromList(sha256.convert(bytes).bytes);
    }
    return base64Encode(bytes);
  }

  /// [password] فاضي عند التعديل = الاحتفاظ بكلمة المرور القديمة.
  void saveUser({
    AppUser? existing,
    required String name,
    required String password,
    required String role,
  }) {
    if (existing == null && password.isEmpty) throw PosException('ادخل كلمة المرور');
    if (password.isNotEmpty && password.length < 4) throw PosException('كلمة المرور 4 حروف على الأقل');
    var salt = existing?.salt ?? '';
    var hash = existing?.hash ?? '';
    if (password.isNotEmpty) {
      final r = Random.secure();
      salt = base64Encode(List.generate(16, (_) => r.nextInt(256)));
      hash = _hash(password, salt);
    }
    mutate((d) {
      final u = AppUser(
        id: existing?.id ?? d.newId(),
        username: name.trim(),
        role: role,
        salt: salt,
        hash: hash,
      );
      d.saveUser(u);
      if (user?.id == u.id) user = u;
    });
  }

  /// تسجيل الدخول عن طريق Firebase Auth (إيميل المدير أو اسم مستخدم الموظف).
  Future<void> signIn(String identifier, String password) async {
    final a = auth;
    if (a == null) throw PosException('خدمة تسجيل الدخول غير متاحة');
    user = await a.signIn(identifier, password);
    sync?.start();
    notifyListeners();
    _syncPush();
  }

  /// إنشاء حساب المدير الأول (نسخة الأوفلاين) ودخوله علطول.
  Future<void> setupManager(String username, String password) async {
    final a = auth;
    if (a == null) throw PosException('خدمة تسجيل الدخول غير متاحة');
    user = await a.setupManager(username, password);
    notifyListeners();
  }

  /// مراجعة الحساب مع السيرفر: لو اتوقف أو اتشال بنخرّج المستخدم.
  Future<void> _verifyUser() async {
    final a = auth;
    if (a == null) return;
    final r = await a.verify();
    if (r.revoked) {
      logout();
    } else if (r.user != null && user != null) {
      user = r.user;
      notifyListeners();
    }
  }

  void logout() {
    sync?.stop();
    user = null;
    cart.clear();
    notifyListeners();
    final a = auth;
    if (a != null) unawaited(_signOut(a));
  }

  /// نلغي تسجيل الجهاز للإشعارات وإحنا لسه داخلين (محتاج الجلسة)، وبعدين نخرّج.
  Future<void> _signOut(AuthService a) async {
    try {
      await syncPush(false);
    } catch (_) {}
    await a.signOut();
  }

  /// تفريغ السلة من غير تسجيل خروج (بعد استرجاع نسخة أو مسح البيانات المحلية).
  void _resetCart() {
    cart.clear();
    notifyListeners();
  }

  // ---------- النسخ الاحتياطي ----------
  String exportBackup() => jsonEncode(data.toJson());

  /// [keepSettings]: يسترجع كل الداتا (أصناف، فواتير، مرتجعات، عملاء...) ويسيب إعدادات المحل الحالية زي ما هي.
  Future<void> restoreBackup(String raw, {bool keepSettings = false}) async {
    final PosData parsed;
    try {
      parsed = PosData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      throw PosException('ملف النسخة الاحتياطية غير صالح');
    }
    if (keepSettings) parsed.settings = data.settings;
    final s = sync;
    if (s != null && s.enabled) {
      // المزامنة شغالة: المدير بس. بنمسح السيرفر وبعدها النسخة بتترفع كأنها بيانات جديدة، وباقي الأجهزة تسحبها.
      if (user?.isManager != true) throw PosException('المدير بس يقدر يسترجع نسخة والمزامنة شغالة');
      await s.wipeServer();
      data = PosData.empty();
      s.afterLocalWipe(); // اللقطة بتبقى فاضية، فالنسخة المسترجعة بتتحسب كلها تغييرات جديدة
      data = parsed;
      s.recoverCountersAfterRestore();
      _resetCart();
      s.capture();
      notifyListeners();
      await _save();
      return;
    }
    data = parsed;
    _resetCart();
    await _save();
  }

  Future<void> clearAll() async {
    final s = sync;
    if (s != null && s.enabled) {
      // المزامنة شغالة: المدير بس يمسح من السيرفر والجهاز ده، وباقي الأجهزة تسحب من السيرفر
      if (user?.isManager != true) throw PosException('المدير بس يقدر يمسح كل البيانات');
      await s.wipeServer();
      final old = data.settings;
      data = PosData.empty();
      data.settings
        ..darkMode = old.darkMode
        ..storeName = old.storeName
        ..thanksText = old.thanksText
        ..storeAddress = old.storeAddress
        ..storePhone = old.storePhone
        ..companyLine = old.companyLine
        ..storeLogo = old.storeLogo
        ..alertsOn = old.alertsOn
        ..alertHour = old.alertHour;
      _resetCart();
      s.afterLocalWipe();
      await _save();
      return;
    }
    await _prefs.remove(_dataKey);
    data = PosData.empty();
    _resetCart();
  }
}
