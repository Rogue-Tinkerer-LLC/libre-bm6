import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/legal_text.dart';

void main() {
  final l = english;

  for (final (file, markdown) in [
    ('../TERMS.md', termsMarkdown(l)),
    ('../PRIVACY.md', renderMarkdown(l.privacyTitle, privacySections(l))),
  ]) {
    test('$file matches the in-app text', () {
      expect(
        File(file).readAsStringSync(),
        markdown,
        reason: '$file is stale. Regenerate it with: $regenerateCommand',
      );
    });
  }

  test('renderMarkdown writes headings, paragraphs, and autolinks', () {
    expect(
      renderMarkdown('Title', [('Head', 'See https://example.com/x.')]),
      '<!-- Generated from app/lib/l10n/app_en.arb. '
      'Regenerate with: $regenerateCommand -->\n'
      '\n'
      '# Title\n'
      '\n'
      '## Head\n'
      '\n'
      'See <https://example.com/x>.\n',
    );
  });

  test('renderMarkdown puts the date line between title and sections', () {
    expect(
      renderMarkdown('Title', [('Head', 'Body')], dateLine: 'Dated'),
      endsWith('# Title\n\nDated\n\n## Head\n\nBody\n'),
    );
  });

  test('the Terms open with their date', () {
    expect(
      termsMarkdown(l),
      contains('# Terms of Service\n\nLast updated: December 30, 2026\n\n## '),
    );
  });

  test('the Terms quote the label of the button that accepts them', () {
    expect(l.termsLicense, contains('"${l.accept}"'));
  });

  test('the first-launch intro names sections that exist', () {
    final headings = [for (final (heading, _) in termsSections(l)) heading];
    for (final named in [
      'No Warranty',
      'No Liability',
      'Readings May Be Wrong',
      'Safety',
    ]) {
      expect(l.termsGateIntro, contains(named));
      expect(headings, contains(named));
    }
  });

  group('fnv1a64', () {
    test('matches the published FNV-1a 64-bit vectors', () {
      expect(fnv1a64(''), 'cbf29ce484222325');
      expect(fnv1a64('a'), 'af63dc4c8601ec8c');
      expect(fnv1a64('foobar'), '85944171f73967e8');
    });

    test('is deterministic and changes with one character', () {
      expect(fnv1a64('Terms v1'), fnv1a64('Terms v1'));
      expect(fnv1a64('Terms v1'), isNot(fnv1a64('Terms v2')));
    });
  });

  test('termsFingerprint is stable and 16 hex digits', () {
    expect(termsFingerprint(), termsFingerprint());
    expect(termsFingerprint(), matches(RegExp(r'^[0-9a-f]{16}$')));
  });
}
