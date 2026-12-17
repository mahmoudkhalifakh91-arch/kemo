import 'package:flutter/material.dart';

import '../config.dart';
import '../core/pos_data.dart' show PosException;
import '../store.dart';
import '../widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _pass.dispose();
    _pass2.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.store.signIn(_name.text, _pass.text);
    } on PosException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// إنشاء حساب المدير الأول (نسخة الأوفلاين، أول تشغيل).
  Future<void> _setup() async {
    if (_busy) return;
    if (_pass.text != _pass2.text) {
      toast(context, 'كلمتين المرور مش زي بعض', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.store.setupManager(_name.text, _pass.text);
    } on PosException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    if (_busy) return;
    final auth = widget.store.auth;
    if (auth == null) {
      toast(context, 'خدمة تسجيل الدخول غير متاحة', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await auth.sendResetCode(_name.text);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('تم إرسال رابط الاسترجاع'),
          content: const Text('افتح الإيميل (وراجع مجلد Spam كمان) واضغط على الرابط، اختار كلمة مرور جديدة، وبعدها سجّل دخول بيها.'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(dialog), child: const Text('تمام')),
          ],
        ),
      );
    } on PosException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = widget.store.auth?.needsSetup == true;
    return Scaffold(
      body: Column(
        children: [
          AppHeader(store: widget.store),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PanelHeader(
                          icon: Icons.lock_outline,
                          title: setup ? 'إنشاء حساب المدير' : 'تسجيل الدخول',
                        ),
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (widget.store.loadError != null)
                                Text(
                                  widget.store.loadError!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                              if (setup)
                                const Padding(
                                  padding: EdgeInsets.only(bottom: 8),
                                  child: Text('أول تشغيل: اعمل حساب المدير. هتستخدمه لإضافة الموظفين، واحفظ كلمة المرور كويس.'),
                                ),
                              field(_name, setup ? 'اسم المستخدم' : (offlineMode ? 'اسم المستخدم' : 'الإيميل أو اسم المستخدم')),
                              field(
                                _pass,
                                'كلمة المرور',
                                password: true,
                                onSubmitted: (_) => setup ? null : _submit(),
                              ),
                              if (setup)
                                field(
                                  _pass2,
                                  'تأكيد كلمة المرور',
                                  password: true,
                                  onSubmitted: (_) => _setup(),
                                ),
                              const SizedBox(height: 12),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(46),
                                ),
                                onPressed: _busy ? null : (setup ? _setup : _submit),
                                child: _busy
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Text(setup ? 'إنشاء الحساب والدخول' : 'تسجيل الدخول'),
                              ),
                              if (!setup && !offlineMode)
                                TextButton(
                                  onPressed: _busy ? null : _forgot,
                                  child: const Text('نسيت كلمة المرور؟'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const AppFooter(),
        ],
      ),
    );
  }
}
