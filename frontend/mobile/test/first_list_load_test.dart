import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/core/app_theme.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/providers/transaction_provider.dart';
import 'package:sangbu_sangjo/screens/transactions/transaction_list_screen.dart';

class _Records extends TransactionProvider {
  final response = Completer<void>();
  bool pending = true;
  @override
  bool get isLoading => pending;
  @override
  List<Transaction> get items => pending
      ? []
      : List.generate(8, (index) {
          final date = DateTime(2026, 11, 28);
          return Transaction(
            id: 'sample-$index',
            userId: 'qa',
            categoryId: 'qa',
            amount: 50000,
            type: 'expense',
            transactionDate: date,
            createdAt: date,
            counterpartyName: '예시 기록 $index',
            eventType: 'wedding',
          );
        });
  @override
  int get total => items.length;
  @override
  Future<void> fetchTransactions({
    int skip = 0,
    int limit = 20,
    String? type,
    bool append = false,
  }) async {
    await response.future;
    pending = false;
    notifyListeners();
  }
}

class _Categories extends CategoryProvider {
  @override
  String nameById(String id) => '결혼 축의금';
  @override
  Future<void> fetchCategories() async {}
}

void main() {
  final evidence = Platform.environment['SKELETON_EVIDENCE'];
  final phase = Platform.environment['SKELETON_PHASE'];
  setUpAll(() async {
    if (evidence == null) return;
    await (FontLoader('CaptureKorean')..addFont(
          File(
            'C:/Windows/Fonts/malgun.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        ))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final width in [390.0, 1440.0]) {
    for (final dark in [false, true]) {
      final size = '${width.toInt()}-${dark ? 'dark' : 'light'}';
      testWidgets('record list $size', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, width == 390 ? 844 : 1000);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final records = _Records();
        final categories = _Categories();
        final key = GlobalKey();
        var theme = dark ? AppTheme.dark : AppTheme.light;
        if (evidence != null) {
          theme = theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'CaptureKorean'),
          );
        }
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<TransactionProvider>.value(value: records),
              ChangeNotifierProvider<CategoryProvider>.value(value: categories),
            ],
            child: RepaintBoundary(
              key: key,
              child: MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: dark),
                  child: child!,
                ),
                home: const TransactionListScreen(),
              ),
            ),
          ),
        );
        Future<void> capture(String state) async {
          if (evidence == null) return;
          await tester.runAsync(() async {
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            await File(
              '$evidence/records-$state-$size-$phase.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          });
        }

        await tester.pump(const Duration(milliseconds: 299));
        expect(find.byType(CircularProgressIndicator), findsNothing);
        final pending = [
          for (var i = 0; i < 2; i++)
            find.byKey(ValueKey('record-skeleton-$i')),
        ];
        expect(
          tester
              .widget<Opacity>(
                find
                    .ancestor(of: pending.first, matching: find.byType(Opacity))
                    .first,
              )
              .opacity,
          0,
        );
        await tester.pump(const Duration(milliseconds: 51));
        final slots = pending.map(tester.getRect).toList();
        expect(
          tester
              .widget<Opacity>(
                find
                    .ancestor(of: pending.first, matching: find.byType(Opacity))
                    .first,
              )
              .opacity,
          1,
        );
        expect(tester.binding.hasScheduledFrame, isFalse);
        await capture('loading');
        records.response.complete();
        await tester.pumpAndSettle();
        expect(find.text('예시 기록 0'), findsOneWidget);
        for (var i = 0; i < slots.length; i++) {
          final result = tester.getRect(find.byKey(ValueKey('sample-$i')));
          expect(result, slots[i]);
          if (evidence != null) {
            debugPrint('records $size row $i: $result; 이동 0 px');
          }
        }
        await capture('loaded');
      });
    }
  }
}
