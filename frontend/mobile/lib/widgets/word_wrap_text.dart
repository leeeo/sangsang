import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

/// Keeps each word together where possible and announces the text once.
class WordWrapText extends StatelessWidget {
  const WordWrapText(
    this.text, {
    super.key,
    this.style,
    this.leadingPhrase,
    this.spacing = LeeeoSpace.xs,
    this.header = false,
  });

  final String text;
  final TextStyle? style;
  final String? leadingPhrase;
  final double spacing;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final leading = leadingPhrase;
    final label = leading == null ? text : '$leading $text';
    final defaults = DefaultTextStyle.of(context);
    final media = MediaQuery.maybeOf(context);
    var effectiveStyle = style == null || style!.inherit
        ? defaults.style.merge(style)
        : style!;
    if (media?.boldText ?? false) {
      effectiveStyle = effectiveStyle.merge(
        const TextStyle(fontWeight: FontWeight.bold),
      );
    }
    const baseline = TextBaseline.alphabetic;
    final painter = TextPainter(
      text: TextSpan(text: label, style: effectiveStyle),
      textDirection: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
      textScaler: media?.textScaler ?? TextScaler.noScaling,
      textHeightBehavior:
          defaults.textHeightBehavior ??
          DefaultTextHeightBehavior.maybeOf(context),
    )..layout();
    // Individual words may use different fallback fonts. Measure them as one
    // line to get a common ascent without changing the wrap opportunities.
    final ascent = painter.computeDistanceToActualBaseline(baseline);
    painter.dispose();

    Widget word(String value) => Baseline(
      baseline: ascent,
      baselineType: baseline,
      child: Text(value, style: style),
    );

    return Semantics(
      label: label,
      header: header,
      excludeSemantics: true,
      child: Wrap(
        spacing: spacing,
        children: [
          if (leading != null) word(leading),
          for (final value in text.split(' ')) word(value),
        ],
      ),
    );
  }
}
