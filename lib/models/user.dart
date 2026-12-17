class User {
  final int id;
  final String email;
  final String name;
  final String role;
  final int? companyId;
  final Company? company;
  final bool callPlanAccess;
  final bool unplannedVisitAccess;

  User({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
    this.companyId,
    this.company,
    this.callPlanAccess = false,
    this.unplannedVisitAccess = false,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'],
      email: json['email'] ?? '',
      name: json['name'] ?? '',
      role: json['role'] ?? 'sale_rep',
      companyId: json['companyId'],
      company: (json['company'] ?? json['Company']) != null
          ? Company.fromJson(json['company'] ?? json['Company'])
          : null,
      callPlanAccess: json['callPlanAccess'] ?? false,
      unplannedVisitAccess: json['unplannedVisitAccess'] ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'name': name,
      'role': role,
      'companyId': companyId,
      'callPlanAccess': callPlanAccess,
      'unplannedVisitAccess': unplannedVisitAccess,
    };
  }

  bool get isSaleRep => role == 'sale_rep';
  bool get isAdmin => role == 'admin' || role == 'superadmin';

  /// Same two-knob gate as the web app's canAccessCallPlan: the company must have the
  /// feature on, and the user needs their own access flag unless they're an admin.
  bool get canUseCallPlan => (company?.callPlanEnabled ?? false) && (callPlanAccess || isAdmin);

  /// Sub-permission of callPlanAccess: only a Sale Rep is ever blocked from adding an
  /// unplanned visit (mirrors the backend's addUnplannedVisit gate in callPlans.service.js) -
  /// every other role already passes.
  bool get canAddUnplannedVisit => !isSaleRep || unplannedVisitAccess;

  /// A Sale Rep with Call Plan access must take orders only through a checked-in visit -
  /// the free-form "New Sale" entry points (Dashboard quick action, Sales tab FAB/empty
  /// state) are hidden for them. Mirrors the backend's requireCallPlanVisit gate
  /// (sales.controller.js) - keep in sync.
  bool get restrictedToCallPlanOrders => isSaleRep && canUseCallPlan;
}

class Company {
  final int id;
  final String name;
  final String? address;
  final String? phone;
  final String? email;
  final String status;
  final String? logo;
  final String currency;
  final bool callPlanEnabled;

  Company({
    required this.id,
    required this.name,
    this.address,
    this.phone,
    this.email,
    required this.status,
    this.logo,
    required this.currency,
    this.callPlanEnabled = false,
  });

  factory Company.fromJson(Map<String, dynamic> json) {
    return Company(
      id: json['id'],
      name: json['name'] ?? '',
      address: json['address'],
      phone: json['phone'],
      email: json['email'],
      status: json['status'] ?? 'active',
      logo: json['logo'],
      currency: json['currency'] ?? 'USD',
      callPlanEnabled: json['callPlanEnabled'] ?? false,
    );
  }
}
