import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../state/security_controller.dart';
import 'glass.dart';

/// Re-authenticates the operator with biometrics/device credential or the
/// GuardRails PIN before a live order is sent. Resolves to true only after a
/// successful check; dismissing the sheet returns false.
Future<bool> confirmLiveOrder(
  BuildContext context, {
  required String symbol,
  required String accountName,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.68),
    builder: (_) => _OrderAuthSheet(symbol: symbol, accountName: accountName),
  );
  return ok ?? false;
}

class _OrderAuthSheet extends StatefulWidget {
  const _OrderAuthSheet({required this.symbol, required this.accountName});

  final String symbol;
  final String accountName;

  @override
  State<_OrderAuthSheet> createState() => _OrderAuthSheetState();
}

class _OrderAuthSheetState extends State<_OrderAuthSheet> {
  String _pin = '';
  String? _message;
  bool _busy = false;
  bool _autoPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoPrompt());
  }

  Future<void> _maybeAutoPrompt() async {
    if (_autoPrompted || !mounted) return;
    _autoPrompted = true;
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
    if (_pin.length == 6) _verify();
  }

  void _backspace() {
    if (_pin.isEmpty || _busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _message = null;
    });
  }

  void _verify() {
    if (_busy || _pin.length < 4) return;
    final sec = context.read<SecurityController>();
    if (sec.checkPin(_pin)) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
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
    final ok = await sec.confirmWithBiometrics();
    if (!mounted) return;
    if (ok) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
      return;
    }
    final error = sec.error;
    setState(() {
      _busy = false;
      if (error != null && error.isNotEmpty) _message = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sec = context.watch<SecurityController>();
    final hasPin = sec.hasPin;
    final canBio = sec.biometricsEnrolled;
    final maxH = MediaQuery.of(context).size.height * 0.92;

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: Color(0xFF0C1320),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: AppColors.lineStrong)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 18),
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
              const SizedBox(height: 18),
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
                child: const Icon(
                  Icons.verified_user_rounded,
                  size: 26,
                  color: AppColors.inkStrong,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Confirm live order',
                textAlign: TextAlign.center,
                style: AppText.h1.copyWith(fontSize: 22),
              ),
              const SizedBox(height: 7),
              Text(
                '${widget.symbol} on ${widget.accountName}',
                textAlign: TextAlign.center,
                style: AppText.label.copyWith(color: AppColors.brandSoft),
              ),
              const SizedBox(height: 5),
              Text(
                hasPin
                    ? 'Verify it is you with your PIN${canBio ? ' or biometrics' : ''} before this order is sent.'
                    : 'Verify it is you before this order is sent.',
                textAlign: TextAlign.center,
                style: AppText.bodySoft.copyWith(fontSize: 13),
              ),
              if (hasPin) ...[
                const SizedBox(height: 20),
                _buildPinDots(),
              ],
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
              const SizedBox(height: 16),
              if (hasPin) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: _buildKeypad(),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: GradientButton(
                    label: 'Confirm order',
                    icon: Icons.lock_open_rounded,
                    height: 46,
                    onPressed: _pin.length >= 4 && !_busy ? _verify : null,
                  ),
                ),
              ],
              if (canBio) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: GhostButton(
                    label: _busy ? 'Waiting for biometrics…' : 'Use biometrics',
                    icon: Icons.fingerprint_rounded,
                    height: 46,
                    color: AppColors.brandSoft,
                    filled: true,
                    busy: _busy,
                    onPressed: _busy ? null : _biometric,
                  ),
                ),
              ],
              if (!hasPin && !canBio) ...[
                const SizedBox(height: 8),
                const NoticeBanner(
                  message: 'Set up app lock in Settings to confirm live orders with a PIN or biometrics.',
                  color: AppColors.warn,
                  icon: Icons.lock_outline_rounded,
                ),
              ],
              const SizedBox(height: 4),
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                child: const Text('Cancel order'),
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
    Widget key(String digit) => _AuthKeypadButton(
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
              child: _AuthKeypadButton(
                icon: Icons.backspace_outlined,
                onTap: _pin.isEmpty ? null : _backspace,
                subtle: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: key('0')),
            const SizedBox(width: 10),
            Expanded(
              child: _AuthKeypadButton(
                icon: Icons.check_rounded,
                onTap: _pin.length >= 4 && !_busy ? _verify : null,
                subtle: true,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AuthKeypadButton extends StatelessWidget {
  const _AuthKeypadButton({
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
