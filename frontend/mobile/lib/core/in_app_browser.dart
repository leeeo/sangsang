import 'in_app_browser_stub.dart'
    if (dart.library.js_interop) 'in_app_browser_web.dart'
    as platform;

const publicAppLink = 'https://sangsang.leeeo.app/';
const androidBrowserIntent =
    'intent://sangsang.leeeo.app/'
    '#Intent;scheme=https;action=android.intent.action.VIEW;'
    'category=android.intent.category.BROWSABLE;'
    'SEL;action=android.intent.action.MAIN;'
    'category=android.intent.category.APP_BROWSER;end';

enum InAppBrowser {
  kakao('카카오톡'),
  instagram('인스타그램'),
  facebook('페이스북'),
  naver('네이버'),
  line('라인');

  final String label;
  const InAppBrowser(this.label);

  static InAppBrowser? detect(String agent) {
    final ua = agent.toLowerCase();
    if (ua.contains('kakaotalk')) return kakao;
    if (ua.contains('instagram')) return instagram;
    if (RegExp(r'\b(?:fban|fbav|fbiab|fbios|fb4a|fb_iab)\b').hasMatch(ua)) {
      return facebook;
    }
    if (RegExp(r'\bnaver(?:\(inapp|app|/)').hasMatch(ua)) return naver;
    if (RegExp(r'\bline/\d').hasMatch(ua)) return line;
    return null;
  }
}

String get browserUserAgent => platform.browserUserAgent;
void openAndroidBrowser() => platform.openIntent(androidBrowserIntent);
