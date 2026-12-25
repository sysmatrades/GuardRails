import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../models/models.dart';
import '../state/chart_controller.dart';
import 'chart_geometry.dart';

/// Colours shared between the chart painter and the order ticket so the lines
/// and the price fields always agree.
class ChartLineColors {
  ChartLineColors._();

  static const entryBuy = Color(0xFF4F8CFF);
  static const entryBuyBadge = Color(0xFF3F6FE0);
  static const entrySell = Color(0xFFFF9800);
  static const entrySellBadge = Color(0xFFD97706);
  static const sl = Color(0xFFEF5350);
  static const slBadge = Color(0xFFD93B48);
  static const tp = Color(0xFF26A69A);
  static const tpBadge = Color(0xFF1B9C8A);
  static const manual = Color(0xFFF6C266);
}

/// Chart-specific colours (TradingView-style candles, polished order lines).
class ChartPalette {
  ChartPalette._();

  static const bgTop = Color(0xFF0A111D);
  static const bgBottom = Color(0xFF070B13);
  static const axisBg = Color(0xFF090E17);
  static const grid = Color(0xFF141D2B);
  static const axisLine = Color(0xFF192334);
  static const axisText = Color(0xFF7C8AA0);
  static const legendBg = Color(0xFF0A101B);
  static const tooltipBg = Color(0xFF172134);

  static const up = Color(0xFF26A69A);
  static const down = Color(0xFFEF5350);
  static const upBadge = Color(0xFF1B9C8A);
  static const downBadge = Color(0xFFD93B48);

  static const entryBuy = ChartLineColors.entryBuy;
  static const entryBuyBadge = ChartLineColors.entryBuyBadge;
  static const entrySell = ChartLineColors.entrySell;
  static const entrySellBadge = ChartLineColors.entrySellBadge;
  static const sl = ChartLineColors.sl;
  static const slBadge = ChartLineColors.slBadge;
  static const tp = ChartLineColors.tp;
  static const tpBadge = ChartLineColors.tpBadge;

  static const bid = Color(0xFF5B8CFF);
  static const ask = Color(0xFFF6A54A);
  static const crosshair = Color(0xFFB9C5DA);
  static const manual = ChartLineColors.manual;

  static const monoFamily = 'JetBrainsMono';
}

const _monthsShort = [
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

class CandleChartPainter extends CustomPainter {
  CandleChartPainter({
    required this.candles,
    required this.symbol,
    required this.timeframe,
    required this.viewport,
    required this.bid,
    required this.ask,
    required this.draft,
    required this.positions,
    required this.activeRole,
    required this.crosshair,
    required this.crosshairIndex,
    required this.rangeOverride,
  });

  final List<Candle> candles;
  final String symbol;
  final String timeframe;
  final ChartViewport viewport;
  final double? bid;
  final double? ask;
  final OrderDraft? draft;
  final List<Position> positions;
  final OrderLineRole? activeRole;
  final Offset? crosshair;
  final int? crosshairIndex;
  final (double, double)? rangeOverride;

  @override
  bool shouldRepaint(covariant CandleChartPainter old) {
    return !identical(old.candles, candles) ||
        old.symbol != symbol ||
        old.timeframe != timeframe ||
        old.viewport != viewport ||
        old.bid != bid ||
        old.ask != ask ||
        !_draftEquals(old.draft, draft) ||
        !identical(old.positions, positions) ||
        old.activeRole != activeRole ||
        old.crosshair != crosshair ||
        old.crosshairIndex != crosshairIndex ||
        old.rangeOverride != rangeOverride;
  }

  bool _draftEquals(OrderDraft? a, OrderDraft? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return a.type == b.type &&
        a.entry == b.entry &&
        a.sl == b.sl &&
        a.tp == b.tp &&
        a.tpManual == b.tpManual;
  }

  // -------------------------------------------------------------------------
  // Paint
  // -------------------------------------------------------------------------

  @override
  void paint(Canvas canvas, Size size) {
    final layout = computeChartLayout(
      size: size,
      candles: candles,
      candlesToShow: viewport.candlesToShow,
      rightOffset: viewport.rightOffset,
      symbol: symbol,
      bid: bid,
      ask: ask,
      draft: draft,
      positions: positions,
      rangeOverride: rangeOverride,
      priceShift: viewport.priceShift,
      priceZoom: viewport.priceZoom,
    );
    final plot = layout.plotRect;

    _paintBackground(canvas, size, layout);
    _paintGrid(canvas, size, layout);
    _paintAxisLines(canvas, size, layout);

    canvas.save();
    canvas.clipRect(plot);
    _paintZones(canvas, layout, plot);
    _paintCandles(canvas, layout);
    _paintPositionLines(canvas, layout);
    _paintDraftLines(canvas, layout);
    _paintLastPriceLines(canvas, layout);
    canvas.restore();

    _paintLegend(canvas, layout);
    _paintPills(canvas, layout, plot);
    _paintAxisBadges(canvas, layout);
    _paintCrosshair(canvas, size, layout, plot);
    _paintDragChip(canvas, layout);
  }

  // -------------------------------------------------------------------------
  // Background / grid / axes
  // -------------------------------------------------------------------------

  void _paintBackground(Canvas canvas, Size size, ChartLayout layout) {
    final bg = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        const [ChartPalette.bgTop, ChartPalette.bgBottom],
      );
    canvas.drawRect(Offset.zero & size, bg);

    final axisBg = Paint()..color = ChartPalette.axisBg;
    canvas.drawRect(
      Rect.fromLTWH(layout.plotWidth, 0, layout.axisWidth, layout.plotHeight),
      axisBg,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, layout.plotHeight, size.width, ChartLayout.timeAxisHeight),
      axisBg,
    );
  }

  void _paintGrid(Canvas canvas, Size size, ChartLayout layout) {
    final plot = layout.plotRect;
    final gridPaint = Paint()
      ..color = ChartPalette.grid
      ..strokeWidth = 1.0;

    // Horizontal grid + price labels.
    final step = _niceStep(layout.range / 5.2);
    if (step > 0) {
      final firstMul = (layout.minPrice / step).ceil();
      final lastMul = (layout.maxPrice / step).floor();
      final labelStyle = TextStyle(
        fontFamily: ChartPalette.monoFamily,
        fontSize: 9.5,
        fontWeight: FontWeight.w500,
        color: ChartPalette.axisText.withValues(alpha: 0.9),
        height: 1.0,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      );
      for (var m = firstMul; m <= lastMul; m++) {
        final price = m * step;
        final y = layout.yForPrice(price);
        if (y < plot.top + 1 || y > plot.bottom - 1) continue;
        canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
        final tp = _text(_axisPrice(price, layout.digits), labelStyle);
        if (y >= 9 && y <= plot.bottom - 9) {
          tp.paint(canvas, Offset(size.width - tp.width - 6, y - tp.height / 2));
        }
      }
    }

    // Vertical grid + time labels.
    final tickEvery = _niceTickEvery(layout.slotWidth);
    final startIdx = math.max(0, (layout.rightIndex - layout.candlesToShow).floor());
    final endIdx = math.min(candles.length - 1, layout.rightIndex.ceil());
    final timeStyle = TextStyle(
      fontFamily: ChartPalette.monoFamily,
      fontSize: 9.5,
      fontWeight: FontWeight.w500,
      color: ChartPalette.axisText.withValues(alpha: 0.9),
      height: 1.0,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    var lastLabelRight = -1e9;
    for (var i = startIdx; i <= endIdx; i++) {
      if (i < 0 || i % tickEvery != 0) continue;
      final x = layout.xCenter(i);
      if (x < plot.left + 2 || x > plot.right - 2) continue;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), gridPaint);
      final tp = _text(_timeLabel(localTime(candles[i].time)), timeStyle);
      final left = (x - tp.width / 2).clamp(4.0, layout.plotWidth - tp.width - 4).toDouble();
      if (left >= lastLabelRight + 14) {
        tp.paint(canvas, Offset(left, layout.plotHeight + (ChartLayout.timeAxisHeight - tp.height) / 2));
        lastLabelRight = left + tp.width;
      }
    }
  }

  void _paintAxisLines(Canvas canvas, Size size, ChartLayout layout) {
    final paint = Paint()
      ..color = ChartPalette.axisLine
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(layout.plotWidth + 0.5, 0),
      Offset(layout.plotWidth + 0.5, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(0, layout.plotHeight + 0.5),
      Offset(size.width, layout.plotHeight + 0.5),
      paint,
    );
  }

  // -------------------------------------------------------------------------
  // Series
  // -------------------------------------------------------------------------

  void _paintZones(Canvas canvas, ChartLayout layout, Rect plot) {
    final d = draft;
    if (d == null) return;
    _paintZone(canvas, plot, layout.yForPrice(d.entry), layout.yForPrice(d.sl), ChartPalette.down);
    _paintZone(canvas, plot, layout.yForPrice(d.entry), layout.yForPrice(d.tp), ChartPalette.up);
  }

  void _paintZone(Canvas canvas, Rect plot, double yEntry, double yOther, Color color) {
    final top = math.min(yEntry, yOther);
    final bottom = math.max(yEntry, yOther);
    if (bottom - top < 0.5) return;
    final rect = Rect.fromLTRB(plot.left, top, plot.right, bottom);
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, yEntry),
        Offset(0, yOther),
        [color.withValues(alpha: 0.14), color.withValues(alpha: 0.02)],
      );
    canvas.drawRect(rect, paint);
  }

  void _paintCandles(Canvas canvas, ChartLayout layout) {
    if (candles.isEmpty) return;
    final start = math.max(0, (layout.rightIndex - layout.candlesToShow).floor() - 1);
    final end = math.min(candles.length - 1, layout.rightIndex.ceil() + 1);
    if (start > end) return;

    final bodyW = (layout.slotWidth * 0.66).clamp(1.1, 18.0).toDouble();
    final wickPaint = Paint()
      ..strokeWidth = bodyW >= 4.5 ? 1.15 : (bodyW >= 2.6 ? 1.0 : 0.9)
      ..strokeCap = StrokeCap.butt;
    final bodyPaint = Paint();

    for (var i = start; i <= end; i++) {
      final c = candles[i];
      final x = layout.xCenter(i);
      if (x < -bodyW || x > layout.plotWidth + bodyW) continue;

      final yO = layout.yForPrice(c.open);
      final yC = layout.yForPrice(c.close);
      final yH = layout.yForPrice(c.high);
      final yL = layout.yForPrice(c.low);
      final up = c.close >= c.open;
      final color = up ? ChartPalette.up : ChartPalette.down;

      wickPaint.color = color;
      canvas.drawLine(Offset(x, yH), Offset(x, yL), wickPaint);

      final top = math.min(yO, yC);
      final bottom = math.max(yO, yC);
      final h = math.max(bottom - top, 1.15);
      final rect = Rect.fromCenter(
        center: Offset(x, (top + bottom) / 2),
        width: bodyW,
        height: h,
      );
      bodyPaint.color = color;
      if (bodyW >= 2.6) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(math.min(1.3, bodyW / 4))),
          bodyPaint,
        );
      } else {
        canvas.drawRect(rect, bodyPaint);
      }
    }
  }

  void _paintPositionLines(Canvas canvas, ChartLayout layout) {
    final wanted = symbol.toUpperCase();
    for (final p in positions) {
      if (p.symbol.toUpperCase() != wanted) continue;
      final sideColor = p.isBuy ? ChartPalette.entryBuy : ChartPalette.entrySell;
      _paintGlowLine(canvas, layout, layout.yForPrice(p.openPrice), sideColor,
          width: 1.3, glow: 0.12, glowWidth: 4.5, opacity: 0.92);
      if (p.sl != null && p.sl! > 0) {
        _dashedLine(
          canvas,
          Offset(0, layout.yForPrice(p.sl!)),
          Offset(layout.plotWidth, layout.yForPrice(p.sl!)),
          Paint()
            ..color = ChartPalette.sl.withValues(alpha: 0.82)
            ..strokeWidth = 1.1,
          dash: 5,
          gap: 4,
        );
      }
      if (p.tp != null && p.tp! > 0) {
        _dashedLine(
          canvas,
          Offset(0, layout.yForPrice(p.tp!)),
          Offset(layout.plotWidth, layout.yForPrice(p.tp!)),
          Paint()
            ..color = ChartPalette.tp.withValues(alpha: 0.82)
            ..strokeWidth = 1.1,
          dash: 5,
          gap: 4,
        );
      }
    }
  }

  void _paintDraftLines(Canvas canvas, ChartLayout layout) {
    final d = draft;
    if (d == null) return;

    double yFor(OrderLineRole role) {
      switch (role) {
        case OrderLineRole.entry:
          return layout.yForPrice(d.entry);
        case OrderLineRole.sl:
          return layout.yForPrice(d.sl);
        case OrderLineRole.tp:
          return layout.yForPrice(d.tp);
      }
    }

    // Draw non-active lines first so the dragged line stays on top.
    for (final role in const [OrderLineRole.sl, OrderLineRole.tp, OrderLineRole.entry]) {
      if (role == activeRole) continue;
      final color = _roleColor(role, d);
      final width = role == OrderLineRole.entry ? 1.8 : 1.5;
      _paintGlowLine(canvas, layout, yFor(role), color,
          width: width, glow: 0.16, glowWidth: 5.0, opacity: 1);
    }
    final active = activeRole;
    if (active != null) {
      _paintGlowLine(canvas, layout, yFor(active), _roleColor(active, d),
          width: 2.3, glow: 0.34, glowWidth: 8.0, opacity: 1);
    }

    // Grab handles on the right edge of the plot make it obvious the lines can
    // be dragged and give a comfortable target under a thumb.
    for (final role in const [OrderLineRole.sl, OrderLineRole.tp, OrderLineRole.entry]) {
      _paintLineHandle(canvas, layout, yFor(role), _roleColor(role, d), role == active);
    }
  }

  void _paintLineHandle(Canvas canvas, ChartLayout layout, double y, Color color, bool active) {
    if (!y.isFinite) return;
    final c = Offset(layout.plotWidth - (active ? 15 : 14), y);
    final r = active ? 8.2 : 7.0;
    canvas.drawCircle(
      c + const Offset(0, 1.5),
      r + 3.5,
      Paint()
        ..color = color.withValues(alpha: active ? 0.42 : 0.26)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF080D16));
    canvas.drawCircle(c, r - 1.4, Paint()..color = color);
    canvas.drawCircle(
      c,
      r - 0.4,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: active ? 0.95 : 0.55),
    );
    final grip = Paint()
      ..color = Colors.white.withValues(alpha: 0.95)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c + const Offset(-2.6, -1.7), c + const Offset(2.6, -1.7), grip);
    canvas.drawLine(c + const Offset(-2.6, 1.7), c + const Offset(2.6, 1.7), grip);
  }

  Color _roleColor(OrderLineRole role, OrderDraft d) {
    switch (role) {
      case OrderLineRole.entry:
        return d.isBuy ? ChartPalette.entryBuy : ChartPalette.entrySell;
      case OrderLineRole.sl:
        return ChartPalette.sl;
      case OrderLineRole.tp:
        return ChartPalette.tp;
    }
  }

  void _paintGlowLine(
    Canvas canvas,
    ChartLayout layout,
    double y,
    Color color, {
    required double width,
    required double glow,
    required double glowWidth,
    required double opacity,
  }) {
    if (!y.isFinite) return;
    final glowPaint = Paint()
      ..color = color.withValues(alpha: glow)
      ..strokeWidth = glowWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(layout.plotWidth, y), glowPaint);
    final linePaint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..strokeWidth = width;
    canvas.drawLine(Offset(0, y), Offset(layout.plotWidth, y), linePaint);
  }

  void _paintLastPriceLines(Canvas canvas, ChartLayout layout) {
    final plot = layout.plotRect;

    // Wide spreads get separate bid/ask guides; tight spreads stay clean.
    final b = bid;
    final a = ask;
    if (b != null && a != null) {
      final yB = layout.yForPrice(b);
      final yA = layout.yForPrice(a);
      final inB = yB >= plot.top && yB <= plot.bottom;
      final inA = yA >= plot.top && yA <= plot.bottom;
      if (inB && inA && (yA - yB).abs() >= 2.5) {
        _dashedLine(
          canvas,
          Offset(0, yB),
          Offset(layout.plotWidth, yB),
          Paint()
            ..color = ChartPalette.bid.withValues(alpha: 0.55)
            ..strokeWidth = 1.0,
          dash: 1.5,
          gap: 3,
        );
        _dashedLine(
          canvas,
          Offset(0, yA),
          Offset(layout.plotWidth, yA),
          Paint()
            ..color = ChartPalette.ask.withValues(alpha: 0.55)
            ..strokeWidth = 1.0,
          dash: 1.5,
          gap: 3,
        );
      }
    }

    if (candles.isEmpty) return;
    final last = candles.last;
    final y = layout.yForPrice(last.close);
    if (y < plot.top || y > plot.bottom) return;
    final up = last.close >= last.open;
    _dashedLine(
      canvas,
      Offset(0, y),
      Offset(layout.plotWidth, y),
      Paint()
        ..color = (up ? ChartPalette.up : ChartPalette.down).withValues(alpha: 0.7)
        ..strokeWidth = 1.0,
      dash: 4,
      gap: 4,
    );
  }

  // -------------------------------------------------------------------------
  // Legend, pills, axis badges
  // -------------------------------------------------------------------------

  Candle? get _legendCandle {
    if (candles.isEmpty) return null;
    if (crosshair != null && crosshairIndex != null) {
      final i = crosshairIndex!.clamp(0, candles.length - 1);
      return candles[i];
    }
    return candles.last;
  }

  void _paintLegend(Canvas canvas, ChartLayout layout) {
    final c = _legendCandle;
    if (c == null) return;
    final d = layout.digits;
    const labelStyle = TextStyle(
      fontFamily: ChartPalette.monoFamily,
      fontSize: 9,
      fontWeight: FontWeight.w500,
      color: ChartPalette.axisText,
      height: 1.0,
    );
    final valueStyle = TextStyle(
      fontFamily: ChartPalette.monoFamily,
      fontSize: 9,
      fontWeight: FontWeight.w600,
      color: const Color(0xFFD7DFEC),
      height: 1.0,
    );
    final closeStyle = valueStyle.copyWith(
      color: c.close >= c.open ? ChartPalette.up : ChartPalette.down,
    );
    final tp = TextPainter(
      text: TextSpan(
        style: labelStyle,
        children: [
          const TextSpan(text: 'O '),
          TextSpan(text: formatPrice(c.open, symbol, digits: d), style: valueStyle),
          const TextSpan(text: '  H '),
          TextSpan(text: formatPrice(c.high, symbol, digits: d), style: valueStyle),
          const TextSpan(text: '  L '),
          TextSpan(text: formatPrice(c.low, symbol, digits: d), style: valueStyle),
          const TextSpan(text: '  C '),
          TextSpan(text: formatPrice(c.close, symbol, digits: d), style: closeStyle),
        ],
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final rect = Rect.fromLTWH(layout.plotLeft + 6, 6, tp.width + 14, tp.height + 8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()..color = ChartPalette.legendBg.withValues(alpha: 0.74),
    );
    tp.paint(canvas, Offset(rect.left + 7, rect.top + 4));
  }

  void _paintPills(Canvas canvas, ChartLayout layout, Rect plot) {
    final left = <_PillSpec>[];
    final right = <_PillSpec>[];
    final d = draft;
    if (d != null) {
      final risk = (d.entry - d.sl).abs();
      final reward = (d.tp - d.entry).abs();
      final rr = risk > 0 ? reward / risk : 0.0;
      final sideColor = d.isBuy ? ChartPalette.entryBuyBadge : ChartPalette.entrySellBadge;

      // Entry pill.
      left.add(_PillSpec(
        y: layout.yForPrice(d.entry),
        text: d.type.shortLabel,
        bg: sideColor,
        secondary: d.isMarket ? 'LIVE' : '',
        secondaryColor: const Color(0xFF9FB4D8),
        role: OrderLineRole.entry,
        visible: true,
      ));

      // SL pill.
      left.add(_PillSpec(
        y: layout.yForPrice(d.sl),
        text: 'SL',
        bg: ChartPalette.slBadge,
        secondary: formatPoints(risk, layout.digits),
        role: OrderLineRole.sl,
        visible: true,
      ));

      // TP pill: shows R:R and distance; amber when manually moved off 3.25R.
      final tpSecondary = d.tpManual
          ? 'MANUAL · ${rr.toStringAsFixed(2)}R · ${formatPoints(reward, layout.digits)}'
          : '${rr.toStringAsFixed(2)}R · ${formatPoints(reward, layout.digits)}';
      left.add(_PillSpec(
        y: layout.yForPrice(d.tp),
        text: 'TP',
        bg: ChartPalette.tpBadge,
        secondary: tpSecondary,
        secondaryColor: d.tpManual ? ChartPalette.manual : null,
        role: OrderLineRole.tp,
        visible: true,
      ));
    }

    final wanted = symbol.toUpperCase();
    for (final p in positions) {
      if (p.symbol.toUpperCase() != wanted) continue;
      right.add(_PillSpec(
        y: layout.yForPrice(p.openPrice),
        text: '${p.type.toUpperCase()} ${formatVolume(p.volume)}  ${_signedMoney(p.profit)}',
        bg: p.isBuy ? ChartPalette.entryBuyBadge : ChartPalette.entrySellBadge,
        visible: true,
      ));
      if (p.sl != null && p.sl! > 0) {
        right.add(_PillSpec(
          y: layout.yForPrice(p.sl!),
          text: 'SL ${formatPrice(p.sl, symbol, digits: layout.digits)}',
          bg: ChartPalette.slBadge,
          visible: true,
        ));
      }
      if (p.tp != null && p.tp! > 0) {
        right.add(_PillSpec(
          y: layout.yForPrice(p.tp!),
          text: 'TP ${formatPrice(p.tp, symbol, digits: layout.digits)}',
          bg: ChartPalette.tpBadge,
          visible: true,
        ));
      }
    }

    // Hide pills whose price is scrolled out of the visible plot.
    bool inPlot(_PillSpec s) => s.y >= plot.top - 1 && s.y <= plot.bottom + 1;
    final leftVisible = left.where(inPlot).toList();
    final rightVisible = right.where(inPlot).toList();
    _stackPills(leftVisible, plot.top, plot.bottom);
    _stackPills(rightVisible, plot.top, plot.bottom);

    for (final spec in leftVisible) {
      _paintLeftPill(canvas, layout, spec, active: spec.role == activeRole);
    }
    for (final spec in rightVisible) {
      _paintRightPill(canvas, layout, spec);
    }
  }

  void _stackPills(List<_PillSpec> specs, double top, double bottom) {
    if (specs.isEmpty) return;
    const gap = 22.0;
    specs.sort((a, b) => a.y.compareTo(b.y));
    for (final s in specs) {
      s.y = s.y.clamp(top + gap / 2, bottom - gap / 2).toDouble();
    }
    for (var i = 1; i < specs.length; i++) {
      if (specs[i].y < specs[i - 1].y + gap) specs[i].y = specs[i - 1].y + gap;
    }
    if (specs.last.y > bottom - gap / 2) {
      specs.last.y = bottom - gap / 2;
      for (var i = specs.length - 2; i >= 0; i--) {
        if (specs[i].y > specs[i + 1].y - gap) specs[i].y = specs[i + 1].y - gap;
      }
    }
  }

  void _paintLeftPill(Canvas canvas, ChartLayout layout, _PillSpec spec, {required bool active}) {
    const padH = 7.0;
    const padV = 4.5;
    final tp = _text(
      spec.text,
      const TextStyle(
        fontFamily: ChartPalette.monoFamily,
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        height: 1.0,
        letterSpacing: 0.2,
      ),
    );
    final h = tp.height + padV * 2;
    final rect = Rect.fromLTWH(layout.plotLeft + 6, spec.y - h / 2, tp.width + padH * 2, h);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(6));

    canvas.drawRRect(
      rr.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(rr, Paint()..color = spec.bg);
    if (active) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.95),
      );
    }
    tp.paint(canvas, Offset(rect.left + padH, spec.y - tp.height / 2));

    if (spec.secondary.isNotEmpty) {
      final sec = _text(
        spec.secondary,
        TextStyle(
          fontFamily: ChartPalette.monoFamily,
          fontSize: 9.0,
          fontWeight: FontWeight.w600,
          color: spec.secondaryColor ?? const Color(0xFF93A2BA),
          height: 1.0,
        ),
      );
      final secRect = Rect.fromLTWH(
        rect.right + 4,
        spec.y - (sec.height + 5) / 2,
        sec.width + 10,
        sec.height + 5,
      );
      final maxRight = layout.plotWidth - 4;
      if (secRect.right <= maxRight + 1) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(secRect, const Radius.circular(5)),
          Paint()..color = ChartPalette.bgBottom.withValues(alpha: 0.78),
        );
        sec.paint(canvas, Offset(secRect.left + 5, spec.y - sec.height / 2));
      }
    }
  }

  void _paintRightPill(Canvas canvas, ChartLayout layout, _PillSpec spec) {
    const padH = 7.0;
    const padV = 4.5;
    final tp = _text(
      spec.text,
      const TextStyle(
        fontFamily: ChartPalette.monoFamily,
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        height: 1.0,
        letterSpacing: 0.1,
      ),
    );
    final h = tp.height + padV * 2;
    final w = tp.width + padH * 2;
    final rect = Rect.fromLTWH(layout.plotWidth - 6 - w, spec.y - h / 2, w, h);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    canvas.drawRRect(
      rr.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(rr, Paint()..color = spec.bg.withValues(alpha: 0.96));
    tp.paint(canvas, Offset(rect.left + padH, spec.y - tp.height / 2));
  }

  void _paintAxisBadges(Canvas canvas, ChartLayout layout) {
    final badges = <_AxisBadge>[];

    final d = draft;
    if (d != null) {
      badges.add(_AxisBadge(
        y: layout.yForPrice(d.entry),
        bg: d.isBuy ? ChartPalette.entryBuyBadge : ChartPalette.entrySellBadge,
        text: _axisPrice(d.entry, layout.digits),
        active: activeRole == OrderLineRole.entry,
      ));
      badges.add(_AxisBadge(
        y: layout.yForPrice(d.sl),
        bg: ChartPalette.slBadge,
        text: _axisPrice(d.sl, layout.digits),
        active: activeRole == OrderLineRole.sl,
      ));
      badges.add(_AxisBadge(
        y: layout.yForPrice(d.tp),
        bg: ChartPalette.tpBadge,
        text: _axisPrice(d.tp, layout.digits),
        active: activeRole == OrderLineRole.tp,
      ));
    }

    final wanted = symbol.toUpperCase();
    for (final p in positions) {
      if (p.symbol.toUpperCase() != wanted) continue;
      badges.add(_AxisBadge(
        y: layout.yForPrice(p.openPrice),
        bg: p.isBuy ? ChartPalette.entryBuyBadge : ChartPalette.entrySellBadge,
        text: '${p.type.toUpperCase()} ${formatVolume(p.volume)}',
      ));
    }

    if (candles.isNotEmpty) {
      final last = candles.last;
      final y = layout.yForPrice(last.close);
      // Only show the live-price badge while the latest candle is in view.
      if (y >= layout.plotTop - 1 && y <= layout.plotHeight + 1) {
        badges.add(_AxisBadge(
          y: y,
          bg: last.close >= last.open ? ChartPalette.upBadge : ChartPalette.downBadge,
          text: _axisPrice(last.close, layout.digits),
        ));
      }
    }

    if (badges.isEmpty) return;

    const h = 18.0;
    const step = 20.5;
    final minY = 3 + h / 2;
    final maxY = layout.plotHeight - 3 - h / 2;

    badges.sort((a, b) => a.y.compareTo(b.y));
    for (final b in badges) {
      b.y = b.y.clamp(minY, maxY).toDouble();
    }
    for (var i = 1; i < badges.length; i++) {
      if (badges[i].y < badges[i - 1].y + step) badges[i].y = badges[i - 1].y + step;
    }
    if (badges.last.y > maxY) {
      badges.last.y = maxY;
      for (var i = badges.length - 2; i >= 0; i--) {
        if (badges[i].y > badges[i + 1].y - step) badges[i].y = badges[i + 1].y - step;
      }
    }
    // Extremely short charts: fall back to the ideal positions.
    if (badges.first.y < minY) {
      for (final b in badges) {
        b.y = b.y.clamp(minY, maxY).toDouble();
      }
    }

    final style = const TextStyle(
      fontFamily: ChartPalette.monoFamily,
      fontSize: 9.5,
      fontWeight: FontWeight.w700,
      color: Colors.white,
      height: 1.0,
      letterSpacing: -0.1,
    );
    for (final b in badges) {
      final rect = Rect.fromLTWH(layout.plotWidth + 3, b.y - h / 2, layout.axisWidth - 6, h);
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(5));
      if (b.active) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(2.5), const Radius.circular(7)),
          Paint()..color = b.bg.withValues(alpha: 0.4),
        );
      }
      canvas.drawRRect(
        rr.shift(const Offset(0, 1)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
      canvas.drawRRect(rr, Paint()..color = b.bg);
      if (b.active) {
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1
            ..color = Colors.white.withValues(alpha: 0.92),
        );
      }
      final tp = _text(b.text, style);
      canvas.save();
      canvas.clipRRect(rr);
      tp.paint(
        canvas,
        Offset(
          rect.left + (rect.width - tp.width) / 2,
          b.y - tp.height / 2,
        ),
      );
      canvas.restore();
    }
  }

  // -------------------------------------------------------------------------
  // Crosshair & drag tooltip
  // -------------------------------------------------------------------------

  void _paintCrosshair(Canvas canvas, Size size, ChartLayout layout, Rect plot) {
    final point = crosshair;
    if (point == null) return;
    final x = crosshairIndex != null
        ? layout.xCenter(crosshairIndex!)
        : point.dx.clamp(plot.left, plot.right).toDouble();
    final y = point.dy.clamp(plot.top, plot.bottom).toDouble();
    final xVisible = x >= plot.left && x <= plot.right;

    final linePaint = Paint()
      ..color = ChartPalette.crosshair.withValues(alpha: 0.45)
      ..strokeWidth = 1.0;

    if (xVisible) {
      _dashedLine(canvas, Offset(x, plot.top), Offset(x, plot.bottom), linePaint, dash: 3.5, gap: 3.5);
    }
    _dashedLine(canvas, Offset(plot.left, y), Offset(plot.right, y), linePaint, dash: 3.5, gap: 3.5);

    canvas.drawCircle(
      Offset(x, y),
      2.8,
      Paint()..color = ChartPalette.crosshair.withValues(alpha: 0.95),
    );

    // Price tag on the right axis.
    final price = layout.priceForY(y);
    _paintDarkChip(
      canvas,
      text: _axisPrice(price, layout.digits),
      left: layout.plotWidth + 2,
      right: size.width - 2,
      centerY: y,
    );

    // Time tag on the bottom axis.
    if (xVisible && crosshairIndex != null) {
      final idx = crosshairIndex!.clamp(0, candles.length - 1);
      final label = _crosshairTime(localTime(candles[idx].time));
      final tp = _text(
        label,
        const TextStyle(
          fontFamily: ChartPalette.monoFamily,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          height: 1.0,
        ),
      );
      final w = tp.width + 14;
      final left = (x - w / 2).clamp(2.0, layout.plotWidth - w - 2).toDouble();
      final rect = Rect.fromLTWH(left, layout.plotHeight + 3, w, 18);
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(5));
      canvas.drawRRect(rr, Paint()..color = ChartPalette.tooltipBg);
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withValues(alpha: 0.16),
      );
      tp.paint(canvas, Offset(left + 7, rect.center.dy - tp.height / 2));
    }
  }

  void _paintDragChip(Canvas canvas, ChartLayout layout) {
    final role = activeRole;
    final d = draft;
    if (role == null || d == null) return;

    final color = _roleColor(role, d);
    final String label;
    if (role == OrderLineRole.entry) {
      label = '${d.type.shortLabel}  ${formatPrice(d.entry, symbol, digits: layout.digits)}';
    } else if (role == OrderLineRole.sl) {
      final dist = (d.entry - d.sl).abs();
      label = 'SL  ${formatPrice(d.sl, symbol, digits: layout.digits)}  ·  ${formatPoints(dist, layout.digits)}';
    } else {
      final dist = (d.tp - d.entry).abs();
      final risk = (d.entry - d.sl).abs();
      final rr = risk > 0 ? dist / risk : 0.0;
      label = 'TP  ${formatPrice(d.tp, symbol, digits: layout.digits)}  ·  ${rr.toStringAsFixed(2)}R  ·  ${formatPoints(dist, layout.digits)}';
    }

    final tp = _text(
      label,
      const TextStyle(
        fontFamily: ChartPalette.monoFamily,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        height: 1.0,
        letterSpacing: 0.1,
      ),
    );
    final w = tp.width + 24;
    final h = 26.0;
    final left = ((layout.plotWidth - w) / 2).clamp(4.0, math.max(4.0, layout.plotWidth - w - 4)).toDouble();
    final top = layout.plotHeight - h - 12;
    final rect = Rect.fromLTWH(left, top, w, h);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(13));
    canvas.drawRRect(
      rr.shift(const Offset(0, 2)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(rr, Paint()..color = ChartPalette.tooltipBg.withValues(alpha: 0.97));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = color.withValues(alpha: 0.75),
    );
    canvas.drawCircle(Offset(rect.left + 10, rect.center.dy), 3, Paint()..color = color);
    tp.paint(canvas, Offset(rect.left + 17, rect.center.dy - tp.height / 2));
  }

  void _paintDarkChip(
    Canvas canvas, {
    required String text,
    required double left,
    required double right,
    required double centerY,
    double height = 18,
  }) {
    final tp = _text(
      text,
      const TextStyle(
        fontFamily: ChartPalette.monoFamily,
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        height: 1.0,
        fontFeatures: [ui.FontFeature.tabularFigures()],
      ),
    );
    final w = math.min(right - left, tp.width + 10);
    final rect = Rect.fromLTWH(right - w, centerY - height / 2, w, height);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(5));
    canvas.drawRRect(rr, Paint()..color = ChartPalette.tooltipBg);
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.2),
    );
    canvas.save();
    canvas.clipRRect(rr);
    tp.paint(canvas, Offset(rect.left + (rect.width - tp.width) / 2, centerY - tp.height / 2));
    canvas.restore();
  }

  // -------------------------------------------------------------------------
  // Small helpers
  // -------------------------------------------------------------------------

  TextPainter _text(String text, TextStyle style) {
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void _dashedLine(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint, {
    double dash = 4,
    double gap = 4,
  }) {
    final total = (b - a).distance;
    if (total <= 0 || dash <= 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final end = math.min(d + dash, total);
      canvas.drawLine(a + dir * d, a + dir * end, paint);
      d += dash + gap;
    }
  }

  String _axisPrice(double value, int digits) {
    final fixed = value.toStringAsFixed(digits);
    if (value.abs() < 1000) return fixed;
    final negative = fixed.startsWith('-');
    final body = negative ? fixed.substring(1) : fixed;
    final dot = body.indexOf('.');
    final intPart = dot == -1 ? body : body.substring(0, dot);
    final frac = dot == -1 ? '' : body.substring(dot);
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
      buf.write(intPart[i]);
    }
    return '${negative ? '-' : ''}$buf$frac';
  }

  String _timeLabel(DateTime dt) {
    if (timeframe == 'D1') return '${_monthsShort[dt.month - 1]} ${dt.day}';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (timeframe == 'H4') {
      return dt.hour == 0 && dt.minute == 0 ? '${_monthsShort[dt.month - 1]} ${dt.day}' : '$hh:$mm';
    }
    return '$hh:$mm';
  }

  String _crosshairTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (timeframe == 'D1') {
      return '${_monthsShort[dt.month - 1]} ${dt.day}, ${dt.year}';
    }
    return '${_monthsShort[dt.month - 1]} ${dt.day}, $hh:$mm';
  }

  String _signedMoney(double v) {
    final sign = v > 0 ? '+' : (v < 0 ? '-' : '');
    return '$sign\$${formatMoney(v.abs())}';
  }

  double _niceStep(double raw) {
    if (raw <= 0 || !raw.isFinite) return 1;
    final exp = (math.log(raw) / math.ln10).floor();
    final base = math.pow(10, exp).toDouble();
    final f = raw / base;
    double nf;
    if (f <= 1) {
      nf = 1;
    } else if (f <= 2) {
      nf = 2;
    } else if (f <= 2.5) {
      nf = 2.5;
    } else if (f <= 5) {
      nf = 5;
    } else {
      nf = 10;
    }
    return nf * base;
  }

  int _niceTickEvery(double slotWidth) {
    const candidates = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128];
    for (final c in candidates) {
      if (c * slotWidth >= 66) return c;
    }
    return 160;
  }
}

class _PillSpec {
  _PillSpec({
    required this.y,
    required this.text,
    required this.bg,
    this.secondary = '',
    this.secondaryColor,
    this.role,
    this.visible = true,
  });

  double y;
  final String text;
  final Color bg;
  final String secondary;
  final Color? secondaryColor;
  final OrderLineRole? role;
  final bool visible;
}

class _AxisBadge {
  _AxisBadge({
    required this.y,
    required this.bg,
    required this.text,
    this.active = false,
  });

  double y;
  final Color bg;
  final String text;
  final bool active;
}
