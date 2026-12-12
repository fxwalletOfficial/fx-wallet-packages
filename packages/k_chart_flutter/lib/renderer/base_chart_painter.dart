import 'dart:math';

import 'package:flutter/material.dart' show Color, TextStyle, Rect, Canvas, Size, CustomPainter;
import 'package:k_chart_flutter/utils/date_format_util.dart';

import '../chart_style.dart' show ChartStyle;
import '../entity/k_line_entity.dart';
import '../k_chart_widget.dart';

export 'package:flutter/material.dart' show Color, required, TextStyle, Rect, Canvas, Size, CustomPainter;

abstract class BaseChartPainter extends CustomPainter {
  static double maxScrollX = 0.0;
  List<KLineEntity>? data;
  MainState mainState;

  SecondaryState secondaryState;

  bool volHidden;
  bool isTapShowInfoDialog;
  double scaleX = 1.0, scrollX = 0.0, selectX;
  bool isLongPress = false;
  bool isOnTap;
  bool isLine;

  //3块区域大小与位置
  late Rect mMainRect;
  Rect? mVolRect, mSecondaryRect;
  late double mDisplayHeight;
  late double mWidth;
  int mGridRows = 4;
  int mGridColumns = 4;
  int mStartIndex = 0;
  int mStopIndex = 0;
  double mMainMaxValue = double.minPositive;
  double mMainMinValue = double.maxFinite;
  double mVolMaxValue = double.minPositive;
  double mVolMinValue = double.maxFinite;
  double mSecondaryMaxValue = double.minPositive;
  double mSecondaryMinValue = double.maxFinite;
  double mTranslateX = double.minPositive;
  int mMainMaxIndex = 0;
  int mMainMinIndex = 0;
  double mMainHighMaxValue = double.minPositive;
  double mMainLowMinValue = double.maxFinite;
  int mItemCount = 0;
  double mDataLen = 0.0; //数据占屏幕总长度
  final ChartStyle style;
  late double mPointWidth;
  List<String> mFormats = [yyyy, '-', mm, '-', dd, ' ', HH, ':', nn]; //格式化时间
  double xFrontPadding;

  BaseChartPainter({
    required this.style,
    this.data,
    required this.scaleX,
    required this.scrollX,
    required this.isLongPress,
    required this.selectX,
    required this.xFrontPadding,
    this.isOnTap = false,
    this.mainState = MainState.MA,
    this.volHidden = false,
    this.isTapShowInfoDialog = false,
    this.secondaryState = SecondaryState.MACD,
    this.isLine = false
  }) {
    mItemCount = data?.length ?? 0;
    mPointWidth = style.pointWidth;
    mGridRows = style.gridRows;
    mGridColumns = style.gridColumns;
    mDataLen = mItemCount * mPointWidth;
    initFormats();
  }

  void initFormats() {
    if (style.dateTimeFormat != null) {
      mFormats = style.dateTimeFormat!;
      return;
    }

    if (mItemCount < 2) {
      mFormats = [yyyy, '-', mm, '-', dd, ' ', HH, ':', nn];
      return;
    }

    int firstTime = data!.first.time ?? 0;
    int secondTime = data![1].time ?? 0;
    int time = secondTime - firstTime;
    time ~/= 1000;
    //月线
    if (time >= 24 * 60 * 60 * 28) mFormats = [yy, '-', mm];
    //日线等
    else if (time >= 24 * 60 * 60) mFormats = [yy, '-', mm, '-', dd];
    //小时线等
    else mFormats = [mm, '-', dd, ' ', HH, ':', nn];
  }

  Size? _preparedSize;
  bool _separateSelection = false;
  bool get separateSelection => _separateSelection;

  /// Prepare both layers before either can paint. A new data or layout pass
  /// invalidates the shared geometry, even for an in-place candle update.
  void prepareSelectionOverlay() {
    calculateValue();
    initChartRenderer();
    _separateSelection = true;
  }

  /// Measure once during layout so a widget overlay can use the same geometry
  /// as the next paint. Standalone painters still measure on every paint.
  void prepareLayout(Size size) {
    mDisplayHeight = size.height - style.main.padding.top - style.main.padding.bottom;
    mWidth = size.width;
    initRect(size);
    initFrontPadding();
    _preparedSize = size;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Rect.fromLTRB(0, 0, size.width, size.height));
    final prepared = _preparedSize == size && separateSelection;
    if (_preparedSize != size) prepareLayout(size);
    _preparedSize = null;
    if (!prepared) {
      calculateValue();
      initChartRenderer();
    }

    canvas.save();
    canvas.scale(1, 1);
    drawBg(canvas, size);
    drawGrid(canvas);
    if (data != null && data!.isNotEmpty) {
      drawChart(canvas, size);
      drawVerticalText(canvas);
      drawDate(canvas, size);

      if (!separateSelection) drawText(canvas, data!.last, 5);
      drawMaxAndMin(canvas);
      drawNowPrice(canvas);

      if (!separateSelection && (isLongPress || (isTapShowInfoDialog && isOnTap))) drawCrossLineText(canvas, size);
    }
    canvas.restore();
  }

  void initChartRenderer();

  /// Sets [xFrontPadding] once the chart areas are laid out, before the visible
  /// candles are worked out. Keeps it as passed by default.
  void initFrontPadding() {}

  //画背景
  void drawBg(Canvas canvas, Size size);

  //画网格
  void drawGrid(canvas);

  //画图表
  void drawChart(Canvas canvas, Size size);

  //画右边值
  void drawVerticalText(canvas);

  //画时间
  void drawDate(Canvas canvas, Size size);

  //画值
  void drawText(Canvas canvas, KLineEntity data, double x);

  //画最大最小值
  void drawMaxAndMin(Canvas canvas);

  //画当前价格
  void drawNowPrice(Canvas canvas);

  //画交叉线
  void drawCrossLine(Canvas canvas, Size size);

  //交叉线值
  void drawCrossLineText(Canvas canvas, Size size);

  void initRect(Size size) {
    final volHeight = !volHidden ? mDisplayHeight * 0.2 : 0;
    final secondaryHeight = secondaryState != SecondaryState.NONE ? mDisplayHeight * 0.2 : 0;

    double mainHeight = mDisplayHeight;
    mainHeight -= volHeight;
    mainHeight -= secondaryHeight;

    mMainRect = Rect.fromLTRB(0, style.main.padding.top, mWidth, style.main.padding.top + mainHeight);
    if (volHidden != true) mVolRect = Rect.fromLTRB(0, mMainRect.bottom + style.secondary.padding.top, mWidth, mMainRect.bottom + volHeight);

    //secondaryState == SecondaryState.NONE隐藏副视图
    if (secondaryState != SecondaryState.NONE) {
      mSecondaryRect = Rect.fromLTRB(
        0,
        mMainRect.bottom + volHeight + style.secondary.padding.top,
        mWidth,
        mMainRect.bottom + volHeight + secondaryHeight
      );
    }
  }

  calculateValue() {
    if (data == null) return;
    if (data!.isEmpty) return;
    // A painter can paint again at a new size; start the ranges from this view.
    mMainMaxValue = double.minPositive;
    mMainMinValue = double.maxFinite;
    mVolMaxValue = double.minPositive;
    mVolMinValue = double.maxFinite;
    mSecondaryMaxValue = double.minPositive;
    mSecondaryMinValue = double.maxFinite;
    mMainHighMaxValue = double.minPositive;
    mMainLowMinValue = double.maxFinite;
    mMainMaxIndex = 0;
    mMainMinIndex = 0;
    maxScrollX = getMinTranslateX().abs();
    updateViewport();
    for (int i = mStartIndex; i <= mStopIndex; i++) {
      var item = data![i];
      getMainMaxMinValue(item, i);
      getVolMaxMinValue(item);
      getSecondaryMaxMinValue(item);
    }
  }

  /// Resolve the visible indices after measuring the padding and scroll offset.
  void updateViewport() {
    setTranslateXFromScrollX(scrollX);
    mStartIndex = indexOfTranslateX(xToTranslateX(0));
    mStopIndex = indexOfTranslateX(xToTranslateX(mWidth));
  }

  void getMainMaxMinValue(KLineEntity item, int i) {
    mMainMaxValue = max(mMainMaxValue, mainMaxPrice(item));
    mMainMinValue = min(mMainMinValue, mainMinPrice(item));

    if (mMainHighMaxValue < item.high) {
      mMainHighMaxValue = item.high;
      mMainMaxIndex = i;
    }
    if (mMainLowMinValue > item.low) {
      mMainLowMinValue = item.low;
      mMainMinIndex = i;
    }
  }

  /// The highest price [item] puts in the main chart's range: its high, or a
  /// moving average or upper Bollinger band above it, or its close in line mode.
  double mainMaxPrice(KLineEntity item) {
    double price;
    if (mainState == MainState.MA) {
      price = max(item.high, _findMaxMA(item.maValueList ?? [0]));
    } else if (mainState == MainState.BOLL) {
      price = max(item.up ?? 0, item.high);
    } else {
      price = item.high;
    }
    return isLine == true ? max(price, item.close) : price;
  }

  /// The lowest price [item] puts in the main chart's range. See [mainMaxPrice].
  double mainMinPrice(KLineEntity item) {
    double price;
    if (mainState == MainState.MA) {
      price = min(item.low, _findMinMA(item.maValueList ?? [0]));
    } else if (mainState == MainState.BOLL) {
      price = min(item.dn ?? 0, item.low);
    } else {
      price = item.low;
    }
    return isLine == true ? min(price, item.close) : price;
  }

  double _findMaxMA(List<double> a) {
    double result = double.minPositive;
    for (double i in a) {
      result = max(result, i);
    }
    return result;
  }

  double _findMinMA(List<double> a) {
    double result = double.maxFinite;
    for (double i in a) {
      result = min(result, i == 0 ? double.maxFinite : i);
    }
    return result;
  }

  void getVolMaxMinValue(KLineEntity item) {
    mVolMaxValue = max(mVolMaxValue,
        max(item.vol, max(item.MA5Volume ?? 0, item.MA10Volume ?? 0)));
    mVolMinValue = min(mVolMinValue,
        min(item.vol, min(item.MA5Volume ?? 0, item.MA10Volume ?? 0)));
  }

  void getSecondaryMaxMinValue(KLineEntity item) {
    if (secondaryState == SecondaryState.MACD) {
      if (item.macd != null) {
        mSecondaryMaxValue =
            max(mSecondaryMaxValue, max(item.macd!, max(item.dif!, item.dea!)));
        mSecondaryMinValue =
            min(mSecondaryMinValue, min(item.macd!, min(item.dif!, item.dea!)));
      }
    } else if (secondaryState == SecondaryState.KDJ) {
      if (item.d != null) {
        mSecondaryMaxValue =
            max(mSecondaryMaxValue, max(item.k!, max(item.d!, item.j!)));
        mSecondaryMinValue =
            min(mSecondaryMinValue, min(item.k!, min(item.d!, item.j!)));
      }
    } else if (secondaryState == SecondaryState.RSI) {
      if (item.rsi != null) {
        mSecondaryMaxValue = max(mSecondaryMaxValue, item.rsi!);
        mSecondaryMinValue = min(mSecondaryMinValue, item.rsi!);
      }
    } else if (secondaryState == SecondaryState.WR) {
      mSecondaryMaxValue = 0;
      mSecondaryMinValue = -100;
    } else if (secondaryState == SecondaryState.CCI) {
      if (item.cci != null) {
        mSecondaryMaxValue = max(mSecondaryMaxValue, item.cci!);
        mSecondaryMinValue = min(mSecondaryMinValue, item.cci!);
      }
    } else {
      mSecondaryMaxValue = 0;
      mSecondaryMinValue = 0;
    }
  }

  double xToTranslateX(double x) => -mTranslateX + x / scaleX;

  int indexOfTranslateX(double translateX) =>
      _indexOfTranslateX(translateX, 0, mItemCount - 1);

  ///二分查找当前值的index
  int _indexOfTranslateX(double translateX, int start, int end) {
    if (end == start || end == -1) {
      return start;
    }
    if (end - start == 1) {
      double startValue = getX(start);
      double endValue = getX(end);
      return (translateX - startValue).abs() < (translateX - endValue).abs()
          ? start
          : end;
    }
    int mid = start + (end - start) ~/ 2;
    double midValue = getX(mid);
    if (translateX < midValue) {
      return _indexOfTranslateX(translateX, start, mid);
    } else if (translateX > midValue) {
      return _indexOfTranslateX(translateX, mid, end);
    } else {
      return mid;
    }
  }

  ///根据索引索取x坐标
  ///+ mPointWidth / 2防止第一根和最后一根k线显示不���
  ///@param position 索引值
  double getX(int position) => position * mPointWidth + mPointWidth / 2;

  KLineEntity getItem(int position) {
    return data![position];
  }

  ///scrollX 转换为 TranslateX
  void setTranslateXFromScrollX(double scrollX) => mTranslateX = scrollX + getMinTranslateX();

  ///获取平移的最小值
  /// The translation when scrolled to the newest candle, with [frontPadding]
  /// (by default [xFrontPadding]) right of it.
  double getMinTranslateX({double? frontPadding}) {
    var x = -mDataLen + mWidth / scaleX - mPointWidth / 2 -  (frontPadding ?? xFrontPadding);
    return x >= 0 ? 0.0 : x;
  }

  ///计算长按后x的值，转换为index
  int calculateSelectedX(double selectX) {
    int mSelectedIndex = indexOfTranslateX(xToTranslateX(selectX));
    if (mSelectedIndex < mStartIndex) mSelectedIndex = mStartIndex;
    if (mSelectedIndex > mStopIndex) mSelectedIndex = mStopIndex;

    return mSelectedIndex;
  }

  ///translateX转化为view中的x
  double translateXtoX(double translateX) => (translateX + mTranslateX) * scaleX;

  TextStyle getTextStyle(Color color) => TextStyle(fontSize: style.dataFontSize, color: color, fontFamily: style.fontFamily);

  @override
  bool shouldRepaint(BaseChartPainter oldDelegate) => true;
}
