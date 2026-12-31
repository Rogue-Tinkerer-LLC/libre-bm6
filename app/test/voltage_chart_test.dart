import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/voltage_chart.dart';

import 'support.dart';

void main() {
  group('VoltageChart', () {
    final chart = find.descendant(
      of: find.byType(VoltageChart),
      matching: find.byType(CustomPaint),
    );

    Future<void> pumpChart(WidgetTester tester, List<double> voltages) =>
        tester.pumpWidget(
          localized(
            Align(
              alignment: Alignment.topLeft,
              child: VoltageChart(voltages: voltages),
            ),
          ),
        );

    testWidgets('draws nothing for a single reading', (tester) async {
      await pumpChart(tester, [12.6]);

      expect(chart, findsNothing);
    });

    testWidgets('draws higher voltages higher up', (tester) async {
      await pumpChart(tester, [12, 13, 12]);

      // The peak and its implied base form a triangle, widest at the bottom.
      final size = tester.getSize(chart);
      final x = size.width / 10;
      expect(
        chart,
        paints..path(
          includes: [Offset(x, size.height * 0.8)],
          excludes: [Offset(x, size.height * 0.2)],
        ),
      );
    });
  });
}
