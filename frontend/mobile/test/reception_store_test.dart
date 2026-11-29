import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/backup_qr.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'Android automatic backup and device transfer exclude desk preferences',
    () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        manifest,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
      for (final file in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        final rules = File(
          'android/app/src/main/res/xml/$file',
        ).readAsStringSync();
        expect(
          rules,
          contains('domain="sharedpref" path="FlutterSharedPreferences.xml"'),
        );
      }
    },
  );
  late ReceptionSession session;
  late Map<String, dynamic> fixture;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalStore.overridePathForTest = inMemoryDatabasePath;
    final s = await ReceptionSession.create(
      side: '신랑 측',
      couple: '합성 예식',
      ticketsReceived: 100,
      pin: '482916',
    );
    fixture = s.toJson();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    session = ReceptionSession.fromJson(
      jsonDecode(jsonEncode(fixture)) as Map<String, dynamic>,
    );
  });
  tearDown(() => LocalStore.instance.resetForTest());

  test('numbering never reuses undone receipt and restores ticket counts', () {
    session.addEntry(adults: 2, children: 1);
    session.addEntry(adults: 1);
    expect(session.ticketsGiven, 4);
    expect(session.ticketsRemaining, 96);
    expect(session.undoLastEntry()!.number, 2);
    expect(session.addEntry().number, 3);
    expect(session.ticketsGiven, 3);
    expect(session.envelopeCount, 2);
  });

  test(
    'missing names include transfers, envelope count excludes transfers',
    () {
      session.addEntry();
      session.addEntry(name: '합성 2', method: ReceptionMethod.transfer);
      session.addEntry(
        name: '합성 3',
        bearer: '합성 대리',
        method: ReceptionMethod.proxy,
      );
      expect(session.missingNames.map((e) => e.number), [1]);
      expect(session.envelopeCount, 2);
      expect(session.entries[2].bearer, '합성 대리');
      expect(
        () => session.addEntry(method: ReceptionMethod.proxy),
        throwsFormatException,
      );
      expect(() => session.addEntry(adults: -1), throwsFormatException);
    },
  );

  test('handover snapshot survives later entries and persistence', () async {
    session.addEntry();
    session.handover('합성 수령자');
    session.addEntry();
    await ReceptionStore.save(session);
    final restored = (await ReceptionStore.load())!;
    expect(restored.handovers.single.count, 1);
    expect(restored.handovers.single.receiver, '합성 수령자');
    expect(DateTime.tryParse(restored.handovers.single.time), isNotNull);
    expect(restored.envelopeCount, 2);
    expect(restored.nextNumber, 3);
    await ReceptionStore.clear();
    expect(await ReceptionStore.load(), isNull);
  });

  test(
    'settlement totals by method and relationship, including empty envelopes',
    () {
      final first = session.addEntry(group: '친구');
      final second = session.addEntry(
        group: '직장',
        method: ReceptionMethod.transfer,
      );
      final third = session.addEntry(
        group: '친구',
        name: '합성 3',
        bearer: '합성 대리',
        method: ReceptionMethod.proxy,
      );
      session.settle(first, 100000, true);
      session.settle(second, 200000, false);
      expect(session.missingAmounts.map((e) => e.number), [3]);
      session.settle(third, 0, true);
      expect(session.totalsByMethod, {'현금': 100000, '이체': 200000});
      expect(session.totalsByRelation, {'친구': 100000, '직장': 200000});
      expect(session.uncheckedCount, 1);
      expect((session.toBackup()['transactions'] as List).length, 2);
    },
  );

  test(
    'CSV neutralizes formulas in all user text and includes totals and handovers',
    () {
      session.addEntry(
        name: '=HYPERLINK("bad")',
        group: '+relation',
        memo: '@SUM(A1)',
        adults: 2,
      );
      session.handover('-receiver');
      final csv = session.toCsv();
      expect(csv, contains("'=HYPERLINK"));
      expect(csv, contains("'+relation"));
      expect(csv, contains("'@SUM"));
      expect(csv, contains("'-receiver"));
      expect(csv, contains('나간 식권,2'));
      expect(csv, contains('방식별 합계'));
      expect(csv, contains('인계 시각'));
    },
  );

  test(
    'PIN is salted PBKDF2, plaintext absent, correct and incorrect PIN verified',
    () async {
      expect(await session.verifyPin('482916'), isTrue);
      expect(await session.verifyPin('482915'), isFalse);
      expect(await session.verifyPin('12'), isFalse);
      expect(jsonEncode(session.toJson()), isNot(contains('482916')));
      expect(base64Decode(session.salt), hasLength(32));
    },
  );

  test(
    'thirty synthetic envelopes, QR/JSON transfer, duplicate preview, profile unchanged',
    () async {
      for (var i = 1; i <= 30; i++) {
        final e = session.addEntry(
          name: '합성 $i',
          group: i.isEven ? '친구' : '직장',
          adults: 1,
          children: i % 3 == 0 ? 1 : 0,
        );
        session.settle(e, 100000, true);
      }
      expect(session.envelopeCount, 30);
      expect(session.ticketsGiven, 40);
      expect(session.ticketsRemaining, 60);
      expect(session.missingNames, isEmpty);
      expect(session.missingAmounts, isEmpty);
      session.handover('합성 수령자');
      final bytes = BackupFormat.encode(session.toBackup());
      final receiver = BackupQrReceiver();
      dynamic restored;
      for (final part in BackupQr.encode(bytes)) {
        restored = receiver.accept(part);
      }
      final data = BackupFormat.decode(restored);
      final store = LocalStore.instance;
      await store.createProfile('합성 기존 장부');
      expect(await store.previewBackup(data), (added: 30, overwritten: 0));
      expect(await store.importBackup(data), 30);
      expect(await store.previewBackup(data), (added: 0, overwritten: 30));
      await store.importBackup(data);
      expect((await store.listTransactions(limit: 100))['total'], 30);
      expect((await store.getProfile())!['full_name'], '합성 기존 장부');
      expect(session.totalsByMethod['현금'], 3000000);
    },
  );

  test(
    'pretransfer income import is idempotent and does not write normal ledger',
    () async {
      final source = ReceptionSession.fromJson(fixture);
      final entry = source.addEntry(name: '합성 사전');
      source.settle(entry, 150000, true);
      final data = BackupFormat.decode(BackupFormat.encode(source.toBackup()));
      expect(session.importTransfers(data), 1);
      expect(session.importTransfers(data), 0);
      expect(session.entries.single.amount, 150000);
      expect(
        (session.toBackup()['transactions'] as List).single['id'],
        (data['transactions'] as List).single['id'],
      );
      expect(session.envelopeCount, 0);
      expect(session.totalsByMethod['이체'], 150000);
      expect((await LocalStore.instance.listTransactions())['total'], 0);
    },
  );

  test('pretransfer arrival adds tickets without duplicating the receipt', () {
    final entry = session.addEntry(
      name: '합성 사전',
      method: ReceptionMethod.transfer,
      amount: 150000,
      sourceId: 'synthetic-transfer-1',
    );
    session.updateReceipt(
      entry.number,
      name: entry.name,
      group: '친구',
      adults: 2,
      children: 1,
      memo: '도착 확인',
    );
    expect(session.entries, hasLength(1));
    expect(session.ticketsGiven, 3);
    expect(session.ticketsRemaining, 97);
    expect(entry.amount, 150000);
    expect(entry.sourceId, 'synthetic-transfer-1');
    expect(session.envelopeCount, 0);
    expect(
      () => session.updateReceipt(
        entry.number,
        name: entry.name,
        group: '친구',
        adults: 101,
        children: 0,
        memo: '',
      ),
      throwsFormatException,
    );
    expect(session.ticketsGiven, 3);
  });
}
