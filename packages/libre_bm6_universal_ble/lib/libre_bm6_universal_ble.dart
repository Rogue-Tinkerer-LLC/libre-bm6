/// Reads the BM6 battery monitor through `universal_ble`.
library;

import 'dart:async';

import 'package:libre_bm6/libre_bm6.dart';
import 'package:universal_ble/universal_ble.dart';

export 'package:libre_bm6/libre_bm6.dart';

/// Scans for monitors and yields their decrypted advertisements (passive
/// mode).
///
/// Scanning starts on listen and stops when the subscription is cancelled.
/// On Android it scans in low latency mode.
/// Cancelling never throws.
/// Compare [Advertisement.mac] to `deviceId` where the platform reports a MAC.
///
/// On Linux this is suited to testing only. BlueZ keeps every block it has
/// seen for a device and gives no signal for which one is current. The first
/// result replays that cache as if it were current. After that, only a block
/// never seen before is yielded, so a reading that recurs is missed.
/// Observed 2026-11-14 with `universal_ble` 3.3.0.
Stream<({String deviceId, Advertisement advertisement})> scan() {
  // BlueZ reports every block it has cached under its fake company id, so
  // only entries that were not in the device's previous result are current.
  final previous = <String, List<ManufacturerData>>{};
  late final StreamSubscription<BleDevice> results;
  late final StreamController<({String deviceId, Advertisement advertisement})>
  controller;
  void onResult(BleDevice device) {
    if (!isSupportedName(device.name)) return;
    final seen = previous[device.deviceId] ?? const [];
    previous[device.deviceId] = device.manufacturerDataList;
    for (final entry in device.manufacturerDataList) {
      if (seen.contains(entry)) continue;
      final advertisement = decodeManufacturerData(
        entry.companyId,
        entry.payload,
      );
      if (advertisement != null) {
        controller.add((
          deviceId: device.deviceId,
          advertisement: advertisement,
        ));
      }
    }
  }

  controller = StreamController(
    onListen: () {
      results = UniversalBle.scanStream.listen(
        onResult,
        onError: controller.addError,
      );
      UniversalBle.startScan(
        scanFilter: ScanFilter(withServices: [serviceUuid]),
        // Android defaults to low power, which is slow to notice a monitor
        // that comes into range.
        platformConfig: PlatformConfig(
          android: AndroidOptions(scanMode: AndroidScanMode.lowLatency),
        ),
      ).catchError(controller.addError);
    },
    onCancel: () async {
      // A scan that cannot be stopped (Bluetooth off) is not running, and
      // Dart returns a failed cancel on every later cancel.
      try {
        await results.cancel();
      } catch (_) {}
      await UniversalBle.stopScan().catchError((Object _) {});
    },
  );
  return controller.stream;
}

/// Connects to [deviceId], sends the start-live-data command, and yields
/// live-data frames (active mode), about one per second.
///
/// Cancelling the subscription disconnects. The stream ends if the device
/// disconnects or setup fails. A notification that is not 16 bytes arrives
/// as an [ArgumentError] event and does not end the stream.
///
/// On Linux, call [scan] first in the same process. The `universal_ble`
/// Linux backend only knows devices a scan has reported, so setup otherwise
/// fails with a `deviceNotFound` [UniversalBleException].
Stream<LiveData> liveData(String deviceId) {
  final subscriptions = <StreamSubscription<Object?>>[];
  late final StreamController<LiveData> controller;
  late final Future<void> started;
  // A disconnect can close the stream before a late error arrives.
  void addError(Object error, StackTrace stackTrace) {
    if (!controller.isClosed) controller.addError(error, stackTrace);
  }

  // Setup failure and cancel both tear down, and a paused listener delays the
  // cancel that follows a failure.
  Future<void>? stopped;
  Future<void> stop() => stopped ??= () async {
    for (final subscription in subscriptions) {
      // A failed cancel must not keep the device connected.
      try {
        await subscription.cancel();
      } catch (_) {}
    }
    await UniversalBle.disconnect(deviceId);
  }();

  Future<void> start() async {
    await UniversalBle.connect(deviceId);
    // Listen before writing so the first frames cannot be missed.
    subscriptions.add(
      UniversalBle.characteristicValueStream(
        deviceId,
        notifyUuid,
      ).map(decodeNotification).listen((data) {
        if (data != null && !controller.isClosed) controller.add(data);
      }, onError: addError),
    );
    subscriptions.add(
      UniversalBle.connectionStream(deviceId).listen((connected) {
        if (!connected) controller.close();
      }),
    );
    await UniversalBle.discoverServices(deviceId);
    await UniversalBle.subscribeNotifications(
      deviceId,
      serviceUuid,
      notifyUuid,
    );
    // The spec's vendor flow writes without response, but the command
    // characteristic declares only `write`, and the plugin's Android backend
    // refuses a write without response on it.
    await UniversalBle.write(
      deviceId,
      serviceUuid,
      commandUuid,
      startLiveDataCommand,
      withoutResponse: false,
    );
  }

  controller = StreamController(
    onListen: () => started = start().catchError((Object e, StackTrace s) {
      addError(e, s);
      controller.close();
      return stop();
    }),
    onCancel: () async {
      // A cancel during setup must not leave the device connected.
      await started;
      await stop();
    },
  );
  return controller.stream;
}
