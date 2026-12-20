import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/device_model.dart';
import 'device_excel_service.dart';
import '../utils/helpers.dart';
import 'temp_files.dart';
import '../utils/validators.dart';

class ExportService {
  static const headers = [
    'عنوان IP الجهاز',
    'عنوان MAC',
    'نوع البث',
    'VLAN',
    'اسم العميل',
    'الهاتف',
    'الموقع / القطاع',
    'نوع / موديل الجهاز',
    'حالة الجهاز',
    'الملاحظات',
  ];

  static String _timestamp() {
    final now = DateTime.now();
    final date = formatDate(now);
    final time =
        '${now.hour.toString().padLeft(2, '0')}-${now.minute.toString().padLeft(2, '0')}-${now.second.toString().padLeft(2, '0')}-${now.microsecond.toString().padLeft(6, '0')}';
    return '${date}_$time';
  }

  static List<String> _fields(Device device) => [
        device.ipAddress,
        device.macAddress,
        device.broadcastType.label,
        device.vlanId,
        device.customerName,
        device.phone,
        device.location,
        device.model,
        statusText(device.status),
        device.notes,
      ];

  static String _csvCell(String value) =>
      '"${sanitizeCsvCell(value).replaceAll('"', '""')}"';

  static final _arabicCharacters =
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');

  static Uint8List createCsvBytes(List<Device> devices) {
    final lines = <String>[
      headers.map(_csvCell).join(','),
      for (final device in devices) _fields(device).map(_csvCell).join(','),
    ];
    final body = '${lines.join('\r\n')}\r\n';
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(body)]);
  }

  static Uint8List createExcelBytes(List<Device> devices) =>
      DeviceExcelService.createBytes(devices);

  static Future<Uint8List> createPdfBytes(List<Device> devices) async {
    final fontData =
        await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf');
    final font = pw.Font.ttf(fontData);
    final fallbackData = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
    final fallbackFont = pw.Font.ttf(fallbackData);
    final document = pw.Document(
      theme: pw.ThemeData.withFont(
        base: font,
        bold: font,
        fontFallback: [fallbackFont],
      ),
    );
    final generatedAt = formatDateTime(DateTime.now());
    const widths = <int, pw.TableColumnWidth>{
      0: pw.FlexColumnWidth(1.0),
      1: pw.FlexColumnWidth(1.0),
      2: pw.FlexColumnWidth(0.8),
      3: pw.FlexColumnWidth(0.55),
      4: pw.FlexColumnWidth(1.1),
      5: pw.FlexColumnWidth(0.8),
      6: pw.FlexColumnWidth(1.0),
      7: pw.FlexColumnWidth(1.0),
      8: pw.FlexColumnWidth(0.9),
      9: pw.FlexColumnWidth(1.5),
    };

    pw.Widget cell(String text, {bool header = false}) {
      final value = text.isEmpty ? '-' : text;
      final direction = _arabicCharacters.hasMatch(value)
          ? pw.TextDirection.rtl
          : pw.TextDirection.ltr;
      return pw.Container(
        alignment: pw.Alignment.centerRight,
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        color: header ? PdfColors.blueGrey800 : null,
        child: pw.Text(
          value,
          textDirection: direction,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(
            font: font,
            fontSize: header ? 8 : 7.5,
            color: header ? PdfColors.white : PdfColors.blueGrey900,
          ),
        ),
      );
    }

    document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Container(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'سجل أجهزة العملاء',
            textDirection: pw.TextDirection.rtl,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
                font: font,
                fontSize: 18,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey900),
          ),
        ),
        pw.SizedBox(height: 5),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.end,
          children: [
            pw.Text(
              generatedAt,
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(font: font, fontSize: 9),
            ),
            pw.SizedBox(width: 4),
            pw.Text(
              'تاريخ ووقت التصدير:',
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(font: font, fontSize: 9),
            ),
          ],
        ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.end,
          children: [
            pw.Text(
              '${devices.length}',
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(font: font, fontSize: 9),
            ),
            pw.SizedBox(width: 4),
            pw.Text(
              'إجمالي الأجهزة:',
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(font: font, fontSize: 9),
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Table(
          columnWidths: widths,
          border: pw.TableBorder.all(color: PdfColors.blueGrey300, width: 0.5),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.TableRow(
              children:
                  headers.map((header) => cell(header, header: true)).toList(),
            ),
            for (final device in devices)
              pw.TableRow(children: _fields(device).map(cell).toList()),
          ],
        ),
      ],
    ));
    return document.save();
  }

  static Future<void> exportCsv(List<Device> devices) async {
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}makari_devices_${_timestamp()}.csv',
    );
    await file.writeAsBytes(createCsvBytes(devices), flush: true);
    TempFiles.scheduleDelete(file);
    await SharePlus.instance.share(ShareParams(
      title: 'تصدير سجلات الأجهزة',
      subject: 'بيانات أجهزة العملاء',
      files: [XFile(file.path, mimeType: 'text/csv')],
    ));
  }

  static Future<void> exportPdf(List<Device> devices) async {
    await Printing.sharePdf(
      bytes: await createPdfBytes(devices),
      filename: 'makari_devices_${_timestamp()}.pdf',
    );
  }

  static Future<void> exportExcel(List<Device> devices) async {
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}makari_devices_${_timestamp()}.xlsx',
    );
    await file.writeAsBytes(createExcelBytes(devices), flush: true);
    TempFiles.scheduleDelete(file);
    await SharePlus.instance.share(ShareParams(
      title: 'تصدير الأجهزة إلى Excel',
      subject: 'بيانات أجهزة العملاء',
      files: [
        XFile(file.path,
            mimeType:
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      ],
    ));
  }
}
