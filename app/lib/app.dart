import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/api_client.dart';
import 'core/theme.dart';
import 'screens/lock_screen.dart';
import 'screens/login_screen.dart';
import 'screens/pin_setup.dart';
import 'screens/home_shell.dart';
import 'screens/settings_sheet.dart' show kLockOnResumeKey;
import 'state/app_controller.dart';
import 'state/auth_controller.dart';
import 'state/chart_controller.dart';
import 'state/security_controller.dart';
import 'widgets/feedback.dart';
import 'widgets/glass.dart';

/// Set once the operator has answered the "set up app lock" prompt so it is
/// only shown after the first sign-in on a device.
const String kPinPromptedKey = 'guardrails.pinPrompted';

class GuardRailsApp extends StatelessWidget {
  const GuardRailsApp({
    super.key,
    required this.auth,
    required this.security,
    required this.chart,
    required this.app,
  });

  final AuthController auth;
  final SecurityController security;
  final ChartController chart;
  final AppController app;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<SecurityController>.value(value: security),
        ChangeNotifierProvider<ChartController>.value(value: chart),
        ChangeNotifierProvider<AppController>.value(value: app),
      ],
      child: MaterialApp(
        title: 'GuardRails',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        home: const AuthGate(),
      ),
    );
  }
}

/// Decides which top-level surface to show: splash while restoring the session,
/// Discord login, PIN/biometric lock, PIN onboarding, or the terminal itself.
/// Also owns the OAuth deep-link listener and lifecycle auto-lock.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  final AppLinks _links = AppLinks();
  StreamSubscription<Uri>? _linkSub;
  bool _exchanging = false;
  bool _handlingUri = false;
  String? _lastTicket;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _linkSub = _links.uriLinkStream.listen(
      _onUri,
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Deep link: guardrails://auth?ticket=...
  // -------------------------------------------------------------------------

  void _onUri(Uri uri) {
    if (!mounted || _handlingUri) return;
    final scheme = uri.scheme.toLowerCase();
    // Only custom-scheme callbacks (guardrails://auth?ticket=...) are accepted;
    // http(s) links are ordinary web pages, never login callbacks.
    if (scheme == 'http' || scheme == 'https' || scheme.isEmpty) return;
    if (uri.host.toLowerCase() != 'auth') return;
    final ticket = (uri.queryParameters['ticket'] ?? '').trim();
    if (ticket.isEmpty) return;
    _handlingUri = true;
    unawaited(_exchangeTicket(ticket).whenComplete(() => _handlingUri = false));
  }

  Future<void> _exchangeTicket(String ticket) async {
    if (_exchanging) return;
    if (ticket == _lastTicket) return;
    _lastTicket = ticket;
    final auth = context.read<AuthController>();
    setState(() => _exchanging = true);
    try {
      await auth.completeLogin(ticket);
      if (!mounted) return;
      showToast(context, 'Signed in with Discord.', kind: ToastKind.success);
    } on ApiException catch (e) {
      if (!mounted) return;
      showToast(context, e.message, kind: ToastKind.error);
    } catch (_) {
      if (!mounted) return;
      showToast(
        context,
        'Could not finish Discord sign-in. Return to the app and try again.',
        kind: ToastKind.error,
      );
    } finally {
      if (mounted) {
        setState(() => _exchanging = false);
      } else {
        _exchanging = false;
      }
    }
  }

  // -------------------------------------------------------------------------
  // Lifecycle: lock + pause polling in the background
  // -------------------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final auth = context.read<AuthController>();
    final sec = context.read<SecurityController>();
    final app = context.read<AppController>();

    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (!auth.isSignedIn) return;
      // An in-app biometric/device-credential prompt briefly pauses the
      // activity; don't treat that as leaving the app and lock behind it.
      if (sec.lockEnabled && !sec.authenticating && (auth.prefs?.getBool(kLockOnResumeKey) ?? true)) {
        sec.lockNow();
      }
      app.pausePolling();
    } else if (state == AppLifecycleState.resumed) {
      if (!auth.isSignedIn) return;
      if (sec.locked) {
        app.pausePolling();
      } else {
        app.resumePolling();
      }
    }
  }

  // -------------------------------------------------------------------------
  // PIN onboarding / lock setup
  // -------------------------------------------------------------------------

  Future<void> _enableLock(String pin) async {
    final sec = context.read<SecurityController>();
    final auth = context.read<AuthController>();
    await sec.setPin(pin);
    await sec.setLockEnabled(true);
    await auth.prefs?.setBool(kPinPromptedKey, true);
    final prefs = auth.prefs;
    if (prefs != null && !prefs.containsKey(kLockOnResumeKey)) {
      await prefs.setBool(kLockOnResumeKey, true);
    }
    if (!mounted) return;
    showToast(context, 'App lock enabled.', kind: ToastKind.success);
    setState(() {});
  }

  Future<void> _skipPin() async {
    final auth = context.read<AuthController>();
    await auth.prefs?.setBool(kPinPromptedKey, true);
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final sec = context.watch<SecurityController>();
    final app = context.watch<AppController>();

    // Keep polling suspended while the lock screen covers the terminal, and
    // bring it back the moment the operator unlocks.
    if (auth.isSignedIn && !sec.locked && app.pollingPaused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final a = context.read<AppController>();
        if (a.pollingPaused) a.resumePolling();
      });
    }

    final Widget child;
    if (auth.status == AuthStatus.loading) {
      child = const _SplashScreen();
    } else if (!auth.isSignedIn) {
      child = Stack(
        fit: StackFit.expand,
        children: [
          const LoginScreen(),
          if (_exchanging) const _ExchangingOverlay(),
        ],
      );
    } else if (sec.locked) {
      child = const LockScreen();
    } else {
      final prompted = auth.prefs?.getBool(kPinPromptedKey) ?? false;
      if (!sec.lockEnabled && !prompted) {
        child = PinSetupScreen(onDone: _enableLock, onSkip: _skipPin);
      } else {
        child = const HomeShell();
      }
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(
        key: ValueKey<String>(
          auth.status == AuthStatus.loading
              ? 'splash'
              : (!auth.isSignedIn
                  ? 'login'
                  : (sec.locked
                      ? 'lock'
                      : ((!sec.lockEnabled && !(auth.prefs?.getBool(kPinPromptedKey) ?? false))
                          ? 'pin-setup'
                          : 'home'))),
        ),
        child: child,
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AmbientBackdrop(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: AppGradients.brandMark,
                  border: Border.all(color: const Color(0x47A0AFFF)),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.brandDeep.withValues(alpha: 0.35),
                      blurRadius: 34,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: const Icon(Icons.shield_rounded, size: 36, color: AppColors.inkStrong),
              ),
              const SizedBox(height: 20),
              const Text(
                'GUARDRAILS',
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4.2,
                  color: AppColors.inkStrong,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Trading terminal',
                style: AppText.small.copyWith(letterSpacing: 0.4, color: AppColors.inkMute),
              ),
              const SizedBox(height: 26),
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExchangingOverlay extends StatelessWidget {
  const _ExchangingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.62),
      child: Center(
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          decoration: BoxDecoration(
            color: const Color(0xFF101827),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.lineStrong),
            boxShadow: const [
              BoxShadow(color: Color(0xAA000000), blurRadius: 30, offset: Offset(0, 12)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              const SizedBox(height: 14),
              const Text('Finishing Discord sign-in…', style: AppText.label),
              const SizedBox(height: 4),
              Text(
                'Exchanging your one-time ticket for a secure session.',
                textAlign: TextAlign.center,
                style: AppText.small.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
