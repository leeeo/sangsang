// The day part of an accepted stored value precedes the first T or space.
// Its last four digits are MMDD; hyphens are optional except for a year sign.
final _dayPrefix = RegExp(r'^([+-]?\d{4,6})-?(\d{2})-?(\d{2})(?=$|[ T])');

int _daysInMonth(int year, int month) => switch (month) {
  2 => year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28,
  4 || 6 || 9 || 11 => 30,
  _ => 31,
};

bool hasValidLedgerDay(String value) {
  final date = _dayPrefix.firstMatch(value);
  if (date == null) return false;
  final month = int.parse(date[2]!);
  final day = int.parse(date[3]!);
  return month >= 1 && month <= 12 &&
      day >= 1 && day <= _daysInMonth(int.parse(date[1]!), month);
}

String ledgerDateText(String value) {
  final date = _dayPrefix.firstMatch(value);
  if (date == null) return value;
  final month = int.parse(date[2]!).clamp(1, 12);
  // Legacy backups could store overflows. Keep the recorded month where
  // possible and never reinterpret the associated amount into another month.
  final day = int.parse(date[3]!).clamp(1, _daysInMonth(int.parse(date[1]!), month));
  return '${date[1]}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

DateTime parseLedgerDate(String value) => DateTime.parse(ledgerDateText(value));

/// SQLite equivalent of [ledgerDateText] for accepted stored values.
/// [column] is a trusted SQL column reference, not user input.
String ledgerDateSql(String column) {
  final prefix = "substr(replace($column, 'T', ' '), 1, "
      "instr(replace($column, 'T', ' ') || ' ', ' ') - 1)";
  final digits = "replace($prefix, '-', '')";
  final year = "substr($digits, 1, length($digits) - 4)";
  final numberYear = 'CAST($year AS INTEGER)';
  final month = "min(12, max(1, CAST(substr($digits, -4, 2) AS INTEGER)))";
  final maxDay = "(CASE $month WHEN 2 THEN 28 + ($numberYear % 4 = 0 "
      "AND ($numberYear % 100 <> 0 OR $numberYear % 400 = 0)) "
      "WHEN 4 THEN 30 WHEN 6 THEN 30 WHEN 9 THEN 30 WHEN 11 THEN 30 ELSE 31 END)";
  final day = "min($maxDay, max(1, CAST(substr($digits, -2) AS INTEGER)))";
  return "(CASE WHEN substr($column, 1, 1) = '-' THEN '-' ELSE '' END || "
      "$year || printf('-%02d-%02d', $month, $day))";
}

String ledgerYearSql(String day) =>
    'CAST(substr($day, 1, length($day) - 6) AS INTEGER)';

String ledgerMonthKeySql(String day) =>
    "(${ledgerYearSql(day)} || '-' || substr($day, -5, 2))";

String ledgerDayOrderSql(String day) =>
    "(${ledgerYearSql(day)} * 10000 + "
    "CAST(replace(substr($day, -5), '-', '') AS INTEGER))";
