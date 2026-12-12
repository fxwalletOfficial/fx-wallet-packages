# k_chart_flutter

A high-performance, interactive candlestick (K-line) and line chart widget for Flutter, designed for crypto and financial data visualization.

- Gesture support: drag, scale, long press, fling
- Main chart indicators: MA, BOLL
- Secondary indicators: MACD, KDJ, RSI, WR, CCI
- Customizable style and internationalization
- Suitable for crypto, stock, and other financial charts

## Installation

```yaml
dependencies:
  k_chart_flutter: ^0.3.0
```

## Quick Start

```dart
// Initialize data
data = DataUtil.calculate(data);

// Use the KChartWidget
KChartWidget(
  data: data,
  style: ChartStyle(),
  isLine: true,
  isTrendLine: false,
  mainState: MainState.MA,
  volHidden: false,
  secondaryState: SecondaryState.MACD,
  timeFormat: TimeFormat.YEAR_MONTH_DAY,
  translations: {
    'en': ChartTranslations(
      date: 'Date',
      open: 'Open',
      high: 'High',
      low: 'Low',
      close: 'Close',
      changeAmount: 'Change',
      change: 'Change %',
      amount: 'Volume',
    )
  },
  showNowPrice: true,
  hideGrid: true,
  isTapShowInfoDialog: true,
  maDayList: const [1, 100, 1000],
  dataFormat: (value) => value.toStringAsFixed(2)
)
```

## Price axis

- The price axis, dates and max/min markers use `ChartStyle.dataFontSize`. The renderer styles' `fontSize` only sizes the indicator text (MA, BOLL, VOL, MACD…).
- On short charts the main chart draws fewer grid rows than `ChartStyle.gridRows`, so the top prices never overlap.
- `ChartStyle(roundYAxisTicks: true)` puts the main chart's grid lines and prices on round steps (1, 2 or 5 × 10ⁿ) instead of equal rows.
- `KChartWidget.xFrontPadding` is the empty room right of the newest candle (default 100). Pass `null` to size it to the widest price label the main chart paints when scrolled to the newest candle (the now price and the axis prices in view) plus 8px, at every zoom.

## Inspecting live candles and adding price levels

This example uses the unreleased API in this checkout. Supply candles in ascending
order with unique millisecond timestamps. Rebuild the widget after updating a
candle, appending data or prepending history.

```dart
import 'package:flutter/material.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

Widget liveChart(List<KLineEntity> candles) => SizedBox(
  height: 210,
  child: KChartWidget(
    data: candles,
    style: ChartStyle(
      main: const MainRendererStyle(yAxisAlignment: VerticalTextAlignment.right),
      roundYAxisTicks: true,
    ),
    isTrendLine: false,
    isTapShowInfoDialog: true,
    mainState: MainState.NONE,
    secondaryState: SecondaryState.NONE,
    volHidden: true,
    xFrontPadding: null,
    dataFormat: (value) => value.toStringAsFixed(2),
    priceFormat: (value) => value.toStringAsFixed(6),
    priceLevels: const [
      ChartPriceLevel(
        price: 12.345678,
        label: 'Entry',
        line: ChartCrossLineStyle(color: Color(0xff315bb0), span: 0),
      ),
      ChartPriceLevel(
        price: 12.420000,
        label: 'Target',
        line: ChartCrossLineStyle(color: Color(0xff177458), length: 6, span: 3),
      ),
    ],
  ),
);
```

- Long press or tap to inspect a candle. The chart keeps that timestamp in
  place and refreshes its values. Dismissing the selection resumes live updates
  at the newest bar if you were following it. A scrolled-back view stays in
  history. If the anchored timestamp disappears, the chart returns to the latest bar.
- `priceFormat` formats OHLC, absolute change, the crosshair, price markers
  and price levels. Axis ticks and indicators still use `dataFormat`. Without
  `priceFormat`, prices use `dataFormat` when supplied, otherwise each price
  uses its own decimal representation. Use a formatter for fixed trailing zeros.
- Levels outside the main renderer's price range are hidden. Labels sit opposite
  the price axis and move vertically to avoid one another. During inspection,
  labels avoid the crosshair price even when the details panel is hidden.
  With the panel open, the current price uses the opposite edge.
  High and low markers that would overlap the panel or price labels are hidden
  during inspection. When space is tight, level labels drop the name first.
  A label that cannot fit the full price is omitted. Earlier levels take priority
  when height is limited. All in-range lines stay at their original prices.
  A nonpositive dash length or gap draws a solid line.

## Example

A full demo app is available at `examples/k_chart_demo` in this repository. You can run and debug it locally.

## Contributing

Issues and PRs are welcome!

## License

MIT
