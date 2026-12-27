// The day part of an accepted stored value precedes the first T or space.
// Its last four digits are MMDD; hyphens are optional except for a year sign.
String ledgerDateText(String value) {
  final date = RegExp(r'^([+-]?\d{4,6})-?(\d{2})-?(\d{2})(?=$|[ T])')
      .firstMatch(value);
  return date == null ? value : '${date[1]}-${date[2]}-${date[3]}';
}

DateTime parseLedgerDate(String value) => DateTime.parse(ledgerDateText(value));

/// SQLite equivalent of [ledgerDateText] for accepted stored values.
/// [column] is a trusted SQL column reference, not user input.
String ledgerDateSql(String column) {
  final prefix = "substr(replace($column, 'T', ' '), 1, "
      "instr(replace($column, 'T', ' ') || ' ', ' ') - 1)";
  final digits = "replace($prefix, '-', '')";
  return "(CASE WHEN substr($column, 1, 1) = '-' THEN '-' ELSE '' END || "
      "substr($digits, 1, length($digits) - 4) || '-' || "
      "substr($digits, -4, 2) || '-' || substr($digits, -2))";
}

String ledgerYearSql(String day) =>
    'CAST(substr($day, 1, length($day) - 6) AS INTEGER)';

String ledgerMonthKeySql(String day) =>
    "(${ledgerYearSql(day)} || '-' || substr($day, -5, 2))";

String ledgerDayOrderSql(String day) =>
    "(${ledgerYearSql(day)} * 10000 + "
    "CAST(replace(substr($day, -5), '-', '') AS INTEGER))";
