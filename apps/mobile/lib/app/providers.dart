import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'strings.dart';
import 'auth.dart';

const configuredApiBaseUrl = String.fromEnvironment('API_BASE_URL');
final baseUrl = configuredApiBaseUrl.trim().isNotEmpty
    ? configuredApiBaseUrl.trim()
    : defaultTargetPlatform == TargetPlatform.android
    ? (kReleaseMode
          ? 'https://api-unconfigured.invalid'
          : 'http://10.0.2.2:8000')
    : 'http://127.0.0.1:8000';

bool validApiBaseUrl(String value, {required bool requirePublicHttps}) {
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return false;
  if (uri.hasQuery || uri.hasFragment) return false;
  if (!{'http', 'https'}.contains(uri.scheme.toLowerCase())) return false;
  if (!requirePublicHttps) return true;
  final host = uri.host.toLowerCase();
  return uri.scheme.toLowerCase() == 'https' &&
      uri.userInfo.isEmpty &&
      host != 'localhost' &&
      host != '127.0.0.1' &&
      host != '::1' &&
      !host.endsWith('.localhost') &&
      !host.endsWith('.local') &&
      !host.endsWith('.internal') &&
      !host.endsWith('.test') &&
      !host.endsWith('.invalid') &&
      !RegExp(r'^[0-9.]+$').hasMatch(host) &&
      !host.contains(':');
}

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) =>
      throw StateError('SharedPreferences must be initialized at startup.'),
);

enum ApiConnectivity {
  unknown,
  connecting,
  connected,
  disconnected,
  reconnecting,
  error,
}

class ApiConnectivityController extends Notifier<ApiConnectivity> {
  @override
  ApiConnectivity build() => ApiConnectivity.unknown;

  void update(ApiConnectivity value) => state = value;
}

final apiConnectivityProvider =
    NotifierProvider<ApiConnectivityController, ApiConnectivity>(
      ApiConnectivityController.new,
    );

class ApiClient {
  ApiClient({
    required void Function(ApiConnectivity status) onConnectivityChanged,
    required void Function() onSessionExpired,
    TokenStorage? tokenStorage,
    Dio? dio,
  }) : dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl,
               connectTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 8),
             ),
           ),
       _tokenStorage = tokenStorage ?? const TokenStorage(),
       _onSessionExpired = onSessionExpired,
       _onConnectivityChanged = onConnectivityChanged {
    _configurationError =
        defaultTargetPlatform == TargetPlatform.android &&
            kReleaseMode &&
            !validApiBaseUrl(baseUrl, requirePublicHttps: true)
        ? 'Android production builds require a public HTTPS API_BASE_URL.'
        : null;
    this.dio.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) async {
          if (error.response != null) {
            onConnectivityChanged(ApiConnectivity.connected);
          } else {
            onConnectivityChanged(ApiConnectivity.disconnected);
          }
          if (_shouldRetryRead(error)) {
            onConnectivityChanged(ApiConnectivity.reconnecting);
            await Future<void>.delayed(const Duration(milliseconds: 400));
            error.requestOptions.extra['networkRetry'] = true;
            try {
              handler.resolve(
                await this.dio.fetch<dynamic>(error.requestOptions),
              );
              onConnectivityChanged(ApiConnectivity.connected);
              return;
            } on DioException catch (retryError) {
              if (retryError.response == null) {
                onConnectivityChanged(ApiConnectivity.disconnected);
              }
              error = retryError;
            }
          }
          final path = error.requestOptions.path;
          if (path.contains('/auth/') || error.response?.statusCode != 401) {
            handler.next(error);
            return;
          }
          if (error.requestOptions.extra['authRetry'] == true) {
            await _tokenStorage.clear();
            clearTokens();
            _onSessionExpired();
            handler.next(error);
            return;
          }
          final requestAuthorization =
              error.requestOptions.headers['Authorization'];
          if (_accessToken != null &&
              requestAuthorization != 'Bearer $_accessToken') {
            await _retryWithCurrentToken(error, handler);
            return;
          }
          try {
            await _refreshSingleFlight();
          } catch (refreshError) {
            if (_isInvalidRefresh(refreshError)) {
              await _tokenStorage.clear();
              clearTokens();
              _onSessionExpired();
              handler.next(error);
            } else if (refreshError is DioException) {
              handler.next(refreshError);
            } else {
              handler.next(error);
            }
            return;
          }
          await _retryWithCurrentToken(error, handler);
        },
      ),
    );
    this.dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          onConnectivityChanged(ApiConnectivity.connected);
          handler.next(response);
        },
        onError: (error, handler) => handler.next(error),
      ),
    );
  }

  final Dio dio;
  final TokenStorage _tokenStorage;
  final void Function() _onSessionExpired;
  final void Function(ApiConnectivity status) _onConnectivityChanged;
  late final String? _configurationError;
  String? _accessToken;
  Future<void>? _refreshing;
  Future<void>? _healthCheck;

  bool _shouldRetryRead(DioException error) =>
      error.response == null &&
      error.requestOptions.method.toUpperCase() == 'GET' &&
      error.requestOptions.extra['networkRetry'] != true &&
      error.requestOptions.extra['skipNetworkRetry'] != true &&
      (error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout);

  void _ensureConfigured() {
    if (_configurationError != null) {
      _onConnectivityChanged(ApiConnectivity.error);
      throw ApiConfigurationException(_configurationError);
    }
  }

  Future<void> checkConnectivity() => _healthCheck ??= _checkConnectivity()
      .whenComplete(() => _healthCheck = null);

  Future<void> _checkConnectivity() async {
    try {
      _ensureConfigured();
    } on ApiConfigurationException {
      return;
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      _onConnectivityChanged(
        attempt == 0
            ? ApiConnectivity.connecting
            : ApiConnectivity.reconnecting,
      );
      try {
        await dio.get<Object?>(
          '/api/v1/health',
          options: Options(extra: {'skipNetworkRetry': true}),
        );
        _onConnectivityChanged(ApiConnectivity.connected);
        return;
      } on DioException {
        if (attempt < 2) {
          await Future<void>.delayed(
            Duration(milliseconds: 500 * (1 << attempt)),
          );
        }
      }
    }
    _onConnectivityChanged(ApiConnectivity.disconnected);
  }

  Future<void> _retryWithCurrentToken(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final access = _accessToken;
    if (access == null) {
      handler.next(error);
      return;
    }
    error.requestOptions.extra['authRetry'] = true;
    error.requestOptions.headers['Authorization'] = 'Bearer $access';
    try {
      handler.resolve(await dio.fetch<dynamic>(error.requestOptions));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  bool _isInvalidRefresh(Object error) {
    if (error is DioException) return error.response?.statusCode == 401;
    return error is FormatException || error is StateError;
  }

  Future<void> _refreshSingleFlight() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    final refresh = await _tokenStorage.refresh();
    if (refresh == null) throw StateError('No refresh session');
    final response = await dio.post<Object?>(
      '/api/v1/auth/refresh',
      data: {'refresh_token': refresh},
    );
    final data = response.data;
    if (data is! Map ||
        data['access_token'] is! String ||
        data['refresh_token'] is! String) {
      throw const FormatException('Invalid refresh response');
    }
    final access = data['access_token'] as String;
    final nextRefresh = data['refresh_token'] as String;
    await _tokenStorage.write(access, nextRefresh);
    setTokens(access, nextRefresh);
  }

  void setTokens(String access, String refresh) {
    _accessToken = access;
    dio.options.headers['Authorization'] = 'Bearer $access';
  }

  void clearTokens() {
    _accessToken = null;
    dio.options.headers.remove('Authorization');
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    _ensureConfigured();
    final data = (await dio.post<Object?>(path, data: body)).data;
    if (data is! Map) {
      throw const FormatException('Expected an object from the security API.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<List<dynamic>> getList(String path) async {
    _ensureConfigured();
    final data = (await dio.get<Object?>(path)).data;
    if (data is! List) {
      throw const FormatException('Expected a list from the security API.');
    }
    return List<dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getMap(String path) async {
    _ensureConfigured();
    final data = (await dio.get<Object?>(path)).data;
    if (data is! Map) {
      throw const FormatException('Expected an object from the security API.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<void> delete(String path) async {
    _ensureConfigured();
    await dio.delete<Object?>(path);
  }
}

class ApiConfigurationException implements Exception {
  const ApiConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum AuthStatus { initializing, unauthenticated, authenticated, error }

class AuthState {
  const AuthState(this.status, {this.user, this.message});
  final AuthStatus status;
  final Map<String, dynamic>? user;
  final String? message;
}

final tokenStorageProvider = Provider<TokenStorage>(
  (ref) => const TokenStorage(),
);
final authStateProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() => const AuthState(AuthStatus.initializing);

  Future<void> restore() async {
    try {
      final tokens = await ref.read(tokenStorageProvider).read();
      if (tokens.$1 == null || tokens.$2 == null) {
        state = const AuthState(AuthStatus.unauthenticated);
        return;
      }
      ref.read(apiProvider).setTokens(tokens.$1!, tokens.$2!);
      final user = await ref.read(apiProvider).getMap('/api/v1/auth/me');
      state = AuthState(AuthStatus.authenticated, user: user);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await logout();
        return;
      }
      state = AuthState(
        AuthStatus.error,
        message: friendlyApiError(error, ukrainian: ref.read(localeProvider)),
      );
    } catch (error) {
      state = AuthState(
        AuthStatus.error,
        message: friendlyApiError(error, ukrainian: ref.read(localeProvider)),
      );
    }
  }

  void expireSession() {
    state = const AuthState(AuthStatus.unauthenticated);
  }

  Future<void> login(String email, String password) async =>
      _authenticate('/api/v1/auth/login', email, password);
  Future<void> register(String email, String password) async =>
      _authenticate('/api/v1/auth/register', email, password);
  Future<void> _authenticate(String path, String email, String password) async {
    try {
      final response = await ref.read(apiProvider).post(path, {
        'email': email,
        'password': password,
      });
      final access = response['access_token'];
      final refresh = response['refresh_token'];
      final user = response['user'];
      if (access is! String || refresh is! String || user is! Map)
        throw const FormatException('Invalid authentication response');
      await ref.read(tokenStorageProvider).write(access, refresh);
      ref.read(apiProvider).setTokens(access, refresh);
      state = AuthState(
        AuthStatus.authenticated,
        user: Map<String, dynamic>.from(user),
      );
    } catch (error) {
      state = AuthState(
        AuthStatus.error,
        message: friendlyApiError(error, ukrainian: ref.read(localeProvider)),
      );
      rethrow;
    }
  }

  Future<void> logout() async {
    final refresh = await ref.read(tokenStorageProvider).refresh();
    try {
      if (refresh != null)
        await ref.read(apiProvider).post('/api/v1/auth/logout', {
          'refresh_token': refresh,
        });
    } catch (_) {}
    await ref.read(tokenStorageProvider).clear();
    ref.read(apiProvider).clearTokens();
    state = const AuthState(AuthStatus.unauthenticated);
  }
}

final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    tokenStorage: ref.read(tokenStorageProvider),
    onSessionExpired: () =>
        ref.read(authStateProvider.notifier).expireSession(),
    onConnectivityChanged: (status) =>
        ref.read(apiConnectivityProvider.notifier).update(status),
  ),
);

class LocaleController extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool('locale_uk') ?? true;

  void setLocale(bool ukrainian) {
    state = ukrainian;
    unawaited(
      _persistBooleanPreference(
        ref.read(sharedPreferencesProvider),
        'locale_uk',
        ukrainian,
      ),
    );
  }

  void toggle() => setLocale(!state);
}

final localeProvider = NotifierProvider<LocaleController, bool>(
  LocaleController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() =>
      (ref.watch(sharedPreferencesProvider).getBool('dark_theme') ?? true)
      ? ThemeMode.dark
      : ThemeMode.light;

  void setDark(bool dark) {
    state = dark ? ThemeMode.dark : ThemeMode.light;
    unawaited(
      _persistBooleanPreference(
        ref.read(sharedPreferencesProvider),
        'dark_theme',
        dark,
      ),
    );
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class SidebarController extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool('sidebar_expanded') ?? true;

  void toggle() {
    state = !state;
    unawaited(_persist(state));
  }

  Future<void> _persist(bool expanded) async {
    await _persistBooleanPreference(
      ref.read(sharedPreferencesProvider),
      'sidebar_expanded',
      expanded,
    );
  }
}

final sidebarExpandedProvider = NotifierProvider<SidebarController, bool>(
  SidebarController.new,
);

Future<void> _persistBooleanPreference(
  SharedPreferences preferences,
  String key,
  bool value,
) async {
  try {
    await preferences.setBool(key, value);
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'AI Guardian',
        context: ErrorDescription('while saving $key preference'),
      ),
    );
  }
}

String friendlyApiError(Object error, {required bool ukrainian}) {
  final strings = AppStrings(ukrainian);
  if (error is ApiConfigurationException) {
    return ukrainian
        ? 'Production API не налаштовано. Для Android Release задайте публічний HTTPS API_BASE_URL.'
        : 'Production API is not configured. Set a public HTTPS API_BASE_URL for Android Release.';
  }
  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status == 422) return strings.invalidInput;
    if (status == 401) return strings.authenticationFailed;
    if (status == 429) return strings.serviceBusy;
    if (status == 503) {
      final response = error.response?.data;
      if (response is Map && response['detail'] is String) {
        return response['detail'] as String;
      }
      return strings.serviceMisconfigured;
    }
    return strings.apiUnavailableError;
  }
  return strings.unexpectedError;
}
