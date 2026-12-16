import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../data/job_repository.dart';
import 'job_providers.dart';
import 'location_providers.dart';

/// Straight-line distance (metres) from the technician to each en-route
/// job's address, as last reported by the API. Absent when the booking has
/// no map pin.
final jobDistanceProvider = StateProvider<Map<String, int>>((ref) => const {});

/// Shares the technician's position with every job they are travelling to
/// (TECHNICIAN_EN_ROUTE), so the customer's map moves and the API can tell
/// the resident when the technician is close (TECHNICIAN_NEARBY).
///
/// Runs on a live position stream. On Android the stream is backed by a
/// location foreground service with an ongoing notification, so it keeps
/// going when the app is minimised or the screen is off; on iOS background
/// location updates are enabled for the same reason. It stops the moment no
/// job is en route any more.
class TransitTracker {
  TransitTracker(this._repo, this._onDistance);

  static const _minGap = Duration(seconds: 12);
  static const _heartbeat = Duration(seconds: 30);
  static const _moveThresholdM = 120.0;

  final JobRepository _repo;
  final void Function(String jobId, int? meters) _onDistance;
  StreamSubscription<Position>? _sub;
  Timer? _heartbeatTimer;
  Set<String> _jobIds = {};
  var _generation = 0;
  var _sending = false;
  DateTime? _lastSentAt;
  Position? _lastSent;

  bool get isTracking => _sub != null;

  void update(Iterable<String> enRouteJobIds) {
    final next = enRouteJobIds.toSet();
    final started = next.difference(_jobIds).isNotEmpty;
    _jobIds = next;
    if (_jobIds.isEmpty) {
      _stop();
      return;
    }
    unawaited(_ensureStream());
    if (started) {
      // A job just went en route: tell the customer where we are now,
      // without waiting for the stream's first fix.
      unawaited(quickPosition().then((p) {
        if (p != null) _send(p, force: true);
      }));
    }
  }

  Future<void> _ensureStream() async {
    if (_sub != null) return;
    final generation = _generation;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return; // Retried on the next job-list refresh.
      }
      if (generation != _generation || _jobIds.isEmpty || _sub != null) return;
      _sub = Geolocator.getPositionStream(locationSettings: _settings())
          .listen((p) {
        lastKnownFix = p;
        _send(p);
      }, onError: (Object _) {
        // Service switched off or permission revoked mid-trip: drop the
        // stream; the next refresh restarts it once allowed again.
        _sub?.cancel();
        _sub = null;
      });
      _heartbeatTimer ??= Timer.periodic(_heartbeat, (_) {
        final p = lastKnownFix;
        if (p != null) _send(p, force: true);
      });
    } catch (_) {
      _sub = null;
    }
  }

  LocationSettings _settings() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 25,
          intervalDuration: const Duration(seconds: 10),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'On the way to your customer',
            notificationText:
                'CityCalls Field is sharing your live location for this job.',
            notificationChannelName: 'Live trip location',
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
        return AppleSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 25,
          activityType: ActivityType.automotiveNavigation,
          pauseLocationUpdatesAutomatically: false,
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
        );
      default:
        return const LocationSettings(
            accuracy: LocationAccuracy.high, distanceFilter: 25);
    }
  }

  Future<void> _send(Position p, {bool force = false}) async {
    if (_jobIds.isEmpty || _sending) return;
    final now = DateTime.now();
    final last = _lastSent;
    final moved = last == null
        ? double.infinity
        : Geolocator.distanceBetween(
            last.latitude, last.longitude, p.latitude, p.longitude);
    final due = _lastSentAt == null || now.difference(_lastSentAt!) >= _minGap;
    if (!force && !(due || moved >= _moveThresholdM)) return;
    if (force && _lastSentAt != null && now.difference(_lastSentAt!) < _minGap) {
      return;
    }
    _sending = true;
    final generation = _generation;
    try {
      _lastSentAt = now;
      _lastSent = p;
      for (final id in _jobIds.toList()) {
        if (generation != _generation || !_jobIds.contains(id)) break;
        final meters =
            await _repo.sendLocationPing(id, p.latitude, p.longitude);
        if (generation == _generation) _onDistance(id, meters);
      }
    } finally {
      _sending = false;
    }
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _lastSent = null;
    _lastSentAt = null;
  }

  void dispose() {
    _generation++;
    _jobIds = {};
    _stop();
  }
}

final transitTrackerProvider = Provider<TransitTracker>((ref) {
  final tracker = TransitTracker(ref.watch(jobRepositoryProvider), (id, m) {
    final current = ref.read(jobDistanceProvider);
    if (m == null) {
      if (!current.containsKey(id)) return;
      ref.read(jobDistanceProvider.notifier).state = {...current}..remove(id);
    } else {
      ref.read(jobDistanceProvider.notifier).state = {...current, id: m};
    }
  });
  ref.onDispose(tracker.dispose);
  return tracker;
});
