import 'user.dart';
import 'call_plan_visit.dart';

class CallPlan {
  final int id;
  final String planNumber;
  final int companyId;
  final int userId;
  final int createdById;
  final int? approvedById;
  final String planDate;
  final String status;
  final String? notes;
  final String? rejectionReason;
  final DateTime? submittedAt;
  final DateTime? approvedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final User? rep;
  final User? createdBy;
  final User? approvedBy;
  final List<CallPlanVisit> visits;
  final int visitCount;

  CallPlan({
    required this.id,
    required this.planNumber,
    required this.companyId,
    required this.userId,
    required this.createdById,
    this.approvedById,
    required this.planDate,
    this.status = 'draft',
    this.notes,
    this.rejectionReason,
    this.submittedAt,
    this.approvedAt,
    this.startedAt,
    this.completedAt,
    this.rep,
    this.createdBy,
    this.approvedBy,
    this.visits = const [],
    int? visitCount,
  }) : visitCount = visitCount ?? visits.length;

  factory CallPlan.fromJson(Map<String, dynamic> json) {
    return CallPlan(
      id: json['id'],
      planNumber: json['planNumber'] ?? '',
      companyId: json['companyId'] ?? 0,
      userId: json['userId'] ?? 0,
      createdById: json['createdById'] ?? 0,
      approvedById: json['approvedById'],
      planDate: json['planDate'] ?? '',
      status: json['status'] ?? 'draft',
      notes: json['notes'],
      rejectionReason: json['rejectionReason'],
      submittedAt: json['submittedAt'] != null ? DateTime.parse(json['submittedAt']) : null,
      approvedAt: json['approvedAt'] != null ? DateTime.parse(json['approvedAt']) : null,
      startedAt: json['startedAt'] != null ? DateTime.parse(json['startedAt']) : null,
      completedAt: json['completedAt'] != null ? DateTime.parse(json['completedAt']) : null,
      rep: json['rep'] != null ? User.fromJson(json['rep']) : null,
      createdBy: json['createdBy'] != null ? User.fromJson(json['createdBy']) : null,
      approvedBy: json['approvedBy'] != null ? User.fromJson(json['approvedBy']) : null,
      visits: json['visits'] != null
          ? (json['visits'] as List).map((v) => CallPlanVisit.fromJson(v)).toList()
          : const [],
      // The list/calendar endpoint sends a plain visitCount int instead of the visits
      // array (to keep the payload light) - fall back to it when visits wasn't sent.
      visitCount: json['visitCount'],
    );
  }

  bool get isDraft => status == 'draft';
  bool get isSubmitted => status == 'submitted';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';
  bool get isInProgress => status == 'in_progress';
  bool get isCompleted => status == 'completed';
  bool get isCancelled => status == 'cancelled';

  /// Visits can only be checked in/out/skipped/added while the plan is in one of these states.
  bool get isExecutable => isApproved || isInProgress;

  /// Only a draft or rejected plan can have its header/visits replaced (PUT /call-plans/:id).
  bool get isEditable => isDraft || isRejected;

  int get doneCount => visits.where((v) => v.isDone).length;
}

class CallPlanStatusLabels {
  static const Map<String, String> labels = {
    'draft': 'Draft',
    'submitted': 'Submitted',
    'approved': 'Approved',
    'rejected': 'Rejected',
    'in_progress': 'In Progress',
    'completed': 'Completed',
    'cancelled': 'Cancelled',
  };

  static String label(String value) => labels[value] ?? value;
}
