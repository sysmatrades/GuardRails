import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/chart/chart_geometry.dart';
import 'package:guardrails/models/models.dart';

List<Candle> _flatCandles({int count = 40, double centre = 1.1}) {
  return [
    for (var i = 0; i < count; i++)
      Candle(
        time: 1700000000 + i * 900,
        open: centre,
        high: centre + 0.0010,
        low: centre - 0.0010,
        close: centre,
      ),
  ];
}

void main() {
  const size = Size(360, 320);

  test('layout maps price <-> y and index <-> x', () {
    final layout = computeChartLayout(
      size: size,
      candles: _flatCandles(),
      candlesToShow: 40,
      rightOffset: 4,
      symbol: 'EURUSD',
      bid: 1.1,
      ask: 1.1001,
    );
    expect(layout.axisWidth, 62);
    expect(layout.plotWidth, closeTo(298, 1e-9));
    expect(layout.plotHeight, closeTo(296, 1e-9));
    for (final y in [0.0, 40.0, 180.0, 295.0]) {
      expect(layout.yForPrice(layout.priceForY(y)), closeTo(y, 1e-6));
    }
    // rightIndex = 39 + 4 = 43, visible window starts at index 3.
    expect(layout.xCenter(3), closeTo(layout.slotWidth / 2, 1e-9));
    expect(layout.xCenter(10), closeTo(7.5 * layout.slotWidth, 1e-9));
    expect(layout.indexForX(layout.xCenter(19.5)), closeTo(19.5, 1e-9));
  });

  test('draft levels are always inside the visible price range', () {
    final draft = OrderDraft(type: ChartOrderType.buyLimit, entry: 1.1, sl: 1.05, tp: 1.3);
    final layout = computeChartLayout(
      size: size,
      candles: _flatCandles(),
      candlesToShow: 40,
      rightOffset: 4,
      symbol: 'EURUSD',
      draft: draft,
    );
    expect(layout.minPrice, lessThan(1.05));
    expect(layout.maxPrice, greaterThan(1.3));
  });

  test('positions only count for the charted symbol', () {
    final pos = Position(
      ticket: '1',
      symbol: 'XAUUSD',
      type: 'BUY',
      volume: 1,
      openPrice: 2400,
      current: 2410,
      profit: 100,
      sl: 2390,
      tp: 2450,
    );
    final withPos = computeChartLayout(
      size: size,
      candles: _flatCandles(),
      candlesToShow: 40,
      rightOffset: 4,
      symbol: 'EURUSD',
      positions: [pos],
    );
    final without = computeChartLayout(
      size: size,
      candles: _flatCandles(),
      candlesToShow: 40,
      rightOffset: 4,
      symbol: 'EURUSD',
    );
    expect(withPos.minPrice, without.minPrice);
    expect(withPos.maxPrice, without.maxPrice);
  });

  test('rangeOverride freezes the price scale while dragging', () {
    final layout = computeChartLayout(
      size: size,
      candles: _flatCandles(),
      candlesToShow: 40,
      rightOffset: 4,
      symbol: 'EURUSD',
      rangeOverride: (1.05, 1.15),
    );
    expect(layout.minPrice, 1.05);
    expect(layout.maxPrice, 1.15);
    expect(layout.digits, 5);
  });

  test('empty chart falls back to a sane range around the quote', () {
    final layout = computeChartLayout(
      size: size,
      candles: const [],
      candlesToShow: 40,
      rightOffset: 4,
      symbol: 'EURUSD',
      bid: 1.1,
      ask: 1.1002,
    );
    expect(layout.minPrice, lessThan(1.1));
    expect(layout.maxPrice, greaterThan(1.1002));
  });

  test('single flat candle gets padded symmetrically', () {
    final layout = computeChartLayout(
      size: size,
      candles: [
        const Candle(time: 1, open: 1.1, high: 1.1, low: 1.1, close: 1.1),
      ],
      candlesToShow: 10,
      rightOffset: 2,
      symbol: 'EURUSD',
    );
    expect(layout.maxPrice, greaterThan(layout.minPrice));
    expect(layout.priceForY(layout.yForPrice(1.1)), closeTo(1.1, 1e-9));
  });

  test('Viewport equality and copyWith', () {
    const v = ChartViewport.initial;
    expect(v, const ChartViewport(candlesToShow: 72, rightOffset: 5));
    expect(v.copyWith(rightOffset: 2).rightOffset, 2);
    expect(v.copyWith(candlesToShow: 30).candlesToShow, 30);
    expect(v.copyWith(priceShift: 0.5).priceShift, 0.5);
    expect(v.copyWith(priceZoom: 0.8).priceZoom, 0.8);
    expect(v == v.copyWith(priceShift: 0.5), isFalse);
    expect(v == v.copyWith(priceZoom: 0.8), isFalse);
  });

  test('priceShift and priceZoom move the range independently', () {
    ChartLayout build({double priceShift = 0, double priceZoom = 1}) => computeChartLayout(
          size: size,
          candles: _flatCandles(),
          candlesToShow: 40,
          rightOffset: 4,
          symbol: 'EURUSD',
          bid: 1.1,
          ask: 1.1001,
          priceShift: priceShift,
          priceZoom: priceZoom,
        );

    final base = build();
    final baseRange = base.maxPrice - base.minPrice;
    final baseMid = (base.maxPrice + base.minPrice) / 2;

    final shifted = build(priceShift: 0.5);
    expect(shifted.maxPrice - shifted.minPrice, closeTo(baseRange, 1e-9));
    expect((shifted.maxPrice + shifted.minPrice) / 2, closeTo(baseMid + baseRange * 0.5, 1e-9));

    final zoomed = build(priceZoom: 0.5);
    expect(zoomed.maxPrice - zoomed.minPrice, closeTo(baseRange * 0.5, 1e-9));
    expect((zoomed.maxPrice + zoomed.minPrice) / 2, closeTo(baseMid, 1e-9));
  });
}
