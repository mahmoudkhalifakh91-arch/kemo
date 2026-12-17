import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../store.dart';
import 'people_screens.dart' show changeMyPasswordDialog;
import 'sync_card.dart';
import '../widgets.dart';
import '../core/pos_data.dart' show PosException;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _name = TextEditingController(
    text: widget.store.data.settings.storeName,
  );
  late final _thanks = TextEditingController(
    text: widget.store.data.settings.thanksText,
  );
  late final _address = TextEditingController(
    text: widget.store.data.settings.storeAddress,
  );
  late final _phone = TextEditingController(
    text: widget.store.data.settings.storePhone,
  );
  late final _company = TextEditingController(
    text: widget.store.data.settings.companyLine,
  );

  @override
  void dispose() {
    _name.dispose();
    _thanks.dispose();
    _address.dispose();
    _phone.dispose();
    _company.dispose();
    super.dispose();
  }

  bool get _isDesktop =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux);

  Future<void> _pickLogo() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'images',
          extensions: ['png', 'jpg', 'jpeg'],
          mimeTypes: ['image/png', 'image/jpeg'],
        ),
      ],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 500 * 1024) {
      toast(context, 'حجم الصورة لازم يكون أقل من 500 كيلوبايت', error: true);
      return;
    }
    widget.store.mutate((d) => d.settings.storeLogo = base64Encode(bytes));
  }

  Future<void> _export() async {
    try {
      final now = DateTime.now();
      final fileName = 'pos-backup-${now.year}-${now.month}-${now.day}.json';
      final raw = widget.store.exportBackup();
      final file = XFile.fromData(
        Uint8List.fromList(utf8.encode(raw)),
        mimeType: 'application/json',
        name: fileName,
      );
      if (kIsWeb) {
        await file.saveTo(fileName);
      } else if (_isDesktop) {
        final location = await getSaveLocation(suggestedName: fileName);
        if (location == null) return;
        await file.saveTo(location.path);
      } else {
        await Clipboard.setData(ClipboardData(text: raw));
        if (mounted) toast(context, 'تم نسخ البيانات، الصقها في ملف أو رسالة لنفسك');
        return;
      }
      if (mounted) toast(context, 'تم حفظ النسخة الاحتياطية');
    } catch (e) {
      if (mounted) toast(context, 'فشل التصدير: $e', error: true);
    }
  }

  Future<void> _restore() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'backup',
            extensions: ['json', 'txt'],
            mimeTypes: ['application/json', 'text/plain'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final raw = utf8.decode(await file.readAsBytes());
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('استرجاع نسخة'),
          content: const Text('سيتم استبدال البيانات الحالية (الأصناف والفواتير والمرتجعات والعملاء...). تحب تسترجع الإعدادات كمان ولا تسيب إعدادات المحل الحالية؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            OutlinedButton(onPressed: () => Navigator.pop(d, 'all'), child: const Text('كل شيء مع الإعدادات')),
            FilledButton(onPressed: () => Navigator.pop(d, 'data'), child: const Text('الداتا بدون الإعدادات')),
          ],
        ),
      );
      if (choice == null) return;
      await widget.store.restoreBackup(raw, keepSettings: choice == 'data');
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final logo = store.data.settings.storeLogo;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SectionTitle('بيانات المحل (تظهر في الفاتورة)'),
        field(_name, 'اسم المحل'),
        field(_thanks, 'رسالة الشكر'),
        field(_company, 'سطر فوق اسم المحل في الفاتورة (اختياري)'),
        field(_address, 'عنوان المحل (يظهر في آخر الفاتورة والكشف)'),
        field(_phone, 'رقم التواصل (يظهر في آخر الفاتورة والكشف)'),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: () {
              if (_name.text.trim().isEmpty) {
                toast(context, 'ادخل اسم المحل', error: true);
                return;
              }
              store.mutate((d) {
                d.settings.storeName = _name.text.trim();
                d.settings.thanksText = _thanks.text.trim();
                d.settings.storeAddress = _address.text.trim();
                d.settings.storePhone = _phone.text.trim();
                d.settings.companyLine = _company.text.trim();
              });
              toast(context, 'تم الحفظ');
            },
            child: const Text('حفظ'),
          ),
        ),
        const SectionTitle('لوجو المحل (علامة مائية في الفاتورة)'),
        if (logo.isNotEmpty) Center(child: Image.memory(base64Decode(logo), height: 100)),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: _pickLogo,
              child: const Text('اختيار صورة'),
            ),
            if (logo.isNotEmpty)
              TextButton(
                onPressed: () => store.mutate((d) => d.settings.storeLogo = ''),
                child: const Text('إزالة'),
              ),
          ],
        ),
        const SectionTitle('المزامنة مع Firebase'),
        SyncCard(store: store),
        const SectionTitle('تنبيهات المخزون'),
        _AlertSettings(store: store),
        const SectionTitle('النسخ الاحتياطي'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _export,
              icon: const Icon(Icons.upload),
              label: const Text('تصدير نسخة'),
            ),
            OutlinedButton.icon(
              onPressed: _restore,
              icon: const Icon(Icons.download),
              label: const Text('استرجاع نسخة'),
            ),
          ],
        ),
        if (store.auth != null && store.user != null) ...[
          const SectionTitle('الحساب'),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => changeMyPasswordDialog(context, store),
              icon: const Icon(Icons.key),
              label: const Text('تغيير كلمة المرور'),
            ),
          ),
        ],
        if (store.user?.isManager ?? true) ...[
          const SectionTitle('البيانات التجريبية'),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () async {
                final go = await confirm(
                  context,
                  'هيتم مسح الأصناف والعملاء التجريبيين اللي جم مع التطبيق (زي صنبور مياه وأسمنت بورتلاندي وأحمد محمد) '
                  'وأي عمليات عليهم. أصنافك وعملاءك الحقيقيين مش هيتأثروا. تكمل؟',
                );
                if (!go) return;
                final n = store.mutate((d) => d.removeDemoData());
                if (context.mounted) {
                  toast(context, n == 0 ? 'مفيش بيانات تجريبية' : 'تم مسح $n عنصر تجريبي');
                }
              },
              icon: const Icon(Icons.cleaning_services),
              label: const Text('حذف البيانات التجريبية'),
            ),
          ),
        ],
        const SectionTitle('منطقة الخطر'),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final synced = store.sync?.enabled == true;
              if (await confirm(
                context,
                synced
                    ? 'هل أنت متأكد؟ هيتم مسح كل بيانات المحل (الأصناف والفواتير والعملاء...) من السيرفر ومن الجهاز ده. '
                        'باقي الأجهزة لازم تعمل \"سحب كل البيانات من السيرفر\" من الإعدادات. العملية دي مفيهاش رجوع.'
                    : 'هل أنت متأكد؟ هذا سيمسح كل البيانات المخزنة.',
              )) {
                try {
                  await store.clearAll();
                  if (context.mounted) toast(context, 'تم مسح كل البيانات');
                } on PosException catch (e) {
                  if (context.mounted) toast(context, e.message, error: true);
                }
              }
            },
            child: const Text('مسح كل البيانات'),
          ),
        ),
      ],
    );
  }
}

/// إعدادات إشعارات المخزون (الحد الأقصى مرة واحدة، والحد الأدنى كل يوم في ساعة محددة).
class _AlertSettings extends StatefulWidget {
  const _AlertSettings({required this.store});
  final PosStore store;
  @override
  State<_AlertSettings> createState() => _AlertSettingsState();
}

class _AlertSettingsState extends State<_AlertSettings> {
  String _perm = '...';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final p = await widget.store.alerts.permission();
    if (mounted) setState(() => _perm = p);
  }

  Future<void> _ask() async {
    final p = await widget.store.alerts.requestPermission();
    if (!mounted) return;
    setState(() => _perm = p);
    if (p == 'granted') {
      await widget.store.alerts.test();
    } else if (p == 'denied') {
      toast(context, 'الإشعارات ممنوعة. فعّلها من إعدادات التطبيق أو المتصفح', error: true);
    }
  }

  String _hourLabel(int h) {
    final x = h % 12 == 0 ? 12 : h % 12;
    return '${arabicDigits('$x:00')} ${h < 12 ? 'ص' : 'م'}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store.data.settings;
    final status = switch (_perm) {
      'granted' => 'الإشعارات مسموحة ✅',
      'denied' => 'الإشعارات ممنوعة ❌',
      'default' => 'لسه ما سمحتش بالإشعارات',
      'unsupported' => 'الإشعارات غير مدعومة هنا (التنبيهات بتظهر جوه التطبيق بس)',
      _ => 'جاري الفحص...',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('تشغيل إشعارات المخزون'),
              value: s.alertsOn,
              onChanged: (v) => widget.store.mutate((d) => d.settings.alertsOn = v),
            ),
            dropdown<int>(
              label: 'ساعة إشعار الحد الأدنى اليومي',
              value: s.alertHour,
              items: [for (var h = 0; h < 24; h++) DropdownMenuItem(value: h, child: Text(_hourLabel(h)))],
              onChanged: (v) => widget.store.mutate((d) => d.settings.alertHour = v ?? 8),
            ),
            const SizedBox(height: 4),
            Text(status),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _ask,
                  icon: const Icon(Icons.notifications_active),
                  label: const Text('السماح بالإشعارات وتجربتها'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'الحد الأقصى: إشعار مرة واحدة لما الصنف يوصله. الحد الأدنى: إشعار كل يوم للأصناف اللي تحت الحد. '
              'على أندرويد: إشعار أول ما الصنف يوصل للحد، وملخص يومي بيوصل حتى لو التطبيق مقفول. '
              'في المتصفح: الإشعارات بتوصل طول ما التطبيق مفتوح.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
