import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/models/models.dart';

void main() {
  group('coercion helpers', () {
    test('asDouble', () {
      expect(asDouble(1), 1.0);
      expect(asDouble('2.5'), 2.5);
      expect(asDouble('nope', 7), 7);
      expect(asDouble(null, 3), 3);
    });

    test('asDoubleOrNull', () {
      expect(asDoubleOrNull(null), isNull);
      expect(asDoubleOrNull(''), isNull);
      expect(asDoubleOrNull('1.25'), 1.25);
      expect(asDoubleOrNull(double.infinity), isNull);
      expect(asDoubleOrNull(4), 4.0);
    });

    test('asInt / asBool / asString', () {
      expect(asInt('12'), 12);
      expect(asInt(3.9), 3);
      expect(asInt(null, 5), 5);
      expect(asBool(true), isTrue);
      expect(asBool('true'), isTrue);
      expect(asBool('0'), isFalse);
      expect(asBool(null, true), isTrue);
      expect(asString(null, 'x'), 'x');
      expect(asString(12), '12');
    });
  });

  group('Account', () {
    test('parses payload and derives flags', () {
      final acc = Account.fromJson({
        'login': '10000003',
        'platform': 'ctrader',
        'phase': 'funded',
        'balance': '10000.50',
        'equity': 10120.25,
        'margin': 250,
        'free_margin': 9870.25,
        'blocked': false,
        'market_closed': false,
        'read_only': false,
        'risk_pct': 1,
        'max_positions': 3,
        'positions': 1,
        'pending': 2,
        'symbols': ['EURUSD', 'XAUUSD', ''],
      });
      expect(acc.login, '10000003');
      expect(acc.displayName, '10000003');
      expect(acc.isCtrader, isTrue);
      expect(acc.phaseLabel, 'FUNDED');
      expect(acc.platformLabel, 'CTRADER');
      expect(acc.balance, 10000.5);
      expect(acc.equity, 10120.25);
      expect(acc.symbols, ['EURUSD', 'XAUUSD']);
      expect(acc.canTrade, isTrue);
    });

    test('read-only, blocked and market-closed block trading', () {
      Account base({bool ro = false, bool blocked = false, bool closed = false}) =>
          Account.fromJson({
            'login': '1',
            'platform': 'mt5',
            'read_only': ro,
            'blocked': blocked,
            'market_closed': closed,
          });
      expect(base(ro: true).canTrade, isFalse);
      expect(base(blocked: true).canTrade, isFalse);
      expect(base(closed: true).canTrade, isFalse);
      expect(base().phaseLabel, 'NO PHASE');
      expect(base().displayName, '1');
    });

    test('environment defaults to live unless explicitly demo', () {
      Account make(Map<String, dynamic> extra) =>
          Account.fromJson({'login': '1', 'platform': 'ctrader', ...extra});
      final demo = make({'environment': 'demo'});
      final live = make({'environment': 'live'});
      final legacy = make({});
      expect(demo.environment, 'demo');
      expect(demo.isDemo, isTrue);
      expect(demo.isLiveAccount, isFalse);
      expect(live.isLiveAccount, isTrue);
      // Older backends and MT5 accounts have no environment flag; treat them
      // as live so confirmation is never silently skipped.
      expect(legacy.environment, 'live');
      expect(legacy.isLiveAccount, isTrue);
      expect(make({'environment': 'LIVE'}).environment, 'live');
      expect(make({'environment': ''}).environment, 'live');
    });
  });

  group('Position / PendingOrder', () {
    test('position side and protection fields', () {
      final p = Position.fromJson({
        'ticket': '101',
        'symbol': 'EURUSD',
        'type': 'buy',
        'volume': 0.25,
        'open_price': 1.1,
        'current': 1.102,
        'profit': 50,
        'sl': 1.095,
        'tp': 0,
      });
      expect(p.isBuy, isTrue);
      expect(p.type, 'BUY');
      expect(p.sl, 1.095);
      expect(p.tp, 0);
    });

    test('pending order labels', () {
      PendingOrder make(String type) => PendingOrder.fromJson({
            'ticket': '5',
            'symbol': 'XAUUSD',
            'type': type,
            'price': 2400,
          });
      expect(make('BUY_LIMIT').label, 'Buy Limit');
      expect(make('SELL_STOP').label, 'Sell Stop');
      expect(make('BUY_STOP').isBuy, isTrue);
      expect(make('SELL_LIMIT').isBuy, isFalse);
      expect(make('BUY_LIMIT').sl, isNull);
    });
  });

  group('AuthSession', () {
    test('round-trips and expires', () {
      final future = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
      final s = AuthSession.fromJson({
        'token': 'tok',
        'expires_at': future,
        'user': {'id': '1', 'username': 'trader', 'global_name': 'Jo'},
      });
      expect(s.isExpired, isFalse);
      expect(s.user!.displayName, 'Jo');
      expect(s.toJson()['user']['username'], 'trader');

      final expired = AuthSession.fromJson({'token': 'x', 'expires_at': 1});
      expect(expired.isExpired, isTrue);
      final legacy = AuthSession.fromJson({'token': 'x', 'legacy': true, 'expires_at': 1});
      expect(legacy.isExpired, isFalse);
      expect(legacy.user, isNull);
    });
  });

  group('OrderDraft', () {
    test('default TP is 3.25R on the correct side', () {
      final buy = OrderDraft(type: ChartOrderType.buyLimit, entry: 1.1, sl: 1.09, tp: 0);
      buy.applyDefaultTp();
      expect(buy.tp, closeTo(1.1 + 0.01 * kRiskRewardRatio, 1e-9));
      expect(buy.tpManual, isFalse);

      final sell = OrderDraft(type: ChartOrderType.sellStop, entry: 1.1, sl: 1.11, tp: 0);
      sell.applyDefaultTp();
      expect(sell.tp, closeTo(1.1 - 0.01 * kRiskRewardRatio, 1e-9));
    });

    test('manual TP is preserved until reset', () {
      final d = OrderDraft(type: ChartOrderType.buyLimit, entry: 1.1, sl: 1.09, tp: 0);
      d.tpManual = true;
      d.tp = 1.1500;
      d.recomputeTpIfAuto();
      expect(d.tp, 1.1500);
      d.tpManual = false;
      d.recomputeTpIfAuto();
      expect(d.tp, closeTo(1.1325, 1e-9));
    });
  });

  test('chart timeframes drop 3 min and 5 min', () {
    expect(kTimeframes, ['M15', 'M30', 'H1', 'H4', 'D1']);
    expect(kTimeframes.contains('M3'), isFalse);
    expect(kTimeframes.contains('M5'), isFalse);
  });
}
