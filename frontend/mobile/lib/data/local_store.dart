import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:sqflite/sqflite.dart';

import '../models/analytics.dart';
import '../models/transaction.dart' as model;
import 'backup_format.dart';
import 'ledger_import.dart';
import 'ledger_date.dart';
import 'ledger_import_undo.dart';
import 'visible_text.dart';
import 'web_db_factory.dart';

class RecordEditConflict implements Exception {
  const RecordEditConflict({required this.deleted});
  final bool deleted;
}

class BackupRestoreConflict implements Exception {
  const BackupRestoreConflict();
}

class LedgerPreviewConflict implements Exception {
  const LedgerPreviewConflict();
}

class LedgerSnapshot {
  const LedgerSnapshot._(this._rows);

  final Map<LedgerMatch, Map<String, Map<String, Object?>>> _rows;

  Set<LedgerKey> get keys => {
    for (final matches in _rows.values)
      for (final row in matches.values) ledgerKeyFromRow(row),
  };

  LedgerConfirmation confirm(
    List<ImportRow> rows,
    Set<int> approvedSimilar,
  ) {
    final seen = keys;
    final amounts = ledgerAmounts(seen);
    final expected = <LedgerMatch, Map<String, Map<String, Object?>>>{};
    final approved = <_ApprovedLedgerRow>[];
    var invalid = 0, skipped = 0;
    for (final row in rows) {
      final key = row.key;
      if (row.error != null || key == null) {
        invalid++;
        continue;
      }
      final match = ledgerMatch(key);
      final duplicate = !seen.add(key);
      final similar = duplicate ? const <double>{} : amounts[match] ?? const <double>{};
      if (row.duplicate != duplicate || !setEquals(row.similarAmounts, similar)) {
        throw const LedgerPreviewConflict();
      }
      expected[match] = _rows[match] ?? const {};
      if (duplicate) {
        skipped++;
      } else if (similar.isEmpty || approvedSimilar.contains(row.number)) {
        approved.add((
          key: key, categoryId: row.categoryId!, person: row.person,
          memo: row.memo, relation: row.relation,
        ));
      }
    }
    return LedgerConfirmation._(List.unmodifiable(approved), expected, skipped, invalid);
  }
}

typedef _ApprovedLedgerRow = ({
  LedgerKey key, String categoryId, String person, String memo, String relation,
});

class LedgerConfirmation {
  const LedgerConfirmation._(this._approved, this._expected, this._skipped, this._invalid);

  final List<_ApprovedLedgerRow> _approved;
  final Map<LedgerMatch, Map<String, Map<String, Object?>>> _expected;
  final int _skipped;
  final int _invalid;

  int get count => _approved.length;
}

class LedgerUndoPreview {
  const LedgerUndoPreview._(this.count, this._entry, this._ledger);
  final int count;
  final Map<String, Object?> _entry;
  final String _ledger;
}

class BackupPreview {
  const BackupPreview._(this.added, this.overwritten, this.addsMetadata, this._state);

  final int added;
  final int overwritten;
  final bool addsMetadata;
  final Map<String, Map<String, Object?>> _state;
  String? get currentProfile => _state['profile:local-user']?['name'] as String?;
}

/// 로컬 우선 모드(APP_MODE=local)의 데이터 저장소 (기기 내 SQLite).
///
/// 모든 메서드는 **백엔드 API 응답과 동일한 JSON 형태(Map)** 를 반환한다.
/// 덕분에:
/// - 프로바이더/모델/화면 코드가 서버 모드와 완전히 동일하게 동작하고,
/// - 향후 서버 도입 시 이 DB 내용을 그대로 API로 업로드(마이그레이션)할 수 있다.
///
/// 스키마도 백엔드 모델(User/Transaction/Category/Relationship)과 필드 호환.
class LocalStore {
  LocalStore._();

  static final LocalStore instance = LocalStore._();

  static const String _dbName = 'sangbusangjo_local.db';
  static const String localUserId = 'local-user';

  /// 테스트에서 인메모리 DB 경로로 교체하기 위한 후크.
  static String? overridePathForTest;

  static final Random _rand = Random();

  Database? _db;

  Future<Database> get _database async => _db ??= await _open();

  /// 테스트 전용: 연결을 닫아 다음 접근 시 새 DB를 열게 한다.
  Future<void> resetForTest() async {
    await _db?.close();
    _db = null;
  }

  Future<Database> _open() async {
    final webFactory = webDatabaseFactory();
    if (webFactory != null && overridePathForTest == null) {
      return webFactory.openDatabase(
        _dbName,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: _onCreate,
        ),
      );
    }
    final path = overridePathForTest ?? p.join(await getDatabasesPath(), _dbName);
    return openDatabase(
      path,
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE profile (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('income','expense')),
        icon TEXT,
        color TEXT,
        is_system INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        category_id TEXT NOT NULL REFERENCES categories(id),
        amount REAL NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('income','expense')),
        transaction_date TEXT NOT NULL,
        counterparty_name TEXT,
        memo TEXT,
        event_type TEXT,
        created_at TEXT NOT NULL
      )''');
    await db.execute(
        'CREATE INDEX idx_tx_date ON transactions(transaction_date)');
    await db.execute(
        'CREATE INDEX idx_tx_counterparty ON transactions(counterparty_name)');
    await db.execute('''
      CREATE TABLE relationships (
        id TEXT PRIMARY KEY,
        counterparty_name TEXT NOT NULL UNIQUE,
        relationship_type TEXT,
        notes TEXT,
        created_at TEXT NOT NULL
      )''');
    await _seedCategories(db);
  }

  /// 백엔드 `app/db/seed.py` 의 시스템 카테고리 15개와 동일 (이름/유형/아이콘/색).
  Future<void> _seedCategories(Database db) async {
    const seeds = [
      ['sys-01', '결혼 축의금', 'expense', '💍', '#FF6B9D'],
      ['sys-02', '장례 조의금', 'expense', '🕯️', '#6B7280'],
      ['sys-03', '돌잔치', 'expense', '🎂', '#F59E0B'],
      ['sys-04', '생일 선물', 'expense', '🎁', '#8B5CF6'],
      ['sys-05', '집들이 선물', 'expense', '🏠', '#10B981'],
      ['sys-06', '계모임', 'expense', '🤝', '#3B82F6'],
      ['sys-07', '동창회비', 'expense', '🎓', '#6366F1'],
      ['sys-08', '회식', 'expense', '🍽️', '#EF4444'],
      ['sys-09', '빌려준 돈', 'expense', '💸', '#F97316'],
      ['sys-10', '결혼 축의금 수령', 'income', '💍', '#FF6B9D'],
      ['sys-11', '생일 용돈', 'income', '🎂', '#F59E0B'],
      ['sys-12', '계모임 수령', 'income', '🤝', '#3B82F6'],
      ['sys-13', '빌려준 돈 회수', 'income', '💰', '#10B981'],
      ['sys-14', '기타 지출', 'expense', '📦', '#9CA3AF'],
      ['sys-15', '기타 수입', 'income', '📦', '#9CA3AF'],
    ];
    final batch = db.batch();
    for (final s in seeds) {
      batch.insert('categories', {
        'id': s[0],
        'name': s[1],
        'type': s[2],
        'icon': s[3],
        'color': s[4],
        'is_system': 1,
      });
    }
    await batch.commit(noResult: true);
  }

  static String _newId() {
    final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final r = _rand.nextInt(1 << 20).toRadixString(36);
    return '$t-$r';
  }

  static String _nowIso() => DateTime.now().toIso8601String();

  static String? _emptyToNull(String? s) {
    final text = s == null ? '' : visibleText(s);
    return text.isEmpty ? null : text;
  }

  // ── 프로필 (로컬 "계정") ────────────────────────────────────────────────

  Future<bool> hasProfile() async => (await getProfile()) != null;

  /// User 모델 JSON 형태로 반환. 없으면 null.
  Future<Map<String, dynamic>?> getProfile() async {
    final db = await _database;
    final rows = await db.query('profile', limit: 1);
    if (rows.isEmpty) return null;
    return _profileJson(rows.first);
  }

  Future<Map<String, dynamic>> createProfile(String name) async {
    final db = await _database;
    final row = {
      'id': localUserId,
      'name': name.trim(),
      'created_at': _nowIso(),
    };
    await db.insert('profile', row,
        conflictAlgorithm: ConflictAlgorithm.replace);
    return _profileJson(row);
  }

  Map<String, dynamic> _profileJson(Map<String, Object?> row) => {
        'id': row['id'],
        'email': 'local@device',
        'username': row['name'],
        'full_name': row['name'],
        'phone': null,
        'is_active': true,
        'created_at': row['created_at'],
      };

  // ── 카테고리 ──────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> listCategories() async {
    final db = await _database;
    final rows = await db.query('categories', orderBy: 'rowid');
    return rows
        .map((r) => <String, dynamic>{
              'id': r['id'],
              'name': r['name'],
              'type': r['type'],
              'icon': r['icon'],
              'color': r['color'],
              'is_system': (r['is_system'] as int) == 1,
            })
        .toList();
  }

  // ── 거래 ─────────────────────────────────────────────────────────────

  Future<bool> hasTransactions() async {
    final db = await _database;
    return (await db.rawQuery('SELECT 1 FROM transactions LIMIT 1')).isNotEmpty;
  }

  Future<Map<String, dynamic>> listTransactions({
    int skip = 0,
    int limit = 20,
    String? type,
  }) async {
    final db = await _database;
    final where = type != null ? 'WHERE type = ?' : '';
    final args = type != null ? [type] : <Object>[];
    final rows = await db.rawQuery(
      'SELECT * FROM transactions $where '
      'ORDER BY ${ledgerDayOrderSql(ledgerDateSql('transaction_date'))} DESC, '
      'created_at DESC, id ASC LIMIT ? OFFSET ?',
      [...args, limit, skip],
    );
    final total = Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM transactions $where', args)) ??
        0;
    return {
      'items': rows.map(_transactionJson).toList(),
      'total': total,
    };
  }

  Future<Map<String, dynamic>> createTransaction({
    required String categoryId,
    required double amount,
    required String type,
    required String transactionDate,
    String? counterpartyName,
    String? memo,
    String? eventType,
  }) async {
    final db = await _database;
    final cp = _emptyToNull(counterpartyName);
    final row = {
      'id': _newId(),
      'category_id': categoryId,
      'amount': amount,
      'type': type,
      'transaction_date': transactionDate,
      'counterparty_name': cp,
      'memo': _emptyToNull(memo),
      'event_type': _emptyToNull(eventType),
      'created_at': _nowIso(),
    };
    await db.transaction((txn) async {
      await txn.insert('transactions', row);
      await _ensureTransactionPerson(txn, cp);
    });
    return _transactionJson(row);
  }

  Future<void> updateTransaction(
    String id, {
    model.Transaction? expected,
    required String categoryId,
    required double amount,
    required String type,
    required String transactionDate,
    String? counterpartyName,
    String? memo,
    String? eventType,
  }) async {
    final db = await _database;
    final name = _emptyToNull(counterpartyName);
    await db.transaction((txn) async {
      if (expected != null) {
        final row = await _transactionById(txn, id);
        if (row == null) throw const RecordEditConflict(deleted: true);
        final current = model.Transaction.fromJson(row);
        if ((
          current.id, current.categoryId, current.amount, current.type,
          current.transactionDate, current.counterpartyName, current.memo,
          current.storedTransactionDate,
          current.eventType, current.createdAt,
        ) != (
          expected.id, expected.categoryId, expected.amount, expected.type,
          expected.transactionDate, expected.counterpartyName, expected.memo,
          expected.storedTransactionDate ?? current.storedTransactionDate,
          expected.eventType, expected.createdAt,
        )) {
          throw const RecordEditConflict(deleted: false);
        }
      }
      final updated = await txn.update(
        'transactions',
        {
          'category_id': categoryId,
          'amount': amount,
          'type': type,
          'transaction_date': transactionDate,
          'counterparty_name': name,
          'memo': _emptyToNull(memo),
          'event_type': _emptyToNull(eventType),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (updated != 1) throw const RecordEditConflict(deleted: true);
      await _ensureTransactionPerson(txn, name);
    });
  }

  Future<Map<String, dynamic>?> transactionById(String id) async =>
      _transactionById(await _database, id);

  Future<Map<String, dynamic>?> _transactionById(DatabaseExecutor db, String id) async {
    final rows = await db.query('transactions', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _transactionJson(rows.single);
  }

  Future<void> _ensureTransactionPerson(DatabaseExecutor txn, String? name) async {
    if (name == null) return;
    await txn.rawInsert(
      'INSERT OR IGNORE INTO relationships (id, counterparty_name, created_at) VALUES (?, ?, ?)',
      [_newId(), name, _nowIso()],
    );
  }

  Future<void> deleteTransaction(String id) async {
    final db = await _database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  Future<Set<LedgerKey>> existingLedgerKeys() async =>
      (await ledgerSnapshot()).keys;

  Future<LedgerSnapshot> ledgerSnapshot() async =>
      LedgerSnapshot._(await _ledgerComparison(await _database));

  Future<Map<LedgerMatch, Map<String, Map<String, Object?>>>> _ledgerComparison(
    DatabaseExecutor db, {Set<LedgerMatch>? scope}
  ) async {
    final result = <LedgerMatch, Map<String, Map<String, Object?>>>{};
    for (final row in await db.query('transactions')) {
      final match = ledgerMatch(ledgerKeyFromRow(row));
      if (scope == null || scope.contains(match)) {
        (result[match] ??= {})[row['id'] as String] = row;
      }
    }
    return result;
  }

  Future<({int added, int skipped, int invalid})> importLedger(
    LedgerConfirmation confirmation,
  ) async {
    final db = await _database;
    return db.transaction((txn) async {
      final current = await _ledgerComparison(txn,
        scope: confirmation._expected.keys.toSet());
      for (final MapEntry(key: match, value: expected)
          in confirmation._expected.entries) {
        final actual = current[match] ?? const {};
        if (actual.length != expected.length ||
            expected.entries.any((e) => !mapEquals(e.value, actual[e.key]))) {
          throw const LedgerPreviewConflict();
        }
      }
      final batch = txn.batch();
      final transactionIds = <String>[];
      final relationships = <({String id, String? type})>[];
      for (final row in confirmation._approved) {
        final key = row.key;
        final now = _nowIso();
        final id = _newId();
        transactionIds.add(id);
        batch.insert('transactions', {
          'id': id, 'category_id': row.categoryId, 'amount': key.amount,
          'type': key.direction, 'transaction_date': key.date,
          'counterparty_name': _emptyToNull(row.person),
          'memo': _emptyToNull(row.memo), 'created_at': now,
        });
        if (row.person.isNotEmpty) {
          final relationshipId = _newId();
          relationships.add((
            id: relationshipId,
            type: _emptyToNull(row.relation),
          ));
          batch.insert('relationships', {
            'id': relationshipId, 'counterparty_name': row.person,
            'relationship_type': _emptyToNull(row.relation), 'created_at': now,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
      if (transactionIds.isNotEmpty) {
        await createLedgerImportUndo(txn);
        await saveLedgerImportUndo(txn, (
          backup: jsonEncode(await _exportBackup(txn)),
          transactions: transactionIds,
          relationships: relationships,
        ));
      }
      await batch.commit(noResult: true);
      return (
        added: confirmation.count,
        skipped: confirmation._skipped,
        invalid: confirmation._invalid,
      );
    });
  }

  Future<bool> hasLedgerImportUndo() async =>
      ledgerImportUndoAvailable(await _database);

  Future<LedgerUndoPreview?> previewLedgerUndo() async {
    final db = await _database;
    return db.transaction((txn) async {
      final entry = await readLedgerImportUndo(txn);
      if (entry == null) return null;
      final ids = (jsonDecode(entry['transaction_ids']! as String) as List).toSet();
      final ledger = await _exportBackup(txn)..remove('exported_at');
      final count = (ledger['transactions'] as List)
          .where((row) => ids.contains(row['id'])).length;
      return LedgerUndoPreview._(count, entry, jsonEncode(ledger));
    });
  }

  Future<int> undoLedgerImport({LedgerUndoPreview? expected}) async {
    final db = await _database;
    return db.transaction((txn) async {
      if (expected != null) {
        final entry = await readLedgerImportUndo(txn);
        final ledger = await _exportBackup(txn)..remove('exported_at');
        if (!mapEquals(entry, expected._entry) ||
            jsonEncode(ledger) != expected._ledger) {
          throw const LedgerPreviewConflict();
        }
      }
      return consumeLedgerImportUndo(txn);
    });
  }

  Map<String, dynamic> _transactionJson(Map<String, Object?> r) => {
        'id': r['id'],
        'user_id': localUserId,
        'category_id': r['category_id'],
        'amount': r['amount'],
        'type': r['type'],
        'transaction_date': r['transaction_date'],
        'counterparty_name': r['counterparty_name'],
        'memo': r['memo'],
        'event_type': r['event_type'],
        'created_at': r['created_at'],
      };

  // ── 관계 (상대방별 집계) ──────────────────────────────────────────────

  static final String _relationshipSelect = '''
    SELECT r.id, r.counterparty_name, r.relationship_type, r.notes, r.created_at,
           COALESCE(SUM(CASE WHEN t.type = 'expense' THEN t.amount END), 0) AS total_given,
           COALESCE(SUM(CASE WHEN t.type = 'income' THEN t.amount END), 0) AS total_received,
           (SELECT ${ledgerDateSql('recent.transaction_date')}
            FROM transactions recent
            WHERE recent.counterparty_name = r.counterparty_name
            ORDER BY ${ledgerDayOrderSql(ledgerDateSql('recent.transaction_date'))} DESC
            LIMIT 1) AS last_transaction_date
    FROM relationships r
    LEFT JOIN transactions t ON t.counterparty_name = r.counterparty_name
  ''';

  Future<List<Map<String, dynamic>>> listRelationships({int limit = 50}) async {
    final db = await _database;
    final rows = await db.rawQuery(
      '$_relationshipSelect GROUP BY r.id '
      'ORDER BY last_transaction_date IS NULL, '
      '${ledgerDayOrderSql('last_transaction_date')} DESC, r.created_at DESC '
      'LIMIT ?',
      [limit],
    );
    return rows.map(_relationshipJson).toList();
  }

  Future<Map<String, dynamic>> createRelationship({
    required String counterpartyName,
    String? relationshipType,
    String? notes,
  }) async {
    final name = visibleText(counterpartyName);
    if (name.isEmpty) throw const FormatException('이름에 보이는 글자가 없어요.');
    final db = await _database;
    final id = _newId();
    // 중복 이름이면 UNIQUE 제약으로 예외 발생 → 프로바이더가 실패 처리 (백엔드 400과 동일한 효과)
    await db.insert('relationships', {
      'id': id,
      'counterparty_name': name,
      'relationship_type': _emptyToNull(relationshipType),
      'notes': _emptyToNull(notes),
      'created_at': _nowIso(),
    });
    return (await _getRelationship(id))!;
  }

  Future<Map<String, dynamic>> updateRelationship(
    String id, {
    String? relationshipType,
    String? notes,
  }) async {
    final db = await _database;
    await db.update(
      'relationships',
      {'relationship_type': relationshipType, 'notes': notes},
      where: 'id = ?',
      whereArgs: [id],
    );
    return (await _getRelationship(id))!;
  }

  Future<Map<String, dynamic>?> _getRelationship(String id) async {
    final db = await _database;
    final rows = await db.rawQuery(
        '$_relationshipSelect WHERE r.id = ? GROUP BY r.id', [id]);
    if (rows.isEmpty) return null;
    return _relationshipJson(rows.first);
  }

  Map<String, dynamic> _relationshipJson(Map<String, Object?> r) {
    final given = (r['total_given'] as num).toDouble();
    final received = (r['total_received'] as num).toDouble();
    return {
      'id': r['id'],
      'user_id': localUserId,
      'counterparty_name': r['counterparty_name'],
      'counterparty_id': null,
      'relationship_type': r['relationship_type'],
      'notes': r['notes'],
      'total_given': given,
      'total_received': received,
      'balance': given - received,
      'last_transaction_date': r['last_transaction_date'],
      'created_at': r['created_at'],
    };
  }

  // ── 분석 ─────────────────────────────────────────────────────────────

  /// 월별 요약. 백엔드 `/analytics/summary` 응답과 동일한 형태.
  Future<Map<String, dynamic>> summary({int? year, int? month}) async {
    final now = DateTime.now();
    final y = year ?? now.year;
    final m = month ?? now.month;
    final ym = '$y-${m.toString().padLeft(2, '0')}';
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT
        type, counterparty_name, amount
      FROM transactions
      WHERE ${ledgerMonthKeySql(ledgerDateSql('transaction_date'))} = ?
    ''', [ym]);
    final received = rows.where((row) => row['type'] == 'income').toList();
    final sent = rows.where((row) => row['type'] == 'expense').toList();
    double total(List<Map<String, Object?>> entries) =>
        entries.fold(0.0, (sum, row) => sum + (row['amount'] as num));
    final income = total(received);
    final expense = total(sent);
    return {
      'year': y,
      'month': m,
      'income': income,
      'expense': expense,
      'balance': income - expense,
      'income_count': received.length,
      'expense_count': sent.length,
      'received_people': MonthPeople.summarize(received),
      'sent_people': MonthPeople.summarize(sent),
    };
  }

  /// 최근 N개월 트렌드 (과거→현재 순). `/analytics/trends` 형태.
  Future<Map<String, dynamic>> trends({int months = 6}) async {
    final now = DateTime.now();
    final monthKeys = List.generate(months, (i) {
      final d = DateTime(now.year, now.month - (months - 1 - i));
      return (
        year: d.year,
        month: d.month,
        ym: '${d.year}-${d.month.toString().padLeft(2, '0')}'
      );
    });
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT ${ledgerMonthKeySql(ledgerDateSql('transaction_date'))} AS ym,
        COALESCE(SUM(CASE WHEN type = 'income' THEN amount END), 0) AS income,
        COALESCE(SUM(CASE WHEN type = 'expense' THEN amount END), 0) AS expense
      FROM transactions
      WHERE ${ledgerDayOrderSql(ledgerDateSql('transaction_date'))} >= ?
      GROUP BY ym
    ''', [monthKeys.first.year * 10000 + monthKeys.first.month * 100 + 1]);
    final byYm = {for (final r in rows) r['ym'] as String: r};
    return {
      'trends': monthKeys.map((k) {
        final r = byYm[k.ym];
        return {
          'year': k.year,
          'month': k.month,
          'income': r == null ? 0.0 : (r['income'] as num).toDouble(),
          'expense': r == null ? 0.0 : (r['expense'] as num).toDouble(),
        };
      }).toList(),
    };
  }

  /// 카테고리별 통계. `/analytics/by-category` 형태.
  Future<Map<String, dynamic>> byCategory({
    int? year,
    int? month,
    String type = 'expense',
  }) async {
    final now = DateTime.now();
    final y = year ?? now.year;
    final ym = month != null
        ? '$y-${month.toString().padLeft(2, '0')}'
        : null;
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT c.id, c.name, c.color,
             COALESCE(SUM(t.amount), 0) AS "total",
             COUNT(t.id) AS "count"
      FROM transactions t
      JOIN categories c ON c.id = t.category_id
      WHERE t.type = ?
         AND ${ym == null
            ? ledgerYearSql(ledgerDateSql('t.transaction_date'))
            : ledgerMonthKeySql(ledgerDateSql('t.transaction_date'))} = ?
      GROUP BY c.id
      ORDER BY "total" DESC
    ''', [type, ym ?? y]);
    final grand = rows.fold<double>(
        0, (acc, r) => acc + (r['total'] as num).toDouble());
    return {
      'categories': rows.map((r) {
        final total = (r['total'] as num).toDouble();
        return {
          'id': r['id'],
          'name': r['name'],
          'color': r['color'],
          'total': total,
          'count': (r['count'] as num).toInt(),
          'ratio': grand == 0 ? 0.0 : total / grand,
        };
      }).toList(),
      'total': grand,
    };
  }

  // ── 백업 / 내보내기 / 가져오기 ─────────────────────────────────────────

  /// 전체 로컬 데이터를 JSON 직렬화 가능한 Map으로 내보낸다 (백업용).
  /// 사용자 정의 카테고리만 포함(시스템 15종은 DB 생성 시 자동 시드됨).
  Future<Map<String, dynamic>> exportBackup() async =>
      (await _database).transaction((txn) async {
        final data = await _exportBackup(txn);
        final rows = data['transactions'] as List<Map<String, Object?>>;
        data['transactions'] = [
          for (final row in rows)
            if (row['transaction_date'] case final String date
                when !hasValidLedgerDay(date))
              {...row, 'transaction_date': ledgerDateText(date)}
            else
              row,
        ];
        return data;
      });

  Future<Map<String, dynamic>> _exportBackup(DatabaseExecutor db) async {
    return {
      'app': 'sangbu-sangjo',
      'schema': 1,
      'exported_at': _nowIso(),
      'profile': await db.query('profile'),
      'categories': await db.query('categories', where: 'is_system = 0'),
      'transactions': await db.query('transactions'),
      'relationships': await db.query('relationships'),
    };
  }

  /// 백업의 기록 ID로 추가 및 덮어쓰기 예정 건수를 확인한다.
  Future<({int added, int overwritten})> previewBackup(
    Map<String, dynamic> data,
  ) async {
    final preview = await prepareBackupRestore(data);
    return (added: preview.added, overwritten: preview.overwritten);
  }

  Future<BackupPreview> prepareBackupRestore(Map<String, dynamic> data) async {
    BackupFormat.validate(data);
    final db = await _database;
    return db.transaction((txn) async {
      final state = await _backupState(txn, data);
      final overwritten = state.keys.where((key) => key.startsWith('transactions:')).length;
      final addsMetadata =
          (data['categories'] as List).any((row) => !state.containsKey('categories:${row['id']}')) ||
          (data['relationships'] as List).any((row) =>
              !state.containsKey('relationships:${row['id']}') &&
              !state.containsKey('relationships:counterparty_name:${row['counterparty_name']}'));
      return BackupPreview._(
        (data['transactions'] as List).length - overwritten, overwritten, addsMetadata, state,
      );
    });
  }

  Future<Map<String, Map<String, Object?>>> _backupState(
    DatabaseExecutor txn, Map<String, dynamic> data,
  ) async {
    final state = <String, Map<String, Object?>>{};
    Future<void> capture(String table, String column, List<String> ids) async {
      for (var i = 0; i < ids.length; i += 400) {
        final group = ids.skip(i).take(400).toList();
        final rows = await txn.query(table,
          where: '$column IN (${List.filled(group.length, '?').join(',')})',
          whereArgs: group,
        );
        for (final row in rows) {
          state['$table:${column == 'id' ? '' : '$column:'}${row[column]}'] = row;
        }
      }
    }

    List<String> values(String table, String column) => [
      for (final row in data[table] as List) (row as Map)[column] as String,
    ];
    await capture('profile', 'id', [localUserId]);
    for (final table in ['categories', 'relationships', 'transactions']) {
      final ids = values(table, 'id').toSet();
      if (table == 'categories') ids.addAll(values('transactions', 'category_id'));
      await capture(table, 'id', ids.toList());
    }
    await capture('relationships', 'counterparty_name',
      values('relationships', 'counterparty_name'),
    );
    return state;
  }

  /// 백업 Map을 로컬 DB에 복원한다. 반환값 = 복원된 거래 수.
  /// 멱등: 재설치 후 빈 DB 복원 + 기존 DB 병합 모두 안전.
  ///   - profile/transactions: id 기준 replace (재-import 시 중복 없음)
  ///   - categories/relationships: 충돌 시 ignore (기존 항목 유지)
  Future<int> importBackup(
    Map<String, dynamic> data, {
    BackupPreview? expected,
    bool preserveExistingTransactions = false,
  }) async {
    if (preserveExistingTransactions && expected == null) {
      throw ArgumentError('Preserving existing transactions requires a preview.');
    }
    BackupFormat.validate(data);
    final db = await _database;
    var restored = 0;
    await db.transaction((txn) async {
      if (expected != null) {
        final state = await _backupState(txn, data);
        if (state.length != expected._state.length ||
            state.entries.any((entry) => !mapEquals(entry.value, expected._state[entry.key]))) {
          throw const BackupRestoreConflict();
        }
      }
      for (final p in (data['profile'] as List? ?? const [])) {
        await txn.insert('profile', Map<String, Object?>.from(p as Map),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      // 카테고리 → 관계 → 거래 순서 (거래의 category_id FK 보장)
      for (final c in (data['categories'] as List? ?? const [])) {
        await txn.insert('categories', Map<String, Object?>.from(c as Map),
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final r in (data['relationships'] as List? ?? const [])) {
        await txn.insert('relationships', Map<String, Object?>.from(r as Map),
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final t in (data['transactions'] as List? ?? const [])) {
        if (preserveExistingTransactions &&
            expected!._state.containsKey('transactions:${t['id']}')) {
          continue;
        }
        await txn.insert('transactions', Map<String, Object?>.from(t as Map),
            conflictAlgorithm: ConflictAlgorithm.replace);
        restored++;
      }
    });
    return restored;
  }

  /// 거래 내역을 CSV 문자열로 내보낸다 (엑셀용, 헤더 한국어).
  Future<String> exportTransactionsCsv() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT t.transaction_date, t.type, t.amount, t.counterparty_name,
             c.id AS category_id, c.is_system, c.name AS category, t.event_type, t.memo
      FROM transactions t
      LEFT JOIN categories c ON c.id = t.category_id
      ORDER BY ${ledgerDayOrderSql(ledgerDateSql('t.transaction_date'))} DESC,
               t.created_at DESC, t.id ASC
    ''');
    final buf = StringBuffer()
      ..writeln('날짜,마음의방향,금액,함께한사람,분류,경조사,메모');
    for (final r in rows) {
      buf.writeln([
        ledgerDateText(r['transaction_date'] as String),
        r['type'] == 'income' ? '받은 마음' : '보낸 마음',
        r['amount'],
        r['counterparty_name'],
        r['is_system'] == 1 && r['category_id'] == 'sys-14'
            ? '기타 보낸 마음'
            : r['is_system'] == 1 && r['category_id'] == 'sys-15'
                ? '기타 받은 마음'
                : r['category'],
        r['event_type'],
        r['memo'],
      ].map(spreadsheetCsvCell).join(','));
    }
    return buf.toString();
  }

}
