import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/capture_providers.dart';
import '../../../state/settings_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/currency.dart';
import '../../utils/formatters.dart';
import '../../widgets/currency_picker_sheet.dart';
import '../../widgets/pressable_scale.dart';
import '../../theme/motion.dart';
import '../../../utils/sms_capture_switch.dart';

/// First-run flow, shown while `settings.onboardingComplete` is false (see
/// main.dart's `_RootRouter`): welcome -> name -> currency -> done. Finishing
/// persists the name + currency and flips `onboardingComplete`, which is
/// what actually swaps the app over to [AppShell] - this screen never
/// navigates directly.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageController = PageController();
  final _nameController = TextEditingController();
  Currency _currency = defaultCurrency;
  bool _saving = false;

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _goTo(int step) {
    Haptics.selection();
    _pageController.animateToPage(
      step,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    final name = _nameController.text.trim();
    try {
      await ref
          .read(settingsControllerProvider)
          .completeOnboarding(
            displayName: name.isEmpty ? null : name,
            currencyCode: _currency.code,
          );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    Haptics.success();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: PageView(
          controller: _pageController,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _WelcomeStep(onGetStarted: () => _goTo(1)),
            _NameStep(controller: _nameController, onContinue: () => _goTo(2)),
            _CurrencyStep(
              selected: _currency,
              onSelected: (c) => setState(() => _currency = c),
              onContinue: () => _goTo(3),
            ),
            AnimatedBuilder(
              animation: _nameController,
              builder: (context, _) => _DoneStep(
                name: _nameController.text.trim(),
                currency: _currency,
                saving: _saving,
                onStart: _finish,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Consistent per-step padding, matching design/onboarding.html's `.pad`.
class _StepScaffold extends StatelessWidget {
  final Widget child;

  const _StepScaffold({required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: child,
    );
  }
}

class _WelcomeStep extends StatelessWidget {
  final VoidCallback onGetStarted;

  const _WelcomeStep({required this.onGetStarted});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _StepScaffold(
      child: Column(
        children: [
          const Spacer(),
          const _LogoMark(),
          const SizedBox(height: 16),
          Text.rich(
            TextSpan(
              text: 'Stax',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colors.ink,
              ),
              children: [
                TextSpan(
                  text: '.',
                  style: TextStyle(color: colors.brand),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'A spending tracker that stays\non your phone.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: colors.ink2,
            ),
          ),
          const SizedBox(height: 18),
          const _PrivacyChips(),
          const Spacer(),
          _PillButton(
            key: const ValueKey('onboarding-get-started-btn'),
            label: 'Get started',
            icon: Icons.arrow_forward_rounded,
            onTap: onGetStarted,
          ),
        ],
      ),
    );
  }
}

class _NameStep extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onContinue;

  const _NameStep({required this.controller, required this.onContinue});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _StepScaffold(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final name = controller.text.trim();
          final initial = avatarInitial(name);
          return Column(
            children: [
              const SizedBox(height: 12),
              CircleAvatar(
                radius: 38,
                backgroundColor: colors.brand,
                child: initial == null
                    ? Icon(Icons.person, size: 32, color: colors.brandOn)
                    : Text(
                        initial,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: colors.brandOn,
                        ),
                      ),
              ),
              const SizedBox(height: 20),
              Text(
                'What should we\ncall you?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  height: 1.2,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 22),
              TextField(
                key: const ValueKey('onboarding-name-field'),
                controller: controller,
                autofocus: true,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
                maxLength: displayNameMaxLength,
                decoration: const InputDecoration(
                  hintText: 'Your name',
                  counterText: '',
                ),
                onSubmitted: (_) => onContinue(),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 13, color: colors.brand),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Just so the app can greet you. Stored only on this device, never sent anywhere.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.ink3,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const _StepDots(index: 0, total: 2),
              const SizedBox(height: 14),
              _PillButton(
                key: const ValueKey('onboarding-name-continue-btn'),
                label: 'Continue',
                onTap: onContinue,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CurrencyStep extends StatelessWidget {
  final Currency selected;
  final ValueChanged<Currency> onSelected;
  final VoidCallback onContinue;

  const _CurrencyStep({
    required this.selected,
    required this.onSelected,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _StepScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          Text(
            'Make it yours',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Pick a currency - change it anytime in Profile.',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: colors.ink2,
            ),
          ),
          const SizedBox(height: 22),
          Text('CURRENCY', style: _labelStyle(colors)),
          const SizedBox(height: 8),
          _OptionRow(
            key: const ValueKey('onboarding-currency-row'),
            label: selected.name,
            value: '${selected.symbol} ${selected.code}',
            onTap: () async {
              final picked = await showCurrencyPickerSheet(
                context,
                selectedCode: selected.code,
              );
              if (picked != null) onSelected(picked);
            },
          ),
          const Spacer(),
          const _StepDots(index: 1, total: 2),
          const SizedBox(height: 14),
          _PillButton(
            key: const ValueKey('onboarding-currency-continue-btn'),
            label: 'Continue',
            onTap: onContinue,
          ),
        ],
      ),
    );
  }
}

class _DoneStep extends StatelessWidget {
  final String name;
  final Currency currency;
  final bool saving;
  final VoidCallback onStart;

  const _DoneStep({
    required this.name,
    required this.currency,
    required this.saving,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final greetingSuffix = name.isEmpty ? '' : ',\n$name';
    return _StepScaffold(
      child: Column(
        children: [
          const Spacer(),
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: colors.brandSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.check_rounded, size: 46, color: colors.brand),
          ),
          const SizedBox(height: 20),
          Text(
            "You're all set$greetingSuffix!",
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              height: 1.2,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Add your first spend and Stax starts tracking. No sync, no waiting.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: colors.ink2,
            ),
          ),
          const SizedBox(height: 18),
          _SummaryChip(label: '${currency.symbol} ${currency.code}'),
          const Spacer(),
          _PillButton(
            key: const ValueKey('onboarding-start-tracking-btn'),
            label: 'Start tracking',
            icon: Icons.arrow_forward_rounded,
            saving: saving,
            onTap: onStart,
          ),
        ],
      ),
    );
  }
}

class _PrivacyChips extends ConsumerWidget {
  const _PrivacyChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final labels = [
      if (kSmsCapture && ref.watch(smsCaptureFeatureProvider))
        'SMS only if you opt in',
      'No account',
      'No ads',
      'Nothing uploaded',
    ];
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      alignment: WrapAlignment.center,
      children: [
        for (final label in labels)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: colors.card,
              border: Border.all(color: colors.line),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_rounded, size: 12, color: colors.brand),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.ink2,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;

  const _SummaryChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: colors.ink,
        ),
      ),
    );
  }
}

/// A tappable card row with a label on the left and a value+chevron on the
/// right, in brand color - matches design/onboarding.html's `.orow`.
class _OptionRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  const _OptionRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.line2),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: colors.brand,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more_rounded, size: 16, color: colors.ink3),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Progress dots for the two data-entry steps (name, currency) - the
/// welcome/done bookend screens don't show any, matching the wireframe.
class _StepDots extends StatelessWidget {
  final int index;
  final int total;

  const _StepDots({required this.index, required this.total});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < total; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 20 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: i == index ? colors.brand : colors.line,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
      ],
    );
  }
}

/// The full-width lime CTA every step ends on.
class _PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool saving;
  final VoidCallback onTap;

  const _PillButton({
    super.key,
    required this.label,
    this.icon,
    this.saving = false,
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
            borderRadius: BorderRadius.circular(999),
            onTap: saving ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (saving)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.brandOn,
                      ),
                    )
                  else ...[
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.brandOn,
                      ),
                    ),
                    if (icon != null) ...[
                      const SizedBox(width: 8),
                      Icon(icon, size: 18, color: colors.brandOn),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A partial ring stroke on a dark tile - a simple, self-contained stand-in
/// for the app's aperture launcher-icon mark (design/brand-options.html),
/// with no image asset to bundle.
class _LogoMark extends StatelessWidget {
  const _LogoMark();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: RadialGradient(
          center: const Alignment(-0.4, -0.6),
          radius: 1.2,
          colors: [colors.card2, colors.bg],
        ),
      ),
      child: Center(
        child: SizedBox(
          width: 46,
          height: 46,
          child: CustomPaint(painter: _RingPainter(color: colors.brand)),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final Color color;

  const _RingPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width, size.height).deflate(4);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    // ~75% arc, rotated to echo the launcher icon's aperture mark.
    canvas.drawArc(rect, -2.0, 4.7, false, paint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.color != color;
}

TextStyle _labelStyle(StaxColors colors) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.4,
  color: colors.ink3,
);
