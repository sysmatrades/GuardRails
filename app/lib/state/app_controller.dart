import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../models/models.dart';
import 'auth_controller.dart';
import 'chart_controller.dart';

const int kTabChart = 0;
const int kTabPositions = 1;
const int kTabHistory = 2;
const int kTabCopy = 3;
const int kTabProfile = 4;

const String _kAccountKey = 'guardrails.account';
const String _kSymbolPrefix = 'guardrails.symbol.';

/// Account-scoped application state: accounts, positions/pending, history,
/// copy configuration and order actions. The chart feed lives in
/// [ChartController] so high-frequency chart updates never rebuild these views.
class AppController extends ChangeNotifier {
  AppController({required AuthController auth, required ChartController chart})
      : _auth = auth,
        _chart = chart {
    _chart.onUnauthorized = _handleUnauthorized;
    _chart.onSymbolChanged = _persistSymbol;
    _auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final AuthController _auth;
  final ChartController _chart;

  bool _started = false;
  String? _boundToken;

  // Accounts / selection
  List<Account> accounts = const [];
  bool accountsLoaded = false;
  bool loadingAccounts = false;
  String? accountsError;
  String? bannerError;
  String? selectedAccount;
  DateTime? lastAccountsRefresh;
  bool refreshing = false;

  // Positions / pending
  List<Position> positions = const [];
  List<PendingOrder> pending = const [];
  bool positionsBlocked = false;
  bool positionsReadOnly = false;
  String? positionsError;
  String? busyCloseTicket;
  String? busyBreakevenTicket;
  String? busyCancelTicket;
  bool tradeBusy = false;

  // History
  List<TradeHistoryItem> history = const [];
  HistorySummary? historySummary;
  bool loadingHistory = false;
  String? historyError;

  // Copy trading
  CopyStatus? copyStatus;
  bool loadingCopy = false;
  bool savingCopy = false;
  String? copyError;

  // Navigation
  int activeTab = kTabChart;

  // Timers / guards
  Timer? _accountsTimer;
  Timer? _positionsTimer;
  Timer? _historyTimer;
  Timer? _copyTimer;
  bool _accountsBusy = false;
  bool _positionsBusy = false;
  bool _historyBusy = false;
  bool _copyBusy = false;
  bool _paused = false;
  bool _accountReady = false;
  String? _positionsLoadedFor;

  Account? get currentAccount => accountByLogin(selectedAccount);

  Account? accountByLogin(String? login) {
    if (login == null) return null;
    for (final account in accounts) {
      if (account.login == login) return account;
    }
    return null;
  }

  /// Account facts merged with the live positions snapshot so trading locks
  /// take effect immediately after a poll.
  bool get currentReadOnly => (currentAccount?.readOnly ?? false) || positionsReadOnly;
  bool get currentBlocked => (currentAccount?.blocked ?? false) || positionsBlocked;
  bool get currentMarketClosed => currentAccount?.marketClosed ?? false;

  /// True when the selected account can accept new orders right now.
  bool get canTrade {
    final acc = currentAccount;
    if (acc == null) return false;
    return !currentReadOnly && !acc.blocked && !currentMarketClosed && !positionsBlocked;
  }

  /// Human-readable reason new orders are disabled, if any.
  String? get tradeBlockReason {
    final acc = currentAccount;
    if (acc == null) return 'No account selected.';
    if (currentReadOnly) return 'This account is read-only.';
    if (currentBlocked) return 'Trading is blocked on this account for today.';
    if (acc.marketClosed) return 'Market is closed for this account.';
    return null;
  }

  // -------------------------------------------------------------------------
  // Session binding
  // -------------------------------------------------------------------------

  void _onAuthChanged() {
    if (_auth.isSignedIn) {
      final token = _auth.session?.token;
      if (!_started || _boundToken != token) _bind();
    } else if (_auth.status == AuthStatus.signedOut && _started) {
      _unbind();
    }
  }

  void _bind() {
    _boundToken = _auth.session?.token;
    _started = true;
    _chart.configure(api: _auth.api);

    accounts = const [];
    accountsLoaded = false;
    accountsError = null;
    bannerError = null;
    positions = const [];
    pending = const [];
    positionsBlocked = false;
    positionsReadOnly = false;
    positionsError = null;
    history = const [];
    historySummary = null;
    historyError = null;
    copyStatus = null;
    copyError = null;
    tradeBusy = false;
    busyCloseTicket = null;
    busyBreakevenTicket = null;
    busyCancelTicket = null;
    _accountReady = false;
    _positionsLoadedFor = null;
    _accountsBusy = _positionsBusy = _historyBusy = _copyBusy = false;

    final saved = _auth.prefs?.getString(_kAccountKey);
    selectedAccount = (saved != null && saved.isNotEmpty) ? saved : null;

    if (!_paused) {
      _accountsTimer?.cancel();
      _positionsTimer?.cancel();
      _accountsTimer = Timer.periodic(const Duration(seconds: 6), (_) => refreshAccounts());
      _positionsTimer = Timer.periodic(const Duration(seconds: 3), (_) => refreshPositions());
      _updateTabTimers();
    }

    notifyListeners();
    if (!_paused) {
      unawaited(refreshAccounts(showSpinner: true));
      if (activeTab == kTabHistory) unawaited(refreshHistory());
      if (activeTab == kTabCopy) unawaited(refreshCopy());
    }
  }

  bool get pollingPaused => _paused;

  /// Stop all background polling (app backgrounded or covered by the lock screen).
  void pausePolling() {
    if (_paused) return;
    _paused = true;
    _cancelTimers();
    _chart.pausePolling();
  }

  /// Resume polling after [pausePolling] and refresh everything once.
  void resumePolling() {
    if (!_paused) return;
    _paused = false;
    _chart.resumePolling();
    if (!_started) return;
    _accountsTimer?.cancel();
    _positionsTimer?.cancel();
    _accountsTimer = Timer.periodic(const Duration(seconds: 6), (_) => refreshAccounts());
    _positionsTimer = Timer.periodic(const Duration(seconds: 3), (_) => refreshPositions());
    _updateTabTimers();
    unawaited(refreshAccounts());
    unawaited(refreshPositions());
    if (activeTab == kTabHistory) unawaited(refreshHistory());
    if (activeTab == kTabCopy) unawaited(refreshCopy());
  }

  void _unbind() {
    _started = false;
    _boundToken = null;
    _cancelTimers();
    accounts = const [];
    accountsLoaded = false;
    loadingAccounts = false;
    accountsError = null;
    bannerError = null;
    selectedAccount = null;
    positions = const [];
    pending = const [];
    positionsBlocked = false;
    positionsReadOnly = false;
    positionsError = null;
    history = const [];
    historySummary = null;
    loadingHistory = false;
    historyError = null;
    copyStatus = null;
    loadingCopy = false;
    savingCopy = false;
    copyError = null;
    tradeBusy = false;
    busyCloseTicket = null;
    busyBreakevenTicket = null;
    busyCancelTicket = null;
    refreshing = false;
    _accountReady = false;
    _positionsLoadedFor = null;
    _accountsBusy = _positionsBusy = _historyBusy = _copyBusy = false;
    _chart.detach();
    notifyListeners();
  }

  void _cancelTimers() {
    _accountsTimer?.cancel();
    _positionsTimer?.cancel();
    _historyTimer?.cancel();
    _copyTimer?.cancel();
    _accountsTimer = _positionsTimer = _historyTimer = _copyTimer = null;
  }

  void _updateTabTimers() {
    _historyTimer?.cancel();
    _historyTimer = null;
    _copyTimer?.cancel();
    _copyTimer = null;
    if (!_started) return;
    if (activeTab == kTabHistory) {
      _historyTimer = Timer.periodic(const Duration(seconds: 5), (_) => refreshHistory());
    } else if (activeTab == kTabCopy) {
      _copyTimer = Timer.periodic(const Duration(seconds: 5), (_) => refreshCopy());
    }
  }

  void _handleUnauthorized() {
    if (!_started) return;
    unawaited(_auth.signOut(expired: true));
  }

  void _persistSymbol(String symbol) {
    final login = selectedAccount;
    final prefs = _auth.prefs;
    if (login == null || prefs == null) return;
    unawaited(prefs.setString('$_kSymbolPrefix$login', symbol));
  }

  // -------------------------------------------------------------------------
  // Navigation
  // -------------------------------------------------------------------------

  void setActiveTab(int index) {
    if (index == activeTab) return;
    activeTab = index;
    _updateTabTimers();
    notifyListeners();
    if (index == kTabChart) {
      unawaited(_chart.refreshCandles());
      unawaited(_chart.refreshQuotes());
    } else if (index == kTabPositions) {
      unawaited(refreshPositions());
    } else if (index == kTabHistory) {
      unawaited(refreshHistory());
    } else if (index == kTabCopy) {
      unawaited(refreshCopy());
    } else if (index == kTabProfile) {
      unawaited(refreshAccounts());
    }
  }

  // -------------------------------------------------------------------------
  // Accounts
  // -------------------------------------------------------------------------

  Future<void> refreshAccounts({bool showSpinner = false}) async {
    if (!_started || _accountsBusy) return;
    _accountsBusy = true;
    if (showSpinner) {
      loadingAccounts = true;
      notifyListeners();
    }
    try {
      final res = await _auth.api.accounts();
      if (!_started) return;
      accounts = res.accounts;
      accountsLoaded = true;
      accountsError = null;
      bannerError = null;

      final prev = selectedAccount;
      String? next = prev;
      if (next == null || accountByLogin(next) == null) {
        final saved = _auth.prefs?.getString(_kAccountKey);
        if (saved != null && accountByLogin(saved) != null) {
          next = saved;
        } else if (accounts.isNotEmpty) {
          next = accounts.first.login;
        } else {
          next = null;
        }
      }

      if (next == null) {
        if (prev != null) _applyAccount(null, persist: false, notify: false);
      } else if (next != prev || !_accountReady) {
        _applyAccount(next, persist: next != prev, notify: false);
        _accountReady = true;
        unawaited(refreshPositions());
      } else {
        final acc = currentAccount!;
        // Keep the symbol list in sync without resetting an existing feed.
        _chart.setAccount(acc.login, acc.symbols, preferredSymbol: _chart.symbol);
        if (_positionsLoadedFor != next) unawaited(refreshPositions());
      }

      lastAccountsRefresh = DateTime.now();
      notifyListeners();
    } on UnauthorizedException {
      _handleUnauthorized();
    } catch (e) {
      if (!_started) return;
      final msg = e is ApiException ? e.message : 'Could not refresh accounts.';
      if (accounts.isEmpty) {
        accountsError = msg;
      } else {
        bannerError = msg;
      }
      notifyListeners();
    } finally {
      _accountsBusy = false;
      if (loadingAccounts) {
        loadingAccounts = false;
        if (_started) notifyListeners();
      }
    }
  }

  void _applyAccount(String? login, {required bool persist, bool notify = true}) {
    selectedAccount = login;
    _accountReady = false;
    _positionsLoadedFor = null;
    _positionsBusy = false;
    positions = const [];
    pending = const [];
    positionsBlocked = false;
    positionsReadOnly = false;
    positionsError = null;
    history = const [];
    historySummary = null;
    historyError = null;
    loadingHistory = false;
    busyCloseTicket = null;
    busyBreakevenTicket = null;
    busyCancelTicket = null;

    if (persist) {
      final prefs = _auth.prefs;
      if (prefs != null) {
        if (login == null) {
          unawaited(prefs.remove(_kAccountKey));
        } else {
          unawaited(prefs.setString(_kAccountKey, login));
        }
      }
    }

    if (login == null) {
      _chart.detach();
    } else {
      final acc = currentAccount;
      final syms = acc?.symbols ?? const <String>[];
      final savedSym = _auth.prefs?.getString('$_kSymbolPrefix$login');
      String? preferred;
      if (savedSym != null && savedSym.isNotEmpty && (syms.isEmpty || syms.contains(savedSym))) {
        preferred = savedSym;
      }
      _chart.setAccount(login, syms, preferredSymbol: preferred);
    }
    if (notify) notifyListeners();
  }

  void selectAccount(String login) {
    if (login == selectedAccount || accountByLogin(login) == null) return;
    _applyAccount(login, persist: true, notify: false);
    _accountReady = true;
    notifyListeners();
    unawaited(refreshPositions());
    if (activeTab == kTabHistory) unawaited(refreshHistory());
    if (activeTab == kTabCopy) unawaited(refreshCopy());
  }

  Future<void> refreshAll() async {
    if (!_started || refreshing) return;
    refreshing = true;
    notifyListeners();
    try {
      await Future.wait<void>([
        refreshAccounts(),
        refreshPositions(),
        _chart.refreshCandles(),
        _chart.refreshQuotes(),
        if (activeTab == kTabHistory) refreshHistory(),
        if (activeTab == kTabCopy) refreshCopy(),
      ]);
    } finally {
      refreshing = false;
      if (_started) notifyListeners();
    }
  }

  // -------------------------------------------------------------------------
  // Positions / pending
  // -------------------------------------------------------------------------

  Future<void> refreshPositions() async {
    final login = selectedAccount;
    if (!_started || login == null || _positionsBusy) return;
    _positionsBusy = true;
    try {
      final res = await _auth.api.positions(login);
      if (!_started || selectedAccount != login) return;
      positions = res.positions;
      pending = res.pending;
      positionsBlocked = res.blocked;
      positionsReadOnly = res.readOnly;
      positionsError = null;
      _positionsLoadedFor = login;
    } on UnauthorizedException {
      _handleUnauthorized();
    } catch (e) {
      if (_started && selectedAccount == login && _positionsLoadedFor != login) {
        positionsError = e is ApiException ? e.message : 'Could not refresh positions.';
      }
    } finally {
      _positionsBusy = false;
      if (_started) notifyListeners();
    }
  }

  void _refreshPositionsSoon() {
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (_started) unawaited(refreshPositions());
    });
  }

  Future<TradeResult> placeOrder({
    required String side,
    required String kind,
    double? price,
    double? sl,
    double? tp,
  }) async {
    final login = selectedAccount;
    if (login == null) throw ApiException('No account selected.');
    tradeBusy = true;
    notifyListeners();
    try {
      final res = await _auth.api.trade(
        account: login,
        symbol: _chart.symbol,
        side: side,
        kind: kind,
        price: price,
        sl: sl,
        tp: tp,
      );
      await refreshPositions();
      _refreshPositionsSoon();
      return res;
    } on UnauthorizedException {
      _handleUnauthorized();
      rethrow;
    } finally {
      tradeBusy = false;
      if (_started) notifyListeners();
    }
  }

  Future<TradeResult> closePosition(String ticket) async {
    final login = selectedAccount;
    if (login == null) throw ApiException('No account selected.');
    if (busyCloseTicket != null) return const TradeResult(ok: false, confirmed: false, queued: false, ticket: '', message: '');
    busyCloseTicket = ticket;
    notifyListeners();
    try {
      final res = await _auth.api.closePosition(login, ticket);
      _refreshPositionsSoon();
      return res;
    } on UnauthorizedException {
      _handleUnauthorized();
      rethrow;
    } finally {
      if (busyCloseTicket == ticket) busyCloseTicket = null;
      if (_started) notifyListeners();
    }
  }

  Future<TradeResult> breakevenPosition(String ticket) async {
    final login = selectedAccount;
    if (login == null) throw ApiException('No account selected.');
    if (busyBreakevenTicket != null) {
      return const TradeResult(ok: false, confirmed: false, queued: false, ticket: '', message: '');
    }
    busyBreakevenTicket = ticket;
    notifyListeners();
    try {
      final res = await _auth.api.breakevenPosition(login, ticket);
      _refreshPositionsSoon();
      return res;
    } on UnauthorizedException {
      _handleUnauthorized();
      rethrow;
    } finally {
      if (busyBreakevenTicket == ticket) busyBreakevenTicket = null;
      if (_started) notifyListeners();
    }
  }

  Future<TradeResult> cancelPending(String ticket) async {
    final login = selectedAccount;
    if (login == null) throw ApiException('No account selected.');
    if (busyCancelTicket != null) return const TradeResult(ok: false, confirmed: false, queued: false, ticket: '', message: '');
    busyCancelTicket = ticket;
    notifyListeners();
    try {
      final res = await _auth.api.cancelPending(login, ticket);
      _refreshPositionsSoon();
      return res;
    } on UnauthorizedException {
      _handleUnauthorized();
      rethrow;
    } finally {
      if (busyCancelTicket == ticket) busyCancelTicket = null;
      if (_started) notifyListeners();
    }
  }

  // -------------------------------------------------------------------------
  // History
  // -------------------------------------------------------------------------

  Future<void> refreshHistory() async {
    final login = selectedAccount;
    if (!_started || login == null || _historyBusy) return;
    _historyBusy = true;
    loadingHistory = true;
    notifyListeners();
    try {
      final res = await _auth.api.history(login);
      if (!_started || selectedAccount != login) return;
      history = res.trades;
      historySummary = res.summary;
      historyError = null;
    } on UnauthorizedException {
      _handleUnauthorized();
    } catch (e) {
      if (_started && selectedAccount == login && history.isEmpty) {
        historyError = e is ApiException ? e.message : 'Could not load trade history.';
      }
    } finally {
      _historyBusy = false;
      loadingHistory = false;
      if (_started) notifyListeners();
    }
  }

  // -------------------------------------------------------------------------
  // Copy trading
  // -------------------------------------------------------------------------

  Future<void> refreshCopy() async {
    if (!_started || _copyBusy) return;
    _copyBusy = true;
    if (copyStatus == null) {
      loadingCopy = true;
      notifyListeners();
    }
    try {
      final res = await _auth.api.copy();
      if (!_started) return;
      copyStatus = res;
      copyError = null;
    } on UnauthorizedException {
      _handleUnauthorized();
    } catch (e) {
      if (_started && copyStatus == null) {
        copyError = e is ApiException ? e.message : 'Could not load copy trading.';
      }
    } finally {
      _copyBusy = false;
      loadingCopy = false;
      if (_started) notifyListeners();
    }
  }

  Future<void> saveCopy({
    required String master,
    required List<String> slaves,
    required bool enabled,
  }) async {
    if (!_started) return;
    savingCopy = true;
    copyError = null;
    notifyListeners();
    try {
      final res = await _auth.api.updateCopy(master: master, slaves: slaves, enabled: enabled);
      if (!_started) return;
      copyStatus = res;
    } on UnauthorizedException {
      _handleUnauthorized();
      rethrow;
    } finally {
      savingCopy = false;
      if (_started) notifyListeners();
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    _auth.removeListener(_onAuthChanged);
    _chart.onUnauthorized = null;
    _chart.onSymbolChanged = null;
    super.dispose();
  }
}
