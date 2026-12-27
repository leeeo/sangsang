import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/core/app_info.dart';
import 'package:sangbu_sangjo/core/app_theme.dart';
import 'package:sangbu_sangjo/models/analytics.dart';
import 'package:sangbu_sangjo/models/category.dart';
import 'package:sangbu_sangjo/models/person_history.dart';
import 'package:sangbu_sangjo/models/relationship.dart';
import 'package:sangbu_sangjo/models/record_query.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sangbu_sangjo/models/user.dart';
import 'package:sangbu_sangjo/providers/analytics_provider.dart';
import 'package:sangbu_sangjo/providers/auth_provider.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/providers/relationship_provider.dart';
import 'package:sangbu_sangjo/providers/transaction_provider.dart';
import 'package:sangbu_sangjo/screens/analytics/analytics_screen.dart';
import 'package:sangbu_sangjo/screens/auth/profile_setup_screen.dart';
import 'package:sangbu_sangjo/screens/backup/backup_screen.dart';
import 'package:sangbu_sangjo/screens/home/home_screen.dart';
import 'package:sangbu_sangjo/screens/relationships/person_detail_screen.dart';
import 'package:sangbu_sangjo/screens/relationships/relationship_form_screen.dart';
import 'package:sangbu_sangjo/screens/relationships/relationship_list_screen.dart';
import 'package:sangbu_sangjo/screens/settings/settings_screen.dart';
import 'package:sangbu_sangjo/screens/transactions/transaction_form_screen.dart';
import 'package:sangbu_sangjo/screens/transactions/transaction_list_screen.dart';
import 'package:sangbu_sangjo/widgets/app_shell.dart';
import 'package:sangbu_sangjo/widgets/ledger_group_row.dart';
import 'package:sangbu_sangjo/widgets/record_direction_chip.dart';

final _fixtureDate = DateTime(2026, 10, 14);
final _reviewDate = DateTime(2026, 12, 26);
final _reviewPeople = [
  ('장하윤', 'friend'),
  ('문태온', 'colleague'),
  ('남서우', 'family'),
  ('황유림', 'friend'),
  ('최가람 (동네 책모임에서 함께 활동한 친구)', 'friend'),
  ('우도현', 'colleague'),
  ('유나봄', 'family'),
  ('신한별', 'other'),
];

class _Profile extends AuthProvider {
  @override
  User get user => User(
    id: 'qa',
    email: '',
    username: '민지',
    isActive: true,
    createdAt: _fixtureDate,
  );
}

class _Categories extends CategoryProvider {
  final values = [
    Category(id: 'sys-01', name: '결혼 축의금', type: 'expense', isSystem: true),
    Category(id: 'sys-10', name: '결혼 축의금 수령', type: 'income', isSystem: true),
    Category(
      id: 'qa-funeral-out',
      name: '조의금',
      type: 'expense',
      isSystem: true,
    ),
    Category(id: 'qa-funeral-in', name: '조의금', type: 'income', isSystem: true),
    Category(id: 'qa-baby-out', name: '돌잔치', type: 'expense', isSystem: true),
    Category(id: 'qa-baby-in', name: '돌잔치', type: 'income', isSystem: true),
  ];
  @override
  List<Category> get categories => values;
  @override
  List<Category> get expenseCategories =>
      values.where((c) => c.type == 'expense').toList();
  @override
  List<Category> get incomeCategories =>
      values.where((c) => c.type == 'income').toList();
  @override
  String nameById(String id) =>
      values.firstWhere((c) => c.id == id).displayName;
  @override
  Future<void> fetchCategories() async {}
}

class _Records extends TransactionProvider {
  _Records({bool review = false})
    : values = review
          ? _reviewRecords()
          : [
              Transaction(
                id: 'sent',
                userId: 'qa',
                categoryId: 'sys-01',
                amount: 100000,
                type: 'expense',
                transactionDate: _fixtureDate,
                createdAt: _fixtureDate,
                counterpartyName: '김서연',
                eventType: 'wedding',
                memo: '대학 친구의 결혼식',
              ),
              Transaction(
                id: 'received',
                userId: 'qa',
                categoryId: 'sys-10',
                amount: 150000,
                type: 'income',
                transactionDate: _fixtureDate,
                createdAt: _fixtureDate,
                counterpartyName: '박지훈',
                eventType: 'wedding',
                memo: '함께해 줘서 고마웠던 날',
              ),
            ];
  final List<Transaction> values;
  String? lastType;
  int? lastLimit;
  String? failure;
  int requests = 0;
  bool loading = false;
  bool deleteSuccess = false;
  @override
  bool get isLoading => loading;

  @override
  List<Transaction> get items {
    final matching = values.where(
      (v) => lastType == null || v.type == lastType,
    );
    return (lastLimit == 5 ? matching.take(5) : matching).toList();
  }

  @override
  int get total => items.length;
  @override
  bool get hasMore => false;
  @override
  String? get error => failure;
  @override
  Future<void> fetchTransactions({
    int skip = 0,
    int limit = 20,
    String? type,
    bool append = false,
  }) async {
    requests++;
    lastType = type;
    lastLimit = limit;
    notifyListeners();
  }

  @override
  Future<bool> deleteTransaction(String id) async {
    if (deleteSuccess) {
      values.removeWhere((record) => record.id == id);
      notifyListeners();
    }
    return deleteSuccess;
  }
}

List<Transaction> _reviewRecords() {
  final data = <(int?, int, int, bool, String, double)>[
    (0, 12, 26, false, 'wedding', 1000000),
    (1, 12, 23, true, 'funeral', 100000),
    (2, 12, 19, true, 'baby', 150000),
    (null, 12, 17, false, 'wedding', 50000),
    (4, 12, 15, true, 'wedding', 200000),
    (3, 12, 9, false, 'baby', 100000),
    (5, 12, 1, true, 'funeral', 50000),
    (6, 11, 28, true, 'wedding', 300000),
    (7, 11, 16, false, 'wedding', 100000),
    (0, 11, 11, true, 'funeral', 50000),
    (4, 10, 25, false, 'wedding', 123456789012),
    (2, 10, 24, false, 'baby', 200000),
    (6, 10, 18, false, 'funeral', 100000),
    (7, 10, 9, true, 'wedding', 50000),
  ];
  return [
    for (final (index, (person, month, day, sent, event, amount))
        in data.indexed)
      Transaction(
        id: 'review-$index',
        userId: 'qa',
        categoryId: switch ((event, sent)) {
          ('wedding', true) => 'sys-01',
          ('wedding', false) => 'sys-10',
          _ => 'qa-$event-${sent ? 'out' : 'in'}',
        },
        amount: amount,
        type: sent ? 'expense' : 'income',
        transactionDate: DateTime(_reviewDate.year, month, day),
        createdAt: DateTime(_reviewDate.year, month, day),
        counterpartyName: person == null ? null : _reviewPeople[person].$1,
        eventType: event,
        memo: index == 0 ? '식이 끝나고 식구들과 인사를 나눴어요.' : null,
      ),
  ];
}

class _Summary extends AnalyticsProvider {
  final bool empty;
  final bool review;
  final double? incomeOverride;
  @override
  final bool isLoading;
  @override
  String? summaryError;
  int requests = 0;
  String _categoryType = 'expense';
  _Summary({
    this.empty = false,
    this.review = false,
    this.incomeOverride,
    this.isLoading = false,
    this.summaryError,
  });
  @override
  AnalyticsSummary get summary => AnalyticsSummary(
    year: DateTime.now().year,
    month: DateTime.now().month,
    income:
        incomeOverride ??
        (empty
            ? 0
            : review
            ? 1150000
            : 150000),
    expense: empty
        ? 0
        : review
        ? 500000
        : 100000,
    balance: empty
        ? 0
        : review
        ? 650000
        : 50000,
    incomeCount: empty
        ? 0
        : review
        ? 3
        : 1,
    expenseCount: empty
        ? 0
        : review
        ? 4
        : 1,
  );
  @override
  Future<void> fetchSummary({int? year, int? month}) async {
    requests++;
    notifyListeners();
  }

  @override
  bool get isCatLoading => isLoading;

  @override
  String? get categoryError => summaryError;

  @override
  List<CategoryStat> get categoryStats {
    if (empty || !review) return [];
    final categories = _Categories();
    final rows = _reviewRecords().where(
      (record) =>
          record.transactionDate.month == 12 && record.type == _categoryType,
    );
    final total = rows.fold(0.0, (total, record) => total + record.amount);
    return [
      for (final id in rows.map((record) => record.categoryId).toSet())
        CategoryStat(
          id: id,
          name: categories.nameById(id),
          total: rows
              .where((record) => record.categoryId == id)
              .fold(0.0, (sum, record) => sum + record.amount),
          count: rows.where((record) => record.categoryId == id).length,
          ratio:
              rows
                  .where((record) => record.categoryId == id)
                  .fold(0.0, (sum, record) => sum + record.amount) /
              total,
        ),
    ];
  }

  @override
  Future<void> fetchByCategory({
    int? year,
    int? month,
    String type = 'expense',
  }) async {
    _categoryType = type;
    notifyListeners();
  }

  @override
  List<TrendPoint> get trends => empty || !review
      ? []
      : [
          for (final month in [10, 11, 12])
            TrendPoint(
              year: 2026,
              month: month,
              income: _reviewRecords()
                  .where(
                    (r) => r.transactionDate.month == month && !r.isExpense,
                  )
                  .fold(0.0, (sum, record) => sum + record.amount),
              expense: _reviewRecords()
                  .where((r) => r.transactionDate.month == month && r.isExpense)
                  .fold(0.0, (sum, record) => sum + record.amount),
            ),
        ];

  @override
  Future<void> fetchTrends({int months = 6}) async {}
}

class _People extends RelationshipProvider {
  _People({this.review = false, this.empty = false, this.error});
  final bool review;
  final bool empty;
  @override
  final String? error;
  @override
  List<Relationship> get items => empty
      ? []
      : review
      ? [
          for (final (index, (name, relation)) in _reviewPeople.indexed)
            Relationship(
              id: 'review-person-$index',
              userId: 'qa',
              counterpartyName: name,
              relationshipType: relation,
              totalGiven: 0,
              totalReceived: 0,
              balance: 0,
              createdAt: _reviewDate,
            ),
        ]
      : [
          Relationship(
            id: 'seoyeon',
            userId: 'qa',
            counterpartyName: '김서연',
            relationshipType: 'friend',
            notes: '대학 친구',
            totalGiven: 100000,
            totalReceived: 0,
            balance: 100000,
            lastTransactionDate: _fixtureDate,
            createdAt: _fixtureDate,
          ),
          Relationship(
            id: 'jihoon',
            userId: 'qa',
            counterpartyName: '박지훈',
            relationshipType: 'family',
            totalGiven: 0,
            totalReceived: 150000,
            balance: -150000,
            lastTransactionDate: _fixtureDate,
            createdAt: _fixtureDate,
          ),
        ];
  @override
  Future<void> fetchRelationships() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['UI_CAPTURE_DIR'];
  final fontPath = Platform.environment['UI_CAPTURE_FONT'];
  final cases = <String, Widget>{
    'home': const HomeScreen(),
    'records': const TransactionListScreen(),
    'people': const RelationshipListScreen(),
    'record-form': const TransactionFormScreen(),
    'person-form': const RelationshipFormScreen(),
    'profile': const ProfileSetupScreen(),
    'backup': const BackupScreen(),
    'settings': const SettingsScreen(),
  };

  setUpAll(() async {
    if (fontPath != null) {
      final bytes = await File(fontPath).readAsBytes();
      await (FontLoader(
        'CaptureKorean',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    }
  });

  Future<GlobalKey> mount(
    WidgetTester tester,
    Widget screen, {
    double width = 390,
    bool dark = false,
    double scale = 1,
    _Records? records,
    _Summary? summary,
    bool empty = false,
    ThemeModeController? themeMode,
    bool review = false,
    double? incomeOverride,
    bool loading = false,
    String? failure,
  }) async {
    tester.view.physicalSize = Size(width, width > 600 ? 1000 : 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var theme = dark ? AppTheme.dark : AppTheme.light;
    if (fontPath != null) {
      theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'CaptureKorean'),
        primaryTextTheme: theme.primaryTextTheme.apply(
          fontFamily: 'CaptureKorean',
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: theme.filledButtonTheme.style?.copyWith(
            textStyle: const WidgetStatePropertyAll(
              TextStyle(
                fontFamily: 'CaptureKorean',
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }
    final captureKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _Profile()),
          ChangeNotifierProvider<CategoryProvider>.value(value: _Categories()),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: records ?? _Records(review: review),
          ),
          ChangeNotifierProvider<AnalyticsProvider>.value(
            value:
                summary ??
                _Summary(
                  empty: empty,
                  review: review,
                  incomeOverride: incomeOverride,
                  isLoading: loading,
                  summaryError: failure,
                ),
          ),
          ChangeNotifierProvider<RelationshipProvider>.value(
            value: _People(review: review, empty: empty, error: failure),
          ),
          ChangeNotifierProvider<ThemeModeController>.value(
            value:
                themeMode ?? ThemeModeController(store: MemoryThemeModeStore()),
          ),
          Provider<LeeeoAppConfig>.value(
            value: buildAppInfo(version: '1.1.1 (2)'),
          ),
        ],
        child: RepaintBoundary(
          key: captureKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('ko', 'KR')],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: screen,
          ),
        ),
      ),
    );
    if (loading) {
      await tester.pump(const Duration(milliseconds: 350));
    } else {
      await tester.pumpAndSettle();
    }
    return captureKey;
  }

  Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
    if (directory == null) return;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final output = File('$directory/$name.png');
      await output.parent.create(recursive: true);
      await output.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  PersonHistory reviewPerson() {
    final records = _reviewRecords();
    final extras = [
      for (var index = 0; index < 4; index++)
        Transaction(
          id: 'detail-$index',
          userId: 'qa',
          categoryId: index.isEven ? 'sys-01' : 'qa-baby-in',
          amount: 50000.0 * (index + 1),
          type: index.isEven ? 'expense' : 'income',
          transactionDate: DateTime(2026, 12, 24 - 2 * index),
          createdAt: _reviewDate,
          counterpartyName: _reviewPeople.first.$1,
        ),
    ];
    return PersonHistory.group(_People(review: true).items, [
      ...records,
      ...extras,
    ]).firstWhere((person) => person.name == _reviewPeople.first.$1);
  }

  if (directory != null) {
    for (final (width, scale) in [
      (320.0, 1.5),
      (390.0, 1.0),
      (1024.0, 1.0),
      (1440.0, 1.0),
    ]) {
      for (final dark in [false, true]) {
        testWidgets('round 2 capture $width dark=$dark', (tester) async {
          final person = reviewPerson();
          final screens = {
            ...cases,
            'person-history': PersonDetailScreen(
              person: person,
              onRefresh: () async {},
            ),
            'analytics': const AnalyticsScreen(),
          };
          for (final name in [
            'person-history',
            'analytics',
            'backup',
            'settings',
            if (width >= 1024) ...['home', 'people', 'records'],
          ]) {
            final key = await mount(
              tester,
              screens[name]!,
              width: width,
              scale: scale,
              dark: dark,
              review: true,
            );
            expect(tester.takeException(), isNull, reason: name);
            await capture(
              tester,
              key,
              'r2-$name-${width.toInt()}-${dark ? 'dark' : 'light'}',
            );
            if (name == 'person-history' && width == 390 && !dark) {
              var count = 0;
              for (final record in person.records) {
                final row = find.byKey(ValueKey('person-history-${record.id}'));
                if (row.evaluate().isNotEmpty &&
                    tester.getRect(row).bottom <= 844) {
                  count++;
                }
              }
              expect(count, greaterThanOrEqualTo(5));
              // ignore: avoid_print
              print('Person detail complete rows at 390×844: $count');
            }
            if (name == 'analytics') {
              await tester.tap(
                find.byKey(const ValueKey('analytics-trends-tab')),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              await capture(
                tester,
                key,
                'r2-analytics-trends-${width.toInt()}-${dark ? 'dark' : 'light'}',
              );
            }
            await tester.pumpWidget(const SizedBox.shrink());
          }
        });
      }
    }
    for (final state in ['empty', 'loading', 'error']) {
      testWidgets('round 2 capture analytics $state', (tester) async {
        final key = await mount(
          tester,
          const AnalyticsScreen(),
          empty: state == 'empty',
          loading: state == 'loading',
          failure: state == 'error' ? '연결을 확인해 주세요.' : null,
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(ValueKey('analytics-summary-$state')),
          findsOneWidget,
        );
        await capture(tester, key, 'r2-analytics-$state');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  for (final name in ['home', 'records', 'people']) {
    for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5), (1440.0, 1.0)]) {
      for (final dark in [false, true]) {
        testWidgets('design review $name ${width.toInt()} dark=$dark', (
          tester,
        ) async {
          final key = await mount(
            tester,
            cases[name]!,
            width: width,
            dark: dark,
            scale: scale,
            review: true,
          );
          expect(tester.takeException(), isNull);
          // The test runner's Ahem font is fixed-width; check the production-like
          // breakpoint when the Korean capture font is loaded.
          if (name == 'home' && width == 390 && fontPath != null) {
            final received = tester.getRect(finderForMonth('income'));
            final sent = tester.getRect(finderForMonth('expense'));
            expect(received.top, sent.top);
            expect(received.right, lessThan(sent.left));
          }
          await capture(
            tester,
            key,
            'review-$name-${width.toInt()}-${dark ? 'dark' : 'light'}',
          );
          if (name == 'records' && width == 320) {
            await tester.scrollUntilVisible(
              find.byKey(const ValueKey('review-10')),
              350,
              scrollable: find
                  .descendant(
                    of: find.byKey(const ValueKey('record-list')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            await tester.pumpAndSettle();
            expect(find.text('123,456,789,012원').hitTestable(), findsOneWidget);
            expect(tester.takeException(), isNull);
            await capture(
              tester,
              key,
              'review-records-320-amount-${dark ? 'dark' : 'light'}',
            );
          }
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  for (final name in ['home', 'records', 'people']) {
    for (final state in ['empty', 'error', 'loading']) {
      testWidgets('review $name $state state', (tester) async {
        final loading = state == 'loading';
        final failure = state == 'error' ? '연결을 확인해 주세요.' : null;
        final records = _Records()
          ..values.clear()
          ..failure = failure
          ..loading = loading;
        final key = await mount(
          tester,
          cases[name]!,
          records: records,
          empty: state == 'empty',
          loading: loading,
          failure: failure,
        );
        expect(tester.takeException(), isNull);
        if (loading) {
          expect(find.byType(CircularProgressIndicator), findsWidgets);
        } else if (failure != null) {
          expect(find.byType(AppErrorState), findsWidgets);
        } else {
          expect(find.byType(AppEmptyState), findsWidgets);
        }
        await capture(tester, key, 'review-$name-$state');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  for (final entry in cases.entries) {
    for (final width in [390.0, 1440.0]) {
      for (final dark in [false, true]) {
        testWidgets('${entry.key} renders $width dark=$dark', (tester) async {
          final key = await mount(
            tester,
            entry.value,
            width: width,
            dark: dark,
          );
          expect(tester.takeException(), isNull);
          final name =
              '${entry.key}-${width.toInt()}-${dark ? 'dark' : 'light'}';
          await capture(tester, key, name);
          final scroll = find.byType(Scrollable);
          if (scroll.evaluate().isNotEmpty) {
            final position = tester
                .state<ScrollableState>(scroll.first)
                .position;
            if (position.maxScrollExtent > 0) {
              position.jumpTo(position.maxScrollExtent);
              await tester.pump();
              expect(tester.takeException(), isNull);
              await capture(tester, key, '$name-bottom');
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
    testWidgets('${entry.key} fits 320 at enlarged text size', (tester) async {
      await mount(tester, entry.value, width: 320, scale: 1.5);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'settings shows the shared about items and stores the theme choice',
    (tester) async {
      final store = MemoryThemeModeStore();
      final themeMode = ThemeModeController(store: store);
      await mount(tester, const SettingsScreen(), themeMode: themeMode);
      for (final item in [
        'privacy',
        'terms',
        'feedback',
        'licenses',
        'version',
      ]) {
        expect(
          find.byKey(ValueKey('leeeo.settings.$item')),
          findsOneWidget,
          reason: item,
        );
      }
      expect(find.text('1.1.1 (2)'), findsOneWidget);
      // UMP가 요구하지 않으면(광고 미초기화 포함) 광고 개인정보 설정은 숨는다.
      expect(
        find.byKey(const ValueKey('leeeo.ads.privacy_options')),
        findsNothing,
      );
      await tester.tap(find.text('어둡게'));
      await tester.pumpAndSettle();
      expect(themeMode.mode, ThemeMode.dark);
      expect(store.value, ThemeMode.dark);
    },
  );

  testWidgets('home offers the settings entry', (tester) async {
    await mount(tester, const HomeScreen());
    expect(find.byKey(const ValueKey('home-settings')), findsOneWidget);
  });

  testWidgets('empty home keeps a usable record action', (tester) async {
    final records = _Records()..values.clear();
    final key = await mount(
      tester,
      const HomeScreen(),
      records: records,
      empty: true,
    );
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.byKey(const ValueKey('home-add-record')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, key, 'home-empty');
  });

  testWidgets(
    'record read failure has retry instead of a misleading empty state',
    (tester) async {
      final records = _Records()
        ..values.clear()
        ..failure = '연결을 확인해 주세요.';
      final key = await mount(
        tester,
        const TransactionListScreen(),
        records: records,
      );
      expect(find.byType(AppErrorState), findsOneWidget);
      await capture(tester, key, 'records-error');
    },
  );

  testWidgets(
    'record filter survives refresh and prefills new entry direction',
    (tester) async {
      final records = _Records();
      await mount(tester, const TransactionListScreen(), records: records);
      await tester.tap(find.byKey(const ValueKey('filter-income')));
      await tester.pumpAndSettle();
      expect(records.lastType, isNull);
      expect(records.lastLimit, -1);
      expectRecordSummary(1, received: '150,000원');
      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pumpAndSettle();
      await refresh;
      expectRecordSummary(1, received: '150,000원');
      await tester.tap(find.byKey(const ValueKey('list-add-record')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TransactionFormScreen>(find.byType(TransactionFormScreen))
            .initialType,
        'income',
      );
    },
  );

  testWidgets('save remains on screen at 390 even with a keyboard inset', (
    tester,
  ) async {
    await mount(tester, const TransactionFormScreen(), width: 390);
    final save = find.byKey(const ValueKey('record-save'));
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.getSize(save).height, greaterThanOrEqualTo(44));
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget);
  });

  testWidgets(
    'failed deletion leaves the record visible and reports the failure',
    (tester) async {
      final records = _Records();
      await mount(tester, const TransactionListScreen(), records: records);
      expect(find.byKey(const ValueKey('delete-sent')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sent')));
      await tester.pumpAndSettle();
      expect(find.text('대학 친구의 결혼식'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-sent')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sent')), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('삭제하지 못했어요'), findsOneWidget);
      expect(records.total, 2);
    },
  );

  testWidgets('record details can cancel and confirm deletion', (tester) async {
    final records = _Records()..deleteSuccess = true;
    await mount(tester, const TransactionListScreen(), records: records);
    Future<void> openConfirmation() async {
      await tester.tap(find.byKey(const ValueKey('sent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-sent')));
      await tester.pumpAndSettle();
      expect(find.text('이 기록을 지울까요?'), findsOneWidget);
    }

    await openConfirmation();
    await tester.tap(find.text('남겨두기'));
    await tester.pumpAndSettle();
    expect(records.total, 2);
    await openConfirmation();
    await tester.tap(find.text('기록 삭제'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sent')), findsNothing);
    expect(find.byKey(const ValueKey('received')), findsOneWidget);
    expect(records.total, 1);
  });

  final filter = find.byKey(const ValueKey('record-filters'));

  Future<void> applyTwoFilters(WidgetTester tester) async {
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    final category = _Categories().values[1].displayName;
    await tester.tap(find.text(category).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<RecordOrder>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('큰 금액순').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
  }

  testWidgets('advanced filter count and clear preserve the direction chip', (
    tester,
  ) async {
    await mount(tester, const TransactionListScreen());
    await tester.tap(find.byKey(const ValueKey('filter-income')));
    await tester.pumpAndSettle();
    await applyTwoFilters(tester);
    expect(find.text('필터 2'), findsOneWidget);
    expect(find.text('2026년 10월'), findsNothing);
    expectRecordSummary(1, received: '150,000원');
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('필터 초기화'));
    await tester.pumpAndSettle();
    expect(find.text('필터'), findsOneWidget);
    expect(find.text('필터 2'), findsNothing);
    expect(find.text('2026년 10월'), findsOneWidget);
    expectRecordSummary(1, received: '150,000원');
  });

  testWidgets(
    'record summary shows directional amounts without combining them',
    (tester) async {
      await mount(
        tester,
        const TransactionListScreen(),
        width: 320,
        scale: 1.5,
        review: true,
      );
      expectRecordSummary(14, sent: '900,000원', received: '123,458,339,012원');
      final sent = find.text('보냄 900,000원');
      final received = find.text('받음 123,458,339,012원');
      expect(
        tester.getTopLeft(received).dy,
        greaterThan(tester.getTopLeft(sent).dy),
      );
      expect(tester.widget<Text>(received).softWrap, isFalse);
      expect(find.textContaining('합계'), findsNothing);
      final summary = find.byKey(const ValueKey('record-summary'));
      expect(
        find.ancestor(of: summary, matching: find.byType(Tooltip)),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('filter-expense')));
      await tester.pumpAndSettle();
      expectRecordSummary(7, sent: '900,000원');
      await tester.tap(find.byKey(const ValueKey('filter-income')));
      await tester.pumpAndSettle();
      expectRecordSummary(7, received: '123,458,339,012원');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('record summary keeps the won unit visible at 320 and 200%', (
    tester,
  ) async {
    await mount(tester, const TransactionListScreen(),
      width: 320, scale: 2, review: true);
    final amount = find.textContaining('123,458,339,012원').first;
    final paragraph = tester.renderObject<RenderParagraph>(amount);
    const unit = '123,458,339,012원';
    final plain = paragraph.text.toPlainText();
    final unitEnd = plain.indexOf(unit) + unit.length;
    final box = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: unitEnd - 1, extentOffset: unitEnd),
    ).single;
    expect(box.right, lessThanOrEqualTo(paragraph.size.width + 0.1));
  });

  testWidgets('review record detail, deletion and applied filters', (
    tester,
  ) async {
    final key = await mount(
      tester,
      const TransactionListScreen(),
      review: true,
    );
    await tester.tap(find.byKey(const ValueKey('review-0')));
    await tester.pumpAndSettle();
    expect(find.text('식이 끝나고 식구들과 인사를 나눴어요.'), findsOneWidget);
    await capture(tester, key, 'review-record-detail');
    await tester.tap(find.byKey(const ValueKey('delete-review-0')));
    await tester.pumpAndSettle();
    expect(find.text('이 기록을 지울까요?'), findsOneWidget);
    await capture(tester, key, 'review-record-delete');
    await tester.tap(find.text('남겨두기'));
    await tester.pumpAndSettle();
    await applyTwoFilters(tester);
    expect(find.text('필터 2'), findsOneWidget);
    await capture(tester, key, 'review-record-active-filters');
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('큰 금액순'), findsWidgets);
    await capture(tester, key, 'review-record-filter-sheet');
  });

  testWidgets('review person detail shows the record action', (tester) async {
    final key = await mount(
      tester,
      const RelationshipListScreen(),
      review: true,
    );
    await tester.tap(find.byKey(const ValueKey('person-review-person-0')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('person-detail-record')).hitTestable(),
      findsOneWidget,
    );
    await capture(tester, key, 'review-person-detail');
  });

  testWidgets('person detail uses grouped compact rows with record details', (
    tester,
  ) async {
    final person = reviewPerson();
    await mount(
      tester,
      PersonDetailScreen(person: person, onRefresh: () async {}),
    );
    Finder row(String id) => find.byKey(ValueKey('person-history-$id'));
    final first = row('review-0');
    final last = row('review-9');
    Finder groupRow(Finder record) =>
        find.descendant(of: record, matching: find.byType(LedgerGroupRow));
    final firstRow = tester.widget<LedgerGroupRow>(groupRow(first));
    expect((firstRow.first, firstRow.last), (true, false));
    await tester.scrollUntilVisible(last, 120);
    final lastRow = tester.widget<LedgerGroupRow>(groupRow(last));
    expect((lastRow.first, lastRow.last), (false, true));
    await tester.ensureVisible(first);
    expect(
      find.descendant(of: first, matching: find.byType(LedgerGroupRow)),
      findsOneWidget,
    );
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(SelectableText, '식이 끝나고 식구들과 인사를 나눴어요.'),
      findsOneWidget,
    );
  });

  testWidgets('navigation switches at 1024 without clearing the search', (
    tester,
  ) async {
    await mount(
      tester,
      const TransactionListScreen(),
      width: 1023,
      review: true,
    );
    final side = find.byKey(const ValueKey('app-side-navigation'));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(side, findsNothing);
    await tester.enterText(find.byType(TextField), '장하윤');
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1024, 1000);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(side, findsOneWidget);
    expect(tester.getTopLeft(side).dx, 0);
    expect(find.text('장하윤'), findsWidgets);
    expect(find.byKey(const ValueKey('review-1')), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('full compact row date at 320 and 150% dark=$dark', (
      tester,
    ) async {
      final records = _Records(review: true);
      final large = records.values.firstWhere((item) => item.id == 'review-10');
      records.values
        ..clear()
        ..add(large);
      final person = PersonHistory.group(_People(review: true).items, [
        large,
      ]).firstWhere((item) => item.records.isNotEmpty);
      for (final (name, screen, rowKey, date) in [
        ('records', const TransactionListScreen(), large.id, '10.25'),
        ('home', const HomeScreen(), 'home-record-${large.id}', '2026.10.25'),
        (
          'person-history',
          PersonDetailScreen(person: person, onRefresh: () async {}),
          'person-history-${large.id}',
          '2026.10.25',
        ),
      ]) {
        final key = await mount(
          tester,
          screen,
          width: 320,
          scale: 1.5,
          dark: dark,
          records: records,
        );
        final row = find.byKey(ValueKey(rowKey));
        await tester.scrollUntilVisible(
          row,
          140,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        final dateFinder = find.descendant(
          of: row,
          matching: find.textContaining(date),
        );
        final paragraph = tester.renderObject<RenderParagraph>(dateFinder);
        final text = paragraph.text.toPlainText();
        final offset = text.indexOf(date);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + date.length),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: name);
        expect(boxes, hasLength(1), reason: name);
        expect(
          boxes.single.right,
          lessThanOrEqualTo(paragraph.size.width + .5),
          reason: name,
        );
        final amount = find.descendant(
          of: row,
          matching: find.text('123,456,789,012원'),
        );
        final direction = find.descendant(
          of: row,
          matching: find.text('받은 마음'),
        );
        expect(
          tester.getTopLeft(amount).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(dateFinder).dy),
        );
        expect(
          tester.getTopLeft(direction).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(dateFinder).dy),
        );
        expect(tester.takeException(), isNull);
        await capture(
          tester,
          key,
          'narrow-$name-12-digit-${dark ? 'dark' : 'light'}',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }

  testWidgets('desktop ledger columns keep a long name and 12-digit amount', (
    tester,
  ) async {
    const longName = '최가람 (동네 책모임에서 함께 활동한 친구)';
    const bigAmount = '123,456,789,012원';
    for (final isPeople in [false, true]) {
      await mount(
        tester,
        isPeople
            ? const RelationshipListScreen()
            : const TransactionListScreen(),
        width: 1024,
        review: true,
      );
      final row = find.byKey(
        ValueKey(isPeople ? 'person-review-person-4' : 'review-10'),
      );
      if (row.evaluate().isEmpty) {
        final scrollable = find
            .descendant(
              of: find.byKey(const ValueKey('record-list')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(row, 120, scrollable: scrollable);
      }
      Finder cell(String value) =>
          find.descendant(of: row, matching: find.text(value));
      final labels = isPeople
          ? [longName, '친구', '2026.12.15', '200,000원', bigAmount]
          : [longName, '결혼 축의금 수령', '10.25', '받은 마음', bigAmount];
      final cells = labels.map((label) => tester.getRect(cell(label))).toList();
      for (var index = 1; index < cells.length; index++) {
        expect(cells[index - 1].right, lessThan(cells[index].left));
        expect(cells[index - 1].center.dy, closeTo(cells[index].center.dy, .1));
      }
      final paragraph = tester.renderObject<RenderParagraph>(cell(bigAmount));
      expect(
        paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: bigAmount.length),
        ),
        hasLength(1),
      );
      expect(
        tester.widget<Text>(cell(longName)).overflow,
        TextOverflow.ellipsis,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('desktop Tab follows record order; Enter and Escape work', (
    tester,
  ) async {
    final key = await mount(tester, const TransactionListScreen(), width: 1024);
    bool focusWithin(Key key) {
      var found = false;
      FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
        element,
      ) {
        if (element.widget.key != key) return true;
        found = true;
        return false;
      });
      return found;
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.tab);
    expect(focusWithin(const ValueKey('app-side-navigation')), isTrue);
    const first = ValueKey('received');
    const second = ValueKey('sent');
    for (var i = 0; i < 16 && !focusWithin(first); i++) {
      expect(focusWithin(second), isFalse);
      await press(LogicalKeyboardKey.tab);
    }
    expect(focusWithin(first), isTrue);
    await capture(tester, key, 'r2-desktop-row-focus');
    await press(LogicalKeyboardKey.enter);
    expect(find.text('함께해 줘서 고마웠던 날'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(find.text('함께해 줘서 고마웠던 날'), findsNothing);
    expect(focusWithin(first), isTrue);
    await press(LogicalKeyboardKey.tab);
    expect(focusWithin(second), isTrue);
    await press(LogicalKeyboardKey.enter);
    await tester.tap(find.byKey(const ValueKey('delete-sent')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(second), findsOneWidget);
  });

  for (final (monthFails, recentFails) in [
    (true, true),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'home retry isolates the failed sections: month=$monthFails recent=$recentFails',
      (tester) async {
        final summary = _Summary(
          summaryError: monthFails ? '이 달의 기록 오류' : null,
        );
        final records = _Records()..failure = recentFails ? '최근 기록 오류' : null;
        await mount(
          tester,
          const HomeScreen(),
          records: records,
          summary: summary,
        );
        final error = find.byType(AppErrorState);
        expect(error, findsOneWidget);
        expect(
          tester.widget(error).key,
          ValueKey(
            monthFails && recentFails
                ? 'home-combined-error'
                : monthFails
                ? 'home-month-error'
                : 'home-recent-error',
          ),
        );
        final retry = find.text('다시 불러오기');
        expect(retry, findsOneWidget);
        expect(
          finderForMonth('income'),
          monthFails ? findsNothing : findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('home-record-sent')),
          recentFails ? findsNothing : findsOneWidget,
        );
        expect(summary.requests, 1);
        expect(records.requests, 1);
        summary.summaryError = null;
        records.failure = null;
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(summary.requests, monthFails ? 2 : 1);
        expect(records.requests, recentFails ? 2 : 1);
        expect(error, findsNothing);
        expect(finderForMonth('income'), findsOneWidget);
        expect(find.byKey(const ValueKey('home-record-sent')), findsOneWidget);
      },
    );
  }

  testWidgets(
    'record direction chips offer keyboard focus and filter closes with Escape',
    (tester) async {
      await mount(tester, const TransactionListScreen());
      final direction = find.byKey(const ValueKey('filter-all'));
      final choice = find.descendant(
        of: direction,
        matching: find.byType(ChoiceChip),
      );
      expect(tester.widget<ChoiceChip>(choice).showCheckmark, isFalse);
      final filter = find.byKey(const ValueKey('record-filters'));
      for (final target in [direction, filter]) {
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
      }
      bool hasFocus(Finder target) =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<RecordDirectionChip>()
              ?.key ==
          tester.widget(target).key;
      for (var i = 0; i < 12 && !hasFocus(direction); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(hasFocus(direction), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expectRecordSummary(1, sent: '100,000원');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('장부 분류'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('장부 분류'), findsNothing);
    },
  );

  testWidgets('home leads with action, month and recent records before tools', (
    tester,
  ) async {
    await mount(tester, const HomeScreen(), review: true);
    final scrollable = find.byType(Scrollable);
    final position = tester.state<ScrollableState>(scrollable).position;
    final ordered = <double>[];
    for (final name in [
      'home-add-record',
      'home-month-heading',
      'home-recent-heading',
      'home-record-review-0',
      'home-record-review-2',
      'home-reception',
      'home-backup-reminder',
    ]) {
      final target = find.byKey(ValueKey(name));
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 140, scrollable: scrollable);
        await tester.pumpAndSettle();
      }
      ordered.add(tester.getTopLeft(target).dy + position.pixels);
      if (name == 'home-record-review-2') {
        expect(position.pixels, 0);
        expect(target.hitTestable(), findsOneWidget);
      }
    }
    expect(ordered.toSet(), hasLength(ordered.length));
    expect(ordered, ordered.toList()..sort());
  });

  testWidgets(
    'home month cards stack at 390 with a 12-digit amount and large text',
    (tester) async {
      final key = await mount(
        tester,
        const HomeScreen(),
        scale: 1.5,
        review: true,
        incomeOverride: 123456789012,
      );
      final received = tester.getRect(finderForMonth('income'));
      final sent = tester.getRect(finderForMonth('expense'));
      expect(received.left, sent.left);
      expect(received.bottom, lessThan(sent.top));
      expect(find.text('123,456,789,012원'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, key, 'review-home-390-large-amount');
    },
  );

  testWidgets('record details open a prefilled edit form and cancel safely', (
    tester,
  ) async {
    await mount(tester, const TransactionListScreen());
    await tester.tap(find.byKey(const ValueKey('sent')));
    await tester.pumpAndSettle();
    final edit = find.widgetWithText(FilledButton, '기록 수정');
    expect(edit, findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final person = find.byKey(const ValueKey('record-person'));
    final amount = find.byKey(const ValueKey('record-amount'));
    expect(tester.widget<TextFormField>(person).controller!.text, '김서연');
    expect(tester.widget<TextFormField>(amount).controller!.text, '100,000');
    expect(find.text('수정 내용 저장'), findsOneWidget);
    await tester.enterText(amount, '123');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('discard-leave')));
    await tester.pumpAndSettle();
    expect(find.text('100,000원'), findsWidgets);
    expect(find.text('123원'), findsNothing);
  });

  testWidgets('home title stays visible at 320 with enlarged text', (
    tester,
  ) async {
    await mount(tester, const HomeScreen(), width: 320, scale: 1.5);
    final title = tester.renderObject<RenderParagraph>(find.text('상부상조'));
    expect(title.didExceedMaxLines, isFalse);
    final recent = find.byKey(const ValueKey('home-recent-heading'));
    final word = find.descendant(of: recent, matching: find.text('주고받은'));
    final boxes = tester.renderObject<RenderParagraph>(word)
        .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 4));
    expect(boxes.map((box) => box.top).toSet(), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 1024.0, 1440.0]) {
    for (final dark in [false, true]) {
      testWidgets('large text gives record names the full row at $width/$dark', (
        tester,
      ) async {
        final records = _Records();
        records.values
          ..clear()
          ..addAll([
            for (var i = 0; i < 10; i++)
              Transaction(
                id: 'name-$i',
                userId: 'qa',
                categoryId: 'sys-01',
                amount: i == 0 ? 123456789012 : 50000,
                type: 'expense',
                transactionDate: _fixtureDate,
                createdAt: _fixtureDate,
                counterpartyName: '예시사람0$i',
              ),
          ]);
        await mount(tester, const TransactionListScreen(),
          width: width, dark: dark, scale: 1.5, records: records);
        final scrollable = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ).first;
        for (var i = 0; i < 10; i++) {
          final name = find.text('예시사람0$i');
          await tester.scrollUntilVisible(name, 90, scrollable: scrollable);
          final paragraph = tester.renderObject<RenderParagraph>(name);
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(tester.widget<Text>(name).maxLines, 2);
        }
        expect(find.text('방향'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

Finder finderForMonth(String direction) =>
    find.byKey(ValueKey('month-total-$direction'));

void expectRecordSummary(int count, {String? sent, String? received}) {
  final summary = find.byKey(const ValueKey('record-summary'));
  Finder item(String label) =>
      find.descendant(of: summary, matching: find.text(label));
  expect(item('$count건'), findsOneWidget);
  expect(
    find.descendant(of: summary, matching: find.textContaining('보냄')),
    sent == null ? findsNothing : findsOneWidget,
  );
  expect(
    find.descendant(of: summary, matching: find.textContaining('받음')),
    received == null ? findsNothing : findsOneWidget,
  );
  if (sent != null) expect(item('보냄 $sent'), findsOneWidget);
  if (received != null) expect(item('받음 $received'), findsOneWidget);
}
