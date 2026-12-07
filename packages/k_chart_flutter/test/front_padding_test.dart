import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

KLineEntity _candle(double low, double high, {int time = 0}) =>
    KLineEntity.fromCustom(
        open: low, close: high, high: high, low: low, vol: 1, time: time);

double _width(String text) {
  final style = ChartStyle();
  final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
              fontSize: style.dataFontSize, fontFamily: style.fontFamily)),
      textDirection: TextDirection.ltr)
    ..layout();
  final width = tp.width;
  tp.dispose();
  return width;
}

ChartPainter _painter(List<KLineEntity>? data,
        {double? xFrontPadding,
        double scaleX = 1,
        double scrollX = 0,
        MainState mainState = MainState.NONE,
        ChartStyle? style,
        bool hideGrid = false,
        bool showNowPrice = true,
        String Function(double value)? dataFormat}) =>
    ChartPainter(
        style: style ?? ChartStyle(),
        lines: const [],
        isTrendLine: false,
        selectY: 0.0,
        data: data,
        scaleX: scaleX,
        scrollX: scrollX,
        isLongPass: false,
        selectX: 0.0,
        xFrontPadding: xFrontPadding,
        isOnTap: false,
        isTapShowInfoDialog: false,
        mainState: mainState,
        volHidden: true,
        secondaryState: SecondaryState.NONE,
        hideGrid: hideGrid,
        showNowPrice: showNowPrice,
        dataFormat: dataFormat);

/// Paints [painter] at 380 × 120, which leaves a 78px main chart, and returns
/// the front padding it painted with.
double _paint(ChartPainter painter) {
  painter.paint(Canvas(PictureRecorder()), const Size(380, 120));
  return painter.xFrontPadding;
}

/// The prices the main chart's axis painted.
List<String> _axisLabels(ChartPainter painter) {
  final renderer = painter.mMainRenderer as MainRenderer;
  return [
    for (final value in renderer.axisValues(painter.mMainGridRows))
      renderer.format(value)
  ];
}

/// Checks that the newest candle ends left of the now-price label and of every
/// axis label [painter] painted on the right of a 380px chart.
void _expectNewestCandleClear(ChartPainter painter, String reason) {
  final main = painter.style.main;
  final newest = painter.data!.length - 1;
  final candleRight = painter.translateXtoX(painter.getX(newest)) +
      main.candleWidth / 2 * painter.scaleX;

  expect(candleRight,
      lessThanOrEqualTo(380 - _width(painter.format(painter.data!.last.close))),
      reason: 'now-price label, $reason');
  for (final label in _axisLabels(painter)) {
    expect(candleRight,
        lessThanOrEqualTo(380 - main.padding.right - _width(label)),
        reason: '$label, $reason');
  }
}

final _rightAxis =
    MainRendererStyle(yAxisAlignment: VerticalTextAlignment.right);

String _wholeNumber(double value) => value.toStringAsFixed(0);

/// Whole thousands as K from 1000 up, two decimals below.
String _compact(double value) => value >= 1000
    ? '${(value / 1000).toStringAsFixed(0)}K'
    : value.toStringAsFixed(2);

/// 60 candles from 1 to 1000 closing at [close], so with [_compact] both ends
/// of the axis read 1K and 1.00 while prices inside the range are wider.
List<KLineEntity> _oneToAThousand(double close) => [
      for (var i = 0; i < 60; i++)
        KLineEntity.fromCustom(
            open: 1,
            close: close,
            high: 1000,
            low: 1,
            vol: 1,
            time: i * 3600000)
    ];

void main() {
  group('ChartPainter.measureFrontPadding', () {
    test('keeps 100 when there are no candles', () {
      expect(_paint(_painter(null)), ChartPainter.defaultFrontPadding);
      expect(_paint(_painter(const [])), ChartPainter.defaultFrontPadding);
    });

    test('keeps a padding the caller passes', () {
      expect(_paint(_painter([_candle(120, 130)], xFrontPadding: 40)), 40);
    });

    test('measures the newest close as the now-price label shows it', () {
      final painter = _painter(_oneToAThousand(999.99),
          hideGrid: true, dataFormat: _compact);

      expect(_width('999.99'), greaterThan(_width('1.00')));
      expect(_paint(painter), _width('999.99') + 8);
      expect(painter.measureFrontPadding(gap: 2), _width('999.99') + 2);
    });

    test(
        'measures axis prices inside the range, which can be wider than its ends',
        () {
      final painter = _painter(_oneToAThousand(1),
          showNowPrice: false, dataFormat: _compact);
      final padding = _paint(painter);
      final labels = _axisLabels(painter);

      expect(labels.first, '1K');
      expect(labels.last, '1.00');
      for (final label in labels) {
        expect(padding, greaterThanOrEqualTo(_width(label) + 8), reason: label);
      }
      expect(padding, greaterThan(_width('1.00') + 8));
    });

    test('keeps the newest candle clear of the right-hand labels at every zoom',
        () {
      // The review's case: a 380 × 120 chart with the axis on the right.
      for (final scaleX in [0.5, 1.0, 2.0]) {
        final painter = _painter(_oneToAThousand(999.99),
            scaleX: scaleX,
            style: ChartStyle(main: _rightAxis),
            dataFormat: _compact);
        _paint(painter);
        _expectNewestCandleClear(painter, 'scaleX $scaleX');
      }
    });

    test('measures the axis labels in view, not older candles off screen', () {
      // The review's second case: the oldest candle reached 20,000, the 199 in
      // view since stay between 1 and 900 and close at 1.
      final data = [
        for (var i = 0; i < 200; i++)
          KLineEntity.fromCustom(
              open: 1,
              close: 1,
              high: i == 0 ? 20000 : 900,
              low: 1,
              vol: 1,
              time: i * 3600000)
      ];
      for (final roundTicks in [false, true]) {
        for (final scaleX in [0.5, 1.0, 2.0]) {
          final painter = _painter(data,
              scaleX: scaleX,
              style: ChartStyle(main: _rightAxis, roundYAxisTicks: roundTicks),
              dataFormat: _compact);
          _paint(painter);

          expect(painter.mStartIndex, greaterThan(0));
          _expectNewestCandleClear(
              painter, 'roundYAxisTicks $roundTicks, scaleX $scaleX');
        }
      }
    });

    test('follows the view when the same painter paints at a new size', () {
      // A parent can resize the chart without rebuilding it, and then the same
      // painter paints again. The review's case: narrowed from 700 to 380, the
      // candle at 55 with its high of 300 leaves the view, which tops out at
      // 205, and the axis labels have up to four decimals.
      String upToFourDecimals(double value) =>
          value.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
      final data = [
        for (var i = 0; i < 100; i++)
          KLineEntity.fromCustom(
              open: 150,
              close: 150,
              high: i == 55 ? 300 : 205,
              low: 100,
              vol: 1,
              time: i * 3600000)
      ];
      final painter = _painter(data,
          style: ChartStyle(main: _rightAxis), dataFormat: upToFourDecimals);

      painter.paint(Canvas(PictureRecorder()), const Size(700, 120));
      expect(painter.mStartIndex, lessThanOrEqualTo(55));
      expect(painter.mMainMaxValue, 300);

      _paint(painter);
      expect(painter.mStartIndex, greaterThan(55));
      expect(painter.mMainMaxValue, 205);
      _expectNewestCandleClear(painter, 'narrowed to 380');
    });

    test('does not change while scrolling', () {
      // Scrolled back a little, the candle at 165 with its low of 1 comes into
      // view and the axis shows prices like 765.67, wider than the 1K and 2K
      // it shows scrolled to the end.
      final data = [
        for (var i = 0; i < 200; i++)
          KLineEntity.fromCustom(
              open: 1500,
              close: 1500,
              high: 2000,
              low: i == 165 ? 1 : 1000,
              vol: 1,
              time: i * 3600000)
      ];
      final atEnd = _painter(data, dataFormat: _compact);
      final padding = _paint(atEnd);
      // Scrolled back by the padding and a little more, the newest candle is
      // still painted.
      final scrolled =
          _painter(data, scrollX: padding + 5, dataFormat: _compact);

      expect(atEnd.mStartIndex, greaterThan(165));
      expect(_paint(scrolled), padding);
      expect(scrolled.mStartIndex, lessThanOrEqualTo(165));
      expect(scrolled.mStopIndex, data.length - 1);
      double widest(ChartPainter painter) =>
          _axisLabels(painter).map(_width).reduce((a, b) => a > b ? a : b);
      expect(widest(scrolled), greaterThan(widest(atEnd)));
    });

    test('measures only the labels the chart paints', () {
      // Without a formatter the now-price label keeps the first candle's eight
      // decimals while the axis shows two.
      final data = [_candle(0.00000561, 0.00000598)];

      expect(_paint(_painter(data)), _width('0.00000598') + 8);
      expect(_paint(_painter(data, showNowPrice: false)), _width('0.00') + 8);
      expect(_paint(_painter(data, showNowPrice: false, hideGrid: true)), 8);
    });

    test('stays as wide on screen at every zoom', () {
      final data = [_candle(120, 130), _candle(118, 126)];
      final padding = _paint(_painter(data));

      expect(_paint(_painter(data, scaleX: 0.5)), closeTo(padding * 2, 1e-9));
      expect(_paint(_painter(data, scaleX: 2)), closeTo(padding / 2, 1e-9));
    });

    test('without a formatter measures the axis\'s two decimals', () {
      // The first candle has one decimal, so the now-price label shows 12.5,
      // but the axis shows two decimals, up to 14.12 for its top line.
      final data = [_candle(1.5, 2.5), _candle(1.5, 12.5)];

      expect(_paint(_painter(data)), _width('14.12') + 8);
      expect(_width('14.12'), greaterThan(_width('12.5')));
    });

    test('makes room for the top label, which sits above the highest price',
        () {
      // With equal rows the top line of a 78px chart is labelled
      // 99 + 9 × 10 / 68 ≈ 100.3.
      final data = [_candle(90, 99), _candle(91, 98)];

      expect(
          _paint(_painter(data, dataFormat: _wholeNumber)), _width('100') + 8);
    });

    test('includes the Bollinger bands when the main chart shows them', () {
      final data = [
        _candle(40, 50)
          ..up = 1000
          ..dn = 30,
        _candle(41, 49)
          ..up = 900
          ..dn = 35,
      ];

      expect(
          _paint(_painter(data, dataFormat: _wholeNumber)), _width('51') + 8);
      expect(
          _paint(_painter(data,
              mainState: MainState.BOLL, dataFormat: _wholeNumber)),
          _width('1143') + 8);
    });
  });

  testWidgets(
      'a short chart with round ticks and a measured front padding paints without errors',
      (tester) async {
    final data = [
      for (var i = 0; i < 60; i++)
        _candle(120 + i % 7, 124 + i % 9, time: i * 3600000)
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 380,
          height: 120,
          child: KChartWidget(
            data: data,
            isTrendLine: false,
            xFrontPadding: null,
            mainState: MainState.NONE,
            volHidden: true,
            secondaryState: SecondaryState.NONE,
            style: ChartStyle(roundYAxisTicks: true),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  });
}
