import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/core/app_theme.dart';
import 'package:sangbu_sangjo/widgets/word_wrap_text.dart';

void main() {
  for (final dark in [false, true]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('shared baseline at scale $scale, dark=$dark', (
        tester,
      ) async {
        const text = 'JSON 백업 CSV 내보내기';
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark : AppTheme.light,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const WordWrapText(text, leadingPhrase: '안내'),
              ),
            ),
          ),
        );

        double baseline(String word) {
          final box = tester.renderObject<RenderParagraph>(find.text(word));
          return box.localToGlobal(Offset.zero).dy +
              box.getDryBaseline(
                BoxConstraints.tight(box.size),
                TextBaseline.alphabetic,
              )!;
        }

        expect(baseline('JSON'), closeTo(baseline('안내'), 0.01));
        expect(baseline('CSV'), closeTo(baseline('백업'), 0.01));
        expect(find.bySemanticsLabel('안내 $text'), findsOneWidget);
      }, semanticsEnabled: true);
    }
  }
}
