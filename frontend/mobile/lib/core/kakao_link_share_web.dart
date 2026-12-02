import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _appKey = String.fromEnvironment('KAKAO_JAVASCRIPT_KEY');
const _enabled = bool.fromEnvironment('KAKAO_LINK_SHARE_ENABLED');
const _publicLink = 'https://sangsang.leeeo.app/';

// The KakaoTalk in-app browser forces the SDK's native-app path even with
// throughTalk off. Keep the ordinary system share/copy options there instead.
bool get _configured =>
    _enabled &&
    _appKey.trim().isNotEmpty &&
    !web.window.navigator.userAgent.toLowerCase().contains('kakaotalk');

@JS('Kakao')
external _Kakao? get _kakao;

extension type _Kakao(JSObject _) implements JSObject {
  external bool isInitialized();
  external void init(String key);
  @JS('Share')
  external _KakaoShare get share;
}

extension type _KakaoShare(JSObject _) implements JSObject {
  external void sendDefault(JSObject settings);
}

Future<bool>? _loading;

/// Bypass the share plugin's automatic mailto fallback. Unsupported browsers
/// must leave the choice to copy or pick a destination explicitly to the user.
Future<bool> tryWebTextShare(String text) async {
  try {
    final navigator = web.window.navigator;
    final data = web.ShareData(text: text);
    if (!navigator.canShare(data)) return false;
    await navigator.share(data).toDart;
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> prepareKakaoLink() async {
  if (!_configured) return false;
  final ready = await (_loading ??= _load());
  if (!ready) _loading = null;
  return ready;
}

Future<bool> _load() async {
  web.HTMLScriptElement? script;
  try {
    if (_kakao == null) {
      final loaded = Completer<void>();
      script = web.HTMLScriptElement()
        ..src = 'https://t1.kakaocdn.net/kakao_js_sdk/2.8.5/kakao.min.js'
        ..integrity =
            'sha384-v6JKY3z4FUkWq21oZDHZe74YvuPk/WUrVLrDHTBojHXClOSa3iXy7sCXPY1jkFbj'
        ..crossOrigin = 'anonymous'
        ..onload = ((web.Event _) {
          if (!loaded.isCompleted) loaded.complete();
        }).toJS
        ..onerror = ((web.Event _) {
          if (!loaded.isCompleted) {
            loaded.completeError(StateError('SDK load failed'));
          }
        }).toJS;
      web.document.head?.appendChild(script);
      await loaded.future.timeout(const Duration(seconds: 5));
    }
    final sdk = _kakao;
    if (sdk == null) return false;
    if (!sdk.isInitialized()) sdk.init(_appKey);
    return sdk.isInitialized();
  } catch (_) {
    script?.remove();
    return false;
  }
}

/// Called directly from a button gesture. Only the fixed public link leaves
/// this app via the SDK; it cannot accept a ledger object or user-supplied text.
bool openKakaoLink() {
  if (!_configured) return false;
  try {
    final sdk = _kakao;
    if (sdk == null || !sdk.isInitialized()) return false;
    sdk.share.sendDefault(
      {
            'objectType': 'text',
            'throughTalk': false,
            'text': '상부상조 — 경조사비 기록장',
            'link': {'webUrl': _publicLink, 'mobileWebUrl': _publicLink},
          }.jsify()
          as JSObject,
    );
    return true;
  } catch (_) {
    return false;
  }
}
