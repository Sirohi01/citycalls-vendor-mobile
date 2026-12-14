import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';

typedef SessionTokens = ({String accessToken, String refreshToken});

/// Owns the credentials and request queue shared by this app's API clients.
class SessionHttp {
  SessionHttp(
    BaseOptions options, {
    required this.readStored,
    required this.writeStored,
    required this.onExpired,
    this.refreshDetails,
  }) {
    primary = createClient(options);
  }

  late final Dio primary;
  final Future<SessionTokens?> Function() readStored;
  final Future<void> Function(SessionTokens?) writeStored;
  final void Function() onExpired;
  final Future<Map<String, dynamic>> Function()? refreshDetails;
  _RequestQueue _queue = _RequestQueue();
  Future<SessionTokens?>? _tokens;
  Future<void> _saved = Future<void>.value();
  Future<SessionTokens?>? _refreshing;
  Future<void>? _loggingOut;
  var _generation = 0;
  var _persist = true;
  var _sessionCancel = CancelToken();

  static const backgroundMedia = 'citycalls.backgroundMedia';

  static const _generationKey = 'citycalls.session';
  static const _permitKey = 'citycalls.requestPermit';
  static const _retryKey = 'citycalls.retried';
  static const _shortTimeout = Duration(seconds: 5);

  int get generation => _generation;

  Future<SessionTokens?> readTokens() => _tokens ??= readStored();

  Future<void> _store(SessionTokens? tokens) {
    _tokens = Future.value(tokens);
    final stored = _persist ? tokens : null;
    final write = _saved.then((_) => writeStored(stored));
    _saved = write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  Future<void> save(SessionTokens tokens, {bool persist = true}) {
    _advanceSession();
    _persist = persist;
    return _store(tokens);
  }

  Future<void> clear() {
    _advanceSession();
    return _store(null);
  }

  void _advanceSession() {
    _generation++;
    _refreshing = null;
    _queue.close();
    _queue = _RequestQueue();
    _sessionCancel.cancel('Session changed');
    _sessionCancel = CancelToken();
  }

  /// Clear locally first and revoke the rotated token if a refresh was already
  /// in flight when logout began.
  Future<void> logout() =>
      _loggingOut ??= _logout().whenComplete(() => _loggingOut = null);

  Future<void> _logout() async {
    final previous = readTokens();
    final refresh = _refreshing;
    await clear();
    final tokens = await refresh ?? await previous;
    if (tokens == null) return;
    try {
      await _postCredential<void>('/auth/logout', {
        'refreshToken': tokens.refreshToken,
      }, const Duration(seconds: 3));
    } on DioException {
      // Local logout already completed.
    }
  }

  Dio createClient(BaseOptions options) {
    final dio = _SessionDio(options, () => _generation);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          final path = request.uri.path;
          final epoch = request.extra[_generationKey] as int? ?? _generation;
          request.extra[_generationKey] = epoch;
          if (_isCredentialRoute(path)) return handler.next(request);

          try {
            final tokens = await readTokens();
            if (epoch != _generation ||
                (tokens == null && !path.contains('/public/'))) {
              return handler.reject(_cancelled(request));
            }
            request.cancelToken ??= _sessionCancel;
            if (!path.endsWith('/auth/sessions/revoke-all')) {
              final queue = _queue;
              final media = request.extra[backgroundMedia] == true;
              if (!await queue.acquire(media: media)) {
                return handler.reject(_cancelled(request));
              }
              if (epoch != _generation || request.cancelToken!.isCancelled) {
                queue.release(media: media);
                return handler.reject(_cancelled(request));
              }
              request.extra[_permitKey] = (queue: queue, media: media);
            }
            final current = await readTokens();
            if (epoch != _generation || request.cancelToken!.isCancelled) {
              _release(request);
              return handler.reject(_cancelled(request));
            }
            if (current != null) {
              request.headers['Authorization'] =
                  'Bearer ${current.accessToken}';
            }
            handler.next(request);
          } catch (error, stack) {
            _release(request);
            handler.reject(
              DioException(
                requestOptions: request,
                error: error,
                stackTrace: stack,
              ),
            );
          }
        },
        onResponse: (response, handler) {
          final request = response.requestOptions;
          _release(request);
          if (request.extra[_generationKey] != _generation &&
              !request.uri.path.endsWith('/auth/refresh')) {
            return handler.reject(_cancelled(request));
          }
          handler.next(response);
        },
        onError: (error, handler) async {
          final request = error.requestOptions;
          _release(request);
          if (error.response?.statusCode != 401 ||
              _isCredentialRoute(request.uri.path) ||
              request.uri.path.contains('/public/') ||
              request.extra[_retryKey] == true ||
              request.extra[_generationKey] != _generation) {
            return handler.next(error);
          }

          final epoch = _generation;
          final current = await readTokens();
          final rejected = request.headers['Authorization'];
          if (epoch != _generation || current == null || rejected == null) {
            return handler.next(error);
          }
          // A late 401 may have been sent with the pre-refresh access token.
          final tokens = rejected != 'Bearer ${current.accessToken}'
              ? current
              : await _refresh(epoch, current);
          if (tokens == null || epoch != _generation) {
            return handler.next(error);
          }

          request.extra[_retryKey] = true;
          try {
            handler.resolve(await dio.fetch(request));
          } on DioException catch (retryError) {
            handler.next(retryError);
          }
        },
      ),
    );
    return dio;
  }

  void _release(RequestOptions request) {
    final permit = request.extra.remove(
      _permitKey,
    ) as ({_RequestQueue queue, bool media})?;
    permit?.queue.release(media: permit.media);
  }

  Future<SessionTokens?> _refresh(int epoch, SessionTokens tokens) {
    final inflight = _refreshing;
    if (inflight != null) return inflight;
    final operation = _performRefresh(epoch, tokens);
    _refreshing = operation;
    return operation.whenComplete(() {
      if (identical(_refreshing, operation)) _refreshing = null;
    });
  }

  Future<SessionTokens?> _performRefresh(
    int epoch,
    SessionTokens tokens,
  ) async {
    try {
      final details = await refreshDetails?.call();
      if (epoch != _generation) return null;
      final res = await _postCredential<Map<String, dynamic>>('/auth/refresh', {
        'refreshToken': tokens.refreshToken,
        ...?details,
      }, _shortTimeout);
      final data = res.data!['data'] as Map<String, dynamic>;
      final rotated = (
        accessToken: data['accessToken'] as String,
        refreshToken: data['refreshToken'] as String,
      );
      if (epoch == _generation) await _store(rotated);
      return rotated;
    } on DioException catch (error) {
      // Offline, throttling and server errors are recoverable.
      if (epoch == _generation && error.response?.statusCode == 401) {
        final expiredGeneration = _generation + 1;
        await clear();
        if (_generation == expiredGeneration) onExpired();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static bool _isCredentialRoute(String path) =>
      path.endsWith('/auth/login') ||
      path.endsWith('/auth/refresh') ||
      path.endsWith('/auth/logout') ||
      path.contains('/auth/otp/');

  Future<Response<T>> _postCredential<T>(
    String path,
    Map<String, dynamic> data,
    Duration timeout,
  ) async {
    final cancellation = CancelToken();
    final timer = Timer(
      timeout,
      () => cancellation.cancel('Auth request timed out'),
    );
    try {
      return await primary.post<T>(path, data: data, cancelToken: cancellation);
    } finally {
      timer.cancel();
    }
  }

  static DioException _cancelled(RequestOptions request) => DioException(
    requestOptions: request,
    type: DioExceptionType.cancel,
    message: 'Session is no longer active',
  );
}

// Capture the session before Dio schedules its asynchronous interceptors.
class _SessionDio with DioMixin implements Dio {
  _SessionDio(BaseOptions options, this._readGeneration) {
    this.options = options;
    httpClientAdapter = HttpClientAdapter();
  }

  final int Function() _readGeneration;

  @override
  Future<Response<T>> fetch<T>(RequestOptions options) {
    options.extra.putIfAbsent(SessionHttp._generationKey, _readGeneration);
    return super.fetch<T>(options);
  }
}

// Foreground data can use any slot; media can occupy at most two of them.
class _RequestQueue {
  final _foreground = Queue<Completer<bool>>();
  final _media = Queue<Completer<bool>>();
  var _active = 0;
  var _activeMedia = 0;

  Future<bool> acquire({required bool media}) {
    final ticket = Completer<bool>();
    (media ? _media : _foreground).add(ticket);
    _drain();
    return ticket.future;
  }

  void close() {
    for (final queue in [_foreground, _media]) {
      while (queue.isNotEmpty) {
        queue.removeFirst().complete(false);
      }
    }
  }

  void release({required bool media}) {
    _active--;
    if (media) _activeMedia--;
    _drain();
  }

  void _drain() {
    while (_active < 6) {
      if (_foreground.isNotEmpty) {
        _active++;
        _foreground.removeFirst().complete(true);
      } else if (_media.isNotEmpty && _activeMedia < 2) {
        _active++;
        _activeMedia++;
        _media.removeFirst().complete(true);
      } else {
        return;
      }
    }
  }
}
