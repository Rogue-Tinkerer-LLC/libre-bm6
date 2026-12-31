import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/about_page.dart';
import 'package:libre_bm6_app/app_env.dart';
import 'package:libre_bm6_app/help_page.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support.dart';

void main() {
  group('OS details', () {
    test('Android names the release and API level', () {
      expect(androidDetails('17', 37), 'Android 17 (API 37)');
    });

    test('iOS names the system and its version', () {
      expect(iosDetails('iOS', '18.1'), 'iOS 18.1');
    });

    testWidgets('come from the iOS device info on iOS', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: '',
        packageName: '',
        version: '1.2.3',
        buildNumber: '45',
        buildSignature: '',
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/device_info'),
        (_) async => {
          for (final key in ['name', 'model', 'modelName', 'localizedModel'])
            key: '',
          for (final key in [
            'freeDiskSize',
            'totalDiskSize',
            'physicalRamSize',
            'availableRamSize',
          ])
            key: 0,
          'isPhysicalDevice': true,
          'isiOSAppOnMac': false,
          'isiOSAppOnVision': false,
          'utsname': {
            for (final key in [
              'sysname',
              'nodename',
              'release',
              'version',
              'machine',
            ])
              key: '',
          },
          'systemName': 'iOS',
          'systemVersion': '18.1',
        },
      );

      expect(await AppEnv.platform.info(), (
        version: '1.2.3',
        build: '45',
        os: 'iOS 18.1',
      ));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('AboutPage', () {
    testWidgets('shows the version and build and no support buttons', (
      tester,
    ) async {
      await tester.pumpWidget(localized(AboutPage(env: FakeEnv().env)));
      await tester.pumpAndSettle();

      expect(find.text('Libre BM6'), findsOneWidget);
      expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
      expect(find.textContaining('not affiliated'), findsOneWidget);
      expect(find.text('Contact support'), findsNothing);
      expect(find.text('Report a bug'), findsNothing);
    });

    testWidgets('opens the open-source licenses page', (tester) async {
      await tester.pumpWidget(localized(AboutPage(env: FakeEnv().env)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open-Source Licenses'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(LicensePage), findsOneWidget);
    });

    testWidgets('has no Terms or Privacy Policy rows', (tester) async {
      await tester.pumpWidget(localized(AboutPage(env: FakeEnv().env)));
      await tester.pumpAndSettle();

      expect(find.text('Terms of Service'), findsNothing);
      expect(find.text('Privacy Policy'), findsNothing);
      expect(find.text('Open-Source Licenses'), findsOneWidget);
    });
  });

  group('HelpPage', () {
    const details = 'App 1.2.3 (45) / Android 17 (API 37)';

    Future<Uri> tapAndCapture(WidgetTester tester, String button) async {
      final env = FakeEnv();
      await tester.pumpWidget(localized(HelpPage(env: env.env)));
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      return env.opened.single;
    }

    void expectNewIssue(Uri uri) {
      expect(uri.scheme, 'https');
      expect(uri.host, 'github.com');
      expect(uri.path, '/Rogue-Tinkerer-LLC/libre-bm6/issues/new');
      expect(uri.queryParameters.keys, ['body']);
      expect(uri.toString(), isNot(contains('+')));
      expect(uri.toString(), contains('%20'));
    }

    testWidgets('Contact support opens a new issue with the details', (
      tester,
    ) async {
      final uri = await tapAndCapture(tester, 'Contact support');

      expectNewIssue(uri);
      expect(uri.queryParameters['body'], 'How can we help?\n\n\n$details');
    });

    testWidgets('Report a bug opens a new issue with prompts and details', (
      tester,
    ) async {
      final uri = await tapAndCapture(tester, 'Report a bug');

      expectNewIssue(uri);
      expect(
        uri.queryParameters['body'],
        'What happened:\n\nWhat you expected:\n\nSteps to reproduce:'
        '\n\n\n$details',
      );
    });

    testWidgets('shows the link when nothing can open it', (tester) async {
      final env = FakeEnv()..canOpenLinks = false;
      await tester.pumpWidget(localized(HelpPage(env: env.env)));
      await tester.tap(find.text('Report a bug'));
      await tester.pumpAndSettle();

      const url = 'https://github.com/Rogue-Tinkerer-LLC/libre-bm6/issues/new';
      final message = find.text(
        'Nothing could open the link. Please visit $url.',
        findRichText: true,
      );
      expect(message, findsOneWidget);
      expect(
        find.ancestor(of: message, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );

      await tester.tapOnText(find.textRange.ofSubstring(url));
      expect(env.opened.last, Uri.parse(url));
    });
  });
}
