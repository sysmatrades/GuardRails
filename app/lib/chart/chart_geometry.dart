import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../core/format.dart';
import '../models/models.dart';

/// Horizontal viewport of the chart: how many candle slots span the plot,
/// how many empty slots sit between the latest candle and the right edge, and
/// the independent vertical price view (shift + zoom around the data range).
class ChartViewport {
  const ChartViewport({
    this.candlesToShow = 72,
    this.rightOffset = 5,
    this.priceShift = 0,
    this.priceZoom = 1,
  });

  static const ChartViewport initial = ChartViewport();

  final double candlesToShow;
  final double rightOffset;

  /// Fraction of the data range the price view is shifted by (positive moves
  /// the chart content down, i.e. shows higher prices at the same height).
  final double priceShift;

  /// Multiplier on the data-driven price range. `< 1` zooms the price scale in.
  final double priceZoom;

  ChartViewport copyWith({
    double? candlesToShow,
    double? rightOffset,
    double? priceShift,
    double? priceZoom,
  }) {
    return ChartViewport(
      candlesToShow: candlesToShow ?? this.candlesToShow,
      rightOffset: rightOffset ?? this.rightOffset,
      priceShift: priceShift ?? this.priceShift,
      priceZoom: priceZoom ?? this.priceZoom,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChartViewport &&
      other.candlesToShow == candlesToShow &&
      other.rightOffset == rightOffset &&
      other.priceShift == priceShift &&
      other.priceZoom == priceZoom;

  @override
  int get hashCode => Object.hash(candlesToShow, rightOffset, priceShift, priceZoom);
}

/// Immutable pixel mapping for one paint/hit-test pass.
class ChartLayout {
  ChartLayout({
    required this.size,
    required this.candlesToShow,
    required this.rightIndex,
    required this.minPrice,
    required this.maxPrice,
    required this.digits,
  }) : axisWidth = size.width < 340 ? 56 : 62;

  static const double timeAxisHeight = 24;
  static const double topPad = 0;

  final Size size;
  final double candlesToShow;
  final double rightIndex;
  final double minPrice;
  final double maxPrice;
  final int digits;
  final double axisWidth;

  double get plotLeft => 0;
  double get plotTop => topPad;
  double get plotWidth => size.width - axisWidth;
  double get plotHeight => size.height - timeAxisHeight;
  double get slotWidth => plotWidth / candlesToShow;
  double get range => maxPrice - minPrice;

  double xCenter(num index) {
    return plotLeft + (index - (rightIndex - candlesToShow)) * slotWidth + slotWidth / 2;
  }

  double indexForX(double x) {
    return (x - plotLeft) / slotWidth - 0.5 + (rightIndex - candlesToShow);
  }

  double yForPrice(double price) {
    return plotTop + (maxPrice - price) / range * plotHeight;
  }

  double priceForY(double y) {
    return maxPrice - (y - plotTop) / plotHeight * range;
  }

  Rect get plotRect => Rect.fromLTWH(plotLeft, plotTop, plotWidth, plotHeight);
}

/// Computes the price range (visible candles + live quote + draft + open
/// positions) and the resulting mapping. The viewport's vertical price view
/// ([priceShift] / [priceZoom]) is applied to the data range so the price axis
/// can be panned and zoomed independently. When [rangeOverride] is given
/// (while dragging a level) that frozen range is used so the dragged line
/// tracks the finger 1:1.
ChartLayout computeChartLayout({
  required Size size,
  required List<Candle> candles,
  required double candlesToShow,
  required double rightOffset,
  required String symbol,
  double? bid,
  double? ask,
  OrderDraft? draft,
  List<Position> positions = const [],
  String? overrideSymbol,
  (double, double)? rangeOverride,
  double priceShift = 0,
  double priceZoom = 1,
}) {
  final rightIndex = (candles.length - 1) + rightOffset;
  final firstIdx = math.max(0, (rightIndex - candlesToShow).floor() - 1);
  final lastIdx = math.min(candles.length - 1, rightIndex.ceil() + 1);

  double? hi;
  double? lo;

  void add(double? value) {
    if (value == null || !value.isFinite || value <= 0) return;
    hi = hi == null ? value : math.max(hi!, value);
    lo = lo == null ? value : math.min(lo!, value);
  }

  if (candles.isNotEmpty && lastIdx >= firstIdx) {
    for (var i = firstIdx; i <= lastIdx; i++) {
      add(candles[i].high);
      add(candles[i].low);
    }
  }

  add(bid);
  add(ask);
  if (draft != null) {
    add(draft.entry);
    add(draft.sl);
    add(draft.tp);
  }
  final wanted = (overrideSymbol ?? symbol).toUpperCase();
  for (final p in positions) {
    if (p.symbol.toUpperCase() != wanted) continue;
    add(p.openPrice);
    add(p.current);
    add(p.sl);
    add(p.tp);
  }

  // Fall back to the quote mid so an empty chart still renders grid/axes.
  if (hi == null || lo == null) {
    final ref = (bid != null && ask != null) ? (bid + ask) / 2 : (bid ?? ask ?? 1.1);
    hi = ref + ref * 0.002;
    lo = ref - ref * 0.002;
  }

  double minP;
  double maxP;
  if (rangeOverride != null && rangeOverride.$2 > rangeOverride.$1) {
    minP = rangeOverride.$1;
    maxP = rangeOverride.$2;
  } else {
    if ((hi! - lo!).abs() < 1e-12) {
      final pad = math.max(hi! * 0.001, 0.0005);
      hi = hi! + pad;
      lo = lo! - pad;
    }
    final pad = (hi! - lo!) * 0.07;
    final baseMin = lo! - pad;
    final baseMax = hi! + pad;
    final baseRange = baseMax - baseMin;
    final zoom = priceZoom.isFinite ? priceZoom.clamp(0.15, 6.0).toDouble() : 1.0;
    final shift = priceShift.isFinite ? priceShift : 0.0;
    final center = (baseMin + baseMax) / 2 + shift * baseRange;
    final half = baseRange * zoom / 2;
    minP = center - half;
    maxP = center + half;
  }

  final ref = (minP + maxP) / 2;
  return ChartLayout(
    size: size,
    candlesToShow: candlesToShow,
    rightIndex: rightIndex,
    minPrice: minP,
    maxPrice: maxP,
    digits: priceDigits(symbol, ref),
  );
}
