import 'dart:async';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/pos_data.dart' show PosException;
import '../store.dart';
import '../sync.dart';
import '../widgets.dart';

/// كارت المزامنة في الإعدادات. المزامنة بتشتغل لوحدها، والأزرار هنا للطوارئ (لما النت يكون فاصل).
class SyncCard extends StatelessWidget {
  const SyncCard({super.key, required this.store});
  final PosStore store;

  @override
  Widget build(BuildContext context) {
    final sync = store.sync;
    if (sync == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Text('المزامنة مش متاحة (Firebase مش متوصل).'),
        ),
      );
    }
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _status(sync),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: sync.busy ? null : sync.syncNow,
                    icon: const Icon(Icons.sync),
                    label: const Text('مزامنة الآن'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => runSyncDiagnosis(context, sync),
                    icon: const Icon(Icons.health_and_safety),
                    label: const Text('فحص الإعدادات'),
                  ),
                  if (sync.enabled)
                    OutlinedButton.icon(
                      onPressed: sync.busy
                          ? null
                          : () => _resync(context, sync),
                      icon: const Icon(Icons.cloud_download),
                      label: const Text('سحب كل البيانات من السيرفر'),
                    ),
                  if (sync.rejectedCount > 0)
                    OutlinedButton.icon(
                      onPressed: sync.busy ? null : sync.retryRejected,
                      icon: const Icon(Icons.replay),
                      label: const Text('إعادة محاولة المرفوضة'),
                    ),
                  if (sync.conflict)
                    FilledButton.icon(
                      onPressed: () => showConflictDialog(context, store),
                      icon: const Icon(Icons.warning_amber),
                      label: const Text('حل التعارض'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _status(SyncEngine sync) {
    final IconData icon;
    final Color color;
    final String title;
    if (sync.conflict) {
      icon = Icons.warning_amber;
      color = Colors.red;
      title = 'محتاج قرارك';
    } else if (sync.enabled) {
      icon = sync.lastError == null ? Icons.cloud_done : Icons.cloud_off;
      color = sync.lastError == null ? Colors.green : Colors.orange;
      title = sync.busy
          ? 'بيزامن...'
          : (sync.lastError == null
                ? 'المزامنة شغالة تلقائياً'
                : 'المزامنة متوقفة مؤقتاً');
    } else if (sync.waiting) {
      icon = Icons.hourglass_top;
      color = Colors.orange;
      title = 'في انتظار المدير';
    } else {
      icon = Icons.cloud_sync;
      color = sync.lastError == null ? Colors.amber : Colors.orange;
      title = sync.lastError == null ? 'بيتجهز تلقائياً...' : 'لسه مش جاهزة';
    }
    final ok = sync.lastOk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 8),
        if (sync.enabled) ...[
          const Text(
            'نفس الحساب يفتح على أي عدد أجهزة ومتصفحات وتبويبات، من غير حروف أجهزة.',
          ),
          if (sync.shopId != null) SelectableText('كود المحل: ${sync.shopId}'),
          Text('آخر مزامنة ناجحة: ${ok == null ? 'لسه' : arDateTime(ok)}'),
          Text('عمليات مستنية الرفع: ${sync.pending}'),
          if (sync.heldCount > 0)
            Text('عمليات معلقة لحساب أو صلاحية تانية: ${sync.heldCount}'),
        ],
        if (sync.waiting)
          const Text(
            'السيرفر لسه فاضي. أول ما المدير يفتح التطبيق على جهازه، المزامنة هتبدأ هنا لوحدها.',
          ),
        if (sync.conflict)
          const Text(
            'الجهاز ده فيه فواتير ومش موجودة على السيرفر، والسيرفر فيه بيانات تانية. اضغط "حل التعارض".',
          ),
        if (sync.lastError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              sync.lastError!,
              style: const TextStyle(color: Colors.orange, height: 1.6),
            ),
          ),
        if (sync.rejectedCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(
              'السيرفر رفض ${sync.rejectedCount} عملية، وهي محفوظة ومش ضايعة. '
              'آخر سبب: ${sync.lastRejected?['error'] ?? ''} ${sync.lastRejected?['message'] ?? ''}\n'
              'المسارات: ${sync.lastRejected?['paths'] ?? ''}\n'
              'صلّح السبب وبعدين اضغط "إعادة محاولة المرفوضة"، أو اعمل فحص الإعدادات.',
              style: const TextStyle(color: Colors.red, height: 1.6),
            ),
          ),
      ],
    );
  }

  Future<void> _resync(BuildContext context, SyncEngine sync) async {
    final go = await confirm(
      context,
      'هيتم استبدال بيانات الجهاز ده ببيانات السيرفر، وأي عمليات لسه مترفعتش هتتمسح. اعمل نسخة احتياطية الأول. تكمل؟',
    );
    if (!go || !context.mounted) return;
    try {
      await sync.resyncFromServer();
      if (context.mounted) toast(context, 'تم سحب البيانات من السيرفر');
    } on PosException catch (e) {
      if (context.mounted) toast(context, e.message, error: true);
    } catch (_) {
      if (context.mounted)
        toast(context, 'تعذّر السحب. راجع النت وحاول تاني', error: true);
    }
  }
}

/// تعارض نادر: الجهاز فيه فواتير مش على السيرفر، والسيرفر فيه بيانات.
Future<void> showConflictDialog(BuildContext context, PosStore store) async {
  final sync = store.sync;
  if (sync == null) return;
  final go = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('الجهاز ده فيه بيانات غير موجودة على السيرفر'),
      content: const Text(
        'السيرفر فيه بيانات المحل فعلاً، والجهاز ده فيه فواتير اتعملت قبل المزامنة وملهاش مكان على السيرفر.\n\n'
        'لو كملت، هنحفظ نسخة احتياطية تلقائية من بيانات الجهاز، وبعدها نستبدلها ببيانات السيرفر '
        'علشان كل الأجهزة تبقى زي بعض. تقدر تصدّر النسخة من الإعدادات الأول لو عايز.',
        style: TextStyle(height: 1.7),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('لاحقاً'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('كمّل واسحب من السيرفر'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  try {
    await sync.resolveConflictAdopt();
    if (context.mounted) toast(context, 'تمت المزامنة');
  } on PosException catch (e) {
    if (context.mounted) toast(context, e.message, error: true);
  } catch (_) {
    if (context.mounted)
      toast(context, 'تعذّرت المزامنة. راجع النت وحاول تاني', error: true);
  }
}

/// بيفحص إعدادات Firebase والمزامنة وبيعرض النتيجة.
Future<void> runSyncDiagnosis(BuildContext context, SyncEngine sync) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('جاري الفحص...')),
        ],
      ),
    ),
  );
  List<String> lines;
  try {
    lines = await sync.diagnose();
  } catch (e) {
    lines = ['❌ تعذّر الفحص: $e'];
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('نتيجة الفحص'),
      content: SingleChildScrollView(
        child: SelectableText(
          lines.join('\n'),
          style: const TextStyle(height: 1.8),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('تمام'),
        ),
      ],
    ),
  );
}

/// نافذة حالة المزامنة السريعة (من أيقونة السحابة في الشريط العلوي).
Future<void> showSyncStatusDialog(BuildContext context, PosStore store) async {
  final sync = store.sync;
  if (sync == null) return;
  // فتح النافذة نفسه بيحرّك محاولة رفع، والنافذة بتحدّث أرقامها وهي مفتوحة
  // بدل ما تفضل عارضة "مستنية الرفع: 1" بعد ما العملية تترفع.
  unawaited(sync.syncNow());
  await showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final String text;
        if (sync.conflict) {
          text = 'الجهاز ده محتاج قرارك قبل ما المزامنة تبدأ.';
        } else if (sync.enabled) {
          text =
              'المزامنة شغالة تلقائياً على أي عدد أجهزة ومتصفحات بنفس الحساب.\n'
              'عمليات مستنية الرفع: ${sync.pending}\n'
              'عمليات مرفوضة محفوظة: ${sync.rejectedCount}\n'
              '${sync.busy ? 'بيزامن دلوقتي...' : (sync.lastError ?? 'مفيش أخطاء')}';
        } else if (sync.waiting) {
          text = 'في انتظار المدير يشغّل أول جهاز.';
        } else {
          text =
              'المزامنة بتتجهز تلقائياً${sync.lastError == null ? '.' : '\n${sync.lastError}'}';
        }
        return AlertDialog(
          title: const Text('حالة المزامنة'),
          content: Text(text, style: const TextStyle(height: 1.8)),
          actions: [
            if (sync.conflict)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  showConflictDialog(context, store);
                },
                child: const Text('حل التعارض'),
              ),
            TextButton(
              onPressed: sync.busy
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      sync.syncNow();
                    },
              child: const Text('مزامنة الآن'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                runSyncDiagnosis(context, sync);
              },
              child: const Text('فحص الإعدادات'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        );
      },
    ),
  );
}
