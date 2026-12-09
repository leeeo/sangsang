import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/event_reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_reminder_platform.dart';

EventReminder event(
  String id,
  DateTime date, {
  int lead = 1,
  String title = '결혼식',
}) => EventReminder(id: id, title: title, date: date, leadDays: lead);

const on = ReminderSettings(enabled: true);

void main() {
  group('알림 시각 계산', () {
    test('며칠 전 알림은 월·연 경계와 윤일을 넘어도 맞다', () {
      expect(
        fireTime(event('a', DateTime(2027, 3, 1), lead: 1), 9, 0),
        DateTime(2027, 2, 28, 9),
      );
      expect(
        fireTime(event('a', DateTime(2028, 3, 1), lead: 1), 9, 0),
        DateTime(2028, 2, 29, 9),
      );
      expect(
        fireTime(event('a', DateTime(2027, 1, 3), lead: 7), 8, 30),
        DateTime(2026, 12, 27, 8, 30),
      );
      expect(
        fireTime(event('a', DateTime(2027, 5, 5, 23, 59), lead: 0), 0, 0),
        DateTime(2027, 5, 5),
      );
    });

    test('앞으로 올 시각만 빠른 순서로 한 번씩, 상한까지만 만든다', () {
      final now = DateTime(2026, 12, 9, 10);
      final events = [
        event('late', DateTime(2027, 1, 20)),
        event('past', DateTime(2026, 12, 9), lead: 0),
        event('same-a', DateTime(2026, 12, 20)),
        event('same-b', DateTime(2026, 12, 20)),
        event('soon', DateTime(2026, 12, 11), lead: 0),
        event('today-later', DateTime(2026, 12, 10)),
      ];
      expect(upcomingFireTimes(events, now, on), [
        DateTime(2026, 12, 11, 9),
        DateTime(2026, 12, 19, 9),
        DateTime(2027, 1, 19, 9),
      ]);
      expect(
        upcomingFireTimes(
          [
            for (var i = 0; i < 40; i++)
              event(
                'e$i',
                DateTime(2027, 1, 1 + i % 28, 0),
                lead: i % 2 == 0 ? 0 : 3,
              ),
          ],
          now,
          on,
          limit: 5,
        ),
        hasLength(5),
      );
      expect(
        upcomingFireTimes(
          [event('p', DateTime(2026, 12, 9), lead: 0)],
          DateTime(2026, 12, 9, 9),
          on,
        ),
        isEmpty,
        reason: '같은 시각은 이미 지난 것으로 본다',
      );
    });

    test('알림 시각을 바꾸면 모든 일정이 따라간다', () {
      final times = upcomingFireTimes(
        [event('a', DateTime(2027, 6, 1), lead: 0)],
        DateTime(2026, 12, 9),
        const ReminderSettings(enabled: true, hour: 18, minute: 45),
      );
      expect(times, [DateTime(2027, 6, 1, 18, 45)]);
    });
  });

  group('웹에서 앱을 열었을 때 알릴 일정', () {
    final soon = event('soon', DateTime(2026, 12, 20), lead: 3);

    test('알릴 시각이 지났고 일정이 끝나지 않은 것만, 하루에 한 번', () {
      final events = [soon, event('over', DateTime(2026, 12, 1))];
      expect(dueNow(events, DateTime(2026, 12, 16, 8, 59), on, {}), isEmpty);
      expect(dueNow(events, DateTime(2026, 12, 17, 9), on, {}), [soon]);
      expect(dueNow(events, DateTime(2026, 12, 20, 23), on, {}), [soon]);
      expect(dueNow(events, DateTime(2026, 12, 21, 9), on, {}), isEmpty);
      expect(
        dueNow(events, DateTime(2026, 12, 17, 12), on, {'soon': '2026-12-17'}),
        isEmpty,
      );
      expect(
        dueNow(events, DateTime(2026, 12, 18, 12), on, {'soon': '2026-12-17'}),
        [soon],
      );
    });
  });

  group('저장', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<EventReminderStore> open() => EventReminderStore.open();

    test('처음에는 꺼져 있고 기본 시각은 오전 9시다', () async {
      final store = await open();
      expect(store.settings.enabled, isFalse);
      expect((store.settings.hour, store.settings.minute), (9, 0));
      expect(store.events, isEmpty);
    });

    test('일정과 설정을 날짜순으로 저장하고 다시 읽는다', () async {
      final store = await open();
      await store.saveEvents([
        event('b', DateTime(2027, 2, 1, 15), title: ' 둘째 '),
        event('a', DateTime(2027, 1, 1)),
      ]);
      await store.saveSettings(
        const ReminderSettings(enabled: true, hour: 7, minute: 5),
      );
      final again = EventReminderStore(await SharedPreferences.getInstance());
      expect(again.events.map((e) => e.id), ['a', 'b']);
      expect(again.events.last.title, '둘째');
      expect(again.events.last.date, DateTime(2027, 2, 1));
      expect(again.settings.enabled, isTrue);
      expect((again.settings.hour, again.settings.minute), (7, 5));
    });

    test('깨진 저장값은 버리고 앱은 계속 동작한다', () async {
      SharedPreferences.setMockInitialValues({
        'event_reminders.events': '{not json',
        'event_reminders.hour': 99,
        'event_reminders.minute': 0,
        'event_reminders.shown': '[1,2]',
      });
      final store = await open();
      expect(store.events, isEmpty);
      expect(store.settings.hour, 9);
      expect(store.shown, isEmpty);
      SharedPreferences.setMockInitialValues({
        'event_reminders.events':
            '[1, null, {"id":"ok","title":"가","date":"2027-02-30","lead":1},'
            '{"id":"ok","title":"가","date":"2027-02-28","lead":1},'
            '{"id":"ok","title":"중복","date":"2027-03-01","lead":1},'
            '{"id":"x","title":"","date":"2027-03-01","lead":1},'
            '{"id":"y","title":"가","date":"2027-03-01","lead":2},'
            '{"id":"z","title":"${'가' * 41}","date":"2027-03-01","lead":1}]',
      });
      final events = (await open()).events;
      expect(events.map((e) => e.id), ['ok']);
      expect(events.single.date, DateTime(2027, 2, 28));
    });

    test('일정은 20개까지만 저장한다', () async {
      final store = await open();
      await store.saveEvents([
        for (var i = 0; i < 25; i++) event('e$i', DateTime(2027, 1, 1 + i)),
      ]);
      expect(store.events, hasLength(reminderEventLimit));
    });
  });

  group('플랫폼에 맞추기', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    final now = DateTime(2026, 12, 9, 10);

    test('켜져 있으면 앞으로 올 시각을 모두 예약하고, 끄면 모두 취소한다', () async {
      final store = await EventReminderStore.open();
      final platform = FakeReminderPlatform();
      await store.saveEvents([event('a', DateTime(2026, 12, 20), lead: 0)]);
      await syncReminders(store, platform, now: now);
      expect(platform.scheduled, isNull, reason: '꺼져 있으면 예약하지 않는다');
      expect(platform.cancels, 1);
      await store.saveSettings(on);
      await syncReminders(store, platform, now: now);
      expect(platform.scheduled, [DateTime(2026, 12, 20, 9)]);
      await store.saveEvents([event('a', DateTime(2026, 12, 1))]);
      await syncReminders(store, platform, now: now);
      expect(platform.scheduled, isNull, reason: '지난 일정만 남으면 비운다');
    });

    test('웹은 앱을 열 때 하루 한 번, 이름 없는 문구로만 알린다', () async {
      final store = await EventReminderStore.open();
      final platform = FakeReminderPlatform(scheduledDelivery: false);
      await store.saveEvents([
        event('a', DateTime(2026, 12, 10), lead: 1, title: '민수 결혼식'),
      ]);
      expect(
        await announceDueReminders(store, platform, now: now),
        0,
        reason: '꺼짐',
      );
      await store.saveSettings(on);
      platform.granted = false;
      expect(
        await announceDueReminders(store, platform, now: now),
        0,
        reason: '권한 없음',
      );
      platform.granted = true;
      expect(await announceDueReminders(store, platform, now: now), 1);
      expect(
        await announceDueReminders(store, platform, now: now),
        0,
        reason: '오늘 이미 알림',
      );
      expect(platform.announcements, ['챙길 경조사 일정이 있어요.']);
      expect(platform.announcements.single, isNot(contains('민수')));
      expect(
        await announceDueReminders(
          store,
          platform,
          now: now.add(const Duration(days: 1)),
        ),
        1,
      );
    });

    test('앱 알림은 열었을 때 따로 알리지 않는다', () async {
      final store = await EventReminderStore.open();
      final platform = FakeReminderPlatform();
      await store.saveSettings(on);
      await store.saveEvents([event('a', DateTime(2026, 12, 10))]);
      expect(await announceDueReminders(store, platform, now: now), 0);
      expect(platform.announcements, isEmpty);
    });
  });
}
