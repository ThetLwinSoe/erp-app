import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/call_plan_provider.dart';
import '../../providers/customer_provider.dart';
import '../../config/theme.dart';
import '../../models/call_plan.dart';
import '../../models/call_plan_visit.dart';
import '../../models/customer.dart';
import 'visit_screen.dart';
import 'create_plan_screen.dart';
import 'plan_list_screen.dart';

class TodayPlanScreen extends StatefulWidget {
  final bool isActive;

  const TodayPlanScreen({super.key, required this.isActive});

  @override
  State<TodayPlanScreen> createState() => _TodayPlanScreenState();
}

class _TodayPlanScreenState extends State<TodayPlanScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant TodayPlanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Deferred to the next frame, same as initState below - this fires while the tab-switch's
    // own build/update pass is still in progress, and fetchTodayPlan()'s first notifyListeners()
    // (marking itself loading) would otherwise throw "setState() called during build" and abort
    // before ever reaching the actual fetch, leaving the screen stuck on its loading spinner.
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() => context.read<CallPlanProvider>().fetchTodayPlan();

  void _openPlanList() {
    Navigator.push(
            context, MaterialPageRoute(builder: (_) => const PlanListScreen()))
        .then((_) => _load());
  }

  void _openVisit(CallPlanVisit visit, int planId) {
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => VisitScreen(visit: visit, planId: planId)),
    ).then((_) => _load());
  }

  void _createPlan() {
    Navigator.push(context,
            MaterialPageRoute(builder: (_) => const CreatePlanScreen()))
        .then((result) {
      if (result == true) _load();
    });
  }

  void _editPlan(int planId) {
    Navigator.push(context,
            MaterialPageRoute(builder: (_) => CreatePlanScreen(planId: planId)))
        .then((result) {
      if (result == true) _load();
    });
  }

  Future<void> _submitPlan(int planId) async {
    final ok = await context
        .read<CallPlanProvider>()
        .updateStatus(planId, 'submitted');
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Plan submitted for approval')));
    } else {
      _showError();
    }
  }

  Future<void> _endDay(int planId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End day?'),
        content: const Text(
            'Any open check-in will be checked out automatically, and any remaining planned visit will be marked missed.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('End Day')),
        ],
      ),
    );
    if (confirm != true) return;
    if (!mounted) return;

    final ok = await context
        .read<CallPlanProvider>()
        .updateStatus(planId, 'completed');
    if (!mounted) return;
    if (!ok) _showError();
  }

  void _showError() {
    final error = context.read<CallPlanProvider>().errorMessage;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? 'Something went wrong')));
  }

  void _addUnplannedVisit(int planId) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => _AddUnplannedVisitSheet(
        onSelect: (customer) async {
          Navigator.pop(context);
          final ok = await context
              .read<CallPlanProvider>()
              .addUnplannedVisit(planId, customer: customer);
          if (!mounted) return;
          if (!ok) _showError();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The "Add unplanned visit" button is unavailable to a Sale Rep unless they've been
    // granted unplannedVisitAccess - every other role always keeps it (see addUnplannedVisit
    // in callPlans.service.js on the backend for the matching authorization rule).
    final canAddUnplannedVisit =
        context.watch<AuthProvider>().user?.canAddUnplannedVisit ?? true;

    return Scaffold(
      body: Consumer<CallPlanProvider>(
        builder: (context, provider, _) {
          if (provider.isLoadingToday && provider.todayPlan == null) {
            return const Center(child: CircularProgressIndicator());
          }

          final plan = provider.todayPlan;

          return RefreshIndicator(
            onRefresh: _load,
            child: plan == null
                ? _buildEmptyState()
                : _buildPlan(plan, canAddUnplannedVisit, provider),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        // Explicit, unique tag: the default tag is shared by every FAB that doesn't set one,
        // and HomeScreen's IndexedStack keeps this tab mounted alongside the Sales tab's own
        // FAB, so a route transition (e.g. opening a visit) would otherwise throw "multiple
        // heroes that share the same tag".
        heroTag: 'todayPlanFab',
        onPressed: _openPlanList,
        icon: const Icon(Icons.list_alt),
        label: const Text('My Plans'),
      ),
    );
  }

  Widget _buildEmptyState() {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.event_busy,
                    size: 64, color: AppTheme.textSecondary),
                const SizedBox(height: 16),
                const Text('No plan for today',
                    style:
                        TextStyle(fontSize: 18, color: AppTheme.textSecondary)),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                    onPressed: _createPlan,
                    icon: const Icon(Icons.add),
                    label: const Text('Create a Plan')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlan(
      CallPlan plan, bool canAddUnplannedVisit, CallPlanProvider provider) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (provider.lastSyncError != null) _buildSyncErrorBanner(provider),
        if (provider.isOffline)
          _buildOfflineBanner()
        else if (provider.pendingSyncCount > 0)
          _buildSyncBanner(provider.pendingSyncCount),
        _buildStatusBanner(plan),
        const SizedBox(height: 16),
        if (plan.isExecutable) ...[
          _buildProgress(plan),
          const SizedBox(height: 16),
        ],
        ...plan.visits.map((visit) => _buildVisitCard(visit, plan)),
        if (plan.isExecutable && canAddUnplannedVisit) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _addUnplannedVisit(plan.id),
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Add Unplanned Visit'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48)),
          ),
        ],
        if (plan.isInProgress) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: () => _endDay(plan.id),
              icon: const Icon(Icons.flag_outlined),
              label: const Text('End Day',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.textPrimary),
            ),
          ),
        ],
        const SizedBox(height: 80),
      ],
    );
  }

  Widget _buildOfflineBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
          color: AppTheme.textSecondary.withOpacity(0.12),
          borderRadius: BorderRadius.circular(8)),
      child: const Row(
        children: [
          Icon(Icons.cloud_off, size: 16, color: AppTheme.textSecondary),
          SizedBox(width: 8),
          Expanded(
              child: Text(
                  "You're offline — actions will sync when you're back online",
                  style:
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary))),
        ],
      ),
    );
  }

  // Surfaces a permanent (or given-up-on) rejection from a trigger that has no screen awaiting
  // its result directly (right after queuing an action, connectivity regained, app resume) -
  // see CallPlanProvider.lastSyncError. Dismissible since, unlike the banners below, nothing
  // else clears this one once the rep has seen it.
  Widget _buildSyncErrorBanner(CallPlanProvider provider) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
          color: AppTheme.errorColor.withOpacity(0.12),
          borderRadius: BorderRadius.circular(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 16, color: AppTheme.errorColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              provider.lastSyncError!,
              style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.errorColor,
                  fontWeight: FontWeight.w600),
            ),
          ),
          InkWell(
            onTap: provider.dismissSyncError,
            child: const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(Icons.close, size: 16, color: AppTheme.errorColor),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _retrySync() async {
    final outcome = await context.read<CallPlanProvider>().trySync();
    if (!mounted) return;
    if (outcome.failureMessages.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(outcome.failureMessages.join('\n'))));
    }
  }

  Widget _buildSyncBanner(int pendingCount) {
    return InkWell(
      onTap: _retrySync,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
            color: AppTheme.warningColor.withOpacity(0.12),
            borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            const Icon(Icons.cloud_upload_outlined,
                size: 16, color: AppTheme.warningColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$pendingCount action${pendingCount == 1 ? '' : 's'} pending sync — tap to retry',
                style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.warningColor,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBanner(CallPlan plan) {
    Color color;
    IconData icon;
    String title;
    String? subtitle;
    Widget? action;

    switch (plan.status) {
      case 'draft':
        color = Colors.grey;
        icon = Icons.edit_note;
        title = 'Draft';
        subtitle = 'Submit this plan to get it approved.';
        action = ElevatedButton(
            onPressed: () => _submitPlan(plan.id), child: const Text('Submit'));
        break;
      case 'submitted':
        color = AppTheme.warningColor;
        icon = Icons.hourglass_empty;
        title = 'Waiting for Approval';
        subtitle = 'A manager or admin needs to approve this plan.';
        break;
      case 'rejected':
        color = AppTheme.errorColor;
        icon = Icons.cancel_outlined;
        title = 'Rejected';
        subtitle = plan.rejectionReason;
        action = ElevatedButton(
            onPressed: () => _editPlan(plan.id),
            child: const Text('Edit & Resubmit'));
        break;
      case 'approved':
        color = Colors.blue;
        icon = Icons.check_circle_outline;
        title = 'Approved';
        subtitle = 'Check in to your first visit to start the day.';
        break;
      case 'in_progress':
        color = AppTheme.primaryColor;
        icon = Icons.directions_run;
        title = 'In Progress';
        break;
      case 'completed':
        color = AppTheme.successColor;
        icon = Icons.task_alt;
        title = 'Day Completed';
        break;
      default:
        color = Colors.grey;
        icon = Icons.info_outline;
        title = plan.status;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(plan.planNumber,
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary)),
                    Text(title,
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                  ],
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(subtitle,
                style: const TextStyle(color: AppTheme.textSecondary)),
          ],
          if (action != null) ...[
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: action),
          ],
        ],
      ),
    );
  }

  Widget _buildProgress(CallPlan plan) {
    final total = plan.visits.length;
    final done = plan.doneCount;
    final progress = total == 0 ? 0.0 : done / total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$done of $total done',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: Colors.grey.shade200),
        ),
      ],
    );
  }

  Widget _buildVisitCard(CallPlanVisit visit, CallPlan plan) {
    final (color, icon, label) = _visitStatusStyle(visit);
    final customer = visit.customer;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: plan.isExecutable || visit.isDone
            ? () => _openVisit(visit, plan.id)
            : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                  radius: 16,
                  backgroundColor: color.withOpacity(0.15),
                  child: Icon(icon, color: color, size: 18)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('${visit.sequence}. ',
                            style:
                                const TextStyle(color: AppTheme.textSecondary)),
                        Expanded(
                          child: Text(
                            customer?.code != null
                                ? '${customer!.code} - ${customer.name}'
                                : (customer?.name ??
                                    'Customer #${visit.customerId}'),
                            style: const TextStyle(fontWeight: FontWeight.w500),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (visit.isUnplanned)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                                color: AppTheme.warningColor.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(8)),
                            child: const Text('Unplanned',
                                style: TextStyle(
                                    fontSize: 10,
                                    color: AppTheme.warningColor,
                                    fontWeight: FontWeight.w600)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(label,
                        style: TextStyle(
                            color: color,
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  (Color, IconData, String) _visitStatusStyle(CallPlanVisit visit) {
    if (visit.isCompleted) {
      return (
        AppTheme.successColor,
        Icons.check_circle,
        VisitOutcomeLabels.label(visit.outcome)
      );
    }
    if (visit.isCheckedIn) {
      return (AppTheme.primaryColor, Icons.my_location, 'Checked In');
    }
    if (visit.isSkipped) {
      return (AppTheme.warningColor, Icons.skip_next, 'Skipped');
    }
    if (visit.isMissed) {
      return (AppTheme.errorColor, Icons.error_outline, 'Missed');
    }
    return (AppTheme.textSecondary, Icons.radio_button_unchecked, 'Planned');
  }
}

class _AddUnplannedVisitSheet extends StatefulWidget {
  final void Function(Customer) onSelect;

  const _AddUnplannedVisitSheet({required this.onSelect});

  @override
  State<_AddUnplannedVisitSheet> createState() =>
      _AddUnplannedVisitSheetState();
}

class _AddUnplannedVisitSheetState extends State<_AddUnplannedVisitSheet> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CustomerProvider>().fetchCustomers(refresh: true);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) {
        return SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 16),
                const Text('Add Unplanned Visit',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search customers...',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: AppTheme.backgroundColor,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none),
                  ),
                  onChanged: (value) {
                    context.read<CustomerProvider>().fetchCustomers(
                        search: value.isEmpty ? null : value, refresh: true);
                  },
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: Consumer<CustomerProvider>(
                    builder: (context, provider, _) {
                      if (provider.isLoading && provider.customers.isEmpty) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (provider.customers.isEmpty) {
                        return const Center(child: Text('No customers found'));
                      }
                      return ListView.builder(
                        controller: scrollController,
                        itemCount: provider.customers.length,
                        itemBuilder: (context, index) {
                          final customer = provider.customers[index];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  AppTheme.primaryColor.withOpacity(0.1),
                              child: Text(customer.name[0].toUpperCase(),
                                  style: const TextStyle(
                                      color: AppTheme.primaryColor,
                                      fontWeight: FontWeight.bold)),
                            ),
                            title: Text(customer.code != null
                                ? '${customer.code} - ${customer.name}'
                                : customer.name),
                            subtitle: customer.fullAddress.isNotEmpty
                                ? Text(customer.fullAddress,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)
                                : null,
                            onTap: () => widget.onSelect(customer),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
