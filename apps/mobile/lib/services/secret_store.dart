import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Protected storage for the secrets of the own server.
abstract interface class SecretStore {
  Future<String> read();

  /// An empty [token] removes the stored one.
  Future<void> write(String token);

  /// The random key that keeps the data of this device apart on a server.
  Future<String> readDeviceKey();
  Future<void> writeDeviceKey(String key);

  /// Whoever knows the key can read the history and the suspicious messages, so
  /// it cannot be guessable.
  static String newDeviceKey() {
    final random = Random.secure();
    return base64UrlEncode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
  }
}

/// Android Keystore, the Keychain of Apple, Windows Data Protection or the
/// Secret Service of a Linux desktop.
///
/// A browser has nothing like that: the plugin encrypts the values, but keeps
/// the key next to them. The settings say so.
class SystemSecretStore implements SecretStore {
  const SystemSecretStore();

  static const _storage = FlutterSecureStorage(
    // The check in the background runs while the phone is locked. The secrets
    // stay on this device and out of its backups.
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    // The newer keychain of macOS opens only for programs with the paid
    // signature of a developer.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  static const _token = 'server_token';
  static const _device = 'mailbox_key';

  @override
  Future<String> read() => _read(_token);

  @override
  Future<void> write(String token) => _write(_token, token);

  @override
  Future<String> readDeviceKey() => _read(_device);

  @override
  Future<void> writeDeviceKey(String key) => _write(_device, key);

  static Future<String> _read(String key) =>
      _guard(() async => await _storage.read(key: key) ?? '');

  static Future<void> _write(String key, String value) => _guard(
    () => value.isEmpty ? _delete(key) : _storage.write(key: key, value: value),
  );

  static Future<void> _delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on PlatformException {
      // A Mac refuses to delete a value that does not exist.
      if (await _storage.containsKey(key: key)) rethrow;
    }
  }

  /// A browser fails in its own way, for example on a page without HTTPS. The
  /// callers know only the exception of the other systems.
  static Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException {
      rethrow;
    } on Object catch (error) {
      throw PlatformException(code: 'secret_store', message: '$error');
    }
  }
}
