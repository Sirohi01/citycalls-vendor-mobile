import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/session_actions.dart';
import '../widgets/lazy_tab_stack.dart';
import '../providers/auth_providers.dart';
import '../providers/push_providers.dart';
import '../providers/notification_providers.dart';
import '../providers/vendor_management_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/ui_kit.dart';
import 'vendor_dashboard_screen.dart';
import 'vendor_roster_screen.dart';
import 'vendor_payouts_screen.dart';

// VENDOR_OWNER / VENDOR_MANAGER shell — company view rather than field work
// (see role_router.dart). Same bottom bar as MainShell / the customer app.
class VendorOwnerShell extends ConsumerStatefulWidget {
  const VendorOwnerShell({super.key});

  @override
  ConsumerState<VendorOwnerShell> createState() => _VendorOwnerShellState();
}

class _VendorOwnerShellState extends ConsumerState<VendorOwnerShell>
    with WidgetsBindingObserver {
  int _index = 0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // New jobs assigned to the company show up without a pull-to-refresh,
    // even on phones where push isn't available.
    _refreshTimer =
        Timer.periodic(const Duration(seconds: 60), (_) => _refreshJobs());
    // Owners/managers get the "new job assigned to your company" push too.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(pushNotificationServiceProvider)
          .initialize(role: ref.read(authProvider).user?.role);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshJobs();
  }

  void _refreshJobs() {
    if (!mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (!ref.read(vendorJobsProvider).isLoading) {
      ref.invalidate(vendorJobsProvider);
    }
    if (!ref.read(unreadNotificationCountProvider).isLoading) {
      ref.invalidate(unreadNotificationCountProvider);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need an OTP to log in again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.urgent,
                minimumSize: const Size(110, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await signOut(context);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(foregroundPushMessageProvider, (_, next) {
      if (next.valueOrNull == null) return;
      _refreshJobs();
      ref.invalidate(notificationsProvider);
    });
    // Invoices/payouts need vendors:viewFinancial, which only VENDOR_OWNER
    // holds (scripts/seed.ts) — a manager would only ever see an error there.
    final canSeeEarnings =
        ref.watch(authProvider).user?.role == 'VENDOR_OWNER';
    final tabs = [
      VendorDashboardScreen(onLogout: _logout),
      const _TitledTab(title: 'My Team', child: VendorRosterScreen()),
      if (canSeeEarnings)
        const _TitledTab(title: 'Earnings', child: VendorPayoutsScreen()),
    ];
    if (_index >= tabs.length) _index = 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: PopScope(
        canPop: _index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _index = 0);
        },
        child: Scaffold(
          body: LazyTabStack(index: _index, children: tabs),
          bottomNavigationBar: AppBottomNav(
            currentIndex: _index,
            onTap: (i) => setState(() => _index = i),
            items: vendorNavItems(showEarnings: canSeeEarnings),
          ),
        ),
      ),
    );
  }
}

class _TitledTab extends StatelessWidget {
  final String title;
  final Widget child;
  const _TitledTab({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          UiPageHeader(title: title),
          Expanded(child: child),
        ],
      ),
    );
  }
}
