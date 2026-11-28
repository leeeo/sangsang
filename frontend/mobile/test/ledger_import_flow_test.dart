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
      '날짜,이름,금액,방향,장부 분류,메모\n'
      '2026-11-28,합성 이름,50000,보냄,,\n'
      '2026-11-29,합성 오류,0,받음,,\n',
    );
    return FilePickerResult([
      PlatformFile(
        name: 'synthetic.csv',
        size: bytes.length,
        readStream: Stream.value(bytes),
      ),
    ]);
  }
}

void main() {
  testWidgets('미리보기에서 취소하면 쓰지 않고 확정한 새 기록만 저장한다', (tester) async {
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
    await tester.pumpWidget(const MaterialApp(home: LedgerImportScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('파일 선택'));
    await tester.pumpAndSettle();
    final add = find.text('문제없는 새 기록 1건만 추가');
    await tester.scrollUntilVisible(
      add,
      270,
      scrollable: find.byType(Scrollable).first,
    );
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => store.existingLedgerKeys()), isEmpty);

    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('확정하고 저장'));
    await tester.pumpAndSettle();
    expect(
      await tester.runAsync(() => store.existingLedgerKeys()),
      hasLength(1),
    );
  });
}
