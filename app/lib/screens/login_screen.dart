import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/auth_controller.dart';
import '../widgets/glass.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  AuthConfig? _config;
  bool _loadingConfig = true;
  String? _configError;
  String? _actionError;
  bool _openingDiscord = false;

  @override
  void initState() {
    super.initState();
    _loadConfig();
    final auth = context.read<AuthController>();
    if (auth.signedOutExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) => auth.clearSignOutNotice());
    }
  }

  Future<void> _loadConfig() async {
    final auth = context.read<AuthController>();
    setState(() {
      _loadingConfig = true;
      _configError = null;
    });
    final probe = ApiClient(baseUrl: auth.baseUrl);
    try {
      final cfg = await probe.authConfig();
      if (!mounted) return;
      setState(() {
        _config = cfg;
        _loadingConfig = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _config = null;
        _configError = e is ApiException ? e.message : 'Could not reach the GuardRails server.';
        _loadingConfig = false;
      });
    } finally {
      probe.close();
    }
  }

  Future<void> _startDiscord() async {
    final auth = context.read<AuthController>();
    final cfg = _config;
    if (cfg == null || !cfg.configured) return;
    setState(() {
      _openingDiscord = true;
      _actionError = null;
    });
    final uri = Uri.parse('${auth.baseUrl}/api/mobile/auth/discord/login').replace(
      queryParameters: {
        'app': '1',
        'scheme': cfg.scheme.isEmpty ? 'guardrails' : cfg.scheme,
      },
    );
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _openingDiscord = false;
      if (!ok) {
        _actionError = 'Could not open Discord. Check that a browser is available and try again.';
      }
    });
  }

  Future<void> _openServerSettings() async {
    final auth = context.read<AuthController>();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ServerSettingsSheet(current: auth.baseUrl),
    );
    if (result == null || !mounted) return;
    try {
      await auth.setBaseUrl(result.trim().isEmpty ? null : result.trim());
      if (!mounted) return;
      await _loadConfig();
    } catch (e) {
      if (!mounted) return;
      setState(() => _actionError = e is ApiException ? e.message : 'Could not save the server URL.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final expired = auth.signedOutExpired;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(22, 26, 22, 26 + bottomInset),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _BrandLockup(),
                    const SizedBox(height: 26),
                    GlassCard(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                      radius: 24,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  color: AppColors.brandSoftBg,
                                  border: Border.all(color: AppColors.brand.withValues(alpha: 0.3)),
                                ),
                                child: Icon(
                                  Icons.link_rounded,
                                  size: 22,
                                  color: AppColors.brandSoft,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Sign in to your terminal', style: AppText.h2),
                                    SizedBox(height: 3),
                                    Text(
                                      'Access is limited to allowlisted Discord accounts.',
                                      style: AppText.small,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          if (expired) ...[
                            const NoticeBanner(
                              message: 'Your session expired. Sign in again to continue.',
                              color: AppColors.warn,
                              icon: Icons.lock_clock_rounded,
                            ),
                            const SizedBox(height: 14),
                          ],
                          if (_actionError != null) ...[
                            NoticeBanner(
                              message: _actionError!,
                              color: AppColors.down,
                              icon: Icons.error_outline_rounded,
                            ),
                            const SizedBox(height: 14),
                          ],
                          _buildAuthBody(),
                          const SizedBox(height: 18),
                          const _TrustRow(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _ServerRow(
                      url: auth.baseUrl,
                      isDefault: auth.baseUrlOverride == null,
                      onEdit: _openServerSettings,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'GuardRails never stores your Discord password. Sessions are signed by your own server.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Manrope',
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        height: 1.45,
                        color: AppColors.inkMute,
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

  Widget _buildAuthBody() {
    if (_loadingConfig) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(height: 10),
            Text('Checking server sign-in configuration…', style: AppText.small),
          ],
        ),
      );
    }

    if (_configError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoticeBanner(
            message: _configError!,
            color: AppColors.down,
            icon: Icons.cloud_off_rounded,
          ),
          const SizedBox(height: 12),
          GhostButton(
            label: 'Retry connection',
            icon: Icons.refresh_rounded,
            onPressed: _loadConfig,
          ),
        ],
      );
    }

    final cfg = _config;
    if (cfg == null || !cfg.configured) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NoticeBanner(
            message: 'Discord sign-in is not configured on this server yet.',
            color: AppColors.warn,
            icon: Icons.warning_amber_rounded,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.glass,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Server setup required', style: AppText.label),
                const SizedBox(height: 6),
                Text(
                  'Add these variables to the GuardRails backend environment, restart it, then retry:',
                  style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.45),
                ),
                const SizedBox(height: 9),
                for (final key in const [
                  'MOBILE_DISCORD_CLIENT_ID',
                  'MOBILE_DISCORD_CLIENT_SECRET',
                  'MOBILE_DISCORD_ALLOWED_USERS',
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      key,
                      style: AppText.monoSmall.copyWith(color: AppColors.brandSoft),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  'Redirect URI: https://<your-backend>/api/mobile/auth/discord/callback',
                  style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GhostButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            onPressed: _loadConfig,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DiscordButton(
          busy: _openingDiscord,
          onPressed: _openingDiscord ? null : _startDiscord,
        ),
        const SizedBox(height: 10),
        Text(
          'You will be sent to Discord to authorise GuardRails, then returned to the app automatically.',
          textAlign: TextAlign.center,
          style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.45),
        ),
      ],
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: AppGradients.brandMark,
            border: Border.all(color: const Color(0x47A0AFFF)),
            boxShadow: [
              BoxShadow(
                color: AppColors.brandDeep.withValues(alpha: 0.35),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: const Center(
            child: Icon(
              Icons.verified_user_rounded,
              size: 32,
              color: AppColors.inkStrong,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'GuardRails',
          style: TextStyle(
            fontFamily: 'Manrope',
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.1,
            height: 1.05,
            color: AppColors.inkStrong,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          "Discipline you can't argue with.",
          style: AppText.bodySoft.copyWith(
            fontSize: 13.5,
            color: AppColors.inkSoft.withValues(alpha: 0.9),
          ),
        ),
      ],
    );
  }
}

class _DiscordButton extends StatelessWidget {
  const _DiscordButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onPressed : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: enabled ? 1 : 0.65,
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF6577FF), Color(0xFF4753E8)],
              ),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: const Color(0xFF5865F2).withValues(alpha: 0.4),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy)
                  const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                else
                  const Icon(Icons.forum_rounded, size: 20, color: Colors.white),
                const SizedBox(width: 10),
                const Text(
                  'Continue with Discord',
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.15,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrustRow extends StatelessWidget {
  const _TrustRow();

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.verified_user_outlined, 'Discord allowlist'),
      (Icons.phone_android_rounded, 'Device-bound session'),
      (Icons.lock_outline_rounded, 'Hard risk limits'),
    ];
    return Row(
      children: [
        for (final item in items)
          Expanded(
            child: Column(
              children: [
                Icon(item.$1, size: 17, color: AppColors.inkSoft),
                const SizedBox(height: 5),
                Text(
                  item.$2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    color: AppColors.inkMute,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ServerRow extends StatelessWidget {
  const _ServerRow({required this.url, required this.isDefault, required this.onEdit});

  final String url;
  final bool isDefault;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final host = Uri.tryParse(url)?.host ?? url;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onEdit,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: AppColors.glass,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: AppColors.teal,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDefault ? 'DEFAULT SERVER' : 'CUSTOM SERVER',
                      style: AppText.micro,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      host.isEmpty ? url : host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.mono.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Text('Change', style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.brandSoft,
              )),
              const SizedBox(width: 2),
              const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.brandSoft),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerSettingsSheet extends StatefulWidget {
  const _ServerSettingsSheet({required this.current});

  final String current;

  @override
  State<_ServerSettingsSheet> createState() => _ServerSettingsSheetState();
}

class _ServerSettingsSheetState extends State<_ServerSettingsSheet> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.current == kDefaultBackend ? '' : widget.current,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      Navigator.of(context).pop('');
      return;
    }
    var value = raw;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      setState(() => _error = 'Enter a valid URL, for example https://guardrails.example.com');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0D1422),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: AppColors.lineStrong)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
              const SizedBox(height: 16),
              const Text('GuardRails server', style: AppText.h2),
              const SizedBox(height: 6),
              Text(
                'Use the built-in default, or point the app at your own GuardRails backend.',
                style: AppText.bodySoft.copyWith(height: 1.45),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                style: AppText.mono.copyWith(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Server URL',
                  hintText: kDefaultBackend,
                  errorText: _error,
                  prefixIcon: const Icon(Icons.public_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Leave blank to use $kDefaultBackend. Changing the server signs you out.',
                style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.4),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: GhostButton(
                      label: 'Use default',
                      onPressed: () => Navigator.of(context).pop(''),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: 'Save server',
                      height: 44,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
