import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../chart/chart_painter.dart' show ChartLineColors;
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../state/chart_controller.dart';
import '../state/security_controller.dart';
import 'feedback.dart';
import 'glass.dart';
import 'order_confirmation.dart';

/// Opens the order ticket bottom sheet for [type]. It edits the same
/// [OrderDraft] that is drawn on the chart, so typed prices and dragged lines
/// stay in lockstep.
Future<void> showOrderTicket(
  BuildContext context, {
  required ChartOrderType type,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.58),
    builder: (_) => OrderTicketSheet(type: type),
  );
}

class OrderTicketSheet extends StatefulWidget {
  const OrderTicketSheet({super.key, required this.type});

  final ChartOrderType type;

  @override
  State<OrderTicketSheet> createState() => _OrderTicketSheetState();
}

class _OrderTicketSheetState extends State<OrderTicketSheet> {
  late final TextEditingController _entryCtrl;
  late final TextEditingController _slCtrl;
  late final TextEditingController _tpCtrl;
  late final FocusNode _entryFocus;
  late final FocusNode _slFocus;
  late final FocusNode _tpFocus;

  final Map<OrderLineRole, String?> _errors = {};
  final Map<OrderLineRole, double?> _lastDraftValues = {};
  String? _submitError;
  bool _started = false;
  bool _syncScheduled = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _entryCtrl = TextEditingController();
    _slCtrl = TextEditingController();
    _tpCtrl = TextEditingController();
    _entryFocus = FocusNode()..addListener(() => _onFocusChange(OrderLineRole.entry));
    _slFocus = FocusNode()..addListener(() => _onFocusChange(OrderLineRole.sl));
    _tpFocus = FocusNode()..addListener(() => _onFocusChange(OrderLineRole.tp));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chart = context.read<ChartController>();
      if (chart.draft?.type != widget.type) {
        chart.startDraft(widget.type);
      }
      _started = true;
      _scheduleSync();
    });
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    _slCtrl.dispose();
    _tpCtrl.dispose();
    _entryFocus.dispose();
    _slFocus.dispose();
    _tpFocus.dispose();
    super.dispose();
  }

  TextEditingController _ctrlFor(OrderLineRole role) {
    switch (role) {
      case OrderLineRole.entry:
        return _entryCtrl;
      case OrderLineRole.sl:
        return _slCtrl;
      case OrderLineRole.tp:
        return _tpCtrl;
    }
  }

  FocusNode _focusFor(OrderLineRole role) {
    switch (role) {
      case OrderLineRole.entry:
        return _entryFocus;
      case OrderLineRole.sl:
        return _slFocus;
      case OrderLineRole.tp:
        return _tpFocus;
    }
  }

  double? _valueFor(OrderDraft d, OrderLineRole role) {
    switch (role) {
      case OrderLineRole.entry:
        return d.entry;
      case OrderLineRole.sl:
        return d.sl;
      case OrderLineRole.tp:
        return d.tp;
    }
  }

  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      _syncNow(force: false);
    });
  }

  void _syncNow({required bool force}) {
    if (!_started) return;
    final chart = context.read<ChartController>();
    final d = chart.draft;
    if (d == null) return;
    for (final role in OrderLineRole.values) {
      if (role == OrderLineRole.entry && d.isMarket) {
        _entryCtrl.text = formatPrice(d.entry, chart.symbol, digits: chart.digits);
        _errors[OrderLineRole.entry] = null;
        _lastDraftValues[OrderLineRole.entry] = d.entry;
        continue;
      }
      final value = _valueFor(d, role);
      final changedExternally = _lastDraftValues[role] != value;
      if (changedExternally) {
        _lastDraftValues[role] = value;
        if (!_focusFor(role).hasFocus) _errors[role] = null;
      }
      if (_focusFor(role).hasFocus) continue;
      if (!force && _errors[role] != null && !changedExternally) continue;
      final text = formatPrice(value, chart.symbol, digits: chart.digits);
      if (_ctrlFor(role).text != text) {
        _ctrlFor(role).value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    }
    if (mounted) setState(() {});
  }

  void _onFocusChange(OrderLineRole role) {
    final node = _focusFor(role);
    if (node.hasFocus) {
      // Select the whole price so typing replaces it.
      final ctrl = _ctrlFor(role);
      ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
      return;
    }
    _commitField(role);
  }

  void _commitField(OrderLineRole role) {
    final chart = context.read<ChartController>();
    final d = chart.draft;
    if (d == null) return;
    if (role == OrderLineRole.entry && d.isMarket) return;
    final text = _ctrlFor(role).text.trim().replaceAll(',', '');
    final value = double.tryParse(text);
    if (value == null) {
      setState(() => _errors[role] = 'Enter a valid price');
      return;
    }
    final err = chart.applyDraftField(role, value);
    setState(() {
      _errors[role] = err;
      _submitError = null;
    });
    if (err == null) _scheduleSync();
  }

  Future<void> _submit() async {
    final chart = context.read<ChartController>();
    final app = context.read<AppController>();
    final d = chart.draft;
    if (d == null || _submitting) return;

    // Commit any field still being edited before validating.
    for (final role in OrderLineRole.values) {
      if (_focusFor(role).hasFocus) _focusFor(role).unfocus();
    }
    // Committing above may have produced field errors synchronously; guard.
    if (_errors.values.any((e) => e != null)) return;
    final invalid = chart.validateDraft();
    if (invalid != null) {
      setState(() => _submitError = invalid);
      return;
    }
    if (!app.canTrade) {
      setState(() => _submitError = app.tradeBlockReason ?? 'Trading is disabled on this account.');
      return;
    }

    final symbol = chart.symbol;
    final digits = chart.digits;
    final type = d.type;
    final entry = d.entry;
    final sl = d.sl;
    final tp = d.tp;
    final risk = (entry - sl).abs();
    final reward = (tp - entry).abs();
    final rr = risk > 0 ? reward / risk : 0.0;
    final accent = type.isBuy ? AppColors.up : AppColors.down;
    final acc = app.currentAccount;
    final riskText = acc != null && acc.riskPct > 0
        ? '${acc.riskPct.toStringAsFixed(acc.riskPct % 1 == 0 ? 0 : 2)}%'
        : 'fixed by server';
    final tpNote = d.tpManual
        ? 'Custom take profit (${rr.toStringAsFixed(2)}R)'
        : 'Default take profit (${rr.toStringAsFixed(2)}R)';

    final confirmed = await showConfirmDialog(
      context,
      title: 'Place ${type.label}?',
      icon: type.isBuy ? Icons.trending_up_rounded : Icons.trending_down_rounded,
      confirmLabel: 'Place ${type.isBuy ? 'buy' : 'sell'}',
      confirmColor: accent,
      message: [
        '$symbol on ${acc?.displayName ?? 'this account'}',
        type.isMarket
            ? 'Entry  ·  market (live ${type.isBuy ? 'ask' : 'bid'})'
            : 'Entry  ·  ${formatPrice(entry, symbol, digits: digits)}',
        'Stop loss  ·  ${formatPrice(sl, symbol, digits: digits)}  (${formatPoints(risk, digits)})',
        'Take profit  ·  ${formatPrice(tp, symbol, digits: digits)}  (${formatPoints(reward, digits)})',
        '',
        '$tpNote. Risk per trade is $riskText and cannot be changed from the app.',
      ].join('\n'),
    );
    if (confirmed != true || !mounted) return;

    // Optional second factor for live accounts: ask for the app PIN or
    // biometrics again right before the order is sent to the broker.
    final sec = context.read<SecurityController>();
    if (sec.confirmLiveOrders && (acc?.isLiveAccount ?? true)) {
      if (!sec.hasPin) {
        setState(() {
          _submitError = 'Live order confirmation is on, but no PIN is set up. '
              'Turn on app lock in Settings or disable "Confirm live orders".';
        });
        return;
      }
      final verified = await confirmLiveOrder(
        context,
        symbol: symbol,
        accountName: acc?.displayName ?? 'this account',
      );
      if (!verified || !mounted) return;
    }

    final navigator = Navigator.of(context);
    final messengerCtx = Navigator.of(context, rootNavigator: true).context;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final res = await app.placeOrder(
        side: type.side,
        kind: type.isMarket ? 'market' : 'limit',
        price: type.isMarket ? null : entry,
        sl: sl,
        tp: tp,
      );
      if (!mounted || !messengerCtx.mounted) return;
      chart.cancelDraft();
      navigator.pop();
      showToast(
        messengerCtx,
        res.message.isNotEmpty
            ? res.message
            : (res.queued
                ? 'Order sent to the broker and is awaiting confirmation.'
                : 'Order accepted.'),
        kind: res.confirmed ? ToastKind.success : ToastKind.info,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = 'Could not send the order. Check your connection and try again.';
      });
    }
  }

  Future<void> _close() async {
    final chart = context.read<ChartController>();
    final navigator = Navigator.of(context);
    final hasDraft = chart.draft != null;
    if (hasDraft && !_submitting) {
      final discard = await showConfirmDialog(
        context,
        title: 'Discard this order?',
        message: 'Your entry, stop loss and take profit lines will be removed from the chart.',
        confirmLabel: 'Discard',
        cancelLabel: 'Keep editing',
        icon: Icons.delete_outline_rounded,
        destructive: true,
      );
      if (discard != true) return;
    }
    chart.cancelDraft();
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final chart = context.watch<ChartController>();
    final app = context.watch<AppController>();
    final d = chart.draft;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    if (d != null) _scheduleSync();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFF0C1320),
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: AppColors.lineStrong)),
          boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 40, offset: Offset(0, -8))],
        ),
        child: SafeArea(
          top: false,
          child: d == null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No active order', style: AppText.h3),
                      const SizedBox(height: 12),
                      GhostButton(
                        label: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.lineStrong,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildHeader(chart, d, app),
                      const SizedBox(height: 14),
                      if (!app.canTrade) ...[
                        NoticeBanner(
                          message: app.tradeBlockReason ?? 'Trading is disabled on this account.',
                          color: AppColors.warn,
                          icon: Icons.lock_rounded,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _buildPriceCard(
                        chart: chart,
                        d: d,
                        role: OrderLineRole.entry,
                      ),
                      const SizedBox(height: 10),
                      _buildPriceCard(
                        chart: chart,
                        d: d,
                        role: OrderLineRole.sl,
                      ),
                      const SizedBox(height: 10),
                      _buildPriceCard(
                        chart: chart,
                        d: d,
                        role: OrderLineRole.tp,
                      ),
                      const SizedBox(height: 14),
                      _buildRiskStrip(chart, d, app),
                      if (_submitError != null) ...[
                        const SizedBox(height: 12),
                        NoticeBanner(
                          message: _submitError!,
                          color: AppColors.down,
                          icon: Icons.error_outline_rounded,
                        ),
                      ],
                      const SizedBox(height: 16),
                      _buildSubmitRow(chart, d, app),
                      const SizedBox(height: 8),
                      Text(
                        'Drag the Entry, SL and TP lines on the chart — or type exact prices above. Double-tap TP on the chart to return to 3.25R.',
                        textAlign: TextAlign.center,
                        style: AppText.small.copyWith(
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkMute,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildHeader(ChartController chart, OrderDraft d, AppController app) {
    final sideColor = d.isBuy ? AppColors.up : AppColors.down;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: sideColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: sideColor.withValues(alpha: 0.34)),
          ),
          child: Icon(
            d.isBuy ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            size: 20,
            color: sideColor,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.type.label, style: AppText.h2.copyWith(fontSize: 18)),
              const SizedBox(height: 2),
              Text(
                '${chart.symbol} · ${app.currentAccount?.displayName ?? 'No account'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.small,
              ),
            ],
          ),
        ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _submitting ? null : _close,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.line),
              ),
              child: const Icon(Icons.close_rounded, size: 18, color: AppColors.inkSoft),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPriceCard({
    required ChartController chart,
    required OrderDraft d,
    required OrderLineRole role,
  }) {
    final digits = chart.digits;
    late Color color;
    late String title;
    late String hint;
    late IconData icon;
    switch (role) {
      case OrderLineRole.entry:
        color = d.isBuy ? ChartLineColors.entryBuy : ChartLineColors.entrySell;
        title = d.isMarket ? 'Entry · live price' : 'Entry price';
        hint = d.isMarket
            ? 'Fills at the live ${d.isBuy ? 'ask' : 'bid'} when you place the market order'
            : 'Drag the entry line or type an exact price';
        icon = Icons.my_location_rounded;
      case OrderLineRole.sl:
        color = ChartLineColors.sl;
        title = 'Stop loss';
        hint = '${formatPoints((d.entry - d.sl).abs(), digits)} from entry';
        icon = Icons.shield_outlined;
      case OrderLineRole.tp:
        color = ChartLineColors.tp;
        title = 'Take profit';
        final risk = (d.entry - d.sl).abs();
        final rr = risk > 0 ? (d.tp - d.entry).abs() / risk : 0.0;
        hint = d.tpManual
            ? 'Manual · ${rr.toStringAsFixed(2)}R · ${formatPoints((d.tp - d.entry).abs(), digits)}'
            : 'Auto · 3.25R · ${formatPoints((d.tp - d.entry).abs(), digits)}';
        icon = Icons.flag_outlined;
    }

    final isMarketEntry = role == OrderLineRole.entry && d.isMarket;
    final error = _errors[role];
    final focus = _focusFor(role);
    final ctrl = _ctrlFor(role);

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(
        color: AppColors.glass,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: focus.hasFocus ? color.withValues(alpha: 0.55) : (error != null ? AppColors.down.withValues(alpha: 0.55) : AppColors.line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: AppText.label)),
              if (role == OrderLineRole.tp)
                d.tpManual
                    ? _MiniActionChip(
                        label: 'Reset 3.25R',
                        icon: Icons.refresh_rounded,
                        color: AppColors.warn,
                        onTap: () {
                          chart.resetDraftTpAuto();
                          _errors[role] = null;
                          _scheduleSync();
                        },
                      )
                    : const _MiniActionChip(
                        label: 'Auto 3.25R',
                        icon: Icons.auto_awesome_rounded,
                        color: AppColors.teal,
                      )
              else if (role == OrderLineRole.sl)
                Text(
                  formatPrice(d.sl, chart.symbol, digits: digits),
                  style: AppText.monoSmall.copyWith(color: color, fontWeight: FontWeight.w700),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (isMarketEntry)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      formatPrice(d.entry, chart.symbol, digits: digits),
                      style: AppText.monoBig.copyWith(
                        fontSize: 19,
                        color: d.entry != 0 ? AppColors.inkStrong : AppColors.inkMute,
                      ),
                    ),
                  ),
                  StatusChip(label: 'LIVE', color: color, solid: true, fontSize: 9),
                ],
              ),
            )
          else
            TextField(
              controller: ctrl,
              focusNode: focus,
              enabled: !_submitting,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              onSubmitted: (_) => focus.unfocus(),
              onTapOutside: (_) => focus.unfocus(),
              style: AppText.monoBig.copyWith(fontSize: 19),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                errorText: error,
                errorStyle: const TextStyle(fontFamily: 'Manrope', fontSize: 11, fontWeight: FontWeight.w600),
                suffixIcon: role == OrderLineRole.entry
                    ? const Padding(
                        padding: EdgeInsets.only(right: 10),
                        child: Icon(Icons.edit_rounded, size: 15, color: AppColors.inkMute),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
              ),
            ),
          const SizedBox(height: 7),
          Text(
            error != null && isMarketEntry ? error : hint,
            style: AppText.small.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: error != null ? AppColors.down : AppColors.inkMute,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRiskStrip(ChartController chart, OrderDraft d, AppController app) {
    final acc = app.currentAccount;
    final riskText = acc != null && acc.riskPct > 0
        ? '${acc.riskPct.toStringAsFixed(acc.riskPct % 1 == 0 ? 0 : 2)}%'
        : '—';
    final riskPts = formatPoints((d.entry - d.sl).abs(), chart.digits);
    final risk = (d.entry - d.sl).abs();
    final rr = risk > 0 ? (d.tp - d.entry).abs() / risk : 0.0;

    Widget cell(String label, String value, {Color? color}) {
      return Expanded(
        child: Column(
          children: [
            Text(label.toUpperCase(), style: AppText.micro, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(
              value,
              style: AppText.mono.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: color ?? AppColors.inkStrong,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
      decoration: BoxDecoration(
        color: AppColors.glass,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          cell('Risk / trade', riskText),
          Container(width: 1, height: 26, color: AppColors.line),
          cell('Stop', riskPts, color: ChartLineColors.sl),
          Container(width: 1, height: 26, color: AppColors.line),
          cell('Target', '${rr.toStringAsFixed(2)}R', color: d.tpManual ? AppColors.warn : ChartLineColors.tp),
        ],
      ),
    );
  }

  Widget _buildSubmitRow(ChartController chart, OrderDraft d, AppController app) {
    final disabledReason = chart.validateDraft() ??
        (!app.canTrade ? (app.tradeBlockReason ?? 'Trading is disabled on this account.') : null);
    final hasFieldError = _errors.values.any((e) => e != null);
    final busy = app.tradeBusy || _submitting;
    final sideColor = d.isBuy ? AppColors.up : AppColors.down;
    final label = 'Place ${d.type.label}';
    final rewardPts = formatPoints((d.tp - d.entry).abs(), chart.digits);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (disabledReason != null && !busy)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              disabledReason,
              textAlign: TextAlign.center,
              style: AppText.small.copyWith(color: AppColors.warn, fontWeight: FontWeight.w600),
            ),
          ),
        GradientButton(
          label: busy ? 'Sending to broker…' : '$label · TP $rewardPts',
          icon: d.isBuy ? Icons.trending_up_rounded : Icons.trending_down_rounded,
          height: 52,
          busy: busy,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: d.isBuy
                ? const [Color(0xFF2ED3A2), Color(0xFF149B7C)]
                : const [Color(0xFFFF7B8F), Color(0xFFD9435C)],
          ),
          onPressed: (disabledReason != null || hasFieldError || busy) ? null : _submit,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: sideColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              d.isBuy ? 'Buy order · stop below, target above' : 'Sell order · stop above, target below',
              style: AppText.small.copyWith(fontWeight: FontWeight.w500, color: AppColors.inkMute),
            ),
          ],
        ),
      ],
    );
  }
}

class _MiniActionChip extends StatelessWidget {
  const _MiniActionChip({
    required this.label,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Manrope',
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.1,
              color: color,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: content,
      ),
    );
  }
}
