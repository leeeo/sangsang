import 'package:flutter/material.dart';

import '../../data/ledger_import.dart';
import '../../data/visible_text.dart';
import '../../widgets/amount_text.dart';

class LedgerImportPreview extends StatelessWidget {
  const LedgerImportPreview({
    super.key,
    required this.rows,
    required this.page,
    required this.busy,
    required this.onPage,
    required this.onSave,
    required this.approvedSimilar,
    required this.onSimilar,
  });

  static const pageSize = 10;
  final List<ImportRow> rows;
  final int page;
  final bool busy;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onSave;
  final Set<int> approvedSimilar;
  final void Function(int row, bool enabled) onSimilar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invalid = rows.where((r) => r.error != null).length;
    final duplicates = rows.where((r) => r.duplicate).length;
    final eligible = rows
        .where(
          (row) =>
              row.error == null &&
              !row.duplicate &&
              (row.similarAmounts.isEmpty ||
                  approvedSimilar.contains(row.number)),
        )
        .length;
    final pageCount = (rows.length / pageSize).ceil();
    final showRelation = rows.any((r) => r.relation.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('저장 전 미리보기', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          const Text('제목 아래에 가져올 기록이 없어요.')
        else ...[
          Semantics(
            liveRegion: true,
            child: Text('${rows.length}행 · 오류 $invalid행 · 중복 $duplicates행'),
          ),
          const SizedBox(height: 8),
          const Text('같은 날짜·이름·금액·방향이면 중복으로 건너뛰어요. 같은 이름은 앱에서 같은 사람으로 모아 봐요.'),
          const SizedBox(height: 8),
          const Text('표를 가로로 움직여 나머지 열을 확인할 수 있어요.'),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                dataRowMaxHeight: double.infinity,
                columns: [
                  const DataColumn(label: Text('행')),
                  const DataColumn(label: Text('상태')),
                  for (final heading in LedgerImport.headers)
                    DataColumn(label: Text(heading)),
                  if (showRelation) const DataColumn(label: Text('관계')),
                ],
                rows: [
                  for (final row in rows.skip(page * pageSize).take(pageSize))
                    DataRow(
                      cells: [
                        DataCell(Text('${row.number}')),
                        DataCell(
                          SizedBox(
                            width: 184,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: row.similarAmounts.isNotEmpty
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text('비슷한 기록이 있어요'),
                                        Text(
                                          '파일: ${formatKRW(row.key!.amount)}',
                                        ),
                                        Text(
                                          '장부: ${row.similarAmounts.map(formatKRW).join(', ')}',
                                        ),
                                        CheckboxListTile(
                                          title: const Text('그래도 추가'),
                                          contentPadding: EdgeInsets.zero,
                                          value: approvedSimilar.contains(
                                            row.number,
                                          ),
                                          onChanged: busy
                                              ? null
                                              : (value) => onSimilar(
                                                  row.number,
                                                  value ?? false,
                                                ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      switch (row.error) {
                                        final message? => '고칠 것: $message',
                                        null when row.duplicate => '이미 있는 기록',
                                        null => '정상',
                                      },
                                      style: row.error == null
                                          ? null
                                          : TextStyle(
                                              color: theme.colorScheme.error,
                                            ),
                                    ),
                            ),
                          ),
                        ),
                        for (var i = 0; i < LedgerImport.headers.length; i++)
                          DataCell(
                            Text(switch (i < row.cells.length
                                ? row.cells[i]
                                : '') {
                              final raw when raw.length > 2048 => '내용이 너무 길어요',
                              final raw => switch (visibleText(raw)) {
                                '' => '—',
                                final value when value.length > 100 =>
                                  '${value.characters.take(100)}…',
                                final value => value,
                              },
                            }, maxLines: 1),
                          ),
                        if (showRelation)
                          DataCell(
                            Text(
                              visibleText(row.relation).isEmpty
                                  ? '—'
                                  : visibleText(row.relation),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          if (pageCount > 1)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: page == 0 || busy ? null : () => onPage(page - 1),
                  child: const Text('이전'),
                ),
                Text('${page + 1} / $pageCount'),
                TextButton(
                  onPressed: page + 1 == pageCount || busy
                      ? null
                      : () => onPage(page + 1),
                  child: const Text('다음'),
                ),
              ],
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy || eligible == 0 ? null : () => onSave(eligible),
            child: Text('문제없는 새 기록 $eligible건만 추가'),
          ),
        ],
      ],
    );
  }
}
