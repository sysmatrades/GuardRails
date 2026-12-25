import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../models/models.dart';

enum AuthStatus { loading, signedOut, signedIn }

/// Owns the backend session: Discord OAuth token, server URL preference and
/// local security settings (biometric/PIN gate). The token lives in Android
/// secure storage (Keystore-backed EncryptedSharedPreferences/DataStore).
class AuthController extends ChangeNotifier {
  AuthController({FlutterSecureStorage? storage, ApiClient? apiClient})
      : _storage = storage ?? const FlutterSecureStorage(),
        _injectedApi = apiClient;

  static const _kSessionKey = 'guardrails.session';
  static const _kBaseUrlKey = 'guardrails.baseUrl';
  static const _kBiometricKey = 'guardrails.biometric';
  static const _kPinKey = 'guardrails.pin';

  final FlutterSecureStorage _storage;
  final ApiClient? _injectedApi;

  AuthStatus _status = AuthStatus.loading;
  AuthSession? _session;
  ApiClient? _api;
  SharedPreferences? _prefs;
  String? _baseUrlOverride;
  bool _biometricEnabled = false;
  bool _signOutExpired = false;

  AuthStatus get status => _status;
  AuthSession? get session => _session;
  AppUser? get user => _session?.user;
  bool get isSignedIn => _status == AuthStatus.signedIn && _session != null;
  bool get signedOutExpired => _signOutExpired;
  bool get biometricEnabled => _biometricEnabled;
  bool get biometricAvailable => _prefs?.getBool('guardrails.biometric.available') ?? false;
  SharedPreferences? get prefs => _prefs;
  String? get baseUrlOverride => _baseUrlOverride;

  String get baseUrl => _api?.baseUrl ?? kDefaultBackend;

  ApiClient get api {
    final client = _api;
    if (client == null) throw StateError('AuthController.init() has not completed');
    return client;
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final savedUrl = _prefs!.getString(_kBaseUrlKey)?.trim();
    _baseUrlOverride = (savedUrl == null || savedUrl.isEmpty) ? null : savedUrl;
    _biometricEnabled = _prefs!.getBool(_kBiometricKey) ?? false;
    final injected = _injectedApi;
    if (injected != null && _baseUrlOverride != null) {
      injected.baseUrl = _baseUrlOverride!;
    }
    _api = injected ?? ApiClient(baseUrl: _baseUrlOverride ?? kDefaultBackend);

    AuthSession? saved;
    try {
      final raw = await _storage.read(key: _kSessionKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) saved = AuthSession.fromJson(decoded);
      }
    } catch (_) {
      saved = null;
    }

    if (saved != null && saved.token.isNotEmpty && !saved.isExpired) {
      _session = saved;
      _api!.token = saved.token;
      _status = AuthStatus.signedIn;
    } else {
      if (saved != null) await _deleteStoredSession();
      _status = AuthStatus.signedOut;
    }
    notifyListeners();

    if (_status == AuthStatus.signedIn) unawaited(refreshMe());
  }

  Future<void> _persistSession(AuthSession session) async {
    try {
      await _storage.write(key: _kSessionKey, value: jsonEncode(session.toJson()));
    } catch (_) {
      // If secure storage is temporarily unavailable, keep the in-memory
      // session for this run rather than dropping the sign-in.
    }
  }

  Future<void> _deleteStoredSession() async {
    try {
      await _storage.delete(key: _kSessionKey);
    } catch (_) {
      // Nothing else to clear.
    }
  }

  /// Refresh the Discord profile attached to the current session.
  Future<void> refreshMe() async {
    final current = _session;
    if (current == null || _api == null) return;
    try {
      final me = await _api!.me();
      final latest = _session;
      if (latest == null || latest.token != current.token) return;
      final updated = AuthSession(
        token: latest.token,
        expiresAt: latest.expiresAt,
        user: me.user ?? latest.user,
        legacy: me.legacy,
      );
      _session = updated;
      await _persistSession(updated);
      notifyListeners();
    } on UnauthorizedException {
      await signOut(expired: true);
    } catch (_) {
      // Offline start: keep the cached profile; polls surface connection errors.
    }
  }

  /// Exchange a one-time login ticket (from the OAuth deep link) for a session.
  Future<AuthSession> completeLogin(String ticket) async {
    final session = await _api!.exchangeTicket(ticket);
    if (session.token.isEmpty) {
      throw ApiException('GuardRails did not return a session token.');
    }
    final withExpiry = AuthSession(
      token: session.token,
      expiresAt: session.expiresAt > 0
          ? session.expiresAt
          : DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch ~/ 1000,
      user: session.user,
      legacy: session.legacy,
    );
    _session = withExpiry;
    _api!.token = withExpiry.token;
    _signOutExpired = false;
    _status = AuthStatus.signedIn;
    await _persistSession(withExpiry);
    notifyListeners();
    unawaited(refreshMe());
    return withExpiry;
  }

  Future<void> signOut({bool expired = false}) async {
    final wasSignedIn = _session != null;
    _session = null;
    if (_api != null) _api!.token = null;
    _status = AuthStatus.signedOut;
    _signOutExpired = expired;
    await _deleteStoredSession();
    notifyListeners();
    if (wasSignedIn) {
      // Best effort server acknowledgement; the session is stateless.
      unawaited(_api?.logout());
    }
  }

  /// Clear an "expired" notice once it has been shown on the login screen.
  void clearSignOutNotice() {
    if (!_signOutExpired) return;
    _signOutExpired = false;
    notifyListeners();
  }

  Future<void> setBaseUrl(String? raw) async {
    var next = (raw ?? '').trim();
    if (next.isNotEmpty && !next.startsWith('http://') && !next.startsWith('https://')) {
      next = 'https://$next';
    }
    if (next.endsWith('/')) next = next.substring(0, next.length - 1);
    final normalized = next.isEmpty ? null : next;
    if (normalized == _baseUrlOverride) return;
    if (normalized != null) {
      final uri = Uri.tryParse(normalized);
      if (uri == null || uri.host.isEmpty) {
        throw ApiException('Enter a valid server URL, e.g. https://guardrails.example.com');
      }
    }
    _baseUrlOverride = normalized;
    if (normalized == null) {
      await _prefs?.remove(_kBaseUrlKey);
    } else {
      await _prefs?.setString(_kBaseUrlKey, normalized);
    }
    // A session token is only valid for the server that issued it.
    await signOut();
    _api!.baseUrl = normalized ?? kDefaultBackend;
    notifyListeners();
  }

  Future<void> setBiometricEnabled(bool value) async {
    _biometricEnabled = value;
    await _prefs?.setBool(_kBiometricKey, value);
    notifyListeners();
  }

  Future<void> markBiometricAvailable(bool value) async {
    if (biometricAvailable == value) return;
    await _prefs?.setBool('guardrails.biometric.available', value);
    notifyListeners();
  }

  /// Salted PIN hash kept in the same Keystore-backed store as the session.
  Future<String?> readPinHash() async {
    try {
      return await _storage.read(key: _kPinKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> writePinHash(String value) async {
    try {
      await _storage.write(key: _kPinKey, value: value);
    } catch (_) {
      // PIN lock still works for this process if secure storage is unavailable.
    }
  }

  Future<void> clearPinHash() async {
    try {
      await _storage.delete(key: _kPinKey);
    } catch (_) {
      // Nothing else to clear.
    }
  }

  @override
  void dispose() {
    _api?.close();
    super.dispose();
  }
}
