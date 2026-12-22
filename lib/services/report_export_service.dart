import 'dart:io';

import 'package:excel_plus/excel_plus.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/device_model.dart';
import '../models/material_usage_model.dart';
import '../models/purchase_model.dart';
import '../utils/helpers.dart';
import 'temp_files.dart';
import 'points_report_service.dart';

class ReportExportService {
  static final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');
  static String _safeName(String value) =>
      value.replaceAll(RegExp(r'[^\w\-]+'), '_');

  static bool isInRange(String value, DateTime from, DateTime to) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return false;
    final date = DateTime(parsed.year, parsed.month, parsed.day);
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    return !date.isBefore(start) && !date.isAfter(end);
  }

  static Future<void> exportExcel({
    required String networkName,
    required DateTime from,
    required DateTime to,
    required List<Device> devices,
    required List<Purchase> purchases,
    required List<MaterialUsage> usages,
    required Map<int, double> remaining,
    List<Purchase>? allInventoryPurchases,
  }) async {
    final stockPurchases = allInventoryPurchases ?? purchases;
    final workbook = Excel.createExcel();
    final defaultSheet = workbook.getDefaultSheet() ?? 'Sheet1';
    workbook.rename(defaultSheet, 'الملخص');
    final summary = workbook['الملخص'];
    summary
        .appendRow([TextCellValue('تقرير الشبكة'), TextCellValue(networkName)]);
    summary.appendRow([
      TextCellValue('الفترة'),
      TextCellValue('${formatDate(from)} — ${formatDate(to)}')
    ]);
    summary.appendRow(
        [TextCellValue('إجمالي الأجهزة'), IntCellValue(devices.length)]);
    summary.appendRow([
      TextCellValue('الأجهزة المتوقفة أو للمتابعة'),
      IntCellValue(devices
          .where((d) =>
              d.status == DeviceStatus.stopped ||
              d.status == DeviceStatus.followUp ||
              d.status == DeviceStatus.monitoring)
          .length)
    ]);
    summary.appendRow(
        [TextCellValue('عدد المشتريات'), IntCellValue(purchases.length)]);
    summary.appendRow([
      TextCellValue('قيمة المشتريات'),
      TextCellValue(PointsReportService.formatTotals(
          PointsReportService.totalsByCurrency(purchases)))
    ]);

    final deviceSheet = workbook['الأجهزة للمتابعة'];
    deviceSheet.appendRow([
      'IP',
      'MAC',
      'العميل',
      'الهاتف',
      'الموقع',
      'الموديل',
      'الحالة',
      'ملاحظات'
    ].map(TextCellValue.new).toList());
    for (final device in devices.where((d) =>
        d.status == DeviceStatus.stopped ||
        d.status == DeviceStatus.followUp ||
        d.status == DeviceStatus.monitoring)) {
      deviceSheet.appendRow([
        device.ipAddress,
        device.macAddress,
        device.customerName,
        device.phone,
        device.location,
        device.model,
        statusText(device.status),
        device.notes
      ].map(TextCellValue.new).toList());
    }

    final purchaseSheet = workbook['المشتريات'];
    purchaseSheet.appendRow([
      'التاريخ',
      'الصنف',
      'النوع',
      'الموديل',
      'الكمية/الأمتار',
      'سعر الوحدة/المتر',
      'الإجمالي',
      'الفاتورة',
      'ملاحظات'
    ].map(TextCellValue.new).toList());
    for (final purchase in purchases) {
      final quantity = purchase.category == PurchaseCategory.cable
          ? purchase.lengthMeters
          : purchase.quantity;
      final price = purchase.category == PurchaseCategory.cable
          ? purchase.meterPrice
          : purchase.unitPrice;
      purchaseSheet.appendRow([
        purchase.purchaseDate,
        purchase.category.label,
        purchase.type,
        purchase.model,
        quantity,
        price,
        '${purchase.total.toStringAsFixed(2)} ${purchase.currency}',
        purchase.invoiceNumber,
        purchase.notes
      ].map(TextCellValue.new).toList());
    }

    final usageSheet = workbook['المواد المصروفة'];
    usageSheet.appendRow([
      'التاريخ والوقت',
      'الصنف',
      'النوع/المقاس',
      'المستخدم',
      'الموقع',
      'الملاحظات'
    ].map(TextCellValue.new).toList());
    for (final usage in usages) {
      final purchase =
          stockPurchases.where((p) => p.id == usage.purchaseId).firstOrNull;
      usageSheet.appendRow([
        usage.usedAt,
        purchase?.category.label ?? '',
        purchase?.type.isNotEmpty == true
            ? purchase!.type
            : (purchase?.boxSize ?? purchase?.cableType ?? ''),
        usage.quantityUsed,
        usage.location,
        usage.notes
      ].map(TextCellValue.new).toList());
    }

    final stockSheet = workbook['الرصيد الحالي'];
    stockSheet.appendRow([
      'الصنف',
      'التفاصيل',
      'المتبقي',
      'وحدة القياس',
      'حد التنبيه'
    ].map(TextCellValue.new).toList());
    for (final purchase in stockPurchases) {
      stockSheet.appendRow([
        purchase.category.label,
        [purchase.type, purchase.model, purchase.cableType, purchase.boxSize]
            .where((s) => s.isNotEmpty)
            .join(' - '),
        (remaining[purchase.id] ?? 0).toString(),
        purchase.category == PurchaseCategory.cable
            ? 'متر'
            : (purchase.category == PurchaseCategory.box ? 'صندوق' : 'وحدة'),
        purchase.minimumQuantity
      ].map(TextCellValue.new).toList());
    }

    final bytes = workbook.encode();
    if (bytes == null) throw StateError('تعذر إنشاء ملف Excel للتقرير.');
    final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}makari_report_${_safeName(networkName)}_${formatDate(from)}.xlsx');
    await file.writeAsBytes(bytes, flush: true);
    TempFiles.scheduleDelete(file);
    await SharePlus.instance.share(ShareParams(
        title: 'تقرير شبكة $networkName',
        subject: 'تقرير الفترة ${formatDate(from)} إلى ${formatDate(to)}',
        files: [
          XFile(file.path,
              mimeType:
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
        ]));
  }

  static Future<Uint8List> createPdfBytes({
    required String networkName,
    required DateTime from,
    required DateTime to,
    required List<Device> devices,
    required List<Purchase> purchases,
    required List<MaterialUsage> usages,
    required Map<int, double> remaining,
    List<Purchase>? allInventoryPurchases,
  }) async {
    final stockPurchases = allInventoryPurchases ?? purchases;
    final font = pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'));
    final fallback =
        pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final doc = pw.Document(
        theme: pw.ThemeData.withFont(
            base: font, bold: font, fontFallback: [fallback]));
    final actionable = devices
        .where((d) =>
            d.status == DeviceStatus.stopped ||
            d.status == DeviceStatus.followUp ||
            d.status == DeviceStatus.monitoring)
        .toList();
    pw.Widget text(String value, {bool bold = false, double size = 8}) {
      final direction =
          _arabic.hasMatch(value) ? pw.TextDirection.rtl : pw.TextDirection.ltr;
      return pw.Text(value.isEmpty ? '-' : value,
          textDirection: direction,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(
              font: font,
              fontSize: size,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal));
    }

    pw.Widget table(List<String> headers, List<List<String>> rows) =>
        pw.TableHelper.fromTextArray(
          data: rows,
          headers: headers,
          headerStyle: pw.TextStyle(
              font: font,
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white),
          cellStyle: pw.TextStyle(font: font, fontSize: 7),
          headerDecoration:
              const pw.BoxDecoration(color: PdfColors.blueGrey800),
          cellAlignment: pw.Alignment.centerRight,
          cellPadding: const pw.EdgeInsets.all(4),
          border: pw.TableBorder.all(color: PdfColors.blueGrey300, width: .4),
          headerDirection: pw.TextDirection.rtl,
          tableDirection: pw.TextDirection.rtl,
        );
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  text('تقرير شبكة $networkName', bold: true, size: 18),
                  text('الفترة: ${formatDate(from)} — ${formatDate(to)}'),
                  text(
                      'إجمالي الأجهزة: ${devices.length} | أجهزة تحتاج متابعة: ${actionable.length} | المشتريات: ${purchases.length} | قيمة المشتريات: ${PointsReportService.formatTotals(PointsReportService.totalsByCurrency(purchases))}'),
                  pw.SizedBox(height: 12),
                  text('الأجهزة المتوقفة أو التي تحتاج متابعة',
                      bold: true, size: 12),
                  table(
                      [
                        'IP',
                        'MAC',
                        'العميل',
                        'الموقع',
                        'الموديل',
                        'الحالة',
                        'ملاحظات'
                      ],
                      actionable
                          .map((d) => [
                                d.ipAddress,
                                d.macAddress,
                                d.customerName,
                                d.location,
                                d.model,
                                statusText(d.status),
                                d.notes
                              ])
                          .toList()),
                  pw.SizedBox(height: 12),
                  text('المشتريات خلال الفترة', bold: true, size: 12),
                  table(
                      [
                        'التاريخ',
                        'الصنف',
                        'النوع/الموديل',
                        'الكمية',
                        'السعر',
                        'الإجمالي',
                        'رقم الفاتورة'
                      ],
                      purchases
                          .map((p) => [
                                p.purchaseDate,
                                p.category.label,
                                '${p.type} ${p.model}'.trim(),
                                p.category == PurchaseCategory.cable
                                    ? p.lengthMeters
                                    : p.quantity,
                                p.category == PurchaseCategory.cable
                                    ? p.meterPrice
                                    : p.unitPrice,
                                '${p.total.toStringAsFixed(2)} ${p.currency}',
                                p.invoiceNumber
                              ])
                          .toList()),
                  pw.SizedBox(height: 12),
                  text('المخزون المتبقي وسجل الاستخدام', bold: true, size: 12),
                  table(
                      ['الصنف', 'التفاصيل', 'الرصيد الحالي', 'حد التنبيه'],
                      stockPurchases
                          .map((p) => [
                                p.category.label,
                                '${p.type} ${p.model} ${p.cableType} ${p.boxSize}'
                                    .trim(),
                                (remaining[p.id] ?? 0).toString(),
                                p.minimumQuantity
                              ])
                          .toList()),
                  pw.SizedBox(height: 6),
                  table(
                      [
                        'التاريخ',
                        'الصنف',
                        'الكمية المستخدمة',
                        'الموقع',
                        'ملاحظات'
                      ],
                      usages.map((u) {
                        final p = stockPurchases
                            .where((p) => p.id == u.purchaseId)
                            .firstOrNull;
                        return [
                          u.usedAt,
                          p?.category.label ?? '',
                          u.quantityUsed,
                          u.location,
                          u.notes
                        ];
                      }).toList()),
                ])),
      ],
    ));
    return doc.save();
  }

  static Future<void> exportPdf({
    required String networkName,
    required DateTime from,
    required DateTime to,
    required List<Device> devices,
    required List<Purchase> purchases,
    required List<MaterialUsage> usages,
    required Map<int, double> remaining,
    List<Purchase>? allInventoryPurchases,
  }) async {
    final bytes = await createPdfBytes(
        networkName: networkName,
        from: from,
        to: to,
        devices: devices,
        purchases: purchases,
        usages: usages,
        remaining: remaining,
        allInventoryPurchases: allInventoryPurchases);
    await Printing.sharePdf(
        bytes: bytes,
        filename:
            'makari_report_${_safeName(networkName)}_${formatDate(from)}.pdf');
  }
}
