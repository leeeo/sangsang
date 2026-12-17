import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'reminder_platform.dart';

const reminderLeadChoices = [0, 1, 3, 7];
const reminderTitleLimit = 40;
const reminderEventLimit = 20;
const reminderAlarmLimit = 30;

String leadLabel(int days) => days == 0 ? '당일' : '$days일 전';

DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _dayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// One event the user wants to be reminded of (e.g. a wedding date).
class EventReminder {
  EventReminder({
    required this.id,
    required String title,
    required DateTime date,
    required this.leadDays,
  }) : title = title.trim(),
       date = dateOnly(date);

  final String id;
  final String title;
  final DateTime date;
  final int leadDays;

  EventReminder copyWith({String? title, DateTime? date, int? leadDays}) =>
      EventReminder(
        id: id,
        title: title ?? this.title,
        date: date ?? this.date,
        leadDays: leadDays ?? this.leadDays,
      );

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'date': _dayKey(date),
    'lead': leadDays,
  };

  /// Returns null for anything that is not a well-formed reminder.
  static EventReminder? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final date = json['date'];
    final lead = json['lead'];
    if (id is! String ||
        id.isEmpty ||
        id.length > 64 ||
        title is! String ||
        title.trim().isEmpty ||
        title.trim().length > reminderTitleLimit ||
        date is! String ||
        lead is! int ||
        !reminderLeadChoices.contains(lead)) {
      return null;
    }
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(date);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final parsed = DateTime(year, month, day);
    if (parsed.month != month || parsed.day != day || year < 1900) return null;
    return EventReminder(id: id, title: title, date: parsed, leadDays: lead);
  }
}

class ReminderSettings {
  const ReminderSettings({
    this.enabled = false,
    this.hour = 9,
    this.minute = 0,
  });

  final bool enabled;
  final int hour;
  final int minute;

  ReminderSettings copyWith({bool? enabled, int? hour, int? minute}) =>
      ReminderSettings(
        enabled: enabled ?? this.enabled,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
      );
}

DateTime fireTime(EventReminder event, int hour, int minute) => DateTime(
  event.date.year,
  event.date.month,
  event.date.day - event.leadDays,
  hour,
  minute,
);

/// Future reminder instants, earliest first, one per instant, capped.
List<DateTime> upcomingFireTimes(
  Iterable<EventReminder> events,
  DateTime now,
  ReminderSettings settings, {
  int limit = reminderAlarmLimit,
}) => ({
  for (final event in events) fireTime(event, settings.hour, settings.minute),
}.where((time) => time.isAfter(now)).toList()..sort()).take(limit).toList();

/// Events whose reminder time has passed, that are not over yet, and that
/// were not already announced today. Used where nothing can fire at a time.
List<EventReminder> dueNow(
  Iterable<EventReminder> events,
  DateTime now,
  ReminderSettings settings,
  Map<String, String> shown,
) {
  final today = dateOnly(now);
  return [
    for (final event in events)
      if (!fireTime(event, settings.hour, settings.minute).isAfter(now) &&
          !event.date.isBefore(today) &&
          shown[event.id] != _dayKey(today))
        event,
  ];
}

/// Reminders live in plain preferences, apart from the ledger database, and
/// never leave the device. They are not part of backup files.
class EventReminderStore {
  EventReminderStore(this._prefs);

  static const _eventsKey = 'event_reminders.events';
  static const _enabledKey = 'event_reminders.enabled';
  static const _hourKey = 'event_reminders.hour';
  static const _minuteKey = 'event_reminders.minute';
  static const _shownKey = 'event_reminders.shown';

  final SharedPreferences _prefs;

  static Future<EventReminderStore> open() async =>
      EventReminderStore(await SharedPreferences.getInstance());

  Object? _decode(String key) {
    final text = _prefs.getString(key);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  List<EventReminder> get events {
    final stored = _decode(_eventsKey);
    final events = <EventReminder>[];
    final seen = <String>{};
    if (stored is List) {
      for (final item in stored) {
        final event = EventReminder.tryParse(item);
        if (event != null && seen.add(event.id)) events.add(event);
      }
    }
    events.sort((a, b) => a.date.compareTo(b.date));
    return events.take(reminderEventLimit).toList();
  }

  Future<void> saveEvents(Iterable<EventReminder> events) => _prefs.setString(
    _eventsKey,
    jsonEncode([
      for (final event in events.take(reminderEventLimit)) event.toJson(),
    ]),
  );

  /// Nothing has been saved in this model yet.
  bool get untouched =>
      !_prefs.containsKey(_eventsKey) && !_prefs.containsKey(_enabledKey);

  ReminderSettings get settings {
    final hour = _prefs.getInt(_hourKey);
    final minute = _prefs.getInt(_minuteKey);
    final valid =
        hour != null &&
        minute != null &&
        hour >= 0 &&
        hour < 24 &&
        minute >= 0 &&
        minute < 60;
    return ReminderSettings(
      enabled: _prefs.getBool(_enabledKey) ?? false,
      hour: valid ? hour : 9,
      minute: valid ? minute : 0,
    );
  }

  Future<void> saveSettings(ReminderSettings settings) async {
    await _prefs.setBool(_enabledKey, settings.enabled);
    await _prefs.setInt(_hourKey, settings.hour);
    await _prefs.setInt(_minuteKey, settings.minute);
  }

  Map<String, String> get shown {
    final stored = _decode(_shownKey);
    return {
      if (stored is Map)
        for (final MapEntry(:key, :value) in stored.entries)
          if (key is String && value is String) key: value,
    };
  }

  Future<void> markShown(Iterable<String> ids, DateTime now) {
    final today = _dayKey(dateOnly(now));
    final live = {for (final event in events) event.id};
    final next = {
      for (final MapEntry(:key, :value) in shown.entries)
        if (live.contains(key)) key: value,
      for (final id in ids) id: today,
    };
    return _prefs.setString(_shownKey, jsonEncode(next));
  }

  Future<void> clearShown() => _prefs.remove(_shownKey);
}

/// Version 1.1.6 kept only the armed instant, outside this store. Carries it
/// over once so that it stays visible and [syncReminders] does not cancel it.
Future<void> adoptLegacyReminder(
  EventReminderStore store,
  ReminderPlatform platform, {
  DateTime? now,
}) async {
  if (!store.untouched) return;
  final time = await platform.pending();
  if (time == null || !time.isAfter(now ?? DateTime.now())) return;
  await store.saveEvents([
    EventReminder(id: 'legacy-116', title: '예약해 둔 알림', date: time, leadDays: 0),
  ]);
  await store.saveSettings(
    ReminderSettings(enabled: true, hour: time.hour, minute: time.minute),
  );
}

/// Arms (or clears) the platform reminders to match the saved events.
Future<void> syncReminders(
  EventReminderStore store,
  ReminderPlatform platform, {
  DateTime? now,
}) async {
  final settings = store.settings;
  final times = settings.enabled
      ? upcomingFireTimes(store.events, now ?? DateTime.now(), settings)
      : const <DateTime>[];
  if (times.isEmpty) {
    await platform.cancelAll();
  } else {
    await platform.scheduleAll(times);
  }
}

/// Web has no way to fire a notification while the app is closed, so due
/// reminders are announced once per day when the app is opened. The text is
/// generic: no names or amounts.
Future<int> announceDueReminders(
  EventReminderStore store,
  ReminderPlatform platform, {
  DateTime? now,
}) async {
  if (platform.scheduledDelivery || !store.settings.enabled) return 0;
  if (!await platform.allowed()) return 0;
  final time = now ?? DateTime.now();
  final due = dueNow(store.events, time, store.settings, store.shown);
  if (due.isEmpty) return 0;
  await platform.announce('챙길 경조사 일정이 있어요.');
  await store.markShown([for (final event in due) event.id], time);
  return due.length;
}
