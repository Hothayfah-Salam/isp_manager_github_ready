import 'package:flutter/material.dart';

class AppColors {
  static const background = Color(0xFF020617);
  static const card = Color(0xFF0F172A);
  static const border = Color(0xFF1E293B);
  static const blue = Color(0xFF3B82F6);
  static const cyan = Color(0xFF22D3EE);
  static const green = Color(0xFF22C55E);
  static const orange = Color(0xFFF97316);
  static const red = Color(0xFFEF4444);
  static const muted = Color(0xFF94A3B8);
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.blue,
    brightness: Brightness.dark,
  ).copyWith(
    primary: AppColors.blue,
    secondary: AppColors.cyan,
    surface: AppColors.card,
    error: AppColors.red,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

InputDecoration fieldDecoration(
  String label, {
  IconData? icon,
  Widget? suffix,
  String? hint,
}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, color: AppColors.muted),
    suffixIcon: suffix,
    filled: true,
    fillColor: AppColors.card,
    border: border(AppColors.border),
    enabledBorder: border(AppColors.border),
    focusedBorder: border(AppColors.cyan, 1.6),
    errorBorder: border(AppColors.red),
    focusedErrorBorder: border(AppColors.red, 1.6),
  );
}
