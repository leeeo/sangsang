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
    await tester.tap(find.text('덮어쓰고 가져오기'));
    await tester.pumpAndSettle();
    expect(arrived.value, ['조의금', '돌잔치']);
    expect(find.text('조의금 · 돌잔치'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
