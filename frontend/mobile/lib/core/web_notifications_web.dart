import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

bool notificationsSupported() {
  try {
    return web.window.hasProperty('Notification'.toJS).toDart;
  } catch (_) {
    return false;
  }
}

/// 'granted', 'denied', 'default' or 'unsupported'.
String notificationPermission() =>
    notificationsSupported() ? web.Notification.permission : 'unsupported';

Future<String> requestNotificationPermission() async {
  if (!notificationsSupported()) return 'unsupported';
  try {
    return (await web.Notification.requestPermission().toDart).toDart;
  } catch (_) {
    return notificationPermission();
  }
}

/// Shows through the page's service worker when there is one (the only way
/// on Android browsers), otherwise directly. Never throws: a missed
/// notification must not interrupt the ledger.
Future<void> showReminderNotification(String title, String body) async {
  if (notificationPermission() != 'granted') return;
  final options = web.NotificationOptions(body: body, tag: 'sangsang-event');
  try {
    final registration = await web.window.navigator.serviceWorker
        .getRegistration()
        .toDart;
    if (registration != null) {
      await registration.showNotification(title, options).toDart;
      return;
    }
  } catch (_) {
    // Fall through to the page-level notification.
  }
  try {
    web.Notification(title, options);
  } catch (_) {
    // Some browsers only allow notifications through a service worker.
  }
}
