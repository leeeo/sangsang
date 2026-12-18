import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/db_worker_recovery.dart';

/// 공유 워커 대역. 죽은 워커는 실제 브라우저처럼 메시지를 오류 없이 버린다.
class _Worker {
  var alive = true;
  var delay = Duration.zero;
  final received = <String>[];

  /// 있으면 IndexedDB 기록(`readDatabaseBytes`)이 이것이 끝날 때까지 안 끝난다.
  Completer<void>? flushing;
}

class _Browser {
  final workers = <_Worker>[_Worker()];

  _Worker get worker => workers.last;

  Future<DbWorkerLink> connect() async {
    if (!worker.alive) workers.add(_Worker());
    return _Link(worker);
  }
}

class _Link implements DbWorkerLink {
  _Link(this.worker);

  final _Worker worker;

  @override
  Future<Object?> invoke(String method, Object? arguments) async {
    if (!worker.alive) return Completer<Object?>().future;
    final args = arguments as Map;
    final sql = args['sql'] as String? ?? method;
    final transaction = args['transactionId'];
    worker.received.add(transaction == null ? sql : '$sql @$transaction');
    if (worker.delay > Duration.zero) await Future<void>.delayed(worker.delay);
    if (method == 'readDatabaseBytes') await worker.flushing?.future;
    if (method == 'openDatabase') return {'id': 1};
    if (sql.startsWith('BEGIN')) return {'transactionId': 1};
    if (sql == 'bad sql') throw const FormatException('syntax error');
    return sql;
  }

  @override
  Future<bool> isAlive() async => worker.alive;
}

void main() {
  late _Browser browser;
  late RecoveringDbInvoker db;

  Future<Object?> execute(String sql, {int? transaction, bool begin = false}) =>
      db.invoke('execute', {
        'sql': sql,
        'id': 1,
        if (transaction != null || begin) 'transactionId': transaction,
      });

  Future<void> open() async {
    browser = _Browser();
    db = RecoveringDbInvoker(browser.connect);
    await db.invoke('openDatabase', {'path': 'ledger.db'});
    await execute('PRAGMA foreign_keys = ON');
  }

  testWidgets('죽은 워커에 보낸 호출은 새 워커에서 DB를 다시 열고 끝난다', (tester) async {
    await open();
    browser.worker.alive = false;

    Object? result;
    unawaited(execute('SELECT 1').then((value) => result = value));
    await tester.pump(const Duration(seconds: 2));

    expect(result, 'SELECT 1');
    expect(browser.workers, hasLength(2));
    expect(browser.worker.received,
        ['openDatabase', 'PRAGMA foreign_keys = ON', 'SELECT 1']);
  });

  testWidgets('워커와 함께 사라진 트랜잭션은 실패하고 새 워커에 섞이지 않는다', (tester) async {
    await open();
    final begun = await execute('BEGIN IMMEDIATE', begin: true) as Map;
    final transaction = begun['transactionId'] as int;
    browser.worker.alive = false;

    Object? error;
    unawaited(execute('DELETE FROM transactions', transaction: transaction)
        .then<void>((_) {}, onError: (Object e) {
      error = e;
    }));
    await tester.pump(const Duration(seconds: 2));
    expect(error, isA<DbWorkerLost>());
    // sqflite가 이어서 보내는 ROLLBACK은 되돌릴 것이 없으니 성공이어야 한다.
    expect(await execute('ROLLBACK', transaction: transaction), isNull);
    await expectLater(
        execute('INSERT', transaction: transaction), throwsA(isA<DbWorkerLost>()));
    expect(browser.worker.received,
        ['openDatabase', 'PRAGMA foreign_keys = ON']);

    // 새 트랜잭션은 새 워커의 번호로 전달된다.
    final again = await execute('BEGIN IMMEDIATE', begin: true) as Map;
    await execute('COMMIT', transaction: again['transactionId'] as int);
    expect(browser.worker.received.reversed.take(2),
        ['readDatabaseBytes', 'COMMIT @1']);
  });

  testWidgets('확정된 쓰기는 IndexedDB 기록이 끝난 뒤에만 끝난다', (tester) async {
    await open();
    browser.worker.flushing = Completer<void>();

    var saved = false;
    unawaited(execute('INSERT INTO people VALUES (1)').then((_) => saved = true));
    await tester.pump();
    expect(browser.worker.received.last, 'readDatabaseBytes');
    expect(saved, isFalse);
    browser.worker.flushing!.complete();
    await tester.pump();
    expect(saved, isTrue);

    // 읽기, 트랜잭션 시작과 그 안의 문장은 기다리지 않고, COMMIT에서 한 번 기다린다.
    browser.worker.received.clear();
    await execute('SELECT 1');
    final begun = await execute('BEGIN IMMEDIATE', begin: true) as Map;
    final transaction = begun['transactionId'] as int;
    await execute('DELETE FROM people', transaction: transaction);
    await execute('COMMIT', transaction: transaction);
    expect(browser.worker.received, [
      'SELECT 1',
      'BEGIN IMMEDIATE',
      'DELETE FROM people @1',
      'COMMIT @1',
      'readDatabaseBytes',
    ]);
  });

  testWidgets('기록을 기다리는 사이 워커가 사라지면 저장했다고 알리지 않는다', (tester) async {
    await open();
    browser.worker.flushing = Completer<void>();

    Object? error;
    unawaited(execute('INSERT INTO people VALUES (1)')
        .then<void>((_) {}, onError: (Object e) {
      error = e;
    }));
    await tester.pump();
    browser.worker.alive = false;
    await tester.pump(const Duration(seconds: 2));

    expect(error, isA<DbWorkerLost>());
  });

  testWidgets('느리지만 살아 있는 워커에는 한 번만 보낸다', (tester) async {
    await open();
    browser.worker.delay = const Duration(seconds: 12);

    Object? result;
    unawaited(execute('SELECT 1').then((value) => result = value));
    for (var second = 0; second < 13; second++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(result, 'SELECT 1');
    expect(browser.workers, hasLength(1));
    expect(browser.worker.received.where((sql) => sql == 'SELECT 1'),
        hasLength(1));
  });

  testWidgets('SQL 오류는 그대로 전달한다', (tester) async {
    await open();

    await expectLater(execute('bad sql'), throwsFormatException);
    expect(browser.workers, hasLength(1));
  });
}
