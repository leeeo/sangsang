import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/core/app_theme.dart';
import 'package:sangbu_sangjo/data/thanks_card.dart';
import 'package:sangbu_sangjo/models/person_history.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sangbu_sangjo/providers/auth_provider.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/providers/relationship_provider.dart';
import 'package:sangbu_sangjo/providers/transaction_provider.dart';
import 'package:sangbu_sangjo/screens/relationships/person_detail_screen.dart';

import 'person_history_test.dart' show person, record;

class _Categories extends CategoryProvider {
  @override
  Future<void> fetchCategories() async {}

  @override
  String nameById(String id) => '받은 축의금';
}

Finder _key(String id) => find.byKey(ValueKey(id));

Future<void> _openDetail(WidgetTester tester, {bool dark = false}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final people = [person('a', '예시 하나', label: 'friend')];
  final records = <Transaction>[record('r1', '예시 하나', 20, 123456), record('r2', '예시 하나', 21, 70000, sent: true)];
  final group = PersonHistory.group(people, records).single;
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => RelationshipProvider()),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
      ],
      child: MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        home: PersonDetailScreen(person: group, onRefresh: () async {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the person detail offers a thank-you card with the person name prefilled', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    expect(find.text('감사 카드 보내기'), findsWidgets);
    expect(tester.widget<TextField>(_key('thanks-to')).controller!.text, '예시 하나');
    expect(tester.widget<TextField>(_key('thanks-message')).controller!.text, ThanksEvent.wedding.defaultMessage);
  });

  testWidgets('the shared text carries the card link and none of the ledger values', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('thanks-share'));
    await tester.tap(_key('thanks-share'));
    await tester.pumpAndSettle();
    final shared = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(shared, contains('/thanks/#1'));
    for (final secret in ['123456', '70000', '합성 메모', '원']) {
      expect(shared.contains(secret), isFalse, reason: secret);
    }
    final card = ThanksCard.decode(shared.split('#').last)!;
    expect([card.event, card.to, card.message], [ThanksEvent.wedding, '예시 하나', ThanksEvent.wedding.defaultMessage]);
  });

  testWidgets('choosing 부고 답례 swaps in the respectful text and removes the stationery choices', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    expect(_key('thanks-theme-0'), findsOneWidget);
    await tester.tap(_key('thanks-event-c'));
    await tester.pumpAndSettle();
    expect(_key('thanks-theme-0'), findsNothing);
    expect(tester.widget<TextField>(_key('thanks-message')).controller!.text, ThanksEvent.condolence.defaultMessage);
    expect(find.text('조문 감사'), findsOneWidget);
  });

  testWidgets('a funeral card is shared with a formal sentence', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    await tester.tap(_key('thanks-event-c'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('thanks-share'));
    await tester.tap(_key('thanks-share'));
    await tester.pumpAndSettle();
    final shared = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(shared, startsWith('예시 하나님께 감사의 인사를 전합니다.'));
    expect(shared, isNot(contains('보내요')));
  });

  testWidgets('a link in the message is refused with a friendly error', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('thanks-message'), '고맙습니다 www.example.com');
    await tester.pumpAndSettle();
    expect(find.textContaining('링크나 인터넷 주소'), findsOneWidget);
    expect(tester.widget<FilledButton>(_key('thanks-share')).onPressed, isNull);
  });

  testWidgets('an edited message is kept when the event changes; an amount blocks sharing', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('thanks-message'), '와 주셔서 고맙습니다.');
    await tester.tap(_key('thanks-event-d'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_key('thanks-message')).controller!.text, '와 주셔서 고맙습니다.');
    await tester.enterText(_key('thanks-message'), '축의금 5만원 고맙습니다.');
    await tester.pumpAndSettle();
    expect(find.textContaining('금액이나 전화번호'), findsOneWidget);
    expect(tester.widget<FilledButton>(_key('thanks-share')).onPressed, isNull);
  });

  testWidgets('the message field stops at the length cap and the recipient can be cleared', (tester) async {
    await _openDetail(tester);
    await tester.ensureVisible(_key('person-detail-thanks'));
    await tester.tap(_key('person-detail-thanks'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('thanks-message'), '가' * 200);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_key('thanks-message')).controller!.text.runes.length, ThanksCard.maxMessage);
    await tester.tap(find.byTooltip('받는 분 지우기'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_key('thanks-to')).controller!.text, isEmpty);
    expect(tester.widget<FilledButton>(_key('thanks-share')).onPressed, isNotNull);
  });
}
