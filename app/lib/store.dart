import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bluetooth_cache.dart';

class SavedDevice {
  const SavedDevice(this.id, this.alias);

  final String id;
  final String alias;
}

/// Terms acceptance and saved devices, persisted in app-local preferences.
///
/// Acceptance is stored as the date and the hash of the Terms that were
/// accepted and the time of the agreement, so any change to the Terms asks
/// again.
class Store extends ChangeNotifier {
  Store(
    this._prefs, {
    required this.termsDate,
    required this.termsHash,
    this.now = DateTime.now,
  }) : _devices = _decode(_prefs.get(_devicesKey));

  static const _agreementKey = 'termsAgreement';
  static const _oldFingerprintKey = 'acceptedTerms';
  static const _devicesKey = 'devices';

  final SharedPreferences _prefs;
  final String termsDate;
  final String termsHash;
  final DateTime Function() now;
  final List<SavedDevice> _devices;

  /// An unreadable agreement is no agreement, so the user is asked again.
  bool get termsAccepted {
    final json = _prefs.get(_agreementKey);
    if (json is! String) return false;
    try {
      final agreement = jsonDecode(json) as Map<String, dynamic>;
      final agreedAt = agreement['agreedAt'] as String;
      // Parsing alone accepts a date that does not exist, such as February 31.
      if (DateTime.parse(agreedAt).toUtc().toIso8601String() != agreedAt) {
        return false;
      }
      return agreement['date'] == termsDate && agreement['hash'] == termsHash;
    } catch (_) {
      return false;
    }
  }

  List<SavedDevice> get devices => List.unmodifiable(_devices);

  Future<void> acceptTerms() async {
    await _prefs.setString(
      _agreementKey,
      jsonEncode({
        'date': termsDate,
        'hash': termsHash,
        'agreedAt': now().toUtc().toIso8601String(),
      }),
    );
    await _prefs.remove(_oldFingerprintKey);
    notifyListeners();
  }

  /// Adds a device, or renames it if [id] is already saved.
  Future<void> save(String id, String alias) async {
    final index = _devices.indexWhere((d) => d.id == id);
    if (index < 0) {
      _devices.add(SavedDevice(id, alias));
    } else {
      _devices[index] = SavedDevice(id, alias);
    }
    await _persist();
  }

  Future<void> remove(String id) async {
    _devices.removeWhere((d) => d.id == id);
    await _persist();
    // A connection still being set up can write the address back afterwards.
    // The monitor page clears it again once that connection has closed.
    await clearBluetoothCache();
  }

  Future<void> _persist() async {
    notifyListeners();
    await _prefs.setString(
      _devicesKey,
      jsonEncode([
        for (final d in _devices) {'id': d.id, 'alias': d.alias},
      ]),
    );
  }

  /// Unreadable saved data is treated as an empty list, so a bad value
  /// cannot stop the app from starting.
  static List<SavedDevice> _decode(Object? json) {
    if (json is! String) return [];
    try {
      return [
        for (final d in jsonDecode(json) as List<dynamic>)
          SavedDevice(d['id'] as String, d['alias'] as String),
      ];
    } catch (_) {
      return [];
    }
  }
}
