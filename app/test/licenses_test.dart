import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/main.dart' as app;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  testWidgets('main lists the Inter license on the licenses page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(accepted);
    await app.main();
    await tester.pumpAndSettle();

    final entries = await tester.runAsync(LicenseRegistry.licenses.toList);
    final inter = entries!.where((entry) => entry.packages.contains('Inter'));
    expect(
      inter.single.paragraphs.map((paragraph) => paragraph.text).join('\n'),
      allOf(
        contains('The Inter Project Authors'),
        contains('SIL OPEN FONT LICENSE Version 1.1'),
      ),
    );

    showLicensePage(context: tester.element(find.byType(Scaffold)));
    // The page reads the licenses from the bundle, outside the fake clock.
    for (var i = 0; i < 20 && find.text('Inter').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Inter'), findsOneWidget);
  });
}
