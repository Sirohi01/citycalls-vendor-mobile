import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

// Backs the Dashboard's live-location card and the en-route pings
// (transit_tracking_provider.dart). Foreground-only: no background service.
enum LocationPermissionState { unknown, granted, denied, deniedForever, serviceDisabled }

// Re-checks location access whenever it can have changed outside the app:
// the user comes back from system settings, or toggles GPS from the quick
// settings panel. Without this the card stayed on "Location is off" until the
// screen was rebuilt from scratch.
final _locationAccessTickProvider = StreamProvider<int>((ref) {
  final controller = StreamController<int>();
  var tick = 0;
  void bump() {
    if (!controller.isClosed) controller.add(++tick);
  }

  final lifecycle = AppLifecycleListener(onResume: bump);
  StreamSubscription<ServiceStatus>? serviceSub;
  try {
    serviceSub = Geolocator.getServiceStatusStream().listen(
      (_) => bump(),
      onError: (Object _) {},
    );
  } catch (_) {
    // Not supported on this platform (web/desktop): resume still re-checks.
  }
  ref.onDispose(() {
    lifecycle.dispose();
    serviceSub?.cancel();
    controller.close();
  });
  controller.add(tick);
  return controller.stream;
});

Future<LocationPermissionState> _readAccess({required bool ask}) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return LocationPermissionState.serviceDisabled;
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied && ask) {
    permission = await Geolocator.requestPermission();
  }
  return switch (permission) {
    LocationPermission.deniedForever => LocationPermissionState.deniedForever,
    LocationPermission.denied => LocationPermissionState.denied,
    LocationPermission.unableToDetermine => LocationPermissionState.unknown,
    _ => LocationPermissionState.granted,
  };
}

// Asks for permission the first time; afterwards only re-reads it, so coming
// back to the app never throws a second system dialog at the technician.
var _askedThisRun = false;

final locationPermissionProvider =
    FutureProvider<LocationPermissionState>((ref) async {
  ref.watch(_locationAccessTickProvider);
  final ask = !_askedThisRun;
  _askedThisRun = true;
  return _readAccess(ask: ask);
});

/// Explicit "Allow location" tap: always shows the system prompt if Android
/// still allows asking.
Future<void> requestLocationAccess(WidgetRef ref) async {
  await _readAccess(ask: true);
  ref.invalidate(locationPermissionProvider);
}

/// The most recent fix this run, shared with the en-route pinger so it never
/// has to wait for a cold GPS start of its own.
Position? lastKnownFix;

// Shows something immediately instead of a spinner while GPS warms up:
// 1. the phone's cached last position (instant, may be a few minutes old),
// 2. a quick network/Wi-Fi assisted fix (usually 1–3 s),
// 3. then the precise live GPS stream.
final currentPositionStreamProvider =
    StreamProvider.autoDispose<Position>((ref) async* {
  final access = await ref.watch(locationPermissionProvider.future);
  if (access != LocationPermissionState.granted) return;

  // Only a recent cached fix is shown: an hours-old one from another part
  // of the city looked like the map putting you in the wrong place.
  final cached = lastKnownFix ?? await _safe(Geolocator.getLastKnownPosition);
  if (cached != null &&
      DateTime.now().difference(cached.timestamp) < const Duration(minutes: 3) &&
      cached.accuracy <= 1000) {
    yield lastKnownFix = cached;
  }

  final quick = await _safe(() => Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      ));
  if (quick != null) yield lastKnownFix = quick;

  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    ),
  )
      // A momentary GPS dropout must not replace the map with an error.
      .handleError((Object _) {})
      .map((position) => lastKnownFix = position);
});

Future<Position?> _safe(Future<Position?> Function() read) async {
  try {
    return await read();
  } catch (_) {
    return null;
  }
}

/// One fresh-enough position for a ping: never waits longer than [timeLimit]
/// and falls back to the last fix rather than skipping the ping.
Future<Position?> quickPosition({
  Duration timeLimit = const Duration(seconds: 10),
}) async {
  final fresh = await _safe(() => Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      ));
  if (fresh != null) return lastKnownFix = fresh;
  return lastKnownFix ?? await _safe(Geolocator.getLastKnownPosition);
}
