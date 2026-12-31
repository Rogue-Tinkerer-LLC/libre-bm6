import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/app.dart';
import 'package:libre_bm6_app/main.dart' as app;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

const channelName = 'com.roguetinkerer.libre_bm6_app/bluetooth_cache';
const cacheFile = 'com.navideck.universal_ble.services';

final saved = {
  ...accepted,
  'devices': jsonEncode([
    {'id': deviceId, 'alias': 'Car'},
  ]),
};

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel(channelName);

  /// The number of saved devices at each clear.
  late List<int> clears;

  void mockChannel({Exception? error}) =>
      messenger.setMockMethodCallHandler(channel, (call) async {
        clears.add((await loadStore()).devices.length);
        if (error != null) throw error;
        return null;
      });

  setUp(() {
    clears = [];
    SharedPreferences.setMockInitialValues(saved);
    mockChannel();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  final errors = {
    'a platform error': PlatformException(code: 'error'),
    'a missing plugin': MissingPluginException(),
  };

  group('deleting a battery monitor', () {
    test('clears the plugin cache once the delete is saved', () async {
      await (await loadStore()).remove(deviceId);

      expect(clears, [0]);
    });

    for (final MapEntry(key: name, value: error) in errors.entries) {
      test('succeeds despite $name', () async {
        mockChannel(error: error);

        await (await loadStore()).remove(deviceId);

        expect(clears, hasLength(1));
        expect((await loadStore()).devices, isEmpty);
      });
    }

    test('calls nothing on iPhone', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      await (await loadStore()).remove(deviceId);

      expect(clears, isEmpty);
      expect((await loadStore()).devices, isEmpty);
    });
  });

  testWidgets('clears the plugin cache again once a closed monitor page has '
      'disconnected', (tester) async {
    final ble = FakeBle()..liveCancelDelay = const Duration(minutes: 1);
    await pumpApp(tester, prefs: saved, ble: ble);
    await tester.tap(find.text('Car'));
    await tester.pumpAndSettle();
    expect(ble.liveStreams, hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(clears, isEmpty);

    await tester.tap(find.byTooltip('Actions for Car'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(clears, [0], reason: 'only the delete has cleared it');

    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(clears, [0, 0]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  group('starting the app', () {
    testWidgets('clears the plugin cache once', (tester) async {
      await app.main();
      await tester.pumpAndSettle();

      expect(clears, hasLength(1));
      expect(find.byType(LibreBm6App), findsOneWidget);
    });

    for (final MapEntry(key: name, value: error) in errors.entries) {
      testWidgets('succeeds despite $name', (tester) async {
        mockChannel(error: error);

        await app.main();
        await tester.pumpAndSettle();

        expect(clears, hasLength(1));
        expect(find.text('Car'), findsOneWidget);
      });
    }

    testWidgets('calls nothing on iPhone', (tester) async {
      await app.main();
      await tester.pumpAndSettle();

      expect(clears, isEmpty);
      expect(find.text('Car'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  // No Dart test can run the Kotlin, and a wrong name there fails silently.
  test('MainActivity names the channel and the plugin cache file', () {
    final source = File(
      'android/app/src/main/kotlin/com/roguetinkerer/libre_bm6_app/'
      'MainActivity.kt',
    ).readAsStringSync();

    expect(source, contains('"$channelName"'));
    expect(source, contains('"$cacheFile"'));
  });

  test('universal_ble still uses the same cache file', () {
    final config = File('.dart_tool/package_config.json').absolute;
    final packages =
        (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
    final root =
        packages.singleWhere((p) => p['name'] == 'universal_ble')['rootUri']
            as String;
    final plugin = File.fromUri(
      config.uri
          .resolve('$root/')
          .resolve(
            'android/src/main/kotlin/com/navideck/universal_ble/'
            'UniversalBlePlugin.kt',
          ),
    );

    expect(
      plugin.readAsStringSync().contains('"$cacheFile"'),
      isTrue,
      reason:
          'universal_ble renamed its cache file. '
          'The cleanup in MainActivity.kt must follow.',
    );
  });
}
