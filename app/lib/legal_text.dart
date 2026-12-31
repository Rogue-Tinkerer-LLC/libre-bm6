import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'app_env.dart';
import 'l10n/app_localizations.dart';
import 'l10n/app_localizations_en.dart';
import 'linked_text.dart';

typedef LegalSection = (String heading, String body);

/// The English strings, usable before Flutter has loaded any locale data. Only
/// en_US date formats are built into intl; plain `en` throws until then.
final AppLocalizations english = AppLocalizationsEn('en_US');

/// The date shown at the top of the Terms, in ISO 8601.
const termsDate = '2026-12-30';

String termsDateLine(AppLocalizations l) =>
    l.termsUpdated(DateTime.parse(termsDate));

List<LegalSection> termsSections(AppLocalizations l) => [
  (l.termsSummaryHeading, l.termsSummary),
  (l.termsLicenseHeading, l.termsLicense),
  (l.termsWarrantyHeading, l.termsWarranty),
  (l.termsLiabilityHeading, l.termsLiability),
  (l.termsIndependentHeading, l.termsIndependent),
  (l.termsAccuracyHeading, l.termsAccuracy),
  (l.termsSafetyHeading, l.termsSafety),
  (l.termsFullLicenseHeading, l.termsFullLicense),
  (l.termsChangesHeading, l.termsChanges),
  (l.termsContactHeading, l.termsContact(issuesUrl)),
];

List<LegalSection> privacySections(AppLocalizations l) => [
  (l.privacySummaryHeading, l.privacySummary),
  (l.privacyStoredHeading, l.privacyStored),
  (l.privacyNotDoneHeading, l.privacyNotDone),
  (l.privacyBluetoothHeading, l.privacyBluetooth),
  (l.privacyBugReportHeading, l.privacyBugReport),
  (l.privacySourceHeading, l.privacySource),
  (l.privacyChangesHeading, l.privacyChanges),
  (l.privacyContactHeading, l.privacyContact(issuesUrl)),
];

const regenerateCommand = '(cd app && flutter test tool/legal_docs.dart)';

/// The Terms as Markdown: the exact content of TERMS.md when [l] is English.
String termsMarkdown(AppLocalizations l) =>
    renderMarkdown(l.termsTitle, termsSections(l), dateLine: termsDateLine(l));

/// A legal document as standalone Markdown, for the repository root.
String renderMarkdown(
  String title,
  List<LegalSection> sections, {
  String? dateLine,
}) {
  final out = StringBuffer()
    ..writeln(
      '<!-- Generated from app/lib/l10n/app_en.arb. '
      'Regenerate with: $regenerateCommand -->',
    )
    ..writeln()
    ..writeln('# $title');
  if (dateLine != null) {
    out
      ..writeln()
      ..writeln(dateLine);
  }
  for (final (heading, body) in sections) {
    final text = [
      for (final run in splitLinks(body)) run.link ? '<${run.text}>' : run.text,
    ].join();
    out
      ..writeln()
      ..writeln('## $heading')
      ..writeln()
      ..writeln(text);
  }
  return out.toString();
}

/// The SHA-256 of the English Terms, in lowercase hex. It equals the output of
/// `sha256sum TERMS.md`, whatever the user's language.
String termsHash() =>
    sha256.convert(utf8.encode(termsMarkdown(english))).toString();
