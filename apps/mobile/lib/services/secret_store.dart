import 'dart:convert';
import 'dart:math';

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

/// Android Keystore on Android, Windows Data Protection on Windows.
class SystemSecretStore implements SecretStore {
  const SystemSecretStore();

  static const _storage = FlutterSecureStorage();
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

  static Future<String> _read(String key) async =>
      await _storage.read(key: key) ?? '';

  static Future<void> _write(String key, String value) => value.isEmpty
      ? _storage.delete(key: key)
      : _storage.write(key: key, value: value);
}
