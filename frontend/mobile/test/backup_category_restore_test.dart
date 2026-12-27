import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/providers/auth_provider.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/screens/backup/backup_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('a long memo warns before exporting to another device', (tester) async {
    sqfliteFfiInit();
    final factory = databaseFactoryOrNull;
    final oldPath = LocalStore.overridePathForTest;
    databaseFactory = databaseFactoryFfiNoIsolate;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
    final store = LocalStore.instance;
    addTearDown(() async {
      await store.resetForTest();
      LocalStore.overridePathForTest = oldPath;
      databaseFactoryOrNull = factory;
    });
    await tester.runAsync(() => store.createTransaction(
      categoryId: 'sys-01', amount: 100, type: 'expense',
      transactionDate: '2026-12-26', memo: '가' * 16385,
    ));
    await tester.pumpWidget(MaterialApp(home: BackupScreen(store: store)));
    await tester.tap(find.text('백업 파일 만들기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('두 기기 모두 1.1.11 이상'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'restore requires a new confirmation when another writer changes a row',
    (tester) async {
      sqfliteFfiInit();
      final oldFactory = databaseFactoryOrNull;
      databaseFactory = databaseFactoryFfiNoIsolate;
      LocalStore.overridePathForTest = inMemoryDatabasePath;
      final store = LocalStore.instance;
      addTearDown(() async {
        await store.resetForTest();
        LocalStore.overridePathForTest = null;
        databaseFactoryOrNull = oldFactory;
      });
      final before = (await tester.runAsync(() async {
        await store.createProfile('QA Profile');
        await store.createTransaction(
          categoryId: 'sys-01',
          amount: 30000,
          type: 'expense',
          transactionDate: '2026-12-26',
        );
        return store.exportBackup();
      }))!;
      final id =
          ((before['transactions'] as List).single as Map)['id'] as String;
      final auth = AuthProvider(store: store);
      final cats = CategoryProvider(store: store);
      addTearDown(auth.dispose);
      addTearDown(cats.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<CategoryProvider>.value(value: cats),
          ],
          child: MaterialApp(
            home: BackupScreen(
              sharedBackup: BackupFormat.encode(before),
              store: store,
            ),
            routes: {'/home': (_) => const Scaffold(body: Text('QA Home'))},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('이미 있는 기록 덮어쓰기: 1건'), findsOneWidget);
      await tester.runAsync(
        () => store.updateTransaction(
          id,
          categoryId: 'sys-01',
          amount: 200000,
          type: 'expense',
          transactionDate: '2026-12-26',
        ),
      );
      await tester.tap(find.text('덮어쓰고 가져오기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('다시 확인'), findsOneWidget);
      expect(find.text('이미 있는 기록 덮어쓰기: 1건'), findsOneWidget);
      final stored =
          (await tester.runAsync(store.listTransactions))!['items'] as List;
      expect(stored.single['amount'], 200000);
    },
  );

  testWidgets('confirmed restore refreshes a warm category cache before home', (
    tester,
  ) async {
    sqfliteFfiInit();
    final factory = databaseFactoryOrNull;
    final path = LocalStore.overridePathForTest;
    databaseFactory = databaseFactoryFfiNoIsolate;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
    final store = LocalStore.instance;
    final categories = CategoryProvider(store: store);
    final auth = AuthProvider(store: store);
    addTearDown(() async {
      auth.dispose();
      categories.dispose();
      await store.resetForTest();
      LocalStore.overridePathForTest = path;
      databaseFactoryOrNull = factory;
    });
    await tester.runAsync(() async {
      await store.createProfile('가상 장부');
      await categories.fetchCategories();
    });
    expect(categories.categories, isNotEmpty);
    expect(categories.nameById('qa-condolence'), '분류 미지정');
    const date = '2026-12-26';
    final fixture = BackupFormat.encode({
      'app': 'sangbu-sangjo',
      'schema': 1,
      'profile': [],
      'relationships': [],
      'categories': [
        {
          'id': 'qa-condolence',
          'name': '조의금',
          'type': 'expense',
          'is_system': 0,
        },
        {'id': 'qa-birthday', 'name': '돌잔치', 'type': 'income', 'is_system': 0},
      ],
      'transactions': [
        for (final (id, type) in [
          ('qa-condolence', 'expense'),
          ('qa-birthday', 'income'),
        ])
          {
            'id': 'record-$id',
            'category_id': id,
            'amount': 50000,
            'type': type,
            'transaction_date': date,
            'created_at': date,
          },
      ],
    });
    final arrived = ValueNotifier<List<String>?>(null);
    addTearDown(arrived.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<CategoryProvider>.value(value: categories),
        ],
        child: MaterialApp(
          home: BackupScreen(sharedBackup: fixture, store: store),
          routes: {
            '/home': (_) {
              final names = arrived.value ??= [
                categories.nameById('qa-condolence'),
                categories.nameById('qa-birthday'),
              ];
              return Scaffold(body: Text(names.join(' · ')));
            },
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('새로 추가: 2건'), findsOneWidget);
    expect(find.text('이미 있는 기록 덮어쓰기: 0건'), findsOneWidget);
    expect(find.text('현재 프로필: 가상 장부'), findsOneWidget);
    expect(find.text('파일 프로필: 없음'), findsOneWidget);
    expect(find.bySemanticsLabel('파일에 없는 기존 기록은 그대로 남아요.'), findsOneWidget);
    await tester.tap(find.text('2건 추가하기'));
    await tester.pumpAndSettle();
    expect(arrived.value, ['조의금', '돌잔치']);
    expect(find.text('조의금 · 돌잔치'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (sameId, rename, amount) in [
    (true, false, 20000),
    (true, false, 10000),
    (false, true, 10000),
    (false, false, 10000),
  ]) {
    testWidgets(
      'restore warning follows same ID=$sameId and renamed profile=$rename (amount=$amount)',
      (tester) async {
        sqfliteFfiInit();
        final factory = databaseFactoryOrNull;
        final path = LocalStore.overridePathForTest;
        databaseFactory = databaseFactoryFfiNoIsolate;
        LocalStore.overridePathForTest = inMemoryDatabasePath;
        final store = LocalStore.instance;
        addTearDown(() async {
          await store.resetForTest();
          LocalStore.overridePathForTest = path;
          databaseFactoryOrNull = factory;
        });
        const date = '2026-12-26';
        final original = (await tester.runAsync(() async {
          await store.createProfile('현재 가상 장부');
          return store.createTransaction(
            categoryId: 'sys-01',
            type: 'expense',
            amount: 10000,
            transactionDate: date,
          );
        }))!;
        final fixture = BackupFormat.encode({
          'app': 'sangbu-sangjo',
          'schema': 1,
          'profile': [
            {
              'id': 'local-user',
              'name': rename ? '파일 가상 장부' : '현재 가상 장부',
              'created_at': date,
            },
          ],
          'relationships': [],
          'categories': [],
          'transactions': [
            if (sameId)
              {
                'id': original['id'],
                'category_id': 'sys-01',
                'type': 'expense',
                'amount': amount,
                'transaction_date': date,
                'created_at': original['created_at'],
              },
          ],
        });
        await tester.pumpWidget(
          MaterialApp(
            home: BackupScreen(sharedBackup: fixture, store: store),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('새로 추가: 0건'), findsOneWidget);
        expect(find.text('이미 있는 기록 덮어쓰기: ${sameId ? 1 : 0}건'), findsOneWidget);
        expect(
          find.bySemanticsLabel('파일에 같은 기록이 있으면 파일에 저장된 내용으로 덮어써요.'),
          sameId ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('파일 프로필: ${rename ? '파일 가상 장부' : '현재 가상 장부'}'),
          findsOneWidget,
        );
        final warning = sameId || rename;
        expect(find.text(warning ? '덮어쓰고 가져오기' : '닫기'), findsOneWidget);
        if (!warning) expect(find.text('추가할 내용이 없어요.'), findsOneWidget);
        expect(
          find.bySemanticsLabel('프로필 이름이 파일에 있는 이름으로 바뀌어요.'),
          rename ? findsOneWidget : findsNothing,
        );
        await tester.tap(find.text(warning ? '취소' : '닫기'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        await tester.runAsync(() async {
          expect((await store.getProfile())!['username'], '현재 가상 장부');
          final rows = await store.listTransactions();
          expect(rows['total'], 1);
          expect((rows['items'] as List).single, original);
        });
      },
    );
  }
}
