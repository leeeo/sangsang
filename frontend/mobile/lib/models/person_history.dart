import 'relationship.dart';
import 'transaction.dart';

final _spaces = RegExp(r'\s+', unicode: true);

String normalizePersonName(String value) =>
    value.trim().replaceAll(_spaces, ' ');

enum PersonOrder { recent, difference }

enum PersonExchangeHint { replyReference, balanced }

class PersonHistory {
  final String name;
  final Relationship? relationship;
  final bool ambiguous;
  final int? sameNameNumber;
  final List<Transaction> records;
  final double sent;
  final double received;
  final int sentCount;

  PersonHistory._(
    this.name,
    this.relationship,
    this.ambiguous,
    this.sameNameNumber,
    this.records,
    this.sent,
    this.received,
    this.sentCount,
  );

  factory PersonHistory._group(
    String name,
    List<Transaction> records, {
    Relationship? relationship,
    bool ambiguous = false,
    int? sameNameNumber,
  }) {
    var sent = 0.0;
    var received = 0.0;
    var sentCount = 0;
    for (final record in records) {
      if (record.isExpense) {
        sent += record.amount;
        sentCount++;
      } else {
        received += record.amount;
      }
    }
    records.sort((a, b) {
      final day = b.transactionDate.compareTo(a.transactionDate);
      if (day != 0) return day;
      final created = b.createdAt.compareTo(a.createdAt);
      return created != 0 ? created : a.id.compareTo(b.id);
    });
    return PersonHistory._(
      name,
      relationship,
      ambiguous,
      sameNameNumber,
      List.unmodifiable(records),
      sent,
      received,
      sentCount,
    );
  }

  String get key =>
      relationship == null ? 'name:$name' : 'id:${relationship!.id}';
  String get displayName => relationship?.counterpartyName ?? name;
  double get balance => sent - received;
  int get receivedCount => records.length - sentCount;
  DateTime? get lastExchange => records.firstOrNull?.transactionDate;

  // Keep the existing balance sign (sent minus received) for other callers.
  // Do not infer a person's status from no records or an ambiguous name.
  PersonExchangeHint? get exchangeHint {
    if (records.isEmpty || ambiguous) return null;
    if (balance < 0) return PersonExchangeHint.replyReference;
    if (balance == 0 && sentCount > 0 && receivedCount > 0) {
      return PersonExchangeHint.balanced;
    }
    return null;
  }

  static List<PersonHistory> group(
    Iterable<Relationship> relationships,
    Iterable<Transaction> records,
  ) {
    final peopleByName = <String, List<Relationship>>{};
    final recordsByName = <String, List<Transaction>>{};
    for (final person in relationships) {
      final name = normalizePersonName(person.counterpartyName);
      (peopleByName[name] ??= []).add(person);
    }
    for (final record in records) {
      final name = normalizePersonName(record.counterpartyName ?? '');
      if (name.isNotEmpty) (recordsByName[name] ??= []).add(record);
    }
    return [
      for (final MapEntry(key: name, value: people) in peopleByName.entries)
        for (final (index, person)
            in (people..sort((a, b) => a.id.compareTo(b.id))).indexed)
          PersonHistory._group(
            name,
            people.length == 1 ? recordsByName.remove(name) ?? [] : [],
            relationship: person,
            sameNameNumber: people.length > 1 ? index + 1 : null,
          ),
      for (final MapEntry(key: name, value: records) in recordsByName.entries)
        PersonHistory._group(
          name,
          records,
          ambiguous: peopleByName.containsKey(name),
        ),
    ];
  }

  static int compare(PersonHistory a, PersonHistory b, PersonOrder order) {
    if (order == PersonOrder.difference) {
      final difference = b.balance.abs().compareTo(a.balance.abs());
      if (difference != 0) return difference;
    }
    final aDate = a.lastExchange;
    final bDate = b.lastExchange;
    if (aDate != null || bDate != null) {
      if (aDate == null) return 1;
      if (bDate == null) return -1;
      final date = bDate.compareTo(aDate);
      if (date != 0) return date;
    }
    final name = a.name.compareTo(b.name);
    return name != 0 ? name : a.key.compareTo(b.key);
  }
}
