import 'dart:convert';
import 'dart:typed_data';

import 'package:cp949_codec/cp949_codec.dart';

import '../models/category.dart';
import 'backup_format.dart';
import 'ledger_date.dart';
import 'visible_text.dart';
import 'xlsx_rows.dart';

typedef LedgerKey = ({
  String date,
  String person,
  double amount,
  String direction,
});

typedef LedgerMatch = ({String date, String person, String direction});

LedgerMatch ledgerMatch(LedgerKey key) =>
    (date: key.date, person: key.person, direction: key.direction);

Map<LedgerMatch, Set<double>> ledgerAmounts(Set<LedgerKey> keys) {
  final amounts = <LedgerMatch, Set<double>>{};
  for (final key in keys) {
    (amounts[ledgerMatch(key)] ??= {}).add(key.amount);
  }
  return amounts;
}

LedgerKey ledgerKey(
  String date,
  String? person,
  num amount,
  String direction,
) => (
  date: ledgerDateText(date),
  person: (person ?? '').trim().toLowerCase(),
  amount: amount.toDouble(),
  direction: direction,
);

LedgerKey ledgerKeyFromRow(Map<String, Object?> row) => ledgerKey(
  row['transaction_date'] as String,
  row['counterparty_name'] as String?,
  row['amount'] as num,
  row['type'] as String,
);

class ImportRow {
  final int number;
  final List<String> cells;
  final String? error;
  final LedgerKey? key;
  final String? categoryId;
  final bool duplicate;
  final Set<double> similarAmounts;

  /// One of the relationship types the app offers, or '' when the file has
  /// none. Rows with an error keep the text as typed.
  final String relation;

  const ImportRow(
    this.number,
    this.cells, {
    this.error,
    this.key,
    this.categoryId,
    this.duplicate = false,
    this.similarAmounts = const {},
    this.relation = '',
  });

  String get person => visibleText(cells[1]);
  String get memo => visibleText(cells[5]);
}

Iterable<ImportRow> approvedLedgerRows(
  Iterable<ImportRow> rows,
  Set<int> approvedSimilar,
) => rows.where((row) =>
    row.error == null &&
    row.key != null &&
    !row.duplicate &&
    (row.similarAmounts.isEmpty || approvedSimilar.contains(row.number)));

/// Ledger fields a file column can be connected to.
enum ImportField {
  date('날짜', required: true),
  name('이름'),
  relation('관계'),
  amount('금액', required: true),
  direction('받은/보낸', required: true),
  category('장부 분류'),
  memo('메모');

  const ImportField(this.label, {this.required = false});
  final String label;
  final bool required;
}

/// Which file column feeds which field. A file without a direction column can
/// use [fixedDirection] ('income' or 'expense') for every row instead.
class ColumnMapping {
  const ColumnMapping([this.columns = const {}, this.fixedDirection]);

  final Map<ImportField, int> columns;
  final String? fixedDirection;

  int? operator [](ImportField field) => columns[field];

  /// A column feeds one field only, so it leaves any field that used it.
  ColumnMapping set(ImportField field, int? column) {
    final next = {...columns}..removeWhere((f, c) => f == field || c == column);
    if (column != null) next[field] = column;
    return ColumnMapping(
      next,
      field == ImportField.direction && column != null ? null : fixedDirection,
    );
  }

  ColumnMapping withFixedDirection(String? direction) => ColumnMapping(
    direction == null ? columns : ({...columns}..remove(ImportField.direction)),
    direction,
  );

  List<ImportField> get missing => [
    for (final field in ImportField.values)
      if (field.required &&
          columns[field] == null &&
          !(field == ImportField.direction && fixedDirection != null))
        field,
  ];

  bool get complete => missing.isEmpty;
}

/// The first worksheet or CSV, read as text cells below a header row.
class ImportTable {
  const ImportTable({
    required this.bytes,
    required this.extension,
    required this.headers,
    required this.rows,
    required this.dateColumn,
  });

  final Uint8List bytes;
  final String extension;
  final List<String> headers;
  final List<SheetRow> rows;

  /// Column whose numeric Excel cells were read as dates, if any.
  final int? dateColumn;

  bool get isCsv => extension.toLowerCase() == 'csv';
}

abstract final class LedgerImport {
  static const maxBytes = 5 * 1024 * 1024;
  static const maxRows = 5000;
  static const maxColumns = 30;
  static const tooLarge = '5MB 이하의 엑셀 또는 CSV 파일을 선택해 주세요.';
  static const headers = ['날짜', '이름', '금액', '방향', '장부 분류', '메모'];
  static const relationTypes = ['가족', '친구', '직장동료', '지인', '기타'];
  static String get template => '${headers.join(',')}\r\n';

  static const _aliases = <ImportField, List<String>>{
    ImportField.date: ['날짜', '일자', '일시', '경조사일', '행사일', '결혼일', 'date'],
    ImportField.name: ['이름', '성명', '성함', '상대', '상대방', '상대방이름', 'name'],
    ImportField.relation: ['관계', '친분', '호칭', 'relation'],
    ImportField.amount: [
      '금액',
      '금액(원)',
      '축의금',
      '부조금',
      '조의금',
      '경조사비',
      '액수',
      '원',
      'amount',
    ],
    ImportField.direction: [
      '방향',
      '받은/보낸',
      '받음/보냄',
      '받은보낸',
      '보낸/받은',
      '보냄/받음',
      '구분',
      '유형',
      '종류',
      '수입/지출',
      'direction',
    ],
    ImportField.category: ['장부분류', '분류', '카테고리', '항목'],
    ImportField.memo: ['메모', '비고', '내용', '설명', '적요', '기타', 'memo', 'note'],
  };
  static const _partial = <ImportField, List<String>>{
    ImportField.date: ['날짜', '일자'],
    ImportField.name: ['이름', '성명'],
    ImportField.relation: ['관계'],
    ImportField.amount: ['금액'],
    ImportField.memo: ['메모', '비고'],
  };

  static String _normalize(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[\s\u00a0\u3000]+'), '');

  /// Connects columns whose titles are recognisable; the user can change any
  /// of them before saving.
  static ColumnMapping guessMapping(List<String> headers) {
    final titles = headers.map(_normalize).toList();
    var mapping = const ColumnMapping();
    void assign(ImportField field, bool Function(String) matches) {
      if (mapping[field] != null) return;
      for (var i = 0; i < titles.length; i++) {
        if (!mapping.columns.containsValue(i) && matches(titles[i])) {
          mapping = mapping.set(field, i);
          return;
        }
      }
    }

    for (final field in ImportField.values) {
      assign(field, (title) => _aliases[field]!.contains(title));
    }
    for (final MapEntry(key: field, value: words) in _partial.entries) {
      assign(field, (title) => words.any(title.contains));
    }
    return mapping;
  }

  static String errorCsv(Iterable<ImportRow> rows) {
    final csv = StringBuffer('\uFEFF행,${headers.join(',')},관계,고칠 내용\r\n');
    for (final row in rows) {
      if (row.error case final error?) {
        csv
          ..write(
            [
              row.number,
              for (var i = 0; i < headers.length; i++)
                if (i < row.cells.length) row.cells[i] else '',
              row.relation,
              error,
            ].map(spreadsheetCsvCell).join(','),
          )
          ..write('\r\n');
      }
    }
    return csv.toString();
  }

  /// Reads the file into cells without interpreting them. [dateColumn] picks
  /// the xlsx column whose numeric cells are Excel dates.
  static ImportTable readTable(
    Uint8List bytes,
    String extension, {
    int? dateColumn,
  }) {
    if (bytes.length > maxBytes) throw const FormatException(tooLarge);
    final List<SheetRow> rows;
    try {
      rows = switch (extension.toLowerCase()) {
        'csv' => _csvRows(_decodeCsv(bytes)),
        'xlsx' => xlsxRows(bytes, maxRows, maxColumns, dateColumn: dateColumn),
        'xlsm' || 'xltm' || 'xlam' => throw const FormatException(
          '매크로 파일은 가져올 수 없어요. 매크로 없이 .xlsx로 저장해 주세요.',
        ),
        _ => throw const FormatException('.xlsx 또는 .csv 파일을 선택해 주세요.'),
      };
    } on FormatException catch (e) {
      // Only our own Korean messages are shown; a parser package's English
      // message says nothing useful to the user.
      if (e.source == null && RegExp(r'[가-힣]').hasMatch(e.message)) rethrow;
      throw const FormatException('파일을 읽을 수 없어요. 엑셀(.xlsx) 또는 CSV인지 확인해 주세요.');
    } catch (_) {
      throw const FormatException('파일 구조를 읽을 수 없어요. 첫 번째 시트가 표 형태인지 확인해 주세요.');
    }
    const noTitles = FormatException(
      '첫 행에 열 제목이 있어야 해요. 날짜·이름·금액·받은/보낸 같은 제목을 적어 주세요.',
    );
    if (rows.isEmpty || rows.first.number != 1 || rows.first.hasFormula) {
      throw noTitles;
    }
    final titles = [...rows.first.cells];
    while (titles.isNotEmpty && titles.last.trim().isEmpty) {
      titles.removeLast();
    }
    if (titles.isEmpty) throw noTitles;
    if (titles.length > maxColumns) {
      throw const FormatException('열은 30개까지 읽을 수 있어요.');
    }
    if (titles.any((s) => s.length > 2048)) {
      throw const FormatException('열 제목이 너무 길어요.');
    }
    return ImportTable(
      bytes: bytes,
      extension: extension,
      headers: [for (final title in titles) title.trim()],
      rows: rows.skip(1).toList(),
      dateColumn: dateColumn,
    );
  }

  /// Convenience for files whose titles are all recognisable.
  static List<ImportRow> parse(
    Uint8List bytes,
    String extension,
    List<Category> categories,
    Set<LedgerKey> existing,
  ) {
    var table = readTable(bytes, extension);
    final mapping = guessMapping(table.headers);
    if (!mapping.complete) throw missingColumns(mapping);
    final dateColumn = mapping[ImportField.date];
    if (!table.isCsv && dateColumn != table.dateColumn) {
      table = readTable(bytes, extension, dateColumn: dateColumn);
    }
    return parseTable(table, mapping, categories, existing);
  }

  static FormatException missingColumns(
    ColumnMapping mapping,
  ) => FormatException(
    '${mapping.missing.map((f) => f.label).join('·')} 열을 찾지 못했어요. 연결할 열을 직접 골라 주세요.',
  );

  static List<ImportRow> parseTable(
    ImportTable table,
    ColumnMapping mapping,
    List<Category> categories,
    Set<LedgerKey> existing,
  ) {
    if (!mapping.complete) throw missingColumns(mapping);
    final used = mapping.columns.values.toSet();
    final seen = {...existing};
    final amounts = ledgerAmounts(existing);
    String at(SheetRow row, ImportField field) {
      final column = mapping[field];
      return column == null || column >= row.cells.length
          ? ''
          : row.cells[column];
    }

    final result = <ImportRow>[];
    for (final row in table.rows) {
      final cells = [
        at(row, ImportField.date),
        at(row, ImportField.name),
        at(row, ImportField.amount),
        switch (mapping.fixedDirection) {
          'income' => '받음',
          'expense' => '보냄',
          _ => at(row, ImportField.direction),
        },
        at(row, ImportField.category),
        at(row, ImportField.memo),
      ];
      final relation = at(row, ImportField.relation);
      final formula = row.formulaColumns.any(used.contains);
      // A fixed direction is not something the row itself contains.
      final content = [
        for (var i = 0; i < cells.length; i++)
          if (i != 3 || mapping.fixedDirection == null) cells[i],
        relation,
      ];
      final blank = !content.any((s) => s.length > 2048 || s.trim().isNotEmpty);
      if (!formula && blank) continue;
      ImportRow bad(String message) =>
          ImportRow(row.number, cells, error: message, relation: relation);
      if (formula) {
        result.add(bad('수식은 값으로 바꿔 주세요.'));
      } else if (table.isCsv && row.cells.length != table.headers.length) {
        result.add(bad('쉼표와 열 개수(${table.headers.length}개)를 확인해 주세요.'));
      } else {
        final rowResult = _validate(row.number, cells, relation, categories, seen);
        final key = rowResult.key;
        final similar = key == null || rowResult.duplicate
            ? null
            : amounts[ledgerMatch(key)];
        result.add(similar == null ? rowResult : ImportRow(
          rowResult.number, rowResult.cells, key: key,
          categoryId: rowResult.categoryId, relation: rowResult.relation,
          similarAmounts: Set.unmodifiable(similar),
        ));
      }
    }
    return result;
  }

  static ImportRow _validate(
    int number,
    List<String> cells,
    String relationText,
    List<Category> categories,
    Set<LedgerKey> seen,
  ) {
    ImportRow bad(String message) =>
        ImportRow(number, cells, error: message, relation: relationText);
    if (cells.any((s) => s.length > 2048) || relationText.length > 2048) {
      return bad('셀에 입력한 내용이 너무 길어요.');
    }
    final [date, person, value, direction, category, memo] = cells
        .map(visibleText)
        .toList();
    final relationRaw = visibleText(relationText);
    final day = _date(date);
    if (day == null) {
      return bad('날짜를 2026-11-28처럼 실제 날짜로 입력해 주세요.');
    }
    if (person.isEmpty && cells[1].trim().isNotEmpty) {
      return bad('이름에 보이는 글자가 없어요. 보이지 않는 문자를 지우고 다시 입력해 주세요.');
    }
    if (relationRaw.isEmpty && relationText.trim().isNotEmpty) {
      return bad('관계에 보이는 글자가 없어요. 보이지 않는 문자를 지우고 다시 입력해 주세요.');
    }
    if (person.length > 100) return bad('이름은 100자 이내로 입력해 주세요.');
    if (memo.length > 1000) return bad('메모는 1,000자 이내로 입력해 주세요.');
    if (relationRaw.length > 30) return bad('관계는 30자 이내로 입력해 주세요.');
    for (var i = 0; i < cells.length; i++) {
      if (cells[i].contains('\u0000')) {
        return bad('${headers[i]} 열에 읽을 수 없는 문자가 있어요.');
      }
    }
    if (relationRaw.contains('\u0000')) return bad('관계 열에 읽을 수 없는 문자가 있어요.');
    final amountText = value.replaceFirst(RegExp(r'\s*원$'), '');
    final amount = int.tryParse(amountText.replaceAll(',', ''));
    if (!RegExp(
          r'^-?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)$',
        ).hasMatch(amountText) ||
        amount == null ||
        amount == 0 ||
        amount.abs() > 1000000000) {
      return bad('금액은 1~10억 원 사이의 정수로 입력해 주세요.');
    }
    final type = switch (_normalize(direction)) {
      '보냄' || '보낸' || '보낸마음' || '지출' => 'expense',
      '받음' || '받은' || '받은마음' || '수입' => 'income',
      _ => null,
    };
    if (type == null) return bad('방향에 ‘보냄’ 또는 ‘받음’을 입력해 주세요.');
    if (type == 'income' && amount < 0) {
      return bad('금액은 ‘받음’일 때 양수로 입력해 주세요.');
    }
    final categoryId = category.isEmpty
        ? (type == 'expense' ? 'sys-14' : 'sys-15')
        : categories
              .where(
                (c) =>
                    c.type == type &&
                    (c.displayName == category || c.name == category),
              )
              .singleOrNull
              ?.id;
    if (categoryId == null) return bad('장부 분류에 방향에 맞는 이름을 입력하거나 비워 주세요.');
    final key = ledgerKey(day, person, amount.abs(), type);
    return ImportRow(
      number,
      cells,
      key: key,
      categoryId: categoryId,
      duplicate: !seen.add(key),
      relation: relationType(relationRaw),
    );
  }

  /// Maps free text such as 친척 or 회사 동료 to one of [relationTypes], so the
  /// relationship screen can always show it.
  static String relationType(String text) {
    final value = _normalize(text);
    if (value.isEmpty) return '';
    const groups = {
      '가족': [
        '가족', '친척', '부모', '아버지', '어머니', '아빠', '엄마', '형', '누나', '언니', //
        '오빠', '동생', '형제', '자매', '할머니', '할아버지', '삼촌', '이모', '고모', '사촌',
        '시댁', '처가', '본인',
      ],
      '친구': ['친구', '동창', '절친'],
      '직장동료': ['직장', '동료', '회사', '상사', '후배', '선배', '거래처'],
      '지인': ['지인', '이웃', '모임', '동호회', '교회'],
    };
    for (final MapEntry(key: type, value: words) in groups.entries) {
      if (words.any(value.contains)) return type;
    }
    return '기타';
  }

  static String? _date(String text) {
    final parts = RegExp(
      r'^(\d{4})\s*(?:[./-]|년)\s*(\d{1,2})\s*(?:[./-]|월)\s*(\d{1,2})\s*[.일]?'
      r'(?:\s*\([월화수목금토일]\))?(?:[ T]\d{1,2}:\d{2}(?::\d{2})?)?$',
    ).firstMatch(text);
    final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(text);
    final match = parts ?? compact;
    if (match == null) return null;
    final year = int.parse(match[1] ?? '');
    final month = int.parse(match[2] ?? '');
    final day = int.parse(match[3] ?? '');
    if (year < 1900 || year > 2100) return null;
    final date = DateTime.utc(year, month, day);
    if (date.month != month || date.day != day) return null;
    return date.toIso8601String().substring(0, 10);
  }

  static String _decodeCsv(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      try {
        return const CP949Codec().decode(bytes);
      } on FormatException {
        throw const FormatException('CSV는 UTF-8 또는 한국어 인코딩으로 저장해 주세요.');
      }
    }
  }

  static List<SheetRow> _csvRows(String text) {
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final rows = <SheetRow>[];
    var cells = <String>[];
    var field = StringBuffer();
    var quoted = false;
    var closed = false;
    void addField() {
      if (cells.length >= maxColumns) {
        throw const FormatException('열은 30개까지 읽을 수 있어요.');
      }
      cells.add(field.toString());
      field = StringBuffer();
      closed = false;
    }

    void addRow() {
      addField();
      if (rows.length > maxRows) {
        throw const FormatException('제목 아래 5,000행까지 가져올 수 있어요.');
      }
      rows.add((
        number: rows.length + 1,
        cells: cells,
        formulaColumns: <int>{},
      ));
      cells = [];
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write(c);
            i++;
          } else {
            quoted = false;
            closed = true;
          }
        } else {
          field.write(c);
        }
      } else if (c == ',') {
        addField();
      } else if (c == '\r' || c == '\n') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        addRow();
      } else if (!closed && c == '"' && field.isEmpty) {
        quoted = true;
      } else if (closed || c == '"') {
        throw FormatException('CSV ${rows.length + 1}행의 따옴표가 올바르지 않아요.');
      } else {
        field.write(c);
      }
    }
    if (quoted) {
      throw FormatException('CSV ${rows.length + 1}행의 따옴표가 닫히지 않았어요.');
    }
    if (field.isNotEmpty || closed || cells.isNotEmpty) addRow();
    return rows;
  }
}
