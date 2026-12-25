import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/core/api_client.dart';
import 'package:guardrails/core/theme.dart';
import 'package:guardrails/models/models.dart';
import 'package:guardrails/screens/history_screen.dart';
import 'package:guardrails/screens/positions_screen.dart';
import 'package:guardrails/state/app_controller.dart';
import 'package:guardrails/state/auth_controller.dart';
import 'package:guardrails/state/chart_controller.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

http.Response _json(Object payload, {int status = 200}) =>
    http.Response(jsonEncode(payload), status, headers: _jsonHeaders);

Map<String, dynamic> _accountJson({bool readOnly = false}) => {
      'login': '12345',
      'platform': 'ctrader',
      'environment': 'demo',
      'phase': 'funded',
      'display_name': 'Demo Account',
      'server': 'Demo server',
      'instance_status': 'ok',
      'balance': 10000,
      'equity': 10100,
      'margin': 100,
      'free_margin': 10000,
      'blocked': false,
      'market_closed': false,
      'read_only': readOnly,
      'risk_pct': 0.5,
      'max_positions': 3,
      'positions': 1,
      'pending': 0,
      'symbols': ['EURUSD'],
      'last_report_ts': 1700000000,
    };

Map<String, dynamic> _positionJson({
  String ticket = '77',
  double current = 1.105,
  double? sl = 1.09,
}) =>
    {
      'ticket': ticket,
      'symbol': 'EURUSD',
      'type': 'BUY',
      'volume': 0.10,
      'open_price': 1.10,
      'current': current,
      'profit': 50,
      'sl': sl,
      'tp': 1.12,
    };

Account _account({bool readOnly = false}) => Account(
      login: '12345',
      platform: 'ctrader',
      environment: 'demo',
      phase: 'funded',
      displayName: 'Demo Account',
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
      maxPositions: 3,
      positions: 1,
      pending: 0,
      symbols: const ['EURUSD'],
      lastReportTs: 1700000000,
    );

Position _position({String ticket = '77'}) => Position(
      ticket: ticket,
      symbol: 'EURUSD',
      type: 'BUY',
      volume: 0.10,
      openPrice: 1.10,
      current: 1.105,
      profit: 50,
      sl: 1.09,
      tp: 1.12,
    );

Future<AuthController> _signedOutAuth(MockClient client) async {
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({});
  final auth = AuthController(
    apiClient: ApiClient(baseUrl: 'https://test.local', httpClient: client),
  );
  await auth.init();
  return auth;
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for async state');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ApiClient.breakevenPosition', () {
    test('posts account and ticket to the dedicated endpoint', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return _json({
          'ok': true,
          'message': 'Breakeven queued for ticket 77',
          'queued': true,
        });
      });
      final api = ApiClient(baseUrl: 'https://guardrails.example/', httpClient: client)
        ..token = 'secret-token';

      final result = await api.breakevenPosition('12345', '77');

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://guardrails.example/api/mobile/trade/breakeven');
      expect(captured.headers['authorization'], 'Bearer secret-token');
      expect(captured.headers['content-type'], startsWith('application/json'));
      expect(jsonDecode(captured.body), {'account': '12345', 'ticket': '77'});
      expect(result.ok, isTrue);
      expect(result.confirmed, isTrue);
      expect(result.queued, isTrue);
      expect(result.message, 'Breakeven queued for ticket 77');
      api.close();
    });

    test('surfaces the backend error detail', () async {
      final client = MockClient((request) async => _json({'detail': 'Ticket required'}, status: 400));
      final api = ApiClient(baseUrl: 'https://guardrails.example', httpClient: client);

      await expectLater(
        api.breakevenPosition('12345', '77'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Ticket required')),
      );
      api.close();
    });
  });

  group('AppController.breakevenPosition', () {
    test('tracks busy state, blocks duplicate taps and posts the selected account', () async {
      final requests = <http.Request>[];
      final gate = Completer<http.Response>();
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/mobile/trade/breakeven') {
          return gate.future;
        }
        return _json({});
      });
      final auth = await _signedOutAuth(client);
      final chart = ChartController();
      final app = AppController(auth: auth, chart: chart)
        ..accountsLoaded = true
        ..accounts = [_account()]
        ..selectedAccount = '12345'
        ..positions = [_position()];
      addTearDown(() {
        app.dispose();
        chart.dispose();
        auth.dispose();
      });
      var notifications = 0;
      app.addListener(() => notifications++);

      final pending = app.breakevenPosition('77');
      expect(app.busyBreakevenTicket, '77');
      expect(notifications, greaterThanOrEqualTo(1));
      await pumpEventQueue();

      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/api/mobile/trade/breakeven');
      expect(jsonDecode(requests.single.body), {'account': '12345', 'ticket': '77'});

      // A second tap while the first is in flight is ignored.
      final duplicate = await app.breakevenPosition('88');
      expect(duplicate.ok, isFalse);
      expect(duplicate.message, isEmpty);
      expect(app.busyBreakevenTicket, '77');
      expect(requests, hasLength(1));

      gate.complete(_json({
        'ok': true,
        'message': 'Breakeven queued for ticket 77',
        'queued': true,
      }));
      final result = await pending;
      await pumpEventQueue();

      expect(result.ok, isTrue);
      expect(result.confirmed, isTrue);
      expect(result.message, 'Breakeven queued for ticket 77');
      expect(app.busyBreakevenTicket, isNull);
    });

    test('clears busy state and rethrows when the request fails', () async {
      final client = MockClient((request) async => _json({'detail': 'Read-only account'}, status: 403));
      final auth = await _signedOutAuth(client);
      final chart = ChartController();
      final app = AppController(auth: auth, chart: chart)
        ..accountsLoaded = true
        ..accounts = [_account(readOnly: true)]
        ..selectedAccount = '12345';
      addTearDown(() {
        app.dispose();
        chart.dispose();
        auth.dispose();
      });

      await expectLater(
        app.breakevenPosition('77'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Read-only account')),
      );
      expect(app.busyBreakevenTicket, isNull);
    });

    test('refreshes positions after a breakeven command is queued', () async {
      var current = 1.105;
      final breakevenBodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/mobile/auth/exchange') {
          return _json({
            'token': 'test-token',
            'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
            'user': null,
            'legacy': false,
          });
        }
        if (path == '/api/mobile/me') {
          return _json({'user': null, 'legacy': false});
        }
        if (path == '/api/mobile/accounts') {
          return _json({
            'accounts': [_accountJson()],
            'read_only_accounts': [],
            'trade_accounts': ['12345'],
          });
        }
        if (path == '/api/mobile/positions') {
          return _json({
            'account': '12345',
            'positions': [_positionJson(current: current)],
            'pending': [],
            'blocked': false,
            'read_only': false,
          });
        }
        if (path == '/api/mobile/trade/breakeven') {
          breakevenBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          current = 1.1065;
          return _json({
            'ok': true,
            'message': 'Breakeven queued for ticket 77',
            'queued': true,
          });
        }
        if (path == '/api/mobile/candles' || path == '/api/mobile/quotes') {
          return _json({});
        }
        return _json({});
      });
      final auth = await _signedOutAuth(client);
      final chart = ChartController();
      final app = AppController(auth: auth, chart: chart);
      addTearDown(() {
        app.dispose();
        chart.dispose();
        auth.dispose();
      });

      await auth.completeLogin('one-time-ticket');
      await _waitFor(() => app.accountsLoaded && app.positions.isNotEmpty);
      expect(app.selectedAccount, '12345');
      expect(app.positions.single.current, 1.105);

      final result = await app.breakevenPosition('77');
      expect(result.ok, isTrue);
      expect(breakevenBodies, [
        {'account': '12345', 'ticket': '77'},
      ]);
      expect(app.busyBreakevenTicket, isNull);

      // The delayed refresh replaces the stale position snapshot.
      await _waitFor(() => app.positions.isNotEmpty && app.positions.first.current == 1.1065);
    });
  });

  group('PositionsScreen breakeven confirmation', () {
    testWidgets('requires confirmation before queueing and cancelling sends nothing', (tester) async {
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/mobile/trade/breakeven') {
          return _json({
            'ok': true,
            'message': 'Breakeven queued for ticket 77',
            'queued': true,
          });
        }
        return _json({});
      });
      final auth = await _signedOutAuth(client);
      final chart = ChartController();
      final app = AppController(auth: auth, chart: chart)
        ..accountsLoaded = true
        ..accounts = [_account()]
        ..selectedAccount = '12345'
        ..positions = [_position()];
      addTearDown(() {
        app.dispose();
        chart.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: app,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Scaffold(body: PositionsScreen()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Breakeven'), findsOneWidget);
      await tester.tap(find.text('Breakeven'));
      await tester.pumpAndSettle();

      expect(find.text('Move stop to breakeven for EURUSD?'), findsOneWidget);
      expect(find.textContaining('cost-adjusted breakeven'), findsOneWidget);
      expect(requests, isEmpty);
      expect(app.busyBreakevenTicket, isNull);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Move stop to breakeven for EURUSD?'), findsNothing);
      expect(requests, isEmpty);

      await tester.tap(find.text('Breakeven'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to breakeven'));
      await tester.pumpAndSettle();

      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/api/mobile/trade/breakeven');
      expect(jsonDecode(requests.single.body), {'account': '12345', 'ticket': '77'});
      expect(find.text('Breakeven queued for ticket 77'), findsOneWidget);
      expect(app.busyBreakevenTicket, isNull);

      // Drain the snackbar and delayed position-refresh timers.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });

  group('HistoryScreen reason labels', () {
    testWidgets('labels breakeven/stop/take exits explicitly without substring false positives', (tester) async {
      tester.view.physicalSize = const Size(500, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final auth = AuthController();
      final chart = ChartController();
      final app = AppController(auth: auth, chart: chart)
        ..accountsLoaded = true
        ..accounts = [_account()]
        ..selectedAccount = '12345'
        ..history = [
          for (final entry in [
            ('BE', '1'),
            ('BREAKEVEN', '2'),
            ('break_even', '3'),
            ('SL', '4'),
            ('TP', '5'),
            ('EA', '6'),
            ('BEAR', '7'),
            ('MANUAL', '8'),
            ('', '9'),
          ])
            TradeHistoryItem(
              time: 1700000000,
              symbol: 'EURUSD',
              ticket: entry.$2,
              reason: entry.$1,
              volume: '0.10',
              profit: entry.$1 == 'TP' ? 25 : 0,
              source: 'bot',
            ),
        ];
      addTearDown(() {
        app.dispose();
        chart.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: app,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Scaffold(body: HistoryScreen()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Breakeven exit · #1'), findsOneWidget);
      expect(find.text('Breakeven exit · #2'), findsOneWidget);
      expect(find.text('Breakeven exit · #3'), findsOneWidget);
      expect(find.text('Stop loss · #4'), findsOneWidget);
      expect(find.text('Take profit · #5'), findsOneWidget);
      expect(find.text('EA · #6'), findsOneWidget);
      // A reason merely containing "be" must not be labelled breakeven.
      expect(find.text('BEAR · #7'), findsOneWidget);
      expect(find.text('Closed manually · #8'), findsOneWidget);
      expect(find.text('Closed trade · #9'), findsOneWidget);
      expect(find.textContaining('Breakeven exit'), findsNWidgets(3));
    });
  });
}
