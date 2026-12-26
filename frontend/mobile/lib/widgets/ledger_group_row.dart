import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

import 'app_shell.dart';

/// Clips just the outside corners; each row can still be built independently.
class LedgerGroupRow extends StatelessWidget {
  final bool first;
  final bool last;
  final VoidCallback? onTap;
  final Widget child;
  final bool decorative;

  const LedgerGroupRow({
    super.key,
    required this.first,
    required this.last,
    required this.child,
    this.onTap,
    this.decorative = false,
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
              ? ExcludeSemantics(excluding: decorative, child: child)
              : Semantics(
                  button: true,
                  child: AppFrame.isWide(context)
                      ? _DesktopRowAction(onTap: onTap!, child: child)
                      : InkWell(onTap: onTap, child: child),
                ),
        ),
      ),
    );
  }
}

class _DesktopRowAction extends StatefulWidget {
  const _DesktopRowAction({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_DesktopRowAction> createState() => _DesktopRowActionState();
}

class _DesktopRowActionState extends State<_DesktopRowAction> {
  var _focused = false;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: widget.onTap,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: DecoratedBox(
      decoration: _focused
          ? BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              ),
            )
          : const BoxDecoration(),
      position: DecorationPosition.foreground,
      child: widget.child,
    ),
  );
}
