import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

import '../core/app_theme.dart';
import '../models/analytics.dart';
import '../screens/transactions/transaction_list_screen.dart';
import 'amount_text.dart';
import 'delayed_spinner.dart';

class MonthTotals extends StatelessWidget {
  final AnalyticsSummary? summary;
  final VoidCallback onReturn;
  final bool compact;
  final bool showPeople;

  /// 주면 실제 장부 목록으로 이동하는 대신 이것을 부른다(연습용 장부).
  final void Function(bool sent)? onOpen;

  const MonthTotals({
    super.key,
    required this.summary,
    required this.onReturn,
    this.onOpen,
    this.compact = false,
    bool? showPeople,
  }) : showPeople = showPeople ?? !compact;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final theme = Theme.of(context);
      final amountStyle = theme.textTheme.headlineSmall?.copyWith(
        fontSize: compact ? LeeeoType.headingSmall : null,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      final inset = compact ? LeeeoSpace.md : LeeeoSpace.lg;
      final gap = compact ? LeeeoSpace.sm : LeeeoSpace.md;
      Widget card(bool sent) {
        final value = summary;
        final people = sent ? value?.sentPeople : value?.receivedPeople;
        final label = sent ? '보낸 마음' : '받은 마음';
        final color = sent
            ? AppColors.sentOf(context)
            : AppColors.receivedOf(context);
        final count = sent ? value?.expenseCount : value?.incomeCount;
        final caption = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        final open = value == null
            ? null
            : onOpen != null
            ? () => onOpen!(sent)
            : () async {
                await Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TransactionListScreen(
                      month: DateTime(value.year, value.month),
                      initialType: sent ? 'expense' : 'income',
                    ),
                  ),
                );
                if (context.mounted) onReturn();
              };
        final content = Padding(
          padding: EdgeInsets.all(inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    sent ? Icons.call_made : Icons.call_received,
                    size: 16,
                    color: color,
                  ),
                  const SizedBox(width: LeeeoSpace.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(color: color),
                    ),
                  ),
                  if (open != null) const Icon(Icons.chevron_right, size: 16),
                ],
              ),
              SizedBox(height: compact ? LeeeoSpace.xs : LeeeoSpace.sm),
              if (value == null)
                const Row(
                  children: [Text('—'), SizedBox(width: 12), DelayedSpinner()],
                )
              else
                Text(
                  formatKRW(sent ? value.expense : value.income),
                  style: amountStyle,
                ),
              Text(switch (count) {
                null => '불러오는 중',
                0 => '아직 기록이 없어요.',
                _ => '$count건의 마음',
              }, style: caption),
              if (showPeople && people != null && count != 0) ...[
                const SizedBox(height: 8),
                for (final item in people.preview)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Tooltip(
                      message: item.name,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${item.name} · '),
                            TextSpan(
                              text: formatKRW(item.amount),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                if (people.others > 0)
                  Text('외 ${people.others}명', style: caption),
                if (people.unnamed > 0)
                  Text('이름 없는 기록 ${people.unnamed}건', style: caption),
              ],
            ],
          ),
        );
        return Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: open == null
              ? content
              : Semantics(
                  label: '$label 월별 기록 보기',
                  button: true,
                  child: InkWell(
                    key: ValueKey('month-total-${sent ? 'expense' : 'income'}'),
                    onTap: open,
                    child: content,
                  ),
                ),
        );
      }

      final received = card(false);
      final sent = card(true);
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final populated =
          (summary?.incomeCount ?? 0) + (summary?.expenseCount ?? 0) > 0;
      final cardTextWidth = (bounds.maxWidth - gap) / 2 - 2 * inset;
      double textWidth(String text, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      }

      final value = summary;
      final fits = compact
          ? ['받은 마음', '보낸 마음'].every(
                  (label) =>
                      textWidth(label, theme.textTheme.labelLarge) +
                          LeeeoSpace.lg +
                          LeeeoSpace.sm +
                          (value == null ? 0 : LeeeoSpace.lg) <=
                      cardTextWidth,
                ) &&
                (value == null ||
                    [value.income, value.expense].every(
                      (amount) =>
                          textWidth(formatKRW(amount), amountStyle) <=
                          cardTextWidth,
                    ))
          : bounds.maxWidth >= (populated ? 500 : 340) * scale;
      return !fits
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                received,
                SizedBox(height: gap),
                sent,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: received),
                SizedBox(width: gap),
                Expanded(child: sent),
              ],
            );
    },
  );
}
