import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../state/auth_controller.dart';
import '../state/security_controller.dart';
import '../widgets/feedback.dart';
import '../widgets/glass.dart';
import 'pin_setup.dart';

const String kLockOnResumeKey = 'guardrails.lockOnResume';

Future<void> showSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => const SettingsSheet(),
  );
}

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final user = auth.user;
    final maxH = MediaQuery.of(context).size.height * 0.9;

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
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.lineStrong,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(child: Text('Settings', style: AppText.h2)),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.glass,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: const Icon(Icons.close_rounded, size: 18, color: AppColors.inkSoft),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ProfileCard(user: user, legacy: auth.session?.legacy ?? false),
              const SizedBox(height: 18),
              const SettingsPanel(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable settings & security sections, embedded both in the settings sheet
/// and in the Profile tab.
class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key, this.embedded = false});

  /// True when the panel lives inline in a screen (Profile tab) rather than
  /// inside the settings bottom sheet; actions must not pop the screen route.
  final bool embedded;

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  Future<void> _setupPin({required bool change}) async {
    final sec = context.read<SecurityController>();
    final auth = context.read<AuthController>();
    final pin = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => PinSetupSheet(isChange: change),
    );
    if (pin == null || !mounted) return;
    await sec.setPin(pin);
    if (!change) {
      await sec.setLockEnabled(true);
      final prefs = auth.prefs;
      if (prefs != null && !prefs.containsKey(kLockOnResumeKey)) {
        await prefs.setBool(kLockOnResumeKey, true);
      }
    }
    if (!mounted) return;
    showToast(context, change ? 'PIN updated.' : 'App lock enabled.', kind: ToastKind.success);
    setState(() {});
  }

  Future<void> _turnOffLock() async {
    final sec = context.read<SecurityController>();
    final ok = await showConfirmDialog(
      context,
      title: 'Turn off app lock?',
      icon: Icons.lock_open_rounded,
      confirmLabel: 'Turn off',
      destructive: true,
      message: 'GuardRails will open without asking for your PIN or biometrics. Your Discord session stays signed in on this device.',
    );
    if (ok != true || !mounted) return;
    await sec.disableLock();
    if (!mounted) return;
    showToast(context, 'App lock turned off.', kind: ToastKind.info);
    setState(() {});
  }

  Future<void> _signOut() async {
    final auth = context.read<AuthController>();
    final nav = Navigator.of(context);
    final ok = await showConfirmDialog(
      context,
      title: 'Sign out of GuardRails?',
      icon: Icons.logout_rounded,
      confirmLabel: 'Sign out',
      destructive: true,
      message: 'This device will forget its Discord session. Your saved account and symbol preferences stay on this device.',
    );
    if (ok != true || !mounted) return;
    if (!widget.embedded) nav.pop();
    await auth.signOut();
  }

  Future<void> _lockNow() async {
    final sec = context.read<SecurityController>();
    if (!widget.embedded) Navigator.of(context).pop();
    sec.lockNow();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final app = context.watch<AppController>();
    final sec = context.watch<SecurityController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionLabel('Security'),
        const SizedBox(height: 8),
        ..._buildSecurity(auth, sec),
        const SizedBox(height: 18),
        const SectionLabel('Connection'),
        const SizedBox(height: 8),
        ..._buildConnection(auth, app),
        const SizedBox(height: 18),
        const Center(
          child: Text(
            'GuardRails · 1.0.0\nDiscipline you can\'t argue with.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Manrope',
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              height: 1.5,
              color: AppColors.inkMute,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildSecurity(AuthController auth, SecurityController sec) {
    final prefs = auth.prefs;
    final lockOnResume = prefs?.getBool(kLockOnResumeKey) ?? true;
    final lockColor = sec.lockEnabled ? AppColors.up : AppColors.brandSoft;
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
        decoration: BoxDecoration(
          color: AppColors.glass,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: lockColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    sec.lockEnabled ? Icons.lock_rounded : Icons.lock_open_rounded,
                    size: 18,
                    color: lockColor,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(sec.lockEnabled ? 'App lock is on' : 'App lock is off', style: AppText.label),
                      const SizedBox(height: 3),
                      Text(
                        sec.lockEnabled
                            ? 'PIN${sec.biometricsEnrolled ? ' + biometrics' : ''} requested when GuardRails opens.'
                            : 'Add a 4–6 digit PIN and biometrics to protect your accounts when the app opens.',
                        style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!sec.lockEnabled)
              GradientButton(
                label: 'Set up app lock',
                icon: Icons.pin_rounded,
                height: 44,
                fontSize: 13,
                onPressed: () => _setupPin(change: false),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: GhostButton(
                      label: 'Change PIN',
                      icon: Icons.pin_rounded,
                      height: 40,
                      fontSize: 12.5,
                      onPressed: () => _setupPin(change: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GhostButton(
                      label: 'Turn off lock',
                      icon: Icons.lock_open_rounded,
                      color: AppColors.down,
                      height: 40,
                      fontSize: 12.5,
                      onPressed: _turnOffLock,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _SettingsToggleRow(
                icon: sec.biometricsEnrolled ? Icons.fingerprint_rounded : Icons.fingerprint_rounded,
                title: 'Unlock with biometrics',
                subtitle: sec.biometricsEnrolled
                    ? 'Fingerprint or face unlock is available on this device.'
                    : (sec.deviceSupportsBiometrics
                        ? 'No biometrics enrolled yet. Enrol in Android settings, then reopen GuardRails.'
                        : 'This device has no biometric hardware. Use your PIN.'),
                value: sec.biometricsEnrolled,
                onChanged: null,
              ),
              _SettingsToggleRow(
                icon: Icons.screen_lock_portrait_rounded,
                title: 'Lock on resume',
                subtitle: 'Ask for PIN or biometrics again when returning from the background.',
                value: lockOnResume,
                onChanged: prefs == null
                    ? null
                    : (v) async {
                        await prefs.setBool(kLockOnResumeKey, v);
                        if (mounted) setState(() {});
                      },
              ),
              _SettingsToggleRow(
                icon: Icons.verified_user_rounded,
                title: 'Confirm live orders',
                subtitle:
                    'Ask for PIN or biometrics after the order ticket before sending an order on live accounts. Demo accounts skip this step.',
                value: sec.confirmLiveOrders,
                onChanged: (v) async {
                  await sec.setConfirmLiveOrders(v);
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 4),
              GhostButton(
                label: 'Lock now',
                icon: Icons.lock_clock_rounded,
                color: AppColors.brandSoft,
                height: 40,
                fontSize: 12.5,
                onPressed: _lockNow,
              ),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildConnection(AuthController auth, AppController app) {
    final session = auth.session;
    String sessionText = 'Signed in';
    if (session != null) {
      if (session.legacy) {
        sessionText = 'Legacy API token';
      } else if (session.expiresAt > 0) {
        final days = (session.expiresAt - DateTime.now().millisecondsSinceEpoch ~/ 1000) ~/ 86400;
        sessionText = days >= 1 ? 'Expires in $days day${days == 1 ? '' : 's'}' : 'Expires today';
      }
    }
    final lastRefresh = app.lastAccountsRefresh == null
        ? 'Not refreshed yet'
        : 'Updated ${formatRelative(app.lastAccountsRefresh!.millisecondsSinceEpoch ~/ 1000)}';
    return [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.glass,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          children: [
            _SettingsInfoRow(
              icon: Icons.dns_rounded,
              title: 'Server',
              value: auth.baseUrl,
              mono: true,
            ),
            const Divider(height: 1),
            _SettingsInfoRow(
              icon: Icons.verified_user_rounded,
              title: 'Session',
              value: sessionText,
            ),
            const Divider(height: 1),
            _SettingsInfoRow(
              icon: Icons.sync_rounded,
              title: 'Accounts',
              value: lastRefresh,
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: GhostButton(
              label: 'Refresh accounts',
              icon: Icons.refresh_rounded,
              busy: app.loadingAccounts,
              height: 44,
              fontSize: 12.5,
              onPressed: () => app.refreshAccounts(showSpinner: true),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GhostButton(
              label: 'Sign out',
              icon: Icons.logout_rounded,
              color: AppColors.down,
              height: 44,
              fontSize: 12.5,
              onPressed: _signOut,
            ),
          ),
        ],
      ),
    ];
  }
}

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.user, required this.legacy});

  final AppUser? user;
  final bool legacy;

  @override
  Widget build(BuildContext context) {
    final u = user;
    final name = u?.displayName ?? 'GuardRails operator';
    final username = u == null ? '' : '@${u.username}';
    final avatar = u == null ? '' : discordAvatarUrl(u.id, u.avatar);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x332F3F8F), Color(0xCC0B111E)],
        ),
        border: Border.all(color: const Color(0x2E8B9CFF)),
      ),
      child: Row(
        children: [
          InitialsAvatar(
            initials: initialsFor(name == 'GuardRails operator' ? '' : name, u?.id ?? 'GR'),
            size: 46,
            imageUrl: avatar,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppText.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Text(
                  [if (username.isNotEmpty) username, if (legacy) 'legacy token session' else 'Discord sign-in']
                      .join(' · '),
                  style: AppText.small.copyWith(fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.upSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.up.withValues(alpha: 0.3)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.verified_rounded, size: 12, color: AppColors.up),
                SizedBox(width: 4),
                Text(
                  'SIGNED IN',
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: AppColors.up,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsToggleRow extends StatelessWidget {
  const _SettingsToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: enabled ? AppColors.inkSoft : AppColors.inkMute),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.label.copyWith(color: enabled ? AppColors.ink : AppColors.inkSoft)),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500, height: 1.35),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.brand,
            inactiveThumbColor: AppColors.inkSoft,
            inactiveTrackColor: AppColors.glassHi,
          ),
        ],
      ),
    );
  }
}

class _SettingsInfoRow extends StatelessWidget {
  const _SettingsInfoRow({
    required this.icon,
    required this.title,
    required this.value,
    this.mono = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.inkSoft),
          const SizedBox(width: 10),
          Text(title, style: AppText.label),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: mono
                  ? AppText.monoSmall.copyWith(fontSize: 11, color: AppColors.ink)
                  : AppText.small.copyWith(fontWeight: FontWeight.w600, color: AppColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}
// __PIN_SHEET__
