// Web preview gallery: every main screen with fake data, one per URL, so the
// UI can be looked at (and screenshotted) without a phone or a backend.
//
//   flutter build web -t test/preview/main.dart -o build/preview
//   serve build/preview, open  /?s=home   (no ?s= shows the index)
//
// Not shipped: it lives under test/ and only the web build uses it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:citycalls_vendor/models/invoice_models.dart';
import 'package:citycalls_vendor/models/job_models.dart';
import 'package:citycalls_vendor/models/visit_models.dart';
import 'package:citycalls_vendor/providers/job_providers.dart';
import 'package:citycalls_vendor/providers/location_providers.dart';
import 'package:citycalls_vendor/providers/transit_tracking_provider.dart';
import 'package:citycalls_vendor/screens/dashboard_screen.dart';
import 'package:citycalls_vendor/screens/job_detail_screen.dart';
import 'package:citycalls_vendor/screens/job_history_screen.dart';
import 'package:citycalls_vendor/screens/my_jobs_screen.dart';
import 'package:citycalls_vendor/screens/notification_center_screen.dart';
import 'package:citycalls_vendor/screens/otp_request_screen.dart';
import 'package:citycalls_vendor/screens/otp_verify_screen.dart';
import 'package:citycalls_vendor/screens/profile_screen.dart';
import 'package:citycalls_vendor/screens/sync_status_screen.dart';
import 'package:citycalls_vendor/screens/invoice_screen.dart';
import 'package:citycalls_vendor/screens/vendor_dashboard_screen.dart';
import 'package:citycalls_vendor/screens/vendor_payouts_screen.dart';
import 'package:citycalls_vendor/screens/vendor_roster_screen.dart';
import 'package:citycalls_vendor/screens/work_progress_screen.dart';
import 'package:citycalls_vendor/theme/app_theme.dart';
import 'package:citycalls_vendor/widgets/app_bottom_nav.dart';
import 'package:citycalls_vendor/widgets/gate_access_card.dart';
import 'package:citycalls_vendor/widgets/live_location_card.dart';
import 'package:citycalls_vendor/widgets/ui_kit.dart';

import '../support/preview_fixtures.dart';

class _Shot {
  final Widget Function() build;
  final List<Override> extra;
  final String role;
  final bool otpSent;
  const _Shot(
    this.build, {
    this.extra = const [],
    this.role = 'TECHNICIAN',
    this.otpSent = false,
  });
}

// Same frame as MainShell / VendorOwnerShell: the bar docks below the body.
Widget _withNav(Widget body, int index, {bool vendor = false}) => Scaffold(
  body: body,
  bottomNavigationBar: AppBottomNav(
    currentIndex: index,
    onTap: (_) {},
    items: vendor
        ? vendorNavItems(showEarnings: true)
        : fieldNavItems(newJobs: 1),
  ),
);

final _fix = Position(
  latitude: 28.4482,
  longitude: 77.0490,
  timestamp: DateTime.now(),
  accuracy: 14,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

final _gps = <Override>[
  locationPermissionProvider.overrideWith(
    (ref) => LocationPermissionState.granted,
  ),
  currentPositionStreamProvider.overrideWith((ref) => Stream.value(_fix)),
];

List<Override> _detail(String status, {Map<String, dynamic>? gate}) => [
  jobDetailProvider.overrideWith((ref, id) => previewDetail(status)),
  gateAccessProvider.overrideWith(
    (ref, id) async => gate ?? {'eligible': false},
  ),
  ..._gps,
];

final _shots = <String, _Shot>{
  'login': _Shot(() => const OtpRequestScreen()),
  'otp': _Shot(() => const OtpVerifyScreen(), otpSent: true),
  'home': _Shot(() => _withNav(const DashboardScreen(), 0), extra: [
    ..._gps,
    jobDistanceProvider.overrideWith((ref) => {'job42': 1240}),
  ]),
  'jobs': _Shot(() => _withNav(const MyJobsScreen(), 1)),
  'history': _Shot(() => _withNav(const JobHistoryScreen(), 2)),
  'profile': _Shot(() => _withNav(const ProfileScreen(), 3)),
  'job_new': _Shot(
    () => const JobDetailScreen(jobId: 'job41'),
    extra: _detail('ASSIGNED_TO_VENDOR'),
  ),
  'job_enroute': _Shot(
    () => const JobDetailScreen(jobId: 'job41'),
    extra: _detail(
      'TECHNICIAN_EN_ROUTE',
      gate: {
        'eligible': true,
        'status': 'INVITE_SHARED',
        'inviteCode': '482913',
        'society': 'Palm Heights',
        'tower': 'Tower B',
        'flat': '204',
      },
    ),
  ),
  'job_working': _Shot(
    () => const JobDetailScreen(jobId: 'job41'),
    extra: _detail('WORK_IN_PROGRESS'),
  ),
  'job_owner': _Shot(
    () => const JobDetailScreen(jobId: 'job41'),
    role: 'VENDOR_OWNER',
    extra: _detail('TECHNICIAN_EN_ROUTE'),
  ),
  'job_record': _Shot(
    () => const JobDetailScreen(jobId: 'job41'),
    extra: [
      ..._detail('PAYMENT_PENDING'),
      jobVisitsProvider.overrideWith(
        (ref, id) => [
          ServiceVisit(
            id: 'v1',
            visitNumber: 1,
            defectFound: 'Gas leakage at outdoor unit',
            symptoms: const ['Not cooling', 'Water leaking'],
            solutionType: 'Gas refill',
            parts: [VisitPart(name: 'R32 Gas', qty: 1, unitPrice: 1800)],
            labourCharge: 600,
            workNotes: 'Fixed leak, refilled gas, tested cooling 18°C.',
            completedAt: DateTime(2026, 10, 22, 11, 40),
          ),
        ],
      ),
    ],
  ),
  'work': _Shot(
    () => const WorkProgressScreen(jobId: 'job41'),
    extra: _detail('WORK_IN_PROGRESS'),
  ),
  'invoice': _Shot(
    () => InvoiceScreen(job: previewDetail('PARTIALLY_PAID')),
    extra: [
      invoiceForRequestProvider.overrideWith(
        (ref, id) => Invoice(
          id: 'inv1',
          number: 'INV-2026-0098',
          status: 'PARTIALLY_PAID',
          total: 4850,
          amountPaid: 2000,
        ),
      ),
      paymentsForInvoiceProvider.overrideWith(
        (ref, id) => [
          PaymentReceipt(
            number: 'RCPT-0211',
            method: 'UPI',
            amount: 2000,
            reference: 'UPI 3391',
          ),
        ],
      ),
    ],
  ),
  'sync': _Shot(() => const SyncStatusScreen()),
  'notifications': _Shot(() => const NotificationCenterScreen()),
  'map': _Shot(() => const FullMapScreen(), extra: _gps),
  'vendor_home': _Shot(
    () => _withNav(VendorDashboardScreen(onLogout: () {}), 0, vendor: true),
    role: 'VENDOR_OWNER',
  ),
  'vendor_roster': _Shot(
    () => _withNav(
      Column(
        children: const [
          UiPageHeader(title: 'My Team'),
          Expanded(child: VendorRosterScreen()),
        ],
      ),
      1,
      vendor: true,
    ),
    role: 'VENDOR_OWNER',
  ),
  'vendor_payouts': _Shot(
    () => _withNav(
      Column(
        children: const [
          UiPageHeader(title: 'Earnings'),
          Expanded(child: VendorPayoutsScreen()),
        ],
      ),
      2,
      vendor: true,
    ),
    role: 'VENDOR_OWNER',
  ),
  'jobs_empty': _Shot(
    () => _withNav(const MyJobsScreen(), 1),
    extra: [allJobsProvider.overrideWith((ref) => const <JobSummary>[])],
  ),
};

void main() {
  final name = Uri.base.queryParameters['s'];
  final shot = _shots[name];
  if (shot == null) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: Scaffold(
          appBar: AppBar(title: const Text('Preview gallery')),
          body: ListView(
            children: [
              for (final key in _shots.keys)
                ListTile(
                  title: Text(key),
                  onTap: () => Uri.base.replace(queryParameters: {'s': key}),
                  subtitle: Text('?s=$key'),
                ),
            ],
          ),
        ),
      ),
    );
    return;
  }
  runApp(
    ProviderScope(
      overrides: [
        ...previewOverrides(role: shot.role, otpSent: shot.otpSent),
        ...shot.extra,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: shot.build(),
      ),
    ),
  );
}
