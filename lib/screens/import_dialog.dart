import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../core/import_products.dart';
import '../core/pos_data.dart';
import '../export.dart';
import '../store.dart';
import '../widgets.dart';

/// نافذة استيراد الأصناف من ملف Excel (xlsx) أو CSV.
Future<void> showImportProductsDialog(BuildContext context, PosStore store) => showDialog<void>(
      context: context,
      builder: (_) => _ImportDialog(store: store),
    );

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.store});
  final PosStore store;
  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  String? _fileName;
  ImportPreview? _preview;
  String? _error;
  bool _busy = false;

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Excel / CSV',
            extensions: ['xlsx', 'csv'],
            mimeTypes: [
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              'text/csv',
              'text/comma-separated-values',
              'application/csv',
            ],
          ),
        ],
      );
      if (f == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final size = await f.length();
      if (size > 10 * 1024 * 1024) {
        throw PosException('حجم الملف كبير جداً (الحد الأقصى 10 ميجا)');
      }
      final bytes = await f.readAsBytes();
      final preview = parseProducts(readTable(bytes), widget.store.data);
      if (!mounted) return;
      setState(() {
        _fileName = f.name;
        _preview = preview;
        _busy = false;
      });
    } on PosException catch (e) {
      if (mounted) {
        setState(() {
          _preview = null;
          _error = e.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _preview = null;
          _error = 'تعذر قراءة الملف. تأكد إنه Excel بصيغة xlsx أو CSV';
          _busy = false;
        });
      }
    }
  }

  void _import() {
    final preview = _preview;
    if (preview == null) return;
    final res = widget.store.mutate((d) => importProducts(d, preview));
    final parts = <String>[
      if (res.added > 0) 'تم إضافة ${res.added} صنف',
      if (res.updated > 0) 'تم تحديث ${res.updated} صنف',
    ];
    if (res.failed.isEmpty) {
      toast(context, parts.join(' و '));
      Navigator.pop(context);
    } else {
      setState(() {
        _preview = null;
        _fileName = null;
        _error = '${parts.isEmpty ? 'مفيش أصناف اتضافت' : parts.join(' و ')}، وفيه ${res.failed.length} سطر فيه مشكلة:\n'
            '${res.failed.take(8).join('\n')}${res.failed.length > 8 ? '\nو ${res.failed.length - 8} آخرين...' : ''}';
      });
    }
  }

  Future<void> _template() => saveCsv(
        context,
        'products_template.csv',
        [importTemplateHeader, ...importTemplateRows],
      );

  Widget _count(String label, int n, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(20)),
        child: Text('$label: $n', style: TextStyle(fontWeight: FontWeight.w700, color: color, fontSize: 13)),
      );

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final preview = _preview;
    final bad = preview?.bad ?? const <ImportRow>[];
    return AlertDialog(
      title: const Text('استيراد الأصناف من Excel'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'اختار ملف Excel (xlsx) أو CSV. أول صف لازم يكون عناوين الأعمدة، والعمود الوحيد الإجباري هو "الاسم".',
                style: TextStyle(fontSize: 13, color: hint),
              ),
              const SizedBox(height: 6),
              Text(
                'الأعمدة: الاسم، الفئة، الباركود، طريقة البيع (قطعة / متر / كيلو / شيكارة)، الوحدة، الكمية، سعر الشراء، '
                'سعر البيع، الحد الأدنى، الحد الأقصى، وزن الشيكارة، سعر الكيلو.\n'
                'للصنف بالكيلو (مسامير وأمثالها): الكمية بالكيلو والسعر لكل كيلو.\n'
                'للصنف بالشيكارة: الكمية والحدود بالشكاير، وسعر الشراء والبيع للشيكارة كاملة.\n'
                'الصنف اللي بنفس الباركود أو الاسم بيتحدّث بدل ما يتكرر.',
                style: TextStyle(fontSize: 12, color: hint, height: 1.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.upload_file),
                    label: Text(_fileName == null ? 'اختيار ملف' : 'اختيار ملف تاني'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _template,
                    icon: const Icon(Icons.download),
                    label: const Text('تحميل نموذج'),
                  ),
                ],
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: TextStyle(color: Colors.red.shade700, fontSize: 13, height: 1.5)),
                ),
              if (preview != null) ...[
                const SizedBox(height: 12),
                Text(_fileName ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _count('جديد', preview.addCount, Colors.green.shade700),
                    _count('تحديث', preview.updateCount, Colors.blue.shade700),
                    if (bad.isNotEmpty) _count('فيه مشكلة', bad.length, Colors.red.shade700),
                  ],
                ),
                if (bad.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${bad.take(6).map((r) => r.error).join('\n')}${bad.length > 6 ? '\nو ${bad.length - 6} آخرين...' : ''}',
                    style: TextStyle(color: Colors.red.shade700, fontSize: 12, height: 1.5),
                  ),
                  const SizedBox(height: 4),
                  Text('الأسطر دي مش هتتستورد.', style: TextStyle(fontSize: 12, color: hint)),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
        FilledButton(
          onPressed: (preview == null || preview.good.isEmpty) ? null : _import,
          child: Text(preview == null ? 'استيراد' : 'استيراد ${preview.good.length} صنف'),
        ),
      ],
    );
  }
}
