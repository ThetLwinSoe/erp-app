import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/call_plan_provider.dart';
import '../../providers/customer_provider.dart';
import '../../config/theme.dart';
import '../../models/customer.dart';
import '../../models/call_plan.dart';
import '../../models/call_plan_visit.dart';

// Must match CALL_PLAN_MAX_DAYS_AHEAD in erp-system's src/utils/constants.js.
const int _kMaxDaysAhead = 60;
// Must match CALL_PLAN_MAX_VISITS in erp-system's src/utils/constants.js.
const int _kMaxVisits = 50;

class _PlanVisitDraft {
  final int customerId;
  final String customerLabel;
  String? plannedTime;
  String? objective;

  _PlanVisitDraft(
      {required this.customerId,
      required this.customerLabel,
      this.plannedTime,
      this.objective});
}

class CreatePlanScreen extends StatefulWidget {
  // null = creating a brand new plan for today/self.
  final int? planId;
  // Pre-fills the plan date when creating (e.g. tapping an empty day on the calendar).
  // Ignored in edit mode, where the plan's own date always wins.
  final DateTime? initialDate;

  const CreatePlanScreen({super.key, this.planId, this.initialDate});

  @override
  State<CreatePlanScreen> createState() => _CreatePlanScreenState();
}

class _CreatePlanScreenState extends State<CreatePlanScreen> {
  final _notesController = TextEditingController();
  DateTime? _planDate;
  final List<_PlanVisitDraft> _visits = [];
  bool _loading = false;
  bool _saving = false;
  bool _copying = false;
  String? _status;

  bool get _isEditMode => widget.planId != null;
  bool get _readOnly =>
      _isEditMode &&
      _status != null &&
      _status != 'draft' &&
      _status != 'rejected';

  @override
  void initState() {
    super.initState();
    if (_isEditMode) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPlan());
    } else if (widget.initialDate != null) {
      _planDate = widget.initialDate;
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadPlan() async {
    final ok =
        await context.read<CallPlanProvider>().fetchPlanById(widget.planId!);
    if (!mounted) return;

    if (ok) {
      final plan = context.read<CallPlanProvider>().selectedPlan!;
      final sorted = [...plan.visits]
        ..sort((a, b) => a.sequence.compareTo(b.sequence));
      setState(() {
        _status = plan.status;
        _planDate = DateTime.tryParse(plan.planDate);
        _notesController.text = plan.notes ?? '';
        _visits
          ..clear()
          ..addAll(sorted.map((v) => _PlanVisitDraft(
                customerId: v.customerId,
                customerLabel: v.customer?.code != null
                    ? '${v.customer!.code} - ${v.customer!.name}'
                    : (v.customer?.name ?? 'Customer #${v.customerId}'),
                plannedTime: v.plannedTime,
                objective: v.objective,
              )));
        _loading = false;
      });
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final maxDate = today.add(const Duration(days: _kMaxDaysAhead));
    final picked = await showDatePicker(
      context: context,
      initialDate:
          _planDate != null && !_planDate!.isBefore(today) ? _planDate! : today,
      firstDate: today,
      lastDate: maxDate,
    );
    if (picked != null) setState(() => _planDate = picked);
  }

  /// Mobile counterpart to the web's "Copy to new date" action (CallPlanDetails.jsx) - copies
  /// this plan's customer list onto a brand-new draft for a rep-chosen date, then navigates
  /// straight there so the rep can review/adjust before submitting.
  Future<void> _copyToNewDate() async {
    final provider = context.read<CallPlanProvider>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final maxDate = today.add(const Duration(days: _kMaxDaysAhead));
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: maxDate,
    );
    if (picked == null) return;

    setState(() => _copying = true);
    final newPlan = await provider.copyPlan(widget.planId!,
        planDate: DateFormat('yyyy-MM-dd').format(picked));

    if (!mounted) return;
    setState(() => _copying = false);

    if (newPlan != null) {
      // Not pushReplacement: that would complete *this* screen's own awaited push-result
      // immediately (while the new plan is still a fresh draft), so the caller (plan list/
      // today screen) refreshes too early and never again once the new draft is later saved/
      // submitted. Pushing on top and waiting for it to finish means the caller's refresh
      // fires once, at the right time, reflecting whatever the rep actually ends up doing.
      final innerResult = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => CreatePlanScreen(planId: newPlan.id)),
      );
      if (!mounted) return;
      Navigator.pop(context, innerResult ?? true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(provider.errorMessage ?? 'Failed to copy plan')));
    }
  }

  void _addCustomer() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => _CustomerPicker(
        onSelect: (customer) {
          Navigator.pop(context);
          if (_visits.any((v) => v.customerId == customer.id)) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('This customer is already in the plan')));
            return;
          }
          if (_visits.length >= _kMaxVisits) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content:
                    Text('A plan can have at most $_kMaxVisits customers')));
            return;
          }
          setState(() {
            _visits.add(_PlanVisitDraft(
              customerId: customer.id,
              customerLabel: customer.code != null
                  ? '${customer.code} - ${customer.name}'
                  : customer.name,
            ));
          });
        },
      ),
    );
  }

  void _removeVisit(int index) => setState(() => _visits.removeAt(index));

  void _moveVisit(int index, int direction) {
    final target = index + direction;
    if (target < 0 || target >= _visits.length) return;
    setState(() {
      final item = _visits.removeAt(index);
      _visits.insert(target, item);
    });
  }

  Future<void> _pickTime(int index) async {
    final current = _visits[index].plannedTime;
    TimeOfDay initial = TimeOfDay.now();
    if (current != null && current.contains(':')) {
      final parts = current.split(':');
      initial = TimeOfDay(
          hour: int.tryParse(parts[0]) ?? 0,
          minute: int.tryParse(parts[1]) ?? 0);
    }
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null) {
      setState(() => _visits[index].plannedTime =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
    }
  }

  Future<void> _pickObjective(int index) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
                title: const Text('None'),
                onTap: () => Navigator.pop(context, '')),
            ...VisitObjectiveLabels.labels.entries.map(
              (e) => ListTile(
                  title: Text(e.value),
                  onTap: () => Navigator.pop(context, e.key)),
            ),
          ],
        ),
      ),
    );
    if (picked != null) {
      setState(() => _visits[index].objective = picked.isEmpty ? null : picked);
    }
  }

  Future<void> _save(bool submit) async {
    if (_planDate == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Select a plan date')));
      return;
    }
    if (_visits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add at least one customer to the plan')));
      return;
    }

    setState(() => _saving = true);

    final dateStr = DateFormat('yyyy-MM-dd').format(_planDate!);
    final visitsPayload = _visits
        .map((v) => {
              'customerId': v.customerId,
              if (v.plannedTime != null && v.plannedTime!.isNotEmpty)
                'plannedTime': v.plannedTime,
              if (v.objective != null && v.objective!.isNotEmpty)
                'objective': v.objective,
            })
        .toList();

    final provider = context.read<CallPlanProvider>();
    dynamic result;
    String? partialFailureMessage;

    if (_isEditMode) {
      result = await provider.updatePlan(widget.planId!,
          planDate: dateStr,
          visits: visitsPayload,
          notes: _notesController.text);
      if (result != null && submit) {
        // A rejected plan can't go straight to submitted - it passes through draft first
        // (clearing the rejection reason), matching CALL_PLAN_TRANSITIONS on the backend.
        if (_status == 'rejected') {
          final draftOk = await provider.updateStatus(widget.planId!, 'draft');
          if (!draftOk) {
            result = null;
          } else {
            _status = 'draft';
          }
        }
        if (result != null) {
          final submitOk =
              await provider.updateStatus(widget.planId!, 'submitted');
          if (!submitOk) {
            // The edit above (and, for a rejected plan, the draft transition) already
            // succeeded - only resubmission failed, leaving a valid draft rather than a
            // corrupt state. Mirrors erp-system's CreateCallPlan.jsx handleSave fix: say so
            // specifically instead of falling through to the generic save-failed message,
            // and stay on this screen so the rep can just tap Submit again.
            partialFailureMessage =
                'Saved as draft, but ${provider.errorMessage ?? 'resubmitting failed'}. Your edits were kept - tap Submit when ready to resubmit.';
          }
        }
      }
    } else {
      result = await provider.createPlan(
          planDate: dateStr,
          visits: visitsPayload,
          notes: _notesController.text,
          submit: submit);
    }

    if (!mounted) return;
    setState(() => _saving = false);

    if (partialFailureMessage != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(partialFailureMessage)));
      return;
    }

    if (result != null) {
      Navigator.pop(context, true);
    } else {
      final error = provider.errorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error ?? 'Failed to save plan')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Plan')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
            _isEditMode ? (_readOnly ? 'View Plan' : 'Edit Plan') : 'New Plan'),
        actions: [
          if (_isEditMode)
            IconButton(
              icon: _copying
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.content_copy),
              tooltip: 'Copy to new date',
              onPressed: _copying ? null : _copyToNewDate,
            ),
        ],
      ),
      body: Column(
        children: [
          if (_readOnly)
            Container(
              width: double.infinity,
              color: AppTheme.warningColor.withOpacity(0.15),
              padding: const EdgeInsets.all(12),
              child: Text(
                'This plan is ${_status != null ? CallPlanStatusLabels.label(_status!) : ''} and can no longer be edited.',
                style: const TextStyle(
                    color: AppTheme.warningColor, fontWeight: FontWeight.w600),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildSectionTitle('Plan Date'),
                InkWell(
                  onTap: _readOnly ? null : _pickDate,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      children: [
                        const Icon(Icons.calendar_today,
                            color: AppTheme.textSecondary, size: 18),
                        const SizedBox(width: 12),
                        Text(
                          _planDate != null
                              ? DateFormat('EEEE, MMM d, yyyy')
                                  .format(_planDate!)
                              : 'Select a date',
                          style: TextStyle(
                              color: _planDate != null
                                  ? AppTheme.textPrimary
                                  : AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _buildSectionTitle('Notes (optional)'),
                TextField(
                  controller: _notesController,
                  enabled: !_readOnly,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'Add any notes for this plan...'),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildSectionTitle(
                        'Customers (${_visits.length}/$_kMaxVisits)'),
                    if (!_readOnly)
                      TextButton.icon(
                        onPressed:
                            _visits.length >= _kMaxVisits ? null : _addCustomer,
                        icon: const Icon(Icons.add),
                        label: const Text('Add'),
                      ),
                  ],
                ),
                if (_visits.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                        color: AppTheme.backgroundColor,
                        borderRadius: BorderRadius.circular(8)),
                    child: const Center(
                        child: Text('No customers added yet',
                            style: TextStyle(color: AppTheme.textSecondary))),
                  )
                else
                  ..._visits
                      .asMap()
                      .entries
                      .map((entry) => _buildVisitCard(entry.key, entry.value)),
              ],
            ),
          ),
          if (!_readOnly) _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(title,
          style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary)),
    );
  }

  Widget _buildVisitCard(int index, _PlanVisitDraft visit) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                    radius: 14,
                    backgroundColor: AppTheme.primaryColor.withOpacity(0.1),
                    child: Text('${index + 1}',
                        style: const TextStyle(
                            color: AppTheme.primaryColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12))),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(visit.customerLabel,
                        style: const TextStyle(fontWeight: FontWeight.w500))),
                if (!_readOnly) ...[
                  IconButton(
                      icon: const Icon(Icons.arrow_upward, size: 18),
                      onPressed:
                          index == 0 ? null : () => _moveVisit(index, -1),
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(4)),
                  IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 18),
                      onPressed: index == _visits.length - 1
                          ? null
                          : () => _moveVisit(index, 1),
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(4)),
                  IconButton(
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: AppTheme.errorColor),
                      onPressed: () => _removeVisit(index),
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(4)),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _readOnly ? null : () => _pickTime(index),
                    icon: const Icon(Icons.schedule, size: 16),
                    label: Text(visit.plannedTime ?? 'Planned time',
                        style: const TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _readOnly ? null : () => _pickObjective(index),
                    icon: const Icon(Icons.flag_outlined, size: 16),
                    label: Text(
                        VisitObjectiveLabels.label(visit.objective) == '-'
                            ? 'Objective'
                            : VisitObjectiveLabels.label(visit.objective),
                        style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 10,
              offset: const Offset(0, -2))
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => _save(false),
                child: const Text('Save Draft'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: _saving ? null : () => _save(true),
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Save & Submit'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerPicker extends StatefulWidget {
  final void Function(Customer) onSelect;

  const _CustomerPicker({required this.onSelect});

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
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
        return Container(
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
              const Text('Add Customer',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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
                                  maxLines: 1, overflow: TextOverflow.ellipsis)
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
        );
      },
    );
  }
}
