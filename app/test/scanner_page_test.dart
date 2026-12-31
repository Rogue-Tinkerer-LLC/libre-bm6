import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/ble.dart';
import 'package:libre_bm6_app/devices_page.dart';
import 'package:libre_bm6_app/scanner_page.dart';
import 'package:libre_bm6_app/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';

import 'support.dart';

/// A store whose save takes until [write] completes.
class _SlowStore extends Store {
  _SlowStore(super.prefs) : super(termsDate: '', termsHash: '');

  final write = Completer<void>();

  @override
  Future<void> save(String id, String alias) async {
    await super.save(id, alias);
    await write.future;
  }
}

void main() {
  group('matchesDeviceId', () {
    test('requires the decrypted MAC to equal a MAC-shaped device ID', () {
      expect(matchesDeviceId(deviceId, deviceId), isTrue);
      expect(matchesDeviceId(deviceId.toLowerCase(), deviceId), isTrue);
      expect(matchesDeviceId(deviceId, '11:22:33:44:55:66'), isFalse);
    });

    test('accepts any MAC when the device ID is not a MAC', () {
      expect(matchesDeviceId('opaque-id', deviceId), isTrue);
    });
  });

  test('macSuffix is the last four hex digits', () {
    expect(macSuffix(deviceId), 'E5F6');
  });

  group('ScannerPage', () {
    Future<FakeBle> openScanner(WidgetTester tester, {FakeBle? ble}) async {
      ble ??= FakeBle();
      await pumpApp(tester, ble: ble);
      await tester.tap(find.text('Add'));
      // The progress bar never settles, so pump past the route transition.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      return ble;
    }

    testWidgets('says it is searching before anything is found', (
      tester,
    ) async {
      await openScanner(tester);

      expect(
        find.textContaining('Looking for battery monitors'),
        findsOneWidget,
      );
    });

    testWidgets('lists a device once and updates its voltage', (tester) async {
      final ble = await openScanner(tester);
      ble.scanResults
        ..add((deviceId: deviceId, advertisement: advertisement(voltage: 12.6)))
        ..add((
          deviceId: deviceId,
          advertisement: advertisement(voltage: 12.7),
        ));
      await tester.pump();

      expect(find.text(deviceId), findsOneWidget);
      expect(find.text('12.70 V'), findsOneWidget);
      expect(find.text('12.60 V'), findsNothing);
    });

    testWidgets('hides an advertisement whose MAC does not match', (
      tester,
    ) async {
      final ble = await openScanner(tester);
      ble.scanResults.add((
        deviceId: deviceId,
        advertisement: advertisement(mac: '11:22:33:44:55:66'),
      ));
      await tester.pump();

      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('saves a device under the chosen alias and returns', (
      tester,
    ) async {
      final ble = await openScanner(tester);
      ble.scanResults.add((deviceId: deviceId, advertisement: advertisement()));
      await tester.pump();
      await tester.tap(find.text(deviceId));
      await tester.pumpAndSettle();

      expect(find.text('Save As'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, 'Battery monitor E5F6'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Car');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Saved Battery Monitors'), findsOneWidget);
      expect(find.text('Car'), findsOneWidget);
      expect(find.text(deviceId), findsOneWidget);
    });

    testWidgets('shows when Bluetooth is off', (tester) async {
      await openScanner(tester, ble: FakeBle()..readiness = BleReadiness.off);

      expect(find.textContaining('Bluetooth is off'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('turning Bluetooth off stops the search and allows a retry', (
      tester,
    ) async {
      final ble = await openScanner(tester);
      ble.turnedOff.add(null);
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Bluetooth is off'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(ble.scanCancels, 1);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(ble.scanListens, 2);
      expect(
        find.textContaining('Looking for battery monitors'),
        findsOneWidget,
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(ble.turnedOff.hasListener, isFalse);
    });

    testWidgets('shows when permission is denied', (tester) async {
      await openScanner(
        tester,
        ble: FakeBle()..readiness = BleReadiness.denied,
      );

      expect(find.textContaining('needs permission'), findsOneWidget);
    });

    testWidgets('describes a scan error', (tester) async {
      final ble = await openScanner(tester);
      ble.scanResults.addError(
        UniversalBleException(
          code: UniversalBleErrorCode.bluetoothNotEnabled,
          message: 'off',
        ),
      );
      await tester.pump();

      expect(find.textContaining('Bluetooth is off'), findsOneWidget);
    });

    Future<void> pullDown(WidgetTester tester) async {
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('pulling down clears the list and scans again', (tester) async {
      final ble = await openScanner(tester);
      ble.scanResults.add((deviceId: deviceId, advertisement: advertisement()));
      await tester.pump();
      expect(find.text(deviceId), findsOneWidget);

      await pullDown(tester);

      expect(ble.scanListens, 2);
      expect(ble.scanCancels, 1);
      expect(find.text(deviceId), findsNothing);
      expect(
        find.textContaining('Looking for battery monitors'),
        findsOneWidget,
      );
    });

    testWidgets('pulling down works from the empty state', (tester) async {
      final ble = await openScanner(tester);

      await pullDown(tester);

      expect(ble.scanListens, 2);
    });

    testWidgets('pulling down while checking Bluetooth scans once', (
      tester,
    ) async {
      final ble = await openScanner(
        tester,
        ble: FakeBle()..readyGate = Completer(),
      );
      expect(find.textContaining('Checking Bluetooth'), findsOneWidget);
      await pullDown(tester);
      ble.readyGate!.complete(BleReadiness.ready);
      await tester.pump();

      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      for (final scan in ble.scanStreams) {
        scan.add((deviceId: deviceId, advertisement: advertisement()));
      }
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(ble.scanListens, 1);
      expect(ble.scanCancels, 1);
    });

    testWidgets('pulling down shows a failed readiness check', (tester) async {
      final ble = await openScanner(tester);
      ble.readiness = BleReadiness.off;

      await pullDown(tester);

      expect(ble.scanCancels, 1);
      expect(ble.scanListens, 1);
      expect(find.textContaining('Bluetooth is off'), findsOneWidget);
    });

    testWidgets('a failing scan cancel does not block pulling down', (
      tester,
    ) async {
      final ble = await openScanner(tester);
      ble
        ..readiness = BleReadiness.off
        ..scanCancelError = UniversalBleException(
          code: UniversalBleErrorCode.bluetoothNotEnabled,
          message: 'off',
        );

      await pullDown(tester);
      expect(find.textContaining('Bluetooth is off'), findsOneWidget);

      ble.readiness = BleReadiness.ready;
      await pullDown(tester);
      expect(ble.scanListens, 2);
      expect(
        find.textContaining('Looking for battery monitors'),
        findsOneWidget,
      );
    });

    testWidgets('leaving ignores a failing scan cancel', (tester) async {
      final ble = await openScanner(tester);
      ble.scanCancelError = UniversalBleException(
        code: UniversalBleErrorCode.bluetoothNotEnabled,
        message: 'off',
      );

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(ble.scanCancels, 1);
      expect(find.text('Saved Battery Monitors'), findsOneWidget);
    });

    /// Leaves the scanner and opens a new one before the old one is disposed.
    Future<void> reopenWhileLeaving(WidgetTester tester) async {
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.byType(ScannerPage, skipOffstage: false), findsNWidgets(2));
    }

    testWidgets('reopening while the old page leaves keeps scanning', (
      tester,
    ) async {
      final ble = await openScanner(tester);
      await reopenWhileLeaving(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ScannerPage), findsOneWidget);

      ble.advertise((deviceId: deviceId, advertisement: advertisement()));
      await tester.pump();
      expect(find.text(deviceId), findsOneWidget);
    });

    testWidgets('a leaving page that is still checking never scans', (
      tester,
    ) async {
      final oldCheck = Completer<BleReadiness>();
      final ble = await openScanner(
        tester,
        ble: FakeBle()..readyGate = oldCheck,
      );
      ble.readyGate = null;
      await reopenWhileLeaving(tester);
      oldCheck.complete(BleReadiness.ready);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ScannerPage), findsOneWidget);

      ble.advertise((deviceId: deviceId, advertisement: advertisement()));
      await tester.pump();
      expect(find.text(deviceId), findsOneWidget);
    });

    testWidgets('leaving during a slow save keeps the home page', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = _SlowStore(await SharedPreferences.getInstance());
      final ble = FakeBle();
      await tester.pumpWidget(
        localized(DevicesPage(store: store, ble: ble.ble, env: FakeEnv().env)),
      );
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      ble.advertise((deviceId: deviceId, advertisement: advertisement()));
      await tester.pump();
      await tester.tap(find.text(deviceId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ScannerPage), findsOneWidget);
      store.write.complete();
      await tester.pumpAndSettle();

      expect(find.text('Saved Battery Monitors'), findsOneWidget);
    });
  });
}
