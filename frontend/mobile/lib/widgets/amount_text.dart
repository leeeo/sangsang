import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/app_theme.dart';

class AmountText extends StatelessWidget {
  final double amount;
  final bool isExpense;
  final double fontSize;
  final FontWeight fontWeight;
  final bool quiet;

  const AmountText({
    super.key,
    required this.amount,
    required this.isExpense,
    this.fontSize = 16,
    this.fontWeight = FontWeight.w600,
    this.quiet = false,
  });

  TextStyle get _typography => TextStyle(
    fontSize: fontSize,
    fontWeight: fontWeight,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  bool fitsWidth(BuildContext context, double width) {
    final painter = TextPainter(
      text: TextSpan(
        text: formatKRW(amount),
        style: DefaultTextStyle.of(context).style.merge(_typography),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final fits = painter.width <= width;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final formatted = NumberFormat('#,###', 'ko_KR').format(amount);
    final color = quiet
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : isExpense
        ? AppColors.sentOf(context)
        : AppColors.receivedOf(context);
    return Semantics(
      label: '${isExpense ? '보낸 마음' : '받은 마음'} $formatted원',
      excludeSemantics: true,
      child: Text(
        '$formatted원',
        textAlign: TextAlign.end,
        style: _typography.copyWith(color: color),
      ),
    );
  }
}

String formatKRW(double amount) =>
    '${NumberFormat('#,###', 'ko_KR').format(amount)}원';
