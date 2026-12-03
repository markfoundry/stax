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
import '../../widgets/choice_pill.dart';
import '../../widgets/pressable_scale.dart';
import 'category_sheet.dart';

/// The Add screen's one category control: a single row of chips with the
/// chosen category first and highlighted, then the categories used most in
/// the last 30 days, and a pinned "All" chip that opens every category of
/// this kind in a bottom sheet. It only offers; the caller decides what is
/// selected.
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
            child: _ChipScroller(
              // A new choice scrolls the row back to the start, where the
              // chosen chip now leads, so the choice is never off-screen.
              selectedId: selected?.id,
              chips: [
                for (final chip in chips)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.7,
                    ),
                    child: chip,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          _AllChip(
            categories: categories,
            selectedId: selected?.id,
            onSelect: onSelect,
          ),
        ],
      ),
    );
  }
}

/// The chips in a sideways scroll that fades out at whichever edge has more
/// to scroll to, so a chip is never cut off mid-word by a hard edge.
class _ChipScroller extends StatefulWidget {
  final int? selectedId;
  final List<Widget> chips;

  const _ChipScroller({required this.selectedId, required this.chips});

  @override
  State<_ChipScroller> createState() => _ChipScrollerState();
}

class _ChipScrollerState extends State<_ChipScroller> {
  static const _fadeWidth = 24.0;

  final _controller = ScrollController();
  bool _fadeLeft = false;
  bool _fadeRight = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncFades);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_ChipScroller oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId && _controller.hasClients) {
      _controller.animateTo(
        0,
        duration: Motion.of(context, Motion.short),
        curve: Curves.easeOut,
      );
    }
  }

  void _syncFades() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final left = position.pixels > 1;
    final right = position.pixels < position.maxScrollExtent - 1;
    if (left != _fadeLeft || right != _fadeRight) {
      setState(() {
        _fadeLeft = left;
        _fadeRight = right;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      // The chips arriving (the frequent ones load a moment later) change
      // how far there is to scroll without a scroll happening.
      onNotification: (_) {
        _syncFades();
        return false;
      },
      // Always a ShaderMask, even with nothing to fade: wrapping the scroll
      // view only some of the time would rebuild it and lose its position.
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          final fade = (_fadeWidth / rect.width).clamp(0.0, 0.5);
          return LinearGradient(
            colors: [
              _fadeLeft ? Colors.transparent : Colors.black,
              Colors.black,
              Colors.black,
              _fadeRight ? Colors.transparent : Colors.black,
            ],
            stops: [0, fade, 1 - fade, 1],
          ).createShader(rect);
        },
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final chip in widget.chips) ...[
                chip,
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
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

    return ChoicePill(
      selected: selected,
      semanticLabel: frequent
          ? 'Frequent category, ${category.name}'
          : 'Category, ${category.name}',
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(8, 4, 14, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CategoryIconBubble(icon: visual.icon, color: visual.color, size: 30),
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
    );
  }
}

/// The trailing "All" chip: opens [showCategorySheet] with every category for
/// the current type, for when the right one is not among the chips.
class _AllChip extends StatelessWidget {
  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int> onSelect;

  const _AllChip({
    required this.categories,
    required this.selectedId,
    required this.onSelect,
  });

  Future<void> _open(BuildContext context) async {
    Haptics.light();
    final id = await showCategorySheet(
      context,
      categories: categories,
      selectedId: selectedId,
    );
    if (id != null) onSelect(id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = StadiumBorder(side: BorderSide(color: colors.line));
    return Semantics(
      button: true,
      label: 'All categories',
      onTap: () => _open(context),
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: Colors.transparent,
          shape: shape,
          child: InkWell(
            key: const ValueKey('add-category-more-chip'),
            customBorder: shape,
            onTap: () => _open(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.apps_rounded, size: 18, color: colors.ink3),
                    const SizedBox(width: 6),
                    Text(
                      'All',
                      style: AppType.secondary.copyWith(
                        color: colors.ink2,
                        fontWeight: FontWeight.w700,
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
  }
}
