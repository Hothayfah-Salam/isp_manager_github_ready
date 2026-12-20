import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';

import '../models/device_model.dart';
import '../models/import_models.dart';
import '../utils/helpers.dart';
import '../utils/validators.dart';

/// One spreadsheet row after validation, kept so the user can review why a
/// row was rejected before anything is written.
class ImportRow {
  final int rowNumber;
  final Device? device;
  final List<String> errors;
  final List<String> warnings;
  final bool statusGiven;
  final bool broadcastGiven;
  const ImportRow({
    required this.rowNumber,
    this.device,
    this.errors = const [],
    this.warnings = const [],
    this.statusGiven = false,
    this.broadcastGiven = false,
  });
  bool get isValid => errors.isEmpty && device != null;
  ImportCandidate? get candidate => isValid
      ? ImportCandidate(device!,
          statusGiven: statusGiven, broadcastGiven: broadcastGiven)
      : null;
}

class DeviceImportResult {
  final List<ImportRow> rows;
  const DeviceImportResult(this.rows);

  List<Device> get devices =>
      [for (final r in rows) if (r.isValid) r.device!];
  List<ImportCandidate> get candidates =>
      [for (final r in rows) if (r.candidate != null) r.candidate!];
  List<ImportRow> get rejected => [for (final r in rows) if (!r.isValid) r];
  int get skippedRows => rejected.length;
}

class DeviceExcelService {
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

  static Uint8List createBytes(List<Device> devices) {
    final workbook = Excel.createExcel();
    final defaultSheet = workbook.getDefaultSheet() ?? 'Sheet1';
    workbook.rename(defaultSheet, 'الأجهزة');
    final sheet = workbook['الأجهزة'];
    sheet.appendRow(headers.map((value) => TextCellValue(value)).toList());
    final headerStyle = CellStyle(
      bold: true,
      backgroundColorHex: ExcelColor.fromHexString('FF164E63'),
      fontColorHex: ExcelColor.fromHexString('FFFFFFFF'),
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
    );
    for (var column = 0; column < headers.length; column++) {
      sheet.updateCell(
        CellIndex.indexByColumnRow(columnIndex: column, rowIndex: 0),
        TextCellValue(headers[column]),
        cellStyle: headerStyle,
      );
    }
    for (final device in devices) {
      sheet.appendRow([
        _text(device.ipAddress),
        _text(device.macAddress),
        _text(device.broadcastType.label),
        _text(device.vlanId),
        _text(device.customerName),
        _text(device.phone),
        _text(device.location),
        _text(device.model),
        _text(statusText(device.status)),
        _text(device.installDate),
        _text(device.notes),
      ]);
    }
    final bytes = workbook.encode();
    if (bytes == null) throw StateError('تعذر إنشاء ملف Excel');
    return Uint8List.fromList(bytes);
  }

  static TextCellValue _text(String value) => TextCellValue(value);

  static DeviceImportResult readBytes(List<int> bytes) {
    final workbook = Excel.decodeBytes(bytes);
    if (workbook.tables.isEmpty) {
      throw const FormatException('لا يحتوي الملف على ورقة بيانات');
    }
    final rows = workbook.tables.values.first.rows;
    if (rows.isEmpty) {
      throw const FormatException('ورقة Excel فارغة');
    }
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

    final ipColumn = findColumn([
      'عنوان IP الجهاز',
      'عنوان IP',
      'عنوان الـ IP',
      'عنوان الاي بي',
      'IP Address',
      'IP',
    ]);
    final macColumn = findColumn([
      'عنوان MAC',
      'ماك الجهاز MAC',
      'MAC الجهاز',
      'MAC Address',
      'MAC',
    ]);
    final broadcastColumn = findColumn(['نوع البث', 'نوع بث']);
    final vlanColumn = findColumn(['VLAN', 'رقم VLAN', 'رقم الفيلان']);
    final customerColumn = findColumn(['اسم العميل', 'العميل', 'اسم المشترك']);
    final phoneColumn = findColumn([
      'الهاتف',
      'رقم جوال العميل',
      'رقم الهاتف',
      'الجوال',
    ]);
    final locationColumn = findColumn([
      'الموقع / القطاع',
      'مكان التركيب',
      'موقع التركيب',
      'الموقع',
    ]);
    final modelColumn = findColumn([
      'نوع / موديل الجهاز',
      'نوع الجهاز',
      'الموديل',
      'موديل الجهاز',
      'model',
    ]);
    final deviceNameColumn = findColumn(['اسم الجهاز', 'اسم المودم']);
    final statusColumn = findColumn(['حالة الجهاز', 'الحالة']);
    final installDateColumn = findColumn([
      'تاريخ التسجيل',
      'تاريخ التركيب',
      'تاريخ التثبيت',
      'تاريخ التنصيب',
    ]);
    final notesColumn = findColumn(['الملاحظات', 'ملاحظة', 'ملاحظات أخرى']);
    if (customerColumn == null ||
        locationColumn == null ||
        modelColumn == null) {
      throw const FormatException('عناوين الأعمدة لا تطابق نموذج الأجهزة');
    }

    String valueAt(List<dynamic> row, int? column) {
      if (column == null || column >= row.length) return '';
      return _cellText(row[column]?.value).trim();
    }

    final result = <ImportRow>[];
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
      if (customer.isEmpty) errors.add('اسم العميل مطلوب');
      if (location.isEmpty) errors.add('الموقع / القطاع مطلوب');
      if (model.isEmpty) errors.add('نوع / موديل الجهاز مطلوب');
      final ipAddress = normalizeIp(rawIp);
      if (ipAddress == null) errors.add('عنوان IP غير صالح: $rawIp');
      final macAddress = normalizeMac(rawMac);
      if (macAddress == null) errors.add('عنوان MAC غير صالح: $rawMac');
      final rawDate = valueAt(row, installDateColumn);
      var installDate = formatDate(DateTime.now());
      if (rawDate.isNotEmpty) {
        final parsed = normalizeDate(rawDate);
        if (parsed == null) {
          warnings.add('تاريخ غير مفهوم "$rawDate"، استُخدم تاريخ اليوم');
        } else {
          installDate = parsed;
        }
      }
      if (errors.isNotEmpty) {
        result.add(ImportRow(
            rowNumber: rowNumber, errors: errors, warnings: warnings));
        continue;
      }
      final statusLabel = valueAt(row, statusColumn);
      final broadcastLabel = valueAt(row, broadcastColumn);
      final broadcastType = _normalize(broadcastLabel) == _normalize('شوارع')
          ? BroadcastType.streets
          : BroadcastType.home;
      final notes = valueAt(row, notesColumn);
      final deviceName = valueAt(row, deviceNameColumn);
      final combinedNotes = deviceName.isEmpty
          ? notes
          : notes.isEmpty
              ? 'اسم الجهاز: $deviceName'
              : '$notes\nاسم الجهاز: $deviceName';
      result.add(ImportRow(
        rowNumber: rowNumber,
        warnings: warnings,
        statusGiven: statusLabel.isNotEmpty,
        broadcastGiven: broadcastLabel.isNotEmpty,
        device: Device(
          ipAddress: ipAddress!,
          macAddress: macAddress!,
          broadcastType: broadcastType,
          vlanId: valueAt(row, vlanColumn),
          customerName: customer,
          phone: valueAt(row, phoneColumn),
          location: location,
          model: model,
          installDate: installDate,
          status: _parseStatus(statusLabel),
          notes: combinedNotes,
        ),
      ));
    }
    return DeviceImportResult(result);
  }

  static String _cellText(CellValue? value) {
    if (value == null) return '';
    if (value is TextCellValue) return value.value.text ?? value.toString();
    if (value is DateCellValue) {
      final date = value.asDateTimeLocal();
      return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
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

  static DeviceStatus _parseStatus(String value) {
    final normalized = _normalize(value);
    for (final status in DeviceStatus.values) {
      if (normalized == _normalize(status.name) ||
          normalized == _normalize(statusText(status))) {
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
    if ({'مراقبه', 'تحتالمراقبه', 'monitoring'}.contains(normalized)) {
      return DeviceStatus.monitoring;
    }
    return DeviceStatus.monitoring;
  }
}
