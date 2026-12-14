import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:citycalls_vendor/data/session_http.dart';

const initial = (accessToken: 'old-access', refreshToken: 'old-refresh');
const rotated = (accessToken: 'new-access', refreshToken: 'new-refresh');

class StubAdapter implements HttpClientAdapter {
  StubAdapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody status(int code, [Object? data]) => ResponseBody.fromString(
  jsonEncode({'data': data}),
  code,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ResponseBody refreshResponse() => status(200, {
  'accessToken': rotated.accessToken,
  'refreshToken': rotated.refreshToken,
});

class Fixture {
  Fixture() {
    session = SessionHttp(
      BaseOptions(baseUrl: 'https://api.test/api/v1'),
      readStored: () async => persisted,
      writeStored: (tokens) async => persisted = tokens,
      onExpired: () {
        expirations++;
        expired.complete();
      },
    );
  }

  Dio get dio => session.primary;
  final expired = Completer<void>();
  late final SessionHttp session;
  SessionTokens? persisted = initial;
  int expirations = 0;
}

void main() {
  test(
    'simultaneous and late 401 responses share one refresh across clients',
    () async {
      final f = Fixture();
      final secondary = f.session.createClient(
        BaseOptions(baseUrl: 'https://catalog.test/api/v1'),
      );
      final waiting = Completer<void>();
      var sentWithOldToken = 0;
      final refreshed = Completer<void>();
      var refreshCalls = 0;
      final adapter = StubAdapter((request) async {
        if (request.path == '/auth/refresh') {
          refreshCalls++;
          await refreshed.future;
          return refreshResponse();
        }
        if (request.headers['Authorization'] == 'Bearer old-access') {
          if (++sentWithOldToken == 3) waiting.complete();
          await waiting.future;
          if (request.path == '/late') {
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
          return status(401);
        }
        return status(200);
      });
      f.dio.httpClientAdapter = adapter;
      secondary.httpClientAdapter = adapter;
      final requests = Future.wait([
        f.dio.get('/first'),
        secondary.get('/second'),
        secondary.get('/late'),
      ]);
      await waiting.future;
      refreshed.complete();
      expect((await requests).map((r) => r.statusCode), [200, 200, 200]);
      expect(refreshCalls, 1);
      expect(f.persisted, rotated);
    },
  );

  test('server outages and rate limits keep the session', () async {
    for (final code in [429, 503]) {
      final f = Fixture();
      f.dio.httpClientAdapter = StubAdapter(
        (request) => status(request.path == '/auth/refresh' ? code : 401),
      );
      await expectLater(f.dio.get('/jobs'), throwsA(isA<DioException>()));
      expect(f.expirations, 0);
      expect(await f.session.readTokens(), initial);
    }
  });

  test('refresh rejection clears the session once', () async {
    final f = Fixture();
    f.dio.httpClientAdapter = StubAdapter((_) => status(401));
    await expectLater(f.dio.get('/jobs'), throwsA(isA<DioException>()));
    await f.expired.future;
    expect(f.expirations, 1);
    expect(f.persisted, isNull);
    await expectLater(f.dio.get('/jobs'), throwsA(isA<DioException>()));
    expect(f.expirations, 1);
  });

  test(
    'logout blocks old work and revokes any token already rotating',
    () async {
      final f = Fixture();
      final refreshing = Completer<void>();
      final rotatedByServer = Completer<void>();
      final revokedTokens = <Object?>[];
      f.dio.httpClientAdapter = StubAdapter((request) async {
        if (request.path == '/auth/refresh') {
          refreshing.complete();
          await rotatedByServer.future;
          return refreshResponse();
        }
        if (request.path == '/auth/logout') {
          revokedTokens.add((request.data as Map)['refreshToken']);
          return status(200);
        }
        return status(401);
      });
      final old = expectLater(f.dio.get('/jobs'), throwsA(isA<DioException>()));
      await refreshing.future;
      final logout = f.session.logout();
      expect(await f.session.readTokens(), isNull);
      rotatedByServer.complete();
      await old;
      await logout;
      expect(f.persisted, isNull);
      expect(revokedTokens, [rotated.refreshToken]);
      expect(f.expirations, 0);
    },
  );

  test(
    'media can fill only two slots and cannot delay booking or OTP',
    () async {
      final f = Fixture();
      final twoMediaStarted = Completer<void>();
      final finishMedia = Completer<void>();
      final finishData = Completer<void>();
      final sixActive = Completer<void>();
      var mediaStarted = 0;
      var active = 0;
      var peak = 0;
      f.dio.httpClientAdapter = StubAdapter((request) async {
        if (request.path == '/auth/otp/request') return status(200);
        active++;
        if (active > peak) peak = active;
        if (active == 6 && !sixActive.isCompleted) sixActive.complete();

        if (request.path.startsWith('/files/')) {
          if (++mediaStarted == 2) twoMediaStarted.complete();
          await finishMedia.future;
        } else if (request.path != '/booking') {
          await finishData.future;
        }
        active--;
        return status(200);
      });
      final media = Future.wait([
        for (var i = 0; i < 12; i++)
          f.dio.get(
            '/files/$i',
            options: Options(extra: {SessionHttp.backgroundMedia: true}),
          ),
      ]);
      await twoMediaStarted.future;
      expect(
        (await f.dio.post('/booking').timeout(const Duration(seconds: 1)))
            .statusCode,
        200,
      );
      final foreground = Future.wait([
        for (var i = 0; i < 6; i++) f.dio.get('/jobs/$i'),
      ]);
      await sixActive.future;
      expect(
        (await f.dio
                .post('/auth/otp/request')
                .timeout(const Duration(seconds: 1)))
            .statusCode,
        200,
      );
      expect(mediaStarted, 2);
      expect(peak, 6);
      finishData.complete();
      finishMedia.complete();
      await foreground;
      await media;
    },
  );

  test(
    'a new session does not inherit work queued under the previous login',
    () async {
      final f = Fixture();
      final started = Completer<void>();
      final finish = Completer<void>();
      final paths = <String>[];
      f.dio.httpClientAdapter = StubAdapter((request) async {
        paths.add(request.path);
        if (request.path.startsWith('/first/')) {
          if (paths.length == 6) started.complete();
          await finish.future;
        }
        return status(200);
      });
      final inFlight = Future.wait([
        for (var i = 0; i < 6; i++)
          expectLater(f.dio.get('/first/$i'), throwsA(isA<DioException>())),
      ]);
      await started.future;
      final queued = expectLater(
        f.dio.get('/queued'),
        throwsA(isA<DioException>()),
      );
      await Future<void>.delayed(Duration.zero);
      await f.session.clear();
      await f.session.save(rotated);
      expect((await f.dio.get('/new-session')).statusCode, 200);
      finish.complete();
      await inFlight;
      await queued;
      expect(paths, hasLength(7));
      expect(paths, isNot(contains('/queued')));
      expect(paths.last, '/new-session');
    },
  );
}
