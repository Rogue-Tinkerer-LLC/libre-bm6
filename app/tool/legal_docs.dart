// Writes TERMS.md and PRIVACY.md at the repository root from the English
// strings. Runs under `flutter test` because the strings import Flutter:
//   (cd app && flutter test tool/legal_docs.dart)
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/legal_text.dart';

void main() {
  test('write TERMS.md and PRIVACY.md', () {
    final l = english;
    File('../TERMS.md').writeAsStringSync(termsMarkdown(l));
    File('../PRIVACY.md')
        .writeAsStringSync(renderMarkdown(l.privacyTitle, privacySections(l)));
  });
}
