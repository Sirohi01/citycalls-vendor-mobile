import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'session_http.dart';

class ApiClient {
  ApiClient({required String baseUrl}) {
    _session = SessionHttp(
      _baseOptions(baseUrl),
      readStored: _readStored,
      writeStored: _writeStored,
      onExpired: () => sessionExpired.value = true,
    );
    dio = _session.primary;
  }

  static const _accessTokenKey = 'citycalls_access_token';
  static const _refreshTokenKey = 'citycalls_refresh_token';
  final _storage = const FlutterSecureStorage();
  late final Dio dio;
  late final SessionHttp _session;

  final ValueNotifier<bool> sessionExpired = ValueNotifier(false);

  int get sessionGeneration => _session.generation;

  /// Scheme + host (+ port) of the API, for the Socket.IO connection.
  String get apiOrigin => Uri.parse(dio.options.baseUrl).origin;

  Future<SessionTokens?> _readStored() async {
    final access = await _storage.read(key: _accessTokenKey);
    final refresh = await _storage.read(key: _refreshTokenKey);
    if (access == null || refresh == null) return null;
    return (accessToken: access, refreshToken: refresh);
  }

  Future<void> _writeStored(SessionTokens? tokens) async {
    if (tokens == null) {
      await _storage.delete(key: _accessTokenKey);
      await _storage.delete(key: _refreshTokenKey);
    } else {
      await _storage.write(key: _accessTokenKey, value: tokens.accessToken);
      await _storage.write(key: _refreshTokenKey, value: tokens.refreshToken);
    }
  }

  Future<void> clearTokens() => _session.clear();
  Future<void> logout() => _session.logout();
  Future<String?> readAccessToken() async =>
      (await _session.readTokens())?.accessToken;
  Future<String?> readRefreshToken() async =>
      (await _session.readTokens())?.refreshToken;

  Future<void> saveTokens(String accessToken, String refreshToken) =>
      _session.save((accessToken: accessToken, refreshToken: refreshToken));

  Future<void> clearAccessToken() => clearTokens();
}

BaseOptions _baseOptions(String baseUrl) => BaseOptions(
  baseUrl: baseUrl,
  headers: {'Content-Type': 'application/json'},
  // Short connect, longer receive: a dead link fails fast, while slow but
  // working mobile data still gets time to deliver (photos, PDFs).
  connectTimeout: const Duration(seconds: 12),
  receiveTimeout: const Duration(seconds: 30),
);
