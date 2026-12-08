import 'package:flutter/material.dart';

import '../alerts.dart' show limitText;
import '../core/format.dart';
import '../core/reports.dart' show qtyText;
import '../core/stock_alerts.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';

/// شاشة تنبيهات المخزون: الأصناف عند الحد الأدنى (مع اقتراح كمية الشراء) والأصناف عند الحد الأقصى.
class StockAlertsScreen extends StatefulWidget {
  const StockAlertsScreen({super.key, required this.store, this.initialTab = 0});
  final PosStore store;
  final int initialTab;
  @override
  State<StockAlertsScreen> createState() => _StockAlertsScreenState();
}

class _StockAlertsScreenState extends State<StockAlertsScreen> {
  int _days = 30;
  PosStore get store => widget.store;

  String _daysLeftText(ReorderAdvice a) {
    if (a.product.stock <= 0) return 'المخزون خلص';
    final left = a.daysLeft;
    if (left == null) return 'مفيش مبيعات نحسب عليها';
    if (left < 1) return 'أقل من يوم';
    return 'حوالي ${num2(left.floorToDouble())} يوم';
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      );

  /// حركة الصنف في المدة: المباع والفواتير والمتوسط والمشتريات وكفاية المخزون.
  Widget _movement(ReorderAdvice a) {
    final p = a.product;
    final hint = Theme.of(context).hintColor;
    final lines = <String>[];
    if (a.hasSales) {
      lines.add('بعت ${qtyText(store.data, p.id, a.soldQty)} في ${a.invoices} فاتورة، بمتوسط ${num2(a.dailyAvg)} ${p.unitName} في اليوم');
    } else {
      lines.add('مفيش مبيعات للصنف في المدة دي');
    }
    lines.add(a.boughtQty > 0 ? 'اشتريت ${qtyText(store.data, p.id, a.boughtQty)}' : 'ما اشتريتش منه في المدة دي');
    if (a.hasSales) lines.add('المخزون الحالي يكفي ${_daysLeftText(a)}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('حركة الصنف في آخر ${a.windowDays} يوم', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        for (final l in lines) Text('• $l', style: TextStyle(fontSize: 12.5, color: hint, height: 1.5)),
      ],
    );
  }

  Widget _advice(String title, String body, Color color) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withAlpha(24),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withAlpha(90)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color)),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(body, style: const TextStyle(fontSize: 12.5, height: 1.5)),
            ],
          ],
        ),
      );

  Widget _card({
    required ReorderAdvice a,
    required String badge,
    required Color badgeColor,
    required String limitLine,
    required Widget advice,
  }) {
    final p = a.product;
    final hint = Theme.of(context).hintColor;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ProductImage(image: p.image, width: 52, height: 52, radius: 10),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                      Text(limitLine, style: TextStyle(fontSize: 12, color: hint)),
                    ],
                  ),
                ),
                _chip(badge, badgeColor),
              ],
            ),
            const SizedBox(height: 10),
            _movement(a),
            advice,
          ],
        ),
      ),
    );
  }

  Widget _lowCard(ReorderAdvice a) {
    final p = a.product;
    final d = store.data;
    final gold = Brand.gold700;
    Widget advice;
    if (a.suggested > 0) {
      final why = <String>[];
      if (a.hasSales) {
        why.add(
          'بتبيع حوالي ${num2(a.dailyAvg)} ${p.unitName} في اليوم، يعني ${num2(reorderCoverDays)} يوم بيع = '
          '${qtyText(d, p.id, a.dailyAvg * reorderCoverDays)}، وبنزود الحد الأدنى (${limitText(p, p.minStock)}) كاحتياطي، '
          'ونطرح منهم اللي عندك (${limitText(p, p.stock)}).',
        );
      } else {
        why.add('مفيش مبيعات في المدة دي، فالمقترح بس يرجّع المخزون لضعف الحد الأدنى (${limitText(p, p.minStock * 2)}).');
      }
      if (a.cappedByMax) why.add('الكمية اتقلّلت علشان ما تعدّيش الحد الأقصى (${limitText(p, p.maxStock)}).');
      advice = _advice('المفروض تشتري حوالي ${qtyText(d, p.id, a.suggested)}', why.join('\n'), gold);
    } else {
      advice = _advice(
        'مفيش كمية مقترحة',
        a.cappedByMax
            ? 'المخزون قريب من الحد الأقصى (${limitText(p, p.maxStock)}).'
            : (a.hasSales ? '' : 'مفيش مبيعات ولا حد أدنى محدد للصنف، اشتري حسب احتياجك.'),
        gold,
      );
    }
    return _card(
      a: a,
      badge: p.stock <= 0 ? 'خلص' : 'منخفض',
      badgeColor: Colors.red.shade600,
      limitLine: 'المتاح: ${limitText(p, p.stock)}  •  الحد الأدنى: ${limitText(p, p.minStock)}',
      advice: advice,
    );
  }

  Widget _highCard(ReorderAdvice a) {
    final p = a.product;
    final body = a.hasSales
        ? 'المخزون الحالي يكفي ${_daysLeftText(a)} على معدل بيعك. استنى لحد ما ينزل قرب الحد الأدنى قبل ما تشتري تاني.'
        : 'الصنف واقف ومفيش مبيعات عليه في المدة دي. فكّر في عرض أو خصم يحرّكه قبل أي شراء جديد.';
    return _card(
      a: a,
      badge: 'حد أقصى',
      badgeColor: Colors.blue.shade700,
      limitLine: 'المتاح: ${limitText(p, p.stock)}  •  الحد الأقصى: ${limitText(p, p.maxStock)}',
      advice: _advice('ماتشتريش منه دلوقتي', body, Colors.blue.shade700),
    );
  }

  Widget _list(List<ReorderAdvice> items, Widget Function(ReorderAdvice) card, String empty) {
    if (items.isEmpty) return ListView(children: [EmptyState(empty)]);
    return ListView(padding: const EdgeInsets.all(12), children: [for (final a in items) card(a)]);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final d = store.data;
        final low = lowStockAdvice(d, days: _days);
        final high = highStockAdvice(d, days: _days);
        return DefaultTabController(
          length: 2,
          initialIndex: widget.initialTab,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('تنبيهات المخزون'),
              bottom: TabBar(
                tabs: [
                  Tab(text: 'الحد الأدنى (${low.length})'),
                  Tab(text: 'الحد الأقصى (${high.length})'),
                ],
              ),
            ),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Row(
                    children: [
                      const Text('التحليل على آخر:', style: TextStyle(fontSize: 13)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 7, label: Text('7 أيام')),
                            ButtonSegment(value: 30, label: Text('30 يوم')),
                            ButtonSegment(value: 90, label: Text('90 يوم')),
                          ],
                          selected: {_days},
                          onSelectionChanged: (s) => setState(() => _days = s.first),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _list(low, _lowCard, 'مفيش أصناف عند الحد الأدنى'),
                      _list(high, _highCard, 'مفيش أصناف عند الحد الأقصى'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
