bool notificationsSupported() => false;

/// 'granted', 'denied', 'default' or 'unsupported'.
String notificationPermission() => 'unsupported';

Future<String> requestNotificationPermission() async => 'unsupported';

Future<void> showReminderNotification(String title, String body) async {}
