import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'in_app_browser.dart';

const _resultKey = 'sangsang.storage-persistence.v1';
Future<bool>? _result;

/// One in-flight check per page, and one persistence request per browser
/// origin while its local preference is available.
Future<bool> checkBrowserPersistence() => _result ??= _check();

Future<bool> _check() async {
  bool persisted = false;
  try {
    final storage = web.window.navigator.getProperty<JSObject?>('storage'.toJS);
    if (storage != null && storage.hasProperty('persisted'.toJS).toDart) {
      persisted = (await storage
              .callMethod<JSPromise<JSBoolean>>('persisted'.toJS)
              .toDart)
          .toDart;
      if (!persisted &&
          _previousResult() == null &&
          storage.hasProperty('persist'.toJS).toDart) {
        persisted = (await storage
                .callMethod<JSPromise<JSBoolean>>('persist'.toJS)
                .toDart)
            .toDart;
      }
    }
  } catch (_) {
    // This optional capability must not interrupt access to the ledger.
  }
  try {
    web.window.localStorage.setItem(_resultKey, persisted ? 'yes' : 'no');
  } catch (_) {
    // Some browser contexts deny storage access entirely.
  }
  return persisted;
}

String? _previousResult() {
  try {
    return web.window.localStorage.getItem(_resultKey);
  } catch (_) {
    return null;
  }
}

String? get browserInstallGuide {
  final ua = browserUserAgent;
  if (InAppBrowser.detect(ua) != null ||
      web.window.matchMedia('(display-mode: standalone)').matches ||
      web.window.navigator.getProperty<JSBoolean?>('standalone'.toJS)?.toDart ==
          true) {
    return null;
  }
  if (RegExp(r'iPhone|iPad|iPod').hasMatch(ua) &&
      ua.contains('Safari/') &&
      !RegExp(r'CriOS/|EdgiOS/|FxiOS/').hasMatch(ua)) {
    return 'Safari의 공유 메뉴에서 ‘홈 화면에 추가’를 선택해 보세요.';
  }
  if (RegExp(r'Chrome/|Edg/|EdgA/').hasMatch(ua) &&
      !ua.contains('; wv') &&
      (!ua.contains('Mobile') || ua.contains('Android'))) {
    return '브라우저 메뉴에 ‘앱 설치’ 또는 ‘홈 화면에 추가’가 보이면 선택해 보세요.';
  }
  return null;
}
