import 'dart:async' show StreamSink;
import 'dart:math' show max, min;

import 'package:flutter/material.dart';

import 'package:k_chart_flutter/entity/info_window_entity.dart';
import 'package:k_chart_flutter/entity/k_line_entity.dart';
import 'package:k_chart_flutter/renderer/base_chart_painter.dart';
import 'package:k_chart_flutter/renderer/base_chart_renderer.dart';
import 'package:k_chart_flutter/renderer/main_renderer.dart';
import 'package:k_chart_flutter/renderer/secondary_renderer.dart';
import 'package:k_chart_flutter/renderer/vol_renderer.dart';
import 'package:k_chart_flutter/utils/axis_layout.dart';
import 'package:k_chart_flutter/utils/date_format_util.dart';

class TrendLine {
  final Offset p1;
  final Offset p2;
  final double maxHeight;
  final double scale;

  TrendLine(this.p1, this.p2, this.maxHeight, this.scale);
}

double trendLineX = 0;

class ChartPainter extends BaseChartPainter {
  final List<TrendLine> lines; //For TrendLine
  final bool isTrendLine; //For TrendLine
  bool isRecordingCord = false; //For TrendLine
  final double selectY; //For TrendLine
  static get maxScrollX => BaseChartPainter.maxScrollX;
  late BaseChartRenderer mMainRenderer;
  BaseChartRenderer? mVolRenderer, mSecondaryRenderer;
  StreamSink<InfoWindowEntity?>? sink;
  List<int> maDayList;
  late Paint selectPointPaint;
  late Paint selectorBorderPaint;
  late Paint nowPricePaint;
  final ChartStyle style;
  final bool hideGrid;
  final bool showNowPrice;
  final bool showInfoDialog;
  double get infoDialogWidth => style.select.width ?? mWidth / 3;

  final String Function(double value)? dataFormat;
  final String Function(double value)? priceFormat;
  final List<ChartPriceLevel> priceLevels;

  /// Main chart grid rows for this paint: [ChartStyle.gridRows], or fewer when
  /// the rows are too short for the price labels. See [fitGridRows].
  int mMainGridRows = 4;

  /// Whether [xFrontPadding] is measured on every paint, because
  /// [KChartWidget.xFrontPadding] was null. See [measureFrontPadding].
  final bool autoFrontPadding;

  ChartPainter({
    required this.style,
    required this.lines, //For TrendLine
    required this.isTrendLine, //For TrendLine
    required this.selectY, //For TrendLine
    required data,
    required scaleX,
    required scrollX,
    required isLongPass,
    required selectX,
    required double? xFrontPadding,
    isOnTap,
    isTapShowInfoDialog,
    mainState,
    volHidden,
    secondaryState,
    this.sink,
    bool isLine = false,
    this.hideGrid = false,
    this.showNowPrice = true,
    this.showInfoDialog = false,
    this.maDayList = const [5, 10, 20],
    this.dataFormat,
    this.priceFormat,
    this.priceLevels = const []
  }) : autoFrontPadding = xFrontPadding == null, super(
    style: style,
    data: data,
    scaleX: scaleX,
    scrollX: scrollX,
    isLongPress: isLongPass,
    isOnTap: isOnTap,
    isTapShowInfoDialog: isTapShowInfoDialog,
    selectX: selectX,
    mainState: mainState,
    volHidden: volHidden,
    secondaryState: secondaryState,
    xFrontPadding: xFrontPadding ?? defaultFrontPadding,
    isLine: isLine
  ) {
    selectPointPaint = Paint()
      ..isAntiAlias = true
      ..strokeWidth = 0.5
      ..color = style.select.colors.fill;
    selectorBorderPaint = Paint()
      ..isAntiAlias = true
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke
      ..color = style.select.colors.border;
    nowPricePaint = Paint()
      ..strokeWidth = style.nowPriceLineWidth
      ..isAntiAlias = true;
  }

  @override
  void initChartRenderer() {
    mMainRenderer = _createMainRenderer(mMainMaxValue, mMainMinValue);
    mMainGridRows = mGridRows;
    if (data?.isNotEmpty ?? false) {
      final label = getTextPainter(format(mMainMaxValue), style.colors.defaultText);
      mMainGridRows = _fitMainGridRows(label.height);
      label.dispose();
    }
    if (mVolRect != null) mVolRenderer = VolRenderer(
      chartRect: mVolRect!,
      maxValue: mVolMaxValue,
      minValue: mVolMinValue,
      style: style.volume,
      dataFormat: dataFormat
    );

    if (mSecondaryRect != null) {
      mSecondaryRenderer = SecondaryRenderer(
        chartRect: mSecondaryRect!,
        maxValue: mSecondaryMaxValue,
        minValue: mSecondaryMinValue,
        state: secondaryState,
        style: style.secondary,
        dataFormat: dataFormat
      );
    }
  }

  MainRenderer _createMainRenderer(double maxValue, double minValue) => MainRenderer(
    chartRect: mMainRect,
    maxValue: maxValue,
    minValue: minValue,
    state: mainState,
    isLine: isLine,
    style: style.main,
    scaleX: scaleX,
    maDayList: maDayList,
    roundTicks: style.roundYAxisTicks,
    dataFormat: dataFormat
  );

  /// Main chart grid rows when a price label is [labelHeight] tall. See [mMainGridRows].
  int _fitMainGridRows(double labelHeight) => fitGridRows(mGridRows, mMainRect.height, labelHeight);

  @override
  void drawBg(Canvas canvas, Size size) {
    Paint mBgPaint = Paint();
    Gradient mBgGradient = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: style.colors.background
    );
    Rect mainRect = Rect.fromLTRB(0, 0, mMainRect.width, mMainRect.height + style.main.padding.top);
    canvas.drawRect(mainRect, mBgPaint..shader = mBgGradient.createShader(mainRect));

    if (mVolRect != null) {
      Rect volRect = Rect.fromLTRB(0, mVolRect!.top - style.volume.padding.top, mVolRect!.width, mVolRect!.bottom);
      canvas.drawRect(volRect, mBgPaint..shader = mBgGradient.createShader(volRect));
    }

    if (mSecondaryRect != null) {
      Rect secondaryRect = Rect.fromLTRB(0, mSecondaryRect!.top - style.secondary.padding.top, mSecondaryRect!.width, mSecondaryRect!.bottom);
      canvas.drawRect(secondaryRect, mBgPaint..shader = mBgGradient.createShader(secondaryRect));
    }
    Rect dateRect = Rect.fromLTRB(0, size.height - style.main.padding.bottom, size.width, size.height);
    canvas.drawRect(dateRect, mBgPaint..shader = mBgGradient.createShader(dateRect));
  }

  @override
  void drawGrid(canvas) {
    if (!hideGrid) {
      mMainRenderer.drawGrid(canvas, mMainGridRows, mGridColumns);
      mVolRenderer?.drawGrid(canvas, mGridRows, mGridColumns);
      mSecondaryRenderer?.drawGrid(canvas, mGridRows, mGridColumns);
    }
  }

  @override
  void drawChart(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(mTranslateX * scaleX, 0.0);
    canvas.scale(scaleX, 1.0);
    for (int i = mStartIndex; data != null && i <= mStopIndex; i++) {
      KLineEntity? curPoint = data?[i];
      if (curPoint == null) continue;
      KLineEntity lastPoint = i == 0 ? curPoint : data![i - 1];
      double curX = getX(i);
      double lastX = i == 0 ? curX : getX(i - 1);

      mMainRenderer.drawChart(lastPoint, curPoint, lastX, curX, size, canvas);
      mVolRenderer?.drawChart(lastPoint, curPoint, lastX, curX, size, canvas);
      mSecondaryRenderer?.drawChart(lastPoint, curPoint, lastX, curX, size, canvas);
    }

    if (isTrendLine) drawTrendLines(canvas, size);
    canvas.restore();

    if (!separateSelection && (isLongPress || (isTapShowInfoDialog && isOnTap)) && !isTrendLine) drawCrossLine(canvas, size);
  }

  void paintSelection(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    drawCrossLine(canvas, size);
    drawText(canvas, data!.last, 5);
    if (!_hasPanel) _drawPriceLevels(canvas);
    drawCrossLineText(canvas, size);
    canvas.restore();
  }

  @override
  void drawVerticalText(canvas) {
    var textStyle = getTextStyle(style.colors.defaultText);
    if (!hideGrid) mMainRenderer.drawVerticalText(canvas, textStyle, mMainGridRows);

    mVolRenderer?.drawVerticalText(canvas, textStyle, mGridRows);
    mSecondaryRenderer?.drawVerticalText(canvas, textStyle, mGridRows);
  }

  @override
  void drawDate(Canvas canvas, Size size) {
    if (data == null) return;

    double columnSpace = size.width / mGridColumns;
    double startX = getX(mStartIndex) - mPointWidth / 2;
    double stopX = getX(mStopIndex) + mPointWidth / 2;
    double x = 0.0;
    double y = 0.0;
    for (var i = 0; i <= mGridColumns; ++i) {
      double translateX = xToTranslateX(columnSpace * i);

      if (translateX >= startX && translateX <= stopX) {
        int index = indexOfTranslateX(translateX);

        if (data?[index] == null) continue;
        TextPainter tp = getTextPainter(getDate(data![index].time), null);
        y = size.height - (style.main.padding.bottom - tp.height) / 2 - tp.height;
        x = columnSpace * i - tp.width / 2;
        // Prevent date text out of canvas
        if (x < 0) x = 0;
        if (x > size.width - tp.width) x = size.width - tp.width;
        tp.paint(canvas, Offset(x, y));
      }
    }
  }

  @override
  void drawCrossLineText(Canvas canvas, Size size) {
    final index = calculateSelectedX(selectX);
    final point = getItem(index);

    final tp = getTextPainter(format(point.close), style.select.colors.text);
    if (_hasPanel) _drawPriceLevels(canvas, selectedText: tp);
    double textHeight = tp.height;
    double textWidth = tp.width;

    double w1 = 5;
    double w2 = 3;
    double r = textHeight / 2 + w2;
    double y = getMainY(point.close);
    double x;
    bool isLeft = false;
    if (translateXtoX(getX(index)) < mWidth / 2) {
      isLeft = false;
      x = 1;
      Path path = new Path();
      path.moveTo(x, y - r);
      path.lineTo(x, y + r);
      path.lineTo(textWidth + 2 * w1, y + r);
      path.lineTo(textWidth + 2 * w1 + w2, y);
      path.lineTo(textWidth + 2 * w1, y - r);
      path.close();
      canvas.drawPath(path, selectPointPaint);
      canvas.drawPath(path, selectorBorderPaint);
      tp.paint(canvas, Offset(x + w1, y - textHeight / 2));
    } else {
      isLeft = true;
      x = mWidth - textWidth - 1 - 2 * w1 - w2;
      Path path = new Path();
      path.moveTo(x, y);
      path.lineTo(x + w2, y + r);
      path.lineTo(mWidth - 2, y + r);
      path.lineTo(mWidth - 2, y - r);
      path.lineTo(x + w2, y - r);
      path.close();
      canvas.drawPath(path, selectPointPaint);
      canvas.drawPath(path, selectorBorderPaint);
      tp.paint(canvas, Offset(x + w1 + w2, y - textHeight / 2));
    }

    tp.dispose();
    final dateTp = getTextPainter(getDate(point.time), style.select.colors.text);
    textWidth = dateTp.width;
    r = textHeight / 2;
    x = translateXtoX(getX(index));
    y = size.height - style.main.padding.bottom;

    if (x < textWidth + 2 * w1) {
      x = 1 + textWidth / 2 + w1;
    } else if (mWidth - x < textWidth + 2 * w1) {
      x = mWidth - 1 - textWidth / 2 - w1;
    }
    double baseLine = textHeight / 2;
    canvas.drawRect(Rect.fromLTRB(x - textWidth / 2 - w1, y, x + textWidth / 2 + w1, y + baseLine + r), selectPointPaint);
    canvas.drawRect(Rect.fromLTRB(x - textWidth / 2 - w1, y, x + textWidth / 2 + w1, y + baseLine + r), selectorBorderPaint);

    dateTp.paint(canvas, Offset(x - textWidth / 2, y));
    dateTp.dispose();
    //长按显示这条数据详情
    sink?.add(InfoWindowEntity(point, isLeft: isLeft));
  }

  @override
  void drawText(Canvas canvas, KLineEntity data, double x) {
    //长按显示按中的数据
    if (isLongPress || (isTapShowInfoDialog && isOnTap)) {
      var index = calculateSelectedX(selectX);
      data = getItem(index);
    }
    //松开显示最后一条数据
    mMainRenderer.drawText(canvas, data, x);
    mVolRenderer?.drawText(canvas, data, x);
    mSecondaryRenderer?.drawText(canvas, data, x);
  }

  // Only fixed markers belong here. Crosshair text changes with every candle.
  final _markerLayouts = <(String, Color), TextPainter>{};

  TextPainter _markerText(String value, Color color) {
    if (!separateSelection) return getTextPainter(value, color);
    return _markerLayouts.putIfAbsent((value, color), () => getTextPainter(value, color));
  }

  /// Release text layouts retained for the current long press.
  void clearMarkerLayouts() {
    for (final text in _markerLayouts.values) {
      text.dispose();
    }
    _markerLayouts.clear();
  }

  @override
  void prepareLayout(Size size) {
    clearMarkerLayouts();
    super.prepareLayout(size);
  }

  bool get _hasPanel => showInfoDialog && (isLongPress || (isTapShowInfoDialog && isOnTap));

  @override
  void drawMaxAndMin(Canvas canvas) {
    // Panel and price bounds are known only when the selection is painted.
    if (!_hasPanel) _drawExtrema(canvas, const []);
  }

  void _drawExtrema(Canvas canvas, List<Rect> occupied) {
    if (isLine) return;
    final paint = Paint()
      ..strokeWidth = 1
      ..color = style.colors.minColor;

    void marker(int index, double value, Color color) {
      final x = translateXtoX(getX(index));
      final y = getMainY(value);
      final text = _markerText(format(value), color);
      final right = x < mWidth / 2;
      final end = x + (right ? 20 : -20);
      final offset = Offset(right ? end + 5 : end - 5 - text.width, y - text.height / 2);
      final bounds = (offset & text.size).expandToInclude(Rect.fromLTRB(x, y, x, y));
      if (!occupied.any(bounds.overlaps)) {
        canvas.drawLine(Offset(x, y), Offset(end, y), paint);
        text.paint(canvas, offset);
      }
      if (!separateSelection) text.dispose();
    }

    marker(mMainMinIndex, mMainLowMinValue, style.colors.minColor);
    marker(mMainMaxIndex, mMainHighMaxValue, style.colors.maxColor);
  }

  // At very short heights the padded content area can invert the Y range.
  double get _currentPriceY => max(getMainY(mMainHighMaxValue),
      min(getMainY(data!.last.close), getMainY(mMainLowMinValue)));

  double? _levelY(double price) {
    if (!price.isFinite || price < mMainRenderer.minValue || price > mMainRenderer.maxValue) return null;
    final y = getMainY(price);
    return y.isFinite && y >= mMainRect.top && y <= mMainRect.bottom ? y : null;
  }

  @override
  void drawNowPrice(Canvas canvas) {
    // Price lines stay fixed while the labels avoid the moving panel.
    for (final level in priceLevels) {
      final y = _levelY(level.price);
      if (y == null) continue;
      final line = level.line;
      final paint = Paint()
        ..color = line.color
        ..strokeWidth = line.width;
      _drawHorizontal(canvas, y, paint, line.length, line.span);
    }
    if (showNowPrice && data != null) {
      _drawHorizontal(canvas, _currentPriceY, _currentPaint, style.nowPriceLineLength, style.nowPriceLineSpan);
    }
    if (!separateSelection && !_hasPanel) _drawPriceLevels(canvas);
  }

  Paint get _currentPaint => nowPricePaint
    ..color = data!.last.close >= data!.last.open ? style.colors.nowPriceUp : style.colors.nowPriceDown;

  Rect? _drawCurrentPrice(Canvas canvas, double? selectedX, Rect? callout) {
    if (!showNowPrice || data == null) return null;
    final value = data!.last.close;
    final y = _currentPriceY;

    // The panel switches sides during inspection. Keep the marker on the
    // free edge, moving only its label if the selected price is nearby.
    final text = _markerText(format(value), style.colors.nowPriceText);
    if (selectedX != null && text.width > mWidth - infoDialogWidth - style.select.margin.left) {
      if (!separateSelection) text.dispose();
      return null;
    }
    final left = selectedX == null
        ? style.main.yAxisAlignment == VerticalTextAlignment.left
        : selectedX < mWidth / 2;
    var rect = Rect.fromLTWH(left ? 0 : mWidth - text.width, y - text.height / 2, text.width, text.height);
    if (callout != null && rect.overlaps(callout)) {
      final above = callout.top - text.height;
      final below = callout.bottom;
      final fitsAbove = above >= mMainRect.top;
      final fitsBelow = below + text.height <= mMainRect.bottom;
      if (!fitsAbove && !fitsBelow) {
        if (!separateSelection) text.dispose();
        return null;
      }
      final top = fitsAbove && (!fitsBelow || y < callout.center.dy) ? above : below;
      rect = rect.shift(Offset(0, top - rect.top));
    }
    canvas.drawRect(rect, _currentPaint);
    text.paint(canvas, rect.topLeft);
    if (!separateSelection) text.dispose();
    return rect;
  }

  /// For TrendLine
  void drawTrendLines(Canvas canvas, Size size) {
    var index = calculateSelectedX(selectX);
    Paint paintY = Paint()
      ..color = Colors.orange
      ..strokeWidth = 1
      ..isAntiAlias = true;
    double x = getX(index);
    trendLineX = x;

    double y = selectY;

    // k线图竖线
    canvas.drawLine(Offset(x, style.main.padding.top), Offset(x, size.height - style.main.padding.bottom), paintY);
    Paint paintX = Paint()
      ..color = Colors.orangeAccent
      ..strokeWidth = 1
      ..isAntiAlias = true;
    Paint paint = Paint()
      ..color = Colors.orange
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(-mTranslateX, y),
        Offset(-mTranslateX + mWidth / scaleX, y), paintX);
    if (scaleX >= 1) {
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), height: 15.0 * scaleX, width: 15.0), paint);
    } else {
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), height: 10.0, width: 10.0 / scaleX), paint);
    }
    if (lines.length >= 1) {
      lines.forEach((element) {
        var y1 = -((element.p1.dy - 35) / element.scale) + element.maxHeight;
        var y2 = -((element.p2.dy - 35) / element.scale) + element.maxHeight;
        var a = (trendLineMax! - y1) * trendLineScale! + trendLineContentRec!;
        var b = (trendLineMax! - y2) * trendLineScale! + trendLineContentRec!;
        var p1 = Offset(element.p1.dx, a);
        var p2 = Offset(element.p2.dx, b);
        canvas.drawLine(p1, element.p2 == Offset(-1, -1) ? Offset(x, y) : p2,
          Paint()
            ..color = Colors.yellow
            ..strokeWidth = 2
        );
      });
    }
  }

  // Reserve the price markers only on rows they actually occupy.
  Rect _levelLabelArea(double? x, Rect row, Rect? callout, Rect? current) {
    if (x == null) return row;
    final panelLeft = x >= mWidth / 2;
    final panel = style.select.margin.left + infoDialogWidth + 4;
    var edge = 0.0;
    if (callout != null && row.overlaps(callout)) edge = callout.width;
    if (current != null && row.overlaps(current.inflate(2))) edge = max(edge, current.width + 4);
    final left = panelLeft ? panel : edge;
    final right = mWidth - (panelLeft ? edge : panel);
    final gap = style.select.dot.diameter / 2 + 2;
    if (x - left > right - x) {
      return Rect.fromLTRB(left, row.top, min(right, x - gap), row.bottom);
    }
    return Rect.fromLTRB(max(left, x + gap), row.top, right, row.bottom);
  }

  void _drawPriceLevels(Canvas canvas, {TextPainter? selectedText}) {
    if (selectedText == null && priceLevels.isEmpty) {
      if (showNowPrice) _drawCurrentPrice(canvas, null, null);
      return;
    }
    List<Rect>? occupied;
    double? selectedX;
    Rect? callout;
    if (selectedText != null) {
      final index = calculateSelectedX(selectX);
      selectedX = translateXtoX(getX(index));
      final margin = style.select.margin;
      final panelX = selectedX < mWidth / 2 ? mWidth - infoDialogWidth - margin.left : margin.left;
      occupied = [Rect.fromLTRB(panelX, margin.top, panelX + infoDialogWidth, mMainRect.bottom)];
      final price = getItem(index).close;
      final width = selectedText.width + 18;
      final height = selectedText.height + 10;
      callout = Rect.fromLTWH(selectedX < mWidth / 2 ? 0 : mWidth - width,
          getMainY(price) - height / 2, width, height);
      occupied.add(callout);
    }
    final labels = <({double y, TextPainter text, ChartPriceLevel level, String value})>[];
    var remaining = mMainRect.height;
    const gap = 2.0;
    for (final level in priceLevels) {
      final price = level.price;
      final y = _levelY(price);
      if (y == null) continue;

      // Give earlier labels priority when the panel is too short for all of them.
      if (remaining <= 0) break;
      final prefix = level.label.isEmpty ? '' : '${level.label} ';
      final value = format(price);
      final text = _markerText('$prefix$value', level.textColor);
      if (text.height + 4 > remaining) {
        if (!separateSelection) text.dispose();
        continue;
      }
      labels.add((y: y, text: text, level: level, value: value));
      remaining -= text.height + 4 + gap;
    }

    // The current price takes precedence over custom level labels.
    final current = _drawCurrentPrice(canvas, selectedX, callout);
    if (current != null) occupied?.add(current);

    // Reserve room below for all remaining labels, never moving the lines.
    labels.sort((a, b) => a.y.compareTo(b.y));
    var top = mMainRect.top;
    var latest = top + remaining + gap;
    for (final label in labels) {
      var text = label.text;
      final height = text.height + 4;
      final y = (label.y - height / 2).clamp(top, latest);
      final area = _levelLabelArea(selectedX, Rect.fromLTWH(0, y, mWidth, height), callout, current);
      // Never show a truncated price. Drop the name first, then the label.
      if (text.width + 8 > area.width && label.level.label.isNotEmpty) {
        if (!separateSelection) text.dispose();
        text = _markerText(label.value, label.level.textColor);
      }
      if (text.width + 8 <= area.width) {
        final x = style.main.yAxisAlignment == VerticalTextAlignment.right ? area.left : area.right - text.width - 8;
        final rect = Rect.fromLTWH(x, y, text.width + 8, height);
        occupied?.add(rect);
        canvas.drawRect(rect, Paint()..color = label.level.line.color);
        text.paint(canvas, Offset(x + 4, y + 2));
      }
      if (!separateSelection) text.dispose();
      top = y + height + gap;
      latest += height + gap;
    }
    if (occupied != null) _drawExtrema(canvas, occupied);
  }

  // Horizontal overlays use logical screen pixels, independent of candle zoom.
  void _drawHorizontal(Canvas canvas, double y, Paint paint, double length, double span) {
    if (length <= 0 || span <= 0) {
      canvas.drawLine(Offset(0, y), Offset(mWidth, y), paint);
      return;
    }
    for (double x = 0; x < mWidth; x += length + span) {
      canvas.drawLine(Offset(x, y), Offset(min(x + length, mWidth), y), paint);
    }
  }

  @override
  void drawCrossLine(Canvas canvas, Size size) {
    final index = calculateSelectedX(selectX);
    final point = getItem(index);
    final x = translateXtoX(getX(index));
    final y = getMainY(point.close);

    // Draw y line.
    final yStyle = style.select.y;
    final paintY = Paint()
      ..color = yStyle.color
      ..strokeWidth = yStyle.width
      ..isAntiAlias = true;


    if (yStyle.length <= 0 || yStyle.span <= 0) {
      canvas.drawLine(Offset(x, style.main.padding.top), Offset(x, size.height - style.main.padding.bottom), paintY);
    } else {
      double startY = style.main.padding.top;
      final maxY = size.height - style.main.padding.bottom;
      final spaceY = yStyle.length + yStyle.span;
      while (startY < maxY) {
        canvas.drawLine(Offset(x, startY), Offset(x, startY + yStyle.length), paintY);
        startY  += spaceY;
      }
    }

    // Draw x line.
    final xStyle = style.select.x;
    final paintX = Paint()
      ..color = xStyle.color
      ..strokeWidth = xStyle.width
      ..isAntiAlias = true;

    _drawHorizontal(canvas, y, paintX, xStyle.length, xStyle.span);

    // Draw dot.
    final paintD = Paint()
      ..color = style.select.dot.color
      ..strokeWidth = style.select.dot.diameter
      .. isAntiAlias = true;

    canvas.drawOval(Rect.fromCenter(center: Offset(x, y), height: style.select.dot.diameter, width: style.select.dot.diameter), paintD);
  }

  TextPainter getTextPainter(text, color) {
    if (color == null) color = style.colors.defaultText;

    final tp = TextPainter(
      text: TextSpan(text: "$text", style: getTextStyle(color)),
      textDirection: TextDirection.ltr
    );
    tp.layout();
    return tp;
  }

  String format(double value) => (priceFormat ?? dataFormat)?.call(value) ?? value.toString();

  /// k_chart's front padding, also used when there are no candles to measure.
  static const double defaultFrontPadding = 100;

  @override
  void initFrontPadding() {
    if (autoFrontPadding) xFrontPadding = measureFrontPadding();
  }

  /// Rounds [measureFrontPadding] takes at most to settle the padding.
  static const int _paddingRounds = 8;

  /// Empty room right of the newest candle, in chart pixels, so the price labels
  /// painted over it do not cover it when the chart is scrolled to the newest
  /// candle: the widest label the main chart paints there, plus [gap], divided
  /// by [scaleX] so it stays that wide on screen at every zoom. Needs
  /// [mMainRect]. [defaultFrontPadding] when there are no candles.
  ///
  /// It measures the now-price label for the newest close, unless
  /// [showNowPrice] is off, and the axis labels the main chart paints for the
  /// candles in view, unless [hideGrid] hides them. Which candles are in view
  /// depends on the padding, so it widens the padding until it holds the axis
  /// labels of the view it leaves. It depends on the data, size and zoom, not on
  /// the scroll position; scrolled back, the newest candle moves under the
  /// labels whatever the padding.
  double measureFrontPadding({double gap = 8}) {
    final candles = data;
    if (candles == null || candles.isEmpty) return defaultFrontPadding;

    final sizes = <String, Size>{};
    Size sizeOf(String label) => sizes.putIfAbsent(label, () {
      final tp = getTextPainter(label, null);
      final size = tp.size;
      tp.dispose();
      return size;
    });

    final nowPrice = showNowPrice ? sizeOf(format(candles.last.close)).width : 0.0;
    var padding = (nowPrice + gap) / scaleX;
    if (hideGrid) return padding;

    for (var round = 0; round < _paddingRounds; round++) {
      var widest = nowPrice;
      for (final label in _axisLabelsAtNewest(candles, padding, sizeOf)) {
        if (sizeOf(label).width > widest) widest = sizeOf(label).width;
      }
      final needed = (widest + gap) / scaleX;
      if (needed <= padding) break;
      padding = needed;
    }
    return padding;
  }

  /// The main chart's axis labels when scrolled to the newest candle with
  /// [padding] right of it, worked out as [calculateValue] and
  /// [initChartRenderer] do for that view.
  List<String> _axisLabelsAtNewest(List<KLineEntity> candles, double padding, Size Function(String label) sizeOf) {
    final left = -getMinTranslateX(frontPadding: padding);
    final start = indexOfTranslateX(left);
    final stop = indexOfTranslateX(left + mWidth / scaleX);
    // calculateValue starts from these.
    var high = double.minPositive;
    var low = double.maxFinite;
    for (var i = start; i <= stop; i++) {
      high = max(high, mainMaxPrice(candles[i]));
      low = min(low, mainMinPrice(candles[i]));
    }
    final renderer = _createMainRenderer(high, low);
    final rows = _fitMainGridRows(sizeOf(format(high)).height);
    return [for (final value in renderer.axisValues(rows)) renderer.format(value)];
  }

  String getDate(int? date) => dateFormat(DateTime.fromMillisecondsSinceEpoch(date ?? DateTime.now().millisecondsSinceEpoch), mFormats);

  double getMainY(double y) => mMainRenderer.getY(y);

  /// 点是否在SecondaryRect中
  bool isInSecondaryRect(Offset point) => mSecondaryRect?.contains(point) ?? false;

  /// 点是否在MainRect中
  bool isInMainRect(Offset point) => mMainRect.contains(point);
}
