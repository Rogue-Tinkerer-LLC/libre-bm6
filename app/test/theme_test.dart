import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/app.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The app's own text goes no heavier than 600; 700 is only for framework pages.
const _heaviest = 600;

Map<String, TextStyle?> _styles(TextTheme theme) => {
  'displayLarge': theme.displayLarge,
  'displayMedium': theme.displayMedium,
  'displaySmall': theme.displaySmall,
  'headlineLarge': theme.headlineLarge,
  'headlineMedium': theme.headlineMedium,
  'headlineSmall': theme.headlineSmall,
  'titleLarge': theme.titleLarge,
  'titleMedium': theme.titleMedium,
  'titleSmall': theme.titleSmall,
  'bodyLarge': theme.bodyLarge,
  'bodyMedium': theme.bodyMedium,
  'bodySmall': theme.bodySmall,
  'labelLarge': theme.labelLarge,
  'labelMedium': theme.labelMedium,
  'labelSmall': theme.labelSmall,
};

void _expectInter(TextStyle style, String reason) {
  expect(style.fontFamily, 'Inter', reason: reason);
  expect(
    (style.fontWeight ?? FontWeight.normal).value,
    lessThanOrEqualTo(_heaviest),
    reason: reason,
  );
}

/// Checks all text on screen, including what the component defaults style.
void _expectInterOnScreen(WidgetTester tester) {
  var checked = 0;
  void check(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (style.fontFamily == Icons.add.fontFamily) return;
    if (span is! TextSpan) return;
    if (span.text case final text?) {
      _expectInter(style, text);
      checked++;
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      check(child, style);
    }
  }

  for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
    check(text.text, const TextStyle());
  }
  for (final field in tester.widgetList<EditableText>(
    find.byType(EditableText),
  )) {
    _expectInter(field.style, 'text field');
    checked++;
  }
  expect(checked, isPositive);
}

void main() {
  for (final brightness in Brightness.values) {
    test('every ${brightness.name} text style is Inter, at most 600', () {
      final theme = buildTheme(brightness);
      final typography = theme.typography;
      // The weights are only filled in with the geometry of a script.
      for (final geometry in [
        typography.englishLike,
        typography.dense,
        typography.tall,
      ]) {
        final localized = ThemeData.localize(theme, geometry);
        for (final textTheme in [
          localized.textTheme,
          localized.primaryTextTheme,
        ]) {
          _styles(textTheme).forEach((name, style) {
            expect(style!.fontWeight, isNotNull, reason: name);
            _expectInter(style, name);
          });
        }
      }
    });
  }

  testWidgets('the text on screen is Inter, at most 600', (tester) async {
    await pumpApp(tester, prefs: {});
    _expectInterOnScreen(tester);

    await tester.tap(find.text('I agree'));
    await tester.pumpAndSettle();
    _expectInterOnScreen(tester);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    _expectInterOnScreen(tester);
  });

  testWidgets('the menu and the dialog are Inter, at most 600', (tester) async {
    await pumpApp(
      tester,
      prefs: {...accepted, 'devices': '[{"id":"$deviceId","alias":"Car"}]'},
    );
    await tester.tap(find.byTooltip('Actions for Car'));
    await tester.pumpAndSettle();
    _expectInterOnScreen(tester);

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    _expectInterOnScreen(tester);
  });

  testWidgets('the four Inter weights are declared and bundled', (
    tester,
  ) async {
    final manifest = jsonDecode(
      await rootBundle.loadString('FontManifest.json'),
    ) as List<dynamic>;
    final inter = manifest.cast<Map<String, dynamic>>().singleWhere(
      (font) => font['family'] == fontFamily,
    );

    expect(inter['fonts'], [
      {'asset': 'assets/fonts/Inter-Regular.ttf', 'weight': 400},
      {'asset': 'assets/fonts/Inter-Medium.ttf', 'weight': 500},
      {'asset': 'assets/fonts/Inter-SemiBold.ttf', 'weight': 600},
      {'asset': 'assets/fonts/Inter-Bold.ttf', 'weight': 700},
    ]);
    for (final font in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final data = await rootBundle.load('assets/fonts/Inter-$font.ttf');
      expect(data.lengthInBytes, greaterThan(100000));
    }
  });
}
