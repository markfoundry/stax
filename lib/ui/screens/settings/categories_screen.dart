import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/enums.dart';
import 'package:stax/data/local/models/query_results.dart';

import '../../../state/database_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/pressable_scale.dart';

/// Categories screen, reached from Settings: browse, create, edit and
/// delete categories. Deleting one that's still in use doesn't orphan
/// anything - [CategoryRepository.deleteCategoryReassigningTo] moves its
/// transactions/budgets/recurring rules to "Other" first (see
/// [CategoryFormSheet._delete]); "Other" itself can't be deleted, since it's
/// that fallback target.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final categoriesAsync = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      body: SafeArea(
        child: categoriesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Center(
            child: Text('Could not load categories', style: TextStyle(color: colors.crit)),
          ),
          data: (categories) {
            final visible = categories.where((c) => !c.archived).toList();
            final nextSortOrder = categories.isEmpty
                ? 0
                : categories.map((c) => c.sortOrder).reduce(math.max) + 1;

            return ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              children: [
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text('No categories yet', style: TextStyle(color: colors.ink3, fontWeight: FontWeight.w600)),
                    ),
                  )
                else
                  for (var i = 0; i < visible.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: colors.line2, indent: 16, endIndent: 16),
                    _CategoryRow(
                      category: visible[i],
                      onTap: () => _openCategorySheet(context, editing: visible[i]),
                    ),
                  ],
                const SizedBox(height: 12),
                _AddCategoryButton(
                  onTap: () => _openCategorySheet(context, nextSortOrder: nextSortOrder),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

void _openCategorySheet(
  BuildContext context, {
  Category? editing,
  int nextSortOrder = 0,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => CategoryFormSheet(editing: editing, nextSortOrder: nextSortOrder),
  );
}

class _CategoryRow extends StatelessWidget {
  final Category category;
  final VoidCallback onTap;

  const _CategoryRow({required this.category, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visual = categoryVisual(category, colors);
    return ListTile(
      key: ValueKey('category-row-${category.id}'),
      onTap: onTap,
      leading: CategoryIconBubble(icon: visual.icon, color: visual.color),
      title: Text(category.name, style: TextStyle(fontWeight: FontWeight.w700, color: colors.ink)),
      trailing: Text(
        _kindLabel(category.kind),
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.ink3),
      ),
    );
  }
}

class _AddCategoryButton extends StatelessWidget {
  final VoidCallback onTap;

  const _AddCategoryButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const ValueKey('category-add-btn'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.brand, width: 1.5),
            ),
            child: Center(
              child: Text(
                '+ Add category',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: colors.brand),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _kindLabel(CategoryKind kind) => switch (kind) {
  CategoryKind.expense => 'Expense',
  CategoryKind.income => 'Income',
  CategoryKind.both => 'Both',
};

/// Case-insensitive lookup for the reassignment fallback - matches how the
/// rest of the app already identifies "Other" (see
/// category_visuals.dart's name matching and home_screen.dart's
/// `_capCategoriesWithOther`). There's no dedicated schema flag for it: it's
/// just the seeded category literally named "Other," protected from
/// deletion below so it's always around to reassign to.
Category? _findOtherCategory(List<Category> categories) {
  for (final c in categories) {
    if (c.name.trim().toLowerCase() == 'other') return c;
  }
  return null;
}

/// Create (name/color/icon/kind) or edit an existing category, backed
/// directly by [CategoryRepository]. Delete goes through
/// [CategoryRepository.deleteCategoryReassigningTo] rather than the bare
/// `deleteCategory`, so transactions/budgets/recurring rules still pointing
/// at this category move to "Other" instead of blocking the delete (FK
/// restrict) or getting silently cascaded away.
class CategoryFormSheet extends ConsumerStatefulWidget {
  final Category? editing;

  /// Only used when creating - the new category's `sortOrder`.
  final int nextSortOrder;

  const CategoryFormSheet({super.key, required this.editing, this.nextSortOrder = 0});

  @override
  ConsumerState<CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends ConsumerState<CategoryFormSheet> {
  late final TextEditingController _nameController;
  late String _iconKey;
  late CategoryKind _kind;
  late Color _color;
  bool _colorInitialized = false;
  bool _saving = false;

  bool get _isEditing => widget.editing != null;

  /// Whether the row being edited is the fallback target itself - checked
  /// against the category as it was *loaded*, not whatever's currently
  /// typed in the name field, since renaming a not-yet-saved draft shouldn't
  /// un-protect the real "Other" row underneath it.
  bool get _isOther =>
      _isEditing && widget.editing!.name.trim().toLowerCase() == 'other';

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _nameController = TextEditingController(text: editing?.name ?? '');
    _iconKey = editing?.icon ?? 'category';
    _kind = editing?.kind ?? CategoryKind.expense;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Deferred from initState: resolving the pre-fill color for an existing
    // category goes through categoryVisual (so a curated category like
    // "Entertainment" starts on the swatch it actually renders with
    // everywhere else), which needs `context.colors` - not safely available
    // until dependencies are attached.
    if (_colorInitialized) return;
    _colorInitialized = true;
    final editing = widget.editing;
    final colors = context.colors;
    _color = editing != null
        ? categoryVisual(editing, colors).color
        : colors.categories.swatches.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showMessage('Enter a category name');
      return;
    }

    setState(() => _saving = true);
    try {
      final repo = ref.read(categoryRepositoryProvider);
      if (_isEditing) {
        await repo.updateCategory(
          widget.editing!.id,
          CategoriesCompanion(
            name: Value(name),
            color: Value(colorToHex(_color)),
            icon: Value(_iconKey),
            kind: Value(_kind),
          ),
        );
      } else {
        await repo.create(
          CategoriesCompanion.insert(
            name: name,
            color: colorToHex(_color),
            icon: _iconKey,
            kind: _kind,
            sortOrder: Value(widget.nextSortOrder),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null || _isOther) return;

    final repo = ref.read(categoryRepositoryProvider);
    final usage = await repo.usageOf(editing.id);
    final message = usage.isEmpty
        ? 'This category will be permanently removed. This cannot be undone.'
        : '${_usageSummary(usage)} will be moved to "Other" first. This '
              'category will then be permanently removed. This cannot be undone.';

    if (!mounted) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this category?',
      message: message,
    );
    if (!confirmed || !mounted) return;

    final categories = await repo.getAll();
    final other = _findOtherCategory(categories);
    if (other == null) {
      _showMessage('Could not find "Other" to reassign to - try again');
      return;
    }

    setState(() => _saving = true);
    try {
      await repo.deleteCategoryReassigningTo(editing.id, other.id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = _isEditing ? 'Edit category' : 'Add category';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: colors.ink)),
              const SizedBox(height: 18),
              Text('NAME', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('category-name-field'),
                controller: _nameController,
                autofocus: !_isEditing,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: colors.ink),
                decoration: const InputDecoration(hintText: 'e.g. Subscriptions'),
              ),
              const SizedBox(height: 16),
              Text('APPLIES TO', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              _KindSegmented(kind: _kind, onChanged: (k) => setState(() => _kind = k)),
              const SizedBox(height: 16),
              Text('COLOR', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 8),
              _ColorPicker(
                swatches: colors.categories.swatches,
                selected: _color,
                onSelected: (c) => setState(() => _color = c),
              ),
              const SizedBox(height: 16),
              Text('ICON', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 8),
              _IconPicker(
                selectedKey: _iconKey,
                swatchColor: _color,
                onSelected: (key) => setState(() => _iconKey = key),
              ),
              const SizedBox(height: 20),
              PressableScale(
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: colors.brand,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      key: const ValueKey('category-save-btn'),
                      onTap: _saving ? null : _save,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Center(
                          child: _saving
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.brandOn),
                                )
                              : Text(
                                  _isEditing ? 'Save changes' : 'Add category',
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: colors.brandOn),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                if (_isOther)
                  Center(
                    child: Text(
                      '"Other" can\'t be deleted - it\'s the fallback for removed categories.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.ink3),
                    ),
                  )
                else
                  Center(
                    child: GestureDetector(
                      key: const ValueKey('category-delete-link'),
                      onTap: _saving ? null : _delete,
                      child: Text(
                        'Delete category',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: colors.crit),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _sectionLabelStyle(StaxColors colors) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.4,
  color: colors.ink3,
);

/// Builds the delete-confirmation clause naming what's about to move to
/// "Other," e.g. "3 transactions and 1 budget" - only ever called with a
/// non-[CategoryUsage.isEmpty] usage, so there's always at least one part.
String _usageSummary(CategoryUsage usage) {
  final parts = [
    if (usage.transactionCount > 0) _countLabel(usage.transactionCount, 'transaction', 'transactions'),
    if (usage.budgetCount > 0) _countLabel(usage.budgetCount, 'budget', 'budgets'),
    if (usage.recurringRuleCount > 0)
      _countLabel(usage.recurringRuleCount, 'recurring entry', 'recurring entries'),
  ];
  if (parts.length == 1) return parts.single;
  if (parts.length == 2) return '${parts[0]} and ${parts[1]}';
  return '${parts.sublist(0, parts.length - 1).join(', ')}, and ${parts.last}';
}

String _countLabel(int count, String singular, String plural) =>
    '$count ${count == 1 ? singular : plural}';

/// Three-way Expense/Income/Both toggle for a category's [CategoryKind] -
/// same visual language as add_screen.dart's Spend/Income `_TypeToggle` and
/// analytics_screen.dart's `_KindToggle`, just with a third segment.
class _KindSegmented extends StatelessWidget {
  final CategoryKind kind;
  final ValueChanged<CategoryKind> onChanged;

  const _KindSegmented({required this.kind, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget segment(CategoryKind value, String label) {
      final selected = kind == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.brand : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? colors.brandOn : colors.ink2,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: colors.card2, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          segment(CategoryKind.expense, 'Expense'),
          segment(CategoryKind.income, 'Income'),
          segment(CategoryKind.both, 'Both'),
        ],
      ),
    );
  }
}

/// Swatch grid for [CategoryPalette.swatches] - "the app palette" the
/// colour picker offers. The selected swatch gets a ring border plus a
/// checkmark in whichever of black/white reads better on it.
class _ColorPicker extends StatelessWidget {
  final List<Color> swatches;
  final Color selected;
  final ValueChanged<Color> onSelected;

  const _ColorPicker({required this.swatches, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final swatch in swatches)
          GestureDetector(
            onTap: () => onSelected(swatch),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: swatch,
                shape: BoxShape.circle,
                border: _sameColor(swatch, selected) ? Border.all(color: colors.ink, width: 2.5) : null,
              ),
              child: _sameColor(swatch, selected)
                  ? Icon(
                      Icons.check,
                      size: 18,
                      color: swatch.computeLuminance() > 0.5 ? Colors.black : Colors.white,
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

bool _sameColor(Color a, Color b) => a.toARGB32() == b.toARGB32();

/// Icon grid for [curatedCategoryIcons]. The selected icon is shown tinted
/// in the currently-picked color, on a matching tinted circle - the same
/// "colored glyph on a tint circle" motif [CategoryIconBubble] uses
/// elsewhere, so the picker previews exactly what the category will look
/// like once saved.
class _IconPicker extends StatelessWidget {
  final String selectedKey;
  final Color swatchColor;
  final ValueChanged<String> onSelected;

  const _IconPicker({
    required this.selectedKey,
    required this.swatchColor,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final entry in curatedCategoryIcons.entries)
          GestureDetector(
            onTap: () => onSelected(entry.key),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: entry.key == selectedKey ? tintOnCard(swatchColor, colors.card) : colors.card2,
                shape: BoxShape.circle,
                border: entry.key == selectedKey ? Border.all(color: swatchColor, width: 1.5) : null,
              ),
              child: Icon(
                entry.value,
                size: 19,
                color: entry.key == selectedKey ? swatchColor : colors.ink2,
              ),
            ),
          ),
      ],
    );
  }
}
