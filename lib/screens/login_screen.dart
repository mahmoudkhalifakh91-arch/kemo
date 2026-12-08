import 'package:flutter/material.dart';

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

  @override
  void dispose() {
    _name.dispose();
    _pass.dispose();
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
                          title: 'تسجيل الدخول',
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
                              field(_name, 'الإيميل أو اسم المستخدم'),
                              field(
                                _pass,
                                'كلمة المرور',
                                password: true,
                                onSubmitted: (_) => _submit(),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(46),
                                ),
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Text('تسجيل الدخول'),
                              ),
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
