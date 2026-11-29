import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/backup_qr.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _date = '2026-11-29T12:00:00.000';

Map<String, dynamic> ledger(int count) {
  final random = Random(20261129);
  return {
    'app': 'sangbu-sangjo',
    'schema': 1,
    'exported_at': _date,
    'profile': [{'id': 'local-user', 'name': '합성 장부', 'created_at': _date}],
    'categories': <Object>[],
    'relationships': <Object>[],
    'transactions': List.generate(count, (i) {
      final received = i.isEven;
      return {
        'id': '${random.nextInt(1 << 30).toRadixString(16)}-$i',
        'category_id': received ? 'sys-15' : 'sys-14',
        'amount': (1 + random.nextInt(20)) * 10000,
        'type': received ? 'income' : 'expense',
        'transaction_date': '2026-11-${(1 + i % 28).toString().padLeft(2, '0')}',
        'counterparty_name': '합성 ${i % 43}번',
        'memo': ['축하', '직장 모임', '가족 행사', null][i % 4],
        'event_type': ['결혼', '조문', '생일'][i % 3],
        'created_at': _date,
      };
    }),
  };
}

Map<String, num> totals(Map<String, dynamic> data) {
  final rows = (data['transactions'] as List).cast<Map>();
  return {
    'count': rows.length,
    for (final type in ['income', 'expense'])
      type: rows.where((row) => row['type'] == type)
          .fold<num>(0, (sum, row) => sum + (row['amount'] as num)),
  };
}

void main() {
  final store = LocalStore.instance;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
  });
  tearDown(store.resetForTest);

  test('웹 다운로드 → 앱 복원 → 앱 공유 → 웹 복원에서 건수와 방향별 합계 유지', () async {
    final fixture = ledger(75);
    await store.importBackup(fixture);
    // Both production file adapters write exactly the shared codec's bytes.
    final webDownload = BackupFormat.encode(await store.exportBackup());
    await store.resetForTest();
    expect(await store.importBackup(BackupFormat.decode(webDownload)), 75);
    expect(totals(await store.exportBackup()), totals(fixture));
    final appShare = BackupFormat.encode(await store.exportBackup());
    await store.resetForTest();
    expect(await store.importBackup(BackupFormat.decode(appShare)), 75);
    expect(totals(await store.exportBackup()), totals(fixture));
  });

  test('복원 행·바이트 상한을 넘으면 백업을 만들지 않는다', () {
    expect(BackupFormat.decode(BackupFormat.encode(ledger(19999)))['transactions'],
        hasLength(19999));
    expect(() => BackupFormat.encode(ledger(20000)), throwsFormatException);
    final oversized = ledger(512);
    for (final row in oversized['transactions'] as List) {
      row['memo'] = '나' * 16384;
    }
    expect(() => BackupFormat.encode(oversized),
        throwsA(isA<FormatException>().having((e) => e.message, '안내', BackupFormat.tooLarge)));
  });

  test('번호가 섞인 다중 QR을 모아 파일과 같은 검사·미리보기·복원으로 처리한다', () async {
    final fixture = ledger(150);
    final data = BackupFormat.encode(fixture);
    final codes = BackupQr.encode(data);
    expect(codes.length, greaterThan(1));
    final receiver = BackupQrReceiver();
    expect(receiver.accept(codes.last), isNull);
    expect(receiver.accept(codes.last), isNull);
    expect(receiver.received, 1);
    final another = BackupQr.encode(BackupFormat.encode(ledger(20)));
    expect(() => receiver.accept(another.first), throwsFormatException);
    Uint8List? restored;
    for (final code in codes.reversed.skip(1)) {
      restored = receiver.accept(code);
    }
    expect(restored, data);
    final decoded = BackupFormat.decode(restored!);
    await store.importBackup(ledger(15));
    expect(await store.previewBackup(decoded), (added: 135, overwritten: 15));
    expect(await store.importBackup(decoded), 150);
    expect(totals(await store.exportBackup()), totals(fixture));
  });

  test('QR 조각의 손상과 압축 해제 상한을 차단한다', () {
    final code = BackupQr.encode(BackupFormat.encode(ledger(1))).single;
    final i = code.lastIndexOf(':') + 1;
    final damaged = code.replaceRange(i, i + 1, code[i] == 'A' ? 'B' : 'A');
    expect(() => BackupQrReceiver().accept(damaged), throwsFormatException);
    final bomb = BackupQr.encode(Uint8List(BackupFormat.maxBytes + 1));
    final receiver = BackupQrReceiver();
    for (final part in bomb.take(bomb.length - 1)) {
      expect(receiver.accept(part), isNull);
    }
    expect(() => receiver.accept(bomb.last), throwsFormatException);
  });

  test('현실적인 합성 장부에서 QR 한 장의 기록 수를 실제 인코더로 측정한다', () {
    var count = 0;
    for (var n = 1; n <= 150; n++) {
      final parts = BackupQr.encode(BackupFormat.encode(ledger(n)));
      if (parts.length > 1) break;
      QrImage(QrCode(payload: QrPayload.fromString(parts.single)));
      count = n;
    }
    final bytes = BackupFormat.encode(ledger(count));
    final compressed = const ZLibEncoderWeb().encodeBytes(bytes);
    printOnFailure('QR 한 장: $count건');
    // 출력은 배포 기록의 재현 가능한 측정 근거다.
    // ignore: avoid_print
    print('QR 한 장: $count건, JSON ${bytes.length}바이트, 압축 ${compressed.length}바이트');
    expect(count, inInclusiveRange(10, 149));
    expect(BackupQr.encode(BackupFormat.encode(ledger(count + 1))), hasLength(2));
  });
}
