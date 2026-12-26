import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/core/app_theme.dart';
import 'package:sangbu_sangjo/models/analytics.dart';
import 'package:sangbu_sangjo/models/person_history.dart';
import 'package:sangbu_sangjo/models/relationship.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/providers/relationship_provider.dart';
import 'package:sangbu_sangjo/providers/transaction_provider.dart';
import 'package:sangbu_sangjo/screens/relationships/person_history_widgets.dart';
import 'package:sangbu_sangjo/screens/relationships/relationship_list_screen.dart';
import 'package:sangbu_sangjo/widgets/amount_text.dart';
import 'package:sangbu_sangjo/widgets/app_shell.dart';
import 'package:sangbu_sangjo/widgets/ledger_group_row.dart';
import 'package:sangbu_sangjo/widgets/month_total.dart';
import 'package:sangbu_sangjo/widgets/word_wrap_text.dart';

import 'person_history_test.dart' show person, record;

class _People extends RelationshipProvider {
  _People(this.items);

  @override
  final List<Relationship> items;

  @override
  Future<void> fetchRelationships() async {}

  @override
  Future<bool> createRelationship({
    required String counterpartyName,
    String? relationshipType,
    String? notes,
  }) async {
    items.add(person('saved', counterpartyName, label: relationshipType));
    notifyListeners();
    return true;
  }
}

class _Records extends TransactionProvider {
  _Records(this.items);

  @override
  final List<Transaction> items;

  @override
  Future<void> fetchTransactions({
    int skip = 0,
    int limit = 20,
    String? type,
    bool append = false,
  }) async => expect(limit, -1);
}

class _Categories extends CategoryProvider {
  @override
  Future<void> fetchCategories() async {}

  @override
  String nameById(String id) => id == 'sys-01' ? '보낸 축의금' : '받은 축의금';
}

Finder key(String id) => find.byKey(ValueKey(id));

Future<void> _mount(
  WidgetTester tester,
  _People people,
  _Records records, {
  double width = 390,
  bool dark = false,
  double scale = 1.3,
  Widget home = const RelationshipListScreen(),
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<RelationshipProvider>.value(value: people),
        ChangeNotifierProvider<TransactionProvider>.value(value: records),
        ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
      ],
      child: MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  if (home is RelationshipListScreen) {
    expect(find.bySemanticsLabel('사람별 내역을 불러오는 중'), findsOneWidget);
  }
  await tester.pumpAndSettle();
}

void main() {
  test(
    'preview groups normalized names and counts unnamed records separately',
    () {
      final result = MonthPeople.summarize([
        {'counterparty_name': '예시  하나', 'amount': 20},
        {'counterparty_name': ' 예시 하나 ', 'amount': 50},
        {'counterparty_name': '예시 둘', 'amount': 40},
        {'counterparty_name': '예시 셋', 'amount': 30},
        {'counterparty_name': '예시 넷', 'amount': 10},
        {'counterparty_name': ' ', 'amount': 1000},
      ]);
      expect(result.preview.first, (name: '예시 하나', amount: 70.0));
      expect(result.preview, hasLength(3));
      expect(result.others, 1);
      expect(result.unnamed, 1);
    },
  );

  for (final width in [390.0, 1440.0]) {
    for (final dark in [false, true]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets(
          'month total links to exact records and existing history at $width dark=$dark scale=$scale',
          (tester) async {
            const name = '긴한국어이름이여러줄에걸쳐잘보이는지확인하는아주긴시험이름';
            Transaction tx(
              String id,
              DateTime day, {
              String type = 'income',
              String? who = name,
            }) => Transaction(
              id: id,
              userId: 'local-user',
              categoryId: 'sys-15',
              amount: 30000,
              type: type,
              transactionDate: day,
              counterpartyName: who,
              eventType: 'wedding',
              createdAt: day,
            );
            final people = _People([person('p', name, label: '동료')]);
            final records = _Records([
              tx('in', DateTime(2024, 2, 29)),
              tx('old', DateTime(2024, 1, 31)),
              tx('next', DateTime(2024, 3, 1), who: '다음 달'),
              tx(
                'sent-old',
                DateTime(2024, 1, 20),
                type: 'expense',
                who: '지난달 보냄',
              ),
              tx('anonymous', DateTime(2024, 2, 1), who: null),
            ]);
            final summary = AnalyticsSummary(
              year: 2024,
              month: 2,
              income: 60000,
              expense: 0,
              balance: 60000,
              incomeCount: 2,
              expenseCount: 0,
              receivedPeople: const MonthPeople(
                [(name: name, amount: 30000.0)],
                0,
                1,
              ),
              sentPeople: const MonthPeople([], 0, 0),
            );
            await _mount(
              tester,
              people,
              records,
              width: width,
              dark: dark,
              scale: scale,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: MonthTotals(summary: summary, onReturn: () {}),
                ),
              ),
            );
            expect(find.textContaining(name), findsOneWidget);
            expect(find.text('이름 없는 기록 1건'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(find.text('2024년 2월 받은 마음'), findsOneWidget);
            expect(key('in'), findsOneWidget);
            expect(key('anonymous'), findsOneWidget);
            expect(key('old'), findsNothing);
            expect(key('next'), findsNothing);
            if (width >= AppFrame.breakpoint && scale == 1.0) {
              expect(find.text('동료 · 결혼식'), findsOneWidget);
              expect(find.text('2024.02.29'), findsWidgets);
            } else {
              expect(find.text('동료 · 결혼식 · 2024.02.29'), findsOneWidget);
            }
            await tester.tap(find.text(name));
            await tester.pumpAndSettle();
            expect(find.text('주고받은 내역'), findsOneWidget);
            expect(find.text('기록 2건'), findsOneWidget);
            await tester.pageBack();
            await tester.pumpAndSettle();
            await tester.pageBack();
            await tester.pumpAndSettle();
            await tester.ensureVisible(key('month-total-expense'));
            await tester.tap(key('month-total-expense'));
            await tester.pumpAndSettle();
            expect(find.text('2024년 2월 보낸 마음'), findsOneWidget);
            expect(find.text('이 달에는 기록이 없어요'), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final width in [390.0, 1440.0]) {
    for (final dark in [false, true]) {
      testWidgets('exchange hints are readable at $width dark=$dark', (
        tester,
      ) async {
        await _mount(
          tester,
          _People([person('empty', '미기록')]),
          _Records([
            record('received', '받은 예시', 30, 11000),
            record('same-in', '같은 예시', 29, 10000),
            record('same-out', '같은 예시', 29, 10000, sent: true),
            record('sent', '보낸 예시', 28, 10000, sent: true),
          ]),
          width: width,
          dark: dark,
        );
        final received = find.text('받은 예시');
        await tester.ensureVisible(received);
        await tester.tap(received);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(RegExp('답례할 때 참고')), findsWidgets);
        expect(find.bySemanticsLabel(RegExp('금액을 맞출 필요는 없어요')), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        final exchange = find.text('같은 예시');
        await tester.ensureVisible(exchange);
        await tester.pumpAndSettle();
        await tester.tap(exchange);
        await tester.pumpAndSettle();
        expect(find.text('주고받은 내역'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('같은 금액을 주고받았어요')), findsWidgets);
        expect(find.bySemanticsLabel(RegExp('답례할 때 참고')), findsNothing);
        expect(tester.takeException(), isNull);
      }, semanticsEnabled: true);

      testWidgets('timeline and prefill at $width, dark=$dark, scale=1.3', (
        tester,
      ) async {
        final name = width == 390 ? '예시 01 긴 한국어 이름이 줄을 바꾸는지 확인하는 문장' : '예시 01';
        final sent = record('sent', name, 25, 50000, sent: true);
        final received = record('received', name, 30, 120000);
        await _mount(
          tester,
          _People([]),
          _Records([sent, received]),
          width: width,
          dark: dark,
        );
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        final totals = find.byType(PersonAmountColumns);
        final amounts = tester.widgetList<AmountText>(
          find.descendant(of: totals, matching: find.byType(AmountText)),
        );
        expect(amounts.map((total) => (total.isExpense, total.amount)), [
          (true, 50000.0),
          (false, 120000.0),
        ]);
        expect(
          find.descendant(of: totals, matching: find.text('1건')),
          findsNWidgets(2),
        );
        expect(
          tester.widget<WordWrapText>(find.byType(WordWrapText)).text,
          contains('받은 마음이 70,000원 더 많아요.'),
        );
        expect(find.text('최근 기록 2026.11.30'), findsOneWidget);
        final newest = key('person-history-received');
        final older = key('person-history-sent');
        Finder inside(Finder row, Finder content) =>
            find.descendant(of: row, matching: content);
        await tester.ensureVisible(newest);
        expect(inside(newest, find.text(name)), findsNothing);
        expect(inside(newest, find.text('받은 축의금')), findsOneWidget);
        expect(inside(newest, find.text('2026.11.30')), findsOneWidget);
        final preview = inside(
          newest,
          find.byWidgetPredicate(
            (widget) => widget is Text && widget.data == received.memo,
          ),
        );
        expect(tester.widget<Text>(preview).overflow, TextOverflow.ellipsis);
        expect(inside(newest, find.byType(LedgerGroupRow)), findsOneWidget);
        await tester.tap(newest);
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(SelectableText, received.memo!),
          findsOneWidget,
        );
        await tester.tap(find.text('닫기'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          key('person-history-sent'),
          130,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(
          tester.getTopLeft(key('person-history-received')).dy,
          lessThan(tester.getTopLeft(key('person-history-sent')).dy),
        );
        expect(inside(older, find.byType(LedgerGroupRow)), findsOneWidget);
        await tester.tap(older);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(SelectableText, sent.memo!), findsOneWidget);
        await tester.tap(find.text('닫기'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(key('person-detail-record'));
        await tester.tap(key('person-detail-record'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextFormField>(key('record-person')).controller!.text,
          name,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('saving keeps records unchanged and updates the same detail', (
    tester,
  ) async {
    final row = record('one', ' 예시  01 ', 30, 100000);
    final people = _People([]);
    final records = _Records([row]);
    await _mount(tester, people, records);
    await tester.tap(find.text('예시 01'));
    await tester.pumpAndSettle();
    await tester.tap(key('person-detail-save'));
    await tester.pumpAndSettle();
    final name = tester.widget<TextFormField>(key('person-name'));
    expect(name.controller!.text, '예시 01');
    await tester.tap(key('person-relation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('친구').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('person-save'));
    await tester.tap(key('person-save'));
    await tester.pumpAndSettle();
    expect(people.items.single.counterpartyName, '예시 01');
    expect(people.items.single.relationshipType, '친구');
    expect(records.items.single, same(row));
    expect(row.counterpartyName, ' 예시  01 ');
    expect(key('person-detail-save'), findsNothing);
    expect(find.text('친구'), findsOneWidget);
    expect(key('person-history-one'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ambiguous records stay separate and do not offer a misleading save',
    (tester) async {
      final people = _People([person('a', '예시 01'), person('b', '예시  01')]);
      await _mount(
        tester,
        people,
        _Records([record('one', '예시\t01', 30, 100000)]),
      );
      await tester.tap(find.text('기록에만 있는 이름'));
      await tester.pumpAndSettle();
      expect(find.text('같은 이름으로 저장된 사람이 여러 명이라 기록을 따로 모았어요.'), findsOneWidget);
      expect(key('person-detail-save'), findsNothing);
      expect(key('person-history-one'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty people list and sorting are available', (tester) async {
    final rows = <Transaction>[];
    final records = _Records(rows);
    await _mount(tester, _People([]), records);
    expect(find.text('아직 주고받은 사람이 없어요'), findsOneWidget);
    rows.addAll([
      record('recent', '예시 01', 30, 10000),
      record('largest', '예시 02', 20, 100000),
    ]);
    records.notifyListeners();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('예시 01')).dy,
      lessThan(tester.getTopLeft(find.text('예시 02')).dy),
    );
    await tester.tap(find.byTooltip('사람 목록 정렬'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('금액 차이가 큰 순'),
        matching: find.byType(CheckedPopupMenuItem<PersonOrder>),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('예시 02')).dy,
      lessThan(tester.getTopLeft(find.text('예시 01')).dy),
    );
  });
}
