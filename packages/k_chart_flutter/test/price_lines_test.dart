import 'dart:ui' show Paragraph;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

const now = Color(0xff00ff00);
const cross = Color(0xffff00ff);

class Lines extends Fake implements Canvas {
  final segments = <Color, List<Rect>>{};
  final labels = <Color, List<Rect>>{};
  final callouts = <Rect>[];
  final paragraphs = <Paragraph>[];

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) =>
      paragraphs.add(paragraph);

  @override
  void drawPath(Path path, Paint paint) => callouts.add(path.getBounds());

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
    bool panel = false,
    bool overlay = false,
    double selection = 180,
    VerticalTextAlignment axis = VerticalTextAlignment.left,
    bool showNowPrice = true,
    List<ChartPriceLevel> levels = const [],
    String Function(double)? priceFormat,
    double height = 210}) {
  final painter = ChartPainter(
    style: ChartStyle(
        main: MainRendererStyle(yAxisAlignment: axis),
        colors: const ChartColors(nowPriceUp: now),
        select: ChartSelectStyle(
            width: 145,
            x: ChartCrossLineStyle(color: cross, span: solid ? 0 : 5))),
    priceLevels: levels,
    showInfoDialog: panel,
    showNowPrice: showNowPrice,
    priceFormat: priceFormat,
    lines: const [],
    isTrendLine: false,
    selectY: 0.0,
    data: data,
    scaleX: zoom,
    scrollX: 0.0,
    isLongPass: true,
    selectX: selection,
    xFrontPadding: 58,
    isOnTap: false,
    isTapShowInfoDialog: false,
    mainState: MainState.NONE,
    volHidden: true,
    secondaryState: SecondaryState.NONE,
  );
  final size = Size(360, height);
  if (overlay) {
    painter.prepareLayout(size);
    painter.prepareSelectionOverlay();
  }
  painter.paint(canvas, size);
  if (overlay) painter.paintSelection(canvas, size);
  return painter;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final axis in VerticalTextAlignment.values) {
    for (final overlay in [false, true]) {
      test(
          'levels clear the crosshair without a panel ($axis, overlay $overlay)',
          () {
        const color = Color(0xff0000ff);
        const otherColor = Color(0xff00ffff);
        final lines = Lines();
        final p = paintChart(lines, List.generate(500, candle),
            overlay: overlay,
            axis: axis,
            selection: axis == VerticalTextAlignment.left ? 220 : 120,
            levels: const [
              ChartPriceLevel(
                  price: 10.13,
                  label: 'Entry',
                  line: ChartCrossLineStyle(color: color, span: 0)),
              ChartPriceLevel(
                  price: 9.5, line: ChartCrossLineStyle(color: otherColor))
            ]);
        final label = lines.labels[color]!.single;
        final callout = lines.callouts.last;
        expect(label.overlaps(callout), isFalse);
        expect(label.overlaps(lines.labels[now]!.single), isFalse);
        final text = p.getTextPainter('Entry 10.13', null);
        expect(label.width, text.width + 8);
        text.dispose();
        expect(lines.segments[color]!.single.top, p.getMainY(10.13));
        final other = lines.labels[otherColor]!.single;
        if (axis == VerticalTextAlignment.left) {
          expect(other.right, 360);
        } else {
          expect(other.left, 0);
        }
      });

      test(
          'current price clears the panel and callout ($axis, overlay $overlay)',
          () {
        final lines = Lines();
        final left = axis == VerticalTextAlignment.left;
        final p = paintChart(lines, List.generate(500, candle),
            panel: true,
            overlay: overlay,
            axis: axis,
            selection: left ? 220 : 120);
        final panel = Rect.fromLTWH(left ? 4 : 211, 25, 145, 110);
        final label = lines.labels[now]!.single;
        expect(label.overlaps(panel), isFalse);
        expect(label.overlaps(lines.callouts.last), isFalse);
        expect(lines.segments[now]!.first.top, p.getMainY(10.12345));
      });
    }
  }

  test('inspection keeps the complete price when the level name is too wide',
      () {
    const color = Color(0xff0000ff);
    final lines = Lines();
    final p = paintChart(lines, List.generate(500, candle),
        panel: true,
        overlay: true,
        selection: 217,
        axis: VerticalTextAlignment.right,
        priceFormat: (v) => v.toStringAsFixed(6),
        levels: const [
          ChartPriceLevel(
              price: 9.123456,
              label: 'Long target name',
              line: ChartCrossLineStyle(color: color))
        ]);
    final label = lines.labels[color]!.single;
    final price = p.getTextPainter('9.123456', null);
    expect(label.width, price.width + 8);
    price.dispose();
    expect(label.left, greaterThanOrEqualTo(153));
    expect(label.right, lessThanOrEqualTo(360));
    expect(label.overlaps(lines.labels[now]!.single), isFalse);
    expect(lines.labels[now]!.single.overlaps(lines.callouts.last), isFalse);
    expect(lines.segments[color]!.first.top, p.getMainY(9.123456));
  });

  test('inspection suppresses a high marker hidden by the current price', () {
    final data = List.generate(500, candle);
    data[474].high = 12;
    data[481].low = 8;
    data.last
      ..close = 12
      ..high = 12;
    final lines = Lines();
    final p = paintChart(lines, data,
        panel: true,
        overlay: true,
        selection: 120,
        axis: VerticalTextAlignment.right,
        priceFormat: (v) => v.toStringAsFixed(6));
    final high = p.getMainY(12);
    final bounds = lines.labels[now]!.single;
    expect(bounds.center.dy, high);
    expect(lines.segments[p.style.colors.minColor]!.where((r) => r.top == high),
        isEmpty);
    expect(
        lines.segments[p.style.colors.minColor]!
            .where((r) => r.top == p.getMainY(8)),
        hasLength(1));
  });

  test('a value too wide for the chart leaves its line intact', () {
    const color = Color(0xff0000ff);
    final lines = Lines();
    paintChart(lines, List.generate(500, candle),
        showNowPrice: false,
        priceFormat: (v) => '9' * 40,
        levels: const [
          ChartPriceLevel(
              price: 10, line: ChartCrossLineStyle(color: color, span: 0))
        ]);
    expect(lines.labels[color], isNull);
    expect(lines.segments[color], hasLength(1));
  });

  test(
      'an oversized current price keeps its line without painting under the panel',
      () {
    final lines = Lines();
    paintChart(lines, List.generate(500, candle),
        panel: true, selection: 120, priceFormat: (v) => '9' * 24);
    expect(lines.labels[now], isNull);
    expect(lines.segments[now], isNotEmpty);
  });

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
