import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'credential_vault.dart';

class AuditEntry {
  final int id;
  final int networkId;
  final DateTime at;
  final String action;
  final String entity;
  final int? entityId;
  final String summary;
  const AuditEntry({
    required this.id,
    required this.networkId,
    required this.at,
    required this.action,
    required this.entity,
    required this.entityId,
    required this.summary,
  });
}

/// Append-only change log. Summaries are encrypted like every other text
/// field and must never contain passwords or other secrets.
class AuditService {
  AuditService._();

  static const entityLabels = <String, String>{
    'device': 'جهاز',
    'purchase': 'مشتريات',
    'stock': 'مخزون',
    'point': 'نقطة توزيع',
    'asset': 'محتوى نقطة',
    'switch': 'سويتش',
    'port': 'منفذ',
    'link': 'ربط بث',
    'network': 'شبكة',
    'client': 'عميل',
    'backup': 'نسخ احتياطي',
    'security': 'أمان',
  };

  static const actionLabels = <String, String>{
    'create': 'إضافة',
    'update': 'تعديل',
    'delete': 'حذف',
    'import': 'استيراد',
    'status': 'تغيير حالة',
    'assign': 'تخصيص',
    'restore': 'استعادة',
    'backup': 'نسخة',
    'config': 'إعداد',
  };

  static Future<void> log(
    DatabaseExecutor db, {
    required int networkId,
    required String action,
    required String entity,
    int? entityId,
    required String summary,
  }) async {
    try {
      await db.insert('audit_log', {
        'networkId': networkId,
        'at': DateTime.now().toIso8601String(),
        'action': action,
        'entity': entity,
        'entityId': entityId,
        'summary': await CredentialVault.encrypt(summary),
      });
    } on DatabaseException {
      // The log is a convenience; it must never block saving or deleting data.
    }
  }

  static Future<List<AuditEntry>> recent(
    DatabaseExecutor db, {
    int? networkId,
    String? entity,
    int limit = 100,
    int offset = 0,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (networkId != null) {
      where.add('networkId = ?');
      args.add(networkId);
    }
    if (entity != null) {
      where.add('entity = ?');
      args.add(entity);
    }
    final rows = await db.query('audit_log',
        where: where.isEmpty ? null : where.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'id DESC',
        limit: limit,
        offset: offset);
    final result = <AuditEntry>[];
    for (final row in rows) {
      var summary = '';
      try {
        summary = await CredentialVault.decrypt('${row['summary'] ?? ''}');
      } catch (_) {
        summary = '(تعذر فك التشفير)';
      }
      result.add(AuditEntry(
        id: (row['id'] as num).toInt(),
        networkId: (row['networkId'] as num?)?.toInt() ?? 1,
        at: DateTime.tryParse('${row['at']}') ?? DateTime.now(),
        action: '${row['action']}',
        entity: '${row['entity']}',
        entityId: (row['entityId'] as num?)?.toInt(),
        summary: summary,
      ));
    }
    return result;
  }

  /// Keeps the log bounded: drops everything older than [keep] newest rows.
  static Future<void> trim(DatabaseExecutor db, {int keep = 5000}) async {
    await db.execute(
        'DELETE FROM audit_log WHERE id <= (SELECT MAX(id) FROM audit_log) - ?',
        [keep]);
  }
}
