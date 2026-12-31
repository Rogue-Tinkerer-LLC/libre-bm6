import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const deviceId = 'A1:B2:C3:D4:E5:F6';

const agreement = {
  'date': '2026-12-30',
  'hash': 'abc',
  'agreedAt': '2026-12-30T21:04:05.000Z',
};

Future<Store> reload({
  String termsDate = '2026-12-30',
  String termsHash = 'abc',
}) async => Store(
  await SharedPreferences.getInstance(),
  termsDate: termsDate,
  termsHash: termsHash,
  now: () => DateTime.utc(2026, 12, 30, 21, 4, 5).toLocal(),
);

void main() {
  group('Store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('starts with the terms not accepted and no devices', () async {
      final store = await reload();

      expect(store.termsAccepted, isFalse);
      expect(store.devices, isEmpty);
    });

    test('persists the date, the hash, and when the user agreed', () async {
      await (await reload()).acceptTerms();

      expect((await reload()).termsAccepted, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('termsAgreement')!), agreement);
    });

    test('asks again when only the date of the Terms changes', () async {
      await (await reload()).acceptTerms();

      expect((await reload(termsDate: '2026-12-31')).termsAccepted, isFalse);
    });

    test('asks again when only the hash of the Terms changes', () async {
      await (await reload()).acceptTerms();

      expect((await reload(termsHash: 'abd')).termsAccepted, isFalse);
    });

    test('replaces the old fingerprint, which is not an agreement', () async {
      SharedPreferences.setMockInitialValues({'acceptedTerms': 'abc'});
      final store = await reload();
      expect(store.termsAccepted, isFalse);

      await store.acceptTerms();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'termsAgreement'});
    });

    test('persists added, renamed, and removed devices', () async {
      final store = await reload();
      await store.save(deviceId, 'Car');
      await store.save('11:22:33:44:55:66', 'Boat');
      await store.save(deviceId, 'Truck');

      final reloaded = await reload();
      expect(
        [for (final d in reloaded.devices) (d.id, d.alias)],
        [(deviceId, 'Truck'), ('11:22:33:44:55:66', 'Boat')],
      );

      await reloaded.remove(deviceId);
      expect(
        [for (final d in (await reload()).devices) d.id],
        ['11:22:33:44:55:66'],
      );
    });

    group('unreadable saved data', () {
      Future<Store> reloadWith(Map<String, Object> values) async {
        SharedPreferences.setMockInitialValues(values);
        return reload();
      }

      test('treats invalid JSON as no devices', () async {
        expect((await reloadWith({'devices': 'not json'})).devices, isEmpty);
      });

      test('treats an entry missing its alias as no devices', () async {
        final store = await reloadWith({'devices': '[{"id":"x"}]'});

        expect(store.devices, isEmpty);
      });

      for (final (name, value) in <(String, Object)>[
        ('a non-string', 5),
        ('invalid JSON', 'not json'),
        ('JSON that is not an object', '["2026-12-30","abc"]'),
        for (final field in agreement.keys) ...[
          ('no $field', jsonEncode({...agreement}..remove(field))),
          ('a non-string $field', jsonEncode({...agreement, field: 5})),
        ],
        for (final time in [
          'x',
          '2026-02-31T21:04:05.000Z',
          '2026-12-30',
          '2026-12-30T21:04:05.000',
        ])
          ('the time $time', jsonEncode({...agreement, 'agreedAt': time})),
      ]) {
        test('treats an agreement with $name as not accepted', () async {
          final store = await reloadWith({'termsAgreement': value});

          expect(store.termsAccepted, isFalse);
        });
      }
    });

    test('notifies listeners on change', () async {
      final store = await reload();
      var notified = 0;
      store.addListener(() => notified++);

      await store.save(deviceId, 'Car');
      await store.remove(deviceId);
      await store.acceptTerms();

      expect(notified, 3);
    });
  });
}
