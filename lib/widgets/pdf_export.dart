import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../services/export_service.dart';
import '../services/report_service.dart';
import '../utils/app_utils.dart';

/// Shares [tables] as a single Arabic PDF (the same renderer used by the
/// reports screen), so every section can export exactly what it shows.
Future<void> shareTablesAsPdf(
  BuildContext context,
  List<ReportTable> tables, {
  String networkName = '',
  String fileTitle = 'makari',
}) async {
  if (tables.isEmpty) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = await ExportService.instance.toPdf(
      tables,
      networkName: networkName,
    );
    final safeTitle = tables.first.title.replaceAll(
      RegExp(r'[\\/:*?"<>| ]'),
      '_',
    );
    final name =
        '${networkName.isEmpty ? fileTitle : networkName}_${safeTitle}_'
        '${formatDate(DateTime.now())}.pdf';
    await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: name);
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(friendlyError(error)),
        backgroundColor: AppColors.red,
      ),
    );
  }
}

/// AppBar PDF button that runs [loader] (honoring the screen's current
/// filters) and shares the resulting tables as PDF.
class PdfExportButton extends StatelessWidget {
  final Future<List<ReportTable>> Function() loader;
  final String networkName;
  final String tooltip;
  const PdfExportButton({
    super.key,
    required this.loader,
    this.networkName = '',
    this.tooltip = 'تصدير PDF',
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      icon: const Icon(Icons.picture_as_pdf_outlined),
      onPressed: () async {
        final tables = await loader();
        if (!context.mounted) return;
        await shareTablesAsPdf(context, tables, networkName: networkName);
      },
    );
  }
}
