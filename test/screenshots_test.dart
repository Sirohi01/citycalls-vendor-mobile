// Renders every screen at phone size with fake data and writes a PNG per
// screen to test/shots/. Not a regression test — a way to LOOK at the whole
// app without a device, and to catch layout overflows (which fail a widget
// test). Run with:
//
//   flutter test test/screenshots_test.dart --update-goldens
//
// Without --update-goldens the shots are skipped: they show clock-relative
// text ("Today", "Due 3:30 PM"), so comparing against old PNGs would fail
// for reasons that aren't bugs.
//
// The PNGs are git-ignored; Roboto/Material Icons are loaded from the Flutter
// SDK so text renders as on Android rather than as test-font boxes.
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:drift/native.dart';
import 'package:citycalls_vendor/data/api_client.dart';
import 'package:citycalls_vendor/data/job_repository.dart';
import 'package:citycalls_vendor/models/visit_models.dart';
import 'package:citycalls_vendor/screens/reschedule_screen.dart';
import 'package:citycalls_vendor/sync/sync_engine.dart';
import 'package:citycalls_vendor/sync/sync_repository.dart';
import 'support/fake_backend.dart';
import 'support/preview_fixtures.dart';
import 'package:geolocator/geolocator.dart';

import 'package:citycalls_vendor/models/invoice_models.dart';
import 'package:citycalls_vendor/models/job_models.dart';
import 'package:citycalls_vendor/providers/job_providers.dart';
import 'package:citycalls_vendor/providers/location_providers.dart';
import 'package:citycalls_vendor/screens/completion_screen.dart';
import 'package:citycalls_vendor/screens/dashboard_screen.dart';
import 'package:citycalls_vendor/screens/estimate_form_screen.dart';
import 'package:citycalls_vendor/screens/inspection_form_screen.dart';
import 'package:citycalls_vendor/screens/invoice_screen.dart';
import 'package:citycalls_vendor/screens/job_detail_screen.dart';
import 'package:citycalls_vendor/screens/job_history_screen.dart';
import 'package:citycalls_vendor/screens/my_jobs_screen.dart';
import 'package:citycalls_vendor/screens/notification_center_screen.dart';
import 'package:citycalls_vendor/screens/otp_request_screen.dart';
import 'package:citycalls_vendor/screens/otp_verify_screen.dart';
import 'package:citycalls_vendor/screens/parts_entry_screen.dart';
import 'package:citycalls_vendor/screens/profile_screen.dart';
import 'package:citycalls_vendor/screens/signature_capture_screen.dart';
import 'package:citycalls_vendor/screens/sync_status_screen.dart';
import 'package:citycalls_vendor/screens/vendor_dashboard_screen.dart';
import 'package:citycalls_vendor/screens/vendor_payouts_screen.dart';
import 'package:citycalls_vendor/screens/vendor_roster_screen.dart';
import 'package:citycalls_vendor/screens/work_progress_screen.dart';
import 'package:citycalls_vendor/sync/local_database.dart';
import 'package:citycalls_vendor/theme/app_theme.dart';
import 'package:citycalls_vendor/widgets/app_bottom_nav.dart';
import 'package:citycalls_vendor/widgets/live_location_card.dart';
import 'package:citycalls_vendor/widgets/map_tiles.dart';
import 'package:flutter_map/flutter_map.dart';

Future<void> _loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  final sdk = Directory(flutterRoot);
  final sdkCache = Directory('${sdk.path}/bin/cache');
  final cache = sdkCache.existsSync() ? sdkCache.path : '${sdk.path}/cache';
  final dir = '$cache/artifacts/material_fonts';
  Future<ByteData> read(String name) async {
    final original = File('$dir/$name');
    final font = original.existsSync()
        ? original
        : File('$dir/${name.toLowerCase()}');
    return ByteData.view(font.readAsBytesSync().buffer);
  }
  final roboto = FontLoader('Roboto')
    ..addFont(read('Roboto-Regular.ttf'))
    ..addFont(read('Roboto-Medium.ttf'))
    ..addFont(read('Roboto-Bold.ttf'));
  await roboto.load();
  // The app's own typeface, from the bundled assets.
  Future<ByteData> asset(String name) async =>
      ByteData.view(File('assets/fonts/$name').readAsBytesSync().buffer);
  final jakarta = FontLoader('PlusJakartaSans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(asset('PlusJakartaSans-$w.ttf'));
  }
  await jakarta.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(read('MaterialIcons-Regular.otf'));
  await icons.load();
}

void main() {
  if (autoUpdateGoldenFiles) setUpAll(_loadFonts);
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  // One screen → one PNG. [extra] adds per-shot overrides (e.g. the job
  // status); [setup] can interact before the capture.
  void shot(
    String name,
    Widget screen, {
    List<Override> extra = const [],
    String role = 'TECHNICIAN',
    bool otpSent = false,
    Future<void> Function(WidgetTester tester)? setup,
  }) {
    testWidgets(name, skip: !autoUpdateGoldenFiles, (tester) async {
      // flutter_test draws shadows as hard bands by default; render them
      // the way a device does.
      debugDisableShadows = false;
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ProviderScope(
        overrides: [...previewOverrides(role: role, otpSent: otpSent), ...extra],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          // TEXT_SCALE=1.3 renders as on a phone with large font settings.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(double.tryParse(
                        Platform.environment['TEXT_SCALE'] ?? '') ??
                    1.0)),
            child: child!,
          ),
          theme: AppTheme.light(),
          home: screen,
        ),
      ));
      // Asset images decode asynchronously — let them finish for real.
      await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
      });
      await tester.pump(const Duration(milliseconds: 1200));
      // Images that appear only once data loads (empty states) decode too.
      await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
      });
      await tester.pump(const Duration(milliseconds: 300));
      if (setup != null) await setup(tester);
      await tester.pump(const Duration(milliseconds: 400));

      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));

      // Unmount so periodic timers (OTP countdown etc.) are cancelled.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      // Must be restored inside the test body — the framework checks it
      // before tear-down runs.
      debugDisableShadows = true;
    });
  }

  Widget withNav(Widget body, int index, {bool vendor = false}) => Scaffold(
        extendBody: true,
        body: body,
        bottomNavigationBar: AppBottomNav(
          currentIndex: index,
          onTap: (_) {},
          items: vendor
              ? vendorNavItems(showEarnings: true)
              : fieldNavItems(newJobs: 1),
        ),
      );

  List<Override> detail(String status) => [
        jobDetailProvider.overrideWith((ref, id) => previewDetail(status)),
      ];

  shot('01_login', const OtpRequestScreen());
  shot('02_otp', const OtpVerifyScreen(), otpSent: true);
  shot('03_home', withNav(const DashboardScreen(), 0));
  shot('04_mypreviewJobs', withNav(const MyJobsScreen(), 1));
  shot('05_history', withNav(const JobHistoryScreen(), 2));
  shot('06previewProfile', withNav(const ProfileScreen(), 3));
  shot('07_job_new', const JobDetailScreen(jobId: 'job41'),
      extra: detail('ASSIGNED_TO_VENDOR'));
  shot('08_job_working', const JobDetailScreen(jobId: 'job41'),
      extra: detail('WORK_IN_PROGRESS'));
  shot('09_job_waiting', const JobDetailScreen(jobId: 'job41'),
      extra: detail('AWAITING_CUSTOMER_APPROVAL'));
  shot('10_inspection', const InspectionFormScreen(jobId: 'job41'),
      extra: detail('INSPECTION_STARTED'));
  shot('11_work_progress', const WorkProgressScreen(jobId: 'job41'));
  shot('12_parts_empty', const PartsEntryScreen(jobId: 'job41'));
  shot('13_parts_sheet', const PartsEntryScreen(jobId: 'job41'),
      setup: (tester) async {
    await tester.tap(find.text('Add Part').last);
    await tester.pump(const Duration(milliseconds: 600));
  });
  shot('14_estimate', EstimateFormScreen(job: previewDetail('INSPECTION_COMPLETED')));
  shot('15_complete', const CompletionScreen(jobId: 'job41'));
  shot('16_signature', const SignatureCaptureScreen());
  shot('17_invoice_create', InvoiceScreen(job: previewDetail('PAYMENT_PENDING')),
      extra: [
        invoiceForRequestProvider.overrideWith((ref, id) => null),
        proformaForRequestProvider.overrideWith((ref, id) => null),
        approvedEstimateForRequestProvider.overrideWith((ref, id) => null),
      ]);
  shot('18_invoice_pay', InvoiceScreen(job: previewDetail('PARTIALLY_PAID')), extra: [
    invoiceForRequestProvider.overrideWith((ref, id) => Invoice(
        id: 'inv1',
        number: 'INV-2026-0098',
        status: 'PARTIALLY_PAID',
        total: 4850,
        amountPaid: 2000)),
    paymentsForInvoiceProvider.overrideWith((ref, id) => [
          PaymentReceipt(
              number: 'RCPT-0211',
              method: 'UPI',
              amount: 2000,
              reference: 'UPI 3391')
        ]),
  ]);
  shot('19_invoice_proforma', InvoiceScreen(job: previewDetail('PAYMENT_PENDING')),
      extra: [
        invoiceForRequestProvider.overrideWith((ref, id) => null),
        proformaForRequestProvider.overrideWith((ref, id) => ProformaInvoice(
            id: 'pf1', number: 'PF-0031', status: 'SHARED', total: 4850)),
      ]);
  shot('20_sync', const SyncStatusScreen());
  shot('21_notifications', const NotificationCenterScreen());
  shot('22_vendor_home',
      withNav(VendorDashboardScreen(onLogout: () {}), 0, vendor: true),
      role: 'VENDOR_OWNER');
  shot(
      '23_vendor_roster',
      withNav(
          Scaffold(
              appBar: AppBar(title: const Text('Technicians')),
              body: const VendorRosterScreen()),
          1,
          vendor: true),
      role: 'VENDOR_OWNER');
  shot(
      '24_vendor_payouts',
      withNav(
          Scaffold(
              appBar: AppBar(title: const Text('Invoices & Payouts')),
              body: const VendorPayoutsScreen()),
          2,
          vendor: true),
      role: 'VENDOR_OWNER');
  // Map frame with a GPS fix. Tiles can't download in a test, so the map
  // area renders blank — this shot is for the frame, chips and marker.
  shot(
      '25_map_live',
      const Scaffold(
          body: Padding(
              padding: EdgeInsets.fromLTRB(16, 80, 16, 0),
              child: LiveLocationCard())),
      extra: [
        locationPermissionProvider
            .overrideWith((ref) => LocationPermissionState.granted),
        currentPositionStreamProvider.overrideWith((ref) => Stream.value(
            Position(
                latitude: 28.4595,
                longitude: 77.0266,
                timestamp: DateTime(2026),
                accuracy: 12,
                altitude: 0,
                altitudeAccuracy: 0,
                heading: 0,
                headingAccuracy: 0,
                speed: 0,
                speedAccuracy: 0))),
      ]);

  // Reschedule, against a fake backend returning the branch's slots.
  shot('26_reschedule', RescheduleScreen(job: previewDetail('APPOINTMENT_SCHEDULED')),
      extra: [
        jobRepositoryProvider.overrideWith((ref) {
          final client = ApiClient(baseUrl: 'https://api.test/api/v1');
          client.dio.httpClientAdapter = FakeBackend((r) => FakeResponse.ok({
                'dayClosed': false,
                'slots': [
                  {'key': 'a', 'label': '9:00 AM - 11:00 AM', 'remaining': 0, 'available': false},
                  {'key': 'b', 'label': '11:00 AM - 1:00 PM', 'remaining': 2, 'available': true},
                  {'key': 'c', 'label': '2:00 PM - 4:00 PM', 'remaining': 5, 'available': true},
                  {'key': 'd', 'label': '4:00 PM - 6:00 PM', 'remaining': 1, 'available': true},
                ]
              }));
          final db = LocalDatabase.forTesting(NativeDatabase.memory());
          ref.onDispose(db.close);
          final sync = SyncRepository(db);
          return JobRepository(client, sync, SyncEngine(sync, client));
        }),
      ],
      setup: (tester) async {
        await tester.tap(find.text('2:00 PM - 4:00 PM'));
        await tester.pump(const Duration(milliseconds: 300));
      });
  shot('27_job_owner_view', const JobDetailScreen(jobId: 'job41'),
      role: 'VENDOR_OWNER', extra: detail('WORK_IN_PROGRESS'));
  shot('28_job_work_record', const JobDetailScreen(jobId: 'job41'),
      extra: [
        ...detail('PAYMENT_PENDING'),
        jobVisitsProvider.overrideWith((ref, id) => [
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
            ]),
      ],
      setup: (tester) async {
        await tester.drag(find.byType(ListView).first, const Offset(0, -900));
        await tester.pump(const Duration(milliseconds: 400));
      });
  shot('29_job_customer_na', const JobDetailScreen(jobId: 'job41'),
      extra: detail('CUSTOMER_UNAVAILABLE'));

  shot('32_mypreviewJobs_empty', withNav(const MyJobsScreen(), 1),
      extra: [allJobsProvider.overrideWith((ref) => const <JobSummary>[])]);
  shot('33_history_empty', withNav(const JobHistoryScreen(), 2),
      extra: [allJobsProvider.overrideWith((ref) => const <JobSummary>[])]);

  // Real OSM tiles for the area, downloaded once into a local folder
  // (OSM_TILES env var), so the map renders as on a phone. Skipped when absent.
  final tilesDir = Platform.environment['OSM_TILES'];
  if (tilesDir != null) {
    final fix = Position(
        latitude: 28.4595,
        longitude: 77.0266,
        timestamp: DateTime(2026),
        accuracy: 18,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);
    final gps = [
      locationPermissionProvider
          .overrideWith((ref) => LocationPermissionState.granted),
      currentPositionStreamProvider.overrideWith((ref) => Stream.value(fix)),
    ];
    Future<void> loadTiles(WidgetTester tester) async {
      await tester.runAsync(() => Future.delayed(const Duration(seconds: 2)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() => Future.delayed(const Duration(seconds: 1)));
      await tester.pump(const Duration(milliseconds: 500));
    }

    setUp(() => debugMapTileProvider = _LocalTiles(tilesDir));
    tearDown(() => debugMapTileProvider = null);
    shot(
        '30_map_card_real',
        const Scaffold(
            body: Padding(
                padding: EdgeInsets.fromLTRB(16, 80, 16, 0),
                child: LiveLocationCard())),
        extra: gps,
        setup: loadTiles);
    shot('31_map_full_real', const FullMapScreen(),
        extra: gps, setup: loadTiles);
  }
}

class _LocalTiles extends TileProvider {
  final String dir;
  _LocalTiles(this.dir);

  @override
  ImageProvider getImage(TileCoordinates c, TileLayer options) {
    final f = File('$dir/${c.z}/${c.x}/${c.y}.png');
    return f.existsSync()
        ? MemoryImage(f.readAsBytesSync())
        : MemoryImage(_blank);
  }
}

// 1x1 transparent PNG.
final _blank = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
  78, 68, 174, 66, 96, 130
]);
