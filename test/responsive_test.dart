import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/responsive.dart';

void main() {
  test('نقاط التحوّل مرتبة منطقياً', () {
    expect(Breakpoints.phone < Breakpoints.splitSales, isTrue);
    expect(Breakpoints.splitSales < Breakpoints.desktop, isTrue);
    expect(Breakpoints.compactLogo < Breakpoints.phone, isTrue);
  });

  testWidgets('ContentFrame بيحدد العرض على الشاشات العريضة بس', (tester) async {
    Future<double> widthAt(double w) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: OverflowBox(
            minWidth: w,
            maxWidth: w,
            minHeight: 600,
            maxHeight: 600,
            child: ContentFrame(child: SizedBox.expand(key: key)),
          ),
        ),
      );
      return tester.getSize(find.byKey(key)).width;
    }

    expect(await widthAt(2000), maxContentWidth);
    expect(await widthAt(1000), 1000);
  });
}
