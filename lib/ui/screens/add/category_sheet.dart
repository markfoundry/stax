import 'package:flutter/material.dart';
import 'package:stax/data/local/app_database.dart';

import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/pressable_scale.dart';

/// Every category of one kind as a grid in a bottom sheet, the one place to
/// pick from all of them. Pops the chosen category's id, or null when it is
/// dismissed. It sits on a scrim, so nothing behind it reads as live.
Future<int?> showCategorySheet(
  BuildContext context, {
  required List<Category> categories,
  required int? selectedId,
}) => showModalBottomSheet<int>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheetContext) =>
      _CategorySheet(categories: categories, selectedId: selectedId),
);

class _CategorySheet extends StatelessWidget {
  final List<Category> categories;
  final int? selectedId;

  const _CategorySheet({required this.categories, required this.selectedId});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      // A long label wraps to two lines; very large system text must not
      // outgrow the tile.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Category',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.ink,
                  ),
                ),
              ),
            ),
            Flexible(
              child: GridView.builder(
                key: const ValueKey('add-category-sheet-grid'),
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisExtent: 98,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: categories.length,
                itemBuilder: (context, i) => _CategoryTile(
                  category: categories[i],
                  selected: categories[i].id == selectedId,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One category: its tinted icon bubble over its name, with a tick on the
/// bubble and a brand-soft fill when it is the chosen one.
class _CategoryTile extends StatelessWidget {
  final Category category;
  final bool selected;

  const _CategoryTile({required this.category, required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = categoryVisual(category, colors);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.control + 2),
    );
    void pick() {
      Haptics.selection();
      Navigator.of(context).pop(category.id);
    }

    return Semantics(
      button: true,
      selected: selected,
      label: 'Category, ${category.name}',
      onTap: pick,
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: selected ? colors.brandSoft : Colors.transparent,
          shape: shape,
          child: InkWell(
            key: ValueKey('add-category-sheet-item-${category.id}'),
            customBorder: shape,
            onTap: pick,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CategoryIconBubble(
                        icon: visual.icon,
                        color: visual.color,
                        size: 46,
                      ),
                      if (selected)
                        Positioned(
                          right: -3,
                          bottom: -3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.brand,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.brandSoft,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              Icons.check,
                              size: 13,
                              color: colors.brandOn,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Flexible(
                    child: Text(
                      category.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: AppType.caption.copyWith(
                        color: selected ? colors.brand : colors.ink,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
