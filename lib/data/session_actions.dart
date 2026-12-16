import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_navigator.dart';
import '../providers/auth_providers.dart';
import '../providers/employee_providers.dart';
import '../providers/job_providers.dart';
import '../providers/notification_providers.dart';
import '../providers/push_providers.dart';
import '../providers/realtime_providers.dart';
import '../providers/sync_providers.dart';
import '../providers/transit_tracking_provider.dart';
import '../providers/vendor_management_providers.dart';
import '../screens/otp_request_screen.dart';

bool _signingOut = false;

Future<void> signOut(BuildContext context) async {
  if (_signingOut) return;
  _signingOut = true;
  final container = ProviderScope.containerOf(context);
  final navigator = Navigator.of(context);
  final client = container.read(apiClientProvider);
  final generation = client.sessionGeneration;

  try {
    _stopBackgroundWork(container);
    await container
        .read(pushNotificationServiceProvider)
        .unregisterCurrentToken()
        .timeout(const Duration(seconds: 2), onTimeout: () {});
    if (generation != client.sessionGeneration) return;
    await container.read(authProvider.notifier).logout();

    if (!navigator.mounted) return;
    navigator.pushAndRemoveUntil(
      PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => const OtpRequestScreen(),
        transitionDuration: Duration.zero,
      ),
      (route) => false,
    );
    resetSessionState(container);
  } finally {
    _signingOut = false;
  }
}

void _stopBackgroundWork(ProviderContainer container) {
  container.read(transitTrackerProvider).dispose();
  container.read(syncEngineProvider).dispose();
  container.read(realtimeServiceProvider).disconnect();
  container.read(photoQueueProvider).stop();
}

void resetSessionState(ProviderContainer container) {
  _stopBackgroundWork(container);
  container.read(pushNotificationServiceProvider).stop();
  pendingShellTab.value = null;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    container.invalidate(allJobsProvider);
    container.invalidate(jobDetailProvider);
    container.invalidate(jobVisitsProvider);
    container.invalidate(invoiceForRequestProvider);
    container.invalidate(proformaForRequestProvider);
    container.invalidate(approvedEstimateForRequestProvider);
    container.invalidate(paymentsForInvoiceProvider);
    container.invalidate(myEmployeeProfileProvider);
    container.invalidate(notificationsProvider);
    container.invalidate(unreadNotificationCountProvider);
    container.invalidate(vendorJobsProvider);
    container.invalidate(ownVendorProvider);
    container.invalidate(vendorTechniciansProvider);
    container.invalidate(vendorInvoicesProvider);
    container.invalidate(vendorPayoutsProvider);
  });
}
