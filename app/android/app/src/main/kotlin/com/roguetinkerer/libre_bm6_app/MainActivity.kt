package com.roguetinkerer.libre_bm6_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.roguetinkerer.libre_bm6_app/bluetooth_cache",
        ).setMethodCallHandler { _, result ->
            // universal_ble keeps device addresses in this file and has no API to clear it.
            getSharedPreferences("com.navideck.universal_ble.services", MODE_PRIVATE)
                .edit().clear().apply()
            result.success(null)
        }
    }
}
