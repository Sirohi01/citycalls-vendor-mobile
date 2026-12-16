import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as latlng;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/realtime_service.dart';
import '../models/job_models.dart';
import '../providers/location_providers.dart';
import '../providers/realtime_providers.dart';
import '../providers/transit_tracking_provider.dart';
import '../theme/app_theme.dart';
import 'map_tiles.dart';

const _tripStatuses = {
  'ASSIGNED_TO_VENDOR', 'ASSIGNED_TO_EMPLOYEE', 'ACCEPTED',
  'APPOINTMENT_SCHEDULED', 'RESCHEDULED', 'TECHNICIAN_EN_ROUTE',
  'TECHNICIAN_ARRIVED',
};

/// Shown on Job Detail before and during the trip: the customer's pin,
/// where the technician is, how far and roughly how long, and one tap to
/// turn-by-turn navigation.
///
/// Technician: their own phone's position. Owner/manager: the assigned
/// technician's live broadcast for this job (realtime), so the office can
/// see the trip without calling.
class JobMapCard extends ConsumerStatefulWidget {
  const JobMapCard({super.key, required this.job, required this.managerView});

  final JobDetail job;
  final bool managerView;

  static bool shouldShow(JobDetail job) =>
      job.hasDestination && _tripStatuses.contains(job.status);

  @override
  ConsumerState<JobMapCard> createState() => _JobMapCardState();
}

class _JobMapCardState extends ConsumerState<JobMapCard> {
  final _controller = MapController();
  void Function()? _stopLive;
  LiveFix? _live;
  // Whether the camera has been framed, and whether that framing already
  // included the technician (the first frame usually has no GPS fix yet).
  bool _fitted = false;
  bool _fittedWithMe = false;

  @override
  void initState() {
    super.initState();
    if (widget.managerView) {
      _stopLive = ref.read(realtimeServiceProvider).watchLocation(
            widget.job.id,
            (fix) => mounted ? setState(() => _live = fix) : null,
          );
    }
  }

  @override
  void dispose() {
    _stopLive?.call();
    super.dispose();
  }

  latlng.LatLng get _destination =>
      latlng.LatLng(widget.job.destinationLat!, widget.job.destinationLng!);

  Future<void> _navigate() async {
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${widget.job.destinationLat},${widget.job.destinationLng}',
      'travelmode': 'driving',
    });
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open maps on this phone.")));
    }
  }

  void _fit(latlng.LatLng? me) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        if (me == null) {
          _controller.move(_destination, 15);
        } else {
          _controller.fitCamera(CameraFit.coordinates(
            coordinates: [me, _destination],
            padding: const EdgeInsets.fromLTRB(40, 60, 40, 70),
            maxZoom: 16,
          ));
        }
        _fitted = true;
        _fittedWithMe = me != null;
      } catch (_) {
        // Map not laid out yet — try again on the next build.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    latlng.LatLng? me;
    DateTime? fixAt;
    if (widget.managerView) {
      final live = _live;
      if (live != null) {
        me = latlng.LatLng(live.lat, live.lng);
        fixAt = live.at;
      }
    } else {
      final p = ref.watch(currentPositionStreamProvider).valueOrNull;
      if (p != null) {
        me = latlng.LatLng(p.latitude, p.longitude);
        fixAt = p.timestamp;
      }
    }

    final apiDistance = widget.managerView
        ? _live?.distanceMeters
        : ref.watch(jobDistanceProvider)[widget.job.id];
    final meters = apiDistance ??
        (me == null
            ? null
            : Geolocator.distanceBetween(me.latitude, me.longitude,
                    _destination.latitude, _destination.longitude)
                .round());
    if (!_fitted || (me != null && !_fittedWithMe)) _fit(me);

    final enRoute = widget.job.status == 'TECHNICIAN_EN_ROUTE';
    final arrived = widget.job.status == 'TECHNICIAN_ARRIVED';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        height: 250,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.line),
          boxShadow: AppShadows.raised,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: Stack(
            fit: StackFit.expand,
            children: [
              FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  initialCenter: _destination,
                  initialZoom: 15,
                  minZoom: 4,
                  maxZoom: 19,
                  backgroundColor: const Color(0xFFF2EFE9),
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                ),
                children: [
                  appTileLayer(context),
                  if (me != null)
                    PolylineLayer(polylines: [
                      Polyline(
                        points: [me, _destination],
                        strokeWidth: 4,
                        color: AppColors.green.withValues(alpha: 0.8),
                        pattern: StrokePattern.dashed(segments: const [10, 8]),
                      ),
                    ]),
                  MarkerLayer(markers: [
                    Marker(
                      point: _destination,
                      width: 46,
                      height: 52,
                      alignment: Alignment.topCenter,
                      child: const _HomePin(),
                    ),
                    if (me != null)
                      Marker(
                        point: me,
                        width: 40,
                        height: 40,
                        child: _TechnicianDot(manager: widget.managerView),
                      ),
                  ]),
                ],
              ),
              Positioned(
                left: 12,
                top: 12,
                right: 12,
                child: Row(
                  children: [
                    _Chip(
                      icon: arrived
                          ? Icons.where_to_vote_rounded
                          : enRoute
                              ? Icons.directions_car_rounded
                              : Icons.home_work_outlined,
                      text: arrived
                          ? 'At customer'
                          : meters == null
                              ? (widget.managerView
                                  ? (enRoute
                                      ? 'Waiting for live location'
                                      : 'Customer location')
                                  : 'Locating you…')
                              : '${formatDistance(meters)} · ${formatEta(meters)}',
                      strong: meters != null && !arrived,
                    ),
                    const Spacer(),
                    if (fixAt != null &&
                        DateTime.now().difference(fixAt) >
                            const Duration(minutes: 3))
                      const _Chip(
                          icon: Icons.history_rounded, text: 'Last seen'),
                  ],
                ),
              ),
              Positioned(
                right: 12,
                bottom: 12,
                child: Row(
                  children: [
                    if (me != null)
                      _RoundButton(
                        icon: Icons.center_focus_strong_rounded,
                        tooltip: 'Show both',
                        onTap: () => _fit(me),
                      ),
                    if (!widget.managerView) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        // The theme's full-width minimum size would make
                        // this button infinitely wide inside the Row.
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        onPressed: _navigate,
                        icon: const Icon(Icons.navigation_rounded, size: 18),
                        label: const Text('Navigate'),
                      ),
                    ],
                  ],
                ),
              ),
              Positioned(
                left: 8,
                bottom: 6,
                child: Text(mapTileAttribution,
                    style: TextStyle(
                        fontSize: 9,
                        color: AppColors.ink.withValues(alpha: 0.55))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String formatDistance(int meters) => meters < 1000
    ? '${(meters / 10).round() * 10} m'
    : '${(meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0)} km';

/// Rough city-traffic ETA from straight-line distance: ~1.35× road factor
/// at ~20 km/h. Deliberately labelled "about".
String formatEta(int meters) {
  final minutes = math.max(1, (meters * 1.35 / 1000 / 20 * 60).round());
  if (minutes < 60) return 'about $minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? 'about $h h' : 'about $h h $m min';
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text, this.strong = false});
  final IconData icon;
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: strong ? AppColors.heroDark : Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon,
              size: 15, color: strong ? AppColors.lime400 : AppColors.ink),
          const SizedBox(width: 6),
          Text(text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: strong ? Colors.white : AppColors.ink,
              )),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(
      {required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      child: IconButton(
          tooltip: tooltip, onPressed: onTap, icon: Icon(icon, size: 20)),
    );
  }
}

class _HomePin extends StatelessWidget {
  const _HomePin();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.urgent,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 3)),
            ],
          ),
          child: const Icon(Icons.home_rounded, color: Colors.white, size: 20),
        ),
        Container(width: 3, height: 10, color: AppColors.urgent),
      ],
    );
  }
}

class _TechnicianDot extends StatelessWidget {
  const _TechnicianDot({required this.manager});
  final bool manager;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A73E8),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF1A73E8).withValues(alpha: 0.4),
              blurRadius: 12),
        ],
      ),
      child: Icon(manager ? Icons.engineering_rounded : Icons.navigation_rounded,
          color: Colors.white, size: 18),
    );
  }
}
