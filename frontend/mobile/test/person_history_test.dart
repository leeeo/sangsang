import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/models/person_history.dart';
import 'package:sangbu_sangjo/models/relationship.dart';
import 'package:sangbu_sangjo/models/transaction.dart';

Relationship person(String id, String name, {String? label}) => Relationship(
  id: id,
  userId: 'test',
  counterpartyName: name,
  relationshipType: label,
  totalGiven: 0,
  totalReceived: 0,
  balance: 0,
  createdAt: DateTime(2026, 11, 1),
);

Transaction record(
  String id,
  String? name,
  int day,
  double amount, {
  bool sent = false,
  int hour = 0,
}) => Transaction(
  id: id,
  userId: 'test',
  categoryId: sent ? 'sys-01' : 'sys-10',
  amount: amount,
  type: sent ? 'expense' : 'income',
  counterpartyName: name,
  memo: '합성 메모 $id',
  eventType: 'wedding',
  transactionDate: DateTime(2026, 11, day),
  createdAt: DateTime(2026, 11, day, hour),
);

void main() {
  test('exchange hints use the direction of recorded totals, not a debt', () {
    final groups = PersonHistory.group(
      [person('empty', '미기록'), person('a', '동명이인'), person('b', '동명이인')],
      [
        record('received', '받은 쪽', 29, 10001),
        record('sent', '받은 쪽', 29, 10000, sent: true),
        record('equal-in', '같은 쪽', 29, 10000),
        record('equal-out', '같은 쪽', 29, 10000, sent: true),
        record('sent-only', '보낸 쪽', 29, 10000, sent: true),
        record('zero-only', '0원만 기록', 29, 0),
        record('ambiguous-in', '동명이인', 29, 10000),
      ],
    );
    expect(
      {for (final group in groups) group.key: group.exchangeHint},
      {
        'id:empty': null,
        'id:a': null,
        'id:b': null,
        'name:받은 쪽': PersonExchangeHint.replyReference,
        'name:같은 쪽': PersonExchangeHint.balanced,
        'name:보낸 쪽': null,
        'name:0원만 기록': null,
        'name:동명이인': null,
      },
    );
  });

  test('normalizes whitespace without changing spelling or letter case', () {
    final groups = PersonHistory.group([], [
      record('sent', '  예시 \t 01 ', 28, 50000, sent: true),
      record('received-a', '예시 01', 30, 10000),
      record('received-b', '예시 01', 30, 20000, hour: 1),
      record('first', '예시 A', 29, 1000),
      record('second', '예시 a', 29, 1000),
      record('blank', '  \u3000 ', 29, 1000),
      record('null', null, 29, 1000),
    ]);
    expect(groups.map((group) => group.name), ['예시 01', '예시 A', '예시 a']);
    final group = groups.first;
    expect(group.sent, 50000);
    expect(group.received, 30000);
    expect(group.sentCount, 1);
    expect(group.receivedCount, 2);
    expect(group.balance, 20000);
    expect(group.lastExchange, DateTime(2026, 11, 30));
    expect(group.records.map((r) => r.id), [
      'received-b',
      'received-a',
      'sent',
    ]);
    expect(group.records.last.counterpartyName, '  예시 \t 01 ');
  });

  test('only a unique exact normalized relationship gets the records', () {
    final explicit = [
      person('b', '예시  01'),
      person('a', '예시 01'),
      person('c', '예시 02'),
      person('empty', '예시 03'),
    ];
    final groups = PersonHistory.group(explicit, [
      record('ambiguous', '예시 01', 28, 10000),
      record('unique', ' 예시  02 ', 28, 20000),
      record('only', '예시 04', 28, 30000),
    ]);
    final byKey = {for (final group in groups) group.key: group};
    expect(byKey['id:a']!.sameNameNumber, 1);
    expect(byKey['id:b']!.sameNameNumber, 2);
    expect(byKey['id:a']!.records, isEmpty);
    expect(byKey['id:b']!.records, isEmpty);
    expect(byKey['id:b']!.displayName, '예시  01');
    expect(byKey['id:c']!.records.single.id, 'unique');
    expect(byKey['id:empty']!.records, isEmpty);
    expect(byKey['name:예시 01']!.ambiguous, isTrue);
    expect(byKey['name:예시 01']!.records.single.id, 'ambiguous');
    expect(byKey['name:예시 04']!.ambiguous, isFalse);
    expect(byKey['name:예시 02'], isNull);
  });

  test('sorts by recent date or absolute amount difference', () {
    final groups = PersonHistory.group(
      [person('empty', '예시 04')],
      [
        record('small', '예시 01', 30, 10000, sent: true),
        record('largest', '예시 02', 26, 80000),
        record('balanced-a', '예시 03', 29, 30000, sent: true),
        record('balanced-b', '예시 03', 29, 30000),
      ],
    );
    List<String> names(PersonOrder order) =>
        (groups..sort((a, b) => PersonHistory.compare(a, b, order)))
            .map((g) => g.name)
            .toList();
    expect(names(PersonOrder.recent), ['예시 01', '예시 03', '예시 02', '예시 04']);
    expect(names(PersonOrder.difference), ['예시 02', '예시 01', '예시 03', '예시 04']);
  });
}
