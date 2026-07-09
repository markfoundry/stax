import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/enums.dart';

import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/category_visuals.dart';
import '../../widgets/category_icon_bubble.dart';

/// Read-only category browser, reached from Settings. Editing/archiving is
/// a future Manage Categories flow (see docs/DATA_MODEL.md section 8) -
/// this just lets you see what's there today.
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
            if (visible.isEmpty) {
              return Center(
                child: Text('No categories yet', style: TextStyle(color: colors.ink3, fontWeight: FontWeight.w600)),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              itemCount: visible.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: colors.line2, indent: 16, endIndent: 16),
              itemBuilder: (context, i) {
                final category = visible[i];
                final visual = categoryVisual(category, colors);
                return ListTile(
                  leading: CategoryIconBubble(icon: visual.icon, color: visual.color),
                  title: Text(category.name, style: TextStyle(fontWeight: FontWeight.w700, color: colors.ink)),
                  trailing: Text(
                    _kindLabel(category.kind),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.ink3),
                  ),
                );
              },
            );
          },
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
