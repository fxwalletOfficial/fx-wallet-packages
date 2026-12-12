import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

import 'price_lines_test.dart' show Lines;

KLineEntity bar(int i) => KLineEntity.fromCustom(
    time: DateTime(2026, 1, 1, 0, i).millisecondsSinceEpoch,
    open: 90 + i / 100,
    close: 90.01 + i / 100,
    high: 90.02 + i / 100,
    low: 89.99 + i / 100,
    vol: 1);

String price(double v) => v.toStringAsFixed(2);

Widget chart(List<KLineEntity> data,
        {bool tap = false,
        bool now = true,
        double height = 210,
        double topInset = 0,
        VerticalTextAlignment axis = VerticalTextAlignment.left,
        String Function(double)? format = price,
        String Function(double)? exact,
        List<ChartPriceLevel> levels = const []}) =>
    MaterialApp(
        home: Scaffold(
            body: MediaQuery(
                data: MediaQueryData(padding: EdgeInsets.only(top: topInset)),
                child: Center(
                    child: SizedBox(
                  width: 360,
                  height: height,
                  child: KChartWidget(
                    data: data,
                    isTrendLine: false,
                    style: ChartStyle(
                        colors:
                            const ChartColors(nowPriceUp: Color(0xff00ff00)),
                        main: MainRendererStyle(yAxisAlignment: axis),
                        select: const ChartSelectStyle(width: 170)),
                    isTapShowInfoDialog: tap,
                    showNowPrice: now,
                    xFrontPadding: null,
                    timeFormat: const [HH, ':', nn],
                    mainState: MainState.NONE,
                    secondaryState: SecondaryState.NONE,
                    volHidden: true,
                    dataFormat: format,
                    priceFormat: exact,
                    priceLevels: levels,
                  ),
                )))));

final target = find.byType(KChartWidget);
ChartPainter painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
        find.descendant(of: target, matching: find.byType(CustomPaint)))
    .map((w) => w.painter)
    .whereType<ChartPainter>()
    .single;

KLineEntity selected(WidgetTester tester) {
  final p = painter(tester);
  return p.getItem(p.calculateSelectedX(p.selectX));
}

void expectPanel(KLineEntity candle) {
  expect(
      find.text(dateFormat(DateTime.fromMillisecondsSinceEpoch(candle.time!),
          const [HH, ':', nn])),
      findsOneWidget);
  for (final value in [candle.open, candle.high, candle.low, candle.close]) {
    expect(find.text(price(value)), findsOneWidget);
  }
}

Future<TestGesture> hold(WidgetTester tester) async {
  final g = await tester.startGesture(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 600));
  return g;
}

void main() {
  testWidgets('inspection reuses marker layouts until the chart data changes',
      (tester) async {
    final data = List.generate(500, bar);
    final calls = <double>[];
    Widget build() => chart(data, exact: (v) {
          calls.add(v);
          return price(v);
        });
    await tester.pumpWidget(build());
    final gesture = await hold(tester);
    final p = painter(tester);
    final size = tester.getSize(target);
    final first = Lines();
    p.paintSelection(first, size);
    final name = tester.widget(find.text('Close'));
    await gesture.moveBy(const Offset(44, 0));
    await tester.pump();
    final next = Lines();
    calls.clear();
    p.paintSelection(next, size);
    expect(calls.where((v) => v == selected(tester).close), hasLength(1));
    expect(
        next.paragraphs.any((text) => first.paragraphs.contains(text)), isTrue);
    expect(tester.widget(find.text('Close')), same(name));
    data.last
      ..close = 101.23
      ..high = 101.3;
    await tester.pumpWidget(build());
    final refreshed = painter(tester);
    final last = Lines();
    refreshed.paintSelection(last, size);
    expect(
        last.paragraphs.any((text) => next.paragraphs.contains(text)), isFalse);
    expect(last.labels[refreshed.style.colors.nowPriceUp]!.single.width,
        greaterThan(next.labels[p.style.colors.nowPriceUp]!.single.width));
    expectPanel(selected(tester));
    await gesture.up();
  });

  testWidgets('motion within one candle does not rebuild the chart',
      (tester) async {
    final data = List.generate(500, bar);
    await tester.pumpWidget(chart(data));
    final gesture = await hold(tester);
    final first = painter(tester);
    final candle = selected(tester);
    final x = candleX(tester, candle);
    final origin = tester.getTopLeft(target);
    await gesture.moveTo(origin + Offset(x + 1, 90));
    await tester.pump();
    expect(painter(tester), same(first));
    await gesture.moveTo(origin + Offset(x + 12, 90));
    await gesture.moveTo(origin + Offset(x, 90));
    await tester.pump();
    expect(selected(tester), candle);
    await gesture.moveTo(origin + Offset(x + 11, 90));
    await tester.pump();
    expect(selected(tester).time, candle.time! + 60000);
    expectPanel(selected(tester));
    expect(painter(tester), same(first),
        reason: 'Reuse candle geometry during inspection');
    final updated = selected(tester)..close += .03;
    await tester.pumpWidget(chart(data));
    expect(painter(tester), isNot(same(first)));
    expectPanel(updated);
    await gesture.up();
  });

  testWidgets(
      'long press reuses price lines and moves labels with the crosshair',
      (tester) async {
    const color = Color(0xff0000ff);
    final data = List.generate(500, bar);
    await tester.pumpWidget(chart(data, levels: const [
      ChartPriceLevel(
          price: 94.95, line: ChartCrossLineStyle(color: color, span: 0))
    ]));
    final gesture = await hold(tester);
    final p = painter(tester);
    final size = tester.getSize(target);
    final background = Lines();
    p.paint(background, size);
    expect(background.dot, isNull);
    expect(background.segments[color]!.single.top, p.getMainY(94.95));
    expect(background.segments[p.style.colors.nowPriceUp], isNotEmpty);
    expect(background.labels[color], isNull);
    for (final dx in [33.0, -77.0]) {
      await gesture.moveBy(Offset(dx, 0));
      await tester.pump();
      final canvas = Lines();
      p.paintSelection(canvas, size);
      final point = selected(tester);
      expect(canvas.dot!.dx, closeTo(candleX(tester, point), 1e-6));
      expect(canvas.dot!.dy, closeTo(p.getMainY(point.close), 1e-6));
      expect(canvas.segments[color], isNull);
      expect(canvas.segments[p.style.colors.nowPriceUp], isNull);
      expect(canvas.labels[color], isNotEmpty);
      expectPanel(point);
    }
    await gesture.up();
    await tester.pump();
    expect(painter(tester).separateSelection, isFalse);
  });

  for (final height in [48.0, 52.0, 80.0]) {
    testWidgets('current price paints at a chart height of $height',
        (tester) async {
      await tester.pumpWidget(chart(List.generate(60, bar), height: height));
      expect(tester.takeException(), isNull);
      final p = painter(tester);
      final canvas = Lines();
      p.paint(canvas, tester.getSize(target));
      final line = canvas.segments[p.style.colors.nowPriceUp]!.first;
      expect(line.top, inInclusiveRange(p.mMainRect.top, p.mMainRect.bottom));
      expect(canvas.labels[p.style.colors.nowPriceUp]!.single.center.dy,
          closeTo(line.top, 1e-6));
    });
  }

  testWidgets(
      'chart details ignore page insets and still scroll on short charts',
      (tester) async {
    await tester.pumpWidget(
        chart(List.generate(500, bar), tap: true, height: 90, topInset: 36));
    await tester.tap(target);
    await tester.pump();
    final y =
        tester.getTopLeft(find.text('Date')).dy - tester.getTopLeft(target).dy;
    expect(y, inInclusiveRange(25, 32));
    final scrollable =
        find.descendant(of: target, matching: find.byType(Scrollable));
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(scrollable, const Offset(0, -45));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  for (final axis in VerticalTextAlignment.values) {
    testWidgets('level labels clear the details panel with a $axis axis',
        (tester) async {
      const color = Color(0xff0000ff);
      await tester.pumpWidget(chart(List.generate(500, bar),
          tap: true,
          axis: axis,
          levels: const [
            ChartPriceLevel(
                price: 94.95, line: ChartCrossLineStyle(color: color, span: 0))
          ]));
      final right = axis == VerticalTextAlignment.right;
      await tester
          .tapAt(tester.getCenter(target) + Offset(right ? 35 : -35, 0));
      await tester.pump();
      final p = painter(tester);
      final canvas = Lines();
      p.paint(canvas, tester.getSize(target));
      final label = canvas.labels[color]!.single;
      final panel = tester
          .getRect(
              find.descendant(of: target, matching: find.byType(Scrollable)))
          .shift(-tester.getTopLeft(target));
      expect(label.overlaps(panel.inflate(4.5)), isFalse);
      expect(canvas.segments[color]!.single.top, p.getMainY(94.95));
    });
  }

  for (final tap in [false, true]) {
    for (final now in [false, true]) {
      testWidgets(
          'stationary ${tap ? "tap" : "hold"}, now price $now settles and refreshes',
          (tester) async {
        final data = List.generate(500, bar);
        var formats = 0;
        Widget build() => chart(data, tap: tap, now: now, format: (v) {
              formats++;
              return price(v);
            });
        await tester.pumpWidget(build());
        TestGesture? gesture;
        if (tap) {
          await tester.tap(target);
        } else {
          gesture = await hold(tester);
        }
        await tester.pump();
        await tester.pump();
        final candle = selected(tester);
        expectPanel(candle);
        formats = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(formats, 0,
            reason:
                'A stationary chart should not lay out and paint labels again');
        expect(tester.binding.hasScheduledFrame, isFalse);
        candle.close += .0051;
        candle.high += .02;
        await tester.pumpWidget(build());
        expectPanel(candle);
        if (tap) {
          await tester.tap(target);
        } else {
          await gesture!.up();
        }
        await tester.pump();
        expect(find.text('Close'), findsNothing);
      });
    }
  }

  testWidgets('panel matches the crosshair on the first frame of a move',
      (tester) async {
    final data = List.generate(500, bar);
    await tester.pumpWidget(chart(data));
    final g = await hold(tester);
    await tester.pump();
    await tester.pump();
    final before = selected(tester);
    await g.moveBy(const Offset(33, 0));
    await tester.pump();
    expect(selected(tester).time, before.time! + 180000);
    expectPanel(selected(tester));
    await g.up();
  });

  testWidgets(
      'selection stays in place across appends and history, then resumes live follow',
      (tester) async {
    final data = List.generate(500, bar);
    await tester.pumpWidget(chart(data, tap: true));
    await tester.tap(target);
    await tester.pump();
    final candle = selected(tester);
    final x = candleX(tester, candle);
    data.add(bar(500));
    await tester.pumpWidget(chart(data, tap: true));
    expect(selected(tester).time, candle.time);
    expect(candleX(tester, candle), x);
    data.insertAll(0, [bar(-2), bar(-1)]);
    await tester.pumpWidget(chart(data, tap: true));
    expect(selected(tester).time, candle.time);
    expectPanel(candle);
    await tester.tap(target);
    await tester.pump();
    final newest = candleX(tester, data.last);
    data.add(bar(501));
    await tester.pumpWidget(chart(data, tap: true));
    expect(candleX(tester, data.last), newest);
    expect(painter(tester).scrollX, 0);
  });

  testWidgets('tap mode keeps a valid selection after a long press ends',
      (tester) async {
    await tester.pumpWidget(chart(List.generate(60, bar), tap: true));
    final gesture = await hold(tester);
    final candle = selected(tester);
    await gesture.up();
    await tester.pump();
    expectPanel(candle);
    expect(painter(tester).isOnTap, isTrue);
  });

  testWidgets('release cannot restore a selection lost during a long press',
      (tester) async {
    await tester.pumpWidget(chart(List.generate(60, bar), tap: true));
    final gesture = await hold(tester);
    expectPanel(selected(tester));
    await tester.pumpWidget(chart([bar(200), bar(201)], tap: true));
    expect(find.text('Close'), findsNothing);
    await gesture.up();
    await tester.pump();
    expect(find.text('Close'), findsNothing);
    expect(painter(tester).isOnTap, isFalse);
    await tester.tap(target);
    await tester.pump();
    expectPanel(selected(tester));
  });

  testWidgets(
      'a tap in the trailing gap stays on the same bar when new bars arrive',
      (tester) async {
    final data = List.generate(500, bar);
    await tester.pumpWidget(chart(data, tap: true));
    await tester.tapAt(tester.getCenter(target) + const Offset(165, 0));
    await tester.pump();
    final last = data.last;
    expect(selected(tester), last);
    data.add(bar(500));
    await tester.pumpWidget(chart(data, tap: true));
    expect(selected(tester), last);
    expectPanel(last);
    await tester.pumpWidget(chart([bar(600)], tap: true));
    expect(find.text('Close'), findsNothing);
  });

  testWidgets(
      'a compact axis and precise prices survive a wider label and prepended history',
      (tester) async {
    final data = List.generate(500, bar);
    String exact(double v) => v.toStringAsFixed(6);
    Widget build() => chart(data,
        tap: true,
        format: (_) => '1K',
        exact: exact,
        levels: const [ChartPriceLevel(price: 94.95, label: 'Entry')]);
    await tester.pumpWidget(build());
    await tester.tap(target);
    await tester.pump();
    final point = selected(tester);
    final x = candleX(tester, point);
    expect(find.text(exact(point.close)), findsOneWidget);
    expect(painter(tester).mMainRenderer.format(point.close), '1K');
    expect(painter(tester).priceLevels.single.price, 94.95);
    final padding = painter(tester).xFrontPadding;
    data.last
      ..high = 100.02
      ..close = 100.01;
    data.insert(0, bar(-1)..open = 1.2345678);
    await tester.pumpWidget(build());
    expect(painter(tester).xFrontPadding, greaterThan(padding));
    expect(candleX(tester, point), x);
    expect(selected(tester), point);
    expect(find.text(exact(point.close)), findsOneWidget);
  });

  testWidgets('tiny prices retain a nonzero change without a formatter',
      (tester) async {
    final data = [
      bar(0)
        ..open = 1e-8
        ..close = 2e-8
        ..high = 3e-8
        ..low = 1e-8
    ];
    await tester.pumpWidget(chart(data, tap: true, format: null));
    await tester.tap(target);
    await tester.pump();
    expect(find.text('+0.00000001'), findsOneWidget);
  });

  testWidgets('long formatted values fit the info panel', (tester) async {
    final data = List.generate(500, bar);
    String exact(double v) => v.toStringAsFixed(18);
    await tester.pumpWidget(chart(data, tap: true, exact: exact));
    await tester.tap(target);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text(exact(selected(tester).high)), findsOneWidget);
  });

  testWidgets(
      'history is anchored when the measured price width and data change',
      (tester) async {
    final data = List.generate(500, bar);
    await tester.pumpWidget(chart(data));
    await tester.timedDrag(
        target, const Offset(120, 0), const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(painter(tester).scrollX, greaterThan(0));
    final left = data[painter(tester).mStartIndex];
    final x = candleX(tester, left);
    final padding = painter(tester).xFrontPadding;
    data.last.close = 100.01;
    data.last.high = 100.02;
    await tester.pumpWidget(chart(data));
    expect(painter(tester).xFrontPadding, greaterThan(padding));
    expect(candleX(tester, left), x);
    final g = await hold(tester);
    final candle = selected(tester);
    data.add(bar(500));
    data.insert(0, bar(-1));
    await tester.pumpWidget(chart(data));
    expect(selected(tester).time, candle.time);
    expect(candleX(tester, left), x);
    await g.up();
    await tester.pump();
    expect(candleX(tester, left), x);
  });
}

double candleX(WidgetTester tester, KLineEntity candle) {
  final p = painter(tester);
  return p.translateXtoX(p.getX(p.data!.indexOf(candle)));
}
