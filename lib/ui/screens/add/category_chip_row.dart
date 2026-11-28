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

/// The Add screen's one category control: a single row of chips with the
/// chosen category first and highlighted, then the categories used most in
/// the last 30 days, and a pinned "More" chip that opens every category of
/// this kind in a menu. It only offers; the caller decides what is selected.
class CategoryChipRow extends ConsumerWidget {
  final TransactionType type;

  /// Every category usable for [type], in menu order.
  final List<Category> categories;

  /// The category the form will save with, so the row and the menu can never
  /// disagree. Null only when [categories] is empty.
  final Category? selected;

  /// Whether to add the frequent chips. Off while editing an existing entry,
  /// where the row is just the current category and More.
  final bool offerFrequent;
  final ValueChanged<int> onSelect;

  const CategoryChipRow({
    super.key,
    required this.type,
    required this.categories,
    required this.selected,
    required this.offerFrequent,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final frequent = offerFrequent
        ? ref.watch(frequentCategoriesProvider(type)).value ??
              const <Category>[]
        : const <Category>[];
    final selected = this.selected;
    final selectedIsFrequent =
        selected != null && frequent.any((c) => c.id == selected.id);

    // The chosen category leads, once: either lifted out of the frequent
    // list or, when it is not a frequent one, ahead of it.
    final chips = <Widget>[
      if (selected != null)
        _CategoryChip(
          key: ValueKey(
            selectedIsFrequent
                ? 'add-frequent-chip-${selected.id}'
                : 'add-selected-chip-${selected.id}',
          ),
          category: selected,
          selected: true,
          frequent: selectedIsFrequent,
          onTap: () => onSelect(selected.id),
        ),
      for (final category in frequent)
        if (category.id != selected?.id)
          _CategoryChip(
            key: ValueKey('add-frequent-chip-${category.id}'),
            category: category,
            selected: false,
            frequent: true,
            onTap: () => onSelect(category.id),
          ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final chip in chips) ...[
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.7,
                      ),
                      child: chip,
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          _MoreChip(
            categories: categories,
            selectedId: selected?.id,
            menuWidth: constraints.maxWidth,
            onSelect: onSelect,
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  final Category category;
  final bool selected;

  /// Whether this is one of the frequent categories, which is what a screen
  /// reader is told; the chosen one reads as plain "Category" otherwise.
  final bool frequent;
  final VoidCallback onTap;

  const _CategoryChip({
    super.key,
    required this.category,
    required this.selected,
    required this.frequent,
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
    void press() {
      if (!selected) Haptics.selection();
      onTap();
    }

    return Semantics(
      button: true,
      selected: selected,
      label: frequent
          ? 'Frequent category, ${category.name}'
          : 'Category, ${category.name}',
      onTap: press,
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: selected ? colors.brandSoft : colors.card,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: press,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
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

/// The trailing "More" chip. It is the anchor of a floating [MenuAnchor]
/// listing every category for the current type, a native "form select" for
/// when the right one is not among the chips.
class _MoreChip extends StatelessWidget {
  final List<Category> categories;
  final int? selectedId;
  final double menuWidth;
  final ValueChanged<int> onSelect;

  const _MoreChip({
    required this.categories,
    required this.selectedId,
    required this.menuWidth,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const panelPadding = 6.0;

    return MenuAnchor(
      alignmentOffset: const Offset(0, 8),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(panelPadding)),
      ),
      menuChildren: [
        for (final category in categories)
          SizedBox(
            width: menuWidth - panelPadding * 2,
            child: _CategoryMenuItem(
              category: category,
              selected: category.id == selectedId,
              colors: colors,
              onSelect: () => onSelect(category.id),
            ),
          ),
      ],
      builder: (context, controller, _) {
        final isOpen = controller.isOpen;
        final shape = StadiumBorder(
          side: BorderSide(
            color: isOpen ? colors.brand : colors.line,
            width: isOpen ? 1.5 : 1,
          ),
        );
        void toggle() => isOpen ? controller.close() : controller.open();
        return Semantics(
          button: true,
          expanded: isOpen,
          label: 'More categories',
          onTap: toggle,
          excludeSemantics: true,
          child: PressableScale(
            child: Material(
              color: Colors.transparent,
              shape: shape,
              child: InkWell(
                key: const ValueKey('add-category-more-chip'),
                customBorder: shape,
                onTap: toggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'More',
                          style: AppType.secondary.copyWith(
                            color: isOpen ? colors.brand : colors.ink2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        AnimatedRotation(
                          turns: isOpen ? 0.5 : 0,
                          duration: Motion.of(context, Motion.short),
                          child: Icon(
                            Icons.keyboard_arrow_down,
                            size: 20,
                            color: isOpen ? colors.brand : colors.ink3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One row in the open category menu: tinted-circle icon + name, with a
/// checkmark and brand-soft highlight on whichever category is selected.
class _CategoryMenuItem extends StatelessWidget {
  final Category category;
  final bool selected;
  final StaxColors colors;
  final VoidCallback onSelect;

  const _CategoryMenuItem({
    required this.category,
    required this.selected,
    required this.colors,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final visual = categoryVisual(category, colors);
    return MenuItemButton(
      onPressed: onSelect,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(
          selected ? colors.brandSoft : Colors.transparent,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tintOnCard(visual.color, colors.card),
              shape: BoxShape.circle,
            ),
            child: Icon(visual.icon, size: 18, color: visual.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? colors.brand : colors.ink,
              ),
            ),
          ),
          if (selected) Icon(Icons.check, size: 18, color: colors.brand),
        ],
      ),
    );
  }
}
