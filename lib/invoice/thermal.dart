import 'package:flutter/material.dart';

/// يحوّل الإيصال لأبيض وأسود صريح قبل الطباعة على الطابعة الحرارية.
/// الطابعة الحرارية بتطبع الرمادي والألوان الفاتحة نقط باهتة، فأي لون أغمق من الحد ده
/// (النص الرمادي، الخطوط، الشعار الملوّن) بيطلع أسود كامل، وأي حاجة أفتح بتطلع أبيض.
class ThermalBW extends StatelessWidget {
  const ThermalBW({super.key, required this.child});
  final Widget child;

  static const double _k = 24; // حدّة التحويل
  static const double _t = 225; // الحد: الأغمق منه أسود، الأفتح أبيض
  static const double _r = 0.2126 * _k, _g = 0.7152 * _k, _b = 0.0722 * _k, _o = -_k * _t;

  @override
  Widget build(BuildContext context) => ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          _r, _g, _b, 0, _o, //
          _r, _g, _b, 0, _o,
          _r, _g, _b, 0, _o,
          0, 0, 0, 1, 0,
        ]),
        child: child,
      );
}
