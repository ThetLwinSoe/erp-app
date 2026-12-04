import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/call_plan_provider.dart';
import '../../providers/auth_provider.dart';
import '../../config/theme.dart';
import '../../models/call_plan.dart';
import 'create_plan_screen.dart';

enum _PlanViewMode { list, calendar }

// Must match CALL_PLAN_MAX_DAYS_AHEAD in erp-system's src/utils/constants.js - a plan can
// only be created for today through this many days ahead.
const int _kMaxDaysAhead = 60;

class PlanListScreen extends StatefulWidget {
  const PlanListScreen({super.key});

  @override
  State<PlanListScreen> createState() => _PlanListScreenState();
}

class _PlanListScreenState extends State<PlanListScreen> {
  final _scrollController = ScrollController();
  _PlanViewMode _viewMode = _PlanViewMode.list;

  int _calYear = DateTime.now().year;
  int _calMonth = DateTime.now().month;
  String? _selectedDate = _dateStr(DateTime.now());

  static String _dateStr(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  // The grid spans whole weeks, so it pads a few days from the adjacent months on either
  // end - same padding as the web calendar (erp-frontend's CallPlans.jsx).
  DateTime get _gridStart {
    final firstOfMonth = DateTime(_calYear, _calMonth, 1);
    return firstOfMonth.subtract(Duration(days: firstOfMonth.weekday % 7));
  }

  DateTime get _gridEnd {
    final lastOfMonth = DateTime(_calYear, _calMonth + 1, 0);
    return lastOfMonth.add(Duration(days: 6 - (lastOfMonth.weekday % 7)));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      context.read<CallPlanProvider>().loadNextPage();
    }
  }

  void _load() => context.read<CallPlanProvider>().fetchPlans(refresh: true);

  void _loadCalendar() {
    context.read<CallPlanProvider>().fetchCalendarPlans(dateFrom: _dateStr(_gridStart), dateTo: _dateStr(_gridEnd));
  }

  void _setViewMode(_PlanViewMode mode) {
    setState(() => _viewMode = mode);
    if (mode == _PlanViewMode.calendar) _loadCalendar();
  }

  void _shiftMonth(int delta) {
    setState(() {
      var newMonth = _calMonth + delta;
      var newYear = _calYear;
      if (newMonth < 1) {
        newMonth = 12;
        newYear -= 1;
      } else if (newMonth > 12) {
        newMonth = 1;
        newYear += 1;
      }
      _calMonth = newMonth;
      _calYear = newYear;
    });
    _loadCalendar();
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _calYear = now.year;
      _calMonth = now.month;
      _selectedDate = _dateStr(now);
    });
    _loadCalendar();
  }

  void _onDayTap(String dateStr) => setState(() => _selectedDate = dateStr);

  void _openPlan(CallPlan plan) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CreatePlanScreen(planId: plan.id)),
    );
    if (result == true && mounted) {
      _load();
      if (_viewMode == _PlanViewMode.calendar) _loadCalendar();
    }
  }

  void _createPlan() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CreatePlanScreen()),
    );
    if (result == true && mounted) {
      _load();
      if (_viewMode == _PlanViewMode.calendar) _loadCalendar();
    }
  }

  void _createPlanForDate(DateTime date) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CreatePlanScreen(initialDate: date)),
    );
    if (result == true && mounted) {
      _load();
      _loadCalendar();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Call Plans')),
      body: Column(
        children: [
          _buildViewToggle(),
          Expanded(
            child: _viewMode == _PlanViewMode.list ? _buildListBody() : _buildCalendarBody(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(heroTag: 'planListFab', onPressed: _createPlan, child: const Icon(Icons.add)),
    );
  }

  Widget _buildViewToggle() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<_PlanViewMode>(
          segments: const [
            ButtonSegment(value: _PlanViewMode.list, label: Text('List'), icon: Icon(Icons.view_list)),
            ButtonSegment(value: _PlanViewMode.calendar, label: Text('Calendar'), icon: Icon(Icons.calendar_month)),
          ],
          selected: {_viewMode},
          onSelectionChanged: (selection) => _setViewMode(selection.first),
        ),
      ),
    );
  }

  Widget _buildListBody() {
    return Consumer<CallPlanProvider>(
      builder: (context, provider, _) {
        if (provider.isLoading && provider.plans.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }

        if (provider.errorMessage != null && provider.plans.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 48, color: AppTheme.errorColor),
                const SizedBox(height: 16),
                Text(provider.errorMessage!),
                const SizedBox(height: 16),
                ElevatedButton(onPressed: _load, child: const Text('Retry')),
              ],
            ),
          );
        }

        if (provider.plans.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.route_outlined, size: 64, color: AppTheme.textSecondary),
                const SizedBox(height: 16),
                const Text('No call plans yet', style: TextStyle(fontSize: 18, color: AppTheme.textSecondary)),
                const SizedBox(height: 16),
                ElevatedButton.icon(onPressed: _createPlan, icon: const Icon(Icons.add), label: const Text('New Plan')),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () => context.read<CallPlanProvider>().refreshPlans(),
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.all(16),
            itemCount: provider.plans.length + (provider.hasNextPage ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == provider.plans.length) {
                return const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()));
              }
              return _buildPlanCard(provider.plans[index]);
            },
          ),
        );
      },
    );
  }

  Widget _buildCalendarBody() {
    return Consumer<CallPlanProvider>(
      builder: (context, provider, _) {
        final plansByDate = <String, List<CallPlan>>{};
        for (final p in provider.calendarPlans) {
          plansByDate.putIfAbsent(p.planDate, () => []).add(p);
        }

        final days = <DateTime>[];
        for (var d = _gridStart; !d.isAfter(_gridEnd); d = d.add(const Duration(days: 1))) {
          days.add(d);
        }

        final now = DateTime.now();
        final todayStr = _dateStr(now);
        final maxCreateStr = _dateStr(now.add(const Duration(days: _kMaxDaysAhead)));

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _shiftMonth(-1)),
                  Expanded(
                    child: Center(
                      child: Text(
                        DateFormat('MMMM yyyy').format(DateTime(_calYear, _calMonth)),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => _shiftMonth(1)),
                  TextButton(onPressed: _goToday, child: const Text('Today')),
                ],
              ),
            ),
            if (provider.calendarError != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: Text(provider.calendarError!, style: const TextStyle(color: AppTheme.errorColor))),
                    TextButton(onPressed: _loadCalendar, child: const Text('Retry')),
                  ],
                ),
              )
            else if (provider.isLoadingCalendar)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else ...[
              _buildWeekdayHeader(),
              _buildMonthGrid(days, plansByDate, todayStr),
            ],
            const Divider(height: 1),
            Expanded(child: _buildAgenda(plansByDate, todayStr, maxCreateStr)),
          ],
        );
      },
    );
  }

  Widget _buildWeekdayHeader() {
    const labels = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    return Row(
      children: labels
          .map((l) => Expanded(
                child: Center(
                  child: Text(l, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary)),
                ),
              ))
          .toList(),
    );
  }

  Widget _buildMonthGrid(List<DateTime> days, Map<String, List<CallPlan>> plansByDate, String todayStr) {
    final weeks = <List<DateTime>>[];
    for (var i = 0; i < days.length; i += 7) {
      weeks.add(days.sublist(i, i + 7));
    }
    return Column(
      children: weeks
          .map((week) => Row(
                children: week.map((day) => Expanded(child: _buildDayCell(day, plansByDate, todayStr))).toList(),
              ))
          .toList(),
    );
  }

  Widget _buildDayCell(DateTime day, Map<String, List<CallPlan>> plansByDate, String todayStr) {
    final dateStr = _dateStr(day);
    final dayPlans = plansByDate[dateStr] ?? [];
    final isCurrentMonth = day.month == _calMonth && day.year == _calYear;
    final isToday = dateStr == todayStr;
    final isSelected = dateStr == _selectedDate;

    return InkWell(
      onTap: () => _onDayTap(dateStr),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.all(2),
        height: 52,
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryColor.withOpacity(0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: isToday ? Border.all(color: AppTheme.primaryColor, width: 1.5) : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                color: isCurrentMonth ? AppTheme.textPrimary : AppTheme.textSecondary.withOpacity(0.5),
              ),
            ),
            const SizedBox(height: 3),
            if (dayPlans.isNotEmpty) _buildDayDots(dayPlans),
          ],
        ),
      ),
    );
  }

  Widget _buildDayDots(List<CallPlan> dayPlans) {
    const maxDots = 3;
    final visible = dayPlans.take(maxDots).toList();
    final overflow = dayPlans.length - visible.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...visible.map((p) => Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(color: _statusColor(p.status), shape: BoxShape.circle),
            )),
        if (overflow > 0) Text('+$overflow', style: const TextStyle(fontSize: 9, color: AppTheme.textSecondary)),
      ],
    );
  }

  Widget _buildAgenda(Map<String, List<CallPlan>> plansByDate, String todayStr, String maxCreateStr) {
    final selected = _selectedDate;
    if (selected == null) {
      return const Center(child: Text('Select a day to see its plans', style: TextStyle(color: AppTheme.textSecondary)));
    }

    final dayPlans = plansByDate[selected] ?? [];
    final selectedDate = DateTime.parse(selected);
    final canCreate = selected.compareTo(todayStr) >= 0 && selected.compareTo(maxCreateStr) <= 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(DateFormat('EEEE, MMM d, yyyy').format(selectedDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        const SizedBox(height: 4),
        Text(
          dayPlans.isEmpty ? 'No plans' : '${dayPlans.length} plan${dayPlans.length == 1 ? '' : 's'}',
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        ...dayPlans.map(_buildAgendaCard),
        if (dayPlans.isEmpty)
          canCreate
              ? ElevatedButton.icon(
                  onPressed: () => _createPlanForDate(selectedDate),
                  icon: const Icon(Icons.add),
                  label: Text('New Plan for ${DateFormat('MMM d').format(selectedDate)}'),
                )
              : const Text('No plans can be created for this date', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
      ],
    );
  }

  Widget _buildAgendaCard(CallPlan plan) {
    final statusColor = _statusColor(plan.status);
    final currentUserId = context.read<AuthProvider>().user?.id;
    final showRep = plan.rep != null && plan.userId != currentUserId;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _openPlan(plan),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(width: 4, height: 36, decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      showRep ? '${plan.planNumber} · ${plan.rep!.name}' : plan.planNumber,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${CallPlanStatusLabels.label(plan.status)} · ${plan.visitCount} customer${plan.visitCount == 1 ? '' : 's'}',
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                    ),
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

  Widget _buildPlanCard(CallPlan plan) {
    final statusColor = _statusColor(plan.status);
    final dateFormat = DateFormat('EEEE, MMM d, yyyy');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _openPlan(plan),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(plan.planNumber, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: statusColor.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      CallPlanStatusLabels.label(plan.status),
                      style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.calendar_today, size: 16, color: AppTheme.textSecondary),
                  const SizedBox(width: 6),
                  Text(dateFormat.format(DateTime.parse(plan.planDate)), style: const TextStyle(color: AppTheme.textSecondary)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.people_outline, size: 16, color: AppTheme.textSecondary),
                  const SizedBox(width: 6),
                  Text('${plan.visitCount} customer${plan.visitCount == 1 ? '' : 's'}', style: const TextStyle(color: AppTheme.textSecondary)),
                ],
              ),
              if (plan.isRejected && plan.rejectionReason != null) ...[
                const SizedBox(height: 8),
                Text('Rejected: ${plan.rejectionReason}', style: const TextStyle(color: AppTheme.errorColor, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'draft':
        return Colors.grey;
      case 'submitted':
        return AppTheme.warningColor;
      case 'approved':
        return Colors.blue;
      case 'rejected':
        return AppTheme.errorColor;
      case 'in_progress':
        return AppTheme.primaryColor;
      case 'completed':
        return AppTheme.successColor;
      case 'cancelled':
        return Colors.grey;
      default:
        return Colors.grey;
    }
  }
}
