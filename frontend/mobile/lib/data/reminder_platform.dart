import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/web_notifications.dart' as web_notifications;

/// What the reminder screen needs from the operating system.
abstract class ReminderPlatform {
  const ReminderPlatform();

  /// Notifications can be shown at all (Android app, or a browser with the
  /// Notification API).
  bool get supported;

  /// The system fires a notification at the chosen time even when the app is
  /// closed. False on the web, where it is shown only when the app is open.
  bool get scheduledDelivery;

  Future<bool> allowed();
  Future<bool> requestPermission();
  Future<void> openSettings();
  Future<void> scheduleAll(List<DateTime> times);
  Future<void> cancelAll();
  Future<void> announce(String message);

  /// The next instant the system already has armed, if it keeps its own
  /// record of one (Android).
  Future<DateTime?> pending() async => null;

  static ReminderPlatform current() {
    if (kIsWeb) return const WebReminderPlatform();
    if (defaultTargetPlatform == TargetPlatform.android) {
      return const AndroidReminderPlatform();
    }
    return const UnsupportedReminderPlatform();
  }
}

class AndroidReminderPlatform extends ReminderPlatform {
  const AndroidReminderPlatform();

  static const _channel = MethodChannel('sangsang/reminder');

  @override
  bool get supported => true;

  @override
  bool get scheduledDelivery => true;

  @override
  Future<DateTime?> pending() async {
    final ms = await _channel.invokeMethod<int>('pending');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Future<bool> allowed() async =>
      await _channel.invokeMethod<bool>('allowed') ?? false;

  @override
  Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestPermission') ?? false;

  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('settings');

  @override
  Future<void> scheduleAll(List<DateTime> times) => _channel.invokeMethod<void>(
    'scheduleAll',
    [for (final time in times) time.millisecondsSinceEpoch],
  );

  @override
  Future<void> cancelAll() => _channel.invokeMethod<void>('cancel');

  @override
  Future<void> announce(String message) async {}
}

class WebReminderPlatform extends ReminderPlatform {
  const WebReminderPlatform();

  @override
  bool get supported => web_notifications.notificationsSupported();

  @override
  bool get scheduledDelivery => false;

  @override
  Future<bool> allowed() async =>
      web_notifications.notificationPermission() == 'granted';

  @override
  Future<bool> requestPermission() async =>
      await web_notifications.requestNotificationPermission() == 'granted';

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> scheduleAll(List<DateTime> times) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> announce(String message) =>
      web_notifications.showReminderNotification('상부상조', message);
}

class UnsupportedReminderPlatform extends ReminderPlatform {
  const UnsupportedReminderPlatform();

  @override
  bool get supported => false;

  @override
  bool get scheduledDelivery => false;

  @override
  Future<bool> allowed() async => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> scheduleAll(List<DateTime> times) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> announce(String message) async {}
}
