import 'dart:io';

import 'package:excel_plus/excel_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../models/purchase_model.dart';
import 'temp_files.dart';

class PurchaseExcelService {
  static const headers = <String>[
    'الصنف',
    'رقم الفاتورة',
    'تاريخ الشراء',
    'نوع الجهاز / النوع',
    'الموديل',
    'نوع السلك',
    'كمية المتر',
    'سعر المتر',
    'فئة السويتش',
    'المقاس',
    'الكمية',
    'السعر للوحدة',
    'الإجمالي',
    'ملاحظات أخرى',
    'حالة السجل',
  ];

  static List<int> createBytes(List<Purchase> purchases) {
    final workbook = Excel.createExcel();
    final name = workbook.getDefaultSheet() ?? 'Sheet1';
    workbook.rename(name, 'المشتريات');
    final sheet = workbook['المشتريات'];
    sheet.appendRow(headers.map(TextCellValue.new).toList());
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
    for (final item in purchases) {
      sheet.appendRow([
        _text(item.category.label),
        _text(item.invoiceNumber),
        _text(item.purchaseDate),
        _text(item.type),
        _text(item.model),
        _text(item.cableType),
        _text(item.lengthMeters),
        _text(item.meterPrice),
        _text(item.switchSpeed),
        _text(item.boxSize),
        _text(item.quantity),
        _text(item.unitPrice),
        _text('${item.total.toStringAsFixed(2)} ${item.currency}'.trim()),
        _text(item.notes),
        _text(item.isDemo ? 'تجريبي' : 'حقيقي'),
      ]);
    }
    final bytes = workbook.encode();
    if (bytes == null) throw StateError('تعذر إنشاء ملف Excel');
    return bytes;
  }

  static TextCellValue _text(String value) => TextCellValue(value);

  static Future<void> export(List<Purchase> purchases) async {
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}makari_purchases_$stamp.xlsx',
    );
    await file.writeAsBytes(createBytes(purchases), flush: true);
    TempFiles.scheduleDelete(file);
    await SharePlus.instance.share(ShareParams(
      title: 'تصدير المشتريات إلى Excel',
      subject: 'سجل المشتريات',
      files: [
        XFile(file.path,
            mimeType:
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      ],
    ));
  }
}
