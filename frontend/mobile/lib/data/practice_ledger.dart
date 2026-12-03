import '../models/analytics.dart';
import '../models/relationship.dart';
import '../models/transaction.dart';

/// 연습용 장부의 고정 예시. 지어낸 이름·금액·날짜이며 실제 장부(LocalStore)와
/// 이어지지 않는다. 읽기만 하는 상수라 저장·백업·전송 경로가 없다.
abstract final class PracticeLedger {
  static final List<Transaction> records = List.unmodifiable([
    _record('b-received', '예시 B', 'income', 40000, 'baby', 5, 23),
    _record('a-given', '예시 A', 'expense', 20000, 'birthday', 5, 9),
    _record('a-received', '예시 A', 'income', 30000, 'wedding', 4, 18),
    _record('b-given', '예시 B', 'expense', 10000, 'wedding', 4, 4),
  ]);

  static final List<Relationship> people = List.unmodifiable([
    _person('a', '예시 A', 'friend'),
    _person('b', '예시 B', 'colleague'),
  ]);

  /// 기록이 있는 달, 오래된 달부터.
  static final List<AnalyticsSummary> months = List.unmodifiable([
    for (final month in {
      for (final record in records) record.transactionDate.month,
    }.toList()..sort())
      _summary(month),
  ]);

  static const year = 2026;

  static List<Transaction> recordsIn(int month, String type) => [
    for (final record in records)
      if (record.transactionDate.month == month && record.type == type) record,
  ];

  static Transaction _record(
    String id,
    String name,
    String type,
    double amount,
    String event,
    int month,
    int day,
  ) => Transaction(
    id: id,
    userId: 'practice',
    // 연습 장부의 분류는 행사 이름 그대로 보여 준다.
    categoryId: event,
    amount: amount,
    type: type,
    transactionDate: DateTime(year, month, day),
    counterpartyName: name,
    eventType: event,
    createdAt: DateTime(year, month, day),
  );

  static Relationship _person(String id, String name, String type) =>
      Relationship(
        id: id,
        userId: 'practice',
        counterpartyName: name,
        relationshipType: type,
        // 화면 합계는 PersonHistory가 기록에서 다시 계산한다.
        totalGiven: 0,
        totalReceived: 0,
        balance: 0,
        createdAt: DateTime(year),
      );

  static AnalyticsSummary _summary(int month) {
    final received = recordsIn(month, 'income');
    final sent = recordsIn(month, 'expense');
    double total(List<Transaction> items) =>
        items.fold(0, (sum, record) => sum + record.amount);
    MonthPeople people(List<Transaction> items) => MonthPeople.summarize([
      for (final record in items)
        {'counterparty_name': record.counterpartyName, 'amount': record.amount},
    ]);
    return AnalyticsSummary(
      year: year,
      month: month,
      income: total(received),
      expense: total(sent),
      balance: total(received) - total(sent),
      incomeCount: received.length,
      expenseCount: sent.length,
      receivedPeople: people(received),
      sentPeople: people(sent),
    );
  }
}
