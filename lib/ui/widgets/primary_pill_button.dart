import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pressable_scale.dart';

/// The full-width, pill-shaped brand CTA every add/edit sheet ends on - a
/// save/submit button that swaps its [label] for a small spinner while
/// [loading], and disables itself meanwhile. Same look
/// categories/budgets/recurring's own save buttons use; GoalFormSheet and
/// AddToSavingsSheet share this one instead of each defining their own copy.
class PrimaryPillButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onTap;

  const PrimaryPillButton({
    super.key,
    required this.label,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: SizedBox(
        width: double.infinity,
        child: Material(
          color: colors.brand,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            onTap: loading ? null : onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Center(
                child: loading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.brandOn,
                        ),
                      )
                    : Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.brandOn,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
