// Browser Notification API on web; unsupported elsewhere.
export 'web_notifications_stub.dart'
    if (dart.library.js_interop) 'web_notifications_web.dart';
