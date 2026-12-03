import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/analytics.dart';
import '../screens/transactions/transaction_list_screen.dart';
import 'amount_text.dart';
import 'delayed_spinner.dart';

class MonthTotals extends StatelessWidget {
  final AnalyticsSummary? summary;
  final VoidCallback onReturn;

  /// 주면 실제 장부 목록으로 이동하는 대신 이것을 부른다(연습용 장부).
  final void Function(bool sent)? onOpen;

  const MonthTotals({
    super.key,
    required this.summary,
    required this.onReturn,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      Widget card(bool sent) {
        final value = summary;
        final people = sent ? value?.sentPeople : value?.receivedPeople;
        final label = sent ? '보낸 마음' : '받은 마음';
        final color = sent
            ? AppColors.sentOf(context)
            : AppColors.receivedOf(context);
        final count = sent ? value?.expenseCount : value?.incomeCount;
        final theme = Theme.of(context);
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
          padding: const EdgeInsets.all(16),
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
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(color: color),
                    ),
                  ),
                  if (open != null) const Icon(Icons.chevron_right, size: 16),
                ],
              ),
              const SizedBox(height: 8),
              if (value == null)
                const Row(
                  children: [Text('—'), SizedBox(width: 12), DelayedSpinner()],
                )
              else
                Text(
                  formatKRW(sent ? value.expense : value.income),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              Text(switch (count) {
                null => '불러오는 중',
                0 => '아직 기록이 없어요.',
                _ => '$count건의 마음',
              }, style: caption),
              if (people != null && count != 0) ...[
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
      return bounds.maxWidth < (populated ? 500 : 340) * scale
          ? Column(children: [received, const SizedBox(height: 12), sent])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: received),
                const SizedBox(width: 12),
                Expanded(child: sent),
              ],
            );
    },
  );
}
