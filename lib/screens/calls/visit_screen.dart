import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/call_plan_provider.dart';
import '../../config/theme.dart';
import '../../models/call_plan_visit.dart';
import '../sales/create_sale_screen.dart';
import 'check_out_sheet.dart';

class VisitScreen extends StatefulWidget {
  final CallPlanVisit visit;
  final int planId;

  const VisitScreen({super.key, required this.visit, required this.planId});

  @override
  State<VisitScreen> createState() => _VisitScreenState();
}

class _VisitScreenState extends State<VisitScreen> {
  late CallPlanVisit _visit;
  bool _busy = false;
  bool _tookOrder = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _visit = widget.visit;
    if (_visit.isCheckedIn) _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  // The provider applies an optimistic patch to today's plan immediately and queues the
  // action for background sync (Phase 3) - pull this visit's fresh copy back out of it,
  // whether that's still the optimistic version or, once a sync has reconciled it, real
  // server truth.
  void _refreshFromProvider() {
    final plan = context.read<CallPlanProvider>().todayPlan;
    if (plan == null) return;
    final match = plan.visits.where((v) => v.id == _visit.id);
    if (match.isNotEmpty) {
      setState(() => _visit = match.first);
    }
  }

  Future<void> _checkIn() async {
    setState(() => _busy = true);
    final ok = await context.read<CallPlanProvider>().checkIn(_visit.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _refreshFromProvider();
      _startTimer();
    } else {
      _showError();
    }
  }

  Future<void> _skip() async {
    final reason = await _promptSkipReason();
    if (reason == null || reason.trim().isEmpty) return;
    if (!mounted) return;

    setState(() => _busy = true);
    final ok = await context.read<CallPlanProvider>().skipVisit(_visit.id, reason: reason.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context, true);
    } else {
      _showError();
    }
  }

  Future<String?> _promptSkipReason() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Skip this visit?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Reason *', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Skip'),
          ),
        ],
      ),
    );
  }

  Future<void> _takeOrder() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreateSaleScreen(visitId: _visit.id, initialCustomer: _visit.customer),
      ),
    );
    if (result == true && mounted) {
      setState(() => _tookOrder = true);
    }
  }

  Future<void> _checkOut() async {
    final result = await showCheckOutSheet(context, hasLinkedOrder: _tookOrder);
    if (result == null) return;
    if (!mounted) return;

    setState(() => _busy = true);
    final ok = await context.read<CallPlanProvider>().checkOut(_visit.id, outcome: result.outcome, notes: result.notes);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context, true);
    } else {
      _showError();
    }
  }

  void _showError() {
    final error = context.read<CallPlanProvider>().errorMessage;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? 'Something went wrong')));
  }

  Future<void> _call(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  String _elapsed() {
    if (_visit.checkInAt == null) return '';
    final d = DateTime.now().difference(_visit.checkInAt!);
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final customer = _visit.customer;

    return Scaffold(
      appBar: AppBar(title: Text(customer?.name ?? 'Visit')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_visit.isUnplanned)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Chip(
                label: const Text('Unplanned'),
                backgroundColor: AppTheme.warningColor.withOpacity(0.15),
                labelStyle: const TextStyle(color: AppTheme.warningColor, fontWeight: FontWeight.w600),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer?.code != null ? '${customer!.code} - ${customer.name}' : (customer?.name ?? 'Unknown customer'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (customer?.phone != null && customer!.phone!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => _call(customer.phone!),
                      child: Row(
                        children: [
                          const Icon(Icons.phone, size: 16, color: AppTheme.primaryColor),
                          const SizedBox(width: 6),
                          Text(customer.phone!, style: const TextStyle(color: AppTheme.primaryColor)),
                        ],
                      ),
                    ),
                  ],
                  if (customer != null && customer.fullAddress.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on_outlined, size: 16, color: AppTheme.textSecondary),
                        const SizedBox(width: 6),
                        Expanded(child: Text(customer.fullAddress, style: const TextStyle(color: AppTheme.textSecondary))),
                      ],
                    ),
                  ],
                  if (_visit.objective != null) ...[
                    const SizedBox(height: 10),
                    Text('Objective: ${VisitObjectiveLabels.label(_visit.objective)}', style: const TextStyle(color: AppTheme.textSecondary)),
                  ],
                  if (_visit.plannedTime != null) ...[
                    const SizedBox(height: 4),
                    Text('Planned time: ${_visit.plannedTime}', style: const TextStyle(color: AppTheme.textSecondary)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildStatusSection(),
        ],
      ),
    );
  }

  Widget _buildStatusSection() {
    if (_visit.isPlanned) {
      return Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _busy ? null : _checkIn,
              icon: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.login),
              label: const Text('Check In', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _skip,
              icon: const Icon(Icons.skip_next),
              label: const Text('Skip'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.errorColor,
                side: const BorderSide(color: AppTheme.errorColor),
              ),
            ),
          ),
        ],
      );
    }

    if (_visit.isCheckedIn) {
      return Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppTheme.successColor.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
            child: Column(
              children: [
                const Text('Checked In', style: TextStyle(color: AppTheme.successColor, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(_elapsed(), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                if (_visit.locationStatus == 'unavailable')
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('No GPS recorded', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton.icon(
              onPressed: _takeOrder,
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(_tookOrder ? 'Order Taken - Add Another' : 'Take Order'),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _busy ? null : _checkOut,
              icon: const Icon(Icons.logout),
              label: const Text('Check Out', style: TextStyle(fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.successColor),
            ),
          ),
        ],
      );
    }

    // completed / skipped / missed - read-only summary
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_statusLabel(), style: const TextStyle(fontWeight: FontWeight.bold)),
          if (_visit.outcome != null) ...[
            const SizedBox(height: 8),
            Text('Outcome: ${VisitOutcomeLabels.label(_visit.outcome)}'),
          ],
          if (_visit.skipReason != null) ...[
            const SizedBox(height: 8),
            Text('Reason: ${_visit.skipReason}'),
          ],
          if (_visit.notes != null && _visit.notes!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Notes: ${_visit.notes}'),
          ],
          if (_visit.checkInAt != null) ...[
            const SizedBox(height: 8),
            Text('Checked in: ${_visit.checkInAt!.toLocal()}', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          ],
          if (_visit.checkOutAt != null) ...[
            const SizedBox(height: 4),
            Text('Checked out: ${_visit.checkOutAt!.toLocal()}', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  String _statusLabel() {
    if (_visit.isCompleted) return 'Visit Completed';
    if (_visit.isSkipped) return 'Visit Skipped';
    if (_visit.isMissed) return 'Visit Missed';
    return _visit.status;
  }
}
