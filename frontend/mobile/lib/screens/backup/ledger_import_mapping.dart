import 'package:flutter/material.dart';

import '../../data/ledger_import.dart';

const _income = -1;
const _expense = -2;

String _letter(int index) =>
    String.fromCharCode(65 + index % 26) * (index ~/ 26 + 1);

class LedgerImportMapping extends StatelessWidget {
  const LedgerImportMapping({
    super.key,
    required this.table,
    required this.mapping,
    required this.onChanged,
  });

  final ImportTable table;
  final ColumnMapping mapping;
  final ValueChanged<ColumnMapping> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = mapping.missing;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('열 연결', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('파일의 열이 장부의 어느 항목인지 확인해 주세요. 제목으로 찾은 열을 미리 골라 두었어요.'),
            const SizedBox(height: 16),
            for (final field in ImportField.values) ...[
              _FieldPicker(
                field: field,
                table: table,
                mapping: mapping,
                onChanged: onChanged,
              ),
              const SizedBox(height: 12),
            ],
            Semantics(
              liveRegion: true,
              child: Text(
                missing.isEmpty
                    ? '필수 열을 모두 연결했어요.'
                    : '${missing.map((f) => f.label).join('·')} 열을 골라 주세요.',
                style: missing.isEmpty
                    ? null
                    : TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldPicker extends StatelessWidget {
  const _FieldPicker({
    required this.field,
    required this.table,
    required this.mapping,
    required this.onChanged,
  });

  final ImportField field;
  final ImportTable table;
  final ColumnMapping mapping;
  final ValueChanged<ColumnMapping> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDirection = field == ImportField.direction;
    final int? value = isDirection && mapping.fixedDirection != null
        ? (mapping.fixedDirection == 'income' ? _income : _expense)
        : mapping[field];
    return DropdownButtonFormField<int?>(
      key: ValueKey('${field.name}-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: field.required ? '${field.label} (필수)' : field.label,
      ),
      items: [
        DropdownMenuItem(
          value: null,
          child: Text(field.required ? '열 선택' : '연결 안 함'),
        ),
        if (isDirection) ...const [
          DropdownMenuItem(value: _income, child: Text('모든 행이 받은 마음')),
          DropdownMenuItem(value: _expense, child: Text('모든 행이 보낸 마음')),
        ],
        for (var i = 0; i < table.headers.length; i++)
          DropdownMenuItem(
            value: i,
            child: Text(
              '${_letter(i)}열 · ${table.headers[i].isEmpty ? '(제목 없음)' : table.headers[i]}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (choice) => onChanged(switch (choice) {
        _income when isDirection => mapping.withFixedDirection('income'),
        _expense when isDirection => mapping.withFixedDirection('expense'),
        _ =>
          isDirection && choice == null
              ? mapping.withFixedDirection(null).set(field, null)
              : mapping.set(field, choice),
      }),
    );
  }
}
