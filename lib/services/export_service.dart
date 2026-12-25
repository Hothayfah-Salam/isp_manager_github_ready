import 'dart:convert';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart' as xl;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'report_service.dart';

class ExportService {
  ExportService._();
  static final instance = ExportService._();

  Uint8List toCsv(ReportTable table) {
    String cell(String v) {
      final safe = v.replaceAll('"', '""');
      return '"$safe"';
    }

    final buffer = StringBuffer('\uFEFF');
    buffer.writeln([table.title, table.subtitle].map(cell).join(','));
    buffer.writeln(table.columns.map(cell).join(','));
    for (final row in table.rows) {
      buffer.writeln(row.map(cell).join(','));
    }
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  Uint8List toXlsx(List<ReportTable> tables) {
    final excel = xl.Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    for (var t = 0; t < tables.length; t++) {
      final table = tables[t];
      final name = _sheetName(t == 0 ? table.title : table.title);
      final sheet = t == 0 ? excel[defaultSheet] : excel[name];
      if (t == 0 && name != defaultSheet) {
        excel.rename(defaultSheet, name);
      }
      sheet.appendRow([xl.TextCellValue(table.title)]);
      sheet.appendRow([xl.TextCellValue(table.subtitle)]);
      sheet.appendRow(table.columns.map((c) => xl.TextCellValue(c)).toList());
      for (final row in table.rows) {
        sheet.appendRow(row.map((c) => xl.TextCellValue(c)).toList());
      }
      sheet.setColumnWidth(0, 24);
      sheet.setColumnWidth(1, 22);
      sheet.setColumnWidth(2, 22);
    }
    final bytes = excel.save();
    return Uint8List.fromList(bytes ?? const []);
  }

  String _sheetName(String title) {
    var name = title.replaceAll(RegExp(r'[\[\]\*\?/\\:]'), ' ').trim();
    if (name.isEmpty) name = 'تقرير';
    return name.length > 31 ? name.substring(0, 31) : name;
  }

  Future<Uint8List> toPdf(List<ReportTable> tables, {String networkName = ''}) async {
    final arabic = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'));
    final fallback = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: arabic, bold: arabic, fontFallback: [fallback]),
    );
    final now = DateTime.now();
    for (final table in tables) {
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        header: (context) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('مكاري سوفت لإدارة الشبكات — ${table.title}',
                style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            if (networkName.isNotEmpty) pw.Text(networkName, style: const pw.TextStyle(fontSize: 12)),
            pw.Text(table.subtitle, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
            pw.SizedBox(height: 8),
          ]),
        ),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Text(
              '${now.year}/${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')} — '
              'صفحة ${context.pageNumber} من ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
            ),
          ),
        ),
        build: (context) => [
          if (table.rows.isEmpty)
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Text('لا توجد بيانات لهذا التقرير.'),
            )
          else
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.TableHelper.fromTextArray(
                headers: table.columns,
                data: table.rows,
                border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
                headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey100),
                cellStyle: const pw.TextStyle(fontSize: 8),
                cellPadding: const pw.EdgeInsets.all(3),
                cellAlignment: pw.Alignment.centerRight,
              ),
            ),
        ],
      ));
    }
    return doc.save();
  }
}
