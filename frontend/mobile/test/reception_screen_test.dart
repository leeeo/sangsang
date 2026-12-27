import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/screens/backup/backup_qr_screen.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/screens/reception/reception_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('desk confirmation discloses preservation of existing ledger rows', (tester) async {
    sqfliteFfiInit();
    final factory = databaseFactoryOrNull;
    final oldPath = LocalStore.overridePathForTest;
    databaseFactory = databaseFactoryFfiNoIsolate;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
    final store = LocalStore.instance;
    addTearDown(() async {
      await store.resetForTest();
      LocalStore.overridePathForTest = oldPath;
      databaseFactoryOrNull = factory;
    });
    final desk = (await tester.runAsync(() async {
      final session = await ReceptionSession.create(
        side: '신랑 측', couple: '가상 예식', ticketsReceived: 10, pin: '482916',
      );
      session.addEntry(name: '가상 하객', adults: 1);
      session.settle(session.entries.single, 10000, true);
      final backup = session.toBackup();
      await store.importBackup(backup);
      await store.updateTransaction(
        (backup['transactions'] as List).single['id'] as String,
        categoryId: 'sys-10', amount: 20000, type: 'income',
        transactionDate: backup['transactions'][0]['transaction_date'] as String,
      );
      return session;
    }))!;
    SharedPreferences.setMockInitialValues({
      ReceptionStore.key: jsonEncode(desk.toJson()),
    });
    await tester.pumpWidget(MaterialApp(home: ReceptionScreen(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIN으로 축의대 열기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '482916');
    await tester.runAsync(() async {
      await tester.tap(find.text('확인'));
      await desk.verifyPin('482916');
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('마무리'));
    await tester.pumpAndSettle();
    final add = find.text('이 기기의 정상 장부에 넣기');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    if (find.byType(TextField).evaluate().isNotEmpty) {
      await tester.enterText(find.byType(TextField), '482916');
      await tester.runAsync(() async {
        await tester.tap(find.text('확인'));
        await desk.verifyPin('482916');
      });
      await tester.pumpAndSettle();
    }
    expect(find.text('받은 마음으로 옮기기'), findsOneWidget);
    expect(find.textContaining('기존 기록 1건은 그대로 둬요'), findsOneWidget);
    await tester.tap(find.text('이 기기 장부에 반영'));
    await tester.pumpAndSettle();
    final rows = (await tester.runAsync(store.listTransactions))!['items'] as List;
    expect(rows.single['amount'], 20000);
  });

  testWidgets('QR white background stays inside the code in dark mode', (
    tester,
  ) async {
    final key = GlobalKey();
    final theme = ThemeData.dark();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: theme,
          home: const BackupQrDisplay(parts: ['synthetic-desk-qr']),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final expected = theme.scaffoldBackgroundColor;
      final pixel = (300 * 390 + 2) * 4;
      expect(bytes.getUint8(pixel), (expected.r * 255).round());
      expect(bytes.getUint8(pixel + 1), (expected.g * 255).round());
      expect(bytes.getUint8(pixel + 2), (expected.b * 255).round());
      image.dispose();
    });
  });
  late ReceptionSession session;
  setUpAll(() async {
    session = await ReceptionSession.create(
      side: '신부 측',
      couple: '합성 예식',
      ticketsReceived: 100,
      pin: '482916',
    );
    for (var i = 0; i < 30; i++) {
      session.addEntry(name: i == 0 ? '' : '합성 ${i + 1}', adults: 1);
    }
  });

  for (final width in [390.0, 1024.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'desk $width dark=$dark keyboard, no amount at reception, lifecycle lock',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          SharedPreferences.setMockInitialValues({
            ReceptionStore.key: jsonEncode(session.toJson()),
          });
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                brightness: dark ? Brightness.dark : Brightness.light,
              ),
              home: const ReceptionScreen(),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('PIN으로 축의대 열기'), findsOneWidget);
          expect(find.textContaining('봉투 30개'), findsNothing);
          await tester.tap(find.text('PIN으로 축의대 열기'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), '482916');
          await tester.runAsync(() async {
            await tester.tap(find.text('확인'));
            // Await the same real KDF queue outside FakeAsync.
            await session.verifyPin('482916');
          });
          await tester.pumpAndSettle();
          expect(find.text('다음 접수 #31'), findsOneWidget);
          expect(find.text('봉투 30개'), findsOneWidget);
          expect(find.text('이름 없음 1건'), findsOneWidget);
          expect(find.text('금액 (원)'), findsNothing);

          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            tester.getBottomRight(find.text('#31 접수 저장')).dy,
            lessThan(544),
          );
          await tester.tap(find.text('#31 접수 저장'));
          await tester.pumpAndSettle();
          expect(find.text('봉투 31개'), findsOneWidget);
          expect(tester.takeException(), isNull);
          tester.view.viewInsets = FakeViewPadding.zero;
          await tester.pumpAndSettle();
          await tester.tap(find.text('개봉 정산'));
          await tester.pumpAndSettle();
          expect(find.text('금액 없음 31건 · 두 사람 미확인 31건'), findsOneWidget);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pumpAndSettle();
          expect(find.text('PIN으로 축의대 열기'), findsOneWidget);
          expect(find.text('봉투 31개'), findsNothing);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        },
      );
    }
  }

  testWidgets(
    'setup keeps mode independent and includes PIN and optional transfer import',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const MaterialApp(home: ReceptionScreen()));
      await tester.pumpAndSettle();
      expect(find.text('신랑 측'), findsOneWidget);
      expect(find.text('신부 측'), findsOneWidget);
      expect(find.text('잠금 PIN (숫자 4~6자리)'), findsOneWidget);
      expect(find.textContaining('금액은 예식 뒤'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
