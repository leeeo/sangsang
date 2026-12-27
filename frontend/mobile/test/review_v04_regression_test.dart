import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/ledger_import.dart';
import 'package:sangbu_sangjo/data/ledger_date.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/models/category.dart';
import 'package:sangbu_sangjo/models/record_query.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = LocalStore.instance;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
  });
  tearDown(store.resetForTest);

  const days = [
    '2024-02-29T00:00:00+09:00',
    '2024-02-29T23:59:59-05:00',
    '20240229',
    '2024-12-31',
    '20250101T003000+0900',
    '2024-03-01',
  ];

  test('SQLite and Dart day text agree across accepted date forms', () async {
    final db = await databaseFactory.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    final dates = <String>{
      for (final year in ['0000', '0001', '2024', '9999', '12024', '012024', '+2024', '+012024', '-0001', '-012024'])
        for (final first in ['', '-'])
          for (final second in ['', '-'])
            for (final day in ['29', '32'])
              for (final time in ['', 'T00', ' 23:59', 'T2359', 'T23:59:59.123', ' 235959,123456'])
                for (final zone in ['', 'Z', ' z', '+09', '-0530', ' +09:30'])
                  '$year${first}02$second$day$time$zone',
    }.where((date) => DateTime.tryParse(date) != null).toList();
    expect(dates.length, greaterThan(1000));
    for (var i = 0; i < dates.length; i += 200) {
      final inputs = dates.skip(i).take(200).toList();
      final rows = await db.rawQuery(
        'WITH samples(raw) AS (VALUES ${List.filled(inputs.length, '(?)').join(',')}) '
        'SELECT raw, ${ledgerDateSql('raw')} AS day FROM samples',
        inputs,
      );
      for (final row in rows) {
        expect(row['day'], ledgerDateText(row['raw']! as String), reason: '${row['raw']}');
      }
    }
  });

  Future<void> dates() async {
    for (var i = 0; i < days.length; i++) {
      await store.createTransaction(
        categoryId: 'sys-01', amount: (i + 1).toDouble(), type: 'expense',
        transactionDate: days[i], counterpartyName: i < 5 ? '가상 A' : '가상 B',
      );
    }
    final restored = BackupFormat.decode(BackupFormat.encode(await store.exportBackup()));
    await store.resetForTest();
    await store.importBackup(restored);
  }

  test('review dates agree across February list, period, and all three aggregates', () async {
    await dates();
    final records = ((await store.listTransactions())['items'] as List)
        .cast<Map<String, dynamic>>().map(Transaction.fromJson).toList();
    final period = RecordQuery(start: DateTime(2024, 2), end: DateTime(2024, 2, 29))
        .apply(records);
    expect(period.items, hasLength(3));
    expect(period.sent, 6);
    final now = DateTime.now();
    final months = (now.year - 2024) * 12 + now.month - 1;
    final trends = (await store.trends(months: months))['trends'] as List;
    for (final (year, month, sum) in [(2024, 2, 6), (2024, 3, 6), (2024, 12, 4), (2025, 1, 5)]) {
      final shown = RecordQuery(start: DateTime(year, month), end: DateTime(year, month + 1, 0))
          .apply(records).sent;
      expect(shown, sum);
      expect((await store.summary(year: year, month: month))['expense'], shown,
          reason: 'month $year/$month');
      expect((await store.byCategory(year: year, month: month))['total'], shown,
          reason: 'category $year/$month');
      expect(trends.singleWhere((r) => r['year'] == year && r['month'] == month)['expense'], shown,
          reason: 'trend $year/$month');
    }
  });

  test('store and CSV order and last date per person use the calendar day', () async {
    await dates();
    final records = ((await store.listTransactions())['items'] as List)
        .cast<Map<String, dynamic>>().map(Transaction.fromJson).toList();
    expect(records.map((r) => r.storedTransactionDate), orderedEquals(
      const RecordQuery().apply(records).items.map((r) => r.storedTransactionDate),
    ));
    final person = (await store.listRelationships()).first;
    expect(person['counterparty_name'], '가상 A');
    expect(person['last_transaction_date'], '2025-01-01');
    final csv = (await store.exportTransactionsCsv()).trim().split('\n').skip(1);
    expect(csv.map((row) => row.split(',').first),
        ['2025-01-01', '2024-12-31', '2024-03-01', ...List.filled(3, '2024-02-29')]);
    expect(((await store.exportBackup())['transactions'] as List)
        .map((r) => r['transaction_date']), unorderedEquals(days));
  });

  Future<List<ImportRow>> sheet(Set<LedgerKey> keys) async => LedgerImport.parse(
    Uint8List.fromList(utf8.encode(
      '날짜,이름,금액,방향,메모\n'
      '2026-12-31,가상기존,100,보냄,원본 메모\n2026-12-31,새입력,10,받음,\n',
    )), 'csv', (await store.listCategories()).map(Category.fromJson).toList(), keys,
  );

  test('foreign snapshot cannot approve a now-exact duplicate', () async {
    final rows = await sheet((await store.ledgerSnapshot()).keys);
    await store.createTransaction(
      categoryId: 'sys-01', amount: 100, type: 'expense',
      transactionDate: '2026-12-31', counterpartyName: '가상기존',
    );
    final current = await store.ledgerSnapshot();
    expect(() => current.confirm(rows, {}), throwsA(isA<LedgerPreviewConflict>()));
    expect(((await store.exportBackup())['transactions'] as List)
        .map((row) => row['amount']), orderedEquals([100]));
    final confirmation = current.confirm(await sheet(current.keys), {});
    expect(confirmation.count, 1);
    await store.importLedger(confirmation);
    expect(((await store.exportBackup())['transactions'] as List)
        .map((row) => row['amount']), unorderedEquals([100, 10]));
  });

  test('changing retained input cells cannot change the approved write', () async {
    final snapshot = await store.ledgerSnapshot();
    final rows = await sheet(snapshot.keys);
    final confirmation = snapshot.confirm(rows, {});
    rows.first.cells[1] = '바뀐 이름';
    rows.first.cells[5] = '바뀐 메모';
    await store.importLedger(confirmation);
    final saved = ((await store.exportBackup())['transactions'] as List)
        .singleWhere((row) => row['amount'] == 100);
    expect(saved['counterparty_name'], '가상기존');
    expect(saved['memo'], '원본 메모');
  });

  test('reception transfers skip fractional income without rounding', () async {
    final session = await ReceptionSession.create(
      side: '신랑 측', couple: '가상 예식', ticketsReceived: 10, pin: '482916',
    );
    for (final (amount, type) in [(11.234, 'income'), (12.0, 'income'), (13.5, 'expense')]) {
      await store.createTransaction(
        categoryId: type == 'income' ? 'sys-10' : 'sys-01',
        amount: amount, type: type, transactionDate: '2026-12-27',
      );
    }
    final data = await store.exportBackup();
    expect(ReceptionSession.transferConfirmationText(data), contains(
      '소수 금액 1건은 반올림하지 않고 가져오지 않아요.',
    ));
    expect(session.importTransfers(data), 1);
    expect(session.entries.single.amount, 12);
    expect(session.importTransfers(data), 0);
  });
}
