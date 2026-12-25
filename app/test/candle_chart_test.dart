import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/chart/candle_chart.dart';
import 'package:guardrails/chart/chart_geometry.dart';
import 'package:guardrails/models/models.dart';
import 'package:guardrails/state/chart_controller.dart';
import 'package:material_ui/material_ui.dart';

List<Candle> _candles() {
  final out = <Candle>[];
  const start = 1700000000;
  for (var i = 0; i < 60; i++) {
    final base = 1.1000 + i * 0.0002;
    out.add(Candle(
      time: start + i * 900,
      open: base,
      high: base + 0.0010,
      low: base - 0.0010,
      close: base + 0.0004,
      volume: 10,
    ));
  }
  return out;
}

ChartController _controller() {
  final c = ChartController();
  c.symbol = 'EURUSD';
  c.candles = _candles();
  c.bid = 1.1120;
  c.ask = 1.1122;
  c.startDraft(ChartOrderType.buyLimit);
  return c;
}

const _chartSize = Size(400, 400);

ChartLayout _layout(ChartController c) => computeChartLayout(
      size: _chartSize,
      candles: c.candles,
      candlesToShow: ChartViewport.initial.candlesToShow,
      rightOffset: ChartViewport.initial.rightOffset,
      symbol: c.symbol,
      bid: c.bid,
      ask: c.ask,
      draft: c.draft,
    );

Future<void> _pumpChart(
  WidgetTester tester,
  ChartController c, {
  ValueChanged<bool>? onTouchChanged,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: _chartSize.width,
            height: _chartSize.height,
            child: CandleChart(
              controller: c,
              positions: const [],
              onTouchChanged: onTouchChanged,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('dragging the TP line raises TP and marks it manual', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    await _pumpChart(tester, c);

    final d = c.draft!;
    final before = d.tp;
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    final start = origin + Offset(120, layout.yForPrice(before));

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, -55));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(c.draft, isNotNull);
    expect(c.draft!.tp, greaterThan(before));
    expect(c.draft!.tpManual, isTrue);
    expect(c.draft!.sl, closeTo(d.sl, 1e-12));
  });

  testWidgets('dragging the SL line moves it and auto TP follows 3.25R', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    await _pumpChart(tester, c);

    final d = c.draft!;
    final slBefore = d.sl;
    final tpBefore = d.tp;
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    final start = origin + Offset(160, layout.yForPrice(slBefore));

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, 45));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(c.draft!.sl, lessThan(slBefore));
    expect(c.draft!.tpManual, isFalse);
    expect(c.draft!.tp, greaterThan(tpBefore));
    expect(c.draft!.tp, closeTo(c.autoTp!, 1e-9));
  });

  testWidgets('the TP line can be grabbed from the right price-axis area', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    await _pumpChart(tester, c);

    final before = c.draft!.tp;
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    // Plot width is 400 - 62 = 338; x = 380 is on the axis/line badge.
    final start = origin + Offset(380, layout.yForPrice(before));

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(c.draft!.tp, greaterThan(before));
    expect(c.draft!.tpManual, isTrue);
  });

  testWidgets('onTouchChanged brackets the whole touch and a vertical drag does not pan the candles', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    final events = <bool>[];
    await _pumpChart(tester, c, onTouchChanged: events.add);

    // Drag somewhere in the open plot, away from the draft lines, mostly
    // vertically: this pans the chart horizontally and must never be treated
    // as a page scroll.
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    final startY = (layout.yForPrice(c.draft!.tp) + layout.yForPrice(c.draft!.sl)) / 2 + 2;
    final gesture = await tester.startGesture(origin + Offset(120, startY));
    await tester.pump(const Duration(milliseconds: 20));
    expect(events, [true]);
    await gesture.moveBy(const Offset(-8, 70));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();
    expect(events, [true, false]);
    // The draft lines didn't move from a pan gesture.
    expect(c.draft!.tpManual, isFalse);
  });

  testWidgets('dragging the right price axis shifts the price view vertically', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    await _pumpChart(tester, c);

    final state = tester.state<CandleChartState>(find.byType(CandleChart));
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    final start = origin +
        Offset(layout.plotWidth + 20, layout.plotTop + layout.plotHeight * 0.25);

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(state.viewport.priceShift, greaterThan(0.05));
    expect(state.viewport.priceZoom, closeTo(1, 1e-9));
    expect(state.viewport.candlesToShow, closeTo(ChartViewport.initial.candlesToShow, 1e-9));
    expect(state.viewport.rightOffset, closeTo(ChartViewport.initial.rightOffset, 1e-9));
    expect(c.draft!.tpManual, isFalse);
  });

  testWidgets('dragging the bottom time axis pans time horizontally only', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    await _pumpChart(tester, c);

    final state = tester.state<CandleChartState>(find.byType(CandleChart));
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    final start = origin + Offset(120, layout.plotHeight + 10);

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(state.viewport.rightOffset, greaterThan(ChartViewport.initial.rightOffset + 0.5));
    expect(state.viewport.candlesToShow, closeTo(ChartViewport.initial.candlesToShow, 1e-9));
    expect(state.viewport.priceShift, closeTo(0, 1e-9));
    expect(state.viewport.priceZoom, closeTo(1, 1e-9));
  });

  testWidgets('vertical finger pan in the plot moves both axes', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    await _pumpChart(tester, c);

    final state = tester.state<CandleChartState>(find.byType(CandleChart));
    final origin = tester.getTopLeft(find.byType(CandleChart));
    final layout = _layout(c);
    final start = origin +
        Offset(layout.plotWidth * 0.35, layout.plotTop + layout.plotHeight * 0.25);

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(state.viewport.priceShift, greaterThan(0.05));
    expect(state.viewport.rightOffset, closeTo(ChartViewport.initial.rightOffset, 1e-9));
    expect(c.draft!.tpManual, isFalse);
  });
}
