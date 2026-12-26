import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

/// Clips just the outside corners; each row can still be built independently.
class LedgerGroupRow extends StatelessWidget {
  final bool first;
  final bool last;
  final VoidCallback? onTap;
  final Widget child;

  const LedgerGroupRow({
    super.key,
    required this.first,
    required this.last,
    required this.child,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const radius = Radius.circular(LeeeoRadius.medium);
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.vertical(
        top: first ? radius : Radius.zero,
        bottom: last ? radius : Radius.zero,
      ),
      clipBehavior: first || last ? Clip.antiAlias : Clip.none,
      child: Ink(
        decoration: last
            ? null
            : BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: LeeeoSpace.touch),
          child: onTap == null
              ? ExcludeSemantics(child: child)
              : Semantics(
                  button: true,
                  child: InkWell(onTap: onTap, child: child),
                ),
        ),
      ),
    );
  }
}
