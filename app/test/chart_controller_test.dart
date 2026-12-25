import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/models/models.dart';
import 'package:guardrails/state/chart_controller.dart';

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

ChartController _controller({String symbol = 'EURUSD'}) {
  final c = ChartController();
  c.symbol = symbol;
  c.candles = _candles();
  c.bid = 1.1120;
  c.ask = 1.1122;
  return c;
}

void main() {
  group('startDraft', () {
    test('buy limit sits below price with 3.25R auto TP', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      final ref = c.referencePrice!;
      expect(d.entry, lessThan(ref));
      expect(d.sl, lessThan(d.entry));
      expect(d.tp, greaterThan(d.entry));
      expect(d.tpManual, isFalse);
      expect(d.tp, closeTo(c.autoTp!, 1e-9));
      expect(d.tp - d.entry, closeTo((d.entry - d.sl) * kRiskRewardRatio, 1e-4));
      expect(c.validateDraft(), isNull);
      c.dispose();
    });

    test('sell limit sits above price and mirrors the bracket', () {
      final c = _controller();
      c.startDraft(ChartOrderType.sellLimit);
      final d = c.draft!;
      expect(d.entry, greaterThan(c.referencePrice!));
      expect(d.sl, greaterThan(d.entry));
      expect(d.tp, lessThan(d.entry));
      expect(d.tpManual, isFalse);
      expect(c.validateDraft(), isNull);
      c.dispose();
    });

    test('buy stop sits above price, sell stop below price', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyStop);
      final buy = c.draft!;
      expect(buy.entry, greaterThan(c.referencePrice!));
      expect(buy.sl, lessThan(buy.entry));
      expect(c.validateDraft(), isNull);

      c.startDraft(ChartOrderType.sellStop);
      final sell = c.draft!;
      expect(sell.entry, lessThan(c.referencePrice!));
      expect(sell.sl, greaterThan(sell.entry));
      expect(sell.tp, lessThan(sell.entry));
      expect(c.validateDraft(), isNull);
      c.dispose();
    });

    test('market orders anchor entry to live ask/bid', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyMarket);
      expect(c.draft!.entry, closeTo(1.1122, 1e-9));
      expect(c.validateDraft(), isNull);

      c.startDraft(ChartOrderType.sellMarket);
      expect(c.draft!.entry, closeTo(1.1120, 1e-9));
      expect(c.validateDraft(), isNull);
      c.dispose();
    });

    test('does nothing without a reference price', () {
      final c = ChartController()..symbol = 'EURUSD';
      c.startDraft(ChartOrderType.buyLimit);
      expect(c.draft, isNull);
      expect(c.validateDraft(), isNotNull);
      c.dispose();
    });
  });

  group('drag clamping', () {
    test('dragging TP sets manual and never crosses entry', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      final gap = c.minGap;

      c.updateDraftLevel(OrderLineRole.tp, d.entry + 0.0500);
      expect(d.tpManual, isTrue);
      expect(d.tp, closeTo(d.entry + 0.0500, 1e-9));

      // Drag far below entry: clamped to entry + minGap and stays manual.
      c.updateDraftLevel(OrderLineRole.tp, d.entry - 0.0500);
      expect(d.tp, closeTo(d.entry + gap, 1e-9));
      expect(d.tpManual, isTrue);
      expect(c.validateDraft(), isNull);
      c.dispose();
    });

    test('sell side TP clamps above the entry (below in price terms)', () {
      final c = _controller();
      c.startDraft(ChartOrderType.sellLimit);
      final d = c.draft!;
      final gap = c.minGap;
      c.updateDraftLevel(OrderLineRole.tp, d.entry + 0.0500);
      expect(d.tp, closeTo(d.entry - gap, 1e-9));
      expect(d.tpManual, isTrue);
      c.dispose();
    });

    test('dragging SL recomputes auto TP and clamps to entry side', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      final gap = c.minGap;

      // Push SL above entry -> clamped to entry - minGap.
      c.updateDraftLevel(OrderLineRole.sl, d.entry + 0.0500);
      expect(d.sl, closeTo(d.entry - gap, 1e-9));
      expect(d.tpManual, isFalse);
      expect(d.tp, closeTo(d.entry + gap * kRiskRewardRatio, 1e-4));

      // Widen the stop: TP follows 3.25R automatically.
      c.updateDraftLevel(OrderLineRole.sl, d.entry - 0.0100);
      expect(d.sl, closeTo(d.entry - 0.0100, 1e-9));
      expect(d.tp, closeTo(d.entry + 0.0100 * kRiskRewardRatio, 1e-4));
      c.dispose();
    });

    test('manual TP is kept when SL moves', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      c.updateDraftLevel(OrderLineRole.tp, d.entry + 0.0400);
      final manualTp = d.tp;
      c.updateDraftLevel(OrderLineRole.sl, d.entry - 0.0080);
      expect(d.tp, manualTp);
      expect(d.tpManual, isTrue);
      c.dispose();
    });

    test('entry drag is clamped between SL and TP', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      final gap = c.minGap;
      c.updateDraftLevel(OrderLineRole.tp, d.entry + 0.0300);
      final manualTp = d.tp;
      final sl = d.sl;

      c.updateDraftLevel(OrderLineRole.entry, sl - 0.0200);
      expect(d.entry, closeTo(sl + gap, 1e-9));
      expect(d.tp, manualTp, reason: 'manual TP should not move when entry drags');

      c.updateDraftLevel(OrderLineRole.entry, manualTp + 0.0200);
      expect(d.entry, closeTo(manualTp - gap, 1e-9));
      expect(c.validateDraft(), isNull);
      c.dispose();
    });

    test('entry drag on an auto-TP draft recomputes TP', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      final sl = d.sl;
      c.updateDraftLevel(OrderLineRole.entry, sl + 0.0040);
      expect(d.entry, closeTo(sl + 0.0040, 1e-9));
      expect(d.tp, closeTo(d.entry + 0.0040 * kRiskRewardRatio, 1e-4));
      c.dispose();
    });

    test('market entry is not draggable', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyMarket);
      final d = c.draft!;
      final before = d.entry;
      c.updateDraftLevel(OrderLineRole.entry, before - 0.0200);
      expect(d.entry, before);
      c.dispose();
    });

    test('resetDraftTpAuto restores the default target', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      c.updateDraftLevel(OrderLineRole.tp, d.entry + 0.0600);
      expect(d.tpManual, isTrue);
      c.resetDraftTpAuto();
      expect(d.tpManual, isFalse);
      expect(d.tp, closeTo(d.entry + (d.entry - d.sl) * kRiskRewardRatio, 1e-4));
      c.dispose();
    });
  });

  group('applyDraftField', () {
    test('rejects values on the wrong side of entry', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyLimit);
      final d = c.draft!;
      expect(c.applyDraftField(OrderLineRole.sl, d.entry + 0.0050), isNotNull);
      expect(c.applyDraftField(OrderLineRole.tp, d.entry - 0.0050), isNotNull);
      expect(c.applyDraftField(OrderLineRole.entry, d.sl - 0.0050), isNotNull);
      expect(c.applyDraftField(OrderLineRole.entry, d.tp + 0.0050), isNotNull);
      expect(c.applyDraftField(OrderLineRole.sl, -1), isNotNull);
      expect(c.applyDraftField(OrderLineRole.sl, double.nan), isNotNull);
      c.dispose();
    });

    test('accepts valid edits and tracks manual vs auto TP', () {
      final c = _controller();
      c.startDraft(ChartOrderType.sellLimit);
      final d = c.draft!;
      expect(c.applyDraftField(OrderLineRole.sl, d.entry + 0.0200), isNull);
      expect(d.sl, closeTo(d.entry + 0.0200, 1e-9));
      expect(d.tpManual, isFalse);
      final auto = c.autoTp!;
      expect(d.tp, closeTo(auto, 1e-9));

      // Retarget TP to a custom value -> manual.
      final custom = d.entry - 0.0300;
      expect(c.applyDraftField(OrderLineRole.tp, custom), isNull);
      expect(d.tpManual, isTrue);
      expect(d.tp, closeTo(custom, 1e-9));

      // Typing the exact auto value again switches back to auto.
      expect(c.applyDraftField(OrderLineRole.tp, auto), isNull);
      expect(d.tpManual, isFalse);

      // Entry must sit between TP and SL on a sell limit.
      expect(c.applyDraftField(OrderLineRole.entry, d.entry + 0.0100), isNull);
      expect(d.tp, closeTo(c.autoTp!, 1e-9));
      c.dispose();
    });

    test('market orders refuse typed entry but accept SL/TP', () {
      final c = _controller();
      c.startDraft(ChartOrderType.buyMarket);
      final d = c.draft!;
      expect(c.applyDraftField(OrderLineRole.entry, d.entry + 0.0100), isNotNull);
      expect(c.applyDraftField(OrderLineRole.sl, d.entry - 0.0050), isNull);
      expect(d.tp, closeTo(c.autoTp!, 1e-9));
      final custom = d.entry + 0.0200;
      expect(c.applyDraftField(OrderLineRole.tp, custom), isNull);
      expect(d.tpManual, isTrue);
      c.dispose();
    });
  });

  group('draft lifecycle', () {
    test('toggleDraft switches type or cancels the same type', () {
      final c = _controller();
      c.toggleDraft(ChartOrderType.buyLimit);
      expect(c.draft!.type, ChartOrderType.buyLimit);
      c.toggleDraft(ChartOrderType.sellStop);
      expect(c.draft!.type, ChartOrderType.sellStop);
      c.toggleDraft(ChartOrderType.sellStop);
      expect(c.draft, isNull);
      c.cancelDraft(); // safe on empty
      c.dispose();
    });

    test('pause/resume polling without an account is a safe no-op', () {
      final c = _controller();
      c.pausePolling();
      c.pausePolling();
      c.resumePolling();
      c.resumePolling();
      expect(c.draft, isNull);
      c.dispose();
    });
  });
}
