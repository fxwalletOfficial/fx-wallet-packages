## [0.1.0]

* NEW: Initial Release.

## [0.1.1]

* NEW: Update UI.

## [0.1.2]

* NEW: Remove ListView extents for detail dialog to adjust different screen size.

## [0.1.3]

- FEAT: Support FontFamily settings.

## [0.2.0]

- FIX: The main chart draws fewer grid rows when its rows are shorter than two price labels plus half a label, so the top two prices no longer overlap on short charts. Tall charts are unchanged.
- FEAT: `ChartStyle.roundYAxisTicks` (default `false`) puts the main chart's grid lines and prices on round steps (1, 2 or 5 × 10ⁿ).
- FEAT: `KChartWidget.xFrontPadding` accepts `null` to size the room right of the newest candle to the widest price label the main chart paints when scrolled to the newest candle (the now price and the axis prices in view) plus 8px, at every zoom. The default stays 100.
- DOCS: `ChartStyle.dataFontSize` drives the price axis; `RendererStyle.fontSize` only sizes the indicator text.

## [0.3.0]

- FIX: Keep price level labels clear of the crosshair price even when the details panel is hidden.
- FIX: Avoid a paint error on very short charts. If a data refresh removes the selected candle during a long press, keep the selection dismissed on release.
- FIX: Keep the current price clear of the details panel and crosshair, hide conflicting high and low markers during inspection, and avoid truncating level prices.
- FIX: Show the selected candle and its details on the same frame and stop repainting when a tap or long press is stationary.
- FIX: Reuse the candle layer, price lines and fixed marker text layouts during long-press movement. Skip updates within a candle and refresh the layouts when chart data or styling changes. Keep the scrollable details panel clear of page insets and move level labels out from under it.
- FIX: Draw horizontal lines in screen pixels across the visible chart at every zoom level.
- FIX: Keep the inspected timestamp and historical viewport stable as candles change, history loads or measured padding changes.
- FEAT: Add optional `priceLevels` with styled lines and collision-aware labels, without rescaling the chart.
- FEAT: Add `priceFormat` for detailed prices independent of axis formatting. With neither formatter set, prices use their own precision instead of the first candle's precision.
