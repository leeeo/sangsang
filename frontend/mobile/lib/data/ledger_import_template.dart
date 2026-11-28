import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'ledger_import.dart';

/// Minimal OOXML workbook: no formulas, styles, external targets or macros.
Uint8List ledgerImportTemplate() {
  const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package = 'http://schemas.openxmlformats.org/package/2006';
  const sheetType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml';
  final zip = Archive();
  void add(String name, String content) =>
      zip.add(ArchiveFile.bytes(name, utf8.encode(content)));
  add('[Content_Types].xml', '''
<Types xmlns="$package/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="$sheetType.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$sheetType.worksheet+xml"/>
<Override PartName="/xl/worksheets/sheet2.xml" ContentType="$sheetType.worksheet+xml"/>
</Types>''');
  add('_rels/.rels', '''
<Relationships xmlns="$package/relationships">
<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
  add('xl/workbook.xml', '''
<workbook xmlns="$ns" xmlns:r="$rel"><sheets>
<sheet name="기록" sheetId="1" r:id="rId1"/>
<sheet name="안내" sheetId="2" r:id="rId2"/>
</sheets></workbook>''');
  add('xl/_rels/workbook.xml.rels', '''
<Relationships xmlns="$package/relationships">
<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="$rel/worksheet" Target="worksheets/sheet2.xml"/>
</Relationships>''');
  final worksheets = [
    [
      LedgerImport.headers,
      ['2026-11-28', '예시 이름', '50000', '보냄', '', '예시 기록'],
    ],
    [
      ['첫 시트의 예시 행을 지우거나 실제 기록으로 바꿔 주세요.'],
      ['날짜, 금액, 방향은 필수예요. 방향은 보냄 또는 받음으로 입력하세요.'],
      ['이름, 장부 분류, 메모는 비워도 돼요.'],
      ['새 기록만 추가돼요. 저장 전에 미리보기에서 확인해 주세요.'],
    ],
  ];
  for (final (i, rows) in worksheets.indexed) {
    final xml = XmlBuilder();
    xml.element(
      'worksheet',
      attributes: {'xmlns': ns},
      nest: () {
        xml.element(
          'sheetData',
          nest: () {
            for (final (r, row) in rows.indexed) {
              xml.element(
                'row',
                attributes: {'r': '${r + 1}'},
                nest: () {
                  for (final (c, value) in row.indexed) {
                    xml.element(
                      'c',
                      attributes: {
                        'r': '${String.fromCharCode(65 + c)}${r + 1}',
                        't': 'inlineStr',
                      },
                      nest: () {
                        xml.element(
                          'is',
                          nest: () => xml.element('t', nest: value),
                        );
                      },
                    );
                  }
                },
              );
            }
          },
        );
      },
    );
    add('xl/worksheets/sheet${i + 1}.xml', xml.buildDocument().toXmlString());
  }
  return ZipEncoder().encodeBytes(zip);
}
