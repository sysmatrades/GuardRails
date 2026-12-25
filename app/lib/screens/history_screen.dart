import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../widgets/glass.dart';
import 'positions_screen.dart' show AccountStatsGrid;

enum _HistoryFilter { all, bot, broker }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;

  String _reasonLabel(String reason) {
    final r = reason.trim().toLowerCase();
    final normalized = r.replaceAll(RegExp(r'[\s_-]+'), ' ');
    if (r.isEmpty) return 'Closed trade';
    if (normalized == 'tp' || r.contains('take') || r.contains('target')) return 'Take profit';
    if (normalized == 'sl' || r.contains('stop')) return 'Stop loss';
    if (normalized == 'be' || normalized == 'breakeven' || normalized == 'break even' || r.contains('breakeven')) {
      return 'Breakeven exit';
    }
    if (r.contains('manual')) return 'Closed manually';
    if (r.contains('copy')) return 'Copy trade';
    if (r.contains('close')) return 'Closed';
    return reason;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final acc = app.currentAccount;

    if (acc == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
        children: const [
          GlassCard(
            radius: 20,
            padding: EdgeInsets.only(top: 2, bottom: 6),
            child: EmptyState(
              icon: Icons.history_rounded,
              title: 'No account selected',
              message: 'Select an account to see its closed trades and net P/L.',
            ),
          ),
        ],
      );
    }

    final all = app.history;
    final broker = all.where((t) => t.isBroker).toList(growable: false);
    final filtered = switch (_filter) {
      _HistoryFilter.all => all,
      _HistoryFilter.bot => all.where((t) => !t.isBroker).toList(growable: false),
      _HistoryFilter.broker => broker,
    };
    final summary = app.historySummary;
    final net = summary?.netProfit ?? 0;
    final netColor = net > 0 ? AppColors.up : (net < 0 ? AppColors.down : AppColors.ink);

    return RefreshIndicator(
      color: AppColors.brand,
      backgroundColor: AppColors.surface2,
      onRefresh: () => app.refreshHistory(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('History', style: AppText.h1),
                    SizedBox(height: 3),
                    Text('Closed trades and net performance', style: AppText.small),
                  ],
                ),
              ),
              _MiniRefreshButton(
                busy: app.loadingHistory,
                onTap: () => app.refreshHistory(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AccountStatsGrid(account: acc),
          const SizedBox(height: 12),
          _SummaryCard(summary: summary, net: net, netColor: netColor),
          if (app.historyError != null) ...[
            const SizedBox(height: 10),
            NoticeBanner(
              message: app.historyError!,
              color: AppColors.down,
              icon: Icons.cloud_off_rounded,
              action: GestureDetector(
                onTap: () => app.refreshHistory(),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.down,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SectionLabel(
            'Closed trades (${filtered.length})',
            trailing: (app.loadingHistory && all.isEmpty)
                ? const Text('Loading…', style: AppText.small)
                : null,
          ),
          const SizedBox(height: 8),
          if (all.isNotEmpty)
            PillSegmented<_HistoryFilter>(
              height: 38,
              radius: 10,
              fontSize: 12,
              value: _filter,
              onChanged: (v) => setState(() => _filter = v),
              options: [
                SegmentOption(
                  value: _HistoryFilter.all,
                  label: 'All (${all.length})',
                ),
                SegmentOption(
                  value: _HistoryFilter.bot,
                  label: 'GuardRails (${all.length - broker.length})',
                ),
                if (broker.isNotEmpty)
                  SegmentOption(
                    value: _HistoryFilter.broker,
                    label: 'Broker-side (${broker.length})',
                  ),
              ],
            ),
          if (all.isNotEmpty) const SizedBox(height: 10),
          if (app.loadingHistory && all.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 34),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else if (filtered.isEmpty)
            GlassCard(
              radius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: EmptyState(
                icon: Icons.receipt_long_rounded,
                title: all.isEmpty ? 'No closed trades yet' : 'Nothing in this filter',
                message: all.isEmpty
                    ? 'Trades closed by GuardRails or reported by your broker appear here as soon as they settle.'
                    : 'Try another filter to see the rest of your closed trades.',
              ),
            )
          else
            for (final t in filtered) ...[
              _HistoryTile(
                trade: t,
                reason: _reasonLabel(t.reason),
              ),
              const SizedBox(height: 8),
            ],
          if (broker.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '${broker.length} broker-side close${broker.length == 1 ? '' : 's'} shown for visibility. They do not count toward GuardRails loss limits or blocking.',
              style: AppText.small.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: AppColors.inkMute,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniRefreshButton extends StatelessWidget {
  const _MiniRefreshButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: busy ? null : onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            gradient: AppGradients.glass,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.line),
          ),
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(11),
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded, size: 19, color: AppColors.inkSoft),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary, required this.net, required this.netColor});

  final HistorySummary? summary;
  final double net;
  final Color netColor;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final accent = net > 0 ? AppColors.up : (net < 0 ? AppColors.down : AppColors.brand);

    Widget metric(String label, String value, {Color? color}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: AppText.micro),
            const SizedBox(height: 4),
            Text(
              value,
              style: AppText.mono.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color ?? AppColors.ink,
              ),
            ),
          ],
        ),
      );
    }

    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      borderColor: accent.withValues(alpha: 0.22),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent.withValues(alpha: 0.11), const Color(0xC20B111E)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('NET P/L', style: AppText.micro),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        s == null ? '—' : formatSigned(net),
                        style: AppText.monoHero.copyWith(color: netColor, fontSize: 27),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bot trades, net of broker costs',
                      style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  children: [
                    Text(
                      s == null ? '—' : '${s.winRate.toStringAsFixed(0)}%',
                      style: AppText.mono.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkStrong),
                    ),
                    const SizedBox(height: 2),
                    const Text('WIN RATE', style: AppText.micro),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: AppColors.line),
          const SizedBox(height: 11),
          Row(
            children: [
              metric('Trades', s == null ? '—' : '${s.trades}'),
              metric('Wins', s == null ? '—' : '${s.wins}', color: AppColors.up),
              metric('Losses', s == null ? '—' : '${s.losses}', color: AppColors.down),
              metric('Broker closes', s == null ? '—' : '${s.brokerTrades}', color: AppColors.inkSoft),
            ],
          ),
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.trade, required this.reason});

  final TradeHistoryItem trade;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final t = trade;
    final win = t.profit > 0;
    final color = t.profit > 0 ? AppColors.up : (t.profit < 0 ? AppColors.down : AppColors.inkSoft);

    return GlassCard(
      radius: 15,
      padding: const EdgeInsets.fromLTRB(12, 11, 13, 11),
      shadow: false,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: color.withValues(alpha: 0.28)),
            ),
            child: Icon(
              win ? Icons.trending_up_rounded : (t.profit < 0 ? Icons.trending_down_rounded : Icons.remove_rounded),
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        t.symbol.isEmpty ? '—' : t.symbol,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.mono.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.inkStrong),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: AppColors.glass,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Text(
                        '${t.volume} lots',
                        style: AppText.monoSmall.copyWith(fontSize: 9.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  t.isBroker
                      ? 'Broker-side · ${t.reason.toLowerCase().contains('bot') ? 'GuardRails' : 'manual'} · ${reason == 'Closed trade' ? 'closed' : reason.toLowerCase()}'
                      : '$reason${t.ticket.isNotEmpty ? ' · #${t.ticket}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatSigned(t.profit),
                style: AppText.mono.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, color: color),
              ),
              const SizedBox(height: 4),
              Text(
                formatHistoryTime(t.time.round()),
                style: AppText.small.copyWith(fontSize: 10, fontWeight: FontWeight.w500, color: AppColors.inkMute),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
