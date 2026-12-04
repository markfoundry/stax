import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'pressable_scale.dart';

/// A rounded chip you tap to choose something: category, date, suggested
/// payee. The chosen one wears the brand colours. At least 48dp each way to
/// tap (the pill itself may be shorter, see [height]), a press-scale, a
/// selection tick when it is newly chosen, and a screen-reader label and
/// selected state.
class ChoicePill extends StatelessWidget {
  final bool selected;

  /// What a screen reader says (the visible text may be shorter).
  final String semanticLabel;
  final VoidCallback onTap;

  /// Room around [child]; the default suits a plain label.
  final EdgeInsetsGeometry padding;
  final Widget child;

  /// Corner radius of the pill; null is a full stadium.
  final double? radius;

  /// Height of the visible pill. Under 48 the tap area is still 48dp tall:
  /// the pill sits centred in it and the bands above and below respond too.
  final double height;

  const ChoicePill({
    super.key,
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
    this.radius,
    this.height = kMinTapSize,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final side = BorderSide(
      color: selected ? colors.brand : colors.line,
      width: selected ? 1.5 : 1,
    );
    final ShapeBorder shape = radius == null
        ? StadiumBorder(side: side)
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius!),
            side: side,
          );
    void press() {
      if (!selected) Haptics.selection();
      onTap();
    }

    final pill = Material(
      color: selected ? colors.brandSoft : colors.card,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: press,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height, minWidth: 48),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      onTap: press,
      excludeSemantics: true,
      child: PressableScale(
        child: height < kMinTapSize
            ? TapAreaPad(onTap: press, child: pill)
            : pill,
      ),
    );
  }
}

/// The smallest tap target, in dp, on either side.
const double kMinTapSize = 48;

/// Pads a visual shorter than [kMinTapSize] out to a 48dp-tall tap area. The
/// visual is centred; a tap on the bands above and below it counts as a tap
/// on it. A tap on the visual itself goes to its own InkWell, so it never
/// fires twice.
class TapAreaPad extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;

  const TapAreaPad({super.key, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: kMinTapSize,
          minWidth: kMinTapSize,
        ),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    );
  }
}
