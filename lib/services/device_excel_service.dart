import 'dart:io';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';

import '../models/device_model.dart';
import '../utils/helpers.dart';

class DeviceImportResult {
  final List<Device> devices;
  final int skippedRows;

  const DeviceImportResult({required this.devices, required this.skippedRows});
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
      final header = _cellText(rows.first[i]?.value).trim();
      if (header.isNotEmpty) index[header] = i;
    }
    final ipColumn = index['عنوان IP الجهاز'];
    final macColumn = index['عنوان MAC'];
    final broadcastColumn = index['نوع البث'];
    final vlanColumn = index['VLAN'];
    final customerColumn = index['اسم العميل'];
    final phoneColumn = index['الهاتف'];
    final locationColumn = index['الموقع / القطاع'];
    final modelColumn = index['نوع / موديل الجهاز'];
    final statusColumn = index['حالة الجهاز'];
    final installDateColumn = index['تاريخ التسجيل'];
    final notesColumn = index['الملاحظات'];
    if (customerColumn == null ||
        locationColumn == null ||
        modelColumn == null) {
      throw const FormatException('عناوين الأعمدة لا تطابق نموذج الأجهزة');
    }

    String valueAt(List<dynamic> row, int? column) {
      if (column == null || column >= row.length) return '';
      return _cellText(row[column]?.value).trim();
    }

    final devices = <Device>[];
    var skipped = 0;
    for (final row in rows.skip(1)) {
      if (row.every((cell) => _cellText(cell?.value).trim().isEmpty)) continue;
      final customer = valueAt(row, customerColumn);
      final location = valueAt(row, locationColumn);
      final model = valueAt(row, modelColumn);
      final ipAddress = valueAt(row, ipColumn);
      final macAddress = valueAt(row, macColumn);
      final validMac = macAddress.isEmpty ||
          RegExp(r'^(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$')
              .hasMatch(macAddress);
      if (customer.isEmpty ||
          location.isEmpty ||
          model.isEmpty ||
          (ipAddress.isNotEmpty &&
              InternetAddress.tryParse(ipAddress) == null) ||
          !validMac) {
        skipped++;
        continue;
      }
      final statusLabel = valueAt(row, statusColumn);
      final status = DeviceStatus.values.firstWhere(
        (candidate) =>
            candidate.name == statusLabel ||
            statusText(candidate) == statusLabel,
        orElse: () => DeviceStatus.monitoring,
      );
      final broadcastLabel = valueAt(row, broadcastColumn);
      final broadcastType = broadcastLabel == 'شوارع'
          ? BroadcastType.streets
          : BroadcastType.home;
      devices.add(Device(
        ipAddress: ipAddress,
        macAddress: macAddress,
        broadcastType: broadcastType,
        vlanId: valueAt(row, vlanColumn),
        customerName: customer,
        phone: valueAt(row, phoneColumn),
        location: location,
        model: model,
        installDate: valueAt(row, installDateColumn).isEmpty
            ? formatDate(DateTime.now())
            : valueAt(row, installDateColumn),
        status: status,
        notes: valueAt(row, notesColumn),
      ));
    }
    return DeviceImportResult(devices: devices, skippedRows: skipped);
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
}
