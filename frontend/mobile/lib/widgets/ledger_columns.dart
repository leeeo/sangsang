import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

import 'amount_text.dart';
import 'app_shell.dart';

/// One set of widths for the heading and every lazy row. The name takes
/// the remaining space; amount columns reserve room for twelve digits.
enum LedgerColumns {
  records(['이름', '분류', '날짜', '방향', '금액'], 4),
  people(['이름', '관계', '최근 날짜', '보낸', '받은'], 3);

  const LedgerColumns(this.labels, this.firstAmount);

  final List<String> labels;
  final int firstAmount;
  static const inset = LeeeoSpace.md;

  List<double>? widths(BuildContext context, double available) {
    if (!AppFrame.isWide(context)) return null;
    final scale =
        MediaQuery.textScalerOf(context).scale(LeeeoType.small) /
        LeeeoType.small;
    final size = this == records ? LeeeoType.body : LeeeoType.small;
    final typography = DefaultTextStyle.of(context).style.copyWith(
      fontSize: size,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final painter = TextPainter(
      text: TextSpan(text: formatKRW(888888888888), style: typography),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    final money = math.max(painter.width.ceilToDouble(), 152 * scale);
    painter.dispose();
    final columns = [
      if (this == records) ...[
        144 * scale,
        108 * scale,
        96 * scale,
        money,
      ] else ...[
        104 * scale,
        108 * scale,
        money,
        money,
      ],
    ];
    final fixed = columns.fold<double>(0, (sum, column) => sum + column);
    // Keep at least eight name-size ems for identity after reserving amounts.
    // The same check drives the header and all rows.
    final nameSize = MediaQuery.textScalerOf(context).scale(LeeeoType.body);
    final nameWidth = nameSize <= LeeeoType.body
        ? LeeeoSpace.touch
        : 8 * nameSize;
    return available - fixed - inset * columns.length >= nameWidth
        ? columns
        : null;
  }

  Widget row(List<double> widths, List<Widget> cells) => Row(
    children: [
      Expanded(child: cells.first),
      for (final (index, width) in widths.indexed) ...[
        const SizedBox(width: inset),
        SizedBox(width: width, child: cells[index + 1]),
      ],
    ],
  );

  Widget heading() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: inset),
    child: LayoutBuilder(
      builder: (context, bounds) {
        final sizes = widths(context, bounds.maxWidth);
        if (sizes == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.only(bottom: LeeeoSpace.sm),
          child: Semantics(
            header: true,
            child: row(sizes, [
              for (final (index, label) in labels.indexed)
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: index >= firstAmount ? TextAlign.end : null,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ]),
          ),
        );
      },
    ),
  );
}
