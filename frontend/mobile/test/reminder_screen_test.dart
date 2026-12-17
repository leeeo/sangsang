import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/event_reminders.dart';
import 'package:sangbu_sangjo/screens/reminders/reminder_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_reminder_platform.dart';

final _now = DateTime(2026, 12, 9, 10);

Future<EventReminderStore> _store(
  WidgetTester tester, {
  List<EventReminder> events = const [],
  bool enabled = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store =
      await tester.runAsync(EventReminderStore.open) as EventReminderStore;
  await tester.runAsync(() async {
    await store.saveEvents(events);
    await store.saveSettings(ReminderSettings(enabled: enabled));
  });
  return store;
}

Future<void> _open(
  WidgetTester tester,
  EventReminderStore store,
  FakeReminderPlatform platform, {
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: ReminderScreen(store: store, platform: platform, now: () => _now),
    ),
  );
  await tester.pumpAndSettle();
}

EventReminder _event(String id, String title, DateTime date, {int lead = 1}) =>
    EventReminder(id: id, title: title, date: date, leadDays: lead);

void main() {
  testWidgets('1.1.6에서 예약해 둔 알림은 올린 뒤에도 보이고, 일정을 더해도 남는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store =
        await tester.runAsync(EventReminderStore.open) as EventReminderStore;
    final armed = DateTime(2026, 12, 24, 14, 30);
    final platform = FakeReminderPlatform(legacy: armed);
    await _open(tester, store, platform);

    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    expect(find.text('예약해 둔 알림'), findsOneWidget);

    await tester.runAsync(
      () => syncReminders(store, platform, now: _now),
    );
    expect(platform.scheduled, [armed]);
    expect(platform.cancels, 0);

    // A second start must not add it again.
    await _open(tester, store, platform);
    expect(store.events, hasLength(1));
  });

  testWidgets('처음에는 꺼져 있고, 켜기 전에도 일정은 볼 수 있다', (tester) async {
    final store = await _store(
      tester,
      events: [_event('a', '지인 결혼식', DateTime(2026, 12, 20))],
    );
    final platform = FakeReminderPlatform();
    await _open(tester, store, platform);

    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    expect(find.text('지인 결혼식'), findsOneWidget);
    expect(find.text('D-11'), findsOneWidget);
    expect(find.text('다음 알림:', findRichText: true), findsNothing);
    expect(platform.scheduled, isNull);
    expect(platform.requests, 0);
  });

  testWidgets('켜면 설명을 보여 주고 권한을 받은 뒤 예약한다', (tester) async {
    final store = await _store(
      tester,
      events: [_event('a', '지인 결혼식', DateTime(2026, 12, 20))],
    );
    final platform = FakeReminderPlatform(granted: false);
    await _open(tester, store, platform);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('알림을 켤까요?'), findsOneWidget);
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(platform.requests, 0);
    expect(store.settings.enabled, isFalse);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('권한 요청'));
    await tester.pumpAndSettle();
    expect(platform.requests, 1);
    expect(store.settings.enabled, isTrue);
    expect(platform.scheduled, [DateTime(2026, 12, 19, 9)]);
    expect(find.text('경조사 알림을 켰어요.'), findsOneWidget);
    expect(find.textContaining('다음 알림: 2026년 12월 19일'), findsOneWidget);
  });

  testWidgets('권한을 거절하면 켜지지 않고 안내하며 장부는 계속 쓸 수 있다', (tester) async {
    final store = await _store(tester);
    final platform = FakeReminderPlatform(
      granted: false,
      grantOnRequest: false,
    );
    await _open(tester, store, platform);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('권한 요청'));
    await tester.pumpAndSettle();
    expect(store.settings.enabled, isFalse);
    expect(platform.scheduled, isNull);
    expect(find.textContaining('알림 권한이 꺼져 있어요'), findsOneWidget);
    expect(find.text('Android 알림 설정 열기'), findsOneWidget);
  });

  testWidgets('끄면 예약을 모두 취소하고 일정은 남긴다', (tester) async {
    final store = await _store(
      tester,
      events: [_event('a', '지인 결혼식', DateTime(2026, 12, 20))],
      enabled: true,
    );
    final platform = FakeReminderPlatform();
    await _open(tester, store, platform);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(store.settings.enabled, isFalse);
    expect(platform.cancels, 1);
    expect(store.events, hasLength(1));
    expect(find.text('알림을 껐어요. 일정은 그대로 남아 있어요.'), findsOneWidget);
    expect(find.text('지인 결혼식'), findsOneWidget);
  });

  testWidgets('일정을 추가·수정·삭제하면 켜져 있는 동안 예약이 따라간다', (tester) async {
    final store = await _store(tester, enabled: true);
    final platform = FakeReminderPlatform();
    await _open(tester, store, platform);
    expect(find.textContaining('아직 일정이 없어요'), findsOneWidget);
    expect(find.text('앞으로 알릴 일정이 없어요.'), findsOneWidget);

    await tester.tap(find.text('일정 추가'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '저장'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), '친구 결혼식');
    await tester.tap(find.text('날짜 선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();
    expect(find.text('일정을 추가했어요.'), findsOneWidget);
    expect(store.events.single.title, '친구 결혼식');
    expect(
      store.events.single.date,
      DateTime(2026, 12, 9),
      reason: '선택한 날짜는 오늘로 시작',
    );
    expect(platform.scheduled, isNull, reason: '하루 전 9시는 이미 지났다');

    await tester.tap(find.text('친구 결혼식'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1일 전').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('당일').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();
    expect(store.events.single.leadDays, 0);
    expect(find.text('일정을 고쳤어요.'), findsOneWidget);

    await tester.tap(find.byTooltip('친구 결혼식 일정 지우기'));
    await tester.pumpAndSettle();
    expect(store.events, isEmpty);
    expect(find.text('일정을 지웠어요.'), findsOneWidget);
  });

  testWidgets('Android는 꺼져 있던 동안 지난 알림을 한 번 알려 준다고 안내한다', (tester) async {
    final store = await _store(tester);
    await _open(tester, store, FakeReminderPlatform());
    expect(
      find.textContaining('꺼져 있던 동안 지난 알림은 다시 켠 뒤 한 번 알려 드려요(3일 이내)'),
      findsOneWidget,
    );
  });

  testWidgets('웹은 열었을 때 알려 준다는 사실을 숨기지 않는다', (tester) async {
    final store = await _store(tester);
    final platform = FakeReminderPlatform(scheduledDelivery: false);
    await _open(tester, store, platform);
    expect(find.textContaining('웹에서는 정한 시각 이후에 앱을 열면 알려 드려요'), findsOneWidget);
    expect(find.textContaining('꺼져 있던 동안'), findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.textContaining('브라우저의 알림 권한'), findsOneWidget);
    await tester.tap(find.text('권한 요청'));
    await tester.pumpAndSettle();
    expect(find.textContaining('웹에서는 정한 시각 이후에 앱을 열면 알려 드려요.'), findsWidgets);
    expect(platform.scheduled, isNull, reason: '웹은 예약하지 않는다');
    expect(find.text('Android 알림 설정 열기'), findsNothing);
  });

  testWidgets('알림을 지원하지 않는 기기에서는 스위치를 막고 일정은 보여 준다', (tester) async {
    final store = await _store(
      tester,
      events: [_event('a', '지인 결혼식', DateTime(2026, 12, 20))],
    );
    await _open(tester, store, FakeReminderPlatform(supported: false));
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    expect(find.textContaining('알림을 보낼 수 없어요'), findsOneWidget);
    expect(find.text('지인 결혼식'), findsOneWidget);
  });

  testWidgets('시스템에서 권한을 끈 뒤 열면 경고하고 설정을 안내한다', (tester) async {
    final store = await _store(tester, enabled: true);
    await _open(tester, store, FakeReminderPlatform(granted: false));
    expect(find.textContaining('알림 권한이 꺼져 있어요'), findsOneWidget);
    expect(find.text('Android 알림 설정 열기'), findsOneWidget);
    expect(find.textContaining('다음 알림:'), findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(1440, 900)]) {
    for (final dark in [false, true]) {
      testWidgets(
        '${size.width.toInt()}폭 ${dark ? '어두운' : '밝은'} 테마에서 넘치지 않는다',
        (tester) async {
          final store = await _store(
            tester,
            events: [
              _event('a', '아주 긴 이름의 일정 ' * 3, DateTime(2026, 12, 20), lead: 7),
              _event('b', '지난 일정 보기', DateTime(2026, 11, 1)),
            ],
            enabled: true,
          );
          await _open(
            tester,
            store,
            FakeReminderPlatform(),
            size: size,
            theme: dark ? ThemeData.dark() : ThemeData.light(),
          );
          expect(find.text('지난 일정'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('일정 추가'));
          await tester.pumpAndSettle();
          expect(find.text('일정 이름'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
