import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/core/app_info.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/main.dart';
import 'package:sangbu_sangjo/providers/analytics_provider.dart';
import 'package:sangbu_sangjo/providers/auth_provider.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/providers/relationship_provider.dart';
import 'package:sangbu_sangjo/providers/transaction_provider.dart';
import 'package:sangbu_sangjo/screens/auth/profile_setup_screen.dart';
import 'package:sangbu_sangjo/screens/home/home_screen.dart';
import 'package:sangbu_sangjo/widgets/app_shell.dart';
import 'package:sangbu_sangjo/widgets/ledger_group_row.dart';

/// 실제 장부 저장소 자리에 끼우는 감시용 가짜. 불린 메서드를 모두 적는다.
/// 홈이 읽는 네 가지만 답하고, 그 밖의 호출(쓰기·백업 등)은 실패한다.
class _SpyStore implements LocalStore {
  _SpyStore({this.hasLedger = false});

  final bool hasLedger;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>?> getProfile() async {
    calls.add('getProfile');
    if (!hasLedger) return null;
    return {
      'id': 'local-user',
      'email': '',
      'username': '시험',
      'full_name': '시험',
      'is_active': true,
      'created_at': '2026-01-01T00:00:00',
    };
  }

  @override
  Future<List<Map<String, dynamic>>> listCategories() async {
    calls.add('listCategories');
    return [];
  }

  @override
  Future<Map<String, dynamic>> listTransactions({
    int skip = 0,
    int limit = 20,
    String? type,
  }) async {
    calls.add('listTransactions');
    return {
      'total': 1,
      'items': [
        {
          'id': 'kept',
          'user_id': 'local-user',
          'category_id': 'sys-01',
          'amount': 70000,
          'type': 'expense',
          'transaction_date': '2026-11-01',
          'counterparty_name': '보관 확인용',
          'created_at': '2026-11-01T00:00:00',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> summary({int? year, int? month}) async {
    calls.add('summary');
    return {
      'year': year,
      'month': month,
      'income': 0,
      'expense': 70000,
      'balance': -70000,
      'income_count': 0,
      'expense_count': 1,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add('${invocation.memberName}');
    return super.noSuchMethod(invocation);
  }
}

class _NetworkSpy extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    return super.createHttpClient(context);
  }
}

/// 화면 동작에 늘 따라오는 Flutter 내부 채널. 저장·공유·카메라·알림 플러그인은 여기 없다.
const _frameworkChannels = {
  'flutter/accessibility',
  'flutter/mousecursor',
  'flutter/navigation',
  'flutter/restoration',
  'flutter/semantics',
  'flutter/textinput',
};

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// 프로바이더에 가짜 저장소를 전달하고 `main()`과 같은 구성으로 앱 전체를 띄운다.
Future<void> _pumpApp(
  WidgetTester tester, {
  required LocalStore store,
  double width = 390,
  double height = 844,
  double scale = 1,
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final theme = ThemeModeController(store: MemoryThemeModeStore());
  await theme.setMode(mode);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeModeController>.value(value: theme),
        Provider<LeeeoAppConfig>.value(value: buildAppInfo(version: null)),
        ChangeNotifierProvider(create: (_) => AuthProvider(store: store)),
        ChangeNotifierProvider(
          create: (_) => TransactionProvider(store: store),
        ),
        ChangeNotifierProvider(create: (_) => CategoryProvider(store: store)),
        ChangeNotifierProvider(create: (_) => AnalyticsProvider(store: store)),
        ChangeNotifierProvider(
          create: (_) => RelationshipProvider(store: store),
        ),
      ],
      child: const SangbuSangjoApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// 연습 장부에는 저장·백업·내보내기·공유·추가·삭제 조작과 실제 장부 이동이 없다.
void _expectPracticeOnly() {
  expect(_key('practice-banner'), findsOneWidget);
  expect(find.byType(AppNavigation), findsNothing);
  expect(find.byType(FloatingActionButton), findsNothing);
  expect(find.byType(TextField), findsNothing);
  for (final icon in [
    Icons.add,
    Icons.backup_outlined,
    Icons.delete_outline,
    Icons.edit_outlined,
    Icons.person_add_outlined,
    Icons.share_outlined,
    Icons.notifications_none_outlined,
  ]) {
    expect(find.byIcon(icon), findsNothing, reason: '$icon');
  }
}

/// 받은/보낸 → 사람별 → 월별 합계를 한 바퀴 돌고 끝낸다.
Future<void> _walkTour(WidgetTester tester) async {
  _expectPracticeOnly();
  expect(find.text('예시 A'), findsWidgets);
  expect(find.text('예시 B'), findsWidgets);
  final group = tester.widgetList<LedgerGroupRow>(find.byType(LedgerGroupRow));
  expect(group.map((row) => (row.first, row.last)), [
    (true, false),
    (false, false),
    (false, false),
    (false, true),
  ]);
  await _tap(tester, _key('practice-filter-income'));
  expect(_key('practice-record-a-given'), findsNothing);
  expect(_key('practice-record-a-received'), findsOneWidget);
  await _tap(tester, _key('practice-filter-expense'));
  expect(_key('practice-record-a-given'), findsOneWidget);
  expect(_key('practice-record-a-received'), findsNothing);

  // 기록을 누르면 그 사람의 기록이 펼쳐진 사람별 화면으로 간다.
  await _tap(
    tester,
    find.descendant(
      of: _key('practice-record-a-given'),
      matching: find.text('예시 A'),
    ),
  );
  _expectPracticeOnly();
  expect(_key('practice-record-a-received'), findsOneWidget);
  expect(_key('practice-record-b-given'), findsNothing);
  await _tap(tester, _key('practice-person-b'));
  expect(_key('practice-record-b-given'), findsOneWidget);
  expect(_key('practice-record-a-received'), findsNothing);

  await _tap(tester, _key('practice-next'));
  _expectPracticeOnly();
  final april = _key('practice-month-4');
  expect(
    find.descendant(of: april, matching: find.text('30,000원')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: april, matching: find.text('10,000원')),
    findsOneWidget,
  );
  await _tap(
    tester,
    find.descendant(of: april, matching: _key('month-total-income')),
  );
  _expectPracticeOnly();
  expect(_key('practice-record-a-received'), findsOneWidget);
  expect(_key('practice-record-b-given'), findsNothing);

  // 상세 시트도 저장·공유 없이 닫기만 있다.
  await _tap(
    tester,
    find.descendant(
      of: _key('practice-record-a-received'),
      matching: find.text('예시 A'),
    ),
  );
  expect(find.byType(BottomSheet), findsOneWidget);
  expect(find.byIcon(Icons.share_outlined), findsNothing);
  expect(find.text('결혼식 · 2026년 4월 18일'), findsOneWidget);
  await _tap(tester, find.text('닫기'));

  await _tap(tester, _key('practice-previous'));
  await _tap(tester, _key('practice-next'));
  await _tap(tester, _key('practice-next'));
  expect(_key('practice-banner'), findsNothing);
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  testWidgets(
    'first visit tour never touches the ledger store, plugins or network',
    (tester) async {
      final store = _SpyStore();
      final network = _NetworkSpy();
      HttpOverrides.global = network;
      addTearDown(() => HttpOverrides.global = null);
      // 지연 목록의 '있다/없다' 확인이 화면 밖에 좌우되지 않도록 길게 띄운다.
      await _pumpApp(tester, store: store, height: 2400);
      expect(find.byType(ProfileSetupScreen), findsOneWidget);
      // 감시가 살아 있는지: 앱 시작은 가짜 저장소를 읽는다.
      expect(store.calls, ['getProfile']);
      await tester.enterText(_key('profile-name'), '입력하던 이름');
      await tester.pumpAndSettle();
      store.calls.clear();

      final channels = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.allMessagesHandler = (channel, handler, message) {
        if (channel == 'flutter/platform') {
          final method = const JSONMethodCodec()
              .decodeMethodCall(message)
              .method;
          if (method.startsWith('Clipboard.')) channels.add(method);
        } else if (!_frameworkChannels.contains(channel)) {
          channels.add(channel);
        }
        return handler?.call(message);
      };
      addTearDown(() => messenger.allMessagesHandler = null);

      await _tap(tester, _key('practice-open'));
      await _walkTour(tester);

      expect(store.calls, isEmpty);
      expect(channels, isEmpty);
      expect(network.clients, 0);
      expect(find.byType(ProfileSetupScreen), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_key('profile-name')).controller!.text,
        '입력하던 이름',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'existing ledger home is unchanged after visiting the tour from settings',
    (tester) async {
      final store = _SpyStore(hasLedger: true);
      await _pumpApp(tester, store: store, height: 2400);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        store.calls,
        unorderedEquals([
          'getProfile',
          'listCategories',
          'listTransactions',
          'summary',
        ]),
      );
      List<String?> homeTexts() => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(HomeScreen),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data ?? text.textSpan?.toPlainText())
          .toList();
      await tester.scrollUntilVisible(find.text('보관 확인용'), 200);
      final before = homeTexts();
      await tester.tap(_key('home-settings'));
      await tester.pumpAndSettle();
      store.calls.clear();

      await tester.scrollUntilVisible(_key('practice-open'), 200);
      await _tap(tester, _key('practice-open'));
      expect(find.text('보관 확인용'), findsNothing);
      await _walkTour(tester);

      expect(store.calls, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(homeTexts(), before);
      expect(store.calls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('opening a monthly total brings its records into view', (
    tester,
  ) async {
    await _pumpApp(tester, store: _SpyStore());
    await _tap(tester, _key('practice-open'));
    await _tap(tester, _key('practice-tab-2'));
    await tester.scrollUntilVisible(
      _key('practice-month-5'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(
      tester,
      find.descendant(
        of: _key('practice-month-5'),
        matching: _key('month-total-income'),
      ),
    );
    expect(
      find
          .descendant(
            of: _key('practice-record-b-received'),
            matching: find.text('예시 B'),
          )
          .hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('system back leaves the tour at any step', (tester) async {
    await _pumpApp(tester, store: _SpyStore());
    await _tap(tester, _key('practice-open'));
    await _tap(tester, _key('practice-next'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key('practice-banner'), findsNothing);
    expect(find.byType(ProfileSetupScreen), findsOneWidget);
  });

  for (final view in const [
    (width: 320.0, scale: 1.5, mode: ThemeMode.dark),
    (width: 390.0, scale: 1.0, mode: ThemeMode.light),
    (width: 1440.0, scale: 1.0, mode: ThemeMode.light),
  ]) {
    testWidgets(
      'tour steps fit with 48dp targets at ${view.width.toInt()} x${view.scale}',
      (tester) async {
        await _pumpApp(
          tester,
          store: _SpyStore(),
          width: view.width,
          scale: view.scale,
          mode: view.mode,
        );
        await _tap(tester, _key('practice-open'));
        for (var step = 0; step < 3; step++) {
          expect(_key('practice-banner').hitTestable(), findsOneWidget);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.drag(find.byType(ListView), const Offset(0, -2000));
          await tester.pumpAndSettle();
          expect(_key('practice-banner').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          if (step < 2) await _tap(tester, _key('practice-next'));
        }
      },
    );
  }
}
