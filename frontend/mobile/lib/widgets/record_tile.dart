import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import '../core/app_theme.dart';
import '../models/transaction.dart';
import '../providers/category_provider.dart';
import 'amount_text.dart';

class RecordTile extends StatelessWidget {
  final Transaction? _record;
  final VoidCallback? onDelete;
  final int? sameNameNumber;
  final bool reserveListSlots;
  final bool showEvent;
  final String? relationshipLabel;
  final VoidCallback? onOpenPerson;

  const RecordTile({
    super.key,
    required Transaction record,
    this.onDelete,
    this.sameNameNumber,
    this.reserveListSlots = false,
    this.showEvent = false,
    this.relationshipLabel,
    this.onOpenPerson,
  }) : _record = record;

  const RecordTile.skeleton({super.key})
    : _record = null,
      onDelete = null,
      sameNameNumber = null,
      showEvent = false,
      relationshipLabel = null,
      onOpenPerson = null,
      reserveListSlots = true;

  static IconData eventIcon(String? type) => switch (type) {
    'wedding' => Icons.favorite_outline,
    'funeral' => Icons.local_florist_outlined,
    'birthday' => Icons.cake_outlined,
    'baby' => Icons.child_care_outlined,
    'housewarming' => Icons.home_outlined,
    _ => Icons.volunteer_activism_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final record = _record;
    final colors = Theme.of(context).colorScheme;
    if (record == null) {
      return _frame(
        context,
        leading: const SkeletonAvatar(size: _iconSize, radius: 12),
        title: const SkeletonLine(sizingText: Text('기록 이름', style: _title)),
        trailing: const SizedBox.square(dimension: _actionSize),
        meta: const SkeletonLine(
          sizingText: Text('분류 · 0000.00.00', style: _meta),
        ),
        direction: const SkeletonLine(sizingText: Text('보낸 마음', style: _meta)),
        amount: const SkeletonLine(sizingText: Text('00,000원', style: _amount)),
      );
    }
    final category = context.watch<CategoryProvider>().nameById(
      record.categoryId,
    );
    final direction = record.isExpense ? '보낸 마음' : '받은 마음';
    final event = record.eventType;
    final relationship = relationshipLabel?.trim();
    final eventLabel = showEvent && event != null && event.trim().isNotEmpty
        ? transactionEvents[event] ?? event
        : category;
    final color = record.isExpense
        ? AppColors.sentOf(context)
        : AppColors.receivedOf(context);
    return _frame(
      context,
      leading: Container(
        width: _iconSize,
        height: _iconSize,
        decoration: BoxDecoration(
          color: color.withAlpha(24),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(eventIcon(record.eventType), color: color),
      ),
      title: Text(
        record.counterpartyName ?? '이름 없이 남긴 기록',
        style: _title,
        maxLines: showEvent ? null : 2,
        overflow: showEvent ? null : TextOverflow.ellipsis,
      ),
      trailing: onDelete != null
          ? IconButton(
              key: ValueKey('delete-${record.id}'),
              tooltip: '기록 삭제',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            )
          : Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
      duplicate: sameNameNumber == null
          ? null
          : Text(
              '같은 이름의 기록 $sameNameNumber',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
      meta: Text(
        [
          if (relationship != null && relationship.isNotEmpty) relationship,
          eventLabel,
          DateFormat('yyyy.MM.dd').format(record.transactionDate),
        ].join(' · '),
        maxLines: reserveListSlots ? 1 : null,
        overflow: reserveListSlots ? TextOverflow.ellipsis : null,
        style: _meta.copyWith(color: colors.onSurfaceVariant),
      ),
      direction: ExcludeSemantics(
        child: Text(direction, style: _meta.copyWith(color: color)),
      ),
      amount: AmountText(
        amount: record.amount,
        isExpense: record.isExpense,
        fontSize: 18,
      ),
      memo: record.memo == null || record.memo!.isEmpty
          ? null
          : Text(
              record.memo!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _meta.copyWith(color: colors.onSurfaceVariant),
            ),
      details:
          onOpenPerson ??
          () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (sheetContext) => SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      record.counterpartyName ?? '이름 없이 남긴 기록',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (sameNameNumber != null)
                      Text('같은 이름의 기록 $sameNameNumber'),
                    const SizedBox(height: 16),
                    Text(
                      '$direction · ${formatKRW(record.amount)}',
                      style: TextStyle(
                        color: color,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '$category · ${DateFormat('yyyy년 M월 d일').format(record.transactionDate)}',
                    ),
                    if (record.memo != null && record.memo!.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      SelectableText(record.memo!),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      child: const Text('닫기'),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  static const _iconSize = 44.0;
  static const _actionSize = 48.0;
  static const _title = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
  static const _meta = TextStyle(fontSize: 14);
  static const _amount = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);

  Widget _frame(
    BuildContext context, {
    required Widget leading,
    required Widget title,
    required Widget trailing,
    required Widget meta,
    required Widget direction,
    required Widget amount,
    Widget? duplicate,
    Widget? memo,
    VoidCallback? details,
  }) {
    final body = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: reserveListSlots
                    ? Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          const ExcludeSemantics(
                            child: Opacity(
                              opacity: 0,
                              child: Text('가\n가', style: _title, maxLines: 2),
                            ),
                          ),
                          title,
                        ],
                      )
                    : title,
              ),
              if (reserveListSlots)
                SizedBox.square(dimension: _actionSize, child: trailing)
              else
                trailing,
            ],
          ),
          const SizedBox(height: 12),
          if (duplicate != null)
            duplicate
          else if (reserveListSlots)
            ExcludeSemantics(
              child: Opacity(
                opacity: 0,
                child: Text('가', style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
          meta,
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [direction, amount],
          ),
          if (memo != null || reserveListSlots) ...[
            const SizedBox(height: 8),
            memo ??
                const ExcludeSemantics(
                  child: Opacity(opacity: 0, child: Text('가', style: _meta)),
                ),
          ],
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: details == null
          ? ExcludeSemantics(child: body)
          : InkWell(onTap: details, child: body),
    );
  }
}
