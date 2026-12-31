import 'dart:io';

import 'package:crypto/crypto.dart';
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

  test('the Terms are the ones pinned here', () {
    const reason =
        'The Terms text changed, so every user is asked to agree again. '
        'Update termsDate when the change is one of substance, regenerate the '
        'documents with $regenerateCommand, then update this date and hash on '
        'purpose.';
    expect(termsDate, '2026-12-30', reason: reason);
    expect(
      termsHash(),
      '29e0a641151c2eb81acaaa014a556f89f8005f00eb1430dbc6cf7c08d0750286',
      reason: reason,
    );
  });

  test('termsHash is the SHA-256 of TERMS.md', () {
    final bytes = File('../TERMS.md').readAsBytesSync();

    expect(termsHash(), sha256.convert(bytes).toString());
  });

  // The record stores a hash of the terms, so the policy must say so.
  test('the privacy policy names the agreement record and its hash', () {
    expect(
      l.privacyStored,
      contains('record of your agreement to the Terms of Service'),
    );
    expect(l.privacyStored, contains('SHA-256'));
  });
}
