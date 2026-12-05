import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/call_plan_visit.dart';

/// Outcome options offered at check-out - 'auto_closed' is system-only (set by "End day"),
/// never a choice the rep picks themselves.
const List<String> _kOutcomeOptions = [
  'order_taken',
  'no_order_stock_ok',
  'no_order_price',
  'shop_closed',
  'owner_absent',
  'follow_up',
  'other',
];

class CheckOutResult {
  final String outcome;
  final String? notes;

  const CheckOutResult({required this.outcome, this.notes});
}

/// Shows the check-out bottom sheet and returns the chosen outcome + notes, or null if the
/// rep cancelled. [hasLinkedOrder] pre-selects 'order_taken', matching the backend's own
/// default when no outcome is sent and the visit has a linked, non-cancelled sale.
Future<CheckOutResult?> showCheckOutSheet(BuildContext context,
    {bool hasLinkedOrder = false}) {
  return showModalBottomSheet<CheckOutResult>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => _CheckOutSheet(hasLinkedOrder: hasLinkedOrder),
  );
}

class _CheckOutSheet extends StatefulWidget {
  final bool hasLinkedOrder;

  const _CheckOutSheet({required this.hasLinkedOrder});

  @override
  State<_CheckOutSheet> createState() => _CheckOutSheetState();
}

class _CheckOutSheetState extends State<_CheckOutSheet> {
  late String? _outcome = widget.hasLinkedOrder ? 'order_taken' : null;
  final _notesController = TextEditingController();

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  bool get _notesRequired => _outcome == 'other';
  bool get _canConfirm =>
      _outcome != null &&
      (!_notesRequired || _notesController.text.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) {
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Check Out',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      children: [
                        const Text('Outcome *',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        ..._kOutcomeOptions
                            .map((value) => RadioListTile<String>(
                                  value: value,
                                  groupValue: _outcome,
                                  title: Text(VisitOutcomeLabels.label(value)),
                                  contentPadding: EdgeInsets.zero,
                                  onChanged: (v) =>
                                      setState(() => _outcome = v),
                                )),
                        const SizedBox(height: 12),
                        Text(
                          _notesRequired ? 'Notes *' : 'Notes (optional)',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _notesController,
                          maxLines: 3,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: _notesRequired
                                ? 'Required when outcome is Other'
                                : 'Add any notes...',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _canConfirm
                          ? () => Navigator.pop(
                                context,
                                CheckOutResult(
                                  outcome: _outcome!,
                                  notes: _notesController.text.trim().isEmpty
                                      ? null
                                      : _notesController.text.trim(),
                                ),
                              )
                          : null,
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.successColor),
                      child: const Text('Confirm Check Out',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
