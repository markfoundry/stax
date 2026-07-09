import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Placeholder for Analytics/Budgets/Settings - phase 2 builds these out.
/// Reachable from the bottom nav (Stats/Budget) and the Home app bar
/// (Settings gear).
class ComingSoonScreen extends StatelessWidget {
  final String title;
  final IconData icon;

  const ComingSoonScreen({super.key, required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colors.card2,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 28, color: colors.ink3),
              ),
              const SizedBox(height: 18),
              Text(
                'Coming soon',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$title lands in the next update.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colors.ink3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
