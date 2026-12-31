import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'app_env.dart';
import 'ble.dart';
import 'bluetooth_cache.dart';
import 'legal_text.dart';
import 'licenses.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  unawaited(clearBluetoothCache());
  final prefs = await SharedPreferences.getInstance();
  runApp(
    LibreBm6App(
      store: Store(prefs, termsDate: termsDate, termsHash: termsHash()),
      ble: Ble.platform,
      env: AppEnv.platform,
    ),
  );
}
