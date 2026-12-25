// Domain models mirroring the GuardRails `/api/mobile` responses.

const List<String> kTimeframes = ['M15', 'M30', 'H1', 'H4', 'D1'];
const double kRiskRewardRatio = 3.25;
const String kDefaultBackend = 'https://guardrails.example.com';

double asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim()) ?? fallback;
  return fallback;
}

double? asDoubleOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is String) {
    final parsed = double.tryParse(v.trim());
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? fallback;
  return fallback;
}

String asString(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  return v.toString();
}

bool asBool(dynamic v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (const ['1', 'true', 'yes', 'on'].contains(s)) return true;
    if (const ['0', 'false', 'no', 'off', ''].contains(s)) return false;
  }
  return fallback;
}

class Account {
  const Account({
    required this.login,
    required this.platform,
    required this.environment,
    required this.phase,
    required this.displayName,
    required this.server,
    required this.instanceStatus,
    required this.balance,
    required this.equity,
    required this.margin,
    required this.freeMargin,
    required this.blocked,
    required this.marketClosed,
    required this.readOnly,
    required this.riskPct,
    required this.maxPositions,
    required this.positions,
    required this.pending,
    required this.symbols,
    required this.lastReportTs,
  });

  final String login;
  final String platform;

  /// `demo` for cTrader demo accounts, otherwise `live` (MT5 accounts have no
  /// environment flag and are treated conservatively as live).
  final String environment;
  final String? phase;
  final String displayName;
  final String server;
  final String instanceStatus;
  final double balance;
  final double equity;
  final double margin;
  final double freeMargin;
  final bool blocked;
  final bool marketClosed;
  final bool readOnly;
  final double riskPct;
  final int maxPositions;
  final int positions;
  final int pending;
  final List<String> symbols;
  final double lastReportTs;

  factory Account.fromJson(Map<String, dynamic> json) {
    final name = asString(json['display_name']);
    final env = asString(json['environment'], 'live').toLowerCase();
    return Account(
      login: asString(json['login']),
      platform: asString(json['platform'], 'mt5'),
      environment: env.isEmpty ? 'live' : env,
      phase: json['phase'] == null ? null : asString(json['phase']),
      displayName: name.isEmpty ? asString(json['login']) : name,
      server: asString(json['server']),
      instanceStatus: asString(json['instance_status']),
      balance: asDouble(json['balance']),
      equity: asDouble(json['equity']),
      margin: asDouble(json['margin']),
      freeMargin: asDouble(json['free_margin']),
      blocked: asBool(json['blocked']),
      marketClosed: asBool(json['market_closed']),
      readOnly: asBool(json['read_only']),
      riskPct: asDouble(json['risk_pct']),
      maxPositions: asInt(json['max_positions']),
      positions: asInt(json['positions']),
      pending: asInt(json['pending']),
      symbols: (json['symbols'] as List<dynamic>? ?? const [])
          .map((e) => asString(e))
          .where((e) => e.isNotEmpty)
          .toList(growable: false),
      lastReportTs: asDouble(json['last_report_ts']),
    );
  }

  bool get canTrade => !readOnly && !blocked && !marketClosed;
  bool get isCtrader => platform == 'ctrader';
  bool get isDemo => environment == 'demo';
  /// Live (or unknown-environment) accounts can be gated behind biometric/PIN
  /// re-authentication before an order is sent.
  bool get isLiveAccount => !isDemo;
  String get phaseLabel => (phase ?? 'no phase').toUpperCase();
  String get platformLabel => platform.toUpperCase();
}

class Position {
  const Position({
    required this.ticket,
    required this.symbol,
    required this.type,
    required this.volume,
    required this.openPrice,
    required this.current,
    required this.profit,
    required this.sl,
    required this.tp,
  });

  final String ticket;
  final String symbol;
  final String type;
  final double volume;
  final double openPrice;
  final double current;
  final double profit;
  final double? sl;
  final double? tp;

  bool get isBuy => type.toUpperCase() == 'BUY';

  factory Position.fromJson(Map<String, dynamic> json) {
    return Position(
      ticket: asString(json['ticket']),
      symbol: asString(json['symbol']),
      type: asString(json['type'], 'BUY').toUpperCase(),
      volume: asDouble(json['volume']),
      openPrice: asDouble(json['open_price']),
      current: asDouble(json['current']),
      profit: asDouble(json['profit']),
      sl: asDoubleOrNull(json['sl']),
      tp: asDoubleOrNull(json['tp']),
    );
  }
}

class PendingOrder {
  const PendingOrder({
    required this.ticket,
    required this.symbol,
    required this.type,
    required this.price,
    required this.sl,
    required this.tp,
  });

  final String ticket;
  final String symbol;
  final String type;
  final double price;
  final double? sl;
  final double? tp;

  bool get isBuy => type.toUpperCase().startsWith('BUY');

  String get label {
    switch (type.toUpperCase()) {
      case 'BUY_LIMIT':
        return 'Buy Limit';
      case 'SELL_LIMIT':
        return 'Sell Limit';
      case 'BUY_STOP':
        return 'Buy Stop';
      case 'SELL_STOP':
        return 'Sell Stop';
      default:
        return type.replaceAll('_', ' ');
    }
  }

  factory PendingOrder.fromJson(Map<String, dynamic> json) {
    return PendingOrder(
      ticket: asString(json['ticket']),
      symbol: asString(json['symbol']),
      type: asString(json['type'], 'OTHER').toUpperCase(),
      price: asDouble(json['price']),
      sl: asDoubleOrNull(json['sl']),
      tp: asDoubleOrNull(json['tp']),
    );
  }
}

class AccountsResponse {
  const AccountsResponse({
    required this.accounts,
    required this.readOnlyAccounts,
    required this.tradeAccounts,
  });

  final List<Account> accounts;
  final List<String> readOnlyAccounts;
  final List<String> tradeAccounts;

  factory AccountsResponse.fromJson(Map<String, dynamic> json) {
    return AccountsResponse(
      accounts: (json['accounts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Account.fromJson)
          .toList(growable: false),
      readOnlyAccounts: (json['read_only_accounts'] as List<dynamic>? ?? const [])
          .map((e) => asString(e))
          .toList(growable: false),
      tradeAccounts: (json['trade_accounts'] as List<dynamic>? ?? const [])
          .map((e) => asString(e))
          .toList(growable: false),
    );
  }
}

class PositionsResponse {
  const PositionsResponse({
    required this.account,
    required this.positions,
    required this.pending,
    required this.blocked,
    required this.readOnly,
  });

  final String account;
  final List<Position> positions;
  final List<PendingOrder> pending;
  final bool blocked;
  final bool readOnly;

  factory PositionsResponse.fromJson(Map<String, dynamic> json) {
    return PositionsResponse(
      account: asString(json['account']),
      positions: (json['positions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Position.fromJson)
          .toList(growable: false),
      pending: (json['pending'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PendingOrder.fromJson)
          .toList(growable: false),
      blocked: asBool(json['blocked']),
      readOnly: asBool(json['read_only']),
    );
  }
}

class TradeHistoryItem {
  const TradeHistoryItem({
    required this.time,
    required this.symbol,
    required this.ticket,
    required this.reason,
    required this.volume,
    required this.profit,
    required this.source,
  });

  final double time;
  final String symbol;
  final String ticket;
  final String reason;
  final String volume;
  final double profit;
  final String source;

  bool get isBroker => source == 'broker';
  bool get isWin => profit > 0;

  factory TradeHistoryItem.fromJson(Map<String, dynamic> json) {
    return TradeHistoryItem(
      time: asDouble(json['time']),
      symbol: asString(json['symbol']),
      ticket: asString(json['ticket']),
      reason: asString(json['reason']),
      volume: asString(json['volume']),
      profit: asDouble(json['profit']),
      source: asString(json['source'], 'bot'),
    );
  }
}

class HistorySummary {
  const HistorySummary({
    required this.trades,
    required this.wins,
    required this.losses,
    required this.netProfit,
    required this.brokerTrades,
  });

  final int trades;
  final int wins;
  final int losses;
  final double netProfit;
  final int brokerTrades;

  double get winRate => trades == 0 ? 0 : wins / trades * 100;

  factory HistorySummary.fromJson(Map<String, dynamic> json) {
    return HistorySummary(
      trades: asInt(json['trades']),
      wins: asInt(json['wins']),
      losses: asInt(json['losses']),
      netProfit: asDouble(json['net_profit']),
      brokerTrades: asInt(json['broker_trades']),
    );
  }
}

class HistoryResponse {
  const HistoryResponse({
    required this.account,
    required this.trades,
    required this.summary,
  });

  final String account;
  final List<TradeHistoryItem> trades;
  final HistorySummary summary;

  factory HistoryResponse.fromJson(Map<String, dynamic> json) {
    return HistoryResponse(
      account: asString(json['account']),
      trades: (json['trades'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TradeHistoryItem.fromJson)
          .toList(growable: false),
      summary: HistorySummary.fromJson(
        json['summary'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }
}

class Candle {
  const Candle({
    required this.time,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    this.volume = 0,
    this.synthetic = false,
  });

  final int time;
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;

  /// A provisional/derived candle (e.g. an order preview) that is never sent
  /// back to the server.
  final bool synthetic;

  factory Candle.fromJson(Map<String, dynamic> json) {
    return Candle(
      time: asInt(json['time']),
      open: asDouble(json['open']),
      high: asDouble(json['high']),
      low: asDouble(json['low']),
      close: asDouble(json['close']),
      volume: asDouble(json['volume']),
    );
  }
}

class CandlesResponse {
  const CandlesResponse({
    required this.account,
    required this.symbol,
    required this.timeframe,
    required this.candles,
    required this.bid,
    required this.ask,
    required this.spread,
    required this.stale,
  });

  final String account;
  final String symbol;
  final String timeframe;
  final List<Candle> candles;
  final double? bid;
  final double? ask;
  final double? spread;
  final bool stale;

  factory CandlesResponse.fromJson(Map<String, dynamic> json) {
    return CandlesResponse(
      account: asString(json['account']),
      symbol: asString(json['symbol']),
      timeframe: asString(json['timeframe']),
      candles: (json['candles'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Candle.fromJson)
          .toList(growable: false),
      bid: asDoubleOrNull(json['bid']),
      ask: asDoubleOrNull(json['ask']),
      spread: asDoubleOrNull(json['spread']),
      stale: asBool(json['stale']),
    );
  }
}

class QuotesResponse {
  const QuotesResponse({
    required this.bid,
    required this.ask,
    required this.spread,
    required this.stale,
  });

  final double? bid;
  final double? ask;
  final double? spread;
  final bool stale;

  factory QuotesResponse.fromJson(Map<String, dynamic> json) {
    return QuotesResponse(
      bid: asDoubleOrNull(json['bid']),
      ask: asDoubleOrNull(json['ask']),
      spread: asDoubleOrNull(json['spread']),
      stale: asBool(json['stale']),
    );
  }
}

class CopyLeg {
  const CopyLeg({
    required this.slaveLogin,
    required this.slaveTicket,
    required this.status,
    required this.detail,
  });

  final String slaveLogin;
  final String slaveTicket;
  final String status;
  final String detail;

  factory CopyLeg.fromJson(Map<String, dynamic> json) {
    return CopyLeg(
      slaveLogin: asString(json['slave_login']),
      slaveTicket: asString(json['slave_ticket']),
      status: asString(json['status']),
      detail: asString(json['detail']),
    );
  }
}

class CopyLink {
  const CopyLink({
    required this.id,
    required this.masterTicket,
    required this.kind,
    required this.symbol,
    required this.side,
    required this.entry,
    required this.sl,
    required this.status,
    required this.reason,
    required this.createdTs,
    required this.legs,
  });

  final int id;
  final String masterTicket;
  final String kind;
  final String symbol;
  final String side;
  final String entry;
  final String sl;
  final String status;
  final String reason;
  final double createdTs;
  final List<CopyLeg> legs;

  factory CopyLink.fromJson(Map<String, dynamic> json) {
    return CopyLink(
      id: asInt(json['id']),
      masterTicket: asString(json['master_ticket']),
      kind: asString(json['kind']),
      symbol: asString(json['symbol']),
      side: asString(json['side']),
      entry: asString(json['entry']),
      sl: asString(json['sl']),
      status: asString(json['status']),
      reason: asString(json['reason']),
      createdTs: asDouble(json['created_ts']),
      legs: (json['legs'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CopyLeg.fromJson)
          .toList(growable: false),
    );
  }
}

class CopyStatus {
  const CopyStatus({
    required this.enabled,
    required this.baselined,
    required this.master,
    required this.slaves,
    required this.links,
    required this.pendingMinAge,
  });

  final bool enabled;
  final bool baselined;
  final String? master;
  final List<String> slaves;
  final List<CopyLink> links;
  final double pendingMinAge;

  factory CopyStatus.fromJson(Map<String, dynamic> json) {
    final master = json['master'];
    return CopyStatus(
      enabled: asBool(json['enabled']),
      baselined: asBool(json['baselined']),
      master: master == null || asString(master).isEmpty ? null : asString(master),
      slaves: (json['slaves'] as List<dynamic>? ?? const [])
          .map((e) => asString(e))
          .toList(growable: false),
      links: (json['links'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CopyLink.fromJson)
          .toList(growable: false),
      pendingMinAge: asDouble(json['pending_min_age']),
    );
  }
}

class TradeResult {
  const TradeResult({
    required this.ok,
    required this.confirmed,
    required this.queued,
    required this.ticket,
    required this.message,
    this.entry,
    this.sl,
    this.tp,
  });

  final bool ok;
  final bool confirmed;
  final bool queued;
  final String ticket;
  final String message;
  final double? entry;
  final double? sl;
  final double? tp;

  bool get accepted => ok && confirmed;

  factory TradeResult.fromJson(Map<String, dynamic> json) {
    return TradeResult(
      ok: asBool(json['ok'], true),
      confirmed: asBool(json['confirmed']),
      queued: asBool(json['queued']),
      ticket: asString(json['ticket']),
      message: asString(json['message']),
      entry: asDoubleOrNull(json['entry']),
      sl: asDoubleOrNull(json['sl']),
      tp: asDoubleOrNull(json['tp']),
    );
  }
}

// ---------------------------------------------------------------------------
// Auth
// ---------------------------------------------------------------------------

class AuthConfig {
  const AuthConfig({
    required this.discordEnabled,
    required this.configured,
    required this.scheme,
    required this.redirectUri,
  });

  final bool discordEnabled;
  final bool configured;
  final String scheme;
  final String redirectUri;

  factory AuthConfig.fromJson(Map<String, dynamic> json) {
    return AuthConfig(
      discordEnabled: asBool(json['discord_enabled']),
      configured: asBool(json['configured']),
      scheme: asString(json['scheme'], 'guardrails'),
      redirectUri: asString(json['redirect_uri']),
    );
  }
}

class AppUser {
  const AppUser({
    required this.id,
    required this.username,
    required this.globalName,
    required this.avatar,
  });

  final String id;
  final String username;
  final String globalName;
  final String avatar;

  String get displayName => globalName.isNotEmpty ? globalName : username;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: asString(json['id']),
      username: asString(json['username']),
      globalName: asString(json['global_name']),
      avatar: asString(json['avatar']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'global_name': globalName,
        'avatar': avatar,
      };
}

class AuthSession {
  const AuthSession({
    required this.token,
    required this.expiresAt,
    required this.user,
    this.legacy = false,
  });

  final String token;
  final int expiresAt;
  final AppUser? user;
  final bool legacy;

  bool get isExpired =>
      !legacy && expiresAt > 0 && DateTime.now().millisecondsSinceEpoch >= expiresAt * 1000;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      token: asString(json['token']),
      expiresAt: asInt(json['expires_at']),
      user: json['user'] is Map<String, dynamic>
          ? AppUser.fromJson(json['user'] as Map<String, dynamic>)
          : null,
      legacy: asBool(json['legacy']),
    );
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'expires_at': expiresAt,
        'user': user?.toJson(),
        'legacy': legacy,
      };
}

class MobileMe {
  const MobileMe({required this.user, required this.legacy});

  final AppUser? user;
  final bool legacy;

  factory MobileMe.fromJson(Map<String, dynamic> json) {
    return MobileMe(
      user: json['user'] is Map<String, dynamic>
          ? AppUser.fromJson(json['user'] as Map<String, dynamic>)
          : null,
      legacy: asBool(json['legacy']),
    );
  }
}

// ---------------------------------------------------------------------------
// Chart order drafts
// ---------------------------------------------------------------------------

enum ChartOrderType {
  buyLimit,
  sellLimit,
  buyStop,
  sellStop,
  buyMarket,
  sellMarket,
}

extension ChartOrderTypeX on ChartOrderType {
  String get label {
    switch (this) {
      case ChartOrderType.buyLimit:
        return 'Buy Limit';
      case ChartOrderType.sellLimit:
        return 'Sell Limit';
      case ChartOrderType.buyStop:
        return 'Buy Stop';
      case ChartOrderType.sellStop:
        return 'Sell Stop';
      case ChartOrderType.buyMarket:
        return 'Buy Market';
      case ChartOrderType.sellMarket:
        return 'Sell Market';
    }
  }

  String get shortLabel {
    switch (this) {
      case ChartOrderType.buyLimit:
        return 'BUY LIMIT';
      case ChartOrderType.sellLimit:
        return 'SELL LIMIT';
      case ChartOrderType.buyStop:
        return 'BUY STOP';
      case ChartOrderType.sellStop:
        return 'SELL STOP';
      case ChartOrderType.buyMarket:
        return 'BUY MARKET';
      case ChartOrderType.sellMarket:
        return 'SELL MARKET';
    }
  }

  bool get isBuy =>
      this == ChartOrderType.buyLimit ||
      this == ChartOrderType.buyStop ||
      this == ChartOrderType.buyMarket;

  bool get isMarket =>
      this == ChartOrderType.buyMarket || this == ChartOrderType.sellMarket;

  bool get isLimit =>
      this == ChartOrderType.buyLimit || this == ChartOrderType.sellLimit;

  bool get isStop =>
      this == ChartOrderType.buyStop || this == ChartOrderType.sellStop;

  String get side => isBuy ? 'BUY' : 'SELL';

  /// Decorative order-kind label for the draggable entry line.
  String get kindLabel => isMarket ? 'MARKET' : (isStop ? 'STOP' : 'LIMIT');
}

/// A live order draft drawn on the chart.
///
/// Entry/SL/TP are mutated by drag gestures on the chart; TP follows the
/// default 3.25R rule until the operator drags or types a custom target.
class OrderDraft {
  OrderDraft({
    required this.type,
    required this.entry,
    required this.sl,
    required this.tp,
    this.tpManual = false,
  });

  final ChartOrderType type;
  double entry;
  double sl;
  double tp;
  bool tpManual;

  bool get isBuy => type.isBuy;
  bool get isMarket => type.isMarket;

  void applyDefaultTp() {
    final risk = (entry - sl).abs();
    tp = isBuy ? entry + risk * kRiskRewardRatio : entry - risk * kRiskRewardRatio;
    tpManual = false;
  }

  void recomputeTpIfAuto() {
    if (!tpManual) applyDefaultTp();
  }

  OrderDraft copy() => OrderDraft(
        type: type,
        entry: entry,
        sl: sl,
        tp: tp,
        tpManual: tpManual,
      );
}
