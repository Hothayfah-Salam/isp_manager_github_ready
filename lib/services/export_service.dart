import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../models/device_model.dart';
import '../utils/helpers.dart';

class ExportService {
  static const headers=['عنوان IP الجهاز','VLAN','اسم العميل','الهاتف','الموقع / القطاع','نوع / موديل الجهاز','عنوان MAC','نوع البث','الحالة','تاريخ التسجيل','الملاحظات'];
  static String _timestamp(){final n=DateTime.now(); return '${formatDate(n)}_${n.hour}-${n.minute}-${n.second}';}
  static List<String> _fields(Device d)=>[d.ipAddress,d.vlanId,d.customerName,d.phone,d.location,d.model,d.macAddress,broadcastTypeText(d.broadcastType),statusText(d.status),d.installDate,d.notes];
  static String _csvCell(String v)=>'"${v.replaceAll('"','""')}"';
  static Uint8List createCsvBytes(List<Device> ds){final lines=[headers.map(_csvCell).join(','),for(final d in ds)_fields(d).map(_csvCell).join(',')];return Uint8List.fromList([0xEF,0xBB,0xBF,...utf8.encode('${lines.join('\r\n')}\r\n')]);}
  static Uint8List createExcelBytes(List<Device> ds){final book=Excel.createExcel(); final sheet=book['الأجهزة']; sheet.appendRow(headers.map((v)=>TextCellValue(v)).toList()); for(final d in ds) sheet.appendRow(_fields(d).map((v)=>TextCellValue(v)).toList()); return Uint8List.fromList(book.save()!);}
  static Future<void> exportExcel(List<Device> ds) async {final file=File('${Directory.systemTemp.path}${Platform.pathSeparator}makari_devices_${_timestamp()}.xlsx'); await file.writeAsBytes(createExcelBytes(ds),flush:true); await SharePlus.instance.share(ShareParams(title:'تصدير سجلات الأجهزة Excel',subject:'بيانات أجهزة العملاء',files:[XFile(file.path,mimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')]));}
  static Future<Uint8List> createPdfBytes(List<Device> ds) async {final font=pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf')); final fallback=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf')); final doc=pw.Document(theme:pw.ThemeData.withFont(base:font,bold:font,fontFallback:[fallback])); doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(c)=>[pw.Text('سجل أجهزة العملاء',textDirection:pw.TextDirection.rtl,style:pw.TextStyle(font:font,fontSize:18)),pw.SizedBox(height:10),pw.Table(border:pw.TableBorder.all(color:PdfColors.grey),children:[pw.TableRow(children:headers.map((h)=>pw.Padding(padding:const pw.EdgeInsets.all(3),child:pw.Text(h,style:pw.TextStyle(font:font,fontSize:6)))).toList()),for(final d in ds)pw.TableRow(children:_fields(d).map((v)=>pw.Padding(padding:const pw.EdgeInsets.all(3),child:pw.Text(v.isEmpty?'-':v,style:pw.TextStyle(font:font,fontSize:5.5)))).toList())]) ])); return doc.save();}
  static Future<void> exportCsv(List<Device> ds) async {final file=File('${Directory.systemTemp.path}${Platform.pathSeparator}makari_devices_${_timestamp()}.csv');await file.writeAsBytes(createCsvBytes(ds),flush:true);await SharePlus.instance.share(ShareParams(title:'تصدير سجلات الأجهزة',files:[XFile(file.path,mimeType:'text/csv')]));}
  static Future<void> exportPdf(List<Device> ds) async=>Printing.sharePdf(bytes:await createPdfBytes(ds),filename:'makari_devices_${_timestamp()}.pdf');
}
