import 'dart:io';

/// Input normalisation shared by the forms, the Excel import and the database
/// layer, so the same device is always stored (and compared) in one shape.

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
  final parsed = InternetAddress.tryParse(raw);
  return parsed?.address;
}

const _arabicIndic = '٠١٢٣٤٥٦٧٨٩';
const _easternIndic = '۰۱۲۳۴۵۶۷۸۹';

String _westernDigits(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final a = _arabicIndic.indexOf(char);
    final e = _easternIndic.indexOf(char);
    buffer.write(a >= 0 ? '$a' : e >= 0 ? '$e' : char);
  }
  return buffer.toString();
}

/// Parses common date spellings and returns `yyyy-MM-dd`, or `null`.
/// Day-first is assumed for `dd/MM/yyyy` (the regional convention).
String? normalizeDate(String input) {
  final raw = _westernDigits(input.trim());
  if (raw.isEmpty) return null;
  String two(int n) => n.toString().padLeft(2, '0');
  String? build(int y, int m, int d) {
    if (y < 1990 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime(y, m, d);
    if (date.year != y || date.month != m || date.day != d) return null;
    return '${date.year.toString().padLeft(4, '0')}-${two(m)}-${two(d)}';
  }

  final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[T\s].*)?$')
      .firstMatch(raw);
  if (iso != null) {
    return build(int.parse(iso.group(1)!), int.parse(iso.group(2)!),
        int.parse(iso.group(3)!));
  }
  final dayFirst =
      RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(raw);
  if (dayFirst != null) {
    return build(int.parse(dayFirst.group(3)!), int.parse(dayFirst.group(2)!),
        int.parse(dayFirst.group(1)!));
  }
  return null;
}

/// Orders IPv4 addresses numerically (so .9 sorts before .10). Empty values
/// go last and non-IPv4 text falls back to plain text order.
int compareIp(String a, String b) {
  if (a.isEmpty || b.isEmpty) {
    if (a.isEmpty && b.isEmpty) return 0;
    return a.isEmpty ? 1 : -1;
  }
  final pa = _ipv4Parts(a);
  final pb = _ipv4Parts(b);
  if (pa != null && pb != null) {
    for (var i = 0; i < 4; i++) {
      final c = pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return 0;
  }
  if (pa != null) return -1;
  if (pb != null) return 1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

List<int>? _ipv4Parts(String value) {
  final match =
      RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(value);
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 4; i++) int.parse(match.group(i)!)];
  return parts.any((p) => p > 255) ? null : parts;
}

final _numericLike = RegExp(r'^[+\-]?[0-9][0-9 ()\-]*$');

/// Neutralises spreadsheet formula injection for CSV output: text starting
/// with `= + - @` (or a control character) is prefixed with an apostrophe so
/// Excel shows it as text. Phone-like numbers (`+967 7...`) are left alone.
String sanitizeCsvCell(String value) {
  if (value.isEmpty) return value;
  final first = value.codeUnitAt(0);
  final risky = value.startsWith('=') ||
      value.startsWith('+') ||
      value.startsWith('-') ||
      value.startsWith('@') ||
      first == 0x09 ||
      first == 0x0D;
  if (!risky) return value;
  if (_numericLike.hasMatch(value)) return value;
  return "'$value";
}

/// Strips the Dart exception prefix so messages read well in a snack bar.
String friendlyError(Object error) {
  var text = error.toString();
  for (final prefix in const [
    'Bad state: ',
    'Invalid argument(s): ',
    'Invalid argument: ',
    'FormatException: ',
    'Exception: ',
  ]) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  return text;
}
