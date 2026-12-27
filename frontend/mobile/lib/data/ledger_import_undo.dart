import 'dart:convert';

import 'package:sqflite/sqflite.dart';

const _table = 'ledger_import_undo';

/// People created by the import are remembered with the relationship type the
/// import gave them, so a type the user changed afterwards is kept.
typedef LedgerImportUndo = ({
  String backup,
  List<String> transactions,
  List<({String id, String? type})> relationships,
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
    'relationship_ids': jsonEncode([
      for (final person in undo.relationships)
        {'id': person.id, 'type': person.type},
    ]),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<bool> _hasUndoTable(DatabaseExecutor db) async => (await db.rawQuery(
  "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
  [_table],
)).isNotEmpty;

Future<bool> ledgerImportUndoAvailable(Database db) async =>
    await readLedgerImportUndo(db) != null;

Future<Map<String, Object?>?> readLedgerImportUndo(DatabaseExecutor db) async {
  if (!await _hasUndoTable(db)) return null;
  final entries = await db.query(
    _table, columns: ['transaction_ids', 'relationship_ids'], limit: 1,
  );
  return entries.singleOrNull;
}

Future<int> consumeLedgerImportUndo(Transaction txn) async {
  final entry = await readLedgerImportUndo(txn);
  if (entry == null) return 0;
  final transactionIds = List<String>.from(
    jsonDecode(entry['transaction_ids'] as String) as List,
  );
  // Older entries are plain ids of people created without a type.
  final byType = <String?, List<String>>{};
  for (final person
      in jsonDecode(entry['relationship_ids'] as String) as List) {
    final (id, type) = person is Map
        ? (person['id'] as String, person['type'] as String?)
        : (person as String, null);
    byType.putIfAbsent(type, () => []).add(id);
  }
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
  for (final MapEntry(key: type, value: relationshipIds) in byType.entries) {
    for (var i = 0; i < relationshipIds.length; i += chunk) {
      final ids = relationshipIds.skip(i).take(chunk).toList();
      await txn.delete(
        'relationships',
        where:
            '''
          id IN (${List.filled(ids.length, '?').join(',')})
          AND ${type == null ? 'relationship_type IS NULL' : 'relationship_type = ?'}
          AND notes IS NULL
          AND NOT EXISTS (
            SELECT 1 FROM transactions
            WHERE transactions.counterparty_name = relationships.counterparty_name
          )''',
        whereArgs: [...ids, ?type],
      );
    }
  }
  await txn.delete(_table);
  return removed;
}
