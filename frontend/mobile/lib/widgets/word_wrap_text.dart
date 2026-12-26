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
    return Semantics(
      label: leading == null ? text : '$leading $text',
      header: header,
      excludeSemantics: true,
      child: Wrap(
        spacing: spacing,
        children: [
          if (leading != null) Text(leading, style: style),
          for (final word in text.split(' ')) Text(word, style: style),
        ],
      ),
    );
  }
}
