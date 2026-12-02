import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/core/in_app_browser.dart';
import 'package:sangbu_sangjo/widgets/in_app_browser_notice.dart';

void main() {
  test('recognizes known app tokens, not ordinary browsers or OS webviews', () {
    for (final (agent, browser) in [
      ('Android KAKAOTALK 25.0', InAppBrowser.kakao),
      ('iPhone Instagram 366.0', InAppBrowser.instagram),
      ('iPhone [FBAN/FBIOS;FBAV/499]', InAppBrowser.facebook),
      ('Android NAVER(inapp; search; 1200)', InAppBrowser.naver),
      ('iPhone Safari Line/15.3', InAppBrowser.line),
      ('Android Chrome Safari EdgA/140', null),
      ('iPhone Version/18.0 Mobile Safari', null),
      ('Android; wv Chrome/120 Safari', null),
      ('example Online/14', null),
    ]) {
      expect(InAppBrowser.detect(agent), browser, reason: agent);
    }
    expect(androidBrowserIntent, startsWith('intent://sangsang.leeeo.app/'));
    expect(androidBrowserIntent, isNot(contains('package=')));
  });

  testWidgets(
    'iOS copy action exposes only the fixed link and does not gate entry',
    (tester) async {
      Object? copied;
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments;
        return null;
      });
      addTearDown(
        () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const InAppBrowserNotice(userAgent: 'iPhone KAKAOTALK'),
                FilledButton(onPressed: () {}, child: const Text('내 기록장 시작하기')),
              ],
            ),
          ),
        ),
      );
      expect(find.textContaining('기존 기록은 평소 쓰던 브라우저'), findsOneWidget);
      expect(find.text('내 기록장 시작하기'), findsOneWidget);
      await tester.tap(find.text('다른 브라우저로 열기'));
      await tester.pumpAndSettle();
      expect(copied, {'text': publicAppLink});
      expect(find.text('평소 쓰던 브라우저를 열고 주소창에 붙여넣으세요.'), findsOneWidget);
    },
  );
}
