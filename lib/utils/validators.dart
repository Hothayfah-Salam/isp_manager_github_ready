/// Input normalisation shared by the forms and the services so a value is
/// always stored (and compared) in one shape.
library;

const _arabicIndic = '٠١٢٣٤٥٦٧٨٩';
const _easternIndic = '۰۱۲۳۴۵۶۷۸۹';

/// Converts Arabic-Indic and Eastern-Indic digits to Western digits.
String westernDigits(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final a = _arabicIndic.indexOf(char);
    final e = _easternIndic.indexOf(char);
    buffer.write(a >= 0 ? '$a' : e >= 0 ? '$e' : char);
  }
  return buffer.toString();
}

/// Returns the MAC as `aa:bb:cc:dd:ee:ff`, `''` for empty input, or `null`
/// when the text is not a MAC address. Accepts `:` `-` `.` or no separators.
String? normalizeMac(String input) {
  final raw = input.trim();
  if (raw.isEmpty) return '';
  if (!RegExp(r'^[0-9A-Fa-f:\-.\s]+$').hasMatch(raw)) return null;
  final hex = raw.replaceAll(RegExp(r'[:\-.\s]'), '').toLowerCase();
  if (!RegExp(r'^[0-9a-f]{12}$').hasMatch(hex)) return null;
  return [for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2)].join(':');
}

/// Returns a canonical IP text, `''` for empty input, or `null` when invalid.
String? normalizeIp(String input) {
  final raw = input.trim();
  if (raw.isEmpty) return '';
  final parts = raw.split('.');
  if (parts.length != 4) return null;
  for (final part in parts) {
    if (!RegExp(r'^\d{1,3}$').hasMatch(part)) return null;
    final n = int.parse(part);
    if (n > 255) return null;
  }
  return parts.map((p) => int.parse(p).toString()).join('.');
}

String normalizePhone(String input) {
  final digits = westernDigits(input).replaceAll(RegExp(r'[^\d+]'), '');
  return digits;
}

/// Parses a decimal number (accepts `,` as decimal separator), or `null`.
double? parseDecimal(String input) {
  final raw = westernDigits(input).trim().replaceAll(' ', '').replaceAll(',', '.');
  if (raw.isEmpty) return null;
  return double.tryParse(raw);
}

int? parseIntValue(String input) =>
    int.tryParse(westernDigits(input).trim().replaceAll(' ', ''));

String? validateRequired(String? value, {String field = 'هذا الحقل'}) {
  if (value == null || value.trim().isEmpty) return '$field مطلوب.';
  return null;
}

String? validateMac(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  if (normalizeMac(value) == null) return 'صيغة MAC غير صحيحة (مثال: AA:BB:CC:DD:EE:FF).';
  return null;
}

String? validateIp(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  if (normalizeIp(value) == null) return 'صيغة IP غير صحيحة (مثال: 192.168.1.10).';
  return null;
}

String? validateVlan(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final n = int.tryParse(value.trim());
  if (n == null || n < 1 || n > 4094) return 'رقم VLAN يجب أن يكون بين 1 و 4094.';
  return null;
}

String? validateNonNegativeNumber(String? value, {String field = 'القيمة'}) {
  if (value == null || value.trim().isEmpty) return '$field مطلوب.';
  final n = parseDecimal(value);
  if (n == null || n < 0) return 'أدخل رقمًا صحيحًا لـ$field.';
  return null;
}

String? validatePositiveNumber(String? value, {String field = 'الكمية'}) {
  if (value == null || value.trim().isEmpty) return '$field مطلوبة.';
  final n = parseDecimal(value);
  if (n == null || n <= 0) return '$field يجب أن تكون أكبر من صفر.';
  return null;
}

String? validatePhone(String? value, {bool required = true}) {
  final raw = value?.trim() ?? '';
  if (raw.isEmpty) return required ? 'رقم الهاتف مطلوب.' : null;
  final normalized = normalizePhone(raw);
  if (!RegExp(r'^\+?\d{6,15}$').hasMatch(normalized)) {
    return 'رقم الهاتف يجب أن يتكون من 6 إلى 15 رقمًا.';
  }
  return null;
}

/// Neutralises spreadsheet formula injection for CSV output.
String sanitizeCsvCell(String value) {
  if (value.isEmpty) return value;
  if (value.startsWith('=') ||
      value.startsWith('+') ||
      value.startsWith('@') ||
      value.startsWith('\t') ||
      value.startsWith('\r')) {
    return "'$value";
  }
  return value;
}
