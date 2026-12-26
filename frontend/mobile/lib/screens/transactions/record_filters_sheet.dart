import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

import '../../models/category.dart';
import '../../models/record_query.dart';

typedef RecordFilters = (String?, RecordOrder, DateTimeRange?);

class RecordFiltersSheet extends StatefulWidget {
  final RecordFilters initial;
  final List<Category> categories;

  const RecordFiltersSheet({
    super.key,
    required this.initial,
    required this.categories,
  });

  @override
  State<RecordFiltersSheet> createState() => _RecordFiltersSheetState();
}

class _RecordFiltersSheetState extends State<RecordFiltersSheet> {
  late String? _category = widget.initial.$1;
  late RecordOrder _order = widget.initial.$2;
  late DateTimeRange? _period = widget.initial.$3;

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('yyyy.MM.dd');
    final period = _period;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          LeeeoSpace.xl,
          0,
          LeeeoSpace.xl,
          LeeeoSpace.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('필터', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: LeeeoSpace.lg),
            DropdownButtonFormField<String>(
              decoration: const InputDecoration(labelText: '장부 분류'),
              isExpanded: true,
              initialValue: _category ?? '',
              items: [
                const DropdownMenuItem(value: '', child: Text('모든 분류')),
                for (final category in widget.categories)
                  DropdownMenuItem(
                    value: category.id,
                    child: Text(
                      category.displayName,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _category = value == '' ? null : value),
            ),
            const SizedBox(height: LeeeoSpace.md),
            DropdownButtonFormField<RecordOrder>(
              decoration: const InputDecoration(labelText: '정렬'),
              initialValue: _order,
              isExpanded: true,
              items: [
                for (final (order, label) in const [
                  (RecordOrder.newest, '최근순'),
                  (RecordOrder.oldest, '오래된순'),
                  (RecordOrder.largest, '큰 금액순'),
                  (RecordOrder.smallest, '작은 금액순'),
                ])
                  DropdownMenuItem(value: order, child: Text(label)),
              ],
              onChanged: (value) =>
                  setState(() => _order = value ?? RecordOrder.newest),
            ),
            const SizedBox(height: LeeeoSpace.md),
            OutlinedButton.icon(
              onPressed: () async {
                final value = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2100, 12, 31),
                  initialDateRange: period,
                );
                if (mounted && value != null) setState(() => _period = value);
              },
              icon: const Icon(Icons.date_range_outlined),
              label: Text(
                period == null
                    ? '기간: 전체'
                    : '${format.format(period.start)} ~ ${format.format(period.end)}',
                textAlign: TextAlign.center,
              ),
            ),
            if (period != null)
              TextButton(
                onPressed: () => setState(() => _period = null),
                child: const Text('기간 지우기'),
              ),
            const SizedBox(height: LeeeoSpace.md),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (_category, _order, _period)),
              child: const Text('적용'),
            ),
            TextButton(
              onPressed:
                  _category == null &&
                      _order == RecordOrder.newest &&
                      period == null
                  ? null
                  : () => Navigator.pop<RecordFilters>(context, (
                      null,
                      RecordOrder.newest,
                      null,
                    )),
              child: const Text('필터 초기화'),
            ),
          ],
        ),
      ),
    );
  }
}
