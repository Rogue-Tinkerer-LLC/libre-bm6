import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Clears the device addresses the Bluetooth plugin keeps on Android.
Future<void> clearBluetoothCache() async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await const MethodChannel('com.roguetinkerer.libre_bm6_app/bluetooth_cache')
        .invokeMethod<void>('clear');
  } catch (_) {
    // A failed cleanup must never stop a delete or the app's start.
  }
}
