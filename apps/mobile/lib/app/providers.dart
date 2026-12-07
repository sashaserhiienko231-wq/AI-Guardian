import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'strings.dart';

const baseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://localhost:8000',
);
const _secureStorage = FlutterSecureStorage();

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) =>
      throw StateError('SharedPreferences must be initialized at startup.'),
);

enum ApiConnectivity { unknown, connected, unavailable }

class ApiConnectivityController extends Notifier<ApiConnectivity> {
  @override
  ApiConnectivity build() => ApiConnectivity.unknown;

  void update(bool connected) {
    state = connected ? ApiConnectivity.connected : ApiConnectivity.unavailable;
  }
}

final apiConnectivityProvider =
    NotifierProvider<ApiConnectivityController, ApiConnectivity>(
      ApiConnectivityController.new,
    );

class ApiClient {
  ApiClient({required void Function(bool connected) onConnectivityChanged})
    : dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          headers: null,
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          onConnectivityChanged(true);
          handler.next(response);
        },
        onError: (error, handler) {
          onConnectivityChanged(error.response != null);
          handler.next(error);
        },
      ),
    );
  }

  final Dio dio;
  String? accessToken;

  void setAccessToken(String? token) => accessToken = token;

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final data = (await dio.post<Object?>(
      path,
      data: body,
      options: _authOptions(),
    )).data;
    if (data is! Map) {
      throw const FormatException('Expected an object from the security API.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<List<dynamic>> getList(String path) async {
    final data = (await dio.get<Object?>(path, options: _authOptions())).data;
    if (data is! List) {
      throw const FormatException('Expected a list from the security API.');
    }
    return List<dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getMap(String path) async {
    final data = (await dio.get<Object?>(path, options: _authOptions())).data;
    if (data is! Map) {
      throw const FormatException('Expected an object from the security API.');
    }
    return Map<String, dynamic>.from(data);
  }

  Options _authOptions() => Options(
    headers: accessToken == null
        ? null
        : {'Authorization': 'Bearer $accessToken'},
  );
}

class AuthState {
  const AuthState({this.accessToken, this.refreshToken, this.loading = false});
  final String? accessToken;
  final String? refreshToken;
  final bool loading;
  bool get authenticated => accessToken != null;
}

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    _restore();
    return const AuthState(loading: true);
  }

  Future<void> _restore() async {
    final access = await _secureStorage.read(key: 'access_token');
    final refresh = await _secureStorage.read(key: 'refresh_token');
    ref.read(apiProvider).setAccessToken(access);
    state = AuthState(accessToken: access, refreshToken: refresh);
  }

  Future<void> login(String email, String password) =>
      _authenticate('/api/v1/auth/login', email, password);
  Future<void> register(String email, String password) =>
      _authenticate('/api/v1/auth/register', email, password);

  Future<void> _authenticate(String path, String email, String password) async {
    state = AuthState(
      accessToken: state.accessToken,
      refreshToken: state.refreshToken,
      loading: true,
    );
    final result = await ref.read(apiProvider).post(path, {
      'email': email,
      'password': password,
    });
    await _store(result);
  }

  Future<void> logout() async {
    if (state.refreshToken != null) {
      try {
        await ref.read(apiProvider).post('/api/v1/auth/logout', {
          'refresh_token': state.refreshToken,
        });
      } catch (_) {}
    }
    await _secureStorage.deleteAll();
    ref.read(apiProvider).setAccessToken(null);
    state = const AuthState();
  }

  Future<bool> refresh() async {
    final refreshToken = state.refreshToken;
    if (refreshToken == null) return false;
    try {
      final result = await ref.read(apiProvider).post('/api/v1/auth/refresh', {
        'refresh_token': refreshToken,
      });
      await _store(result);
      return true;
    } catch (_) {
      await logout();
      return false;
    }
  }

  Future<void> _store(Map<String, dynamic> result) async {
    final access = result['access_token'] as String?;
    final refresh = result['refresh_token'] as String?;
    if (access == null || refresh == null) {
      throw const FormatException('Invalid authentication response.');
    }
    await _secureStorage.write(key: 'access_token', value: access);
    await _secureStorage.write(key: 'refresh_token', value: refresh);
    ref.read(apiProvider).setAccessToken(access);
    state = AuthState(accessToken: access, refreshToken: refresh);
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    onConnectivityChanged: (connected) =>
        ref.read(apiConnectivityProvider.notifier).update(connected),
  ),
);

class LocaleController extends Notifier<bool> {
  @override
  bool build() => true;

  void setLocale(bool ukrainian) => state = ukrainian;
  void toggle() => state = !state;
}

final localeProvider = NotifierProvider<LocaleController, bool>(
  LocaleController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  void setDark(bool dark) => state = dark ? ThemeMode.dark : ThemeMode.light;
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
    try {
      await ref
          .read(sharedPreferencesProvider)
          .setBool('sidebar_expanded', expanded);
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'AI Guardian',
          context: ErrorDescription('while saving sidebar preference'),
        ),
      );
    }
  }
}

final sidebarExpandedProvider = NotifierProvider<SidebarController, bool>(
  SidebarController.new,
);

String friendlyApiError(Object error, {required bool ukrainian}) {
  final strings = AppStrings(ukrainian);
  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status == 422) return strings.invalidInput;
    if (status == 429) return strings.serviceBusy;
    if (status == 503) return strings.serviceMisconfigured;
    return strings.apiUnavailableError;
  }
  return strings.unexpectedError;
}
