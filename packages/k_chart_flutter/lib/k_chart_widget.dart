import 'package:flutter/material.dart';

import 'package:k_chart_flutter/chart_translations.dart';
import 'package:k_chart_flutter/extension/map_ext.dart';
import 'package:k_chart_flutter/k_chart_flutter.dart';

class TimeFormat {
  static const List<String> YEAR_MONTH_DAY = [yyyy, '-', mm, '-', dd];
  static const List<String> YEAR_MONTH_DAY_WITH_HOUR = [yyyy, '-', mm, '-', dd, ' ', HH, ':', nn];
}

class KChartWidget extends StatefulWidget {
  final List<KLineEntity>? data;
  final MainState mainState;
  final bool volHidden;
  final SecondaryState secondaryState;
  final bool isLine;
  final bool isTapShowInfoDialog; //是否开启单击显示详情数据
  final bool hideGrid;
  final bool showNowPrice;
  final bool showInfoDialog;
  final Map<String, ChartTranslations> translations;
  final List<String> timeFormat;

  /// 当屏幕滚动到尽头会调用，真为拉到屏幕右侧尽头，假为拉到屏幕左侧尽头
  final Function(bool)? onLoadMore;

  final List<int> maDayList;
  final int flingTime;
  final double flingRatio;
  final Curve flingCurve;
  final Function(bool)? isOnDrag;
  final ChartStyle style;
  final bool isTrendLine;

  /// Empty room right of the newest candle, in unscaled chart pixels. Keeps the
  /// price axis, which is painted over the chart, off the latest candles.
  /// Defaults to 100. Pass null to measure it on every paint: the widest price
  /// label the main chart paints when scrolled to the newest candle, plus 8px
  /// on screen, at every zoom; see [ChartPainter.measureFrontPadding].
  final double? xFrontPadding;
  final String Function(double value)? dataFormat;

  /// Formats OHLC, price changes, price markers and levels independently of
  /// axis ticks. Falls back to [dataFormat], then the value's own precision.
  final String Function(double value)? priceFormat;

  /// Optional overlays. These do not change the visible price range.
  final List<ChartPriceLevel> priceLevels;

  KChartWidget({
    required this.data,
    required this.style,
    required this.isTrendLine,
    this.xFrontPadding = 100,
    this.mainState = MainState.MA,
    this.secondaryState = SecondaryState.MACD,
    this.volHidden = false,
    this.isLine = false,
    this.isTapShowInfoDialog = false,
    this.hideGrid = false,
    this.showNowPrice = true,
    this.showInfoDialog = true,
    this.translations = kChartTranslations,
    this.timeFormat = TimeFormat.YEAR_MONTH_DAY,
    this.onLoadMore,
    this.maDayList = const [5, 10, 20],
    this.flingTime = 600,
    this.flingRatio = 0.5,
    this.flingCurve = Curves.decelerate,
    this.isOnDrag,
    this.dataFormat,
    this.priceFormat,
    this.priceLevels = const []
  }) {
    DEFAULT_FONT_FAMILY = style.fontFamily;
  }

  @override
  _KChartWidgetState createState() => _KChartWidgetState();
}

class _KChartWidgetState extends State<KChartWidget> with TickerProviderStateMixin {
  double mScaleX = 1.0;
  double mScrollX = 0.0;
  double mSelectX = 0.0;
  // Snapshot values, not the list: callers may prepend and append in place.
  ({int time, int index, double x, double? pointer})? _anchor;
  double mHeight = 0, mWidth = 0;
  AnimationController? _controller;
  Animation<double>? aniX;

  //For TrendLine
  List<TrendLine> lines = [];
  double? changeInXPosition;
  double? changeInYPosition;
  double mSelectY = 0.0;
  bool waitingForOtherPairOfCords = false;
  bool enableCordRecord = false;

  double getMinScrollX() => mScaleX;

  /// The painter from the last build, including its measured front padding.
  ChartPainter? _lastPainter;

  /// The front padding the chart was last painted with.
  double get _frontPadding => _lastPainter?.xFrontPadding ?? ChartPainter.defaultFrontPadding;

  double _lastScale = 1.0;
  bool isLongPress = false;
  bool isOnTap = false;

  ChartStyle get _style => widget.style;

  @override
  void dispose() {
    _lastPainter?.clearMarkerLayouts();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.data?.isEmpty ?? true) {
      _anchor = null;
      isLongPress = isOnTap = false;
      _lastScale = 1;
      mScrollX = mSelectX = 0.0;
      mScaleX = 1.0;
    }

    _lastPainter?.clearMarkerLayouts();
    final _painter = _lastPainter = ChartPainter(
      style: _style,
      lines: lines, //For TrendLine
      xFrontPadding: widget.xFrontPadding,
      isTrendLine: widget.isTrendLine, //For TrendLine
      selectY: mSelectY, //For TrendLine
      data: widget.data,
      scaleX: mScaleX,
      scrollX: mScrollX,
      selectX: mSelectX,
      isLongPass: isLongPress,
      isOnTap: isOnTap,
      isTapShowInfoDialog: widget.isTapShowInfoDialog,
      mainState: widget.mainState,
      volHidden: widget.volHidden,
      secondaryState: widget.secondaryState,
      isLine: widget.isLine,
      hideGrid: widget.hideGrid,
      showNowPrice: widget.showNowPrice,
      showInfoDialog: widget.showInfoDialog && !widget.isLine,
      maDayList: widget.maDayList,
      dataFormat: widget.dataFormat,
      priceFormat: widget.priceFormat,
      priceLevels: widget.priceLevels
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        mHeight = constraints.maxHeight;
        mWidth = constraints.maxWidth;
        var selected = _layout(_painter, constraints.biggest);
        final chart = CustomPaint(size: Size.infinite, painter: _painter);
        final background = _painter.separateSelection ? RepaintBoundary(child: chart) : chart;

        // Field names, styles and translations stay fixed during pointer moves.
        final fieldNames = <int, Widget>{};
        return StatefulBuilder(builder: (_, updateSelection) => GestureDetector(
          onTapUp: (details) {
            _stopAnimation();
            if (isLongPress || (isOnTap && widget.isTapShowInfoDialog)) {
              isOnTap = false;
              isLongPress = false;
              notifyChanged();
              return;
            }

            if (!widget.isTrendLine && _painter.isInMainRect(details.localPosition)) {
              isOnTap = true;
              if (widget.isTapShowInfoDialog) {
                mSelectX = details.localPosition.dx;
                notifyChanged();
              }
            }
            if (widget.isTrendLine && !isLongPress && enableCordRecord) {
              enableCordRecord = false;
              Offset p1 = Offset(trendLineX, mSelectY);
              if (!waitingForOtherPairOfCords) lines.add(TrendLine(p1, Offset(-1, -1), trendLineMax!, trendLineScale!));

              if (waitingForOtherPairOfCords) {
                lines.removeLast();
                lines.add(TrendLine(lines.last.p1, p1, trendLineMax!, trendLineScale!));
                waitingForOtherPairOfCords = false;
              } else {
                waitingForOtherPairOfCords = true;
              }
              notifyChanged();
            }
          },
          onScaleStart: (details) {
            _stopAnimation(needNotify: false);
            if (isOnTap && widget.isTapShowInfoDialog) {
              mScrollX = _painter.scrollX;
              isOnTap = false;
              notifyChanged();
            }
          },
          onScaleUpdate: (details) {
            if (isLongPress) return;
            _anchor = null;
            mScaleX = (_lastScale * details.scale).clamp(0.5, 2.2);
            mScrollX = (details.focalPointDelta.dx / mScaleX + mScrollX).clamp(0.0, _maxScrollX + _frontPadding).toDouble();
            notifyChanged();
          },
          onScaleEnd: (details) {
            _lastScale = mScaleX;
            var velocity = details.velocity.pixelsPerSecond.dx;
            _onFling(velocity);
          },
          onLongPressStart: _onLongPressStart,
          onLongPressMoveUpdate: (details) {
            if (!widget.isTrendLine) {
              final x = details.localPosition.dx;
              if (!_painter.separateSelection) {
                mSelectX = x;
                notifyChanged();
                return;
              }
              final index = _painter.calculateSelectedX(x);
              if (index == selected) return;
              updateSelection(() {
                selected = index;
                mSelectX = _painter.selectX = x;
                _rememberAnchor(_painter, index, x);
              });
            }
            if (widget.isTrendLine) {
              mSelectX = mSelectX + (details.localPosition.dx - changeInXPosition!);
              changeInXPosition = details.localPosition.dx;
              mSelectY = mSelectY + (details.globalPosition.dy - changeInYPosition!);
              changeInYPosition = details.globalPosition.dy;
              notifyChanged();
            }
          },
          onLongPressEnd: (details) {
            // A data refresh may already have dismissed this inspection.
            if (!isLongPress) return;
            if (widget.isTapShowInfoDialog && !widget.isTrendLine) {
              isLongPress = false;
              isOnTap = true;
              notifyChanged();
              return;
            }

            isLongPress = false;
            enableCordRecord = true;
            notifyChanged();
          },
          child: Stack(
            children: [
              background,
              if (_painter.separateSelection)
                CustomPaint(size: Size.infinite, painter: _SelectionPainter(_painter)),
              if (_painter.showInfoDialog && selected != null)
                _buildInfoDialog(_painter, selected!, fieldNames)
            ]
          )
        ));
      }
    );
  }

  void notifyChanged() => setState(() {});

  double get _maxScrollX => _lastPainter?.getMinTranslateX().abs() ?? 0;

  int? _findTime(List<KLineEntity> data, int time, int previous) {
    if (previous < data.length && data[previous].time == time) return previous;
    var lo = 0, hi = data.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      final value = data[mid].time;
      if (value == null) return null;
      if (value == time) return mid;
      if (value < time) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  int? _layout(ChartPainter painter, Size size) {
    painter.prepareLayout(size);
    final data = widget.data;
    if (data == null || data.isEmpty) return null;

    final inspecting = isLongPress || (isOnTap && widget.isTapShowInfoDialog);
    final following = mScrollX == 0;
    final anchor = _anchor;
    if (anchor != null && (inspecting || !following)) {
      final index = _findTime(data, anchor.time, anchor.index);
      if (index != null) {
        // Keep this candle at the same screen pixel even if the newest label
        // changed width. A live inspection only borrows this offset until up.
        painter.scrollX = anchor.x / mScaleX - painter.getX(index) - painter.getMinTranslateX();
        // A pointer in empty space can acquire a new neighbor on append.
        if (inspecting && anchor.pointer == mSelectX) painter.selectX = anchor.x;
        if (!following) mScrollX = painter.scrollX;
      } else {
        painter.scrollX = mScrollX = 0;
        painter.isOnTap = isOnTap = false;
        painter.isLongPress = isLongPress = false;
        _anchor = null;
        return null;
      }
    }
    if (isLongPress && !widget.isTrendLine) {
      painter.prepareSelectionOverlay();
    } else {
      painter.updateViewport();
    }
    final selected = inspecting ? painter.calculateSelectedX(painter.selectX) : null;
    if (inspecting || !following) {
      _rememberAnchor(painter, selected ?? painter.mStartIndex, inspecting ? mSelectX : null);
    } else {
      _anchor = null;
    }
    return selected;
  }

  void _rememberAnchor(ChartPainter painter, int index, double? pointer) {
    final time = painter.getItem(index).time;
    _anchor = time == null ? null :
        (time: time, index: index, x: painter.translateXtoX(painter.getX(index)), pointer: pointer);
  }

  Widget _buildInfoDialog(ChartPainter painter, int index, Map<int, Widget> fieldNames) {
    final entity = painter.getItem(index);
    final isLeft = painter.translateXtoX(painter.getX(index)) >= mWidth / 2;
    final upDown = entity.change ?? entity.close - entity.open;
    final upDownPercent = entity.ratio ?? (upDown / entity.open) * 100;
    // Avoid exposing subtraction noise when no explicit formatter is set.
    final change = widget.priceFormat != null || widget.dataFormat != null || entity.change != null
        ? painter.format(upDown)
        : upDown.toStringAsFixed(NumberUtil.getMaxDecimalLength(
            entity.open, entity.high, entity.low, entity.close).clamp(0, 20));
    final entityAmount = entity.amount;

    final infos = [
      getDate(entity.time),
      painter.format(entity.open),
      painter.format(entity.high),
      painter.format(entity.low),
      painter.format(entity.close),
      '${upDown > 0 ? '+' : ''}$change',
      '${upDownPercent > 0 ? '+' : ''}${upDownPercent.toStringAsFixed(2)}%',
      if (entityAmount != null) entityAmount.toInt().toString()
    ];
    final edge = _style.select.margin.left;
    final width = painter.infoDialogWidth;
    final translations = widget.translations.of(context);

    return Container(
      margin:  EdgeInsets.only(left: isLeft ? edge : mWidth - width - edge, top: _style.select.margin.top),
      padding: _style.select.padding,
      width: width,
      decoration: BoxDecoration(
        color: _style.select.colors.fill,
        border: Border.all(color: _style.select.colors.border, width: 0.5),
        borderRadius: _style.select.radius
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < infos.length; i++)
                _buildItem(infos[i], fieldNames.putIfAbsent(i, () => _fieldName(translations.byIndex(i))))
            ]
          )
        )
      )
    );
  }

  Widget _fieldName(String name) => Flexible(child: FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(name, style: TextStyle(color: _style.select.colors.text, fontSize: _style.select.fontSize, fontFamily: _style.fontFamily))
  ));

  Widget _buildItem(String info, Widget name) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        name,
        Flexible(flex: 2, child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(info, style: TextStyle(color: _getItemColor(info), fontSize: _style.select.fontSize, fontFamily: _style.fontFamily))
        ))
      ]
    );
  }

  Color _getItemColor(String info) {
    if (info.startsWith('+')) return _style.select.colors.upText;
    if (info.startsWith('-')) return _style.select.colors.downText;
    return _style.select.colors.text;
  }

  String getDate(int? date) => dateFormat(DateTime.fromMillisecondsSinceEpoch(date ?? DateTime.now().millisecondsSinceEpoch), widget.timeFormat);

  void _onFling(double x) {
    _controller?.dispose();
    var previous = mScrollX;
    _controller = AnimationController(duration: Duration(milliseconds: 1000), vsync: this);
    aniX = null;
    aniX = Tween<double>(begin: mScrollX, end: x * widget.flingRatio + mScrollX).animate(CurvedAnimation(parent: _controller!.view, curve: widget.flingCurve));
    aniX!.addListener(() {
      _anchor = null;
      mScrollX += aniX!.value - previous;
      previous = aniX!.value;

      if (mScrollX <= 0) {
        mScrollX = 0;
        _onLoadMore(true);
        _stopAnimation();
      } else if (mScrollX >= _maxScrollX - _frontPadding) {
        _onLoadMore(false);
        if (mScrollX >= _maxScrollX + _frontPadding) {
          mScrollX = _maxScrollX;
           _stopAnimation();
        }
      }

      notifyChanged();
    });

    _controller!.forward();
  }

  void _onLoadMore(bool status) {
    if (widget.onLoadMore == null) return;
    widget.onLoadMore!(status);
  }

  void _stopAnimation({bool needNotify = true}) {
    if (_controller != null && _controller!.isAnimating) {
      _controller!.stop();
      if (needNotify) notifyChanged();
    }
  }

  void _onLongPressStart(LongPressStartDetails details) {
    isOnTap = false;
    _stopAnimation(needNotify: false);
    isLongPress = true;
    if (!widget.isTrendLine) {
      mSelectX = details.localPosition.dx;
      notifyChanged();
    }
    //For TrendLine
    if (widget.isTrendLine && changeInXPosition == null) {
      mSelectX = changeInXPosition = details.localPosition.dx;
      mSelectY = changeInYPosition = details.globalPosition.dy;
      notifyChanged();
    }
    //For TrendLine
    if (widget.isTrendLine && changeInXPosition != null) {
      changeInXPosition = details.localPosition.dx;
      changeInYPosition = details.globalPosition.dy;
      notifyChanged();
    }
  }
}

class _SelectionPainter extends CustomPainter {
  final ChartPainter chart;
  _SelectionPainter(this.chart);

  @override
  void paint(Canvas canvas, Size size) => chart.paintSelection(canvas, size);

  @override
  bool shouldRepaint(_SelectionPainter oldDelegate) => true;
}

enum MainState {
  MA,
  BOLL,
  NONE
}

enum SecondaryState {
  MACD,
  KDJ,
  RSI,
  WR,
  CCI,
  NONE
}
