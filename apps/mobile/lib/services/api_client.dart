import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Server address built into the application. It can be changed in Settings.
///
/// The access token is never compiled in: anyone could read it from the file.
const builtInServer = String.fromEnvironment('API_BASE_URL');

/// What the settings suggest while there is no server. The browser version comes
/// from a server and can reach only this one, but nobody is connected to it
/// before entering an invitation.
String get suggestedServer => kIsWeb ? Uri.base.origin : '';

/// Preferences that the check in the background needs too.
const serverUrlKey = 'server_url';
const languageKey = 'language_ukrainian';

/// Address and access token of an optional AI Guardian server.
class ServerSettings {
  const ServerSettings({this.url = '', this.token = ''});

  final String url;
  final String token;

  bool get isConfigured => url.isNotEmpty;

  /// Whether the address means the very device it is entered on.
  bool get isThisDevice {
    final host = Uri.tryParse(url)?.host ?? '';
    return host == 'localhost' ||
        host == '::1' ||
        RegExp(r'^127(\.\d{1,3}){3}$').hasMatch(host);
  }

  /// Whether the server runs on this device or in the own network.
  ///
  /// One on the internet may sleep between requests: its first answer takes
  /// longer, and every question wakes it.
  bool get isNear => isPrivateHost(Uri.tryParse(url)?.host ?? '');

  /// Finds the line that the owner of a server sends to a person, also in the
  /// middle of a message: `aiguardian://address/#token`.
  ///
  /// It is no web address on purpose: a browser would keep the token in its
  /// history.
  static ServerSettings? invitation(String input) {
    final found = RegExp(
      r'aiguardian://([^/#\s]+)/?#([\w+/=-]{32,})',
      caseSensitive: false,
    ).firstMatch(input);
    if (found == null) return null;
    final url = normalize('https://${found[1]}');
    if (url == null || url.isEmpty) return null;
    return ServerSettings(url: url, token: found[2]!);
  }

  /// Cleans up a typed address. Returns null when it cannot be used.
  ///
  /// Plain HTTP is accepted only for this device and for private networks: over
  /// the internet it would expose the token and the checked content.
  static String? normalize(String input) {
    var text = input.trim();
    if (text.isEmpty) return '';
    if (!text.contains('://')) {
      final host = Uri.tryParse('http://$text')?.host ?? '';
      text = '${isPrivateHost(host) ? 'http' : 'https'}://$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme == 'http' && !isPrivateHost(uri.host))) {
      return null;
    }
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  static bool isPrivateHost(String host) {
    if (host == 'localhost' || host == '::1' || host.endsWith('.local')) {
      return true;
    }
    final match = RegExp(
      r'^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$',
    ).firstMatch(host);
    if (match == null) return false;
    final first = int.parse(match[1]!);
    final second = int.parse(match[2]!);
    return first == 10 ||
        first == 127 ||
        (first == 192 && second == 168) ||
        (first == 172 && second >= 16 && second <= 31);
  }
}

enum ApiConnectivity {
  notConfigured,
  unknown,
  connected,
  unauthorized,
  unavailable,
}

class ApiClient {
  ApiClient({
    required void Function(ApiConnectivity state) onConnectivityChanged,
    ServerSettings settings = const ServerSettings(),
    String deviceKey = '',
  }) : _settings = settings,
       _dio = Dio(
         BaseOptions(
           baseUrl: settings.url,
           connectTimeout: const Duration(seconds: 6),
           sendTimeout: const Duration(seconds: 20),
           receiveTimeout: Duration(seconds: settings.isNear ? 20 : 60),
           // A redirect could send the token to another host.
           followRedirects: false,
           headers: {
             if (settings.token.isNotEmpty)
               'Authorization': 'Bearer ${settings.token}',
             // People share the server and its token. By this random key it
             // finds the history, the lessons and the mailbox of one of them.
             if (deviceKey.isNotEmpty) 'X-Mailbox-Key': deviceKey,
           },
         ),
       ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          onConnectivityChanged(ApiConnectivity.connected);
          handler.next(response);
        },
        onError: (error, handler) {
          if (error.type != DioExceptionType.cancel) {
            onConnectivityChanged(switch (error.response?.statusCode) {
              null => ApiConnectivity.unavailable,
              401 => ApiConnectivity.unauthorized,
              _ => ApiConnectivity.connected,
            });
          }
          handler.next(error);
        },
      ),
    );
  }

  final ServerSettings _settings;
  final Dio _dio;

  bool get isConfigured => _settings.isConfigured;
  bool get isNear => _settings.isNear;

  Future<Map<String, dynamic>> getMap(String path) async =>
      _object((await _dio.get<Object?>(path)).data);

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async => _object(
    (await _dio.post<Object?>(
      path,
      data: body,
      options: timeout == null ? null : Options(receiveTimeout: timeout),
    )).data,
  );

  Future<String> getText(String path) async =>
      (await _dio.get<String>(
        path,
        options: Options(responseType: ResponseType.plain),
      )).data ??
      '';

  Future<Object?> delete(String path) async =>
      (await _dio.delete<Object?>(path)).data;

  void close() => _dio.close(force: true);

  static Map<String, dynamic> _object(Object? data) {
    if (data is! Map) {
      throw const FormatException('Expected an object from the security API.');
    }
    return Map<String, dynamic>.from(data);
  }
}
