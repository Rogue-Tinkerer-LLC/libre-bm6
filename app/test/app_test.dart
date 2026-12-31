import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/app.dart';
import 'package:libre_bm6_app/ble.dart';
import 'package:libre_bm6_app/legal_text.dart';
import 'package:libre_bm6_app/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

Future<Object?> savedAgreement() async {
  final prefs = await SharedPreferences.getInstance();
  return jsonDecode(prefs.getString('termsAgreement')!);
}

void main() {
  group('terms gate', () {
    testWidgets('shows the terms on first launch and persists acceptance', (
      tester,
    ) async {
      final store = await pumpApp(tester, prefs: {});
      expect(find.text('Terms of Service'), findsOneWidget);
      expect(find.text('Saved Battery Monitors'), findsNothing);

      await tester.tap(find.text('I agree'));
      await tester.pumpAndSettle();

      expect(find.text('Saved Battery Monitors'), findsOneWidget);
      expect(store.termsAccepted, isTrue);
      final agreement = await savedAgreement();
      expect(agreement, containsPair('date', termsDate));
      expect(agreement, containsPair('hash', termsHash()));

      // Relaunch.
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, prefs: {'termsAgreement': jsonEncode(agreement)});
      expect(find.text('Saved Battery Monitors'), findsOneWidget);
    });

    testWidgets('shows the terms again when they have changed', (tester) async {
      await pumpApp(
        tester,
        prefs: {
          'termsAgreement': jsonEncode({
            'date': termsDate,
            'hash': 'the hash of an older version of the Terms',
            'agreedAt': '2026-12-30T21:04:05.000Z',
          }),
        },
      );

      expect(find.text('I agree'), findsOneWidget);
    });

    testWidgets('treats the legacy accepted flag as not accepted', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {'termsAccepted': true});

      expect(find.text('I agree'), findsOneWidget);
    });

    testWidgets('stores the same hash under another locale', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      final store = await pumpApp(tester, prefs: {});
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(store.termsAccepted, isTrue);
      final hash = sha256.convert(File('../TERMS.md').readAsBytesSync());
      expect(await savedAgreement(), containsPair('hash', '$hash'));
    });

    testWidgets('skips the terms once accepted', (tester) async {
      await pumpApp(tester);

      expect(find.text('Saved Battery Monitors'), findsOneWidget);
      expect(find.text('I agree'), findsNothing);
    });

    testWidgets('shows the intro, the date, and an enabled button at once', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {});

      expect(
        find.textContaining('Please read these terms').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.text('Last updated: December 30, 2026').hitTestable(),
        findsOneWidget,
      );
      final button = find.widgetWithText(FilledButton, 'I agree');
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.widget<FilledButton>(button).enabled, isTrue);
    });

    testWidgets('puts both buttons in one row at the normal text size', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {});

      final privacy = tester.getRect(find.byType(TextButton));
      final agree = tester.getRect(find.byType(FilledButton));
      expect(privacy.left, 16);
      expect(agree.right, 800 - 16);
      expect(privacy.center.dy, agree.center.dy);
    });

    testWidgets('fits both buttons on a narrow phone at the largest text', (
      tester,
    ) async {
      const screen = Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = screen;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 3.12;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = await pumpApp(tester, prefs: {});

      expect(tester.takeException(), isNull);
      for (final button in [TextButton, FilledButton]) {
        final rect = tester.getRect(find.byType(button));
        expect(
          (Offset.zero & screen).expandToInclude(rect),
          Offset.zero & screen,
        );
        expect(find.byType(button).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.text('I agree'));
      await tester.pumpAndSettle();
      expect(store.termsAccepted, isTrue);
    });

    testWidgets('shows all of the text that the hash covers, in order', (
      tester,
    ) async {
      // Tall enough for the lazy list to build every section.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 10000);
      addTearDown(tester.view.reset);
      await pumpApp(tester, prefs: {});

      final shown = tester.widgetList<RichText>(
        find.descendant(
          of: find.byType(ListView),
          matching: find.byType(RichText),
        ),
      );
      expect(
        [for (final text in shown) text.text.toPlainText()],
        [
          termsDateLine(english),
          english.termsGateIntro,
          for (final (heading, body) in termsSections(english)) ...[
            heading,
            body,
          ],
        ],
      );
    });

    testWidgets('main records the date and hash of the current terms', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await app.main();
      await tester.pumpAndSettle();
      await tester.tap(find.text('I agree'));
      await tester.pumpAndSettle();

      final agreement = await savedAgreement();
      expect(agreement, containsPair('date', termsDate));
      expect(agreement, containsPair('hash', termsHash()));
    });

    testWidgets('uses no Bluetooth until the terms are accepted', (
      tester,
    ) async {
      final calls = <String>[];
      final fake = FakeBle().ble;
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        LibreBm6App(
          store: await loadStore(),
          ble: Ble(
            scan: () {
              calls.add('scan');
              return fake.scan();
            },
            liveData: (id) {
              calls.add('liveData');
              return fake.liveData(id);
            },
            ready: () {
              calls.add('ready');
              return fake.ready();
            },
            turnedOff: () {
              calls.add('turnedOff');
              return fake.turnedOff();
            },
          ),
          env: FakeEnv().env,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('I agree'), findsOneWidget);
      expect(calls, isEmpty);

      await tester.tap(find.text('I agree'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.pump();
      expect(calls, contains('ready'));
    });

    testWidgets('links to the privacy policy from the first-launch page', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {});
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();

      expect(find.textContaining('We treat you and your data'), findsOneWidget);
    });
  });

  group('drawer', () {
    testWidgets('lists About, Help, Terms, and Privacy in order', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      final labels = [
        'About Libre BM6',
        'Help',
        'Terms of Service',
        'Privacy Policy',
      ];
      final tops = [for (final l in labels) tester.getTopLeft(find.text(l)).dy];
      expect(tops, [...tops]..sort());
      expect(tops.toSet(), hasLength(4));
    });

    testWidgets('opens the dated terms without the first-launch parts', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terms of Service'));
      await tester.pumpAndSettle();

      expect(find.text('Last updated: December 30, 2026'), findsOneWidget);
      expect(find.textContaining('Please read these terms'), findsNothing);
      expect(find.text('I agree'), findsNothing);
    });

    testWidgets('opens the privacy policy', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();

      expect(find.textContaining('We treat you and your data'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('github.com'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('github.com'), findsOneWidget);
    });
  });

  group('saved devices', () {
    final saved = {
      ...accepted,
      'devices': '[{"id":"$deviceId","alias":"Car"}]',
    };

    testWidgets('shows an empty state', (tester) async {
      await pumpApp(tester);

      expect(
        find.textContaining('No saved battery monitors yet'),
        findsOneWidget,
      );
    });

    testWidgets('renames a device and persists it', (tester) async {
      await pumpApp(tester, prefs: saved);
      await tester.tap(find.byTooltip('Actions for Car'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Truck');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Truck'), findsOneWidget);
      final reloaded = await loadStore();
      expect(reloaded.devices.single.alias, 'Truck');
    });

    testWidgets('deletes a device only after confirmation', (tester) async {
      await pumpApp(tester, prefs: saved);
      Future<void> chooseDelete() async {
        await tester.tap(find.byTooltip('Actions for Car'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
      }

      await chooseDelete();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Car'), findsOneWidget);

      await chooseDelete();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Car'), findsNothing);
      expect((await loadStore()).devices, isEmpty);
    });

    testWidgets('scrolls the last device clear of the Add button', (
      tester,
    ) async {
      await pumpApp(
        tester,
        prefs: {
          ...accepted,
          'devices': jsonEncode([
            for (var i = 1; i <= 20; i++) {'id': 'id $i', 'alias': 'Car $i'},
          ]),
        },
      );
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for Car 20'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Rename'), findsOneWidget);
    });

    testWidgets('opens the monitor for a tapped device', (tester) async {
      final ble = FakeBle();
      await pumpApp(tester, prefs: saved, ble: ble);
      await tester.tap(find.text('Car'));
      await tester.pumpAndSettle();

      expect(find.text('Connecting…'), findsOneWidget);
      expect(ble.liveStreams, hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });

  group('theme', () {
    test('is black and white in both brightnesses', () {
      final light = buildTheme(Brightness.light).colorScheme;
      final dark = buildTheme(Brightness.dark).colorScheme;

      expect((light.primary, light.surface), (Colors.black, Colors.white));
      expect((dark.primary, dark.surface), (Colors.white, Colors.black));
    });

    testWidgets('follows the system dark mode', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpApp(tester);

      final context = tester.element(find.text('Saved Battery Monitors'));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(Theme.of(context).colorScheme.surface, Colors.black);
    });

    testWidgets('builds in light mode', (tester) async {
      await pumpApp(tester);

      final context = tester.element(find.text('Saved Battery Monitors'));
      expect(Theme.of(context).brightness, Brightness.light);
    });
  });
}
