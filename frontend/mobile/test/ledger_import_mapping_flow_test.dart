import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/screens/backup/ledger_import_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SyntheticPicker extends FilePicker {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final bytes = utf8.encode(
      '일자,성명,관계,구분,축의금,비고\n'
      '2026-11-28,합성 하나,친구,받은,"50,000",연습\n'
      '2026-11-29,합성 둘,회사 동료,보낸,30000,\n'
      '2026-11-30,합성 셋,친척,받은,0,오류 행\n',
    );
    return FilePickerResult([
      PlatformFile(
        name: 'practice.csv',
        size: bytes.length,
        readStream: Stream.value(bytes),
      ),
    ]);
  }
}

void main() {
  testWidgets('금액만 다른 기존 기록은 가져오기 미리보기에서 기본 제외한다', (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
    FilePicker.platform = _SyntheticPicker();
    final store = LocalStore.instance;
    addTearDown(store.resetForTest);
    await tester.runAsync(
      () => store.createTransaction(
        categoryId: 'sys-10',
        amount: 100000,
        type: 'income',
        transactionDate: '2026-11-28',
        counterpartyName: '합성 하나',
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: LedgerImportScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('파일 선택'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('저장 전 미리보기'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('비슷한 기록이 있어요'), findsOneWidget);
    expect(find.textContaining('100,000원'), findsOneWidget);
    expect(find.textContaining('50,000원'), findsOneWidget);
    expect(find.text('문제없는 새 기록 1건만 추가'), findsOneWidget);
  });

  testWidgets('열 연결을 바꾸면 미리보기가 따라가고 저장한 가져오기를 되돌릴 수 있다', (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
    FilePicker.platform = _SyntheticPicker();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalStore.instance;
    addTearDown(store.resetForTest);
    await tester.runAsync(store.listTransactions);

    Future<void> reveal(Finder finder) => tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.pumpWidget(const MaterialApp(home: LedgerImportScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('파일 선택'));
    await tester.pumpAndSettle();

    expect(find.text('열 연결'), findsOneWidget);
    expect(find.text('필수 열을 모두 연결했어요.'), findsOneWidget);
    await reveal(find.text('저장 전 미리보기'));
    expect(find.text('3행 · 오류 1행 · 중복 0행'), findsOneWidget);
    expect(find.text('관계'), findsWidgets);

    // 금액 열 연결을 풀면 저장할 수 없고 미리보기도 사라진다.
    final amount = find.byKey(const ValueKey('amount-4'));
    await tester.scrollUntilVisible(
      amount,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(amount);
    await tester.pumpAndSettle();
    await tester.tap(find.text('열 선택').last);
    await tester.pumpAndSettle();
    expect(find.text('금액 열을 골라 주세요.'), findsOneWidget);
    expect(find.text('저장 전 미리보기'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('amount-null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('E열 · 축의금').last);
    await tester.pumpAndSettle();
    expect(find.text('필수 열을 모두 연결했어요.'), findsOneWidget);

    final add = find.text('문제없는 새 기록 2건만 추가');
    await reveal(add);
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('확정하고 저장'));
    await tester.pumpAndSettle();
    expect(
      await tester.runAsync(() => store.existingLedgerKeys()),
      hasLength(2),
    );
    final people = await tester.runAsync(store.listRelationships);
    expect(
      {for (final r in people!) r['counterparty_name']: r['relationship_type']},
      {'합성 하나': '친구', '합성 둘': '직장동료'},
    );

    final undo = find.text('가져오기 되돌리기');
    await tester.scrollUntilVisible(
      undo,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(undo);
    await tester.pumpAndSettle();
    await tester.tap(find.text('되돌리기').last);
    await tester.pumpAndSettle();
    expect(find.text('가져온 기록 2건을 되돌렸어요.'), findsOneWidget);
    expect(await tester.runAsync(() => store.existingLedgerKeys()), isEmpty);
  });
}
