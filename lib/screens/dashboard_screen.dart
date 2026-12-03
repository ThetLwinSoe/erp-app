import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/auth_provider.dart';
import '../providers/call_plan_provider.dart';
import '../models/sale.dart';
import '../models/call_plan.dart';
import '../services/sales_service.dart';
import '../config/theme.dart';
import '../config/constants.dart';
import '../utils/formatters.dart';
import 'sales/create_sale_screen.dart';

// Condensed version of today_plan_screen's own status styling - just colour + label, since
// the dashboard card has no room (or need) for that screen's subtitle/action per status.
const Map<String, Color> _kCallPlanStatusColors = {
  'draft': Colors.grey,
  'submitted': AppTheme.warningColor,
  'rejected': AppTheme.errorColor,
  'approved': Colors.blue,
  'in_progress': AppTheme.primaryColor,
  'completed': AppTheme.successColor,
};

const Map<String, String> _kCallPlanStatusLabels = {
  'draft': 'Draft',
  'submitted': 'Waiting for Approval',
  'rejected': 'Rejected',
  'approved': 'Approved',
  'in_progress': 'In Progress',
  'completed': 'Day Completed',
};

// The backend's pagination validator hard-rejects any limit above 100 (see
// erp-system's validate.js), so this is both the practical daily-volume cap
// for one sales rep and the actual ceiling the API will accept.
const int _kTodaySalesLimit = 100;

class DashboardScreen extends StatefulWidget {
  final VoidCallback onViewSales;
  final VoidCallback onViewCalls;
  final bool isActive;

  const DashboardScreen({super.key, required this.onViewSales, required this.onViewCalls, required this.isActive});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Kept as this screen's own state (not the shared SalesProvider, which the
  // Sales tab also fetches into independently) so a concurrent fetch from
  // another tab can never clobber today's numbers shown here.
  final SalesService _salesService = SalesService();
  List<Sale> _todaySales = [];
  bool _isLoading = false;
  String? _error;

  String get _todayDate => DateFormat('yyyy-MM-dd').format(DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDashboardData();
    });
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _loadDashboardData();
    }
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _salesService.getSales(
      startDate: _todayDate,
      endDate: _todayDate,
      limit: _kTodaySalesLimit,
    );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (result.success && result.data != null) {
        _todaySales = result.data!.data;
      } else {
        _error = result.message ?? 'Failed to load today\'s sales';
      }
    });
  }

  void _openCreateSale() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CreateSaleScreen()),
    ).then((_) => _loadDashboardData());
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    // TodayPlanScreen's own initState already fetches this (it's built alongside Dashboard
    // whenever the Calls tab exists), so this card only needs to watch, never fetch itself.
    final canUseCallPlan = user?.canUseCallPlan ?? false;
    final callPlanProvider = canUseCallPlan ? context.watch<CallPlanProvider>() : null;

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Welcome Card
            _buildWelcomeCard(user?.name ?? 'User'),
            const SizedBox(height: 20),

            // Quick Actions
            _buildQuickActions(user),
            const SizedBox(height: 20),

            if (callPlanProvider != null) ...[
              _buildTodayCallsCard(callPlanProvider),
              const SizedBox(height: 20),
            ],

            // Statistics Cards
            _buildStatisticsSection(),
            const SizedBox(height: 20),

            // Recent Sales
            _buildRecentSalesSection(),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayCallsCard(CallPlanProvider callPlanProvider) {
    final plan = callPlanProvider.todayPlan;

    return InkWell(
      onTap: widget.onViewCalls,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 2))],
        ),
        child: Row(
          children: [
            Expanded(child: _buildTodayCallsContent(callPlanProvider, plan)),
            const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayCallsContent(CallPlanProvider callPlanProvider, CallPlan? plan) {
    if (callPlanProvider.isLoadingToday && plan == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    if (plan == null) {
      if (callPlanProvider.todayError != null) {
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Today's Calls", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.error_outline, size: 14, color: AppTheme.errorColor),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    "Couldn't load — tap to retry",
                    style: TextStyle(color: AppTheme.errorColor, fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        );
      }
      return const Text("Today's Calls", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16));
    }

    final color = _kCallPlanStatusColors[plan.status] ?? Colors.grey;
    final label = _kCallPlanStatusLabels[plan.status] ?? plan.status;
    final total = plan.visits.length;
    final done = plan.doneCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text("Today's Calls", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
              child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        if (total > 0) ...[
          const SizedBox(height: 10),
          Text('$done of $total done', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              minHeight: 6,
              backgroundColor: Colors.grey.shade200,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildWelcomeCard(String name) {
    final hour = DateTime.now().hour;
    String greeting;
    if (hour < 12) {
      greeting = 'Good Morning';
    } else if (hour < 17) {
      greeting = 'Good Afternoon';
    } else {
      greeting = 'Good Evening';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primaryColor, AppTheme.primaryDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryColor.withOpacity(0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            greeting,
            style: TextStyle(
              fontSize: 14,
              color: Colors.white.withOpacity(0.8),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            name,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            DateFormat('EEEE, MMMM d, yyyy').format(DateTime.now()),
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withOpacity(0.8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions(user) {
    // A Sale Rep with Call Plan access can only take orders from a checked-in visit -
    // the free-form "New Sale" action is replaced with a jump to Today's Calls instead
    // of just disappearing, so the two-card layout still means something.
    final restricted = user?.restrictedToCallPlanOrders ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Quick Actions',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: restricted
                  ? _buildActionCard(
                      icon: Icons.route,
                      label: "Today's Calls",
                      color: AppTheme.successColor,
                      onTap: widget.onViewCalls,
                    )
                  : _buildActionCard(
                      icon: Icons.add_shopping_cart,
                      label: 'New Sale',
                      color: AppTheme.successColor,
                      onTap: _openCreateSale,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionCard(
                icon: Icons.list_alt,
                label: 'View Sales',
                color: AppTheme.primaryColor,
                onTap: widget.onViewSales,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 28),
            ),
            const SizedBox(height: 12),
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatisticsSection() {
    final sales = _todaySales;
    final totalSales = sales.length;
    final pendingCount = sales.where((s) => s.status == 'pending').length;
    final confirmedCount = sales.where((s) => s.status == 'confirmed').length;
    final deliveredCount = sales.where((s) => s.status == 'delivered').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sales Overview',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.5,
          children: [
            _buildStatCard(
              'Total Orders',
              totalSales.toString(),
              Icons.receipt,
              AppTheme.primaryColor,
            ),
            _buildStatCard(
              'Pending',
              pendingCount.toString(),
              Icons.hourglass_empty,
              AppTheme.warningColor,
            ),
            _buildStatCard(
              'Confirmed',
              confirmedCount.toString(),
              Icons.check_circle_outline,
              Colors.blue,
            ),
            _buildStatCard(
              'Delivered',
              deliveredCount.toString(),
              Icons.local_shipping,
              AppTheme.successColor,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 24),
              Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentSalesSection() {
    final todaySales = _todaySales;
    final recentSales = todaySales.take(5).toList();
    final totalOrders = todaySales.length;
    final totalRevenue = todaySales.fold<double>(0, (sum, s) => sum + s.total);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Recent Sales',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPrimary,
              ),
            ),
            if (totalOrders > recentSales.length)
              TextButton(
                onPressed: widget.onViewSales,
                child: const Text('View All'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Today · $totalOrders Orders · ${formatAmount(totalRevenue)} total sales',
          style: const TextStyle(
            fontSize: 13,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        if (_isLoading && recentSales.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_error != null && recentSales.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                const Icon(Icons.error_outline, size: 48, color: AppTheme.errorColor),
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _loadDashboardData,
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (recentSales.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Column(
              children: [
                Icon(Icons.receipt_long, size: 48, color: AppTheme.textSecondary),
                SizedBox(height: 12),
                Text(
                  'No sales today',
                  style: TextStyle(color: AppTheme.textSecondary),
                ),
              ],
            ),
          )
        else
          ...recentSales.map((sale) => _buildSaleItem(sale)),
      ],
    );
  }

  Widget _buildSaleItem(sale) {
    final statusColor = Color(AppConstants.statusColors[sale.status] ?? 0xFF9E9E9E);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 5,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.receipt, color: statusColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sale.orderNumber,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sale.customer?.name ?? 'Unknown Customer',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatAmount(sale.total),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  sale.status.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
