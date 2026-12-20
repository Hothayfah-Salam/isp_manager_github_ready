import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/device_model.dart';
import '../models/distribution_models.dart';
import '../models/purchase_model.dart';
import '../utils/helpers.dart';
import 'distribution_service.dart';

class PointReportRow {
  final String number;
  final String name;
  final int customers;
  final int usedPorts;
  final int assignablePorts;
  final Map<String, double> costByCurrency;
  const PointReportRow({
    required this.number,
    required this.name,
    required this.customers,
    required this.usedPorts,
    required this.assignablePorts,
    required this.costByCurrency,
  });
}

class PointsReportData {
  final List<PointReportRow> rows;
  final List<PointMaterialLine> lines;
  final Map<int, String> pointNames;
  const PointsReportData(this.rows, this.lines, this.pointNames);
}

/// Per-point customers, port usage and the cost of materials taken from
/// purchases. Costs are always kept per currency, never added together.
class PointsReportService {
  PointsReportService._();

  static Map<String, double> totalsByCurrency(Iterable<Purchase> purchases) {
    final totals = <String, double>{};
    for (final p in purchases) {
      totals[p.currency] = (totals[p.currency] ?? 0) + p.total;
    }
    return totals;
  }

  static String formatTotals(Map<String, double> totals) {
    if (totals.isEmpty) return '0';
    return totals.entries
        .map((e) => '${e.value.toStringAsFixed(2)} ${currencyLabel(e.key)}')
        .join(' + ');
  }

  static Future<PointsReportData> collect(int networkId) async {
    final service = DistributionService.instance;
    final points = await service.getPoints(networkId);
    final occupancy = await service.getSwitchOccupancy(networkId);
    final customers = await service.customersPerPoint(networkId);
    final lines = await service.getPointMaterials(networkId: networkId);
    final rows = <PointReportRow>[];
    final names = <int, String>{};
    for (final point in points) {
      final id = point['id'] as int;
      names[id] = '${point['name']}';
      final mine = occupancy.where((o) => o.pointId == id);
      final cost = <String, double>{};
      for (final line in lines.where((l) => l.pointId == id)) {
        cost[line.currency] = (cost[line.currency] ?? 0) + line.cost;
      }
      rows.add(PointReportRow(
        number: '${point['pointNumber'] ?? ''}',
        name: '${point['name']}',
        customers: customers[id] ?? 0,
        usedPorts: mine.fold(0, (s, o) => s + o.used),
        assignablePorts: mine.fold(0, (s, o) => s + o.assignable),
        costByCurrency: cost,
      ));
    }
    return PointsReportData(rows, lines, names);
  }

  static final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');

  static Future<Uint8List> createPdfBytes({
    required String networkName,
    required DateTime from,
    required DateTime to,
    required List<Device> devices,
    required List<Purchase> purchasesInPeriod,
    required PointsReportData data,
  }) async {
    final font = pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'));
    final fallback =
        pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final doc = pw.Document(
        theme: pw.ThemeData.withFont(
            base: font, bold: font, fontFallback: [fallback]));
    pw.Widget text(String value, {bool bold = false, double size = 9}) =>
        pw.Text(value.isEmpty ? '-' : value,
            textDirection: _arabic.hasMatch(value)
                ? pw.TextDirection.rtl
                : pw.TextDirection.ltr,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
                font: font,
                fontSize: size,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal));
    pw.Widget table(List<String> headers, List<List<String>> rows) =>
        pw.TableHelper.fromTextArray(
          data: rows,
          headers: headers,
          headerStyle: pw.TextStyle(
              font: font,
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white),
          cellStyle: pw.TextStyle(font: font, fontSize: 8),
          headerDecoration:
              const pw.BoxDecoration(color: PdfColors.blueGrey800),
          cellAlignment: pw.Alignment.centerRight,
          cellPadding: const pw.EdgeInsets.all(4),
          border: pw.TableBorder.all(color: PdfColors.blueGrey300, width: .4),
          headerDirection: pw.TextDirection.rtl,
          tableDirection: pw.TextDirection.rtl,
        );

    final byStatus = {
      for (final s in DeviceStatus.values)
        s: devices.where((d) => d.status == s).length
    };
    final allCosts = <String, double>{};
    for (final row in data.rows) {
      row.costByCurrency.forEach(
          (c, v) => allCosts[c] = (allCosts[c] ?? 0) + v);
    }
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  text('تقرير نقاط البث — $networkName', bold: true, size: 18),
                  text('الفترة: ${formatDate(from)} — ${formatDate(to)}'),
                  pw.SizedBox(height: 8),
                  text(
                      'الأجهزة: ${devices.length} | ${[
                        for (final e in byStatus.entries)
                          '${statusText(e.key)}: ${e.value}'
                      ].join(' | ')}'),
                  text(
                      'مشتريات الفترة (${purchasesInPeriod.length}): ${formatTotals(totalsByCurrency(purchasesInPeriod))}'),
                  text(
                      'تكلفة المواد المركبة في النقاط: ${formatTotals(allCosts)}'),
                  pw.SizedBox(height: 12),
                  text('ملخص النقاط', bold: true, size: 12),
                  table(
                      ['النقطة', 'الرقم', 'العملاء', 'المنافذ', 'تكلفة المواد'],
                      [
                        for (final r in data.rows)
                          [
                            r.name,
                            r.number,
                            '${r.customers}',
                            '${r.usedPorts}/${r.assignablePorts}',
                            formatTotals(r.costByCurrency),
                          ]
                      ]),
                  pw.SizedBox(height: 12),
                  text('المواد المأخوذة من المشتريات حسب النقطة',
                      bold: true, size: 12),
                  table(
                      ['النقطة', 'المادة', 'الكمية', 'التكلفة'],
                      [
                        for (final l in data.lines)
                          [
                            data.pointNames[l.pointId] ?? '',
                            l.assetName,
                            '${l.quantity == l.quantity.roundToDouble() ? l.quantity.round() : l.quantity} ${l.unit}',
                            '${l.cost.toStringAsFixed(2)} ${currencyLabel(l.currency)}',
                          ]
                      ]),
                ])),
      ],
    ));
    return doc.save();
  }

  static Future<void> exportPdf({
    required int networkId,
    required String networkName,
    required DateTime from,
    required DateTime to,
    required List<Device> devices,
    required List<Purchase> purchasesInPeriod,
  }) async {
    final data = await collect(networkId);
    await Printing.sharePdf(
      bytes: await createPdfBytes(
          networkName: networkName,
          from: from,
          to: to,
          devices: devices,
          purchasesInPeriod: purchasesInPeriod,
          data: data),
      filename: 'makari_points_report_${formatDate(to)}.pdf',
    );
  }
}
