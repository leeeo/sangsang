import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/widgets/text_share_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> shares;

  setUp(() {
    shares = [];
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      shares.add(call);
      return '';
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(shareChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> open(
    WidgetTester tester,
    String text, {
    bool publicLink = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showTextShareDialog(
                context,
                text: text,
                publicLink: publicLink,
              ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets('no-key public link falls back to the system share sheet', (
    tester,
  ) async {
    await open(tester, sangsangPublicLink, publicLink: true);
    expect(find.text('카카오톡'), findsNothing);
    expect(shares, isEmpty);
    await tester.tap(find.text('시스템으로 공유'));
    await tester.pumpAndSettle();
    expect(shares.single.method, 'share');
    expect(shares.single.arguments['text'], 'https://sangsang.leeeo.app/');
  });

  testWidgets('settlement preview sends only explicitly approved totals', (
    tester,
  ) async {
    final text = settlementShareText(count: 5, total: '100,000');
    await open(tester, text);
    expect(find.text('건수와 전체 합계만 보냅니다. 받는 사람을 확인하세요.'), findsOneWidget);
    expect(shares, isEmpty);
    await tester.tap(find.text('시스템으로 공유'));
    await tester.pumpAndSettle();
    expect(
      shares.single.arguments['text'],
      '축의대 정산 요약\n확인 완료 5건 · 합계 100,000원',
    );
  });

  testWidgets('share failure leaves the preview and clipboard available', (
    tester,
  ) async {
    final clipboard = <MethodCall>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(shareChannel, (_) async {
      throw PlatformException(code: 'not-supported');
    });
    await open(tester, sangsangPublicLink, publicLink: true);
    await tester.tap(find.text('시스템으로 공유'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.textContaining('복사해 붙여넣으세요'), findsOneWidget);
    await tester.tap(find.text('복사'));
    await tester.pumpAndSettle();
    expect(clipboard.single.arguments['text'], sangsangPublicLink);
    expect(find.text('복사했어요.'), findsOneWidget);
  });
}
