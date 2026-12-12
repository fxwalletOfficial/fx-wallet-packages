import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

const now = Color(0xff00ff00);
const cross = Color(0xffff00ff);

class Lines extends Fake implements Canvas {
  final segments = <Color, List<Rect>>{};
  final labels = <Color, List<Rect>>{};
  Offset? dot;

  @override
  void drawOval(Rect rect, Paint paint) {
    dot = Offset(x + rect.center.dx * zoom, rect.center.dy);
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    (labels[paint.color] ??= []).add(rect);
  }

  double x = 0, zoom = 1;
  final stack = <(double, double)>[];

  @override
  void save() => stack.add((x, zoom));
  @override
  void restore() {
    final state = stack.removeLast();
    x = state.$1;
    zoom = state.$2;
  }

  @override
  void translate(double dx, double dy) => x += dx * zoom;
  @override
  void scale(double sx, [double? sy]) => zoom *= sx;
  @override
  void drawLine(Offset a, Offset b, Paint paint) {
    if (a.dy != b.dy) return;
    (segments[paint.color] ??= [])
        .add(Rect.fromLTRB(x + a.dx * zoom, a.dy, x + b.dx * zoom, b.dy));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

KLineEntity candle(int i) => KLineEntity.fromCustom(
    open: 10, close: 10.12345, high: 11, low: 9, time: i * 60000, vol: 1);

ChartPainter paintChart(Lines canvas, List<KLineEntity> data,
    {double zoom = 1,
    bool solid = false,
    bool showNowPrice = true,
    List<ChartPriceLevel> levels = const [],
    String Function(double)? priceFormat,
    double height = 210}) {
  final painter = ChartPainter(
    style: ChartStyle(
        colors: const ChartColors(nowPriceUp: now),
        select: ChartSelectStyle(
            x: ChartCrossLineStyle(color: cross, span: solid ? 0 : 5))),
    priceLevels: levels,
    showNowPrice: showNowPrice,
    priceFormat: priceFormat,
    lines: const [],
    isTrendLine: false,
    selectY: 0.0,
    data: data,
    scaleX: zoom,
    scrollX: 0.0,
    isLongPass: true,
    selectX: 180.0,
    xFrontPadding: 58,
    isOnTap: false,
    isTapShowInfoDialog: false,
    mainState: MainState.NONE,
    volHidden: true,
    secondaryState: SecondaryState.NONE,
  );
  painter.paint(canvas, Size(360, height));
  return painter;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final count in [500, 5000]) {
    for (final zoom in [0.5, 1.0, 2.2]) {
      test('$count candles at $zoom×: only visible dashes are drawn', () {
        final lines = Lines();
        final p = paintChart(lines, List.generate(count, candle), zoom: zoom);
        final index = p.calculateSelectedX(p.selectX);
        expect(lines.dot!.dx, closeTo(p.translateXtoX(p.getX(index)), 1e-6));
        expect(
            lines.dot!.dy, closeTo(p.getMainY(p.getItem(index).close), 1e-6));
        for (final color in [now, cross]) {
          final segments = lines.segments[color]!;
          expect(segments.length, color == now ? 180 : 36);
          expect(segments.first.left, closeTo(0, 1e-6));
          expect(segments.last.right, inInclusiveRange(355, 360));
        }
      });
      test('$count candles at $zoom×: solid crosshair spans the chart', () {
        final lines = Lines();
        paintChart(lines, List.generate(count, candle),
            zoom: zoom, solid: true);
        final line = lines.segments[cross]!.single;
        expect(line.left, closeTo(0, 1e-6));
        expect(line.right, closeTo(360, 1e-6));
      });
    }
  }
  test(
      'level lines stay at their price when labels collide, including at the edges',
      () {
    const color = Color(0xff0000ff);
    final prices = [11.0, 10.999, 10.999, 9.0, 9.001];
    final canvas = Lines();
    final calls = <double>[];
    final p =
        paintChart(canvas, List.generate(500, candle), zoom: 2.2, levels: [
      for (final value in [...prices, 8.99, 11.01, double.nan, double.infinity])
        ChartPriceLevel(
            price: value,
            label: 'Limit',
            line: const ChartCrossLineStyle(color: color, span: 0)),
    ], priceFormat: (v) {
      calls.add(v);
      return v.toStringAsFixed(6);
    });
    final drawn = canvas.segments[color]!;
    expect(drawn.length, prices.length);
    expect(drawn.map((r) => r.top), unorderedEquals(prices.map(p.getMainY)));
    expect(drawn.every((r) => r.left == 0 && r.right == 360), isTrue);
    expect(p.mMainMaxValue, 11);
    expect(p.mMainMinValue, 9);
    expect(calls, containsAll(prices));
    expect(calls, isNot(contains(11.01)));
    expect(p.mMainRenderer.format(10.12345), '10.12');
    final labels = canvas.labels[color]!
      ..sort((a, b) => a.top.compareTo(b.top));
    expect(labels, hasLength(prices.length));
    expect(labels.first.top, greaterThanOrEqualTo(p.mMainRect.top));
    expect(labels.last.bottom, lessThanOrEqualTo(p.mMainRect.bottom));
    for (var i = 1; i < labels.length; i++) {
      expect(labels[i].top, greaterThanOrEqualTo(labels[i - 1].bottom));
    }
  });

  test('short charts keep every line when only a few labels fit', () {
    const color = Color(0xffffff00);
    final lines = Lines();
    final p = paintChart(lines, List.generate(500, candle),
        height: 100,
        showNowPrice: false,
        levels: [
          for (int i = 0; i < 12; i++)
            ChartPriceLevel(
                price: 10 + i / 100,
                label: 'Order $i',
                line: const ChartCrossLineStyle(
                    color: color, length: 4, span: 2)),
        ]);
    expect(lines.segments[now], isNull);
    expect(lines.segments[color], hasLength(12 * 60));
    final labels = lines.labels[color]!;
    expect(labels.length, inInclusiveRange(1, 11));
    for (final label in labels) {
      expect(label.top, greaterThanOrEqualTo(p.mMainRect.top));
      expect(label.bottom, lessThanOrEqualTo(p.mMainRect.bottom));
      expect(labels.where((other) => label.overlaps(other)), hasLength(1));
    }
  });

  test('default price precision is independent of the history prefix', () {
    final data = List.generate(500, candle);
    final first = paintChart(Lines(), data).format(data.last.close);
    data.insert(0, candle(-1)..close = 10);
    expect(paintChart(Lines(), data).format(data.last.close), first);
    expect(first, '10.12345');
  });
}
