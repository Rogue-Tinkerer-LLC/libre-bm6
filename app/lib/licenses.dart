import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app.dart';

/// Adds the font's license to the licenses page. Flutter only finds those of
/// packages by itself.
void registerLicenses() => LicenseRegistry.addLicense(() async* {
  yield LicenseEntryWithLineBreaks(const [
    fontFamily,
  ], await rootBundle.loadString('assets/fonts/Inter-LICENSE.txt'));
});
