import "package:flutter/foundation.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:local_auth/local_auth.dart";

/// Fingerprint login (انگلی کے نشان سے لاگ اِن).
/// Credentials live in flutter_secure_storage (Android Keystore /
/// Windows DPAPI), never in SharedPreferences. On web there is no
/// fingerprint login: every call safely reports unavailable and the
/// password form stays the way in.
class BiometricLogin {
  BiometricLogin._();
  static final BiometricLogin instance = BiometricLogin._();

  final _auth = LocalAuthentication();
  final _storage = const FlutterSecureStorage();

  static const _kEnabled = "bio_enabled";
  static const _kUser = "bio_username";
  static const _kPass = "bio_password";
  static const _kServer = "bio_server";

  /// True when this device can do fingerprint/face unlock.
  Future<bool> available() async {
    if (kIsWeb) return false;
    try {
      return await _auth.isDeviceSupported() &&
          await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  Future<bool> enabled() async {
    if (kIsWeb) return false;
    try {
      return await _storage.read(key: _kEnabled) == "1";
    } catch (_) {
      return false;
    }
  }

  Future<void> enable(String username, String password, String server) async {
    await _storage.write(key: _kUser, value: username.trim());
    await _storage.write(key: _kPass, value: password);
    await _storage.write(key: _kServer, value: server);
    await _storage.write(key: _kEnabled, value: "1");
  }

  Future<void> disable() async {
    try {
      for (final k in [_kEnabled, _kUser, _kPass, _kServer]) {
        await _storage.delete(key: k);
      }
    } catch (_) {}
  }

  /// Ask for the fingerprint; on success return saved credentials.
  Future<({String username, String password, String server})?> unlock(
      String reason) async {
    if (kIsWeb) return null;
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
      if (!ok) return null;
      final u = await _storage.read(key: _kUser);
      final p = await _storage.read(key: _kPass);
      final s = await _storage.read(key: _kServer);
      if (u == null || p == null) return null;
      return (username: u, password: p, server: s ?? "");
    } catch (_) {
      return null;
    }
  }
}
