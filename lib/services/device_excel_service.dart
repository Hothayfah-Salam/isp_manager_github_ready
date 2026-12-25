import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart' as xl;

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';
import '../utils/validators.dart' as v;
import 'client_service.dart';
import 'device_service.dart';
import 'distribution_service.dart';

/// One spreadsheet row after validation, kept so the user can review why a
/// row was rejected before anything is written.
class DeviceImportRow {
  final int rowNumber;
  final Map<String, String> values;
  final List<String> errors;
  final List<String> warnings;
  const DeviceImportRow({
    required this.rowNumber,
    this.values = const {},
    this.errors = const [],
    this.warnings = const [],
  });
  bool get isValid => errors.isEmpty;
}

enum ImportDuplicateMode { skip, update }

class ImportSummary {
  final int inserted;
  final int updated;
  final int skipped;
  const ImportSummary({this.inserted = 0, this.updated = 0, this.skipped = 0});
}

/// Excel import/export for devices, adapted from the reference build to the
/// current models: rows are validated first (preview), clients are found or
/// created by phone, and the location column is matched to a point by name.
class DeviceExcelService {
  DeviceExcelService._();
  static final instance = DeviceExcelService._();

  static const headers = <String>[
    'عنوان IP الجهاز',
    'عنوان MAC',
    'نوع البث',
    'VLAN',
    'اسم العميل',
    'الهاتف',
    'الموقع / القطاع',
    'نوع / موديل الجهاز',
    'حالة الجهاز',
    'تاريخ التسجيل',
    'الملاحظات',
  ];

  /// Builds a template/export workbook for [rows] (device + client + point).
  Uint8List createBytes(List<DeviceRow> rows) {
    final workbook = xl.Excel.createExcel();
    final defaultSheet = workbook.getDefaultSheet() ?? 'Sheet1';
    workbook.rename(defaultSheet, 'الأجهزة');
    final sheet = workbook['الأجهزة'];
    sheet.appendRow(headers.map((h) => xl.TextCellValue(h)).toList());
    for (final row in rows) {
      final d = row.device;
      sheet.appendRow([
        xl.TextCellValue(d.ipAddress),
        xl.TextCellValue(d.macAddress),
        xl.TextCellValue(d.broadcastType.label),
        xl.TextCellValue(d.vlanId),
        xl.TextCellValue(row.clientName),
        xl.TextCellValue(row.clientPhone),
        xl.TextCellValue(row.pointName.isNotEmpty ? row.pointName : d.location),
        xl.TextCellValue(
            [d.deviceType, d.model].where((e) => e.isNotEmpty).join(' / ')),
        xl.TextCellValue(d.status.label),
        xl.TextCellValue(d.installDate),
        xl.TextCellValue(d.notes),
      ]);
    }
    return Uint8List.fromList(workbook.encode() ?? const []);
  }

  /// Parses and validates a workbook without writing anything.
  List<DeviceImportRow> readBytes(List<int> bytes) {
    final workbook = xl.Excel.decodeBytes(bytes);
    if (workbook.tables.isEmpty) {
      throw const FormatException('لا يحتوي الملف على ورقة بيانات');
    }
    final rows = workbook.tables.values.first.rows;
    if (rows.isEmpty) throw const FormatException('ورقة Excel فارغة');
    final index = <String, int>{};
    for (var i = 0; i < rows.first.length; i++) {
      final header = _normalize(_cellText(rows.first[i]?.value));
      if (header.isNotEmpty) index[header] = i;
    }
    int? findColumn(List<String> aliases) {
      for (final alias in aliases) {
        final column = index[_normalize(alias)];
        if (column != null) return column;
      }
      return null;
    }

    final ipColumn = findColumn(
        ['عنوان IP الجهاز', 'عنوان IP', 'عنوان الاي بي', 'IP Address', 'IP']);
    final macColumn =
        findColumn(['عنوان MAC', 'MAC الجهاز', 'MAC Address', 'MAC']);
    final broadcastColumn = findColumn(['نوع البث', 'نوع بث']);
    final vlanColumn = findColumn(['VLAN', 'رقم VLAN', 'رقم الفيلان']);
    final customerColumn =
        findColumn(['اسم العميل', 'العميل', 'اسم المشترك']);
    final phoneColumn =
        findColumn(['الهاتف', 'رقم جوال العميل', 'رقم الهاتف', 'الجوال']);
    final locationColumn = findColumn(
        ['الموقع / القطاع', 'مكان التركيب', 'موقع التركيب', 'الموقع']);
    final modelColumn = findColumn([
      'نوع / موديل الجهاز',
      'نوع الجهاز',
      'الموديل',
      'موديل الجهاز',
      'model'
    ]);
    final statusColumn = findColumn(['حالة الجهاز', 'الحالة']);
    final installDateColumn = findColumn(
        ['تاريخ التسجيل', 'تاريخ التركيب', 'تاريخ التثبيت', 'تاريخ التنصيب']);
    final notesColumn = findColumn(['الملاحظات', 'ملاحظة', 'ملاحظات أخرى']);
    // Missing columns are tolerated (rows import with empty fields and are
    // completed later), but a file with no recognised column at all is not
    // a devices workbook.
    if (customerColumn == null &&
        locationColumn == null &&
        modelColumn == null &&
        ipColumn == null &&
        macColumn == null) {
      throw const FormatException('عناوين الأعمدة لا تطابق نموذج الأجهزة');
    }

    String valueAt(List<dynamic> row, int? column) {
      if (column == null || column >= row.length) return '';
      return _cellText(row[column]?.value).trim();
    }

    final result = <DeviceImportRow>[];
    var rowNumber = 1;
    for (final row in rows.skip(1)) {
      rowNumber++;
      if (row.every((cell) => _cellText(cell?.value).trim().isEmpty)) continue;
      final errors = <String>[];
      final warnings = <String>[];
      final customer = valueAt(row, customerColumn);
      final location = valueAt(row, locationColumn);
      final model = valueAt(row, modelColumn);
      final rawIp = valueAt(row, ipColumn);
      final rawMac = valueAt(row, macColumn);
      // Incomplete rows import with empty fields (completed later from the
      // edit screen); only a malformed non-empty value is an error.
      final ip = v.normalizeIp(rawIp);
      if (ip == null) errors.add('عنوان IP غير صالح: $rawIp');
      final mac = v.normalizeMac(rawMac);
      if (mac == null) errors.add('عنوان MAC غير صالح: $rawMac');
      final vlan = valueAt(row, vlanColumn);
      if (v.validateVlan(vlan) != null) errors.add('رقم VLAN غير صالح: $vlan');
      var installDate = DateTime.now().toIso8601String().substring(0, 10);
      final rawDate = valueAt(row, installDateColumn);
      if (rawDate.isNotEmpty) {
        final parsed = _parseDate(rawDate);
        if (parsed == null) {
          warnings.add('تاريخ غير مفهوم "$rawDate"، استُخدم تاريخ اليوم');
        } else {
          installDate = parsed;
        }
      }
      result.add(DeviceImportRow(
        rowNumber: rowNumber,
        errors: errors,
        warnings: warnings,
        values: {
          'customerName': customer,
          'phone': valueAt(row, phoneColumn),
          'location': location,
          'model': model,
          'ipAddress': ip ?? rawIp,
          'macAddress': mac ?? rawMac,
          'vlanId': vlan,
          'broadcastLabel': valueAt(row, broadcastColumn),
          'statusLabel': valueAt(row, statusColumn),
          'installDate': installDate,
          'notes': valueAt(row, notesColumn),
        },
      ));
    }
    return result;
  }

  /// Writes the valid rows as devices of [kind] — the kind of the screen the
  /// import was started from, so broadcast imports land in «أجهزة البث» and
  /// home imports land in «الأجهزة المنزلية». Duplicates are detected by
  /// IP/MAC inside the network: [mode] decides whether they are skipped or
  /// updated. The client is found by phone (or created), and the location
  /// text is matched to a point by name when possible.
  Future<ImportSummary> importRows(
    int networkId,
    List<DeviceImportRow> rows, {
    required DeviceKind kind,
    ImportDuplicateMode mode = ImportDuplicateMode.skip,
  }) async {
    // The phone cache is per-import: stale ids from a previous import (or a
    // different database) must never be reused.
    _clientCache.clear();
    var inserted = 0, updated = 0, skipped = 0;
    final points = await DistributionService.instance.points(networkId);
    final pointByName = <String, int>{
      for (final p in points) _normalize(p.point.name): p.point.id!,
      for (final p in points) _normalize(p.point.pointNumber): p.point.id!,
    };

    for (final row in rows) {
      if (!row.isValid) {
        skipped++;
        continue;
      }
      final values = row.values;
      final ip = values['ipAddress'] ?? '';
      final mac = values['macAddress'] ?? '';
      final existing = await _findDuplicate(networkId, ip, mac);
      if (existing != null && mode == ImportDuplicateMode.skip) {
        skipped++;
        continue;
      }
      // Broadcast devices never belong to a client; only home imports
      // resolve (or create) the customer.
      int? clientId;
      if (kind == DeviceKind.home) {
        final customerName = values['customerName'] ?? '';
        final phone = v.normalizePhone(values['phone'] ?? '');
        // Clients created earlier in this same import, keyed by phone, so
        // several rows for one customer do not create duplicates.
        final cacheKey = '$networkId|$phone';
        final cached = _clientCache[cacheKey];
        if (cached != null) {
          clientId = cached;
        } else if (phone.isNotEmpty) {
          final found =
              await ClientService.instance.findByPhone(networkId, phone);
          if (found != null) {
            clientId = found.id;
            _clientCache[cacheKey] = found.id!;
          } else if (v.validatePhone(phone, required: false) == null) {
            clientId = await ClientService.instance.create(Client(
              uuid: newUuid(),
              networkId: networkId,
              fullName: customerName.isEmpty ? 'عميل $phone' : customerName,
              phone: phone,
            ));
            _clientCache[cacheKey] = clientId;
          }
        }
        // A row without a usable phone still needs its client. The interactive
        // form requires a phone, so the import inserts the client directly
        // with an empty phone (no blind-index hash, nothing to collide). The
        // same applies when the typed phone was invalid.
        clientId ??= await _createPhoneLessClient(networkId, customerName);
      }
      final pointId = pointByName[_normalize(values['location'] ?? '')];
      final status = _parseStatus(values['statusLabel'] ?? '');
      final broadcast = _normalize(values['broadcastLabel'] ?? '') ==
              _normalize('شوارع')
          ? BroadcastType.streets
          : BroadcastType.home;
      final model = values['model'] ?? '';

      if (existing != null) {
        await DeviceService.instance.save(Device(
          id: existing.id,
          uuid: existing.uuid,
          networkId: networkId,
          kind: kind,
          clientId: kind == DeviceKind.home ? clientId : null,
          pointId: pointId,
          name: existing.name,
          manufacturer: existing.manufacturer,
          deviceType: existing.deviceType,
          model: model.isEmpty ? existing.model : model,
          macAddress: mac.isEmpty ? existing.macAddress : mac,
          ipAddress: ip.isEmpty ? existing.ipAddress : ip,
          vlanId: values['vlanId'] ?? '',
          broadcastType: broadcast,
          location: values['location'] ?? '',
          installDate: values['installDate'] ?? '',
          status: status,
          notes: values['notes'] ?? '',
        ));
        updated++;
      } else {
        await DeviceService.instance.save(Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: kind,
          clientId: clientId,
          pointId: pointId,
          model: model,
          macAddress: mac,
          ipAddress: ip,
          vlanId: values['vlanId'] ?? '',
          broadcastType: broadcast,
          location: values['location'] ?? '',
          installDate: values['installDate'] ?? '',
          status: status,
          notes: values['notes'] ?? '',
        ));
        inserted++;
      }
    }
    return ImportSummary(inserted: inserted, updated: updated, skipped: skipped);
  }

  /// Clients created during the current import (network|phone -> id).
  final Map<String, int> _clientCache = {};

  Future<int> _createPhoneLessClient(int networkId, String customerName) async {
    final name = customerName.isEmpty ? 'عميل بدون هاتف' : customerName;
    final db = await MakariDb.instance.database;
    final id = await db.transaction((txn) async {
      final id = await txn.insert('clients', {
        'uuid': newUuid(),
        'networkId': networkId,
        'fullName': name.trim(),
        'phone': '',
        'phoneHash': '',
        'altPhone': '',
        'connectionType': ConnectionType.wireless.db,
        'notes': 'أُنشئ من استيراد Excel دون هاتف',
        'updatedAt': nowIso(),
      });
      await Audit.log(txn,
          networkId: networkId,
          action: 'create',
          entity: 'client',
          entityId: id,
          summary: 'إضافة العميل $name (من استيراد Excel)');
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<Device?> _findDuplicate(int networkId, String ip, String mac) async {
    final all = await DeviceService.instance
        .list(networkId, const DeviceFilter());
    for (final row in all) {
      if (ip.isNotEmpty && row.device.ipAddress == ip) return row.device;
      if (mac.isNotEmpty && row.device.macAddress == mac) return row.device;
    }
    return null;
  }

  static String _cellText(dynamic value) {
    if (value == null) return '';
    if (value is xl.TextCellValue) return value.value.text ?? value.toString();
    if (value is xl.DateCellValue) {
      final date = value.asDateTimeLocal();
      return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
    if (value is xl.IntCellValue) return '${value.value}';
    if (value is xl.DoubleCellValue) return '${value.value}';
    return value.toString();
  }

  static String _normalize(String value) {
    final normalized = value
        .trim()
        .toLowerCase()
        .replaceAll('ـ', '')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
    return normalized.replaceAll(RegExp(r'[^a-z0-9\u0621-\u064A]'), '');
  }

  static String? _parseDate(String raw) {
    final cleaned = v.westernDigits(raw).trim();
    final match = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$')
        .firstMatch(cleaned);
    if (match != null) {
      final y = int.parse(match.group(1)!);
      final m = int.parse(match.group(2)!);
      final d = int.parse(match.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      }
      return null;
    }
    final parsed = DateTime.tryParse(cleaned);
    if (parsed == null) return null;
    return '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  }

  static DeviceStatus _parseStatus(String value) {
    final normalized = _normalize(value);
    for (final status in DeviceStatus.values) {
      if (normalized == _normalize(status.name) ||
          normalized == _normalize(status.label)) {
        return status;
      }
    }
    if ({'موقف', 'متوقف', 'واقف', 'stop', 'stopped'}.contains(normalized)) {
      return DeviceStatus.stopped;
    }
    if ({'نشط', 'شغال', 'فعال', 'active', 'working'}.contains(normalized)) {
      return DeviceStatus.active;
    }
    if ({'تالف', 'معطل', 'damaged', 'broken'}.contains(normalized)) {
      return DeviceStatus.damaged;
    }
    if ({'متابعه', 'محتاجمتابعه', 'followup'}.contains(normalized)) {
      return DeviceStatus.followUp;
    }
    return DeviceStatus.monitoring;
  }
}
