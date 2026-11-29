import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/screens/backup/backup_qr_screen.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/screens/reception/reception_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
