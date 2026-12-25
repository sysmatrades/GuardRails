import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../widgets/glass.dart';

/// Creates the 4–6 digit PIN that protects the app on open. Shown once after the
/// first Discord sign-in on a device, before the terminal is unlocked.
class PinSetupScreen extends StatelessWidget {
  const PinSetupScreen({
    super.key,
    required this.onDone,
    required this.onSkip,
  });

  final Future<void> Function(String pin) onDone;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        gradient: AppGradients.brandMark,
                        border: Border.all(color: const Color(0x47A0AFFF)),
                      ),
                      child: const Icon(Icons.shield_rounded, size: 17, color: AppColors.inkStrong),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('GuardRails', style: AppText.h3)),
                    TextButton(
                      onPressed: onSkip,
                      child: const Text('Not now'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 26),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: PinSetupFlow(
                        title: 'Protect your terminal',
                        subtitle:
                            'Choose a 4–6 digit PIN. GuardRails asks for it — or your fingerprint — every time the app opens, so nobody else can see or trade on your accounts.',
                        doneLabel: 'Enable app lock',
                        onDone: onDone,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom-sheet variant used from Settings to set or change the PIN. Pops with
/// the chosen PIN string, or null when dismissed.
class PinSetupSheet extends StatelessWidget {
  const PinSetupSheet({super.key, this.isChange = false});

  final bool isChange;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: const BoxDecoration(
        color: Color(0xFF0C1320),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: AppColors.lineStrong)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.lineStrong,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              PinSetupFlow(
                title: isChange ? 'Choose a new PIN' : 'Set up app lock',
                subtitle: isChange
                    ? 'Pick a new 4–6 digit PIN. It replaces the old one straight away.'
                    : 'Pick a 4–6 digit PIN. GuardRails will ask for it — or your fingerprint — every time the app opens.',
                doneLabel: isChange ? 'Save new PIN' : 'Enable app lock',
                onDone: (pin) async => Navigator.of(context).pop(pin),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two-step PIN chooser (enter → confirm) with a premium keypad.
class PinSetupFlow extends StatefulWidget {
  const PinSetupFlow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.doneLabel,
    required this.onDone,
  });

  final String title;
  final String subtitle;
  final String doneLabel;
  final Future<void> Function(String pin) onDone;

  @override
  State<PinSetupFlow> createState() => _PinSetupFlowState();
}

class _PinSetupFlowState extends State<PinSetupFlow> {
  String _pin = '';
  String? _first;
  String? _error;
  bool _saving = false;

  bool get _confirming => _first != null;
  bool get _canContinue => _pin.length >= 4 && !_saving;

  void _append(String digit) {
    if (_pin.length >= 6 || _saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _error = null;
    });
    if (_pin.length == 6) {
      if (_confirming) {
        _submitConfirm();
      } else {
        _nextStep();
      }
    }
  }

  void _backspace() {
    if (_pin.isEmpty || _saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _nextStep() {
    if (_pin.length < 4) {
      setState(() => _error = 'Use at least 4 digits.');
      return;
    }
    setState(() {
      _first = _pin;
      _pin = '';
      _error = null;
    });
  }

  void _backToChoose() {
    if (_saving) return;
    setState(() {
      _first = null;
      _pin = '';
      _error = null;
    });
  }

  Future<void> _submitConfirm() async {
    if (_saving) return;
    if (_pin.length < 4) {
      setState(() => _error = 'Enter your PIN again to confirm.');
      return;
    }
    if (_pin != _first) {
      HapticFeedback.heavyImpact();
      setState(() {
        _error = 'Those PINs did not match. Start again.';
        _first = null;
        _pin = '';
      });
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onDone(_pin);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the PIN. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canContinue = _canContinue;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: AppGradients.brandMark,
            border: Border.all(color: const Color(0x47A0AFFF)),
            boxShadow: [
              BoxShadow(
                color: AppColors.brandDeep.withValues(alpha: 0.3),
                blurRadius: 26,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Icon(
            _confirming ? Icons.verified_user_rounded : Icons.pin_rounded,
            size: 26,
            color: AppColors.inkStrong,
          ),
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(
            _confirming ? 'Confirm your PIN' : widget.title,
            key: ValueKey(_confirming),
            textAlign: TextAlign.center,
            style: AppText.h1.copyWith(fontSize: 22),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _confirming
              ? 'Type the same PIN once more so we know it is right.'
              : widget.subtitle,
          textAlign: TextAlign.center,
          style: AppText.bodySoft.copyWith(fontSize: 13),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: i < _pin.length ? 14 : 11,
                  height: i < _pin.length ? 14 : 11,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _error != null && _pin.isEmpty
                        ? AppColors.down.withValues(alpha: 0.35)
                        : (i < _pin.length ? AppColors.brand : (i < 4 ? AppColors.glassHi : AppColors.glass)),
                    border: Border.all(
                      color: i < _pin.length ? AppColors.brandSoft : AppColors.lineStrong,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.downSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.down.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 15, color: AppColors.down),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.down,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: _keypad(),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: GradientButton(
            label: _saving ? 'Saving…' : (_confirming ? widget.doneLabel : 'Continue'),
            icon: _confirming ? Icons.lock_rounded : Icons.arrow_forward_rounded,
            height: 48,
            busy: _saving,
            onPressed: canContinue ? (_confirming ? _submitConfirm : _nextStep) : null,
          ),
        ),
        if (_confirming) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: _saving ? null : _backToChoose,
            child: const Text('Use a different PIN'),
          ),
        ],
      ],
    );
  }

  Widget _keypad() {
    Widget key(String digit) => _PinKey(
          label: digit,
          onTap: () => _append(digit),
        );
    return Column(
      children: [
        Row(children: [Expanded(child: key('1')), const SizedBox(width: 10), Expanded(child: key('2')), const SizedBox(width: 10), Expanded(child: key('3'))]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: key('4')), const SizedBox(width: 10), Expanded(child: key('5')), const SizedBox(width: 10), Expanded(child: key('6'))]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: key('7')), const SizedBox(width: 10), Expanded(child: key('8')), const SizedBox(width: 10), Expanded(child: key('9'))]),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _PinKey(
                icon: Icons.backspace_outlined,
                onTap: _pin.isEmpty ? null : _backspace,
                subtle: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: key('0')),
            const SizedBox(width: 10),
            Expanded(
              child: _PinKey(
                icon: Icons.check_rounded,
                onTap: _canContinue ? (_confirming ? _submitConfirm : _nextStep) : null,
                subtle: true,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PinKey extends StatelessWidget {
  const _PinKey({
    this.label,
    this.icon,
    required this.onTap,
    this.subtle = false,
  });

  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: subtle ? Colors.transparent : AppColors.glass,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: subtle ? AppColors.line : AppColors.lineStrong),
            ),
            child: label != null
                ? Text(
                    label!,
                    style: const TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkStrong,
                    ),
                  )
                : Icon(icon, size: 22, color: AppColors.inkSoft),
          ),
        ),
      ),
    );
  }
}
