import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../state/chart_controller.dart';
import 'chart_geometry.dart';
import 'chart_painter.dart';

/// Interactive candlestick chart.
///
/// One-finger drag pans (or drags an order line when touched), pinch zooms,
/// mouse wheel zooms, a single tap toggles a crosshair and double-tapping the
/// TP line restores the 3.25R automatic take profit.
class CandleChart extends StatefulWidget {
  const CandleChart({
    super.key,
    required this.controller,
    required this.positions,
    this.onTpAutoReset,
    this.onTouchChanged,
  });

  final ChartController controller;
  final List<Position> positions;
  final VoidCallback? onTpAutoReset;

  /// Called with `true` when a finger first lands on the chart and `false`
  /// when the last finger lifts. Parents in a scroll view can use it to freeze
  /// page scrolling so chart drags never fight the page.
  final ValueChanged<bool>? onTouchChanged;

  @override
  State<CandleChart> createState() => CandleChartState();
}

enum _ChartDragMode { none, pan, priceAxis, timeAxis, line }

class CandleChartState extends State<CandleChart> {
  /// Restore the default candle window and clear any crosshair.
  void resetView() {
    setState(() {
      _viewport = ChartViewport.initial;
      _startViewport = ChartViewport.initial;
      _crosshair = null;
      _crosshairIndex = null;
      _activeRole = null;
      _frozenRange = null;
      _dragMode = _ChartDragMode.none;
      _downPosition = null;
      _grabOffsetY = 0;
    });
  }

  ChartViewport _viewport = ChartViewport.initial;
  ChartViewport _startViewport = ChartViewport.initial;
  Size _lastSize = Size.zero;

  /// Exposed for widget tests so axis drag / pinch math can be asserted.
  @visibleForTesting
  ChartViewport get viewport => _viewport;

  _ChartDragMode _dragMode = _ChartDragMode.none;
  double _startIndexFocal = 0;
  double _startRightOffset = 5;
  double _startAnchorT = 0.5;

  OrderLineRole? _activeRole;
  (double, double)? _frozenRange;

  /// Where the finger first landed, before the scale recognizer's touch slop.
  /// Hit-testing order lines against this point (instead of the post-slop
  /// focal point) is what makes a line grab reliable on a phone.
  Offset? _downPosition;
  double _grabOffsetY = 0;
  final Set<int> _pointers = <int>{};

  Offset? _crosshair;
  int? _crosshairIndex;

  bool _doubleTapHitTp = false;

  // -------------------------------------------------------------------------
  // Geometry helpers
  // -------------------------------------------------------------------------

  ChartLayout? _layoutFor(Size size, ChartController c, {bool frozen = false}) {
    if (size.width <= 0 || size.height <= 0) return null;
    return computeChartLayout(
      size: size,
      candles: c.candles,
      candlesToShow: _viewport.candlesToShow,
      rightOffset: _viewport.rightOffset,
      symbol: c.symbol,
      bid: c.bid,
      ask: c.ask,
      draft: c.draft,
      positions: widget.positions,
      rangeOverride: frozen ? _frozenRange : null,
      priceShift: _viewport.priceShift,
      priceZoom: _viewport.priceZoom,
    );
  }

  ChartViewport _fitViewport(
    double candlesToShow,
    double rightOffset,
    int candleCount, {
    double priceShift = 0,
    double priceZoom = 1,
  }) {
    final nn = candlesToShow.clamp(8.0, 400.0).toDouble();
    final maxRight = math.max(0.0, nn - 2.0);
    // Allow a little blank scroll-back past the oldest candle so the left
    // edge is not a hard wall either.
    final minRight = candleCount <= 0
        ? 0.0
        : -(candleCount - 1).toDouble() - nn * 0.35;
    final rr = rightOffset.clamp(minRight, maxRight).toDouble();
    return ChartViewport(
      candlesToShow: nn,
      rightOffset: rr,
      priceShift: priceShift.clamp(-4.0, 4.0).toDouble(),
      priceZoom: priceZoom.clamp(0.15, 6.0).toDouble(),
    );
  }

  OrderLineRole? _hitTestLine(Offset local, Size size, ChartController c) {
    final d = c.draft;
    if (d == null) return null;
    final layout = _layoutFor(size, c);
    if (layout == null) return null;
    // Full width: the line and its right-edge handle / axis badge are all
    // valid grab targets.
    if (local.dy < layout.plotTop - 16 || local.dy > layout.plotHeight + 16) return null;

    OrderLineRole? best;
    var bestDist = 30.0;
    void consider(OrderLineRole role, double price) {
      final y = layout.yForPrice(price);
      final dist = (local.dy - y).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = role;
      }
    }

    // TP first so it wins exact ties with SL/entry on tiny screens.
    consider(OrderLineRole.tp, d.tp);
    consider(OrderLineRole.sl, d.sl);
    if (!d.isMarket) consider(OrderLineRole.entry, d.entry);
    return best;
  }

  double _priceForRole(OrderLineRole role, OrderDraft d) {
    switch (role) {
      case OrderLineRole.entry:
        return d.entry;
      case OrderLineRole.sl:
        return d.sl;
      case OrderLineRole.tp:
        return d.tp;
    }
  }

  // -------------------------------------------------------------------------
  // Pointer tracking (page-scroll lock + pre-slop anchor)
  // -------------------------------------------------------------------------

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length == 1) {
      _downPosition = event.localPosition;
      widget.onTouchChanged?.call(true);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty) {
      _downPosition = null;
      widget.onTouchChanged?.call(false);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty) {
      _downPosition = null;
      widget.onTouchChanged?.call(false);
    }
  }

  // -------------------------------------------------------------------------
  // Gestures
  // -------------------------------------------------------------------------

  void _handleTapUp(TapUpDetails details) {
    final c = widget.controller;
    final size = _lastSize;
    if (size.isEmpty || c.candles.isEmpty) return;
    final layout = _layoutFor(size, c);
    if (layout == null) return;

    final local = details.localPosition;
    if (local.dx > layout.plotWidth || local.dy > layout.plotHeight) {
      if (_crosshair != null) {
        setState(() {
          _crosshair = null;
          _crosshairIndex = null;
        });
      }
      return;
    }

    final prev = _crosshair;
    if (prev != null && (prev - local).distance < 28) {
      setState(() {
        _crosshair = null;
        _crosshairIndex = null;
      });
      return;
    }

    final idx = layout.indexForX(local.dx).round().clamp(0, c.candles.length - 1);
    final x = layout.xCenter(idx).clamp(0.0, layout.plotWidth).toDouble();
    final y = local.dy.clamp(0.0, layout.plotHeight).toDouble();
    HapticFeedback.selectionClick();
    setState(() {
      _crosshairIndex = idx;
      _crosshair = Offset(x, y);
    });
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    final c = widget.controller;
    final size = _lastSize;
    final d = c.draft;
    _doubleTapHitTp = false;
    if (d == null || size.isEmpty) return;
    final layout = _layoutFor(size, c);
    if (layout == null) return;
    if (details.localPosition.dx > layout.plotWidth + 6) return;
    final yTp = layout.yForPrice(d.tp);
    if ((details.localPosition.dy - yTp).abs() <= 28) {
      _doubleTapHitTp = true;
    }
  }

  void _handleDoubleTap() {
    if (!_doubleTapHitTp) return;
    _doubleTapHitTp = false;
    HapticFeedback.mediumImpact();
    widget.controller.resetDraftTpAuto();
    widget.onTpAutoReset?.call();
  }

  void _handleScaleStart(ScaleStartDetails details) {
    final c = widget.controller;
    final size = _lastSize;
    if (size.isEmpty) return;

    if (_crosshair != null) {
      setState(() {
        _crosshair = null;
        _crosshairIndex = null;
      });
    }

    final role = details.pointerCount <= 1
        ? _hitTestLine(_downPosition ?? details.localFocalPoint, size, c)
        : null;
    final d = c.draft;
    if (role != null && d != null) {
      final layout = _layoutFor(size, c);
      if (layout == null) return;
      final anchor = _downPosition ?? details.localFocalPoint;
      HapticFeedback.selectionClick();
      setState(() {
        _activeRole = role;
        _frozenRange = (layout.minPrice, layout.maxPrice);
        _grabOffsetY = anchor.dy - layout.yForPrice(_priceForRole(role, d));
        _dragMode = _ChartDragMode.line;
      });
      return;
    }

    if (c.candles.isEmpty) return;
    final layout = _layoutFor(size, c);
    if (layout == null) return;
    final anchor = details.pointerCount <= 1
        ? (_downPosition ?? details.localFocalPoint)
        : details.localFocalPoint;
    _startViewport = _viewport;
    _startRightOffset = _viewport.rightOffset;
    _startIndexFocal = layout.indexForX(anchor.dx);
    _startAnchorT =
        ((anchor.dy - layout.plotTop) / layout.plotHeight).clamp(0.0, 1.0).toDouble();

    if (details.pointerCount <= 1 && anchor.dx > layout.plotWidth) {
      _dragMode = _ChartDragMode.priceAxis;
    } else if (details.pointerCount <= 1 && anchor.dy > layout.plotHeight) {
      _dragMode = _ChartDragMode.timeAxis;
    } else {
      _dragMode = _ChartDragMode.pan;
    }
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    final c = widget.controller;
    final size = _lastSize;
    if (size.isEmpty) return;

    final mode = _dragMode;
    if (mode == _ChartDragMode.line) {
      final role = _activeRole;
      if (role == null) return;
      // A second finger means the user wants to pinch, not drag the line.
      if (details.pointerCount > 1) {
        setState(() {
          _activeRole = null;
          _frozenRange = null;
          _dragMode = _ChartDragMode.none;
        });
        return;
      }
      if (_frozenRange == null) return;
      final layout = _layoutFor(size, c, frozen: true);
      if (layout == null) return;
      final targetY = details.localFocalPoint.dy - _grabOffsetY;
      c.updateDraftLevel(role, layout.priceForY(targetY));
      return;
    }

    if (mode == _ChartDragMode.none || c.candles.isEmpty) return;
    final layout = _layoutFor(size, c);
    if (layout == null) return;

    final focal = details.localFocalPoint;
    final hScale = details.horizontalScale.isFinite && details.horizontalScale > 0
        ? details.horizontalScale
        : 1.0;
    final vScale = details.verticalScale.isFinite && details.verticalScale > 0
        ? details.verticalScale
        : 1.0;

    // Horizontal: time pan / zoom anchored at the focal candle.
    var nn = _startViewport.candlesToShow;
    var rightOffset = _startRightOffset;
    if (mode != _ChartDragMode.priceAxis) {
      nn = (_startViewport.candlesToShow / hScale).clamp(8.0, 400.0).toDouble();
      final w = layout.plotWidth / nn;
      final focalX = focal.dx.clamp(0.0, layout.plotWidth).toDouble();
      rightOffset = _startIndexFocal + nn - focalX / w + 0.5 - (c.candles.length - 1);
    }

    // Vertical: price pan / zoom anchored at the focal price.
    var zoom = _startViewport.priceZoom;
    var shift = _startViewport.priceShift;
    if (mode != _ChartDragMode.timeAxis) {
      zoom = (_startViewport.priceZoom / vScale).clamp(0.15, 6.0).toDouble();
      final t =
          ((focal.dy - layout.plotTop) / layout.plotHeight).clamp(0.0, 1.0).toDouble();
      // Keep the anchor price under the finger: for pure pan this is just the
      // fraction dragged; while zooming it also compensates the range change.
      shift = ((1 - zoom) / 2 + (t - _startAnchorT) * zoom).clamp(-4.0, 4.0).toDouble();
    }

    final next = _fitViewport(
      nn,
      rightOffset,
      c.candles.length,
      priceShift: shift,
      priceZoom: zoom,
    );
    if (next != _viewport) {
      setState(() => _viewport = next);
    }
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    final wasDragging = _activeRole != null;
    if (wasDragging) HapticFeedback.selectionClick();
    _dragMode = _ChartDragMode.none;
    _grabOffsetY = 0;
    if (_activeRole == null && _frozenRange == null) return;
    setState(() {
      _activeRole = null;
      _frozenRange = null;
    });
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final c = widget.controller;
    final size = _lastSize;
    if (size.isEmpty || c.candles.isEmpty) return;
    final layout = _layoutFor(size, c);
    if (layout == null) return;
    final delta = event.scrollDelta.dy;
    if (delta == 0) return;
    final factor = delta > 0 ? 1.12 : 0.89;
    final nn = (_viewport.candlesToShow * factor).clamp(8.0, 400.0).toDouble();
    final w = layout.plotWidth / nn;
    final focalX = event.localPosition.dx.clamp(0.0, layout.plotWidth).toDouble();
    final idx = layout.indexForX(focalX);
    final rightIndex = idx + nn - focalX / w + 0.5;
    final lastIndex = (c.candles.length - 1).toDouble();
    final next = _fitViewport(
      nn,
      rightIndex - lastIndex,
      c.candles.length,
      priceShift: _viewport.priceShift,
      priceZoom: _viewport.priceZoom,
    );
    if (next != _viewport) setState(() => _viewport = next);
  }

  MouseCursor _cursorFor(ChartController c, Size size) {
    switch (_dragMode) {
      case _ChartDragMode.line:
        return SystemMouseCursors.resizeUpDown;
      case _ChartDragMode.priceAxis:
        return SystemMouseCursors.resizeUpDown;
      case _ChartDragMode.timeAxis:
        return SystemMouseCursors.resizeLeftRight;
      case _ChartDragMode.pan:
        return SystemMouseCursors.grabbing;
      case _ChartDragMode.none:
        break;
    }
    final layout = _layoutFor(size, c);
    if (layout == null) return SystemMouseCursors.grab;
    if (c.draft != null && _hitTestLine(_lastHover, size, c) != null) {
      return SystemMouseCursors.resizeUpDown;
    }
    if (_lastHover.dx > layout.plotWidth) return SystemMouseCursors.resizeUpDown;
    if (_lastHover.dy > layout.plotHeight) return SystemMouseCursors.resizeLeftRight;
    return SystemMouseCursors.grab;
  }

  Offset _lastHover = const Offset(-1, -1);

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 360,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 420,
        );
        _lastSize = size;

        return AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final c = widget.controller;
            final draftSnapshot = c.draft?.copy();
            return Stack(
              fit: StackFit.expand,
              children: [
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onPointerDown,
                  onPointerUp: _onPointerUp,
                  onPointerCancel: _onPointerCancel,
                  onPointerSignal: _handlePointerSignal,
                  child: MouseRegion(
                    cursor: _cursorFor(c, size),
                    onHover: (event) {
                      _lastHover = event.localPosition;
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: _handleTapUp,
                      onDoubleTapDown: _handleDoubleTapDown,
                      onDoubleTap: _handleDoubleTap,
                      onScaleStart: _handleScaleStart,
                      onScaleUpdate: _handleScaleUpdate,
                      onScaleEnd: _handleScaleEnd,
                      child: CustomPaint(
                        painter: CandleChartPainter(
                          candles: c.candles,
                          symbol: c.symbol,
                          timeframe: c.timeframe,
                          viewport: _viewport,
                          bid: c.bid,
                          ask: c.ask,
                          draft: draftSnapshot,
                          positions: widget.positions,
                          activeRole: _activeRole,
                          crosshair: _crosshair,
                          crosshairIndex: _crosshairIndex,
                          rangeOverride: _frozenRange,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                if (c.candles.isEmpty && c.loadingCandles)
                  const Center(
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                if (c.candles.isEmpty && !c.loadingCandles)
                  _ChartEmptyState(error: c.feedError, hasQuote: c.hasQuote),
              ],
            );
          },
        );
      },
    );
  }
}

class _ChartEmptyState extends StatelessWidget {
  const _ChartEmptyState({required this.error, required this.hasQuote});

  final String? error;
  final bool hasQuote;

  @override
  Widget build(BuildContext context) {
    final hasError = error != null && error!.isNotEmpty;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xE60C1320),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x1FFFFFFF)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasError ? Icons.cloud_off_rounded : Icons.candlestick_chart_rounded,
              size: 22,
              color: hasError ? const Color(0xFFFB7185) : const Color(0xFF8B9CFF),
            ),
            const SizedBox(height: 8),
            Text(
              hasError ? 'Chart feed unavailable' : (hasQuote ? 'Waiting for candles…' : 'No candles yet'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Manrope',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFFDFE6F2),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hasError
                  ? error!
                  : 'Candles appear here as soon as your broker terminal posts bars for this symbol. The next refresh asks automatically.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Manrope',
                fontSize: 11.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: Color(0xFF8E9DB5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
