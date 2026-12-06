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
        scrollX: 0.0,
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

/// The prices the main chart's axis painted, top first, in equal-row mode.
List<String> _axisLabels(ChartPainter painter) {
  final renderer = painter.mMainRenderer;
  final rows = painter.mMainGridRows;
  final rowSpace = renderer.chartRect.height / rows;
  return [
    for (var i = 0; i <= rows; i++)
      renderer
          .format((rows - i) * rowSpace / renderer.scaleY + renderer.minValue)
  ];
}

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
      final style = ChartStyle(
          main: MainRendererStyle(yAxisAlignment: VerticalTextAlignment.right));
      for (final scaleX in [0.5, 1.0, 2.0]) {
        final painter = _painter(_oneToAThousand(999.99),
            scaleX: scaleX, style: style, dataFormat: _compact);
        _paint(painter);
        final newest = painter.data!.length - 1;
        final candleRight = painter.translateXtoX(painter.getX(newest)) +
            style.main.candleWidth / 2 * scaleX;

        expect(candleRight, lessThanOrEqualTo(380 - _width('999.99')),
            reason: 'now-price label at scaleX $scaleX');
        for (final label in _axisLabels(painter)) {
          expect(candleRight,
              lessThanOrEqualTo(380 - style.main.padding.right - _width(label)),
              reason: '$label at scaleX $scaleX');
        }
      }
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
