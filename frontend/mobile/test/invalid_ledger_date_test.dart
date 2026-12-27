import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/ledger_import.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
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

  Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

  test('impossible backup ledger dates are rejected before any write', () async {
    final empty = await store.exportBackup()..remove('exported_at');
    for (final bad in [
      '2025-02-29', '20250229', '2025-0229T23:59:00-05:00',
      '20250431 00Z', '2025-00-01', '2025-13-01', '2025-01-00',
      '1900-02-29', '+0101000230T00:00+09:00',
    ]) {
      Map<String, dynamic> row(String id, String date) => {
        'id': id, 'category_id': 'sys-01', 'amount': 1, 'type': 'expense',
        'transaction_date': date, 'created_at': '2025-01-01T00:00:00Z',
      };
      final file = {...empty, 'transactions': [row('valid', '2024-02-29'), row('bad', bad)]};
      final rejected = throwsA(isA<FormatException>()
          .having((e) => e.message, 'message', allOf(contains('거래일'), contains(bad))));
      expect(() => BackupFormat.decode(bytes(jsonEncode(file))), rejected);
      await expectLater(store.importBackup(file), rejected);
      expect(await store.exportBackup()..remove('exported_at'), empty);
    }
  });

  test('legacy leap overflow agrees in list, sums and CSV, with restorable backup', () async {
    final original = await store.createTransaction(
      categoryId: 'sys-01', amount: 1, type: 'expense',
      transactionDate: '20250229T00:00:00+09:00', memo: '기존 메모',
    );
    final id = original['id'] as String;
    final listed = Transaction.fromJson((await store.transactionById(id))!);
    expect(listed.transactionDate, DateTime(2025, 2, 28));
    expect((await store.summary(year: 2025, month: 2))['expense'], 1);
    expect((await store.summary(year: 2025, month: 3))['expense'], 0);
    expect(await store.exportTransactionsCsv(), contains('\n2025-02-28,'));
    final backup = BackupFormat.decode(BackupFormat.encode(await store.exportBackup()));
    final exported = (backup['transactions'] as List).single;
    expect(exported['transaction_date'], '2025-02-28');
    expect(exported['memo'], '기존 메모');
    expect((await store.transactionById(id))!['transaction_date'], original['transaction_date']);
    await store.updateTransaction(
      id, expected: listed, categoryId: 'sys-01', amount: 1,
      type: 'expense', transactionDate: '2025-03-03', memo: '기존 메모',
    );
    expect((await store.summary(year: 2025, month: 3))['expense'], 1);
    await store.resetForTest();
    expect(await store.importBackup(backup), 1);
    expect((await store.transactionById(id))!['transaction_date'], '2025-02-28');
  });

  test('sheet already rejects impossible days but accepts leap day', () {
    final rows = LedgerImport.parse(bytes(
      '날짜,이름,금액,방향\n'
      '2025-02-29,가상,100,보냄\n2025-04-31,가상,100,보냄\n'
      '2024-02-29,가상,100,보냄\n',
    ), 'csv', [], {});
    expect(rows.take(2).map((row) => row.error), everyElement(contains('실제 날짜')));
    expect(rows.last.key?.date, '2024-02-29');
  });
}
