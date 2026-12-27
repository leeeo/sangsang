/// Ledger dates are calendar days, not instants converted through UTC.
String ledgerDateText(String value) {
  final date = RegExp(r'^([+-]?\d{4,6})-?(\d{2})-?(\d{2})(?=$|[ T])')
      .firstMatch(value);
  return date == null ? value : '${date[1]}-${date[2]}-${date[3]}';
}

DateTime parseLedgerDate(String value) => DateTime.parse(ledgerDateText(value));
