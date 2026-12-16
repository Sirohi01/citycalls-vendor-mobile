import 'package:socket_io_client/socket_io_client.dart' as io;

import 'api_client.dart';

typedef JobEventHandler = void Function(String event);

/// A live technician position broadcast for one job.
class LiveFix {
  const LiveFix(this.lat, this.lng, this.at, this.distanceMeters);
  final double lat;
  final double lng;
  final DateTime at;
  final int? distanceMeters;
}

/// One Socket.IO connection per session (citycalls-api src/realtime): job
/// screens subscribe to `service-request:{id}` rooms and refresh the moment
/// the resident shares a Mygate code, a status changes or the job is
/// reassigned — instead of waiting for a pull-to-refresh.
///
/// Rooms are re-joined on every (re)connect: the server forgets a socket's
/// rooms when the connection drops, which used to silently stop updates
/// after a network blip.
class RealtimeService {
  RealtimeService(this._client);

  final ApiClient _client;
  io.Socket? _socket;
  final _watchers = <String, Set<JobEventHandler>>{};
  final _locationWatchers = <String, Set<void Function(LiveFix)>>{};
  DateTime? _lastTokenNudge;

  static const _events = [
    'service-request.gate-access-changed',
    'service-request.status-changed',
    'service-request.assigned',
  ];

  io.Socket _ensureConnected() {
    final existing = _socket;
    if (existing != null) return existing;
    final socket = io.io(
      _client.apiOrigin,
      io.OptionBuilder()
          .setTransports(['websocket'])
          // Read per handshake: the access token is short-lived.
          .setAuthFn((callback) async =>
              callback({'token': await _client.readAccessToken()}))
          .disableAutoConnect()
          .enableReconnection()
          .build(),
    );
    socket.onConnect((_) {
      for (final id in _watchers.keys) {
        socket.emit('service-request:join', id);
      }
    });
    for (final event in _events) {
      socket.on(event, (payload) => _dispatch(event, payload));
    }
    socket.on('technician.location-updated', _dispatchLocation);
    // The handshake reads the stored access token. After a long idle it may
    // have expired with no HTTP call around to refresh it, so the socket
    // would retry with a dead token forever. One cheap authenticated call
    // makes SessionHttp refresh it; the next reconnect then succeeds.
    socket.onConnectError((_) {
      final now = DateTime.now();
      if (_lastTokenNudge != null &&
          now.difference(_lastTokenNudge!) < const Duration(seconds: 30)) {
        return;
      }
      _lastTokenNudge = now;
      _client.dio.get('/auth/me').then((_) {}, onError: (Object _) {});
    });
    _socket = socket;
    socket.connect();
    return socket;
  }

  void _dispatch(String event, dynamic payload) {
    final id = payload is Map ? payload['serviceRequestId']?.toString() : null;
    final targets = id != null
        ? [id]
        : _watchers.keys.toList(); // Unknown payload: refresh everything.
    for (final target in targets) {
      for (final handler in List.of(_watchers[target] ?? const {})) {
        handler(event);
      }
    }
  }

  /// Calls [onEvent] for realtime changes to job [jobId] until the returned
  /// function is called.
  void Function() watchJob(String jobId, JobEventHandler onEvent) {
    final handlers = _watchers.putIfAbsent(jobId, () => {});
    final first = handlers.isEmpty;
    handlers.add(onEvent);
    final socket = _ensureConnected();
    if (first && socket.connected) socket.emit('service-request:join', jobId);
    return () {
      final current = _watchers[jobId];
      if (current == null) return;
      current.remove(onEvent);
      if (current.isEmpty) {
        _watchers.remove(jobId);
        _socket?.emit('service-request:leave', jobId);
      }
    };
  }

  void _dispatchLocation(dynamic payload) {
    if (payload is! Map) return;
    final id = payload['serviceRequestId']?.toString();
    final geo = payload['geo'];
    if (id == null || geo is! Map) return;
    final lat = (geo['lat'] as num?)?.toDouble();
    final lng = (geo['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;
    final fix = LiveFix(
      lat,
      lng,
      DateTime.tryParse(payload['at']?.toString() ?? '') ?? DateTime.now(),
      (payload['distanceMeters'] as num?)?.round(),
    );
    for (final handler in List.of(_locationWatchers[id] ?? const {})) {
      handler(fix);
    }
  }

  /// Live technician positions for [jobId] (owner/manager tracking).
  void Function() watchLocation(String jobId, void Function(LiveFix) onFix) {
    _locationWatchers.putIfAbsent(jobId, () => {}).add(onFix);
    // Joining the room is what delivers the events.
    final stopRoom = watchJob(jobId, (_) {});
    return () {
      _locationWatchers[jobId]?.remove(onFix);
      if (_locationWatchers[jobId]?.isEmpty ?? false) {
        _locationWatchers.remove(jobId);
      }
      stopRoom();
    };
  }

  /// On logout: never keep a socket alive under the previous account.
  void disconnect() {
    _watchers.clear();
    _locationWatchers.clear();
    _socket?.dispose();
    _socket = null;
  }
}
