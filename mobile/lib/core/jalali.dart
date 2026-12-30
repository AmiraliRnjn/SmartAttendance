/// Gregorian to Jalali (Persian calendar) date formatting.
String formatJalali(DateTime d) {
  const before = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  final gy2 = d.month > 2 ? d.year + 1 : d.year;
  var days = 355666 + 365 * d.year + (gy2 + 3) ~/ 4 - (gy2 + 99) ~/ 100 + (gy2 + 399) ~/ 400 + d.day + before[d.month - 1];
  var year = -1595 + 33 * (days ~/ 12053);
  days %= 12053;
  year += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    year += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  final month = days < 186 ? 1 + days ~/ 31 : 7 + (days - 186) ~/ 30;
  final day = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
  String two(int n) => n.toString().padLeft(2, '0');
  return '$year/${two(month)}/${two(day)}';
}

String formatJalaliTime(DateTime d) =>
    '${formatJalali(d)} - ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
