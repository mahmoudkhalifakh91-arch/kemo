import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// أحجام الشاشات (بالـ dp) المستخدمة في كل التطبيق، في مكان واحد.
class Breakpoints {
  Breakpoints._();

  /// أقل من كده = موبايل (الهيدر مضغوط).
  static const double phone = 600;

  /// من هنا شاشة البيع بتتقسم (المنتجات جنب السلة) بدل زرار السلة.
  static const double splitSales = 760;

  /// من هنا شاشة البيع بتبقى 3 أقسام: فاتورة جديدة | بنود الفاتورة | الدفع.
  static const double salesDesk = 900;

  /// من هنا القائمة الجانبية بتبقى ثابتة (ديسكتوب وتابلت أفقي).
  static const double desktop = 1024;

  /// تحت العرض ده اللوجو العريض بيتبدل بأيقونة صغيرة.
  static const double compactLogo = 430;
}

/// أقصى عرض للمحتوى على الشاشات العريضة جداً (علشان الجداول والنماذج متتمطّش).
const double maxContentWidth = 1500;

/// شاشة قصيرة (موبايل بالعرض): بنوفّر مساحة رأسية.
bool isShortScreen(BuildContext context) => MediaQuery.sizeOf(context).height < 520;

/// ارتفاع بطاقة ثابت بيكبر مع حجم الخط، علشان النص مايتقصش لو المستخدم كبّر الخط.
double scaledExtent(BuildContext context, double base) {
  final s = MediaQuery.textScalerOf(context).scale(1.0);
  return base + math.max(0.0, math.min(0.5, s - 1.0)) * 80;
}

/// بيحدّد عرض المحتوى على الشاشات العريضة جداً من غير ما يغيّر أي حاجة على الشاشات العادية.
class ContentFrame extends StatelessWidget {
  const ContentFrame({super.key, required this.child, this.maxWidth = maxContentWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          if (!box.hasBoundedWidth || box.maxWidth <= maxWidth) return child;
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: maxWidth,
              height: box.hasBoundedHeight ? box.maxHeight : null,
              child: child,
            ),
          );
        },
      );
}
