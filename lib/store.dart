import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:shared_preferences/shared_preferences.dart';

import 'alerts.dart';
import 'auth.dart';
import 'core/format.dart' show num2;
import 'core/models.dart';
import 'core/pos_data.dart';
import 'push.dart';
import 'sync.dart';

const _legacyDataKey = 'khalifa_pos_data_v1';
const _dataKeyPrefix = 'khalifa_pos_data_v2_';
const _legacyDataMigratedToKey = 'khalifa_pos_data_legacy_migrated_to';

String _dataKeyForShop(String? shopId) => shopId == null || shopId.isEmpty
    ? _legacyDataKey
    : '$_dataKeyPrefix${Uri.encodeComponent(shopId)}';

/// بيانات العميل والدفع اللي في سلة البيع الحالية.
///
/// بنحتفظ بيها في الـ store مش في الشاشة بس، علشان فتح فاتورة قديمة للتعديل
/// ما يضيّعش الفاتورة الجديدة اللي الكاشير كان بيكتبها، والتنقل بين التبويبات
/// ما يمسحش العميل والخصم والمدفوع.
class InvoiceDraft {
  InvoiceDraft({
    this.customerId,
    this.customerName = '',
    this.customerPhone = '',
    this.credit = false,
    this.discountText = '',
    this.paidText = '',
    this.paymentMethod = 'نقدي',
    this.note = '',
  });

  int? customerId;
  String customerName, customerPhone;
  bool credit;
  String discountText, paidText, paymentMethod, note;

  InvoiceDraft copy() => InvoiceDraft(
    customerId: customerId,
    customerName: customerName,
    customerPhone: customerPhone,
    credit: credit,
    discountText: discountText,
    paidText: paidText,
    paymentMethod: paymentMethod,
    note: note,
  );

  void assign(InvoiceDraft other) {
    customerId = other.customerId;
    customerName = other.customerName;
    customerPhone = other.customerPhone;
    credit = other.credit;
    discountText = other.discountText;
    paidText = other.paidText;
    paymentMethod = other.paymentMethod;
    note = other.note;
  }

  void reset() => assign(InvoiceDraft());
}

class PosStore extends ChangeNotifier
    with WidgetsBindingObserver
    implements SyncHost {
  PosStore._(this._prefs, this.data, this.loadError, this._dataShopId);

  /// نسخة اختبار من غير مؤقتات أو مزامنة أو تسجيل دخول.
  PosStore.forTest(this._prefs, this.data, {this.user})
    : loadError = null,
      _dataShopId = null;

  static ({PosData data, String? error}) _readData(
    SharedPreferences prefs,
    String? shopId,
  ) {
    final key = _dataKeyForShop(shopId);
    var raw = prefs.getString(key);
    if (raw == null && key != _legacyDataKey) {
      // ترحيل بيانات النسخ القديمة مرة واحدة بس، وللمحل اللي كانت مربوطة بيه.
      final migratedTo = prefs.getString(_legacyDataMigratedToKey);
      var legacyShopMatches = migratedTo == null || migratedTo == shopId;
      if (legacyShopMatches && migratedTo == null) {
        try {
          final legacySync = prefs.getString('khalifa_sync_v1');
          if (legacySync != null) {
            final legacyShop =
                (jsonDecode(legacySync) as Map<String, dynamic>)['shop'];
            if (legacyShop != null && legacyShop != shopId)
              legacyShopMatches = false;
          }
        } catch (_) {}
      }
      if (legacyShopMatches) {
        raw = prefs.getString(_legacyDataKey);
        if (raw != null) {
          unawaited(prefs.setString(key, raw));
          unawaited(prefs.setString(_legacyDataMigratedToKey, shopId!));
        }
      }
    }
    if (raw == null) return (data: PosData.empty(), error: null);
    try {
      return (
        data: PosData.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        error: null,
      );
    } catch (_) {
      return (
        data: PosData.empty(),
        error: 'تعذّر قراءة البيانات المحفوظة، تم تحميل بيانات جديدة',
      );
    }
  }

  /// تحميل بيانات المحل الحالي (أو بيانات فاضية لو أول تشغيل).
  ///
  /// البيانات المحلية منفصلة لكل shopId، ففتح حساب محل تاني على نفس الجهاز
  /// أو المتصفح ما يخلطش بيانات المحلين ولا يرفع طابور محل تحت حساب محل تاني.
  static Future<PosStore> load({AuthService? auth}) async {
    final prefs = await SharedPreferences.getInstance();
    final shopId = auth?.cachedShopId;
    final loaded = _readData(prefs, shopId);
    final store = PosStore._(prefs, loaded.data, loaded.error, shopId);
    store.auth = auth;
    WidgetsBinding.instance.addObserver(store);
    if (auth != null) store.sync = SyncEngine(prefs, auth, store);
    // المستخدم المحفوظ من آخر دخول (بيشتغل من غير نت)، وبنراجعه مع السيرفر في الخلفية.
    store.user = auth?.restoreUser();
    if (store.user != null) {
      store.sync?.start();
      unawaited(store._verifyUser());
    }
    store._startAlerts();
    return store;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      sync?.setForeground(true);
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // مفيش سحب دوري والتطبيق في الخلفية، علشان ما ناكلش قراءات على الفاضي.
      sync?.setForeground(false);
    }
  }

  Future<void> _switchDataShop(String? shopId) async {
    if (shopId == _dataShopId) return;
    await _save();
    final loaded = _readData(_prefs, shopId);
    data = loaded.data;
    loadError = loaded.error;
    _dataShopId = shopId;
    _resetInvoiceFormState();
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
  void _syncPush() =>
      unawaited(syncPush(user != null && data.settings.alertsOn));

  /// حفظ البيانات في التخزين المحلي للمتصفح.
  Future<void> _save() async {
    try {
      await _prefs.setString(
        _dataKeyForShop(_dataShopId),
        jsonEncode(data.toJson()),
      );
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
  String? _dataShopId;
  late final AlertEngine alerts = AlertEngine(
    _prefs,
    canSend: () => false,
  ); // Push بعيد متوقف على Spark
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

  /// تثبيت هوية منفّذ العملية قبل أي تغيير، علشان سجل النشاط ينسبها لصاحبها
  /// الحقيقي حتى لو مدير تاني فتح السجل بعدها أو العملية اتزامنت من جهاز تاني.
  void _stampActor() {
    data.actor = user?.username ?? '';
    data.actorUid =
        auth?.currentUid ?? (user == null ? '' : 'local:${user!.id}');
    data.actorRole = user?.role ?? '';
    data.actorIsManager = user?.isManager ?? false;
  }

  T mutate<T>(T Function(PosData d) action) {
    _stampActor();
    final result = action(data);
    _trimCart();
    sync?.capture();
    notifyListeners();
    _save();
    unawaited(alerts.check(data));
    _syncPush();
    return result;
  }

  // ---------- السلة وشبكة المنتجات ----------
  /// بنود السلة. كل بند = منتج + طريقة بيع، فنفس المنتج ممكن يظهر مرتين (شيكارة وكيلو).
  final List<CartLine> cart = [];
  int _lineSeq = 0;

  /// بيانات العميل والدفع في سلة البيع الحالية.
  final InvoiceDraft invoiceDraft = InvoiceDraft();

  /// بيتغير لما نموذج السلة يتبدل كله (فتح تعديل / إلغاء / حفظ)، فالشاشة تعيد
  /// بناء خاناتها من [invoiceDraft]. الكتابة العادية ما بتغيّروش.
  int invoiceDraftVersion = 0;

  int? _editingSaleNumber;
  Sale? _editingOriginal;
  List<CartLine>? _preEditCart;
  InvoiceDraft? _preEditDraft;

  bool get isEditingSale => _editingSaleNumber != null;
  int? get editingSaleNumber => _editingSaleNumber;
  Sale? get editingSale => _editingOriginal;

  void updateInvoiceDraft(InvoiceDraft draft) => invoiceDraft.assign(draft);

  void _replaceInvoiceDraft(InvoiceDraft draft) {
    invoiceDraft.assign(draft);
    invoiceDraftVersion++;
  }

  void _resetInvoiceFormState() {
    _editingSaleNumber = null;
    _editingOriginal = null;
    _preEditCart = null;
    _preEditDraft = null;
    cart.clear();
    _replaceInvoiceDraft(InvoiceDraft());
  }

  /// كمية الفاتورة الأصلية لكل منتج أثناء التعديل. دي كانت اتخصمت من المخزون
  /// وقت البيع، فهي متاحة لإعادة استخدامها في نفس الفاتورة.
  Map<int, double> get _editingStockAllowance {
    final allowance = <int, double>{};
    for (final it in _editingOriginal?.items ?? const <SaleItem>[]) {
      allowance[it.productId] = (allowance[it.productId] ?? 0) + it.stockUse;
    }
    return allowance;
  }

  double availableStockFor(int productId) =>
      (data.product(productId)?.stock ?? 0) +
      (_editingStockAllowance[productId] ?? 0);

  double customerDebtForForm(int customerId) =>
      data.customerDebt(customerId, excludeSaleNumber: _editingSaleNumber);

  /// فتح فاتورة موجودة كاملة في شبكة المنتجات والسلة للتعديل.
  ///
  /// لو فيه فاتورة جديدة لسه بتتكتب، بنحتفظ بسلة وبياناتها ونرجّعهم بعد
  /// حفظ التعديل أو إلغائه، فالتعديل ما يضيّعش شغل الكاشير الحالي.
  void beginEditSale(Sale sale) {
    if (_editingSaleNumber == sale.number) return;
    _stampActor();
    data.assertCanEditSale(sale.number);
    final current = data.sales.firstWhere((s) => s.number == sale.number);
    if (!isEditingSale) {
      _preEditCart = [for (final l in cart) l.copy()];
      _preEditDraft = invoiceDraft.copy();
    }
    _editingSaleNumber = current.number;
    _editingOriginal = current;
    cart
      ..clear()
      ..addAll([
        for (final it in current.items)
          CartLine(
            id: ++_lineSeq,
            productId: it.productId,
            soldAs: it.soldAs,
            quantity: it.quantity,
            unitPrice: it.sellPrice,
            unitCost: it.buyPrice,
            bagWeightKg: it.bagWeightKg,
            unitLabel: it.unitLabel,
            note: it.note,
            productName: it.name,
            partNo: it.partNo,
            warrantyDays: it.warrantyDays,
          ),
      ]);
    _replaceInvoiceDraft(
      InvoiceDraft(
        customerId: current.customerId,
        customerName: current.customerName,
        customerPhone: current.customerPhone,
        credit: current.isCredit,
        discountText: current.discount > 0 ? num2(current.discount) : '',
        paidText: current.paidAmount == null ? '' : num2(current.paidAmount!),
        paymentMethod: current.paymentMethod.isEmpty
            ? 'نقدي'
            : current.paymentMethod,
        note: current.note,
      ),
    );
    notifyListeners();
  }

  void _restorePreEditForm() {
    final previousCart = _preEditCart ?? const <CartLine>[];
    final previousDraft = _preEditDraft ?? InvoiceDraft();
    _editingSaleNumber = null;
    _editingOriginal = null;
    _preEditCart = null;
    _preEditDraft = null;
    cart
      ..clear()
      ..addAll([for (final l in previousCart) l.copy()]);
    _replaceInvoiceDraft(previousDraft);
    _trimCart();
  }

  /// إلغاء تعديل الفاتورة ورجوع سلة الفاتورة الجديدة زي ما كانت.
  void cancelEditSale() {
    if (!isEditingSale) return;
    _restorePreEditForm();
    notifyListeners();
  }

  Sale previewEditedSale({
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String paymentMethod = '',
    String note = '',
  }) {
    final number = _editingSaleNumber;
    if (number == null) throw PosException('مفيش فاتورة مفتوحة للتعديل');
    _stampActor();
    return data.previewReplaceSale(
      number,
      cart,
      discount: discount,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      paid: paid,
      paymentMethod: paymentMethod,
      note: note,
    );
  }

  Sale saveEditedSale({
    double discount = 0,
    int? customerId,
    String customerName = '',
    String customerPhone = '',
    double? paid,
    String paymentMethod = '',
    String note = '',
  }) {
    final number = _editingSaleNumber;
    if (number == null) throw PosException('مفيش فاتورة مفتوحة للتعديل');
    final sale = mutate(
      (d) => d.replaceSale(
        number,
        List.of(cart),
        discount: discount,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        paid: paid,
        paymentMethod: paymentMethod,
        note: note,
      ),
    );
    _restorePreEditForm();
    notifyListeners();
    return sale;
  }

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
    if (needed > availableStockFor(p.id) + 0.0001)
      throw PosException('الكمية غير كافية في المخزن');
  }

  void _trimCart() {
    final left = <int, double>{};
    for (final l in cart.toList()) {
      final remaining = left[l.productId] ?? availableStockFor(l.productId);
      if (remaining <= 0) {
        cart.remove(l);
        continue;
      }
      if (l.stockUse > remaining + 0.0001) {
        final q = l.soldAs == soldBag
            ? (l.bagWeightKg > 0
                  ? (remaining / l.bagWeightKg).floorToDouble()
                  : 0.0)
            : money(remaining);
        if (q <= 0 || !l.quantityOk(q)) {
          cart.remove(l);
          continue;
        }
        l.quantity = q;
      }
      left[l.productId] = money(remaining - l.stockUse);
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
        throw PosException('الكمية لازم تكون رقم صحيح');
      }
      final use = l.soldAs == soldBag ? q * l.bagWeightKg : q;
      if (reservedStock(l.productId, exceptLine: l.id) + use >
          availableStockFor(l.productId) + 0.0001) {
        throw PosException('الكمية غير كافية في المخزن');
      }
      l.quantity = q;
    }
    notifyListeners();
  }

  void removeLine(int lineId) => setLineQuantity(lineId, 0);

  /// إضافة قطعة (أو متر أو كيلو) واحدة لمنتج مش بالشيكارة.
  void addToCart(int productId) {
    final p = data.product(productId);
    if (p == null) return;
    if (p.isBulk) throw PosException('حدد الوزن أو عدد الشكائر أولاً');
    final soldAs = p.isMeter ? soldMeter : (p.isKilo ? soldKilo : soldUnit);
    _ensureStock(p, reservedStock(p.id) + 1);
    final existing = cart
        .where((l) => l.productId == p.id && l.soldAs == soldAs)
        .firstOrNull;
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
          unitLabel: p.labelFor(soldAs),
          productName: p.name,
          partNo: p.partNo,
          warrantyDays: p.warrantyDays,
        ),
      );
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
        ? cart
              .where(
                (l) =>
                    l.productId == p.id && l.soldAs == soldAs && l.note.isEmpty,
              )
              .firstOrNull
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
          unitLabel: p.labelFor(soldAs),
          note: note,
          productName: p.name,
          partNo: p.partNo,
          warrantyDays: p.warrantyDays,
        ),
      );
    }
    notifyListeners();
  }

  double get cartTotal =>
      money(cart.fold<double>(0, (a, l) => a + l.lineTotal));
  double get cartProfit => money(
    cart.fold<double>(0, (a, l) => a + l.lineTotal - l.unitCost * l.quantity),
  );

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
  }) => data.previewSale(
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
    if (isEditingSale)
      throw PosException(
        'فيه فاتورة مفتوحة للتعديل، احفظ التعديل أو ألغه الأول',
      );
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
    invoiceDraft.reset();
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
    if (existing == null && password.isEmpty)
      throw PosException('ادخل كلمة المرور');
    if (password.isNotEmpty && password.length < 4)
      throw PosException('كلمة المرور 4 حروف على الأقل');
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
    sync?.stop();
    user = await a.signIn(identifier, password);
    await _switchDataShop(a.cachedShopId);
    sync?.start();
    notifyListeners();
    _syncPush();
  }

  /// مراجعة الحساب مع السيرفر: لو اتوقف أو اتشال بنخرّج المستخدم.
  Future<void> _verifyUser() async {
    final a = auth;
    if (a == null) return;
    final r = await a.verify();
    if (r.revoked) {
      logout();
    } else if (r.user != null && user != null) {
      final roleChanged = r.user!.isManager != user!.isManager;
      final shopChanged = a.cachedShopId != _dataShopId;
      if (roleChanged || shopChanged) sync?.stop();
      user = r.user;
      if (shopChanged) await _switchDataShop(a.cachedShopId);
      if (roleChanged || shopChanged) {
        sync?.start();
      } else {
        unawaited(sync?.syncNow(forcePull: true) ?? Future<void>.value());
      }
      notifyListeners();
    }
  }

  void logout() {
    sync?.stop();
    user = null;
    _resetInvoiceFormState();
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
    _resetInvoiceFormState();
    notifyListeners();
  }

  // ---------- النسخ الاحتياطي ----------
  String exportBackup() => jsonEncode(data.toJson());

  Future<void> restoreBackup(String raw) async {
    if (user != null && user!.isManager != true) {
      throw PosException('المدير بس يقدر يسترجع نسخة احتياطية');
    }
    final PosData parsed;
    try {
      parsed = PosData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      throw PosException('ملف النسخة الاحتياطية غير صالح');
    }
    final s = sync;
    if (s != null && s.enabled) {
      // المزامنة شغالة: المدير بس. بنمسح السيرفر وبعدها النسخة بتترفع كأنها بيانات جديدة، وباقي الأجهزة تسحبها.
      if (user?.isManager != true)
        throw PosException('المدير بس يقدر يسترجع نسخة والمزامنة شغالة');
      await s.wipeServer();
      data = PosData.empty();
      s.afterLocalWipe(); // اللقطة بتبقى فاضية، فالنسخة المسترجعة بتتحسب كلها تغييرات جديدة
      data = parsed;
      _resetCart();
      s.capture(forceSettings: true);
      notifyListeners();
      await _save();
      return;
    }
    data = parsed;
    _resetCart();
    await _save();
  }

  Future<void> clearAll() async {
    if (user != null && user!.isManager != true) {
      throw PosException('المدير بس يقدر يمسح كل البيانات');
    }
    final s = sync;
    if (s != null && s.enabled) {
      // المزامنة شغالة: المدير بس يمسح من السيرفر والجهاز ده، وباقي الأجهزة تسحب من السيرفر
      if (user?.isManager != true)
        throw PosException('المدير بس يقدر يمسح كل البيانات');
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
    await _prefs.remove(_dataKeyForShop(_dataShopId));
    data = PosData.empty();
    _resetCart();
  }
}
