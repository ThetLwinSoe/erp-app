import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/call_plan_provider.dart';
import '../services/call_plan_local_db.dart';
import '../config/theme.dart';
import '../config/constants.dart';
import '../services/version_service.dart';
import '../utils/version_utils.dart';
import 'dashboard_screen.dart';
import 'sales/sales_list_screen.dart';
import 'customers/customer_list_screen.dart';
import 'products/product_list_screen.dart';
import 'reports/sales_report_screen.dart';
import 'login_screen.dart';
import 'calls/today_plan_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate());
  }

  Future<void> _checkForUpdate() async {
    final latest = await VersionService().getLatestMobileVersion();
    if (!mounted) return;
    if (isNewerVersion(latest, AppConstants.appVersion)) {
      ScaffoldMessenger.of(context).showMaterialBanner(
        MaterialBanner(
          content: const Text('A new version of the app is available.'),
          leading: const Icon(Icons.system_update, color: AppTheme.primaryColor),
          actions: [
            TextButton(
              onPressed: () =>
                  ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('Dismiss'),
            ),
          ],
        ),
      );
    }
  }

  // Call Plan (Phase 2+) inserts a "Calls" tab right after Dashboard, same order as every
  // other list here - when canUseCallPlan is false the app must look and behave exactly like
  // today's 4-tab version, so every index below is computed relative to that flag rather than
  // hard-coded, including the Sales tab Dashboard's "View Sales" action jumps to.
  bool _canUseCallPlan(BuildContext context) => context.read<AuthProvider>().user?.canUseCallPlan ?? false;

  int _salesTabIndex(BuildContext context) => _canUseCallPlan(context) ? 2 : 1;

  void _goToSalesTab() {
    setState(() {
      _currentIndex = _salesTabIndex(context);
    });
  }

  // The Calls tab, when present, is always right after Dashboard (index 1) -
  // same reasoning as _salesTabIndex, but there's nothing before it to offset by.
  void _goToCallsTab() {
    setState(() {
      _currentIndex = 1;
    });
  }

  List<Widget> _buildScreens() {
    final canUseCallPlan = _canUseCallPlan(context);

    return [
      DashboardScreen(onViewSales: _goToSalesTab, onViewCalls: _goToCallsTab, isActive: _currentIndex == 0),
      if (canUseCallPlan) TodayPlanScreen(isActive: _currentIndex == 1),
      SalesListScreen(isActive: _currentIndex == _salesTabIndex(context)),
      CustomerListScreen(isActive: _currentIndex == _salesTabIndex(context) + 1),
      ProductListScreen(isActive: _currentIndex == _salesTabIndex(context) + 2),
    ];
  }

  List<BottomNavigationBarItem> _buildNavItems(BuildContext context) {
    final canUseCallPlan = _canUseCallPlan(context);

    return [
      const BottomNavigationBarItem(
        icon: Icon(Icons.dashboard_outlined),
        activeIcon: Icon(Icons.dashboard),
        label: 'Dashboard',
      ),
      if (canUseCallPlan)
        const BottomNavigationBarItem(
          icon: Icon(Icons.route_outlined),
          activeIcon: Icon(Icons.route),
          label: 'Calls',
        ),
      const BottomNavigationBarItem(
        icon: Icon(Icons.receipt_long_outlined),
        activeIcon: Icon(Icons.receipt_long),
        label: 'Sales',
      ),
      const BottomNavigationBarItem(
        icon: Icon(Icons.people_outline),
        activeIcon: Icon(Icons.people),
        label: 'Customers',
      ),
      const BottomNavigationBarItem(
        icon: Icon(Icons.inventory_2_outlined),
        activeIcon: Icon(Icons.inventory_2),
        label: 'Products',
      ),
    ];
  }

  /// Pending offline Call Plan actions (a check-in, a check-out...) live only in this
  /// device's local queue until synced - logging out and clearing that queue would silently
  /// lose them, so logout is hard-blocked (sync now, or stay logged in) until it's empty.
  Future<void> _attemptLogout() async {
    final pendingCount = await context.read<CallPlanProvider>().refreshAndGetPendingCount();
    if (!mounted) return;
    if (pendingCount > 0) {
      _showPendingSyncDialog(pendingCount);
    } else {
      _showLogoutDialog();
    }
  }

  void _showPendingSyncDialog(int pendingCount) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unsynced actions'),
        content: Text(
          '$pendingCount action${pendingCount == 1 ? '' : 's'} (like a check-in or check-out) '
          "${pendingCount == 1 ? "hasn't" : "haven't"} synced to the server yet. "
          'Sync now before logging out so nothing is lost.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final outcome = await context.read<CallPlanProvider>().trySync();
              if (!mounted) return;
              if (outcome.failureMessages.isNotEmpty) {
                // A permanent rejection, not just "still unsynced" - the rep needs to see
                // this before deciding whether to log out, so stop short of the logout
                // dialog rather than treating the now-empty queue as safely drained.
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(outcome.failureMessages.join('\n'))),
                );
                return;
              }
              final remaining = await context.read<CallPlanProvider>().refreshAndGetPendingCount();
              if (!mounted) return;
              if (remaining == 0) {
                _showLogoutDialog();
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Still couldn't sync - check your connection and try again.")),
                );
              }
            },
            child: const Text('Sync now'),
          ),
        ],
      ),
    );
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      // Named dialogContext so it can't shadow the State's own `context` -
      // it's popped (and thus invalid to navigate with) before the await
      // below, so the post-logout navigation must use the State's context,
      // which the `mounted` check below actually guards.
      builder: (dialogContext) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              // Reached here only once the offline queue is confirmed empty (_attemptLogout),
              // so there's nothing left to lose by clearing the Call Plan local cache too.
              await CallPlanLocalDb.instance.clearAll();
              if (!mounted) return;
              await context.read<AuthProvider>().logout();
              if (mounted) {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }
            },
            child: const Text(
              'Logout',
              style: TextStyle(color: AppTheme.errorColor),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;

    final canUseCallPlan = _canUseCallPlan(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_getTitle(canUseCallPlan)),
        actions: [
          IconButton(
            icon: const Icon(Icons.bar_chart),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SalesReportScreen()),
              );
            },
            tooltip: 'Sales Report',
          ),
          PopupMenuButton<String>(
            icon: const CircleAvatar(
              radius: 16,
              backgroundColor: Colors.white24,
              child: Icon(Icons.person, size: 20, color: Colors.white),
            ),
            onSelected: (value) {
              if (value == 'logout') {
                _attemptLogout();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.name ?? 'User',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      user?.email ?? '',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const Text(
                      'App version: ${AppConstants.appVersion}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const Divider(),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, color: AppTheme.errorColor),
                    SizedBox(width: 8),
                    Text('Logout', style: TextStyle(color: AppTheme.errorColor)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: _buildScreens(),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        items: _buildNavItems(context),
      ),
    );
  }

  String _getTitle(bool canUseCallPlan) {
    final salesIndex = canUseCallPlan ? 2 : 1;
    if (_currentIndex == 0) return 'Dashboard';
    if (canUseCallPlan && _currentIndex == 1) return "Today's Calls";
    if (_currentIndex == salesIndex) return 'Sales Orders';
    if (_currentIndex == salesIndex + 1) return 'Customers';
    if (_currentIndex == salesIndex + 2) return 'Products';
    return 'ERP Sales';
  }
}
