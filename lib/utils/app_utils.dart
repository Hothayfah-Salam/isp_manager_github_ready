import 'package:material_ui/material_ui.dart';

import '../models/entities.dart';

class AppColors {
  static const background = Color(0xFF020617);
  static const card = Color(0xFF0F172A);
  static const raised = Color(0xFF162033);
  static const border = Color(0xFF1E293B);
  static const blue = Color(0xFF3B82F6);
  static const cyan = Color(0xFF22D3EE);
  static const green = Color(0xFF22C55E);
  static const orange = Color(0xFFF97316);
  static const red = Color(0xFFEF4444);
  static const purple = Color(0xFFA78BFA);
  static const yellow = Color(0xFFFACC15);
  static const muted = Color(0xFF94A3B8);
}

ThemeData buildAppTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.blue,
        brightness: Brightness.dark,
      ).copyWith(
        primary: AppColors.blue,
        secondary: AppColors.cyan,
        surface: AppColors.card,
        error: AppColors.red,
      );

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    fontFamily: 'NotoNaskhArabic',
    visualDensity: VisualDensity.standard,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.card,
      border: border(AppColors.border),
      enabledBorder: border(AppColors.border),
      focusedBorder: border(AppColors.cyan, 1.6),
      errorBorder: border(AppColors.red),
      focusedErrorBorder: border(AppColors.red, 1.6),
    ),
    cardTheme: const CardThemeData(color: AppColors.card, elevation: 0),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.raised,
      side: const BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: AppColors.card),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.card,
    ),
    // Bottom navigation labels must stay on one line at a readable size.
    // The bar itself only ever shows four destinations (see
    // NetworkHomeScreen), so each label gets roughly a quarter of the
    // screen width and never needs to wrap.
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: AppColors.card,
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      iconTheme: WidgetStatePropertyAll(IconThemeData(size: 22)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
  );
}

InputDecoration fieldDecoration(
  String label, {
  IconData? icon,
  Widget? suffix,
  String? hint,
}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, color: AppColors.muted),
    suffixIcon: suffix,
  );
}

// ---------------------------------------------------------------------------
// Responsive layout
// ---------------------------------------------------------------------------

class Breakpoints {
  static const compact = 600.0;
  static const medium = 900.0;
  static const expanded = 1200.0;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < compact;
  static bool isMedium(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= compact && w < expanded;
  }

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= expanded;

  /// Columns for responsive grids of cards.
  static int columns(BuildContext context, {double tile = 200}) {
    final width = MediaQuery.sizeOf(context).width;
    final count = (width / tile).floor();
    return count.clamp(1, 4);
  }
}

// ---------------------------------------------------------------------------
// Dates, numbers, money
// ---------------------------------------------------------------------------

String _two(int number) => number.toString().padLeft(2, '0');

String formatDate(DateTime date) =>
    '${date.year}-${_two(date.month)}-${_two(date.day)}';

String formatDateTime(DateTime date) =>
    '${formatDate(date)}  ${_two(date.hour)}:${_two(date.minute)}';

DateTime? parseIso(String? value) =>
    value == null || value.isEmpty ? null : DateTime.tryParse(value);

String formatIsoDate(String? iso) {
  final date = parseIso(iso)?.toLocal();
  return date == null ? '' : formatDate(date);
}

String formatIsoDateTime(String? iso) {
  final date = parseIso(iso)?.toLocal();
  return date == null ? '' : formatDateTime(date);
}

String formatNumber(double value, {int? decimals}) {
  if (value.isNaN || value.isInfinite) return '0';
  final digits = decimals ?? (value == value.roundToDouble() ? 0 : 2);
  final fixed = value.abs().toStringAsFixed(digits);
  final parts = fixed.split('.');
  final whole = parts[0];
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buffer.write(',');
    buffer.write(whole[i]);
  }
  final sign = value < 0 ? '-' : '';
  final fraction = parts.length > 1 ? '.${parts[1]}' : '';
  return '$sign$buffer$fraction';
}

String formatMoney(double value, Currency currency, {bool withSymbol = true}) {
  final text = formatNumber(value, decimals: currency.decimals);
  return withSymbol ? '$text ${currency.symbol}' : text;
}

String formatQuantity(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return formatNumber(value, decimals: 2);
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// ---------------------------------------------------------------------------
// Colors for statuses and kinds
// ---------------------------------------------------------------------------

Color statusColor(DeviceStatus status) {
  switch (status) {
    case DeviceStatus.active:
      return AppColors.green;
    case DeviceStatus.monitoring:
      return AppColors.cyan;
    case DeviceStatus.stopped:
      return AppColors.orange;
    case DeviceStatus.followUp:
      return AppColors.red;
    case DeviceStatus.damaged:
      return AppColors.purple;
  }
}

Color movementColor(MovementType type) {
  switch (type) {
    case MovementType.receipt:
    case MovementType.return_:
    case MovementType.transferIn:
    case MovementType.opening:
      return AppColors.green;
    case MovementType.issue:
    case MovementType.transferOut:
      return AppColors.orange;
    case MovementType.adjustment:
      return AppColors.cyan;
  }
}

IconData movementIcon(MovementType type) {
  switch (type) {
    case MovementType.receipt:
      return Icons.inventory_2_outlined;
    case MovementType.issue:
      return Icons.outbox_outlined;
    case MovementType.return_:
      return Icons.assignment_return_outlined;
    case MovementType.transferOut:
      return Icons.arrow_back_outlined;
    case MovementType.transferIn:
      return Icons.arrow_forward_outlined;
    case MovementType.adjustment:
      return Icons.tune;
    case MovementType.opening:
      return Icons.flag_outlined;
  }
}

IconData deviceKindIcon(DeviceKind kind) =>
    kind == DeviceKind.broadcast ? Icons.cell_tower : Icons.router_outlined;

IconData placeIcon(PlaceType type) {
  switch (type) {
    case PlaceType.roof:
      return Icons.roofing;
    case PlaceType.tower:
      return Icons.cell_tower;
    case PlaceType.house:
      return Icons.home_work_outlined;
    case PlaceType.shop:
      return Icons.storefront_outlined;
    case PlaceType.pole:
      return Icons.electric_bolt;
    case PlaceType.other:
      return Icons.location_on_outlined;
  }
}

IconData assetIcon(AssetType type) {
  switch (type) {
    case AssetType.switch_:
      return Icons.device_hub;
    case AssetType.router:
      return Icons.router;
    case AssetType.accessPoint:
      return Icons.wifi;
    case AssetType.onu:
      return Icons.fiber_smart_record;
    case AssetType.camera:
      return Icons.videocam_outlined;
    case AssetType.other:
      return Icons.settings_input_component;
  }
}

/// Suggested icons for common purchase categories.
IconData categoryIcon(String category) {
  final c = category.toLowerCase();
  if (c.contains('سلك') || c.contains('كابل')) return Icons.cable;
  if (c.contains('مودم') || c.contains('onu')) return Icons.router_outlined;
  if (c.contains('سويتش')) return Icons.device_hub;
  if (c.contains('راوتر')) return Icons.router;
  if (c.contains('فايبر') || c.contains('الألياف') || c.contains('موصل')) {
    return Icons.settings_input_component;
  }
  if (c.contains('كاوية') || c.contains('أدوات')) {
    return Icons.construction;
  }
  if (c.contains('كاميرا')) return Icons.videocam_outlined;
  return Icons.inventory_2_outlined;
}

/// Purchase categories offered in the purchase form (fixed list, per owner).
/// The equipment categories mirror the point-box asset kinds
/// (سويتش/راوتر/نقطة وصول/مودم-ONU/كاميرا) so anything installed in a point
/// can also be bought into stock and linked.
const List<String> purchaseCategories = [
  'أجهزة البث',
  'أسلاك',
  'سويتشات',
  'الصناديق',
  'راوترات',
  'نقاط وصول',
  'مودمات / ONU',
  'كاميرات',
  'أخرى',
];

/// Wire types offered for the «أسلاك» purchase category.
const List<String> wireTypes = ['كهرباء', 'بيانات FTP', 'بيانات SFTP'];

/// Switch speed classes offered for the «سويتشات» purchase category.
const List<String> switchSpeeds = ['على 100', 'على 1000'];

String deviceSubtitle(Device device) {
  final parts = <String>[
    if (device.manufacturer.isNotEmpty) device.manufacturer,
    if (device.model.isNotEmpty) device.model,
    if (device.ipAddress.isNotEmpty) device.ipAddress,
  ];
  return parts.isEmpty ? device.status.label : parts.join(' • ');
}

/// Human-friendly error text for snack bars and dialogs.
String friendlyError(Object error) {
  var text = error.toString();
  for (final prefix in const [
    'Bad state: ',
    'Invalid argument(s): ',
    'Invalid argument: ',
    'FormatException: ',
    'Exception: ',
    'SqliteException(',
    'DatabaseException(',
  ]) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  if (text.contains(
    'UNIQUE constraint failed: devices.networkId, devices.ipAddress',
  )) {
    return 'عنوان IP مستخدم بالفعل في هذه الشبكة.';
  }
  if (text.contains(
    'UNIQUE constraint failed: devices.networkId, devices.macAddress',
  )) {
    return 'عنوان MAC مستخدم بالفعل في هذه الشبكة.';
  }
  if (text.contains('UNIQUE constraint failed: switch_ports')) {
    return 'المنفذ محجوز بالفعل على هذا السويتش.';
  }
  if (text.contains('UNIQUE constraint failed: networks.name')) {
    return 'يوجد شبكة بنفس الاسم.';
  }
  if (text.contains('UNIQUE constraint failed: points')) {
    return 'يوجد نقطة بنفس الاسم في هذه الشبكة.';
  }
  if (text.contains('UNIQUE constraint failed: areas')) {
    return 'توجد منطقة بنفس الاسم في نفس المكان.';
  }
  if (text.contains('FOREIGN KEY')) {
    return 'لا يمكن إتمام العملية لأن السجل مرتبط بسجلات أخرى.';
  }
  return text;
}
