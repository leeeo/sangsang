import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/backup_qr.dart';
import 'package:sangbu_sangjo/data/ledger_import.dart';
import 'package:sangbu_sangjo/models/analytics.dart';
import 'package:sangbu_sangjo/models/category.dart';
import 'package:sangbu_sangjo/models/relationship.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sangbu_sangjo/models/user.dart';

/// LocalStore가 반환하는 JSON이 실제 모델 fromJson과 호환되는지,
/// 그리고 집계(관계/분석) 수치가 정확한지 검증한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
  });

  setUp(() async {
    // 인메모리 DB: 연결을 닫으면 초기화되므로 테스트마다 새로 연다.
    await LocalStore.instance.resetForTest();
  });

  final store = LocalStore.instance;

  test('sheet confirmation is invalidated when an unapproved comparison vanishes', () async {
    final comparison = await store.createTransaction(
      categoryId: 'sys-01', amount: 50000, type: 'expense',
      transactionDate: '2026-12-31', counterpartyName: '가상기존',
    );
    final snapshot = await store.ledgerSnapshot();
    final rows = LedgerImport.parse(Uint8List.fromList(utf8.encode(
      '날짜,이름,금액,방향\n'
      '2026-12-31,가상기존,100,보냄\n'
      '2026-12-31,새입력,10,받음\n',
    )), 'csv', (await store.listCategories()).map(Category.fromJson).toList(),
        snapshot.keys);
    expect(rows.first.similarAmounts, {50000.0});
    await store.deleteTransaction(comparison['id'] as String);
    await expectLater(store.importLedger(snapshot.confirm(rows, {})),
        throwsA(isA<LedgerPreviewConflict>()));
    expect((await store.exportBackup())['transactions'], isEmpty);
  });

  test('a transaction day is the day written, not the UTC day', () async {
    final row = await store.createTransaction(
      categoryId: 'sys-01', amount: 11.234, type: 'expense',
      transactionDate: '2024-02-29T00:00:00+09:00',
    );
    final date = Transaction.fromJson(row).transactionDate;
    expect((date.year, date.month, date.day), (2024, 2, 29));
    expect(await store.exportTransactionsCsv(), contains('\n2024-02-29,'));
    final endOfMonth = await store.createTransaction(
      categoryId: 'sys-01', amount: 12, type: 'expense',
      transactionDate: '2024-02-29T23:00:00-09:00',
    );
    final nextUtcDay = Transaction.fromJson(endOfMonth).transactionDate;
    expect((nextUtcDay.month, nextUtcDay.day), (2, 29));
    expect((await store.byCategory(year: 2024, month: 2))['total'], 23.234);
    expect((await store.byCategory(year: 2024, month: 3))['total'], 0);
  });

  test('a skipped exact duplicate is part of the frozen confirmation', () async {
    final duplicate = await store.createTransaction(
      categoryId: 'sys-01', amount: 100, type: 'expense',
      transactionDate: '2026-12-31', counterpartyName: '가상기존',
    );
    final snapshot = await store.ledgerSnapshot();
    final rows = LedgerImport.parse(Uint8List.fromList(utf8.encode(
      '날짜,이름,금액,방향\n'
      '2026-12-31,가상기존,100,보냄\n'
      '2026-12-31,새입력,10,받음\n',
    )), 'csv', (await store.listCategories()).map(Category.fromJson).toList(),
      snapshot.keys);
    expect(rows.first.duplicate, isTrue);
    final confirmation = snapshot.confirm(rows, {});
    expect(confirmation.count, 1);
    await store.deleteTransaction(duplicate['id'] as String);
    await expectLater(store.importLedger(confirmation),
        throwsA(isA<LedgerPreviewConflict>()));
    expect((await store.listTransactions())['total'], 0);
  });

  test('undo cannot replace the confirmed import batch with a later batch', () async {
    final categories = (await store.listCategories()).map(Category.fromJson).toList();
    Future<void> import(String name) async {
      final snapshot = await store.ledgerSnapshot();
      final bytes = Uint8List.fromList(utf8.encode(
        '날짜,이름,금액,방향\n2026-12-31,$name,100,받음\n',
      ));
      await store.importLedger(snapshot.confirm(
        LedgerImport.parse(bytes, 'csv', categories, snapshot.keys), {},
      ));
    }
    await import('가상 A');
    final preview = (await store.previewLedgerUndo())!;
    expect(preview.count, 1);
    await import('가상 B');
    await expectLater(store.undoLedgerImport(expected: preview),
      throwsA(isA<LedgerPreviewConflict>()));
    expect((await store.listTransactions())['total'], 2);
    expect(await store.undoLedgerImport(expected: await store.previewLedgerUndo()), 1);
    final rows = (await store.listTransactions())['items'] as List;
    expect(rows.single['counterparty_name'], '가상 A');
  });

  test('백업 한 파일의 중복 기록 ID는 쓰기 전에 거절한다', () async {
    await store.createTransaction(
      categoryId: 'sys-01', amount: 100, type: 'expense',
      transactionDate: '2026-12-26',
    );
    final before = await store.exportBackup();
    final row = Map<String, dynamic>.from((before['transactions'] as List).single);
    final duplicate = {...before, 'transactions': [row, {...row, 'amount': 200}]};
    await expectLater(store.importBackup(duplicate), throwsFormatException);
    expect((await store.exportBackup())['transactions'], before['transactions']);
  });

  test('1.1.10에서 저장 가능한 긴 메모도 잘리지 않고 백업 왕복한다', () async {
    final memo = '가' * 16385;
    await store.createTransaction(
      categoryId: 'sys-01', amount: 100, type: 'expense',
      transactionDate: '2026-12-26', memo: memo,
    );
    final decoded = BackupFormat.decode(BackupFormat.encode(await store.exportBackup()));
    await store.resetForTest();
    await store.importBackup(decoded);
    expect(((await store.listTransactions())['items'] as List).single['memo'], memo);
  });

  test('미리보기는 기록을 쓰지 않고, 저장 시점에 중복을 다시 확인한다', () async {
    final cats = (await store.listCategories()).map(Category.fromJson).toList();
    final bytes = Uint8List.fromList(utf8.encode(
      '${LedgerImport.template}2026-11-26,합성,500,받음,,\n'
      '2026-11-26,다른 사람,600,보냄,,\n2026-11-26,합성,0,받음,,',
    ));
    Future<LedgerConfirmation> preview() async {
      final snapshot = await store.ledgerSnapshot();
      return snapshot.confirm(LedgerImport.parse(bytes, 'csv', cats, snapshot.keys), {});
    }
    final stale = await preview();
    expect((await store.listTransactions())['total'], 0);
    await store.createTransaction(categoryId: 'sys-15', amount: 500,
      type: 'income', transactionDate: '2026-11-26', counterpartyName: '합성');
    await expectLater(store.importLedger(stale), throwsA(isA<LedgerPreviewConflict>()));
    final skip = await store.importLedger(await preview());
    expect(skip, (added: 1, skipped: 1, invalid: 1));
    final repeated = await store.importLedger(await preview());
    expect(repeated, (added: 0, skipped: 2, invalid: 1));
    expect((await store.listTransactions())['total'], 2);
    await store.createTransaction(categoryId: 'sys-15', amount: 700,
      type: 'income', transactionDate: '2026-11-27', counterpartyName: '다른 사람');
    expect(await store.hasLedgerImportUndo(), isTrue);
    expect(await store.undoLedgerImport(), 1);
    expect((await store.listTransactions())['total'], 2);
    expect(await store.hasLedgerImportUndo(), isFalse);
    expect(await store.undoLedgerImport(), 0);
  });

  String today() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  group('시드/카테고리', () {
    test('시스템 카테고리 15개가 시드되고 Category 모델로 파싱된다', () async {
      final raw = await store.listCategories();
      expect(raw.length, 15);
      final cats = raw.map(Category.fromJson).toList();
      expect(cats.where((c) => c.type == 'expense').length, 10);
      expect(cats.where((c) => c.type == 'income').length, 5);
      expect(cats.every((c) => c.isSystem), isTrue);
      expect(cats.first.name, '결혼 축의금');
    });
  });

  group('프로필', () {
    test('없으면 null, 생성 후 User 모델로 파싱된다', () async {
      expect(await store.hasProfile(), isFalse);
      await store.createProfile('  홍길동  ');
      final json = await store.getProfile();
      final user = User.fromJson(json!);
      expect(user.displayName, '홍길동');
      expect(user.isActive, isTrue);
    });
  });

  group('거래', () {
    test('edits all fields in place, survives backup and keeps overwrite semantics', () async {
      final current = await store.createTransaction(
        categoryId: 'sys-01', amount: 100000, type: 'expense',
        transactionDate: '2026-11-01', counterpartyName: '예시 원본',
        memo: '원본 메모', eventType: 'wedding',
      );
      for (var i = 0; i < 29; i++) {
        await store.createTransaction(
          categoryId: 'sys-01', amount: 30000, type: 'expense',
          transactionDate: '2026-11-01', counterpartyName: '예시 $i',
        );
      }
      final old = await store.exportBackup();
      final id = current['id'] as String;
      final updates = <Map<String, Object?>>[
        {'amount': 125000.0},
        {'transaction_date': '2026-12-01'},
        {'counterparty_name': '예시 수정'},
        {'type': 'income', 'category_id': 'sys-15'},
        {'category_id': 'sys-10'},
        {'memo': '수정 메모'},
        {'event_type': 'birthday'},
      ];
      var fields = current;
      for (final update in updates) {
        fields = {...fields, ...update};
        await store.updateTransaction(
          id,
          categoryId: fields['category_id'] as String,
          amount: fields['amount'] as double,
          type: fields['type'] as String,
          transactionDate: fields['transaction_date'] as String,
          counterpartyName: fields['counterparty_name'] as String?,
          memo: fields['memo'] as String?,
          eventType: fields['event_type'] as String?,
        );
        final listed = await store.listTransactions(limit: -1);
        expect(listed['total'], 30);
        expect((listed['items'] as List).singleWhere((r) => r['id'] == id), fields);
      }
      final moved = Relationship.fromJson((await store.listRelationships())
          .singleWhere((r) => r['counterparty_name'] == '예시 수정'));
      expect(moved.totalReceived, 125000);
      expect(moved.balance, -125000);
      final december = AnalyticsSummary.fromJson(await store.summary(
        year: 2026, month: 12,
      ));
      expect(december.income, 125000);
      expect(december.balance, 125000);
      final csv = await store.exportTransactionsCsv();
      expect(csv, contains('예시 수정'));
      expect(csv, contains('birthday,수정 메모'));
      final backup = jsonDecode(jsonEncode(await store.exportBackup()))
          as Map<String, dynamic>;
      final qr = BackupQrReceiver();
      Uint8List? transferred;
      for (final frame in BackupQr.encode(BackupFormat.encode(backup))) {
        transferred = qr.accept(frame);
      }
      expect(BackupFormat.decode(transferred!), backup);
      await store.resetForTest();
      await store.importBackup(backup);
      Future<Map<String, dynamic>> readEdited() async {
        final listed = await store.listTransactions(limit: -1);
        expect(listed['total'], 30);
        return (listed['items'] as List).singleWhere((r) => r['id'] == id)
            as Map<String, dynamic>;
      }
      expect(await readEdited(), fields);
      expect(await store.previewBackup(old), (added: 0, overwritten: 30));
      await store.importBackup(old);
      expect(await readEdited(), current);
    });

    test('생성 → 목록/총계, Transaction 모델 파싱, 빈 문자열은 null 처리', () async {
      await store.createTransaction(
        categoryId: 'sys-01',
        amount: 100000,
        type: 'expense',
        transactionDate: today(),
        counterpartyName: '김민수',
        memo: '',
        eventType: '',
      );
      final list = await store.listTransactions();
      expect(list['total'], 1);
      final tx = Transaction.fromJson((list['items'] as List).first);
      expect(tx.amount, 100000);
      expect(tx.counterpartyName, '김민수');
      expect(tx.memo, isNull); // '' → null
      expect(tx.isExpense, isTrue);
    });

    test('type 필터와 페이지네이션', () async {
      for (var i = 0; i < 5; i++) {
        await store.createTransaction(
          categoryId: 'sys-01',
          amount: 1000.0 * (i + 1),
          type: i.isEven ? 'expense' : 'income',
          transactionDate: today(),
        );
      }
      final expenses = await store.listTransactions(type: 'expense');
      expect(expenses['total'], 3);
      final page = await store.listTransactions(skip: 1, limit: 2);
      expect((page['items'] as List).length, 2);
      expect(page['total'], 5);
    });

    test('삭제하면 목록/집계에서 빠진다', () async {
      final created = await store.createTransaction(
        categoryId: 'sys-01',
        amount: 50000,
        type: 'expense',
        transactionDate: today(),
        counterpartyName: '박서연',
      );
      await store.deleteTransaction(created['id'] as String);
      expect((await store.listTransactions())['total'], 0);
      final rels = await store.listRelationships();
      final rel = Relationship.fromJson(rels.first);
      expect(rel.totalGiven, 0); // 거래 삭제 → 집계 0 (관계 행은 유지)
    });
  });

  group('관계 집계 (핵심 비즈니스 로직)', () {
    test('거래 생성 시 관계 자동 생성 + expense→given/income→received/balance', () async {
      await store.createTransaction(
        categoryId: 'sys-01',
        amount: 100000,
        type: 'expense',
        transactionDate: today(),
        counterpartyName: '김민수',
      );
      await store.createTransaction(
        categoryId: 'sys-10',
        amount: 30000,
        type: 'income',
        transactionDate: today(),
        counterpartyName: '김민수',
      );
      final rels = await store.listRelationships();
      expect(rels.length, 1);
      final rel = Relationship.fromJson(rels.first);
      expect(rel.counterpartyName, '김민수');
      expect(rel.totalGiven, 100000);
      expect(rel.totalReceived, 30000);
      expect(rel.balance, 70000);
      expect(rel.iGaveMore, isTrue);
      expect(rel.lastTransactionDate, isNotNull);
    });

    test('명시적 관계 생성 + 수정, 중복 이름은 예외', () async {
      final created = await store.createRelationship(
        counterpartyName: '이하늘',
        relationshipType: 'friend',
      );
      final rel = Relationship.fromJson(created);
      expect(rel.totalGiven, 0);
      expect(rel.relationshipType, 'friend');

      final updated = await store.updateRelationship(
        rel.id,
        relationshipType: 'family',
        notes: '사촌',
      );
      final rel2 = Relationship.fromJson(updated);
      expect(rel2.relationshipType, 'family');
      expect(rel2.notes, '사촌');

      expect(
        () => store.createRelationship(counterpartyName: '이하늘'),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('분석', () {
    test('summary: 해당 월만 집계된다', () async {
      await store.createTransaction(
        categoryId: 'sys-01',
        amount: 100000,
        type: 'expense',
        transactionDate: today(),
      );
      await store.createTransaction(
        categoryId: 'sys-10',
        amount: 250000,
        type: 'income',
        transactionDate: today(),
      );
      // 다른 달 거래는 제외돼야 함
      await store.createTransaction(
        categoryId: 'sys-01',
        amount: 999999,
        type: 'expense',
        transactionDate: '2020-01-15',
      );
      final now = DateTime.now();
      final s = AnalyticsSummary.fromJson(await store.summary());
      expect(s.year, now.year);
      expect(s.month, now.month);
      expect(s.income, 250000);
      expect(s.expense, 100000);
      expect(s.balance, 150000);
      expect(s.incomeCount, 1);
      expect(s.expenseCount, 1);
    });

    test('trends: 빈 달은 0으로 채워 과거→현재 N개월을 반환한다', () async {
      await store.createTransaction(
        categoryId: 'sys-01',
        amount: 40000,
        type: 'expense',
        transactionDate: today(),
      );
      final raw = await store.trends(months: 6);
      final points =
          (raw['trends'] as List).map((e) => TrendPoint.fromJson(e)).toList();
      expect(points.length, 6);
      final now = DateTime.now();
      expect(points.last.year, now.year);
      expect(points.last.month, now.month);
      expect(points.last.expense, 40000);
      expect(points.first.expense, 0); // 5개월 전 = 거래 없음
    });

    test('byCategory: 합계와 비율(ratio 합=1)', () async {
      await store.createTransaction(
        categoryId: 'sys-01',
        amount: 75000,
        type: 'expense',
        transactionDate: today(),
      );
      await store.createTransaction(
        categoryId: 'sys-02',
        amount: 25000,
        type: 'expense',
        transactionDate: today(),
      );
      final raw = await store.byCategory(type: 'expense');
      expect((raw['total'] as num).toDouble(), 100000);
      final stats = (raw['categories'] as List)
          .map((e) => CategoryStat.fromJson(e))
          .toList();
      expect(stats.length, 2);
      expect(stats.first.total, 75000); // 내림차순
      expect(stats.first.ratio, closeTo(0.75, 1e-9));
      expect(stats.fold<double>(0, (a, s) => a + s.ratio), closeTo(1.0, 1e-9));
    });

    test('데이터 없으면 전부 0 (division by zero 없음)', () async {
      final s = AnalyticsSummary.fromJson(await store.summary());
      expect(s.income, 0);
      expect(s.expense, 0);
      final cat = await store.byCategory();
      expect((cat['categories'] as List), isEmpty);
      expect((cat['total'] as num).toDouble(), 0);
    });
  });

  group('백업/복원', () {
    test('export → jsonEncode/Decode → 새 빈 DB import 라운드트립', () async {
      await store.createProfile('사용자');
      await store.createTransaction(
          categoryId: 'sys-01',
          amount: 100000,
          type: 'expense',
          transactionDate: today(),
          counterpartyName: '김민수',
          memo: '축의금');
      await store.createTransaction(
          categoryId: 'sys-10',
          amount: 30000,
          type: 'income',
          transactionDate: today(),
          counterpartyName: '김민수');
      final relId =
          Relationship.fromJson((await store.listRelationships()).first).id;
      await store.updateRelationship(relId,
          relationshipType: 'friend', notes: '동창');

      // 실제 앱 흐름과 동일하게 JSON 직렬화 라운드트립
      final backup = jsonDecode(jsonEncode(await store.exportBackup()))
          as Map<String, dynamic>;

      await store.resetForTest(); // 재설치 시뮬레이션 (빈 DB + 시스템 카테고리만)
      expect((await store.listTransactions())['total'], 0);

      final restored = await store.importBackup(backup);
      expect(restored, 2);

      expect(User.fromJson((await store.getProfile())!).displayName, '사용자');
      expect((await store.listTransactions())['total'], 2);
      final rel = Relationship.fromJson((await store.listRelationships()).first);
      expect(rel.counterpartyName, '김민수');
      expect(rel.totalGiven, 100000);
      expect(rel.totalReceived, 30000);
      expect(rel.relationshipType, 'friend');
      expect(rel.notes, '동창');
    });

    test('재-import는 멱등 (거래 중복 안 됨)', () async {
      await store.createTransaction(
          categoryId: 'sys-01',
          amount: 5000,
          type: 'expense',
          transactionDate: today());
      final backup = await store.exportBackup();
      await store.importBackup(backup);
      await store.importBackup(backup);
      expect((await store.listTransactions())['total'], 1);
    });

    test('상부상조 백업이 아니면 FormatException', () async {
      expect(() => store.importBackup({'app': 'other'}),
          throwsA(isA<FormatException>()));
    });

    test('CSV: 헤더 + 행, 콤마 포함 값은 따옴표 이스케이프', () async {
      await store.createTransaction(
          categoryId: 'sys-01',
          amount: 100000,
          type: 'expense',
          transactionDate: '2026-07-21',
          counterpartyName: '김,민수');
      final csv = await store.exportTransactionsCsv();
      final lines = csv.trim().split('\n');
      expect(lines.first, '날짜,마음의방향,금액,함께한사람,분류,경조사,메모');
      expect(lines.length, 2);
      expect(lines[1], contains('"김,민수"'));
      expect(lines[1], contains('보낸 마음'));
    });
  });
}
