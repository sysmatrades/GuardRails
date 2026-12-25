import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../chart/candle_chart.dart';
import '../chart/chart_painter.dart' show ChartLineColors;
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../state/chart_controller.dart';
import '../widgets/feedback.dart';
import '../widgets/glass.dart';
import '../widgets/order_ticket.dart';

class ChartScreen extends StatefulWidget {
  const ChartScreen({super.key});

  @override
  State<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends State<ChartScreen> {
  final GlobalKey<CandleChartState> _chartKey = GlobalKey<CandleChartState>();

  Future<void> _pickSymbol(AppController app, ChartController chart, Account acc) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _SymbolPickerSheet(account: acc, current: chart.symbol),
    );
    if (picked != null && picked != chart.symbol) {
      chart.selectSymbol(picked);
    }
  }

  Future<void> _pickTimeframe(ChartController chart) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _TimeframePickerSheet(current: chart.timeframe),
    );
    if (picked != null && picked != chart.timeframe) {
      chart.setTimeframe(picked);
    }
  }

  void _selectType(AppController app, ChartController chart, ChartOrderType type) {
    if (!app.canTrade) {
      showToast(
        context,
        app.tradeBlockReason ?? 'Trading is disabled on this account.',
        kind: ToastKind.error,
      );
      return;
    }
    if (chart.referencePrice == null) {
      showToast(context, 'Wait for a live quote before drawing an order.', kind: ToastKind.info);
      return;
    }
    chart.toggleDraft(type);
  }

  Future<void> _openTicket(ChartController chart) async {
    final draft = chart.draft;
    if (draft == null) return;
    await showOrderTicket(context, type: draft.type);
  }

  bool _chartTouching = false;

  void _handleChartTouch(bool touching) {
    if (_chartTouching == touching || !mounted) return;
    setState(() => _chartTouching = touching);
  }

  List<Widget> _statusBanners(AppController app, Account acc, bool readOnly, bool blocked) {
    return [
      if (app.bannerError != null) ...[
        NoticeBanner(
          message: app.bannerError!,
          color: AppColors.warn,
          icon: Icons.cloud_off_rounded,
          action: GestureDetector(
            onTap: () => app.refreshAccounts(),
            child: const Text(
              'Retry',
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.warn,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (readOnly) ...[
        const NoticeBanner(
          message: 'Read-only account — you can monitor positions and charts, but orders are disabled.',
          color: AppColors.brandSoft,
          icon: Icons.visibility_outlined,
        ),
        const SizedBox(height: 8),
      ] else if (blocked) ...[
        const NoticeBanner(
          message: 'Trading is blocked on this account for today. Closing and cancelling stay available.',
          color: AppColors.warn,
          icon: Icons.shield_outlined,
        ),
        const SizedBox(height: 8),
      ] else if (acc.marketClosed) ...[
        const NoticeBanner(
          message: 'Market is closed for this account. Quotes are paused until it reopens.',
          color: AppColors.inkSoft,
          icon: Icons.nightlight_round,
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final chart = context.watch<ChartController>();
    final acc = app.currentAccount;

    if (app.accountsError != null && app.accounts.isEmpty) {
      return _AccountsErrorView(message: app.accountsError!, onRetry: () => app.refreshAccounts(showSpinner: true));
    }

    if (!app.accountsLoaded && app.loadingAccounts) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.2)),
            SizedBox(height: 12),
            Text('Loading accounts…', style: AppText.small),
          ],
        ),
      );
    }

    if (acc == null) {
      return _NoAccountView(app: app);
    }

    final width = MediaQuery.of(context).size.width;
    final chartHeight = ((width - 32) * 1.02).clamp(320.0, 500.0).toDouble();
    final readOnly = app.currentReadOnly;
    final blocked = app.currentBlocked;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Tall screens: the page itself never scrolls. The chart takes every
        // spare pixel, so a drag anywhere on the plot pans the chart or moves
        // an order line and can never scroll the workspace underneath.
        if (constraints.maxHeight >= 560) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Column(
              children: [
                _ChartToolbar(
                  account: acc,
                  chart: chart,
                  refreshing: app.refreshing,
                  onPickSymbol: () => _pickSymbol(app, chart, acc),
                  onPickTimeframe: () => _pickTimeframe(chart),
                  onResetView: () => _chartKey.currentState?.resetView(),
                  onRefresh: app.refreshAll,
                ),
                const SizedBox(height: 6),
                ..._statusBanners(app, acc, readOnly, blocked),
                Expanded(
                  child: GlassCard(
                    padding: EdgeInsets.zero,
                    radius: 20,
                    child: Column(
                      children: [
                        _QuoteStrip(chart: chart),
                        const Divider(height: 1),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
                            child: CandleChart(
                              key: _chartKey,
                              controller: chart,
                              positions: app.positions,
                              onTouchChanged: _handleChartTouch,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _OrderDock(
                  app: app,
                  chart: chart,
                  onSelectType: (type) => _selectType(app, chart, type),
                  onOpenTicket: () => _openTicket(chart),
                ),
              ],
            ),
          );
        }

        // Short screens / landscape: the page scrolls, but the moment a finger
        // lands on the chart (including on an order line) page scrolling is
        // frozen until every finger lifts.
        final physics = _chartTouching
            ? const NeverScrollableScrollPhysics()
            : const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics());
        return RefreshIndicator(
          color: AppColors.brand,
          backgroundColor: AppColors.surface2,
          onRefresh: app.refreshAll,
          child: ListView(
            physics: physics,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            children: [
              _ChartToolbar(
                account: acc,
                chart: chart,
                refreshing: app.refreshing,
                onPickSymbol: () => _pickSymbol(app, chart, acc),
                onPickTimeframe: () => _pickTimeframe(chart),
                onResetView: () => _chartKey.currentState?.resetView(),
                onRefresh: app.refreshAll,
              ),
              const SizedBox(height: 6),
              ..._statusBanners(app, acc, readOnly, blocked),
              GlassCard(
                padding: EdgeInsets.zero,
                radius: 20,
                child: Column(
                  children: [
                    _QuoteStrip(chart: chart),
                    const Divider(height: 1),
                    SizedBox(
                      height: chartHeight,
                      width: double.infinity,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
                        child: CandleChart(
                          key: _chartKey,
                          controller: chart,
                          positions: app.positions,
                          onTouchChanged: _handleChartTouch,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _OrderDock(
                app: app,
                chart: chart,
                onSelectType: (type) => _selectType(app, chart, type),
                onOpenTicket: () => _openTicket(chart),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Header + timeframes
// ---------------------------------------------------------------------------

class _ChartToolbar extends StatelessWidget {
  const _ChartToolbar({
    required this.account,
    required this.chart,
    required this.refreshing,
    required this.onPickSymbol,
    required this.onPickTimeframe,
    required this.onResetView,
    required this.onRefresh,
  });

  final Account account;
  final ChartController chart;
  final bool refreshing;
  final VoidCallback onPickSymbol;
  final VoidCallback onPickTimeframe;
  final VoidCallback onResetView;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: _ToolbarTap(
              onTap: onPickSymbol,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      chart.symbol,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.monoHero.copyWith(fontSize: 20, letterSpacing: -0.6),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.expand_more_rounded, size: 19, color: AppColors.inkSoft),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${account.platformLabel} · ${account.displayName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.small.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkMute,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: 'Chart timeframe',
            child: _ToolbarTap(
              onTap: onPickTimeframe,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    chart.timeframe,
                    style: AppText.mono.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brandSoft,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.expand_more_rounded, size: 15, color: AppColors.inkSoft),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _SquareIconButton(
            icon: Icons.center_focus_strong_rounded,
            tooltip: 'Reset chart view',
            onTap: onResetView,
            size: 38,
            iconSize: 18,
          ),
          const SizedBox(width: 6),
          _SquareIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh everything',
            busy: refreshing,
            onTap: onRefresh,
            size: 38,
            iconSize: 18,
          ),
        ],
      ),
    );
  }
}

class _ToolbarTap extends StatelessWidget {
  const _ToolbarTap({required this.onTap, required this.child, this.padding});

  final VoidCallback onTap;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          height: double.infinity,
          alignment: Alignment.centerLeft,
          padding: padding ?? const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            gradient: AppGradients.glass,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: AppColors.line),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.busy = false,
    this.size = 43,
    this.iconSize = 20,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool busy;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: busy ? null : onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: AppGradients.glass,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: AppColors.line),
            ),
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(icon, size: iconSize, color: AppColors.ink),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quote strip
// ---------------------------------------------------------------------------

class _QuoteStrip extends StatelessWidget {
  const _QuoteStrip({required this.chart});

  final ChartController chart;

  @override
  Widget build(BuildContext context) {
    final digits = chart.digits;
    final bid = chart.bid;
    final ask = chart.ask;
    final stale = chart.feedError != null && chart.candles.isEmpty;
    final spread = formatSpreadPoints(bid, ask, digits);

    Widget quote(String label, double? value, Color color) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppText.micro.copyWith(fontSize: 7.5, color: color.withValues(alpha: 0.9)),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              value == null ? '—' : formatPrice(value, chart.symbol, digits: digits),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.mono.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: value == null ? AppColors.inkMute : AppColors.inkStrong,
              ),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 10, 5),
      child: SizedBox(
        height: 20,
        child: Row(
          children: [
            Expanded(flex: 3, child: quote('BID', bid, ChartLineColors.entryBuy)),
            Container(width: 1, height: 14, color: AppColors.line),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: quote('ASK', ask, ChartLineColors.entrySell)),
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  'SPREAD ${spread == '—' ? '—' : '$spread pts'}',
                  maxLines: 1,
                  style: AppText.mono.copyWith(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 7),
            StatusChip(
              label: stale ? 'OFFLINE' : (chart.hasQuote || chart.candles.isNotEmpty ? 'LIVE' : 'WAITING'),
              color: stale
                  ? AppColors.down
                  : (chart.hasQuote || chart.candles.isNotEmpty ? AppColors.up : AppColors.inkMute),
              fontSize: 8.5,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Order dock
// ---------------------------------------------------------------------------

class _OrderDock extends StatelessWidget {
  const _OrderDock({
    required this.app,
    required this.chart,
    required this.onSelectType,
    required this.onOpenTicket,
  });

  final AppController app;
  final ChartController chart;
  final ValueChanged<ChartOrderType> onSelectType;
  final VoidCallback onOpenTicket;

  IconData _iconFor(ChartOrderType type) {
    switch (type) {
      case ChartOrderType.buyLimit:
        return Icons.trending_up_rounded;
      case ChartOrderType.sellLimit:
        return Icons.trending_down_rounded;
      case ChartOrderType.buyStop:
        return Icons.keyboard_double_arrow_up_rounded;
      case ChartOrderType.sellStop:
        return Icons.keyboard_double_arrow_down_rounded;
      case ChartOrderType.buyMarket:
        return Icons.flash_on_rounded;
      case ChartOrderType.sellMarket:
        return Icons.flash_on_rounded;
    }
  }

  Color _colorFor(ChartOrderType type) {
    switch (type) {
      case ChartOrderType.buyLimit:
      case ChartOrderType.buyStop:
        return ChartLineColors.entryBuy;
      case ChartOrderType.sellLimit:
      case ChartOrderType.sellStop:
        return ChartLineColors.entrySell;
      case ChartOrderType.buyMarket:
        return AppColors.up;
      case ChartOrderType.sellMarket:
        return AppColors.down;
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = chart.draft;
    final canTrade = app.canTrade;

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: ChartOrderType.values.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 7),
                    itemBuilder: (context, index) {
                      final type = ChartOrderType.values[index];
                      final selected = draft?.type == type;
                      final color = _colorFor(type);
                      return Opacity(
                        opacity: canTrade ? 1 : 0.45,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => onSelectType(type),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selected ? color.withValues(alpha: 0.18) : AppColors.glass,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: selected ? color.withValues(alpha: 0.85) : AppColors.line,
                                  width: selected ? 1.4 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(_iconFor(type), size: 14, color: selected ? color : AppColors.inkSoft),
                                  const SizedBox(width: 5),
                                  Text(
                                    type.label,
                                    style: TextStyle(
                                      fontFamily: 'Manrope',
                                      fontSize: 11.5,
                                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                      letterSpacing: -0.1,
                                      color: selected ? AppColors.inkStrong : AppColors.inkSoft,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (draft != null) ...[
                const SizedBox(width: 6),
                _DockCloseButton(onTap: chart.cancelDraft),
              ],
            ],
          ),
          if (draft != null) ...[
            const SizedBox(height: 8),
            _DraftSummary(chart: chart, draft: draft, onOpenTicket: onOpenTicket),
          ] else ...[
            const SizedBox(height: 7),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      canTrade ? Icons.touch_app_rounded : Icons.lock_outline_rounded,
                      size: 14,
                      color: AppColors.inkMute,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      canTrade
                          ? 'Pick an order type, then drag the Entry, SL and TP handles on the chart. TP auto-follows 3.25R until you move it.'
                          : (app.tradeBlockReason ?? 'Trading is disabled on this account.'),
                      style: AppText.small.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DockCloseButton extends StatelessWidget {
  const _DockCloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.glass,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.line),
          ),
          child: const Icon(Icons.close_rounded, size: 17, color: AppColors.inkSoft),
        ),
      ),
    );
  }
}

class _DraftSummary extends StatelessWidget {
  const _DraftSummary({
    required this.chart,
    required this.draft,
    required this.onOpenTicket,
  });

  final ChartController chart;
  final OrderDraft draft;
  final VoidCallback onOpenTicket;

  @override
  Widget build(BuildContext context) {
    final sideColor = draft.isBuy ? AppColors.up : AppColors.down;
    final entryColor = draft.isBuy ? ChartLineColors.entryBuy : ChartLineColors.entrySell;
    final digits = chart.digits;
    final risk = (draft.entry - draft.sl).abs();
    final reward = (draft.tp - draft.entry).abs();
    final rr = risk > 0 ? reward / risk : 0.0;

    Widget level(String label, double value, Color color) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.micro.copyWith(fontSize: 9, color: color.withValues(alpha: 0.95)),
            ),
            const SizedBox(height: 2),
            Text(
              formatPrice(value, chart.symbol, digits: digits),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.mono.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.inkStrong,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(11, 8, 11, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [sideColor.withValues(alpha: 0.13), AppColors.glass],
            ),
            border: Border.all(color: sideColor.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              level(draft.isMarket ? 'ENTRY · LIVE' : 'ENTRY', draft.entry, entryColor),
              const SizedBox(width: 8),
              level('STOP LOSS', draft.sl, ChartLineColors.sl),
              const SizedBox(width: 8),
              level(
                'TP ${rr.toStringAsFixed(2)}R · ${draft.tpManual ? 'MANUAL' : 'AUTO'}',
                draft.tp,
                draft.tpManual ? AppColors.warn : ChartLineColors.tp,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        GradientButton(
          label: 'Review & place ${draft.type.label.toLowerCase()}',
          icon: Icons.receipt_long_rounded,
          height: 44,
          radius: 12,
          fontSize: 13,
          gradient: draft.isBuy ? AppGradients.buy : AppGradients.sell,
          foreground: draft.isBuy ? const Color(0xFF03231B) : Colors.white,
          onPressed: onOpenTicket,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Pickers
// ---------------------------------------------------------------------------

class _PickerShell extends StatelessWidget {
  const _PickerShell({required this.title, required this.subtitle, required this.child});

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
      decoration: const BoxDecoration(
        color: Color(0xFF0C1320),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: AppColors.lineStrong)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: AppColors.lineStrong, borderRadius: BorderRadius.circular(4)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: AppText.h2.copyWith(fontSize: 18)),
                        const SizedBox(height: 2),
                        Text(subtitle, style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

class _SymbolPickerSheet extends StatelessWidget {
  const _SymbolPickerSheet({required this.account, required this.current});

  final Account account;
  final String current;

  @override
  Widget build(BuildContext context) {
    final symbols = account.symbols;
    return _PickerShell(
      title: 'Choose symbol',
      subtitle: '${account.displayName} · ${symbols.length} enabled on this account',
      child: symbols.isEmpty
          ? const Padding(
              padding: EdgeInsets.fromLTRB(18, 8, 18, 24),
              child: Text(
                'No symbols are enabled for this account yet. Add them from Discord with /addsymbol, then refresh.',
                style: AppText.bodySoft,
              ),
            )
          : ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 18),
              itemCount: symbols.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final sym = symbols[index];
                final selected = sym == current;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).pop(sym),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        color: selected ? AppColors.brandSoftBg : AppColors.glass,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? AppColors.brand.withValues(alpha: 0.55) : AppColors.line,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selected ? AppColors.brand.withValues(alpha: 0.22) : AppColors.glass,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              sym.isNotEmpty ? sym.substring(0, sym.length >= 2 ? 2 : 1) : '?',
                              style: AppText.mono.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: selected ? AppColors.brandSoft : AppColors.inkSoft,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              sym,
                              style: AppText.mono.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: selected ? AppColors.inkStrong : AppColors.ink,
                              ),
                            ),
                          ),
                          if (selected)
                            const Icon(Icons.check_circle_rounded, size: 20, color: AppColors.brand)
                          else
                            const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.inkMute),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _TimeframePickerSheet extends StatelessWidget {
  const _TimeframePickerSheet({required this.current});

  final String current;

  static const _labels = {
    'M15': '15 minutes',
    'M30': '30 minutes',
    'H1': '1 hour',
    'H4': '4 hours',
    'D1': '1 day',
  };

  @override
  Widget build(BuildContext context) {
    return _PickerShell(
      title: 'Chart timeframe',
      subtitle: 'Candles come from your broker feed and refresh every 3 seconds.',
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 18),
        itemCount: kTimeframes.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final tf = kTimeframes[index];
          final selected = tf == current;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.of(context).pop(tf),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: selected ? AppColors.brandSoftBg : AppColors.glass,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected ? AppColors.brand.withValues(alpha: 0.55) : AppColors.line,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.brand.withValues(alpha: 0.24) : AppColors.glass,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        tf,
                        style: AppText.mono.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? AppColors.brandSoft : AppColors.inkSoft,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _labels[tf] ?? tf,
                        style: AppText.label.copyWith(
                          color: selected ? AppColors.inkStrong : AppColors.ink,
                        ),
                      ),
                    ),
                    if (selected) const Icon(Icons.check_circle_rounded, size: 20, color: AppColors.brand),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty / error states
// ---------------------------------------------------------------------------

class _NoAccountView extends StatelessWidget {
  const _NoAccountView({required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        GlassCard(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          radius: 20,
          child: EmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'No accounts connected yet',
            message: app.currentAccount == null && app.accounts.isEmpty
                ? 'Connect a cTrader or MT5 account from Discord using /addctrader or /addaccount. It will appear here as soon as its terminal reports in.'
                : 'This Discord user does not have access to any account on the server yet.',
            action: GhostButton(
              label: 'Refresh accounts',
              icon: Icons.refresh_rounded,
              expand: false,
              busy: app.loadingAccounts,
              onPressed: () => app.refreshAccounts(showSpinner: true),
            ),
          ),
        ),
      ],
    );
  }
}

class _AccountsErrorView extends StatelessWidget {
  const _AccountsErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        GlassCard(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          radius: 20,
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load accounts',
            message: message,
            action: GhostButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              expand: false,
              onPressed: onRetry,
            ),
          ),
        ),
      ],
    );
  }
}
