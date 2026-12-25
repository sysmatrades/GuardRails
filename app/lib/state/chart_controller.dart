import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../models/models.dart';

enum OrderLineRole { entry, sl, tp }

/// Owns the live chart feed for the selected account: candles, bid/ask and the
/// in-progress order draft (entry / SL / TP lines) that the operator can drag.
class ChartController extends ChangeNotifier {
  ApiClient? _api;
  String? _account;
  List<String> symbols = const [];

  String symbol = 'EURUSD';
  String timeframe = 'M15';
  List<Candle> candles = const [];
  double? bid;
  double? ask;
  bool loadingCandles = false;
  String? feedError;

  OrderDraft? draft;
  String? _draftSymbol;

  Timer? _candlesTimer;
  Timer? _quotesTimer;
  bool _candlesBusy = false;
  bool _quotesBusy = false;
  bool _paused = false;
  int _epoch = 0;

  ValueChanged<String>? onSymbolChanged;
  VoidCallback? onUnauthorized;

  String? get account => _account;
  Candle? get lastCandle => candles.isEmpty ? null : candles.last;

  double? get referencePrice {
    final last = lastCandle;
    if (last != null) return last.close;
    if (bid != null && ask != null) return (bid! + ask!) / 2;
    return bid ?? ask;
  }

  bool get hasQuote => bid != null || ask != null;

  /// Decimal digits for the active symbol at the current price level.
  int get digits {
    final ref = referencePrice ?? bid ?? ask ?? 1.1;
    return priceDigits(symbol, ref);
  }

  /// Smallest distance the SL/TP lines may sit from the entry line.
  double get minGap {
    final ref = referencePrice ?? 1.1;
    final d = priceDigits(symbol, ref);
    final point = math.pow(10, -d).toDouble();
    return point * 5;
  }

  double _round(double price) {
    final d = priceDigits(symbol, price);
    final f = math.pow(10, d);
    return (price * f).round() / f;
  }

  void configure({required ApiClient api}) {
    _api = api;
  }

  /// Bind the chart to the selected account. Resets the feed when the account
  /// (or its symbol list) changes; a no-op otherwise.
  void setAccount(String? login, List<String> accountSymbols, {String? preferredSymbol}) {
    final sameAccount = login == _account;
    final sameSymbols = listEquals(accountSymbols, symbols);
    if (sameAccount && sameSymbols) return;
    _account = login;
    symbols = List.unmodifiable(accountSymbols);

    if (login == null) {
      _stopPolling();
      _resetFeed();
      notifyListeners();
      return;
    }

    var nextSymbol = symbol;
    if (preferredSymbol != null && (symbols.isEmpty || symbols.contains(preferredSymbol))) {
      nextSymbol = preferredSymbol;
    } else if (symbols.isNotEmpty && !symbols.contains(nextSymbol)) {
      nextSymbol = symbols.first;
    }
    final symbolChanged = nextSymbol != symbol;
    symbol = nextSymbol;

    if (!sameAccount || symbolChanged) {
      _resetFeed();
      loadingCandles = true;
      _startPolling();
      notifyListeners();
      unawaited(refreshCandles());
      unawaited(refreshQuotes());
    }
  }

  /// Clear the feed and stop timers on sign-out.
  void detach() {
    _stopPolling();
    _account = null;
    symbols = const [];
    _resetFeed();
    notifyListeners();
  }

  void _resetFeed() {
    _epoch++;
    candles = const [];
    bid = null;
    ask = null;
    feedError = null;
    loadingCandles = false;
    _candlesBusy = false;
    _quotesBusy = false;
    draft = null;
    _draftSymbol = null;
  }

  void _startPolling() {
    _candlesTimer?.cancel();
    _quotesTimer?.cancel();
    _candlesTimer = null;
    _quotesTimer = null;
    if (_paused || _account == null) return;
    _candlesTimer = Timer.periodic(const Duration(seconds: 3), (_) => refreshCandles());
    _quotesTimer = Timer.periodic(const Duration(seconds: 2), (_) => refreshQuotes());
  }

  /// Suspend live polling while the app is backgrounded or the lock screen is
  /// covering the terminal.
  void pausePolling() {
    if (_paused) return;
    _paused = true;
    _stopPolling();
  }

  /// Resume polling after [pausePolling] and pull a fresh snapshot immediately.
  void resumePolling() {
    if (!_paused) return;
    _paused = false;
    if (_account == null) return;
    _startPolling();
    unawaited(refreshCandles());
    unawaited(refreshQuotes());
  }

  void _stopPolling() {
    _candlesTimer?.cancel();
    _quotesTimer?.cancel();
    _candlesTimer = null;
    _quotesTimer = null;
  }

  void selectSymbol(String next) {
    if (next == symbol || next.isEmpty) return;
    symbol = next;
    _resetFeed();
    loadingCandles = _account != null;
    notifyListeners();
    onSymbolChanged?.call(next);
    if (_account != null) {
      unawaited(refreshCandles());
      unawaited(refreshQuotes());
    }
  }

  void setTimeframe(String next) {
    if (next == timeframe) return;
    timeframe = next;
    _epoch++;
    candles = const [];
    feedError = null;
    _candlesBusy = false;
    loadingCandles = _account != null;
    notifyListeners();
    if (_account != null) unawaited(refreshCandles());
  }

  Future<void> refreshCandles() async {
    final api = _api;
    final acc = _account;
    if (api == null || acc == null || symbol.isEmpty) return;
    if (_candlesBusy) return;
    _candlesBusy = true;
    final epoch = _epoch;
    final sym = symbol;
    final tf = timeframe;
    try {
      final res = await api.candles(acc, sym, tf);
      if (epoch != _epoch) return;
      candles = res.candles;
      if (res.bid != null) bid = res.bid;
      if (res.ask != null) ask = res.ask;
      feedError = null;
      _syncMarketDraft();
    } on UnauthorizedException {
      onUnauthorized?.call();
    } on ApiException catch (e) {
      if (epoch == _epoch && candles.isEmpty) feedError = e.message;
    } catch (_) {
      if (epoch == _epoch && candles.isEmpty) feedError = 'Could not load candles.';
    } finally {
      _candlesBusy = false;
      if (epoch == _epoch) {
        loadingCandles = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshQuotes() async {
    final api = _api;
    final acc = _account;
    if (api == null || acc == null || symbol.isEmpty) return;
    if (_quotesBusy) return;
    _quotesBusy = true;
    final epoch = _epoch;
    try {
      final res = await api.quotes(acc, symbol);
      if (epoch != _epoch) return;
      var changed = false;
      if (res.bid != null && res.bid != bid) {
        bid = res.bid;
        changed = true;
      }
      if (res.ask != null && res.ask != ask) {
        ask = res.ask;
        changed = true;
      }
      if (changed) {
        _syncMarketDraft();
        notifyListeners();
      }
    } on UnauthorizedException {
      onUnauthorized?.call();
    } catch (_) {
      // Transient quote failures keep the last known bid/ask.
    } finally {
      if (epoch == _epoch) _quotesBusy = false;
    }
  }

  // -------------------------------------------------------------------------
  // Order draft (on-chart entry / SL / TP)
  // -------------------------------------------------------------------------

  /// For market orders the entry is the live quote: keep the entry line on the
  /// current price and let auto TP follow it until the operator drags TP.
  void _syncMarketDraft() {
    final d = draft;
    if (d == null || !d.isMarket || _draftSymbol != symbol) return;
    final live = d.isBuy ? (ask ?? lastCandle?.close) : (bid ?? lastCandle?.close);
    if (live == null) return;
    final rounded = _round(live);
    if ((d.entry - rounded).abs() < 1e-12) return;
    d.entry = rounded;
    if (!d.tpManual) _recomputeAutoTp(d);
  }

  void _recomputeAutoTp(OrderDraft d) {
    final risk = (d.entry - d.sl).abs();
    if (risk <= 0) return;
    d.tp = _round(d.isBuy ? d.entry + risk * kRiskRewardRatio : d.entry - risk * kRiskRewardRatio);
  }

  void startDraft(ChartOrderType type) {
    final ref = referencePrice;
    if (ref == null) return;
    final gap = minGap;

    // Size the default bracket from the recent visible range so SL and the
    // 3.25R TP both fit on screen with the candles still readable.
    final recent = candles.length > 40 ? candles.sublist(candles.length - 40) : candles;
    var hi = ref;
    var lo = ref;
    for (final c in recent) {
      if (c.high > hi) hi = c.high;
      if (c.low < lo) lo = c.low;
    }
    final fallback = math.max(ref * 0.0005, 0.001);
    final range = math.max(hi - lo, fallback);
    final riskDist = math.max(range * 0.22, gap * 8);
    final entryShift = range * 0.12;

    late double entry;
    late double sl;
    switch (type) {
      case ChartOrderType.buyLimit:
        entry = ref - entryShift;
        sl = entry - riskDist;
      case ChartOrderType.sellLimit:
        entry = ref + entryShift;
        sl = entry + riskDist;
      case ChartOrderType.buyStop:
        entry = ref + entryShift;
        sl = entry - riskDist;
      case ChartOrderType.sellStop:
        entry = ref - entryShift;
        sl = entry + riskDist;
      case ChartOrderType.buyMarket:
        entry = ask ?? ref;
        sl = entry - riskDist;
      case ChartOrderType.sellMarket:
        entry = bid ?? ref;
        sl = entry + riskDist;
    }
    entry = _round(entry);
    sl = _round(sl);
    if ((entry - sl).abs() < gap) {
      sl = _round(entry + (type.isBuy ? -gap * 2 : gap * 2));
    }
    final risk = (entry - sl).abs();
    final tp = _round(type.isBuy ? entry + risk * kRiskRewardRatio : entry - risk * kRiskRewardRatio);
    draft = OrderDraft(type: type, entry: entry, sl: sl, tp: tp);
    _draftSymbol = symbol;
    notifyListeners();
  }

  void toggleDraft(ChartOrderType type) {
    if (draft?.type == type) {
      cancelDraft();
    } else {
      startDraft(type);
    }
  }

  void cancelDraft() {
    if (draft == null) return;
    draft = null;
    _draftSymbol = null;
    notifyListeners();
  }

  /// Clamp + apply a dragged line. SL and TP can never cross the entry, and
  /// entry can never cross SL/TP, so a dragged draft stays structurally valid.
  void updateDraftLevel(OrderLineRole role, double price) {
    final d = draft;
    if (d == null || !price.isFinite) return;
    final gap = minGap;
    switch (role) {
      case OrderLineRole.entry:
        if (d.isMarket) return;
        if (d.isBuy) {
          final lo = d.sl + gap;
          final hi = d.tp - gap;
          price = hi > lo ? price.clamp(lo, hi).toDouble() : d.entry;
        } else {
          final lo = d.tp + gap;
          final hi = d.sl - gap;
          price = hi > lo ? price.clamp(lo, hi).toDouble() : d.entry;
        }
        final next = _round(price);
        if ((next - d.entry).abs() < 1e-12) return;
        d.entry = next;
        if (!d.tpManual) _recomputeAutoTp(d);
      case OrderLineRole.sl:
        if (d.isBuy) {
          price = math.min(price, d.entry - gap);
        } else {
          price = math.max(price, d.entry + gap);
        }
        final next = _round(price);
        if ((next - d.sl).abs() < 1e-12) return;
        d.sl = next;
        if (!d.tpManual) _recomputeAutoTp(d);
      case OrderLineRole.tp:
        if (d.isBuy) {
          price = math.max(price, d.entry + gap);
        } else {
          price = math.min(price, d.entry - gap);
        }
        final next = _round(price);
        if ((next - d.tp).abs() < 1e-12) return;
        d.tp = next;
        d.tpManual = true;
    }
    notifyListeners();
  }

  /// Restore the default 3.25R take profit (e.g. double-tap TP or the Auto chip).
  void resetDraftTpAuto() {
    final d = draft;
    if (d == null) return;
    d.tpManual = false;
    _recomputeAutoTp(d);
    notifyListeners();
  }

  /// Value the automatic 3.25R take profit would have right now.
  double? get autoTp {
    final d = draft;
    if (d == null) return null;
    final risk = (d.entry - d.sl).abs();
    if (risk <= 0) return null;
    return _round(d.isBuy ? d.entry + risk * kRiskRewardRatio : d.entry - risk * kRiskRewardRatio);
  }

  /// Validate a typed value from the order ticket. Returns an error message or
  /// null after applying it to the draft.
  String? applyDraftField(OrderLineRole role, double value) {
    final d = draft;
    if (d == null) return 'Select an order type first.';
    if (!value.isFinite || value <= 0) return 'Enter a valid price.';
    final gap = minGap;
    switch (role) {
      case OrderLineRole.entry:
        if (d.isMarket) return 'Market orders fill at the live price.';
        if (d.isBuy) {
          if (value < d.sl + gap) return 'Entry must stay above the stop loss.';
          if (value > d.tp - gap) return 'Entry must stay below the take profit.';
        } else {
          if (value > d.sl - gap) return 'Entry must stay below the stop loss.';
          if (value < d.tp + gap) return 'Entry must stay above the take profit.';
        }
        d.entry = _round(value);
        if (!d.tpManual) _recomputeAutoTp(d);
      case OrderLineRole.sl:
        if (d.isBuy && value > d.entry - gap) return 'Stop loss must be below the entry.';
        if (!d.isBuy && value < d.entry + gap) return 'Stop loss must be above the entry.';
        d.sl = _round(value);
        if (!d.tpManual) _recomputeAutoTp(d);
      case OrderLineRole.tp:
        if (d.isBuy && value < d.entry + gap) return 'Take profit must be above the entry.';
        if (!d.isBuy && value > d.entry - gap) return 'Take profit must be below the entry.';
        final next = _round(value);
        final auto = autoTp;
        d.tp = next;
        final point = math.pow(10, -digits).toDouble();
        d.tpManual = auto == null || (next - auto).abs() > point * 0.5;
    }
    notifyListeners();
    return null;
  }

  /// Null when the draft is ready to submit, otherwise a reason for the UI.
  String? validateDraft() {
    final d = draft;
    if (d == null) return 'Select an order type to begin.';
    if (_draftSymbol != null && _draftSymbol != symbol) return 'This order belongs to another symbol.';
    final gap = minGap;
    if (d.isBuy) {
      if (d.entry - d.sl < gap * 0.5) return 'Stop loss must be below the entry price.';
      if (d.tp - d.entry < gap * 0.5) return 'Take profit must be above the entry price.';
    } else {
      if (d.sl - d.entry < gap * 0.5) return 'Stop loss must be above the entry price.';
      if (d.entry - d.tp < gap * 0.5) return 'Take profit must be below the entry price.';
    }
    return null;
  }

  @override
  void dispose() {
    _stopPolling();
    super.dispose();
  }
}
