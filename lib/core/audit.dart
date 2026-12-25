import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/entities.dart';
import 'db.dart';

class AuditEntry {
  final int id;
  final int networkId;
  final String at;
  final String action;
  final String entity;
  final int? entityId;
  final String summary;
  const AuditEntry(this.id, this.networkId, this.at, this.action, this.entity,
      this.entityId, this.summary);

  factory AuditEntry.fromMap(Map<String, Object?> m) => AuditEntry(
        asIntOr(m['id'], 0),
        asIntOr(m['networkId'], 0),
        (m['at'] ?? '').toString(),
        (m['action'] ?? '').toString(),
        (m['entity'] ?? '').toString(),
        asInt(m['entityId']),
        (m['summary'] ?? '').toString(),
      );
}

/// Global change notifier. Screens listen and reload when any service writes.
class AppEvents {
  AppEvents._();
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);
  static void notify() => changed.value++;
}

class Audit {
  static Future<void> log(
    DatabaseExecutor db, {
    required int networkId,
    required String action,
    required String entity,
    int? entityId,
    String summary = '',
  }) async {
    await db.insert('audit_log', {
      'networkId': networkId,
      'at': nowIso(),
      'action': action,
      'entity': entity,
      'entityId': entityId,
      'summary': summary,
    });
  }

  static Future<List<AuditEntry>> recent(int? networkId, {int limit = 300}) async {
    final db = await MakariDb.instance.database;
    final rows = await db.query(
      'audit_log',
      where: networkId == null ? null : 'networkId = ?',
      whereArgs: networkId == null ? null : [networkId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(AuditEntry.fromMap).toList();
  }
}
