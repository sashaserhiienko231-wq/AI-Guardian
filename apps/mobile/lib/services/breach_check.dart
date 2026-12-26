import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

/// Looks a password up in Have I Been Pwned without revealing it.
///
/// The hash is calculated here and only its first five characters are sent.
/// The service returns all hashes that begin with them, and the comparison
/// happens on this device: https://haveibeenpwned.com/API/v3#PwnedPasswords
class BreachCheck {
  BreachCheck({Dio? client})
    : _client =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
            ),
          );

  static const address = 'https://api.pwnedpasswords.com/range/';
  static final _line = RegExp(r'^([0-9A-F]{35}):(\d+)$');

  final Dio _client;

  /// How often the password appears in known leaks; 0 when it does not.
  ///
  /// Throws when the service did not give a usable answer. That must never be
  /// shown as "no leaks".
  Future<int> count(String password) async {
    final hash = sha1.convert(utf8.encode(password)).toString().toUpperCase();
    final suffix = hash.substring(5);
    final response = await _client.get<String>(
      '$address${hash.substring(0, 5)}',
      options: Options(
        responseType: ResponseType.plain,
        // Rows with a zero count are added, so that the size of the answer
        // does not tell an observer which prefix was asked for.
        headers: {'Add-Padding': 'true'},
      ),
    );
    var known = false;
    for (final line in const LineSplitter().convert(response.data ?? '')) {
      final match = _line.firstMatch(line.trim());
      if (match == null) continue;
      known = true;
      if (match[1] == suffix) return int.parse(match[2]!);
    }
    if (!known) throw const FormatException('Not a list of hashes');
    return 0;
  }

  void close() => _client.close(force: true);
}
