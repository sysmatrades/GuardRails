import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../state/auth_controller.dart';
import '../state/security_controller.dart';
import '../widgets/glass.dart';

/// Full-screen app lock shown on cold start and when returning from background
/// (if "Lock on resume" is enabled). Unlocks with the 4–6 digit PIN and/or
/// biometrics/device credential.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _message;
  bool _promptedBiometrics = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoPrompt());
  }

  Future<void> _maybeAutoPrompt() async {
    if (_promptedBiometrics || !mounted) return;
    _promptedBiometrics = true;
    final sec = context.read<SecurityController>();
    if (sec.biometricsEnrolled) {
      await _biometric();
    }
  }

  void _append(String digit) {
    if (_pin.length >= 6 || _busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _message = null;
    });
    if (_pin.length == 4 || _pin.length == 6) {
      _verify();
    }
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _message = null;
    });
  }

  void _verify() {
    final sec = context.read<SecurityController>();
    if (_pin.length < 4) return;
    if (sec.verifyPin(_pin)) {
      HapticFeedback.mediumImpact();
      setState(() {
        _pin = '';
        _message = null;
      });
      return;
    }
    // Only report a wrong PIN once the maximum length is reached; a 6-digit
    // PIN is allowed to pass through its 4-digit prefix without an error flash.
    if (_pin.length == 6) {
      HapticFeedback.heavyImpact();
      setState(() {
        _message = 'Incorrect PIN. Try again.';
        _pin = '';
      });
    } else {
      // Check whether the 4-digit prefix was simply wrong for a 4-digit PIN.
      // If the operator stops here the error is shown by the explicit button.
      setState(() {});
    }
  }

  void _verifyExplicit() {
    final sec = context.read<SecurityController>();
    if (_pin.length < 4) return;
    if (sec.verifyPin(_pin)) {
      HapticFeedback.mediumImpact();
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _message = 'Incorrect PIN. Try again.';
      _pin = '';
    });
  }

  Future<void> _biometric() async {
    final sec = context.read<SecurityController>();
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await sec.unlockWithBiometrics();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok && sec.error != null && sec.error!.isNotEmpty) _message = sec.error;
    });
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need Discord to sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<AuthController>().signOut();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final sec = context.watch<SecurityController>();
    final user = auth.user;
    final canBio = sec.biometricsEnrolled && sec.hasPin;
    final pinComplete = _pin.length >= 4;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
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
                      child: const Icon(
                        Icons.shield_rounded,
                        size: 17,
                        color: AppColors.inkStrong,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('GuardRails', style: AppText.h3)),
                    TextButton(
                      onPressed: _signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  child: Column(
                    children: [
                      const SizedBox(height: 22),
                      Container(
                        width: 74,
                        height: 74,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: AppGradients.brandMark,
                          border: Border.all(color: const Color(0x47A0AFFF)),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.brandDeep.withValues(alpha: 0.32),
                              blurRadius: 30,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.lock_rounded,
                          size: 30,
                          color: AppColors.inkStrong,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        user != null && user.displayName.isNotEmpty
                            ? 'Welcome back, ${user.displayName}'
                            : 'Welcome back',
                        textAlign: TextAlign.center,
                        style: AppText.h1.copyWith(fontSize: 23),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        sec.hasPin
                            ? 'Enter your PIN${canBio ? ' or use biometrics' : ''} to unlock GuardRails.'
                            : 'Verify your identity to unlock GuardRails.',
                        textAlign: TextAlign.center,
                        style: AppText.bodySoft,
                      ),
                      const SizedBox(height: 24),
                      if (sec.hasPin) _buildPinDots(),
                      if (_message != null) ...[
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
                                  _message!,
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
                      const SizedBox(height: 22),
                      if (sec.hasPin) _buildKeypad(),
                      if (sec.hasPin && pinComplete) ...[
                        const SizedBox(height: 12),
                        GradientButton(
                          label: 'Unlock',
                          icon: Icons.lock_open_rounded,
                          height: 46,
                          onPressed: _verifyExplicit,
                        ),
                      ],
                      if (canBio) ...[
                        const SizedBox(height: 14),
                        GhostButton(
                          label: _busy ? 'Waiting for biometrics…' : 'Unlock with biometrics',
                          icon: Icons.fingerprint_rounded,
                          height: 48,
                          color: AppColors.brandSoft,
                          filled: true,
                          busy: _busy,
                          onPressed: _busy ? null : _biometric,
                        ),
                      ],
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinDots() {
    return Row(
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
                color: i < _pin.length
                    ? AppColors.brand
                    : (i < 4 ? AppColors.glassHi : AppColors.glass),
                border: Border.all(
                  color: i < _pin.length ? AppColors.brandSoft : AppColors.lineStrong,
                  width: 1.2,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildKeypad() {
    Widget key(String digit) {
      return _KeypadButton(
        label: digit,
        onTap: () => _append(digit),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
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
                child: _KeypadButton(
                  icon: Icons.backspace_outlined,
                  onTap: _pin.isEmpty ? null : _backspace,
                  subtle: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: key('0')),
              const SizedBox(width: 10),
              Expanded(
                child: _KeypadButton(
                  icon: Icons.check_rounded,
                  onTap: _pin.length >= 4 ? _verifyExplicit : null,
                  subtle: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KeypadButton extends StatelessWidget {
  const _KeypadButton({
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
            height: 58,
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
