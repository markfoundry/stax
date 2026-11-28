import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stax/ui/theme/app_theme.dart';
import 'package:stax/ui/widgets/app_bottom_nav.dart';

void main() {
  testWidgets(
    'each tab is a labelled button; only the current one is selected',
    (tester) async {
      final handle = tester.ensureSemantics();
      var added = 0;
      AppTab? tapped;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            bottomNavigationBar: AppBottomNav(
              currentTab: AppTab.transactions,
              onTabSelected: (t) => tapped = t,
              onAddTap: () => added++,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      for (final (label, selected) in [
        ('Home', false),
        ('Activity', true),
        ('Insights', false),
        ('Budgets', false),
      ]) {
        final node = tester.getSemantics(find.bySemanticsLabel(label));
        // ignore: deprecated_member_use
        expect(node.hasFlag(SemanticsFlag.isButton), isTrue, reason: label);
        // ignore: deprecated_member_use
        expect(node.hasFlag(SemanticsFlag.isSelected), selected, reason: label);
      }

      await tester.tap(find.bySemanticsLabel('Budgets'));
      expect(tapped, AppTab.budget);
      await tester.tap(find.bySemanticsLabel('Add entry'));
      expect(added, 1);
      handle.dispose();
    },
  );
}
