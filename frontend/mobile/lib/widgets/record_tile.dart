import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import '../core/app_theme.dart';
import '../models/transaction.dart';
import '../providers/category_provider.dart';
import 'amount_text.dart';
import 'ledger_columns.dart';
import 'ledger_group_row.dart';

class RecordTile extends StatelessWidget {
  final Transaction? _record;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final int? sameNameNumber;
  final bool shortDate;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool showEvent;
  final bool personTimeline;
  final String? relationshipLabel;
  final VoidCallback? onOpenPerson;

  const RecordTile.compact({
    super.key,
    required Transaction record,
    this.onDelete,
    this.onEdit,
    this.sameNameNumber,
    this.showEvent = false,
    this.personTimeline = false,
    this.relationshipLabel,
    this.onOpenPerson,
    this.shortDate = false,
    required this.firstInGroup,
    required this.lastInGroup,
  }) : _record = record;

  const RecordTile.skeleton({
    super.key,
    required this.firstInGroup,
    required this.lastInGroup,
  }) : _record = null,
       onDelete = null,
       onEdit = null,
       sameNameNumber = null,
       showEvent = false,
       personTimeline = false,
       relationshipLabel = null,
       onOpenPerson = null,
       shortDate = true;

  @override
  Widget build(BuildContext context) {
    final record = _record;
    final colors = Theme.of(context).colorScheme;
    if (record == null) {
      return _compactFrame(
        context,
        title: const SkeletonLine(sizingText: Text('기록 이름', style: _title)),
        meta: const SkeletonLine(sizingText: Text('분류 · 00.00', style: _meta)),
        direction: const SkeletonLine(sizingText: Text('보낸 마음', style: _meta)),
        amount: const SkeletonLine(sizingText: Text('00,000원', style: _amount)),
        tableCategory: const SkeletonLine(sizingText: Text('분류', style: _meta)),
        tableDate: const SkeletonLine(
          sizingText: Text('00.00', style: _meta, maxLines: 1, softWrap: false),
        ),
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
    final name = record.counterpartyName ?? '이름 없이 남긴 기록';
    final details =
        onOpenPerson ??
        () => _openDetails(
          context,
          record,
          name,
          category,
          direction,
          relationship,
        );
    final date = DateFormat(
      shortDate ? 'MM.dd' : 'yyyy.MM.dd',
    ).format(record.transactionDate);
    final metaStyle = _meta.copyWith(color: colors.onSurfaceVariant);
    final memo = personTimeline
        ? record.memo?.trim().replaceAll(RegExp(r'\s+'), ' ')
        : null;
    final title = personTimeline && category == '분류 미지정' && event != null
        ? transactionEvents[event] ?? category
        : personTimeline
        ? category
        : name;
    final dateText = Text(date, style: metaStyle);
    final categoryLabel = [
      if (relationship != null && relationship.isNotEmpty) relationship,
      eventLabel,
    ].join(' · ');
    final directionText = Text(direction, style: _meta.copyWith(color: color));
    return _compactFrame(
      context,
      title: Text(title, style: _title),
      amount: AmountText(
        amount: record.amount,
        isExpense: record.isExpense,
        fontSize: LeeeoType.body,
      ),
      meta: Text('$categoryLabel · $date', style: metaStyle),
      memo: memo == null || memo.isEmpty
          ? null
          : Text(
              memo,
              style: metaStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      tableCategory: Text(
        categoryLabel,
        style: metaStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      tableDate: dateText,
      directionText: directionText,
      direction: ExcludeSemantics(child: directionText),
      details: details,
    );
  }

  Future<void> _openDetails(
    BuildContext context,
    Transaction record,
    String name,
    String category,
    String direction,
    String? relationship,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: Theme.of(context).textTheme.headlineSmall),
            if (sameNameNumber != null) Text('같은 이름의 기록 $sameNameNumber'),
            const SizedBox(height: 16),
            Wrap(
              spacing: LeeeoSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ExcludeSemantics(child: Text(direction)),
                AmountText(
                  amount: record.amount,
                  isExpense: record.isExpense,
                  fontSize: LeeeoType.headingSmall,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '$category · ${DateFormat('yyyy년 M월 d일').format(record.transactionDate)}',
            ),
            if (record.eventType case final event? when event.isNotEmpty)
              Text('경조사: ${transactionEvents[event] ?? event}'),
            if (relationship != null && relationship.isNotEmpty)
              Text('관계: $relationship'),
            if (record.memo != null && record.memo!.isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(record.memo!),
            ],
            const SizedBox(height: 24),
            if (onEdit != null) ...[
              FilledButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  onEdit!();
                },
                child: const Text('기록 수정'),
              ),
              const SizedBox(height: LeeeoSpace.sm),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('닫기'),
              ),
            ] else
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('닫기'),
              ),
            if (onDelete != null)
              TextButton(
                key: ValueKey('delete-${record.id}'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  onDelete!();
                },
                child: const Text('삭제'),
              ),
          ],
        ),
      ),
    ),
  );

  static const _title = TextStyle(
    fontSize: LeeeoType.body,
    fontWeight: FontWeight.w600,
  );
  static const _meta = TextStyle(fontSize: LeeeoType.small);
  static const _amount = TextStyle(
    fontSize: LeeeoType.body,
    fontWeight: FontWeight.w600,
  );

  double _textWidth(BuildContext context, Text text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text.data,
        style: DefaultTextStyle.of(context).style.merge(text.style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  Widget _compactFrame(
    BuildContext context, {
    required Widget title,
    required Widget amount,
    required Widget meta,
    required Widget direction,
    required Widget tableCategory,
    required Widget tableDate,
    Text? directionText,
    Widget? memo,
    VoidCallback? details,
  }) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LeeeoSpace.md,
        vertical: LeeeoSpace.sm,
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          const gap = LeeeoSpace.sm;
          Widget totalsBelow() => Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: gap,
            children: [amount, direction],
          );
          if (personTimeline) {
            final categoryWidth = _textWidth(context, title as Text);
            final dateWidth = _textWidth(context, tableDate as Text);
            final limit =
                bounds.maxWidth - gap - math.max(categoryWidth, dateWidth);
            final sideBySide =
                limit >= _textWidth(context, directionText!) &&
                (amount as AmountText).fitsWidth(context, limit);
            final identity = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                LayoutBuilder(
                  builder: (context, identityBounds) {
                    if (memo == null ||
                        identityBounds.maxWidth <= dateWidth + gap) {
                      return tableDate;
                    }
                    return Row(
                      children: [
                        SizedBox(width: dateWidth, child: tableDate),
                        const SizedBox(width: gap),
                        Expanded(child: memo),
                      ],
                    );
                  },
                ),
              ],
            );
            if (!sideBySide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [identity, totalsBelow()],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: identity),
                const SizedBox(width: gap),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: limit),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [amount, direction],
                  ),
                ),
              ],
            );
          }
          const table = LedgerColumns.records;
          final widths = table.widths(context, bounds.maxWidth);
          if (widths != null) {
            final tableTitle = title is Text
                ? Text(
                    title.data!,
                    style: title.style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : title;
            return Center(
              child: table.row(widths, [
                tableTitle,
                tableCategory,
                tableDate,
                direction,
                amount,
              ]),
            );
          }
          final amountWidth = (bounds.maxWidth - LeeeoSpace.touch - gap).clamp(
            0.0,
            double.infinity,
          );
          final narrowTitle = title is Text
              ? Text(
                  title.data!,
                  style: title.style,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                )
              : title;
          final largeText =
              MediaQuery.textScalerOf(context).scale(LeeeoType.body) >
              LeeeoType.body;
          if (largeText ||
              (amount is AmountText &&
                  !amount.fitsWidth(context, amountWidth))) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [narrowTitle, meta, totalsBelow()],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: narrowTitle),
                  const SizedBox(width: gap),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: amountWidth),
                    child: amount,
                  ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: LeeeoSpace.sm,
                children: [meta, direction],
              ),
            ],
          );
        },
      ),
    );
    return LedgerGroupRow(
      first: firstInGroup,
      last: lastInGroup,
      onTap: details,
      decorative: _record == null,
      child: content,
    );
  }
}
