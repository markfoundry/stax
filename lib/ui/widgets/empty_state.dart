import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A subtle, on-brand "nothing here" placeholder: a muted icon on a soft
/// circle, a title, and an optional supporting line. Used wherever a screen
/// would otherwise show a blank list or all-zero figures (Home's recent
/// activity, Transactions, Analytics, ...) instead of a real empty state.
/// Mirrors the icon-circle + title + subtitle look Budgets and Recurring
/// entries already use for their own empty cards.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final double iconSize;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconSize = 44,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: iconSize,
          height: iconSize,
          decoration: BoxDecoration(
            color: colors.card2,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: iconSize * 0.45, color: colors.ink3),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: colors.ink,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: colors.ink3,
            ),
          ),
        ],
      ],
    );
  }
}
