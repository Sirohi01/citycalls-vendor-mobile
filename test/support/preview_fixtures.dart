// Fake data shared by the screenshot test and the web preview gallery
// (test/preview/main.dart). Pure Dart + Riverpod — no flutter_test — so it
// compiles for the web too.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:citycalls_vendor/models/visit_models.dart';
import 'package:citycalls_vendor/models/auth_models.dart';
import 'package:citycalls_vendor/models/employee_models.dart';
import 'package:citycalls_vendor/models/job_models.dart';
import 'package:citycalls_vendor/models/notification_models.dart';
import 'package:citycalls_vendor/models/vendor_models.dart';
import 'package:citycalls_vendor/providers/auth_providers.dart';
import 'package:citycalls_vendor/providers/employee_providers.dart';
import 'package:citycalls_vendor/providers/job_providers.dart';
import 'package:citycalls_vendor/providers/location_providers.dart';
import 'package:citycalls_vendor/providers/notification_providers.dart';
import 'package:citycalls_vendor/providers/sync_providers.dart';
import 'package:citycalls_vendor/providers/vendor_management_providers.dart';
import 'package:citycalls_vendor/sync/local_database.dart';

final previewNow = DateTime.now();

JobSummary previewJob(String n, String status,
        {String service = 'AC Repair & Service',
        String customer = 'Amit Sharma',
        String priority = 'NORMAL',
        int dayOffset = 0}) =>
    JobSummary(
      id: 'job$n',
      number: 'SR-2026-00$n',
      status: status,
      priority: priority,
      serviceName: service,
      customerName: customer,
      customerMobile: '9876543210',
      city: 'Gurugram',
      scheduledDate: previewNow.add(Duration(days: dayOffset)),
      scheduledSlot: '10:00 AM - 12:00 PM',
    );

final previewJobs = [
  previewJob('41', 'ASSIGNED_TO_VENDOR', priority: 'URGENT'),
  previewJob('42', 'TECHNICIAN_EN_ROUTE',
      service: 'Washing Machine Repair', customer: 'Priya Verma'),
  previewJob('43', 'WORK_IN_PROGRESS',
      service: 'Refrigerator Gas Refill', customer: 'Rahul Gupta'),
  previewJob('44', 'PAYMENT_PENDING',
      service: 'RO Water Purifier Service', customer: 'Sunita Devi'),
  previewJob('38', 'PAID', service: 'Chimney Cleaning', dayOffset: -1),
  previewJob('37', 'CLOSED', service: 'TV Wall Mounting', dayOffset: -2),
  previewJob('36', 'CANCELLED', service: 'AC Installation', dayOffset: -3),
];

JobDetail previewDetail(String status) => JobDetail(
      id: 'job41',
      number: 'SR-2026-0041',
      serviceId: 'svc1',
      status: status,
      priority: 'URGENT',
      serviceName: 'AC Repair & Service',
      customerName: 'Amit Sharma',
      customerMobile: '9876543210',
      customerId: 'cust1',
      branchId: 'branch1',
      addressLine: 'B-204, Palm Heights, Sector 49, Gurugram, Haryana, 122018',
      symptoms: const ['Not cooling', 'Water leaking', 'Unusual noise'],
      notes: 'AC stopped cooling since yesterday evening. Please bring gas.',
      images: const [],
      scheduledDate: previewNow,
      scheduledSlot: '10:00 AM - 12:00 PM',
      slaDueAt: previewNow.add(const Duration(hours: 5)),
      destinationLat: 28.4421,
      destinationLng: 77.0581,
      product: CustomerProductInfo(
          brand: 'Voltas',
          productType: 'Split AC',
          modelNumber: '183V CZT',
          warrantyExpiresAt: previewNow.add(const Duration(days: 120))),
    );

final previewProfile = EmployeeProfile(
  id: 'e1',
  name: 'Rohit Kumar',
  mobile: '9811122233',
  email: 'rohit@citycalls.in',
  branchName: 'Gurugram Central',
  subBranchName: 'Sector 49',
  teamName: 'AC Team A',
  skills: const ['AC Repair', 'Refrigerator', 'Washing Machine'],
  certifications: const ['HVAC Level 2'],
  availability:
      List.generate(7, (d) => AvailabilityDay(day: d, available: d != 0)),
  dailyCapacity: 6,
  active: true,
);

PendingAction previewAction(int id, String type, String status,
        {String payload = '{}', String? message}) =>
    PendingAction(
      id: id,
      jobId: 'job4$id',
      actionType: type,
      payloadJson: payload,
      idempotencyKey: 'k$id',
      clientTimestamp: previewNow.subtract(Duration(minutes: 7 * id)),
      status: status,
      resultMessage: message,
      createdAt: previewNow,
    );

final previewQueue = [
  previewAction(1, 'STATUS_CHANGE', 'REJECTED',
      payload: '{"toStatus":"WORK_STARTED"}',
      message: 'Invalid transition from ACCEPTED to WORK_STARTED'),
  previewAction(2, 'ADD_PARTS', 'PENDING'),
  previewAction(3, 'UPDATE_WORK', 'PENDING'),
  previewAction(4, 'UPDATE_INSPECTION', 'SYNCED'),
];

class PreviewAuth extends AuthNotifier {
  PreviewAuth(Ref ref, AuthState initial)
      : super(ref.read(authRepositoryProvider), ref.read(apiClientProvider)) {
    state = initial;
  }
}

List<Override> previewOverrides({String role = 'TECHNICIAN', bool otpSent = false}) =>
    [
      authProvider.overrideWith((ref) => PreviewAuth(
          ref,
          AuthState(
              step: otpSent ? AuthStep.otpSent : AuthStep.loggedIn,
              mobile: '9811122233',
              sessionChecked: true,
              user: otpSent
                  ? null
                  : AuthUser(
                      id: 'u1',
                      name: 'Rohit Kumar',
                      role: role,
                      vendorId: 'v1')))),
      myEmployeeProfileProvider.overrideWith((ref) => previewProfile),
      allJobsProvider.overrideWith((ref) => previewJobs),
      jobVisitsProvider.overrideWith((ref, id) => const <ServiceVisit>[]),
      unreadNotificationCountProvider.overrideWith((ref) => 3),
      pendingActionsProvider.overrideWith((ref) => Stream.value(previewQueue)),
      locationPermissionProvider
          .overrideWith((ref) => LocationPermissionState.denied),
      serviceDiagnosticsProvider.overrideWith((ref, id) => ServiceDiagnostics(
            symptoms: [
              MasterOption(id: 's1', label: 'Not cooling'),
              MasterOption(id: 's2', label: 'Water leaking'),
              MasterOption(id: 's3', label: 'Unusual noise'),
            ],
            defects: [
              MasterOption(id: 'd1', label: 'Gas leakage'),
              MasterOption(id: 'd2', label: 'Compressor fault'),
            ],
            solutionTypes: [
              MasterOption(id: 'x1', label: 'Gas refill'),
              MasterOption(id: 'x2', label: 'Part replacement'),
            ],
          )),
      notificationsProvider.overrideWith((ref) => [
            AppNotification(
                id: 'n1',
                subject: 'New job assigned',
                body:
                    'SR-2026-0041 — AC Repair & Service in Gurugram has been assigned to you.',
                channel: 'PUSH',
                status: 'SENT',
                createdAt: previewNow.subtract(const Duration(minutes: 12))),
            AppNotification(
                id: 'n2',
                subject: 'Estimate approved',
                body: 'The customer approved the estimate for SR-2026-0043.',
                channel: 'PUSH',
                status: 'SENT',
                readAt: previewNow,
                createdAt: previewNow.subtract(const Duration(hours: 3))),
          ]),
      ownVendorProvider.overrideWith((ref) => VendorCompany(
          id: 'v1',
          companyName: 'CoolTech Services Pvt Ltd',
          active: true,
          blacklisted: false)),
      vendorJobsProvider.overrideWith((ref) => previewJobs),
      vendorTechniciansProvider.overrideWith((ref) => [
            VendorTechnicianEntry(
                id: 't1',
                name: 'Suresh Yadav',
                mobile: '9811100001',
                skills: const ['AC Repair', 'Refrigerator'],
                active: true),
            VendorTechnicianEntry(
                id: 't2',
                name: 'Imran Khan',
                mobile: '9811100002',
                skills: const ['Washing Machine'],
                active: true),
            VendorTechnicianEntry(
                id: 't3',
                name: 'Deepak Singh',
                skills: const [],
                active: false),
          ]),
      vendorInvoicesProvider.overrideWith((ref) => [
            VendorInvoice(
                id: 'i1',
                number: 'VINV-0012',
                grossAmount: 18500,
                commissionAmount: 2775,
                netAmount: 15725,
                status: 'APPROVED'),
          ]),
      vendorPayoutsProvider.overrideWith((ref) => [
            VendorPayout(
                id: 'p1',
                number: 'PO-0007',
                amount: 15725,
                status: 'PAID',
                reference: 'UTR 4412900871'),
            VendorPayout(
                id: 'p2', number: 'PO-0008', amount: 9200, status: 'PENDING'),
          ]),
    ];

