import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenStorage {
  const TokenStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;
  static const _access = 'ai_guardian.access_token';
  static const _refresh = 'ai_guardian.refresh_token';

  Future<(String?, String?)> read() async =>
      (await _storage.read(key: _access), await _storage.read(key: _refresh));
  Future<void> write(String access, String refresh) async {
    await _storage.write(key: _access, value: access);
    await _storage.write(key: _refresh, value: refresh);
  }

  Future<String?> refresh() => _storage.read(key: _refresh);
  Future<void> clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
  }
}
