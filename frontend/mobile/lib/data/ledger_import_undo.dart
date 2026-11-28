import 'dart:convert';

import 'package:sqflite/sqflite.dart';

const _table = 'ledger_import_undo';

typedef LedgerImportUndo = ({
  String backup,
  List<String> transactions,
  List<String> relationships,
});

Future<void> createLedgerImportUndo(DatabaseExecutor db) => db.execute('''
  CREATE TABLE IF NOT EXISTS $_table (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    backup TEXT NOT NULL,
    transaction_ids TEXT NOT NULL,
    relationship_ids TEXT NOT NULL
  )''');

Future<void> saveLedgerImportUndo(
  Transaction txn,
  LedgerImportUndo undo,
) async {
  await txn.insert(_table, {
    'id': 1,
    'backup': undo.backup,
    'transaction_ids': jsonEncode(undo.transactions),
    'relationship_ids': jsonEncode(undo.relationships),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<bool> _hasUndoTable(DatabaseExecutor db) async => (await db.rawQuery(
  "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
  [_table],
)).isNotEmpty;

Future<bool> ledgerImportUndoAvailable(Database db) async =>
    await _hasUndoTable(db) &&
    (await db.query(_table, columns: ['id'], limit: 1)).isNotEmpty;

Future<int> consumeLedgerImportUndo(Transaction txn) async {
  if (!await _hasUndoTable(txn)) return 0;
  final entries = await txn.query(
    _table,
    columns: ['transaction_ids', 'relationship_ids'],
    limit: 1,
  );
  final entry = entries.singleOrNull;
  if (entry == null) return 0;
  final transactionIds = List<String>.from(
    jsonDecode(entry['transaction_ids'] as String) as List,
  );
  final relationshipIds = List<String>.from(
    jsonDecode(entry['relationship_ids'] as String) as List,
  );
  var removed = 0;
  // Batch SQL parameter counts stay below the SQLite minimum variable limit.
  const chunk = 250;
  for (var i = 0; i < transactionIds.length; i += chunk) {
    final ids = transactionIds.skip(i).take(chunk).toList();
    removed += await txn.delete(
      'transactions',
      where: 'id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
  }
  for (var i = 0; i < relationshipIds.length; i += chunk) {
    final ids = relationshipIds.skip(i).take(chunk).toList();
    await txn.delete(
      'relationships',
      where:
          '''
        id IN (${List.filled(ids.length, '?').join(',')})
        AND relationship_type IS NULL AND notes IS NULL
        AND NOT EXISTS (
          SELECT 1 FROM transactions
          WHERE transactions.counterparty_name = relationships.counterparty_name
        )''',
      whereArgs: ids,
    );
  }
  await txn.delete(_table);
  return removed;
}
