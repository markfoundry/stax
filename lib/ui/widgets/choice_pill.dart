import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'pressable_scale.dart';

/// A rounded chip you tap to choose something: category, date, suggested
/// payee. The chosen one wears the brand colours. At least 48dp each way, a
/// press-scale, a selection tick when it is newly chosen, and a screen-reader
/// label and selected state.
class ChoicePill extends StatelessWidget {
  final bool selected;

  /// What a screen reader says (the visible text may be shorter).
  final String semanticLabel;
  final VoidCallback onTap;

  /// Room around [child]; the default suits a plain label.
  final EdgeInsetsGeometry padding;
  final Widget child;

  const ChoicePill({
    super.key,
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
      label: semanticLabel,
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
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
