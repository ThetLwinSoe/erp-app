import 'customer.dart';

class CallPlanVisit {
  final int id;
  final int callPlanId;
  final int customerId;
  final int sequence;
  final String? plannedTime;
  final String? objective;
  final bool isUnplanned;
  final String status;
  final DateTime? checkInAt;
  final double? checkInLat;
  final double? checkInLng;
  final int? checkInAccuracyM;
  final DateTime? checkOutAt;
  final double? checkOutLat;
  final double? checkOutLng;
  final int? checkOutAccuracyM;
  final String? locationStatus;
  final String? outcome;
  final String? notes;
  final String? skipReason;
  final Customer? customer;

  CallPlanVisit({
    required this.id,
    required this.callPlanId,
    required this.customerId,
    required this.sequence,
    this.plannedTime,
    this.objective,
    this.isUnplanned = false,
    this.status = 'planned',
    this.checkInAt,
    this.checkInLat,
    this.checkInLng,
    this.checkInAccuracyM,
    this.checkOutAt,
    this.checkOutLat,
    this.checkOutLng,
    this.checkOutAccuracyM,
    this.locationStatus,
    this.outcome,
    this.notes,
    this.skipReason,
    this.customer,
  });

  factory CallPlanVisit.fromJson(Map<String, dynamic> json) {
    return CallPlanVisit(
      id: json['id'],
      callPlanId: json['callPlanId'] ?? 0,
      customerId: json['customerId'] ?? 0,
      sequence: json['sequence'] ?? 0,
      plannedTime: json['plannedTime'],
      objective: json['objective'],
      isUnplanned: json['isUnplanned'] ?? false,
      status: json['status'] ?? 'planned',
      checkInAt: json['checkInAt'] != null ? DateTime.parse(json['checkInAt']) : null,
      checkInLat: _parseDouble(json['checkInLat']),
      checkInLng: _parseDouble(json['checkInLng']),
      checkInAccuracyM: json['checkInAccuracyM'],
      checkOutAt: json['checkOutAt'] != null ? DateTime.parse(json['checkOutAt']) : null,
      checkOutLat: _parseDouble(json['checkOutLat']),
      checkOutLng: _parseDouble(json['checkOutLng']),
      checkOutAccuracyM: json['checkOutAccuracyM'],
      locationStatus: json['locationStatus'],
      outcome: json['outcome'],
      notes: json['notes'],
      skipReason: json['skipReason'],
      customer: json['customer'] != null ? Customer.fromJson(json['customer']) : null,
    );
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  bool get isPlanned => status == 'planned';
  bool get isCheckedIn => status == 'checked_in';
  bool get isCompleted => status == 'completed';
  bool get isSkipped => status == 'skipped';
  bool get isMissed => status == 'missed';
  bool get isDone => isCompleted || isSkipped || isMissed;
}

class VisitObjectiveLabels {
  static const Map<String, String> labels = {
    'order': 'Order',
    'follow_up': 'Follow-up',
    'new_product': 'New Product',
    'relationship': 'Relationship',
    'other': 'Other',
  };

  static String label(String? value) => labels[value] ?? (value ?? '-');
}

class VisitOutcomeLabels {
  static const Map<String, String> labels = {
    'order_taken': 'Order Taken',
    'no_order_stock_ok': 'No Order - Stock OK',
    'no_order_price': 'No Order - Price Issue',
    'shop_closed': 'Shop Closed',
    'owner_absent': 'Owner Absent',
    'follow_up': 'Follow-up Needed',
    'other': 'Other',
    'auto_closed': 'Auto-closed (day ended)',
  };

  static String label(String? value) => labels[value] ?? (value ?? '-');
}
