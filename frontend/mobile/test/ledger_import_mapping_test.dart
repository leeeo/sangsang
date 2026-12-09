import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/ledger_import.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

Uint8List xlsx(String rows) {
  final zip = Archive();
  void add(String name, String value) =>
      zip.add(ArchiveFile.bytes(name, bytes(value)));
  add(
    'xl/workbook.xml',
    '<workbook xmlns:r="urn:relationships"><sheets><sheet r:id="rId1"/></sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<Relationships><Relationship Id="rId1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/s.xml"/></Relationships>',
  );
  add(
    'xl/worksheets/s.xml',
    '<worksheet><sheetData>$rows</sheetData></worksheet>',
  );
  return ZipEncoder().encodeBytes(zip);
}

String text(String ref, String value) =>
    '<c r="$ref" t="inlineStr"><is><t>$value</t></is></c>';

List<ImportRow> parse(String csv, {Set<LedgerKey> existing = const {}}) =>
    LedgerImport.parse(bytes(csv), 'csv', [], existing);

void main() {
  group('열 연결', () {
    test('순서와 제목이 달라도 알아보고 관계를 앱의 유형으로 정리한다', () {
      final rows = parse(
        '일자,성명,관계,구분,축의금,비고\n'
        '2026.11.28 (토),김하나,회사 동료,받은,"50,000",결혼식\n'
        '20261129,이둘,친척,보낸,100000원,\n'
        '2026-11-30 14:30,박셋,동네 이웃,받음,30000,\n'
        '2026-12-01,최넷,알 수 없음,받음,10000,\n',
      );
      expect(rows.map((r) => r.error), everyElement(isNull));
      expect(rows.map((r) => r.relation), ['직장동료', '가족', '지인', '기타']);
      expect(rows.map((r) => r.key?.direction), [
        'income',
        'expense',
        'income',
        'income',
      ]);
      expect(rows.first.key?.date, '2026-11-28');
      expect(rows[1].key?.date, '2026-11-29');
      expect(rows.first.memo, '결혼식');
    });

    test('받은/보낸 열이 없으면 모든 행의 방향을 직접 정한다', () {
      final table = LedgerImport.readTable(
        bytes('날짜,이름,금액\n2026-11-28,가,1000\n,,\n2026-11-29,나,2000\n'),
        'csv',
      );
      final guessed = LedgerImport.guessMapping(table.headers);
      expect(guessed.missing, [ImportField.direction]);
      expect(
        () => LedgerImport.parseTable(table, guessed, [], {}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('받은/보낸'),
          ),
        ),
      );
      final rows = LedgerImport.parseTable(
        table,
        guessed.withFixedDirection('income'),
        [],
        {},
      );
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.key?.direction), ['income', 'income']);
    });

    test('한 열은 한 항목에만 연결되고 부분 일치도 알아본다', () {
      final mapping = LedgerImport.guessMapping(['받은 금액(원)', '날짜 ', '상대 이름']);
      expect(mapping[ImportField.amount], 0);
      expect(mapping[ImportField.date], 1);
      expect(mapping[ImportField.name], 2);
      final moved = mapping.set(ImportField.memo, 0);
      expect(moved[ImportField.amount], isNull);
      expect(moved[ImportField.memo], 0);
    });

    test('엑셀 날짜 숫자는 날짜 열이 어디 있어도 날짜로 읽는다', () {
      final sheet = xlsx(
        '<row r="1">${text('A1', '이름')}${text('B1', '금액')}'
        '${text('C1', '받은/보낸')}${text('D1', '날짜')}</row>'
        '<row r="2">${text('A2', '가')}<c r="B2"><v>50000</v></c>'
        '${text('C2', '받음')}<c r="D2"><v>46352</v></c></row>',
      );
      final row = LedgerImport.parse(sheet, 'xlsx', [], {}).single;
      expect(row.error, isNull);
      expect(row.key?.date, '2026-11-26');
      expect(row.key?.amount, 50000);
    });
  });

  group('파일을 믿지 않는다', () {
    test('빈 파일과 제목만 있는 파일', () {
      expect(
        () => LedgerImport.parse(Uint8List(0), 'csv', [], {}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('열 제목'),
          ),
        ),
      );
      expect(
        () => LedgerImport.parse(Uint8List(0), 'xlsx', [], {}),
        throwsFormatException,
      );
      expect(parse('날짜,이름,금액,방향\r\n'), isEmpty);
      expect(parse('날짜,이름,금액,방향\r\n\r\n,,,\r\n'), isEmpty);
    });

    test('UTF-8도 한국어 인코딩도 아닌 바이트와 엉뚱한 확장자', () {
      expect(
        () => LedgerImport.parse(
          Uint8List.fromList([0xff, 0xfe, 0x00, 0x81, 0x20, 0xff]),
          'csv',
          [],
          {},
        ),
        throwsFormatException,
      );
      for (final extension in ['xls', 'exe', 'xlsm', '']) {
        expect(
          () => LedgerImport.parse(bytes('a'), extension, [], {}),
          throwsFormatException,
        );
      }
    });

    test('크기·행·열 한도', () {
      expect(
        () =>
            LedgerImport.readTable(Uint8List(LedgerImport.maxBytes + 1), 'csv'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            LedgerImport.tooLarge,
          ),
        ),
      );
      final limit =
          '날짜,이름,금액,방향\n${'2026-11-28,가,100,받음\n' * LedgerImport.maxRows}';
      expect(parse(limit), hasLength(LedgerImport.maxRows));
    });

    test('5,001행과 31열은 거부한다', () {
      expect(
        () => parse(
          '날짜,이름,금액,방향\n${'2026-11-28,가,100,받음\n' * (LedgerImport.maxRows + 1)}',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('5,000행'),
          ),
        ),
      );
      expect(
        () => parse('${List.generate(31, (i) => 'c$i').join(',')}\n'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('30개'),
          ),
        ),
      );
    });

    test('수식 셀은 연결된 열에서만 막고 제목의 수식은 거부한다', () {
      final sheet = xlsx(
        '<row r="1">${text('A1', '날짜')}${text('B1', '금액')}'
        '${text('C1', '받은/보낸')}${text('D1', '누계')}</row>'
        '<row r="2">${text('A2', '2026-11-28')}<c r="B2"><v>100</v></c>'
        '${text('C2', '받음')}<c r="D2"><f>SUM(B2:B2)</f><v>100</v></c></row>'
        '<row r="3">${text('A3', '2026-11-29')}<c r="B3"><f>50+50</f><v>100</v></c>'
        '${text('C3', '받음')}</row>',
      );
      final rows = LedgerImport.parse(sheet, 'xlsx', [], {});
      expect(rows[0].error, isNull);
      expect(rows[1].error, contains('수식'));
      expect(
        () => LedgerImport.parse(
          xlsx('<row r="1"><c r="A1"><f>1</f></c></row>'),
          'xlsx',
          [],
          {},
        ),
        throwsFormatException,
      );
    });

    test('날짜·금액·관계 오류는 행마다 한국어로 알려 준다', () {
      final rows = parse(
        '날짜,이름,금액,방향,관계\n'
        '2026-13-01,가,100,받음,\n'
        '2026-02-30,가,100,받음,\n'
        '2026-11-28,가,5만원,받음,\n'
        '2026-11-28,가,1e5,받음,\n'
        '2026-11-28,가,"50,00",받음,\n'
        '2026-11-28,가,1000000001,받음,\n'
        '2026-11-28,가,0,받음,\n'
        '1899-11-28,가,100,받음,\n'
        '2026-11-28,가,100,받음,${'가' * 31}\n'
        '2026-11-28,${'가' * 101},100,받음,\n',
      );
      expect(rows.map((r) => r.error?.split(' ').first), [
        '날짜를',
        '날짜를',
        '금액은',
        '금액은',
        '금액은',
        '금액은',
        '금액은',
        '날짜를',
        '관계는',
        '이름은',
      ]);
    });

    test('같은 기록은 파일 안에서도 기존 장부와도 중복으로 건너뛴다', () {
      final rows = parse(
        '날짜,이름,금액,방향\n'
        '2026-11-28,김하나,10000,받음\n'
        '2026.11.28,  김하나 ,"10,000",받은\n'
        '2026-11-28,김하나,10000,보낸\n'
        '2026-11-27,이둘,5000,받음\n',
        existing: {ledgerKey('2026-11-27', '이둘', 5000, 'income')},
      );
      expect(rows.map((r) => r.duplicate), [false, true, false, true]);
    });
  });

  group('기기에 저장', () {
    setUp(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      LocalStore.overridePathForTest = inMemoryDatabasePath;
    });
    tearDown(() => LocalStore.instance.resetForTest());

    test('관계를 새 사람에게만 저장하고 되돌리면 새 사람도 사라진다', () async {
      final store = LocalStore.instance;
      await store.createRelationship(counterpartyName: '기존');
      final table = LedgerImport.readTable(
        bytes(
          '날짜,이름,관계,금액,방향\n'
          '2026-11-28,기존,친구,1000,받음\n'
          '2026-11-28,새사람,회사 동료,2000,받음\n',
        ),
        'csv',
      );
      final rows = LedgerImport.parseTable(
        table,
        LedgerImport.guessMapping(table.headers),
        [],
        await store.existingLedgerKeys(),
      );
      final result = await store.importLedger(rows);
      expect(result.added, 2);
      Future<Map<String, String?>> types() async => {
        for (final r in await store.listRelationships())
          r['counterparty_name'] as String: r['relationship_type'] as String?,
      };
      expect(await types(), {'기존': null, '새사람': '직장동료'});
      expect(await store.undoLedgerImport(), 2);
      expect(await types(), {'기존': null});
    });

    test('수식처럼 보이는 이름은 글자 그대로 저장하고 CSV로 내보내면 무력화한다', () async {
      final store = LocalStore.instance;
      final rows = parse(
        '날짜,이름,금액,방향,메모\n'
        '2026-11-28,"=HYPERLINK(""http://x.invalid"",""a"")",1000,받음,@cmd\n',
      );
      await store.importLedger(rows);
      final csv = await store.exportTransactionsCsv();
      expect(csv, contains('\'=HYPERLINK'));
      expect(csv, contains("'@cmd"));
      expect(csv, isNot(contains(',=HYPERLINK')));
    });
  });
}
