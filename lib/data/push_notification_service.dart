import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import '../app_navigator.dart';
import '../screens/job_detail_screen.dart';
import '../screens/notification_center_screen.dart';
import 'auth_repository.dart';
import 'employee_repository.dart';

// Registers this device's FCM token with the backend so PUSH-channel
// notifications (citycalls-api's src/lib/pushAdapter.ts, resolved for
// employees via lib/notifications.ts's resolveContact() -> EmployeeModel)
// can actually reach it — the moment a job gets assigned
// (SERVICE_REQUEST_ASSIGNED trigger), this is what lets the technician find
// out without opening the app to pull-to-refresh. Independently implemented
// from citycalls-customer-mobile's copy — no shared code between the apps.
class PushNotificationService {
  final EmployeeRepository _employeeRepo;
  final AuthRepository _authRepo;
  PushNotificationService(this._employeeRepo, this._authRepo);

  bool _tapHandlersAttached = false;
  bool _active = false;
  int _generation = 0;

  void stop() {
    _active = false;
    _generation++;
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
  }

  // Which endpoint holds this account's token: employees keep it on their
  // Employee record, vendor staff on their User (no Employee record).
  bool _onEmployeeRecord = true;

  static bool isEmployeeRole(String? role) =>
      role == 'EMPLOYEE' || role == 'TECHNICIAN';

  // Firebase only initializes when google-services.json (Android) /
  // GoogleService-Info.plist (iOS) is bundled — see main.dart. Without it
  // every FirebaseMessaging call throws, so the whole service is a no-op.
  bool get isAvailable => Firebase.apps.isNotEmpty;

  // Every role registers: EMPLOYEE/TECHNICIAN on POST /employees/me/fcm-token,
  // vendor staff on POST /auth/me/fcm-token. (A backend without the second
  // endpoint just 404s — swallowed; in-app notifications still work.)
  Future<void> initialize({required String? role}) async {
    if (!isAvailable) return;
    stop();
    _active = true;
    final generation = _generation;
    _onEmployeeRecord = isEmployeeRole(role);
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);

      if (generation != _generation) return;
      final token = await messaging.getToken();
      if (generation != _generation) return;
      if (token != null) await _registerSafely(token);
      if (generation != _generation) return;
      // Tokens rotate (reinstall, data clear, FCM-side refresh).
      _tokenRefreshSub ??= messaging.onTokenRefresh.listen(_registerSafely);
      _attachTapHandlers(messaging);
    } catch (_) {
      // Push is best-effort — the app works fine without it.
    }
  }

  StreamSubscription<String>? _tokenRefreshSub;

  Future<void> _registerSafely(String token) async {
    if (!_active) return;
    try {
      if (_onEmployeeRecord) {
        await _employeeRepo.registerFcmToken(token);
      } else {
        await _authRepo.registerUserFcmToken(token);
      }
    } catch (_) {
      // Best-effort — retried on the next token refresh / app start.
    }
  }

  // citycalls-api sends only `{triggerKey}` as push data (no entity id), so
  // a tap routes to the right SCREEN rather than the exact job: job-related
  // pushes open the My Jobs tab, everything else the Notification Center.
  void _attachTapHandlers(FirebaseMessaging messaging) {
    if (_tapHandlersAttached) return;
    _tapHandlersAttached = true;
    FirebaseMessaging.onMessageOpenedApp.listen(_openFor);
    // A push that launched the app from terminated state is only readable
    // once, here.
    final generation = _generation;
    messaging.getInitialMessage().then((message) {
      if (generation == _generation && message != null) _openFor(message);
    });
  }

  void _openFor(RemoteMessage message) {
    if (!_active) return;
    final navigator = appNavigator;
    if (navigator == null) return;
    final triggerKey =
        (message.data['triggerKey'] ?? '').toString().toUpperCase();
    // Newer API builds send the job id: open that exact job (e.g. the
    // Mygate code the resident just shared) instead of a list.
    final jobId = message.data['serviceRequestId']?.toString();
    if (jobId != null && RegExp(r'^[a-f0-9]{24}$').hasMatch(jobId)) {
      navigator.push(
          MaterialPageRoute(builder: (_) => JobDetailScreen(jobId: jobId)));
      return;
    }
    if (triggerKey.contains('SERVICE_REQUEST') ||
        triggerKey.contains('JOB') ||
        triggerKey.contains('ASSIGN')) {
      pendingShellTab.value = ShellTab.myJobs;
      navigator.popUntil((route) => route.isFirst);
      return;
    }
    navigator.push(
        MaterialPageRoute(builder: (_) => const NotificationCenterScreen()));
  }

  // Called on logout — without this, a device keeps receiving the outgoing
  // account's pushes (or, if a different technician logs in next on this
  // same device, would receive the previous technician's job alerts too,
  // since registerFcmToken uses $addToSet without ever clearing old owners).
  Future<void> unregisterCurrentToken() async {
    stop();
    if (!isAvailable) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      if (_onEmployeeRecord) {
        await _employeeRepo.unregisterFcmToken(token);
      } else {
        await _authRepo.unregisterUserFcmToken(token);
      }
    } catch (_) {
      // Best-effort on logout too.
    }
  }
}
