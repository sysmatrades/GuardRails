import 'dart:math' as math;

import 'package:intl/intl.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Decimal places for a price so FX (1.10047), JPY (150.123), gold (2412.55)
/// and indices (19000.5) all read cleanly.
int priceDigits(String symbol, double price) {
  final s = symbol.toUpperCase();
  if (s.contains('XAU') || s.contains('GOLD')) return 2;
  if (s.contains('XAG') || s.contains('SILVER')) return 3;
  if (s.contains('JPY')) return 3;
  if (RegExp(r'(US100|US30|US500|NAS|SPX|GER|DE40|UK100|FTSE|DJI|DOW)')
      .hasMatch(s)) {
    return 1;
  }
  if (!price.isFinite) return 5;
  final abs = price.abs();
  if (abs >= 100) return 2;
  if (abs >= 10) return 3;
  return 5;
}

String formatPrice(double? value, String symbol, {int? digits}) {
  if (value == null || !value.isFinite) return '—';
  final d = digits ?? priceDigits(symbol, value);
  return value.toStringAsFixed(d);
}

String formatMoney(double? value, {int digits = 2, bool sign = false}) {
  if (value == null || !value.isFinite) return '—';
  final fmt = NumberFormat('#,##0.${'0' * digits}');
  final text = fmt.format(value.abs());
  if (value < 0) return '-$text';
  return sign ? '+$text' : text;
}

String formatSigned(double? value, {int digits = 2}) {
  if (value == null || !value.isFinite) return '—';
  final text = formatMoney(value.abs(), digits: digits);
  if (value > 0) return '+$text';
  if (value < 0) return '-$text';
  return text;
}

String formatPercent(double? value, {int digits = 2, bool sign = true}) {
  if (value == null || !value.isFinite) return '—';
  final text = '${value.abs().toStringAsFixed(digits)}%';
  if (value > 0) return sign ? '+$text' : text;
  if (value < 0) return '-$text';
  return text;
}

String formatSpreadPoints(double? bid, double? ask, int digits) {
  if (bid == null || ask == null || !bid.isFinite || !ask.isFinite) return '—';
  final point = math.pow(10, -digits).toDouble();
  final pts = ((ask - bid).abs() / point).round();
  return NumberFormat('#,##0').format(pts);
}

String formatVolume(dynamic volume) {
  if (volume == null) return '—';
  final text = volume.toString();
  final n = double.tryParse(text);
  if (n == null) return text;
  return n.toStringAsFixed(2);
}

int digitsToPips(double distance, int digits) {
  final point = math.pow(10, -digits).toDouble();
  return (distance.abs() / point).round();
}

String formatPoints(double distance, int digits) {
  final pts = digitsToPips(distance, digits);
  return '${NumberFormat('#,##0').format(pts)} pts';
}

DateTime localTime(int utcSeconds) {
  return DateTime.fromMillisecondsSinceEpoch(utcSeconds * 1000);
}

String formatHistoryTime(int utcSeconds) {
  if (utcSeconds <= 0) return '—';
  final dt = localTime(utcSeconds);
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '${_months[dt.month - 1]} ${dt.day}, $hh:$mm';
}

String formatShortDate(DateTime dt) {
  return '${_months[dt.month - 1]} ${dt.day}';
}

String formatClock(DateTime dt) {
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Axis label for a candle timestamp, adapting to the chart timeframe.
String formatAxisTime(DateTime dt, String timeframe) {
  if (timeframe == 'D1') return formatShortDate(dt);
  if (timeframe == 'H4') {
    return dt.hour <= 4 ? formatShortDate(dt) : formatClock(dt);
  }
  return formatClock(dt);
}

String formatRelative(int utcSeconds) {
  if (utcSeconds <= 0) return 'never';
  final secs = DateTime.now().difference(localTime(utcSeconds)).inSeconds;
  if (secs < 5) return 'just now';
  if (secs < 60) return '${secs}s ago';
  if (secs < 3600) return '${secs ~/ 60}m ago';
  if (secs < 86400) return '${secs ~/ 3600}h ago';
  return '${secs ~/ 86400}d ago';
}

String accountMeta(String login, String platform, String? phase, double riskPct) {
  final p = (phase ?? 'no phase').toUpperCase();
  final risk = riskPct > 0 ? '${riskPct.toStringAsFixed(riskPct % 1 == 0 ? 0 : 2)}%' : '—';
  return '$login · ${platform.toUpperCase()} · $p · $risk';
}

String initialsFor(String name, String login) {
  final trimmed = name.trim();
  if (trimmed.isNotEmpty) {
    final parts = trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return trimmed.substring(0, math.min(2, trimmed.length)).toUpperCase();
  }
  if (login.length <= 4) return login.toUpperCase();
  return login.substring(login.length - 4);
}

String discordAvatarUrl(String id, String avatar) {
  if (id.isEmpty || avatar.isEmpty) return '';
  return 'https://cdn.discordapp.com/avatars/$id/$avatar.png?size=160';
}
