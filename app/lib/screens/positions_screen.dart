import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../chart/chart_painter.dart' show ChartLineColors;
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../widgets/feedback.dart';
import '../widgets/glass.dart';

class PositionsScreen extends StatelessWidget {
  const PositionsScreen({super.key});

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
              icon: Icons.candlestick_chart_rounded,
              title: 'No account selected',
              message: 'Connect or select an account to see its open positions and pending orders.',
            ),
          ),
        ],
      );
    }

    final readOnly = app.currentReadOnly;
    final blocked = app.currentBlocked;
    final canTrade = app.canTrade;

    return RefreshIndicator(
      color: AppColors.brand,
      backgroundColor: AppColors.surface2,
      onRefresh: () async {
        await Future.wait([app.refreshAccounts(), app.refreshPositions()]);
      },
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
                    Text('Positions', style: AppText.h1),
                    SizedBox(height: 3),
                    Text('Open exposure and working orders', style: AppText.small),
                  ],
                ),
              ),
              StatusChip(
                label: acc.phaseLabel,
                color: acc.phase == 'funded' ? AppColors.up : AppColors.brandSoft,
                fontSize: 9.5,
              ),
            ],
          ),
          const SizedBox(height: 14),
          AccountStatsGrid(account: acc),
          const SizedBox(height: 12),
          if (readOnly) ...[
            const NoticeBanner(
              message: 'Read-only account — positions are visible but cannot be closed from the app.',
              color: AppColors.brandSoft,
              icon: Icons.visibility_outlined,
            ),
            const SizedBox(height: 10),
          ] else if (blocked) ...[
            const NoticeBanner(
              message: 'Trading is blocked on this account for today. New entries are disabled; closing positions stays available.',
              color: AppColors.warn,
              icon: Icons.shield_outlined,
            ),
            const SizedBox(height: 10),
          ],
          if (app.positionsError != null) ...[
            NoticeBanner(
              message: app.positionsError!,
              color: AppColors.down,
              icon: Icons.cloud_off_rounded,
            ),
            const SizedBox(height: 10),
          ],
          SectionLabel(
            'Open positions (${app.positions.length})',
            trailing: Text(
              acc.maxPositions > 0 ? 'max ${acc.maxPositions} per account' : '',
              style: AppText.small.copyWith(fontSize: 10.5, color: AppColors.inkMute),
            ),
          ),
          const SizedBox(height: 8),
          if (app.positions.isEmpty)
            GlassCard(
              radius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: EmptyState(
                icon: Icons.my_location_rounded,
                title: 'No GuardRails positions',
                message: app.positionsError == null
                    ? 'Only positions opened or adopted by GuardRails appear here, across all symbols on this account.'
                    : 'Positions will appear here once GuardRails can reach your account feed.',
              ),
            )
          else
            for (final p in app.positions)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PositionCard(
                  position: p,
                  accountLogin: acc.login,
                  busyClose: app.busyCloseTicket == p.ticket,
                  busyBreakeven: app.busyBreakevenTicket == p.ticket,
                  disabled: readOnly ||
                      ((app.busyCloseTicket != null || app.busyBreakevenTicket != null) &&
                          app.busyCloseTicket != p.ticket &&
                          app.busyBreakevenTicket != p.ticket),
                  onClose: () => _confirmClose(context, app, acc, p),
                  onBreakeven: () => _confirmBreakeven(context, app, acc, p),
                ),
              ),
          const SizedBox(height: 6),
          SectionLabel('Pending orders (${app.pending.length})'),
          const SizedBox(height: 8),
          if (app.pending.isEmpty)
            GlassCard(
              radius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: EmptyState(
                icon: Icons.schedule_rounded,
                title: 'No working orders',
                message: 'Limit and stop orders waiting for price sit here until they fill or you cancel them.',
              ),
            )
          else
            for (final o in app.pending)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PendingCard(
                  order: o,
                  busy: app.busyCancelTicket == o.ticket,
                  disabled: readOnly || (app.busyCancelTicket != null && app.busyCancelTicket != o.ticket),
                  onCancel: () => _confirmCancel(context, app, acc, o),
                ),
              ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              'Positions refresh every 3 seconds · canTrade ${canTrade ? 'enabled' : 'disabled'} on this account',
              style: AppText.small.copyWith(fontSize: 10.5, color: AppColors.inkMute, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClose(BuildContext context, AppController app, Account acc, Position p) async {
    final d = priceDigits(p.symbol, p.current != 0 ? p.current : p.openPrice);
    final ok = await showConfirmDialog(
      context,
      title: 'Close ${p.type} ${p.symbol}?',
      icon: Icons.exit_to_app_rounded,
      confirmLabel: 'Close position',
      destructive: true,
      message: [
        '${p.symbol} · ${p.type} ${formatVolume(p.volume)} lots · ticket #${p.ticket}',
        'Open ${formatPrice(p.openPrice, p.symbol, digits: d)} → current ${formatPrice(p.current, p.symbol, digits: d)}',
        'Floating P/L ${formatSigned(p.profit)} USD-equivalent on ${acc.displayName}.',
        '',
        'The close instruction is sent to your broker terminal immediately.',
      ].join('\n'),
    );
    if (ok != true || !context.mounted) return;
    try {
      final res = await app.closePosition(p.ticket);
      if (!context.mounted) return;
      showToast(context, res.message.isNotEmpty ? res.message : 'Close queued for #${p.ticket}', kind: ToastKind.success);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      showToast(context, e.message, kind: ToastKind.error);
    } catch (_) {
      if (!context.mounted) return;
      showToast(context, 'Could not close the position. Check your connection and try again.', kind: ToastKind.error);
    }
  }

  Future<void> _confirmBreakeven(BuildContext context, AppController app, Account acc, Position p) async {
    final d = priceDigits(p.symbol, p.current != 0 ? p.current : p.openPrice);
    final ok = await showConfirmDialog(
      context,
      title: 'Move stop to breakeven for ${p.symbol}?',
      icon: Icons.shield_outlined,
      confirmLabel: 'Move to breakeven',
      message: [
        '${p.symbol} · ${p.type} ${formatVolume(p.volume)} lots · ticket #${p.ticket}',
        'Open ${formatPrice(p.openPrice, p.symbol, digits: d)} → current ${formatPrice(p.current, p.symbol, digits: d)}',
        'Floating P/L ${formatSigned(p.profit)} USD-equivalent on ${acc.displayName}.',
        '',
        'The stop loss will be moved to a cost-adjusted breakeven level that accounts for spread, commission and swap, so a stop-out should leave the trade net flat after costs.',
        'This does not close the position and is sent to your broker terminal immediately.',
      ].join('\n'),
    );
    if (ok != true || !context.mounted) return;
    try {
      final res = await app.breakevenPosition(p.ticket);
      if (!context.mounted) return;
      showToast(
        context,
        res.message.isNotEmpty ? res.message : 'Breakeven queued for #${p.ticket}',
        kind: ToastKind.success,
      );
    } on ApiException catch (e) {
      if (!context.mounted) return;
      showToast(context, e.message, kind: ToastKind.error);
    } catch (_) {
      if (!context.mounted) return;
      showToast(context, 'Could not move the stop to breakeven. Check your connection and try again.', kind: ToastKind.error);
    }
  }

  Future<void> _confirmCancel(BuildContext context, AppController app, Account acc, PendingOrder o) async {
    final d = priceDigits(o.symbol, o.price);
    final ok = await showConfirmDialog(
      context,
      title: 'Cancel ${o.label}?',
      icon: Icons.delete_outline_rounded,
      confirmLabel: 'Cancel order',
      cancelLabel: 'Keep order',
      destructive: true,
      message: '${o.symbol} ${o.label} at ${formatPrice(o.price, o.symbol, digits: d)} · ticket #${o.ticket} on ${acc.displayName} will be removed from your broker.',
    );
    if (ok != true || !context.mounted) return;
    try {
      final res = await app.cancelPending(o.ticket);
      if (!context.mounted) return;
      showToast(context, res.message.isNotEmpty ? res.message : 'Cancel queued for #${o.ticket}', kind: ToastKind.success);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      showToast(context, e.message, kind: ToastKind.error);
    } catch (_) {
      if (!context.mounted) return;
      showToast(context, 'Could not cancel the order. Check your connection and try again.', kind: ToastKind.error);
    }
  }
}

/// Balance / equity / margin / free margin cards (responsive 2x2 or 1x4).
class AccountStatsGrid extends StatelessWidget {
  const AccountStatsGrid({super.key, required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final delta = account.equity - account.balance;
    final items = [
      _StatItem(
        label: 'Balance',
        value: formatMoney(account.balance),
        caption: 'Account balance',
        icon: Icons.account_balance_wallet_outlined,
        color: AppColors.brandSoft,
      ),
      _StatItem(
        label: 'Equity',
        value: formatMoney(account.equity),
        caption: '${formatSigned(delta)} vs balance',
        captionColor: delta > 0 ? AppColors.up : (delta < 0 ? AppColors.down : AppColors.inkMute),
        icon: Icons.show_chart_rounded,
        color: AppColors.teal,
      ),
      _StatItem(
        label: 'Margin',
        value: formatMoney(account.margin),
        caption: account.equity > 0 ? '${(account.margin / account.equity * 100).toStringAsFixed(1)}% of equity' : 'Used margin',
        icon: Icons.balance_rounded,
        color: AppColors.warn,
      ),
      _StatItem(
        label: 'Free margin',
        value: formatMoney(account.freeMargin),
        caption: 'Available for trades',
        icon: Icons.savings_outlined,
        color: AppColors.up,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        if (wide) {
          return Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: _StatCard(item: items[i])),
              ],
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: _StatCard(item: items[0])),
                const SizedBox(width: 10),
                Expanded(child: _StatCard(item: items[1])),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _StatCard(item: items[2])),
                const SizedBox(width: 10),
                Expanded(child: _StatCard(item: items[3])),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _StatItem {
  const _StatItem({
    required this.label,
    required this.value,
    required this.caption,
    required this.icon,
    required this.color,
    this.captionColor,
  });

  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color color;
  final Color? captionColor;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.item});

  final _StatItem item;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(item.icon, size: 13, color: item.color),
              ),
              const SizedBox(width: 7),
              Expanded(child: Text(item.label, style: AppText.micro)),
            ],
          ),
          const SizedBox(height: 9),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              item.value,
              style: AppText.mono.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: AppColors.inkStrong,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            item.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.small.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: item.captionColor ?? AppColors.inkMute,
            ),
          ),
        ],
      ),
    );
  }
}

class _PositionCard extends StatelessWidget {
  const _PositionCard({
    required this.position,
    required this.accountLogin,
    required this.busyClose,
    required this.busyBreakeven,
    required this.disabled,
    required this.onClose,
    required this.onBreakeven,
  });

  final Position position;
  final String accountLogin;
  final bool busyClose;
  final bool busyBreakeven;
  final bool disabled;
  final VoidCallback onClose;
  final VoidCallback onBreakeven;

  @override
  Widget build(BuildContext context) {
    final p = position;
    final d = priceDigits(p.symbol, p.current != 0 ? p.current : p.openPrice);
    final sideColor = p.isBuy ? AppColors.up : AppColors.down;
    final profitColor = p.profit > 0 ? AppColors.up : (p.profit < 0 ? AppColors.down : AppColors.inkSoft);
    final pips = digitsToPips(p.current - p.openPrice, d);

    Widget stat(String label, String value, {Color? color}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.micro),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: AppText.mono.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color ?? AppColors.ink,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      radius: 18,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: sideColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: sideColor.withValues(alpha: 0.34)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      p.isBuy ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                      size: 13,
                      color: sideColor,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      p.type.toUpperCase(),
                      style: TextStyle(
                        fontFamily: 'Manrope',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: sideColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.symbol, style: AppText.mono.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkStrong)),
                    const SizedBox(height: 2),
                    Text('${formatVolume(p.volume)} lots · #${p.ticket}', style: AppText.small.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatSigned(p.profit),
                    style: AppText.mono.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: profitColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${pips >= 0 ? '+' : ''}$pips pts',
                    style: AppText.monoSmall.copyWith(
                      fontSize: 10,
                      color: profitColor.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.glass,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                stat('ENTRY', formatPrice(p.openPrice, p.symbol, digits: d)),
                stat('CURRENT', formatPrice(p.current, p.symbol, digits: d)),
                stat('STOP LOSS', p.sl == null || p.sl! <= 0 ? '—' : formatPrice(p.sl, p.symbol, digits: d), color: ChartLineColors.sl),
                stat('TAKE PROFIT', p.tp == null || p.tp! <= 0 ? '—' : formatPrice(p.tp, p.symbol, digits: d), color: ChartLineColors.tp),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: busyBreakeven ? 'Moving SL…' : 'Breakeven',
                  icon: Icons.shield_outlined,
                  color: AppColors.brandSoft,
                  height: 40,
                  fontSize: 12.5,
                  busy: busyBreakeven,
                  filled: true,
                  onPressed: disabled || busyClose ? null : onBreakeven,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: busyClose ? 'Closing…' : 'Close position',
                  icon: Icons.exit_to_app_rounded,
                  color: AppColors.down,
                  height: 40,
                  fontSize: 12.5,
                  busy: busyClose,
                  filled: true,
                  onPressed: disabled || busyBreakeven ? null : onClose,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({
    required this.order,
    required this.busy,
    required this.disabled,
    required this.onCancel,
  });

  final PendingOrder order;
  final bool busy;
  final bool disabled;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final d = priceDigits(o.symbol, o.price);
    final color = o.isBuy ? AppColors.up : AppColors.down;

    Widget stat(String label, String value, {Color? c}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.micro),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: AppText.mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: c ?? AppColors.ink),
              ),
            ),
          ],
        ),
      );
    }

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      radius: 18,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: color.withValues(alpha: 0.34)),
                ),
                child: Text(
                  o.label.toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.symbol, style: AppText.mono.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkStrong)),
                    const SizedBox(height: 2),
                    Text('Ticket #${o.ticket} · working order', style: AppText.small.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.glass,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                stat('ENTRY PRICE', formatPrice(o.price, o.symbol, digits: d), c: o.isBuy ? ChartLineColors.entryBuy : ChartLineColors.entrySell),
                stat('STOP LOSS', o.sl == null || o.sl! <= 0 ? '—' : formatPrice(o.sl, o.symbol, digits: d), c: ChartLineColors.sl),
                stat('TAKE PROFIT', o.tp == null || o.tp! <= 0 ? '—' : formatPrice(o.tp, o.symbol, digits: d), c: ChartLineColors.tp),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GhostButton(
            label: busy ? 'Cancelling…' : 'Cancel order',
            icon: Icons.delete_outline_rounded,
            color: AppColors.warn,
            height: 40,
            fontSize: 12.5,
            busy: busy,
            filled: true,
            onPressed: disabled ? null : onCancel,
          ),
        ],
      ),
    );
  }
}
