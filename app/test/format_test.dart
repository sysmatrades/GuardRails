import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/core/format.dart';

void main() {
  group('priceDigits', () {
    test('metals and JPY pairs have fixed precision', () {
      expect(priceDigits('XAUUSD', 2412.5), 2);
      expect(priceDigits('GOLD', 2400), 2);
      expect(priceDigits('XAGUSD', 30.5), 3);
      expect(priceDigits('USDJPY', 150.123), 3);
    });

    test('index symbols use one decimal', () {
      expect(priceDigits('US100', 19000.5), 1);
      expect(priceDigits('GER40', 18500), 1);
      expect(priceDigits('US30', 39000), 1);
    });

    test('FX majors infer from price level', () {
      expect(priceDigits('EURUSD', 1.10047), 5);
      expect(priceDigits('GBPUSD', 1.27), 5);
    });
  });

  group('formatters', () {
    test('formatPrice handles null and rounding', () {
      expect(formatPrice(null, 'EURUSD'), '—');
      expect(formatPrice(double.nan, 'EURUSD'), '—');
      expect(formatPrice(1.10047, 'EURUSD'), '1.10047');
      expect(formatPrice(1.10047, 'EURUSD', digits: 3), '1.100');
      expect(formatPrice(2412.5, 'XAUUSD'), '2412.50');
    });

    test('formatMoney and formatSigned', () {
      expect(formatMoney(1234.5), '1,234.50');
      expect(formatMoney(-1234.5), '-1,234.50');
      expect(formatSigned(12.3), '+12.30');
      expect(formatSigned(-12.3), '-12.30');
      expect(formatSigned(0), '0.00');
      expect(formatSigned(null), '—');
    });

    test('formatSpreadPoints', () {
      expect(formatSpreadPoints(1.1000, 1.10012, 5), '12');
      expect(formatSpreadPoints(1.1000, 1.10012, 3), '0');
      expect(formatSpreadPoints(null, 1.1, 5), '—');
      expect(formatSpreadPoints(1.5, 1.4, 5), '10,000');
    });

    test('volume, points and pips', () {
      expect(formatVolume(0.5), '0.50');
      expect(formatVolume('1'), '1.00');
      expect(formatVolume(null), '—');
      expect(formatVolume('abc'), 'abc');
      expect(digitsToPips(-0.00125, 5), 125);
      expect(formatPoints(0.00125, 5), '125 pts');
      expect(formatPoints(0.0125, 3), '13 pts');
    });

    test('formatRelative', () {
      expect(formatRelative(0), 'never');
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(formatRelative(now - 2), 'just now');
      expect(formatRelative(now - 30), '30s ago');
      expect(formatRelative(now - 300), '5m ago');
      expect(formatRelative(now - 7200), '2h ago');
      expect(formatRelative(now - 3 * 86400), '3d ago');
    });
  });

  group('account helpers', () {
    test('accountMeta', () {
      expect(accountMeta('10000003', 'ctrader', 'funded', 1), '10000003 · CTRADER · FUNDED · 1%');
      expect(accountMeta('123', 'mt5', null, 0), '123 · MT5 · NO PHASE · —');
      expect(accountMeta('123', 'mt5', 'challenge', 0.75), '123 · MT5 · CHALLENGE · 0.75%');
    });

    test('initialsFor prefers name initials then login tail', () {
      expect(initialsFor('Alex Morgan', '10000003'), 'AM');
      expect(initialsFor('  alex   morgan ', ''), 'AM');
      expect(initialsFor('trader', ''), 'TR');
      expect(initialsFor('', '1234'), '1234');
      expect(initialsFor('', '10000003'), '0003');
    });

    test('discordAvatarUrl', () {
      expect(discordAvatarUrl('', 'abc'), '');
      expect(discordAvatarUrl('1', ''), '');
      expect(
        discordAvatarUrl('42', 'hash'),
        'https://cdn.discordapp.com/avatars/42/hash.png?size=160',
      );
    });
  });

  group('chart axis time', () {
    test('adapts to timeframe', () {
      final dt = DateTime(2026, 3, 7, 14, 5);
      expect(formatAxisTime(dt, 'M15'), '14:05');
      expect(formatAxisTime(dt, 'D1'), 'Mar 7');
      expect(formatAxisTime(dt, 'H4'), '14:05');
      expect(formatAxisTime(DateTime(2026, 3, 7, 0, 0), 'H4'), 'Mar 7');
    });
  });
}
