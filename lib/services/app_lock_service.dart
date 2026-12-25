import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UnlockResult { ok, wrong, lockedOut }

class UnlockOutcome {
  final UnlockResult result;
  final Duration wait;
  const UnlockOutcome(this.result, [this.wait = Duration.zero]);
}

/// PIN / biometric lock. Only a salted PBKDF2 hash of the PIN is stored, in
/// the platform key store; repeated wrong attempts back off exponentially.
class AppLockService {
  AppLockService._();
  static final instance = AppLockService._();

  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static const _pinKey = 'makari_v2_lock_pin';
  static const _failKey = 'makari_v2_lock_fail';
  static const _untilKey = 'makari_v2_lock_until';
  static const _timeoutPref = 'makari_v2_lock_timeout';
  static const _bioPref = 'makari_v2_lock_bio';
  static const _iterations = 150000;
  static const maxFreeAttempts = 5;

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> isEnabled() async =>
      (await _storage.read(key: _pinKey))?.isNotEmpty ?? false;

  static bool isValidPin(String pin) => RegExp(r'^\d{4,12}$').hasMatch(pin);

  Future<List<int>> _hash(String pin, List<int> salt) async {
    final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _iterations, bits: 256);
    return (await kdf.deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt))
        .extractBytes();
  }

  Future<void> setPin(String pin) async {
    if (!isValidPin(pin)) throw ArgumentError('الرمز يجب أن يكون من 4 إلى 12 رقمًا.');
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await _hash(pin, salt);
    await _storage.write(
        key: _pinKey, value: 'v1:${base64Url.encode(salt)}:${base64Url.encode(hash)}');
    await _resetFailures();
    changes.value++;
  }

  Future<UnlockOutcome> verify(String pin) async {
    final until = int.tryParse(await _storage.read(key: _untilKey) ?? '') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (until > now) {
      return UnlockOutcome(UnlockResult.lockedOut, Duration(milliseconds: until - now));
    }
    final stored = await _storage.read(key: _pinKey);
    final parts = stored?.split(':');
    if (parts == null || parts.length != 3 || parts.first != 'v1') {
      return const UnlockOutcome(UnlockResult.ok);
    }
    final salt = base64Url.decode(parts[1]);
    final expected = base64Url.decode(parts[2]);
    final actual = await _hash(pin, salt);
    var diff = expected.length ^ actual.length;
    for (var i = 0; i < expected.length && i < actual.length; i++) {
      diff |= expected[i] ^ actual[i];
    }
    if (diff == 0) {
      await _resetFailures();
      return const UnlockOutcome(UnlockResult.ok);
    }
    final fails = (int.tryParse(await _storage.read(key: _failKey) ?? '') ?? 0) + 1;
    await _storage.write(key: _failKey, value: '$fails');
    if (fails >= maxFreeAttempts) {
      final seconds = min(900, 30 * pow(2, fails - maxFreeAttempts).toInt());
      await _storage.write(key: _untilKey, value: '${now + seconds * 1000}');
      return UnlockOutcome(UnlockResult.lockedOut, Duration(seconds: seconds));
    }
    return const UnlockOutcome(UnlockResult.wrong);
  }

  Future<void> _resetFailures() async {
    await _storage.delete(key: _failKey);
    await _storage.delete(key: _untilKey);
  }

  Future<void> disable() async {
    await _storage.delete(key: _pinKey);
    await _resetFailures();
    await (await SharedPreferences.getInstance()).remove(_bioPref);
    changes.value++;
  }

  Future<int> timeoutMinutes() async =>
      (await SharedPreferences.getInstance()).getInt(_timeoutPref) ?? 1;

  Future<void> setTimeoutMinutes(int minutes) async {
    await (await SharedPreferences.getInstance()).setInt(_timeoutPref, minutes);
    changes.value++;
  }

  Future<bool> biometricEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_bioPref) ?? false;

  Future<void> setBiometricEnabled(bool value) async {
    await (await SharedPreferences.getInstance()).setBool(_bioPref, value);
    changes.value++;
  }

  Future<bool> biometricAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'افتح مكاري سوفت لإدارة الشبكات',
        biometricOnly: true,
      );
    } catch (_) {
      return false;
    }
  }
}
