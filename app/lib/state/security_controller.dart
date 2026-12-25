import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import 'auth_controller.dart';

/// App-open lock: 4–6 digit PIN and/or device biometrics. The PIN is stored as
/// a salted SHA-256 hash in secure storage; the biometric flag and bottom-nav
/// blur preference live in SharedPreferences.
class SecurityController extends ChangeNotifier {
  SecurityController(this._auth) {
    _auth.addListener(_onAuthChanged);
  }

  /// SharedPreferences flag: ask for the app PIN/biometrics before sending an
  /// order on a live account.
  static const String kConfirmLiveOrdersKey = 'guardrails.confirmLiveOrders';

  final AuthController _auth;
  final LocalAuthentication _local = LocalAuthentication();

  bool _locked = false;
  bool _biometricsEnrolled = false;
  bool _deviceSupported = false;
  bool _authenticating = false;
  String? _pinHash;
  bool _pinLoaded = false;
  String? _error;

  bool get locked => _locked && _auth.isSignedIn;
  bool get lockEnabled => _auth.biometricEnabled;
  bool get hasPin => _pinHash != null && _pinHash!.isNotEmpty;
  bool get biometricsEnrolled => _biometricsEnrolled;
  bool get deviceSupportsBiometrics => _deviceSupported || _biometricsEnrolled;
  bool get authenticating => _authenticating;
  bool get confirmLiveOrders => _auth.prefs?.getBool(kConfirmLiveOrdersKey) ?? false;
  String? get error => _error;

  void _onAuthChanged() {
    if (_auth.isSignedIn) {
      if (!_pinLoaded) unawaited(_loadPin());
      if (_auth.biometricEnabled && !_locked) _locked = true;
    } else {
      _locked = false;
      _error = null;
    }
    notifyListeners();
  }

  Future<void> _loadPin() async {
    _pinLoaded = true;
    _pinHash = await _auth.readPinHash();
    _healOrphanedLock();
    notifyListeners();
  }

  Future<void> init() async {
    _pinLoaded = true;
    _pinHash = await _auth.readPinHash();
    try {
      _deviceSupported = await _local.isDeviceSupported();
      final available = await _local.getAvailableBiometrics();
      _biometricsEnrolled = available.isNotEmpty;
    } catch (_) {
      _deviceSupported = false;
      _biometricsEnrolled = false;
    }
    await _auth.markBiometricAvailable(_biometricsEnrolled || _deviceSupported);
    _healOrphanedLock();
    if (_auth.isSignedIn && _auth.biometricEnabled && _pinHash != null) {
      _locked = true;
    }
    notifyListeners();
  }

  /// If the PIN hash vanished (e.g. secure storage was cleared) but the lock
  /// flag survived in SharedPreferences, the lock could never be unlocked —
  /// so turn the flag off and fall back to the lock-setup prompt.
  void _healOrphanedLock() {
    if (_pinHash == null && _auth.biometricEnabled) {
      _locked = false;
      unawaited(_auth.setBiometricEnabled(false));
    }
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Biometrics
  // -------------------------------------------------------------------------

  Future<bool> unlockWithBiometrics() => _authenticate(
        reason: 'Unlock GuardRails',
        unlockOnSuccess: true,
      );

  /// Re-authenticate for a sensitive action (placing a live order) without
  /// touching the app-lock state.
  Future<bool> confirmWithBiometrics() => _authenticate(
        reason: 'Confirm live order',
        unlockOnSuccess: false,
      );

  Future<bool> _authenticate({
    required String reason,
    required bool unlockOnSuccess,
  }) async {
    if (_authenticating) return false;
    _authenticating = true;
    _error = null;
    notifyListeners();
    try {
      final ok = await _local.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      if (ok && unlockOnSuccess) _locked = false;
      return ok;
    } on LocalAuthException catch (e) {
      _error = _messageFor(e.code);
      return false;
    } on PlatformException catch (e) {
      _error = e.message ?? 'Biometric authentication is unavailable.';
      return false;
    } catch (_) {
      _error = 'Biometric authentication is unavailable on this device.';
      return false;
    } finally {
      _authenticating = false;
      notifyListeners();
    }
  }

  String _messageFor(LocalAuthExceptionCode code) {
    switch (code) {
      case LocalAuthExceptionCode.userCanceled:
      case LocalAuthExceptionCode.systemCanceled:
      case LocalAuthExceptionCode.timeout:
        return '';
      case LocalAuthExceptionCode.noBiometricHardware:
        return 'This device has no biometric hardware. Use your PIN.';
      case LocalAuthExceptionCode.noBiometricsEnrolled:
        return 'No biometrics are enrolled on this device. Use your PIN.';
      case LocalAuthExceptionCode.temporaryLockout:
      case LocalAuthExceptionCode.biometricLockout:
        return 'Biometrics are temporarily locked. Use your PIN.';
      default:
        return 'Biometric authentication failed. Use your PIN.';
    }
  }

  // -------------------------------------------------------------------------
  // PIN
  // -------------------------------------------------------------------------

  String _hash(String salt, String pin) {
    return sha256.convert(utf8.encode('$salt:$pin')).toString();
  }

  bool _pinMatches(String pin) {
    final stored = _pinHash;
    if (stored == null || !stored.contains(':')) return false;
    final parts = stored.split(':');
    final expected = _hash(parts[0], pin);
    final actual = parts.length > 1 ? parts[1] : '';
    var diff = expected.length ^ actual.length;
    for (var i = 0; i < min(expected.length, actual.length); i++) {
      diff |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Check the PIN without unlocking the app (used for order confirmation).
  bool checkPin(String pin) => _pinMatches(pin);

  bool verifyPin(String pin) {
    if (!_pinMatches(pin)) return false;
    _locked = false;
    _error = null;
    notifyListeners();
    return true;
  }

  Future<void> setPin(String pin) async {
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final salt = base64UrlEncode(saltBytes);
    _pinHash = '$salt:${_hash(salt, pin)}';
    await _auth.writePinHash(_pinHash!);
    notifyListeners();
  }

  Future<void> setLockEnabled(bool enabled) async {
    await _auth.setBiometricEnabled(enabled);
    if (enabled) {
      _locked = false;
    }
    notifyListeners();
  }

  Future<void> setConfirmLiveOrders(bool enabled) async {
    await _auth.prefs?.setBool(kConfirmLiveOrdersKey, enabled);
    notifyListeners();
  }

  Future<void> disableLock() async {
    await _auth.clearPinHash();
    _pinHash = null;
    await _auth.setBiometricEnabled(false);
    await _auth.prefs?.setBool(kConfirmLiveOrdersKey, false);
    _locked = false;
    notifyListeners();
  }

  void lockNow() {
    if (!lockEnabled || !hasPin) return;
    _locked = true;
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }
}
