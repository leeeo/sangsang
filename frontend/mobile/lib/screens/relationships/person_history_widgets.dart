import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../models/person_history.dart';
import '../../widgets/amount_text.dart';

class PersonIdentity extends StatelessWidget {
  final PersonHistory person;

  const PersonIdentity(this.person, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = person.relationship?.relationshipType;
    final label =
        const {
          'family': '가족',
          'friend': '친구',
          'colleague': '직장동료',
          'coworker': '직장동료',
          'acquaintance': '지인',
          'other': '기타',
        }[value] ??
        value;
    final number = person.sameNameNumber;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          child: const Icon(Icons.person_outline),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  person.displayName,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (label?.isNotEmpty ?? false)
                Text(label!, style: theme.textTheme.bodySmall),
              if (number != null)
                Text('같은 이름의 사람 $number', style: theme.textTheme.bodySmall),
              if (person.relationship == null)
                Text('기록에만 있는 이름', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class PersonTotals extends StatelessWidget {
  final PersonHistory person;

  const PersonTotals(this.person, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = person.lastExchange;
    final hint = switch (person.exchangeHint) {
      PersonExchangeHint.replyReference => '답례할 때 참고',
      PersonExchangeHint.balanced => '정산 완료',
      null => null,
    };
    final summary = person.records.isEmpty
        ? '아직 주고받은 금액이 없어요.'
        : person.balance == 0
        ? '보낸 마음과 받은 마음의 금액이 같아요.'
        : '${person.balance > 0 ? '보낸 마음' : '받은 마음'}이 '
              '${formatKRW(person.balance.abs())} 더 많아요.';
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              Text(
                '보낸 마음 ${formatKRW(person.sent)} · ${person.sentCount}건',
                style: TextStyle(color: AppColors.sentOf(context)),
              ),
              Text(
                '받은 마음 ${formatKRW(person.received)} · ${person.receivedCount}건',
                style: TextStyle(color: AppColors.receivedOf(context)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(summary, style: theme.textTheme.bodySmall),
          if (hint != null) ...[
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Text(
                  hint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            date == null
                ? '최근 기록 없음'
                : '최근 기록 ${DateFormat('yyyy.MM.dd').format(date)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (person.ambiguous) ...[
            const SizedBox(height: 8),
            const Text('같은 이름으로 저장된 사람이 여러 명이라 기록을 따로 모았어요.'),
          ],
        ],
      ),
    );
  }
}
