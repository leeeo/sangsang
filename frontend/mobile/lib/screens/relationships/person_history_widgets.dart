import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import '../../core/app_theme.dart';
import '../../models/person_history.dart';
import '../../widgets/amount_text.dart';
import '../../widgets/ledger_group_row.dart';

String? personRelationLabel(String? value) =>
    const {
      'family': '가족',
      'friend': '친구',
      'colleague': '직장동료',
      'coworker': '직장동료',
      'acquaintance': '지인',
      'other': '기타',
    }[value] ??
    value;

class CompactPersonRow extends StatelessWidget {
  final PersonHistory person;
  final VoidCallback onOpen;
  final bool firstInGroup;
  final bool lastInGroup;

  const CompactPersonRow({
    super.key,
    required this.person,
    required this.onOpen,
    required this.firstInGroup,
    required this.lastInGroup,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final date = person.lastExchange;
    final relation =
        personRelationLabel(person.relationship?.relationshipType) ??
        (person.relationship == null ? '기록에만 있는 이름' : '');
    final number = person.sameNameNumber;

    Widget total(bool sent) {
      final amount = sent ? person.sent : person.received;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          ExcludeSemantics(child: Text(sent ? '보낸' : '받은', style: secondary)),
          const SizedBox(width: LeeeoSpace.xs),
          Expanded(
            child: AmountText(
              amount: amount,
              isExpense: sent,
              fontSize: LeeeoType.small,
              fontWeight: amount == 0 ? FontWeight.w400 : FontWeight.w600,
              quiet: amount == 0,
            ),
          ),
        ],
      );
    }

    final name = Text(
      person.displayName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: LeeeoType.body,
        fontWeight: FontWeight.w600,
      ),
    );
    final dateLabel = date == null
        ? '기록 없음'
        : DateFormat('yyyy.MM.dd').format(date);
    final recent = Semantics(
      label: date == null ? '최근 기록 없음' : '최근 기록 $dateLabel',
      excludeSemantics: true,
      child: Text(dateLabel, style: secondary),
    );
    final chevron = Icon(
      Icons.chevron_right,
      color: colors.onSurfaceVariant,
      size: LeeeoSpace.lg,
    );

    return LedgerGroupRow(
      first: firstInGroup,
      last: lastInGroup,
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LeeeoSpace.md,
          vertical: LeeeoSpace.sm,
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            const minimumColumnWidth = 12 * LeeeoSpace.md;
            final scale =
                MediaQuery.textScalerOf(context).scale(LeeeoType.small) /
                LeeeoType.small;
            final stack =
                bounds.maxWidth <
                2 * minimumColumnWidth * scale + LeeeoSpace.md;
            final relationText = Text(
              relation,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: secondary,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stack) ...[
                  Row(
                    children: [
                      Expanded(child: name),
                      chevron,
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: relationText),
                      const SizedBox(width: LeeeoSpace.sm),
                      recent,
                    ],
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(child: name),
                      if (relation.isNotEmpty) ...[
                        const SizedBox(width: LeeeoSpace.sm),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: bounds.maxWidth / 4,
                          ),
                          child: relationText,
                        ),
                      ],
                      const SizedBox(width: LeeeoSpace.sm),
                      recent,
                      const SizedBox(width: LeeeoSpace.xs),
                      chevron,
                    ],
                  ),
                if (stack) ...[
                  total(true),
                  total(false),
                ] else
                  Row(
                    children: [
                      Expanded(child: total(true)),
                      const SizedBox(width: LeeeoSpace.md),
                      Expanded(child: total(false)),
                    ],
                  ),
                if (number != null) Text('같은 이름의 사람 $number', style: secondary),
              ],
            );
          },
        ),
      ),
    );
  }
}

class PersonIdentity extends StatelessWidget {
  final PersonHistory person;

  const PersonIdentity(this.person, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = personRelationLabel(person.relationship?.relationshipType);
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
      PersonExchangeHint.balanced => '같은 금액을 주고받았어요',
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
