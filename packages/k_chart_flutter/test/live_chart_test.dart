import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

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
        String Function(double)? format = price,
        String Function(double)? exact,
        List<ChartPriceLevel> levels = const []}) =>
    MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox(
      width: 360,
      height: 210,
      child: KChartWidget(
        data: data,
        isTrendLine: false,
        style: ChartStyle(select: const ChartSelectStyle(width: 170)),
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
    ))));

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
