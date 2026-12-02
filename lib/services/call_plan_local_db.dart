import 'dart:convert';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// One offline visit action queued while unsynced - check_in | check_out | skip | add_visit.
/// `visitId` is null for add_visit until the server assigns a real one on sync.
class PendingAction {
  final int? id;
  final String clientUuid;
  final String type;
  final int? visitId;
  final int callPlanId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;

  PendingAction({
    this.id,
    required this.clientUuid,
    required this.type,
    this.visitId,
    required this.callPlanId,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  Map<String, dynamic> toRow() => {
        'clientUuid': clientUuid,
        'type': type,
        'visitId': visitId,
        'callPlanId': callPlanId,
        'payload': jsonEncode(payload),
        'createdAt': createdAt.toIso8601String(),
        'attempts': attempts,
        'lastError': lastError,
      };

  factory PendingAction.fromRow(Map<String, dynamic> row) => PendingAction(
        id: row['id'] as int,
        clientUuid: row['clientUuid'] as String,
        type: row['type'] as String,
        visitId: row['visitId'] as int?,
        callPlanId: row['callPlanId'] as int,
        payload: jsonDecode(row['payload'] as String) as Map<String, dynamic>,
        createdAt: DateTime.parse(row['createdAt'] as String),
        attempts: row['attempts'] as int? ?? 0,
        lastError: row['lastError'] as String?,
      );
}

/// sqflite-backed offline queue + single-plan cache for Call Plan execution (Phase 3).
/// `cached_plans` only ever needs to hold "today's plan" in practice - every visit action is
/// scoped to today by the backend anyway - so lookups go by most-recently-cached rather than
/// matching an exact date, which sidesteps the device/company timezone boundary mismatch a
/// strict date match would risk near midnight.
class CallPlanLocalDb {
  CallPlanLocalDb._internal();
  static final CallPlanLocalDb instance = CallPlanLocalDb._internal();

  Database? _db;

  // A broken platform binding (e.g. a dev web build missing sqflite_common_ffi_web's worker
  // binaries - see main.dart) can leave a database call neither resolving nor throwing, which
  // a plain try/catch doesn't catch - every public method below is bounded by this timeout so
  // a broken local database can never hang whatever awaited it (e.g. loading today's plan).
  static const _timeout = Duration(seconds: 3);

  Future<T> _bounded<T>(Future<T> Function(Database db) op) async {
    _db ??= await _open().timeout(_timeout);
    return op(_db!).timeout(_timeout);
  }

  Future<Database> _open() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'call_plan.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE pending_actions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            clientUuid TEXT NOT NULL UNIQUE,
            type TEXT NOT NULL,
            visitId INTEGER,
            callPlanId INTEGER NOT NULL,
            payload TEXT NOT NULL,
            createdAt TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            lastError TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE cached_plans (
            callPlanId INTEGER PRIMARY KEY,
            planDate TEXT NOT NULL,
            json TEXT NOT NULL,
            updatedAt TEXT NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> enqueueAction(PendingAction action) => _bounded(
        (db) => db.insert('pending_actions', action.toRow(), conflictAlgorithm: ConflictAlgorithm.ignore),
      );

  Future<List<PendingAction>> getPendingActions() => _bounded((db) async {
        final rows = await db.query('pending_actions', orderBy: 'id ASC');
        return rows.map(PendingAction.fromRow).toList();
      });

  Future<int> pendingActionCount() => _bounded((db) async {
        final result = await db.rawQuery('SELECT COUNT(*) as c FROM pending_actions');
        return Sqflite.firstIntValue(result) ?? 0;
      });

  Future<void> removeAction(String clientUuid) =>
      _bounded((db) => db.delete('pending_actions', where: 'clientUuid = ?', whereArgs: [clientUuid]));

  /// Non-fatal (couldn't reach the server at all) failures keep the row for a later retry;
  /// a permanent rejection is removed by the caller instead (see CallPlanSyncService).
  Future<void> markAttempt(String clientUuid, String error) => _bounded(
        (db) => db.rawUpdate(
          'UPDATE pending_actions SET attempts = attempts + 1, lastError = ? WHERE clientUuid = ?',
          [error, clientUuid],
        ),
      );

  Future<void> cachePlan(Map<String, dynamic> json) => _bounded(
        (db) => db.insert(
          'cached_plans',
          {
            'callPlanId': json['id'],
            'planDate': json['planDate'],
            'json': jsonEncode(json),
            'updatedAt': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        ),
      );

  Future<Map<String, dynamic>?> getLatestCachedPlan() => _bounded((db) async {
        final rows = await db.query('cached_plans', orderBy: 'updatedAt DESC', limit: 1);
        if (rows.isEmpty) return null;
        return jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
      });

  Future<void> clearAll() => _bounded((db) async {
        await db.delete('pending_actions');
        await db.delete('cached_plans');
      });
}
