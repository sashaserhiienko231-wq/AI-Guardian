import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_guardian/app/auth.dart';
import 'package:ai_guardian/app/providers.dart';

class _MemoryTokenStorage extends TokenStorage {
  String? accessToken = 'old-access';
  String? refreshToken = 'old-refresh';
  int clearCount = 0;
  int writeCount = 0;

  @override
  Future<(String?, String?)> read() async => (accessToken, refreshToken);

  @override
  Future<String?> refresh() async => refreshToken;

  @override
  Future<void> write(String access, String refresh) async {
    accessToken = access;
    refreshToken = refresh;
    writeCount++;
  }

  @override
  Future<void> clear() async {
    accessToken = null;
    refreshToken = null;
    clearCount++;
  }
}

class _AuthAdapter implements HttpClientAdapter {
  _AuthAdapter({
    this.rejectRefresh = false,
    this.failRefresh = false,
    this.keepRejectingProtectedRequests = false,
  });

  final bool rejectRefresh;
  final bool failRefresh;
  final bool keepRejectingProtectedRequests;
  int refreshRequests = 0;
  int protectedRequests = 0;

  ResponseBody _response(Object body, int status) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/api/v1/auth/refresh') {
      refreshRequests++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (failRefresh) return _response({'detail': 'Unavailable'}, 503);
      if (rejectRefresh) return _response({'detail': 'Invalid token'}, 401);
      return _response({
        'access_token': 'new-access',
        'refresh_token': 'new-refresh',
      }, 200);
    }

    protectedRequests++;
    if (!keepRejectingProtectedRequests &&
        options.headers['Authorization'] == 'Bearer new-access') {
      return _response({'ok': true}, 200);
    }
    return _response({'detail': 'Unauthorized'}, 401);
  }

  @override
  void close({bool force = false}) {}
}

class _NetworkFailureAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'Connection unavailable',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _UnavailableHealthAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    return ResponseBody.fromString(
      '{"detail":"Unavailable"}',
      503,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiClient _client(
  _AuthAdapter adapter,
  _MemoryTokenStorage storage, {
  void Function()? onSessionExpired,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://unit.test'));
  dio.httpClientAdapter = adapter;
  return ApiClient(
    dio: dio,
    tokenStorage: storage,
    onConnectivityChanged: (_) {},
    onSessionExpired: onSessionExpired ?? () {},
  )..setTokens('old-access', 'old-refresh');
}

void main() {
  test('Android debug API URL uses the emulator host bridge', () {
    expect(baseUrl, 'http://10.0.2.2:8000');
  });

  test('production Android API URLs require HTTPS and a non-local host', () {
    expect(
      validApiBaseUrl('https://api.example.com', requirePublicHttps: true),
      isTrue,
    );
    for (final url in [
      'http://api.example.com',
      'https://localhost',
      'https://127.0.0.1',
      'https://api.example.com?token=secret',
    ]) {
      expect(
        validApiBaseUrl(url, requirePublicHttps: true),
        isFalse,
        reason: url,
      );
    }
    expect(
      validApiBaseUrl('http://192.168.1.20:8000', requirePublicHttps: false),
      isTrue,
    );
  });

  test('a network GET is retried at most once', () async {
    final adapter = _NetworkFailureAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://unit.test'))
      ..httpClientAdapter = adapter;
    final client = ApiClient(
      dio: dio,
      tokenStorage: _MemoryTokenStorage(),
      onConnectivityChanged: (_) {},
      onSessionExpired: () {},
    );

    await expectLater(
      client.getMap('/api/v1/protected'),
      throwsA(isA<DioException>()),
    );

    expect(adapter.requests, 2);
  });

  test('health checks stop after three attempts', () async {
    final adapter = _UnavailableHealthAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://unit.test'))
      ..httpClientAdapter = adapter;
    final statuses = <ApiConnectivity>[];
    final client = ApiClient(
      dio: dio,
      tokenStorage: _MemoryTokenStorage(),
      onConnectivityChanged: statuses.add,
      onSessionExpired: () {},
    );

    await client.checkConnectivity();

    expect(adapter.requests, 3);
    expect(statuses.last, ApiConnectivity.disconnected);
  });

  test('401 authentication errors are not shown as network failures', () {
    final request = RequestOptions(path: '/api/v1/auth/login');
    final error = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 401,
        data: {'detail': 'Invalid credentials'},
      ),
      type: DioExceptionType.badResponse,
    );

    expect(
      friendlyApiError(error, ukrainian: true),
      'Електронна адреса або пароль неправильні.',
    );
    expect(
      friendlyApiError(error, ukrainian: true),
      isNot('Сервіс безпеки недоступний або час очікування запиту вичерпано.'),
    );
  });

  test('Gemini provider diagnostics survive 503 error mapping', () {
    const detail = 'Gemini: Invalid API key';
    final request = RequestOptions(path: '/api/v1/assistant/chat');
    final error = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 503,
        data: {'detail': detail},
      ),
      type: DioExceptionType.badResponse,
    );

    expect(friendlyApiError(error, ukrainian: true), detail);
  });

  test(
    'concurrent 401 responses share refresh and retry with new token',
    () async {
      final adapter = _AuthAdapter();
      final storage = _MemoryTokenStorage();
      final client = _client(adapter, storage);

      final responses = await Future.wait(
        List.generate(10, (_) => client.getMap('/api/v1/protected')),
      );

      expect(responses, everyElement({'ok': true}));
      expect(adapter.refreshRequests, 1);
      expect(adapter.protectedRequests, 20);
      expect(storage.writeCount, 1);
      expect(storage.clearCount, 0);
      expect(client.dio.options.headers['Authorization'], 'Bearer new-access');
    },
  );

  test('temporary refresh failure preserves stored credentials', () async {
    final adapter = _AuthAdapter(failRefresh: true);
    final storage = _MemoryTokenStorage();
    final client = _client(adapter, storage);

    await expectLater(
      client.getMap('/api/v1/protected'),
      throwsA(isA<DioException>()),
    );

    expect(adapter.refreshRequests, 1);
    expect(storage.accessToken, 'old-access');
    expect(storage.refreshToken, 'old-refresh');
    expect(storage.clearCount, 0);
  });

  test('rejected refresh clears credentials and expires the session', () async {
    final adapter = _AuthAdapter(rejectRefresh: true);
    final storage = _MemoryTokenStorage();
    var expired = 0;
    final client = _client(adapter, storage, onSessionExpired: () => expired++);

    await expectLater(
      client.getMap('/api/v1/protected'),
      throwsA(isA<DioException>()),
    );

    expect(storage.clearCount, 1);
    expect(storage.accessToken, isNull);
    expect(expired, 1);
  });

  test('a retry is attempted only once', () async {
    final adapter = _AuthAdapter(keepRejectingProtectedRequests: true);
    final storage = _MemoryTokenStorage();
    final client = _client(adapter, storage);

    await expectLater(
      client.getMap('/api/v1/protected'),
      throwsA(isA<DioException>()),
    );

    expect(adapter.refreshRequests, 1);
    expect(adapter.protectedRequests, 2);
    expect(storage.clearCount, 1);
  });
}
