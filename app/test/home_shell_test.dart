import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/chart/candle_chart.dart';
import 'package:guardrails/core/theme.dart';
import 'package:guardrails/models/models.dart';
import 'package:guardrails/screens/home_shell.dart';
import 'package:guardrails/screens/profile_screen.dart';
import 'package:guardrails/state/app_controller.dart';
import 'package:guardrails/state/auth_controller.dart';
import 'package:guardrails/state/chart_controller.dart';
import 'package:guardrails/state/security_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Account _account({bool readOnly = false, String login = '12345', String displayName = 'Demo Account'}) => Account(
      login: login,
      platform: 'ctrader',
      environment: 'demo',
      phase: 'funded',
      displayName: displayName,
      server: 'Demo server',
      instanceStatus: 'ok',
      balance: 10000,
      equity: 10100,
      margin: 100,
      freeMargin: 10000,
      blocked: false,
      marketClosed: false,
      readOnly: readOnly,
      riskPct: 0.5,
      maxPositions: 5,
      positions: 0,
      pending: 0,
      symbols: const ['EURUSD'],
      lastReportTs: 1700000000,
    );

List<Candle> _candles() {
  final out = <Candle>[];
  const start = 1700000000;
  for (var i = 0; i < 60; i++) {
    final base = 1.1000 + i * 0.0002;
    out.add(Candle(
      time: start + i * 900,
      open: base,
      high: base + 0.0010,
      low: base - 0.0010,
      close: base + 0.0004,
      volume: 10,
    ));
  }
  return out;
}

Future<void> _pumpHome(
  WidgetTester tester,
  Size physical, {
  Account? account,
  List<Account>? accounts,
  String selected = '12345',
}) async {
  tester.view.physicalSize = physical;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final auth = AuthController();
  final security = SecurityController(auth);
  final chart = ChartController()
    ..symbol = 'EURUSD'
    ..candles = _candles()
    ..bid = 1.1120
    ..ask = 1.1122;
  final app = AppController(auth: auth, chart: chart)
    ..accountsLoaded = true
    ..accounts = accounts ?? [account ?? _account()]
    ..selectedAccount = selected;
  addTearDown(() {
    app.dispose();
    security.dispose();
    chart.dispose();
    auth.dispose();
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<SecurityController>.value(value: security),
        ChangeNotifierProvider<ChartController>.value(value: chart),
        ChangeNotifierProvider<AppController>.value(value: app),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const HomeShell(),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  Finder pageList() => find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.vertical,
      );

  testWidgets('tall chart workspace renders without a top bar and keeps the chart large', (tester) async {
    await _pumpHome(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);

    // No brand header or settings shortcut above the chart; they now live in
    // the Profile tab.
    expect(find.text('GUARDRAILS'), findsNothing);
    expect(find.textContaining('Trading terminal'), findsNothing);
    expect(find.byTooltip('Settings & security'), findsNothing);
    expect(find.text('No account'), findsNothing);

    // Bottom navigation keeps its wording and highlights only the active tab.
    expect(find.text('Chart'), findsOneWidget);
    expect(find.text('Positions'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.byIcon(Icons.candlestick_chart_rounded), findsOneWidget);
    expect(find.byIcon(Icons.candlestick_chart_outlined), findsNothing);
    expect(find.byIcon(Icons.layers_outlined), findsOneWidget);
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);

    // No page-level scroll view on tall screens (only the short horizontal
    // order-type strip inside the dock scrolls).
    expect(pageList(), findsNothing);
    final chart = find.byType(CandleChart);
    expect(chart, findsOneWidget);
    final size = tester.getSize(chart);
    expect(size.height, greaterThan(440));
    expect(size.width, greaterThan(330));

    // Timeframes live behind the compact toolbar; 3 min / 5 min are gone.
    expect(find.text('M15'), findsOneWidget);
    expect(find.text('M3'), findsNothing);
    expect(find.text('M5'), findsNothing);
  });

  testWidgets('Profile tab holds the account selector, security and settings', (tester) async {
    final primary = _account();
    final second = _account(login: '67890', displayName: 'Second Book');
    await _pumpHome(
      tester,
      const Size(390, 844),
      accounts: [primary, second],
      selected: '12345',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 4);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.byIcon(Icons.candlestick_chart_outlined), findsOneWidget);
    expect(find.text('ACCOUNTS'), findsOneWidget);
    expect(find.text('2 ACCOUNTS'), findsOneWidget);
    expect(find.text('Demo Account'), findsWidgets);
    expect(find.text('Second Book'), findsOneWidget);

    final app = Provider.of<AppController>(
      tester.element(find.byType(HomeShell)),
      listen: false,
    );
    await tester.tap(find.text('Second Book'));
    await tester.pump();
    expect(app.selectedAccount, '67890');
    expect(app.currentAccount?.displayName, 'Second Book');

    final profileScroll = find
        .descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(find.text('Set up app lock'), 140, scrollable: profileScroll);
    await tester.pump();
    expect(find.text('SECURITY'), findsOneWidget);
    expect(find.text('Set up app lock'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Sign out'), 140, scrollable: profileScroll);
    await tester.pump();
    expect(find.text('CONNECTION'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('tapping another bottom-nav tab moves the highlight off Chart', (tester) async {
    await _pumpHome(tester, const Size(390, 844));
    await tester.tap(find.text('Positions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byIcon(Icons.layers_rounded), findsOneWidget);
    expect(find.byIcon(Icons.layers_outlined), findsNothing);
    expect(find.byIcon(Icons.candlestick_chart_outlined), findsOneWidget);
    expect(find.byIcon(Icons.candlestick_chart_rounded), findsNothing);
    // The workspace switched as well.
    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 1);
    // Let any pending timers settle before the test ends.
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('chart touch locks a short-screen page scroll; release unlocks it', (tester) async {
    await _pumpHome(tester, const Size(390, 600));
    expect(tester.takeException(), isNull);
    final chart = find.byType(CandleChart);
    expect(chart, findsOneWidget);
    expect(pageList(), findsOneWidget);

    ScrollableState scrollable() => tester.state<ScrollableState>(
          find.descendant(of: pageList(), matching: find.byType(Scrollable)).first,
        );
    expect(scrollable().position.physics, isA<AlwaysScrollableScrollPhysics>());

    final gesture = await tester.startGesture(tester.getCenter(chart));
    await tester.pump();
    expect(scrollable().position.physics, isA<NeverScrollableScrollPhysics>());
    await gesture.up();
    await tester.pump();
    expect(scrollable().position.physics, isA<AlwaysScrollableScrollPhysics>());
    // Let the chart's double-tap recognizer time out before the test ends.
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('read-only banner still fits on a compact phone', (tester) async {
    await _pumpHome(tester, const Size(360, 640), account: _account(readOnly: true));
    expect(tester.takeException(), isNull);
    expect(find.byType(CandleChart), findsOneWidget);
    expect(find.textContaining('Read-only account'), findsOneWidget);
  });
}
