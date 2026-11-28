import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';

import '../../../state/frequent_category_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/pressable_scale.dart';

/// "Frequent" row under the category field: up to three categories the user
/// logged most in the last 30 days, one tap to pick. Renders nothing without
/// history. It only offers; the caller decides what is selected.
class FrequentCategoryChips extends ConsumerWidget {
  final TransactionType type;

  /// The category the form will save with, so a chip and the dropdown can
  /// never disagree.
  final int? selectedId;
  final ValueChanged<int> onSelect;

  const FrequentCategoryChips({
    super.key,
    required this.type,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(frequentCategoriesProvider(type)).value;
    if (categories == null || categories.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              'Frequent',
              style: AppType.caption.copyWith(color: colors.ink3),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final category in categories)
                  _FrequentChip(
                    key: ValueKey('add-frequent-chip-${category.id}'),
                    category: category,
                    selected: category.id == selectedId,
                    maxWidth: constraints.maxWidth,
                    onTap: () {
                      Haptics.selection();
                      onSelect(category.id);
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FrequentChip extends StatelessWidget {
  final Category category;
  final bool selected;
  final double maxWidth;
  final VoidCallback onTap;

  const _FrequentChip({
    super.key,
    required this.category,
    required this.selected,
    required this.maxWidth,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = categoryVisual(category, colors);
    final shape = StadiumBorder(
      side: BorderSide(
        color: selected ? colors.brand : colors.line,
        width: selected ? 1.5 : 1,
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: 'Frequent category, ${category.name}',
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: selected ? colors.brandSoft : colors.card,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: 48,
                minWidth: 48,
                maxWidth: maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 14, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CategoryIconBubble(
                      icon: visual.icon,
                      color: visual.color,
                      size: 30,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.secondary.copyWith(
                          color: selected ? colors.brand : colors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.check, size: 16, color: colors.brand),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
