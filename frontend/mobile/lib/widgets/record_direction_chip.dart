import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

class RecordDirectionChip extends StatelessWidget {
  final String type;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  const RecordDirectionChip({
    super.key,
    required this.type,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (type) {
      'expense' => ('보낸 마음', Icons.north_east),
      'income' => ('받은 마음', Icons.south_west),
      _ => ('전체', null),
    };
    return ChoiceChip(
      showCheckmark: false,
      avatar: icon == null ? null : Icon(icon, size: LeeeoSpace.lg),
      avatarBoxConstraints: const BoxConstraints.tightFor(
        width: LeeeoSpace.lg,
        height: LeeeoSpace.lg,
      ),
      padding: const EdgeInsets.symmetric(horizontal: LeeeoSpace.xs),
      labelPadding: const EdgeInsets.symmetric(horizontal: LeeeoSpace.xs),
      label: Text(label),
      labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
      selected: selected,
      onSelected: onSelected,
    );
  }
}
