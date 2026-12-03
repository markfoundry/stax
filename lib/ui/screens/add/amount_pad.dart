import 'package:flutter/material.dart';
import 'package:stax/utils/amount_expression.dart';

import '../../theme/app_theme.dart';
import '../../theme/motion.dart';
import '../../theme/type.dart';
import '../../widgets/pressable_scale.dart';

/// Key id the "=" key sends to [AmountPad.onKey]. Every other key sends what
/// [applyAmountKey] takes: a digit, `.`, an operator or [amountBackspace].
const amountEqualsKey = '=';

/// The Add screen's in-app number pad: digits, a point, `+ − × ÷`, "=",
/// backspace, and a tall Save key in the thumb corner.
///
///     7 8 9  ÷  ⌫
///     4 5 6  ×  ┐
///     1 2 3  −  │ Save
///     . 0 =  +  ┘
///
/// With [calculator] off (Settings > Calculator keys) it is a basic numpad:
/// no operators or "=", and a "00" key where "=" was.
///
///     7 8 9  ⌫
///     4 5 6  ┐
///     1 2 3  │ Save
///     . 0 00 ┘
///
/// It only reports presses. The screen owns the text, so a sum is worked out
/// the same way whether it came from here, a hardware keyboard or a test.
class AmountPad extends StatelessWidget {
  /// A key was pressed: its id (see [amountEqualsKey]).
  final ValueChanged<String> onKey;

  /// Backspace held down: clear the whole amount.
  final VoidCallback onClear;

  final VoidCallback onSave;

  /// Held on Save: save and start another. Null where that does not apply.
  final VoidCallback? onSaveAndAddAnother;

  /// A save is in flight: Save shows progress and ignores presses.
  final bool saving;

  /// The save finished and the route is closing: Save shows a check.
  final bool saved;

  /// What a screen reader calls the Save key.
  final String saveLabel;

  /// Whether the + − × ÷ = keys are there. Off is a basic numpad.
  final bool calculator;

  const AmountPad({
    super.key,
    required this.onKey,
    required this.onClear,
    required this.onSave,
    this.onSaveAndAddAnother,
    this.saving = false,
    this.saved = false,
    this.saveLabel = 'Save',
    this.calculator = true,
  });

  static const _gap = 6.0;

  static const _digitColumns = [
    ['7', '4', '1', '.'],
    ['8', '5', '2', '0'],
    ['9', '6', '3', amountEqualsKey],
  ];

  static const _basicDigitColumns = [
    ['7', '4', '1', '.'],
    ['8', '5', '2', '0'],
    ['9', '6', '3', amountDoubleZero],
  ];

  static const _operatorColumn = [
    amountDivide,
    amountTimes,
    amountMinus,
    amountPlus,
  ];

  static const _names = {
    '.': 'dot',
    amountEqualsKey: 'equals',
    amountDoubleZero: 'double-zero',
    amountPlus: 'plus',
    amountMinus: 'minus',
    amountTimes: 'times',
    amountDivide: 'divide',
  };

  static const _spoken = {
    '.': 'Decimal point',
    amountEqualsKey: 'Equals',
    amountDoubleZero: 'Double zero',
    amountPlus: 'Plus',
    amountMinus: 'Minus',
    amountTimes: 'Multiply',
    amountDivide: 'Divide',
  };

  static bool _isOperator(String id) =>
      id == amountPlus ||
      id == amountMinus ||
      id == amountTimes ||
      id == amountDivide;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // 48dp is the floor; roomier keys where the screen has the height.
    final keyHeight = MediaQuery.sizeOf(context).height < 680 ? 48.0 : 52.0;

    Widget keyFor(String id) {
      final isOperator = _isOperator(id);
      return _PadKey(
        key: ValueKey('add-pad-key-${_names[id] ?? id}'),
        label: _spoken[id] ?? id,
        background: isOperator ? colors.brandSoft : colors.card2,
        // A hairline on the operators sets them apart from the digits
        // without lime text, which falls short of 4.5:1 in the light theme.
        borderColor: isOperator ? colors.brand.withValues(alpha: 0.4) : null,
        onTap: () => onKey(id),
        child: Text(
          id,
          // Ink on every key: lime text on the tinted operator keys falls
          // short of 4.5:1 in the light theme. The tint sets operators apart.
          style: AppType.section.copyWith(
            fontSize: isOperator ? 24 : 22,
            color: colors.ink,
          ),
        ),
      );
    }

    Widget column(List<String> ids) => Expanded(
      child: Column(
        children: [
          for (var i = 0; i < ids.length; i++) ...[
            if (i > 0) const SizedBox(height: _gap),
            SizedBox(height: keyHeight, child: keyFor(ids[i])),
          ],
        ],
      ),
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Amount keypad',
      child: SizedBox(
        height: keyHeight * 4 + _gap * 3,
        child: Row(
          children: [
            for (final ids
                in calculator ? _digitColumns : _basicDigitColumns) ...[
              column(ids),
              const SizedBox(width: _gap),
            ],
            if (calculator) ...[
              column(_operatorColumn),
              const SizedBox(width: _gap),
            ],
            Expanded(
              child: Column(
                children: [
                  SizedBox(
                    height: keyHeight,
                    child: _PadKey(
                      key: const ValueKey('add-pad-key-backspace'),
                      label: 'Backspace',
                      hint: 'Hold to clear the amount',
                      background: colors.card2,
                      onTap: () => onKey(amountBackspace),
                      onLongPress: onClear,
                      child: Icon(
                        Icons.backspace_outlined,
                        size: 22,
                        color: colors.ink2,
                      ),
                    ),
                  ),
                  const SizedBox(height: _gap),
                  Expanded(
                    child: _SaveKey(
                      label: saveLabel,
                      saving: saving,
                      saved: saved,
                      onSave: onSave,
                      onSaveAndAddAnother: onSaveAndAddAnother,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One keypad key: a rounded tile with a ripple, a press-scale and a
/// selection tick. [label] is what a screen reader says.
class _PadKey extends StatelessWidget {
  final String label;
  final String? hint;
  final Color background;
  final Color? borderColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  const _PadKey({
    super.key,
    required this.label,
    required this.background,
    required this.onTap,
    required this.child,
    this.hint,
    this.borderColor,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
      side: borderColor == null
          ? BorderSide.none
          : BorderSide(color: borderColor!),
    );
    void press() {
      Haptics.selection();
      onTap();
    }

    return Semantics(
      button: true,
      label: label,
      hint: hint,
      onTap: press,
      onLongPress: onLongPress,
      excludeSemantics: true,
      child: PressableScale(
        scale: 0.94,
        child: Material(
          color: background,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: press,
            onLongPress: onLongPress == null
                ? null
                : () {
                    Haptics.light();
                    onLongPress!();
                  },
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

/// The tall primary key. Wears the brand colour like the bottom bar's Save,
/// shows progress while saving and a check once saved.
class _SaveKey extends StatelessWidget {
  final String label;
  final bool saving;
  final bool saved;
  final VoidCallback onSave;
  final VoidCallback? onSaveAndAddAnother;

  const _SaveKey({
    required this.label,
    required this.saving,
    required this.saved,
    required this.onSave,
    required this.onSaveAndAddAnother,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
    );
    final busy = saving || saved;
    final another = busy ? null : onSaveAndAddAnother;

    return Semantics(
      button: true,
      enabled: !busy,
      label: label,
      hint: another == null ? null : 'Hold to save and add another',
      onTap: busy ? null : onSave,
      onLongPress: another,
      excludeSemantics: true,
      child: PressableScale(
        scale: 0.97,
        child: Material(
          color: colors.brand,
          shape: shape,
          child: InkWell(
            key: const ValueKey('add-save-btn'),
            customBorder: shape,
            onTap: busy ? null : onSave,
            onLongPress: another,
            child: Center(
              child: AnimatedSwitcher(
                duration: Motion.fast,
                child: saved
                    ? Icon(
                        Icons.check_rounded,
                        key: const ValueKey('add-save-done'),
                        size: 28,
                        color: colors.brandOn,
                      )
                    : saving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.brandOn,
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check, size: 22, color: colors.brandOn),
                          const SizedBox(height: 4),
                          Text(
                            'Save',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: colors.brandOn,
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
