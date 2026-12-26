import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/core/app_theme.dart';
import 'package:sangbu_sangjo/models/transaction.dart';
import 'package:sangbu_sangjo/providers/category_provider.dart';
import 'package:sangbu_sangjo/providers/transaction_provider.dart';
import 'package:sangbu_sangjo/screens/transactions/transaction_list_screen.dart';

class _Records extends TransactionProvider {
  _Records({required this.preloaded});
  final int preloaded;
  final response = Completer<void>();
  bool pending = true;
  int? requestedLimit;
  @override
  bool get isLoading => pending;
  @override
  List<Transaction> get items =>
      List.generate(pending ? preloaded : 8, (index) {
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
    requestedLimit = limit;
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
      for (final warm in [false, true]) {
        testWidgets('record list $size (${warm ? 'five cached' : 'cold'})', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, width == 390 ? 844 : 1000);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final records = _Records(preloaded: warm ? 5 : 0);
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
                ChangeNotifierProvider<TransactionProvider>.value(
                  value: records,
                ),
                ChangeNotifierProvider<CategoryProvider>.value(
                  value: categories,
                ),
              ],
              child: RepaintBoundary(
                key: key,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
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
                '$evidence/records-${warm ? 'warm-' : ''}$state-$size-$phase.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            });
          }

          expect(records.requestedLimit, -1);
            expect(find.text('5건'), findsNothing);
            expect(find.text('8건'), findsNothing);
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
                      .ancestor(
                        of: pending.first,
                        matching: find.byType(Opacity),
                      )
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
                      .ancestor(
                        of: pending.first,
                        matching: find.byType(Opacity),
                      )
                      .first,
                )
                .opacity,
            1,
          );
          expect(tester.binding.hasScheduledFrame, isFalse);
          if (warm) await tester.pump(const Duration(milliseconds: 3650));
          expect(find.text('5건'), findsNothing);
          expect(find.byKey(const ValueKey('sample-0')), findsNothing);
          final status = find.bySemanticsLabel('기록을 불러오는 중');
          expect(status, findsOneWidget);
          expect(
            tester
                .getSemantics(status)
                .getSemanticsData()
                .flagsCollection
                .isLiveRegion,
            isTrue,
          );
          final fill =
              tester
                      .widget<DecoratedBox>(
                        find
                            .descendant(
                              of: find
                                  .descendant(
                                    of: pending.first,
                                    matching: find.byType(SkeletonBox),
                                  )
                                  .first,
                              matching: find.byType(DecoratedBox),
                            )
                            .first,
                      )
                      .decoration
                  as BoxDecoration;
          final cardColor = theme.cardTheme.color!;
          final contrast =
              (fill.color!.computeLuminance() + .05) /
              (cardColor.computeLuminance() + .05);
          if (dark) {
            expect(contrast, greaterThanOrEqualTo(3));
            expect(fill.color, AppColors.recordSkeletonDark);
          } else {
            expect(fill.color, theme.colorScheme.outlineVariant);
          }
          if (evidence != null) {
            debugPrint(
              'records $size warm=$warm fill=${fill.color} card=$cardColor contrast=${dark ? contrast : 1 / contrast}',
            );
          }
          await capture('loading');
          records.response.complete();
          await tester.pumpAndSettle();
          expect(find.text('예시 기록 0'), findsOneWidget);
          expect(find.text('8건'), findsOneWidget);
          expect(find.text('보냄 400,000원'), findsOneWidget);
          expect(find.text('받음 0원'), findsOneWidget);
          expect(status, findsNothing);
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
}
