// VM only so far. `flutter test --platform chrome` never finishes loading on the
// build PC (an empty test included), so the browser run is unverified.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/backup_qr.dart';
import 'package:sangbu_sangjo/data/reception_backup.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/data/wedding_guests.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/backup_format_v1.dart' as released;
import 'fixtures/reception_fixture.dart';

Map<String, dynamic> _ledger() => {
  'app': 'sangbu-sangjo',
  'schema': 1,
  'exported_at': '2026-12-17T09:00:00.000',
  'profile': <Object>[],
  'categories': <Object>[],
  'relationships': <Object>[],
  'transactions': <Object>[],
};

Future<Uint8List> _export() async =>
    BackupFormat.encode(await ReceptionBackup.addTo(_ledger()));

const _newPin = '2468';

Future<ReceptionBackup> _restore(Uint8List bytes) async {
  final plan = await ReceptionBackup.plan(BackupFormat.decode(bytes));
  await plan.apply(pin: plan.needsNewPin ? _newPin : null);
  return plan;
}

/// 새 기기는 새 PIN을 거므로 PIN 확인값만 다르다.
Map<String, Object?> _withoutPin(Map<String, Object?> stored) => {
  ...stored,
  ReceptionStore.key: {...stored[ReceptionStore.key] as Map}
    ..remove('salt')
    ..remove('pinHash'),
};

Future<Map<String, Object?>> _stored() async {
  final prefs = await SharedPreferences.getInstance();
  return {
    for (final key in [ReceptionStore.key, WeddingGuests.key])
      key: switch (prefs.getString(key)) {
        final String text => jsonDecode(text),
        null => null,
      },
  };
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('축의대·하객 기록이 파일과 QR을 거쳐 새 기기에 그대로 돌아온다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final before = await _stored();
    final bytes = await _export();
    expect(jsonDecode(utf8.decode(bytes))['schema'], 2);
    final receiver = BackupQrReceiver();
    Uint8List? scanned;
    for (final part in BackupQr.encode(bytes)) {
      scanned = receiver.accept(part);
    }
    expect(scanned, bytes);

    SharedPreferences.setMockInitialValues({});
    final plan = await _restore(scanned!);
    expect(plan.entries, (added: 2, overwritten: 0));
    expect(plan.guests, (added: 2, overwritten: 0));
    expect((plan.skippedEntries, plan.skippedGuests), (0, 0));
    expect(_withoutPin(await _stored()), _withoutPin(before));
    expect(await (await ReceptionStore.load())!.verifyPin(_newPin), isTrue);
  });

  test('백업 파일에는 축의대 PIN 확인값을 담지 않고, 새 기기는 새 PIN이 있어야 넣는다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final bytes = await _export();
    final file = jsonDecode(utf8.decode(bytes)) as Map;
    expect((file['reception'] as Map).keys, isNot(anyOf(contains('salt'), contains('pinHash'))));
    expect(utf8.decode(bytes), isNot(contains(desk()['pinHash'] as String)));

    SharedPreferences.setMockInitialValues({});
    final plan = await ReceptionBackup.plan(BackupFormat.decode(bytes));
    expect(plan.needsNewPin, isTrue);
    await expectLater(plan.apply(), throwsStateError);
    await expectLater(plan.apply(pin: '12'), throwsFormatException);
    expect(await ReceptionStore.load(), isNull);
  });

  test('축의대·하객 기록이 없으면 구 버전도 읽는 형식 1로 만든다', () async {
    final bytes = await _export();
    expect(jsonDecode(utf8.decode(bytes)), _ledger());
    expect(released.BackupFormat.decode(bytes)['schema'], 1);
  });

  test('새 형식 파일은 구 버전 파서가 FormatException으로 거절한다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final bytes = await _export();
    expect(() => released.BackupFormat.decode(bytes), throwsFormatException);
  });

  test('구 형식 파일은 기기의 축의대·하객 기록을 건드리지 않는다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final before = await _stored();
    final plan = await _restore(released.BackupFormat.encode(_ledger()));
    expect(plan.entries, (added: 0, overwritten: 0));
    expect(plan.guests, (added: 0, overwritten: 0));
    expect((plan.skippedEntries, plan.skippedGuests), (0, 0));
    expect(await _stored(), before);
  });

  test('같은 파일을 다시 복원해도 접수와 하객이 늘지 않는다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final bytes = await _export();
    final before = await _stored();
    final plan = await _restore(bytes);
    expect(plan.entries, (added: 0, overwritten: 2));
    expect(plan.guests, (added: 0, overwritten: 2));
    expect(await _stored(), before);
  });

  test('같은 축의대는 합치고, 같은 접수는 백업 값으로 덮어쓴다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final bytes = await _export();
    // After the backup: #2 was deleted, a different envelope took number 3,
    // #1 was settled differently and a guest was added on this device.
    final device = desk();
    device['entries'] = [
      {...(device['entries'] as List).first as Map, 'amount': 1000},
      entry(3, '2026-12-17T12:30:00.000', '이 기기에서 접수'),
      entry(2, '2026-12-17T12:40:00.000', '같은 번호 다른 봉투'),
    ];
    device['nextNumber'] = 4;
    final list = guests();
    (list['rows'] as List)
      ..removeLast()
      ..add(guest('guest-3', '새 하객'));
    await seedDevice(desk: device, guests: list);

    final plan = await _restore(bytes);
    expect(plan.entries, (added: 1, overwritten: 1));
    expect(plan.guests, (added: 1, overwritten: 1));
    final merged = (await ReceptionStore.load())!;
    expect(
      {for (final e in merged.entries) e.number: (e.name, e.amount)},
      {
        1: ('합성 일번', 100000),
        2: ('같은 번호 다른 봉투', null),
        3: ('이 기기에서 접수', null),
        4: ('합성 이번', 50000),
      },
    );
    expect(merged.nextNumber, 5);
    expect(merged.handovers, hasLength(1));
    expect((await WeddingGuests.load()).rows.map((g) => g.id), [
      'guest-1',
      'guest-3',
      'guest-2',
    ]);

    final again = await _restore(bytes);
    expect(again.entries, (added: 0, overwritten: 2));
    expect((await ReceptionStore.load())!.entries, hasLength(4));
  });

  test('장부에서 불러온 이체는 접수 시각이 달라도 같은 접수다', () async {
    Map<String, dynamic> imported(String at) => desk()
      ..['entries'] = [entry(1, at, '이체 하객')..['sourceId'] = 'tx-1'];
    await seedDevice(desk: imported('2026-12-17T11:00:00.000'));
    final bytes = await _export();
    await seedDevice(desk: imported('2026-12-17T13:00:00.000'));
    final plan = await _restore(bytes);
    expect(plan.entries, (added: 0, overwritten: 1));
    expect((await ReceptionStore.load())!.entries, hasLength(1));
  });

  test('기록이 있는 다른 축의대와 다른 예식 명단은 덮어쓰지 않고 알려준다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final bytes = await _export();
    await seedDevice(
      desk: desk()..['id'] = 'desk-other',
      guests: guests()..['eventId'] = 'other-event',
    );
    final before = await _stored();
    final plan = await _restore(bytes);
    expect(plan.entries, (added: 0, overwritten: 0));
    expect(plan.guests, (added: 0, overwritten: 0));
    expect((plan.skippedEntries, plan.skippedGuests), (2, 2));
    expect(await _stored(), before);
  });

  test('아직 비어 있는 다른 축의대와 빈 명단은 백업으로 채운다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final bytes = await _export();
    final before = await _stored();
    await seedDevice(
      desk: desk()
        ..['id'] = 'desk-empty'
        ..['entries'] = <Object>[]
        ..['handovers'] = <Object>[],
      guests: {'eventId': 'fresh-event', 'rows': <Object>[]},
    );
    final plan = await _restore(bytes);
    expect(plan.entries, (added: 2, overwritten: 0));
    expect(_withoutPin(await _stored()), _withoutPin(before));
    expect(await (await ReceptionStore.load())!.verifyPin(_newPin), isTrue);
  });

  test('깨진 축의대·하객 항목이 든 파일은 읽지 않는다', () async {
    await seedDevice(desk: desk(), guests: guests());
    final good = jsonDecode(utf8.decode(await _export())) as Map;
    final breaks = <void Function(Map<String, dynamic>)>[
      (d) => d['schema'] = 1,
      (d) => d['schema'] = 3,
      (d) => d['reception'] = null,
      (d) => d['reception']['extra'] = 'x',
      (d) => d['reception']['salt'] = '!!',
      (d) => d['reception']['entries'][0]['method'] = 'cash',
      (d) => d['reception']['entries'][0]['amount'] = -1,
      (d) => d['reception']['entries'][1]['number'] = 1,
      (d) => d['reception']['handovers'][0].remove('receiver'),
      (d) => d['reception']['groups'] = [1],
      (d) => d['wedding_guests']['rows'][0]['reply'] = 'maybe',
      (d) => d['wedding_guests']['rows'][1]['id'] = 'guest-1',
      (d) => d['wedding_guests']['eventId'] = '',
    ];
    for (final (i, damage) in breaks.indexed) {
      final data = jsonDecode(jsonEncode(good)) as Map<String, dynamic>;
      damage(data);
      expect(
        () => BackupFormat.validate(data),
        throwsFormatException,
        reason: 'case $i',
      );
    }
    expect(() => BackupFormat.validate(good.cast()), returnsNormally);
  });
}
