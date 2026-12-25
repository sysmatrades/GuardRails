import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'state/app_controller.dart';
import 'state/auth_controller.dart';
import 'state/chart_controller.dart';
import 'state/security_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFF070B13),
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final auth = AuthController();
  final security = SecurityController(auth);
  final chart = ChartController();
  final app = AppController(auth: auth, chart: chart);

  // Restore the stored session first so listeners (security lock + app polling)
  // bind to the right state, then finish loading the PIN and biometric support.
  await auth.init();
  await security.init();

  runApp(
    GuardRailsApp(
      auth: auth,
      security: security,
      chart: chart,
      app: app,
    ),
  );
}
