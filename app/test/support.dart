import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/app.dart';
import 'package:libre_bm6_app/app_env.dart';
import 'package:libre_bm6_app/ble.dart';
import 'package:libre_bm6_app/l10n/app_localizations.dart';
import 'package:libre_bm6_app/legal_text.dart';
import 'package:libre_bm6_app/store.dart';
import 'package:libre_bm6_universal_ble/libre_bm6_universal_ble.dart';
import 'package:shared_preferences/shared_preferences.dart';

const deviceId = 'A1:B2:C3:D4:E5:F6';

LiveData frame({
  double voltage = 12.6,
  int temperature = 20,
  int status = 0,
  int stateOfCharge = 80,
}) => LiveData(
  temperature: temperature,
  status: status,
  stateOfCharge: stateOfCharge,
  voltage: voltage,
  rapidAccelerations: 0,
  rapidDecelerations: 0,
);

Advertisement advertisement({String mac = deviceId, double voltage = 12.6}) =>
    Advertisement(
      mac: mac,
      voltage: voltage,
      stateOfCharge: 80,
      status: 0,
      crankingVoltage: 0,
      crankingStatus: 0,
    );

/// Bluetooth with no radio: tests push results through the controllers.
class FakeBle {
  BleReadiness readiness = BleReadiness.ready;
  final scanStreams = <StreamController<ScanResult>>[];
  final liveStreams = <StreamController<LiveData>>[];
  final turnedOff = StreamController<void>.broadcast();
  int scanListens = 0;
  int scanCancels = 0;

  /// Whether the phone is scanning. It runs one scan, which every listener
  /// shares and any cancel stops.
  bool scanning = false;

  /// Thrown by a scan cancel, as stopping a scan does while Bluetooth is off.
  Object? scanCancelError;

  /// How long a live-data cancel takes to disconnect.
  Duration liveCancelDelay = Duration.zero;

  /// When set, `ready` waits for it instead of answering [readiness] at once.
  Completer<BleReadiness>? readyGate;

  /// The most recent scan.
  StreamController<ScanResult> get scanResults => scanStreams.last;

  /// Reports [result] as the phone's scan does: to nobody once it stopped.
  void advertise(ScanResult result) {
    if (!scanning) return;
    for (final scan in scanStreams) {
      if (scan.hasListener) scan.add(result);
    }
  }

  // The async onCancel callbacks return futures from the test zone, which
  // the widget tester's fake clock can complete.
  Ble get ble => Ble(
    scan: () {
      final controller = StreamController<ScanResult>(
        onListen: () {
          scanListens++;
          scanning = true;
        },
        onCancel: () async {
          scanCancels++;
          scanning = false;
          if (scanCancelError case final error?) throw error;
        },
      );
      scanStreams.add(controller);
      return controller.stream;
    },
    liveData: (id) {
      late final StreamController<LiveData> controller;
      controller = StreamController<LiveData>(
        onCancel: () async {
          if (liveCancelDelay == Duration.zero) return;
          await Future<void>.delayed(liveCancelDelay);
          // A phone has one link per device, so this ends every stream on it.
          for (final other in liveStreams) {
            if (other != controller) unawaited(other.close());
          }
        },
      );
      liveStreams.add(controller);
      return controller.stream;
    },
    ready: () async => await readyGate?.future ?? readiness,
    turnedOff: () => turnedOff.stream,
  );
}

class FakeEnv {
  bool canOpenLinks = true;
  String os = androidDetails('17', 37);
  final opened = <Uri>[];

  AppEnv get env => AppEnv(
    info: () async => (version: '1.2.3', build: '45', os: os),
    openUri: (uri) async {
      opened.add(uri);
      return canOpenLinks;
    },
  );
}

/// Preferences in which the current Terms are accepted.
Map<String, Object> get accepted => {
  'termsAgreement': jsonEncode({
    'date': termsDate,
    'hash': termsHash(),
    'agreedAt': '2026-12-30T21:04:05.000Z',
  }),
};

Future<Store> loadStore() async => Store(
  await SharedPreferences.getInstance(),
  termsDate: termsDate,
  termsHash: termsHash(),
);

Future<Store> pumpApp(
  WidgetTester tester, {
  Map<String, Object>? prefs,
  FakeBle? ble,
  FakeEnv? env,
}) async {
  SharedPreferences.setMockInitialValues(prefs ?? accepted);
  final store = await loadStore();
  await tester.pumpWidget(
    LibreBm6App(
      store: store,
      ble: (ble ?? FakeBle()).ble,
      env: (env ?? FakeEnv()).env,
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Widget localized(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);
