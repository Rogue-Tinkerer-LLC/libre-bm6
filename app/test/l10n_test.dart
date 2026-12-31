import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // A build regenerates the strings but `flutter test` does not, so without
  // this an edit to the ARB file alone passes the tests and then ships.
  test('the generated strings match app_en.arb', () {
    final project = Directory.systemTemp.createTempSync('l10n_test');
    addTearDown(() => project.deleteSync(recursive: true));
    Directory('${project.path}/lib/l10n').createSync(recursive: true);
    for (final file in ['pubspec.yaml', 'l10n.yaml', 'lib/l10n/app_en.arb']) {
      File(file).copySync('${project.path}/$file');
    }

    final result = Process.runSync(
      'flutter',
      ['gen-l10n'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');

    for (final file in [
      'app_localizations.dart',
      'app_localizations_en.dart',
    ]) {
      expect(
        File('lib/l10n/$file').readAsStringSync(),
        File('${project.path}/lib/l10n/$file').readAsStringSync(),
        reason: 'lib/l10n/$file is stale. Run: (cd app && flutter gen-l10n)',
      );
    }
  });
}
