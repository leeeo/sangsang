import 'package:web/web.dart' as web;

String get browserUserAgent => web.window.navigator.userAgent;
void openIntent(String uri) => web.window.location.assign(uri);
