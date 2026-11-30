import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/pages/goals/logic/goal_engine.dart';
import 'package:money_traker/store/money_storage.dart';

enum GoalChartMode { lineChart, histogram }

class GoalDayProgress {
  final DateTime date;
  final double progress;
  final double dailyDelta;

  GoalDayProgress({
    required this.date,
    required this.progress,
    required this.dailyDelta,
  });
}

const double _plotLeft = 46;
const double _plotRight = 10;
const double _plotTop = 20;
const double _plotBottom = 32;

class ZoomableGoalChart extends StatefulWidget {
  final Goal goal;
  final GoalChartMode initialMode;

  const ZoomableGoalChart({
    super.key,
    required this.goal,
    this.initialMode = GoalChartMode.lineChart,
  });

  @override
  State<ZoomableGoalChart> createState() => _ZoomableGoalChartState();
}

class _ZoomableGoalChartState extends State<ZoomableGoalChart>
    with TickerProviderStateMixin {
  late GoalChartMode _mode;
  double _zoomLevel = 1.0;
  double _panOffset = 0.0;

  static const double _minZoom = 1.0;
  static const double _maxZoom = 10.0;

  double _baseZoom = 1.0;
  double _focalX = 0.0;

  AnimationController? _resetController;
  AnimationController? _flingController;

  final MoneyStorage _storage = MoneyStorage();
  bool _loading = true;
  List<GoalDayProgress> _dayProgress = [];
  int _peakIndex = 0;
  int _selectedIndex = 0;

  bool get _spending =>
      widget.goal.direction == GoalDirection.spendingLimit;

  @override
  void initState() {
    super.initState();
    _mode = _spending ? GoalChartMode.histogram : widget.initialMode;
    _loadGoalProgress();
  }

  @override
  void didUpdateWidget(covariant ZoomableGoalChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.goal != widget.goal) {
      _loadGoalProgress();
    }
  }

  Future<void> _loadGoalProgress() async {
    if (!mounted) return;
    setState(() => _loading = true);

    try {
      final series = await GoalEngine(_storage).buildSeries(widget.goal);
      final dayProgress = [
        for (final point in series.days)
          if (point.dailyDelta.abs() > 0.0000001)
            GoalDayProgress(
              date: point.date,
              progress: point.progress,
              dailyDelta: point.dailyDelta,
            ),
      ];

      if (!mounted) return;
      final peak = dayProgress.isEmpty ? 0 : _pickPeak(dayProgress);
      setState(() {
        _dayProgress = dayProgress;
        _peakIndex = peak;
        _selectedIndex = peak;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading goal progress: $e');
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  int _pickPeak(List<GoalDayProgress> days) {
    if (_spending) return _indexWhere(days, (d) => d.dailyDelta, max: true);
    final worst = _indexWhere(days, (d) => d.dailyDelta, max: false);
    if (days[worst].dailyDelta < -0.004) return worst;
    return _indexWhere(days, (d) => d.dailyDelta, max: true);
  }

  int _indexWhere(
    List<GoalDayProgress> days,
    double Function(GoalDayProgress) value, {
    required bool max,
  }) {
    var best = 0;
    for (var i = 1; i < days.length; i++) {
      final better = max
          ? value(days[i]) > value(days[best])
          : value(days[i]) < value(days[best]);
      if (better) best = i;
    }
    return best;
  }

  void _stopFling() {
    _flingController?.stop();
    _flingController?.dispose();
    _flingController = null;
  }

  void _resetZoom() {
    _stopFling();

    _resetController?.dispose();
    _resetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    final zoomAnim = Tween<double>(begin: _zoomLevel, end: 1.0).animate(
      CurvedAnimation(parent: _resetController!, curve: Curves.easeOutCubic),
    );
    final panAnim = Tween<double>(begin: _panOffset, end: 0.0).animate(
      CurvedAnimation(parent: _resetController!, curve: Curves.easeOutCubic),
    );

    _resetController!.addListener(() {
      setState(() {
        _zoomLevel = zoomAnim.value;
        _panOffset = panAnim.value;
      });
    });

    _resetController!.forward(from: 0);
  }

  void _toggleMode() {
    setState(() {
      _mode = _mode == GoalChartMode.lineChart
          ? GoalChartMode.histogram
          : GoalChartMode.lineChart;
    });
  }

  double get _visibleRangeRatio => 1.0 / _zoomLevel;
  double get _maxPanOffset => math.max(0.0, 1.0 - _visibleRangeRatio);

  double? get _dailyAllowance {
    final target = widget.goal.targetAmount;
    if (target <= 0) return null;
    final days = goalCycleDays(widget.goal.currentCycle().range);
    if (days <= 0) return null;
    return target / days;
  }

  @override
  void dispose() {
    _resetController?.dispose();
    _stopFling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 300,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_dayProgress.isEmpty) {
      return SizedBox(
        height: 220,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.trending_up, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(
                'No activity yet',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    final totalDurationMs = math.max(
      1,
      _dayProgress.last.date.difference(_dayProgress.first.date).inMilliseconds,
    );
    final visibleDurationMs = (totalDurationMs * _visibleRangeRatio).toInt();
    final visibleStart = _dayProgress.first.date.add(
      Duration(milliseconds: (totalDurationMs * _panOffset).toInt()),
    );
    final visibleEnd = visibleStart.add(Duration(milliseconds: visibleDurationMs));

    String rangeLabel() {
      if (_zoomLevel <= 1.001) return 'This cycle';
      final days = visibleEnd.difference(visibleStart).inDays.abs();
      if (days <= 1) return '1 day';
      if (days <= 30) return '$days days';
      return '${DateFormat.MMMd().format(visibleStart)} – ${DateFormat.MMMd().format(visibleEnd)}';
    }

    final visibleData = _dayProgress.where((d) {
      return !d.date.isBefore(visibleStart.subtract(const Duration(days: 1))) &&
          !d.date.isAfter(visibleEnd.add(const Duration(days: 1)));
    }).toList();

    final peak = _dayProgress[_peakIndex];
    final selected = _dayProgress[_selectedIndex.clamp(0, _dayProgress.length - 1)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildReadout(selected, peak),
        const SizedBox(height: 10),
        _buildStats(),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _mode == GoalChartMode.histogram
                          ? (_spending ? 'Each day' : 'Daily change')
                          : (_spending ? 'Spending so far' : 'Saved so far'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Text(
                      rangeLabel(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: const Color(0xFF9CA3AF),
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  _mode == GoalChartMode.lineChart
                      ? Icons.bar_chart
                      : Icons.show_chart,
                ),
                onPressed: _toggleMode,
                tooltip: _mode == GoalChartMode.lineChart
                    ? 'Show each day'
                    : 'Show running total',
              ),
              if (_zoomLevel > 1.01)
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: _resetZoom,
                  tooltip: 'Reset zoom',
                ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (ctx, c) {
            final chartWidth = c.maxWidth * math.max(1.0, _zoomLevel);
            const chartHeight = 260.0;
            return GestureDetector(
              onScaleStart: (details) {
                _baseZoom = _zoomLevel;
                _focalX = details.localFocalPoint.dx / c.maxWidth;
              },
              onScaleUpdate: (details) {
                _stopFling();
                final newZoom = (_baseZoom / details.scale).clamp(_minZoom, _maxZoom);
                final focalRatio = _focalX;
                final oldVisibleRatio = 1.0 / _baseZoom;
                final newVisibleRatio = 1.0 / newZoom;
                setState(() {
                  _zoomLevel = newZoom;
                  _panOffset = (focalRatio - focalRatio * (newVisibleRatio / oldVisibleRatio))
                      .clamp(0.0, _maxPanOffset);
                });
              },
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: chartWidth,
                  height: chartHeight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      final hit = _hitTest(
                        details.localPosition,
                        Size(chartWidth, chartHeight),
                        visibleData,
                        visibleStart,
                        visibleEnd,
                      );
                      if (hit == null) return;
                      final index = _dayProgress.indexWhere(
                        (d) => _sameDay(d.date, hit.date),
                      );
                      if (index < 0) return;
                      setState(() => _selectedIndex = index);
                    },
                    child: CustomPaint(
                      painter: _GoalChartPainter(
                        mode: _mode,
                        data: visibleData,
                        goal: widget.goal,
                        visibleStart: visibleStart,
                        visibleEnd: visibleEnd,
                        selectedDate: selected.date,
                        peakDate: peak.date,
                        guideValue: _mode == GoalChartMode.histogram
                            ? _dailyAllowance
                            : widget.goal.targetAmount,
                        spending: _spending,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        _buildLegend(),
      ],
    );
  }

  Widget _buildReadout(GoalDayProgress selected, GoalDayProgress peak) {
    final isPeak = _sameDay(selected.date, peak.date);
    final spentWord = _spending || selected.dailyDelta < 0;
    final title = isPeak
        ? (spentWord ? 'Most spent' : 'Best day')
        : (spentWord ? 'Spent this day' : 'Saved this day');
    final accent = spentWord ? const Color(0xFFB91C1C) : const Color(0xFF14532D);
    final bg = isPeak
        ? (spentWord ? const Color(0xFFFFF7ED) : const Color(0xFFECFDF3))
        : const Color(0xFFF8FAFC);
    final border = isPeak
        ? (spentWord ? const Color(0xFFFDE68A) : const Color(0xFFBBF7D0))
        : const Color(0xFFE5E7EB);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isPeak ? Icons.local_fire_department_outlined : Icons.event_outlined,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF6B7280),
                ),
              ),
              const Spacer(),
              if (!isPeak)
                GestureDetector(
                  onTap: () => setState(() => _selectedIndex = _peakIndex),
                  child: const Text(
                    'Show highest',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            DateFormat('EEEE, MMM d').format(selected.date),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _money(selected.dailyDelta.abs()),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _story(selected, peak, isPeak),
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: Color(0xFF4B5563),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStats() {
    final allowance = _dailyAllowance;
    final total = _dayProgress.fold<double>(0, (sum, day) {
      if (_spending) return sum + day.dailyDelta;
      return sum + day.dailyDelta.abs();
    });
    final average = _dayProgress.isEmpty ? 0.0 : total / _dayProgress.length;
    final overBudget = allowance == null
        ? 0
        : _dayProgress.where((d) => d.dailyDelta > allowance + 0.004).length;

    return Row(
      children: [
        _statTile('Avg. active day', _money(average)),
        const SizedBox(width: 8),
        _statTile(
          _spending ? 'Over budget' : 'Active days',
          _spending ? '$overBudget of ${_dayProgress.length}' : '${_dayProgress.length}',
        ),
        const SizedBox(width: 8),
        _statTile(
          _spending ? 'Daily budget' : 'Daily target',
          allowance == null ? '—' : _money(allowance),
        ),
      ],
    );
  }

  Widget _statTile(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFF9CA3AF),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegend() {
    if (_mode == GoalChartMode.lineChart) {
      return _legendRow(const [
        _Legend('So far', AppConstants.primaryColor),
        _Legend('Goal', Color(0xFFEA580C)),
      ]);
    }
    if (_spending) {
      return _legendRow(const [
        _Legend('Highest', Color(0xFFB91C1C)),
        _Legend('Over budget', Color(0xFFEA580C)),
        _Legend('Within budget', Color(0xFFFCA5A5)),
      ]);
    }
    return _legendRow(const [
      _Legend('Saved', AppConstants.primaryColor),
      _Legend('Spent', Color(0xFFDC2626)),
      _Legend('Daily target', Color(0xFFEA580C)),
    ]);
  }

  Widget _legendRow(List<_Legend> items) {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final item in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: item.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                item.label,
                style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
              ),
            ],
          ),
      ],
    );
  }

  String _story(GoalDayProgress day, GoalDayProgress peak, bool isPeak) {
    final share = _shareOfCycle(day);
    final pct = (share * 100).round();
    final allowance = _dailyAllowance;
    final buffer = StringBuffer();

    if (_spending || day.dailyDelta < 0) {
      buffer.write('$pct% of what you spent this cycle.');
    } else {
      buffer.write('$pct% of what you saved this cycle.');
    }

    if (allowance != null && allowance > 0 && day.dailyDelta > 0) {
      final ratio = day.dailyDelta / allowance;
      final budgetWord = _spending ? 'budget' : 'target';
      if (ratio >= 1.15) {
        buffer.write(
          ' ${ratio.toStringAsFixed(1)}× the daily $budgetWord of ${_money(allowance)}.',
        );
      } else if (ratio <= 0.85) {
        buffer.write(' Under the daily $budgetWord of ${_money(allowance)}.');
      } else {
        buffer.write(' Close to the daily $budgetWord of ${_money(allowance)}.');
      }
    }

    buffer.write(
      ' After this day: ${_money(day.progress)} of ${_money(widget.goal.targetAmount)}.',
    );

    if (!isPeak) {
      final peakDate = DateFormat('EEE, MMM d').format(peak.date);
      buffer.write(' Highest is still $peakDate (${_money(peak.dailyDelta.abs())}).');
    }
    return buffer.toString();
  }

  double _shareOfCycle(GoalDayProgress day) {
    if (_spending || day.dailyDelta >= 0) {
      final base = _dayProgress.fold<double>(0, (sum, item) {
        if (_spending) return sum + item.dailyDelta;
        return sum + (item.dailyDelta > 0 ? item.dailyDelta : 0);
      });
      if (base.abs() < 0.0000001) return 0;
      final part = _spending ? day.dailyDelta : math.max(0, day.dailyDelta);
      return (part / base).clamp(0.0, 1.0);
    }
    final losses = _dayProgress.fold<double>(
      0,
      (sum, item) => sum + (item.dailyDelta < 0 ? -item.dailyDelta : 0),
    );
    if (losses < 0.0000001) return 0;
    return ((-day.dailyDelta) / losses).clamp(0.0, 1.0);
  }

  GoalDayProgress? _hitTest(
    Offset local,
    Size size,
    List<GoalDayProgress> data,
    DateTime visibleStart,
    DateTime visibleEnd,
  ) {
    if (data.isEmpty) return null;
    final chartWidth = size.width - _plotLeft - _plotRight;
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < data.length; i++) {
      final x = _chartX(data[i].date, visibleStart, visibleEnd, chartWidth);
      final dist = (x - local.dx).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = i;
      }
    }
    if (bestDist > 40) return null;
    return data[best];
  }
}

class _Legend {
  final String label;
  final Color color;

  const _Legend(this.label, this.color);
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _money(double value) {
  final formatted = NumberFormat('#,##0.##').format(value.abs());
  if (value < -0.004) return '-$formatted';
  return formatted;
}

String _compact(double value) {
  final abs = value.abs();
  final sign = value < 0 ? '-' : '';
  if (abs >= 1000000) return '$sign${(abs / 1000000).toStringAsFixed(1)}m';
  if (abs >= 1000) {
    final digits = abs % 1000 == 0 ? 0 : 1;
    return '$sign${(abs / 1000).toStringAsFixed(digits)}k';
  }
  if (abs >= 100) return '$sign${abs.toStringAsFixed(0)}';
  return '$sign${abs.toStringAsFixed(abs % 1 == 0 ? 0 : 1)}';
}

double _chartX(
  DateTime date,
  DateTime visibleStart,
  DateTime visibleEnd,
  double chartWidth,
) {
  final spanDays = visibleEnd.difference(visibleStart).inDays.abs();
  if (spanDays <= 0) return _plotLeft + chartWidth / 2;
  final daysFromStart = date.difference(visibleStart).inDays.clamp(0, spanDays).toDouble();
  return _plotLeft + (daysFromStart / spanDays) * chartWidth;
}

class _GoalChartPainter extends CustomPainter {
  final GoalChartMode mode;
  final List<GoalDayProgress> data;
  final Goal goal;
  final DateTime visibleStart;
  final DateTime visibleEnd;
  final DateTime selectedDate;
  final DateTime peakDate;
  final double? guideValue;
  final bool spending;

  _GoalChartPainter({
    required this.mode,
    required this.data,
    required this.goal,
    required this.visibleStart,
    required this.visibleEnd,
    required this.selectedDate,
    required this.peakDate,
    required this.guideValue,
    required this.spending,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final plot = Rect.fromLTRB(
      _plotLeft,
      _plotTop,
      size.width - _plotRight,
      size.height - _plotBottom,
    );
    final scale = _scale(plot);

    _drawGrid(canvas, plot, scale);
    if (guideValue != null && guideValue! > 0) {
      _drawGuide(canvas, plot, scale, guideValue!);
    }

    if (mode == GoalChartMode.histogram) {
      _drawBars(canvas, plot, scale);
    } else {
      _drawLine(canvas, plot, scale);
    }
    _drawXLabels(canvas, plot, size);
  }

  _ChartScale _scale(Rect plot) {
    double minY;
    double maxY;
    if (mode == GoalChartMode.lineChart) {
      minY = 0;
      maxY = 0;
      for (final day in data) {
        minY = math.min(minY, day.progress);
        maxY = math.max(maxY, day.progress);
      }
      if (guideValue != null) maxY = math.max(maxY, guideValue!);
    } else {
      minY = 0;
      maxY = 0;
      for (final day in data) {
        minY = math.min(minY, day.dailyDelta);
        maxY = math.max(maxY, day.dailyDelta);
      }
      if (guideValue != null) maxY = math.max(maxY, guideValue!);
    }
    if ((maxY - minY).abs() < 0.0001) maxY = minY + 1;
    final span = maxY - minY;
    return _ChartScale(
      minY: minY < 0 ? minY - span * 0.08 : 0,
      maxY: maxY + span * 0.2,
      plot: plot,
    );
  }

  void _drawGrid(Canvas canvas, Rect plot, _ChartScale scale) {
    final grid = Paint()
      ..color = const Color(0xFFF3F4F6)
      ..strokeWidth = 1;
    const ticks = 4;
    for (var i = 0; i <= ticks; i++) {
      final t = i / ticks;
      final value = scale.maxY - (scale.maxY - scale.minY) * t;
      final y = scale.y(value);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      if (i == ticks) continue;
      final label = TextPainter(
        text: TextSpan(
          text: _compact(value),
          style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 10),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: _plotLeft - 6);
      label.paint(
        canvas,
        Offset(_plotLeft - label.width - 6, y - label.height / 2),
      );
    }
  }

  void _drawGuide(Canvas canvas, Rect plot, _ChartScale scale, double value) {
    final y = scale.y(value);
    final paint = Paint()
      ..color = const Color(0xFFEA580C)
      ..strokeWidth = 1.4;
    const dash = 5.0;
    const gap = 4.0;
    var x = plot.left;
    while (x < plot.right) {
      final next = math.min(x + dash, plot.right);
      canvas.drawLine(Offset(x, y), Offset(next, y), paint);
      x += dash + gap;
    }
    final caption = mode == GoalChartMode.histogram ? 'daily' : 'goal';
    final label = TextPainter(
      text: TextSpan(
        text: caption,
        style: const TextStyle(
          color: Color(0xFFEA580C),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(plot.right - label.width, y - label.height - 2));
  }

  void _drawBars(Canvas canvas, Rect plot, _ChartScale scale) {
    final spanDays = math.max(1, visibleEnd.difference(visibleStart).inDays.abs());
    final barWidth = ((plot.width / (spanDays + 1)) * 0.72).clamp(6.0, 22.0);
    final zeroY = scale.y(0);

    for (final day in data) {
      final x = _chartX(day.date, visibleStart, visibleEnd, plot.width);
      final y = scale.y(day.dailyDelta);
      final top = math.min(y, zeroY);
      final height = math.max(2.0, (y - zeroY).abs());
      final selected = _sameDay(day.date, selectedDate);
      final peak = _sameDay(day.date, peakDate);
      final color = _barColor(day, peak);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - barWidth / 2, top, barWidth, height),
          const Radius.circular(3),
        ),
        Paint()..color = color,
      );
      if (selected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - barWidth / 2, top, barWidth, height),
            const Radius.circular(3),
          ),
          Paint()
            ..color = const Color(0xFF111827)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
      if (peak || selected) {
        _paintLabel(
          canvas,
          _compact(day.dailyDelta.abs()),
          Offset(x, top - 2),
          color: peak ? const Color(0xFFB91C1C) : const Color(0xFF374151),
        );
      }
    }
  }

  Color _barColor(GoalDayProgress day, bool peak) {
    if (spending) {
      if (peak) return const Color(0xFFB91C1C);
      if (guideValue != null && day.dailyDelta > guideValue! + 0.004) {
        return const Color(0xFFEA580C);
      }
      return const Color(0xFFFCA5A5);
    }
    if (day.dailyDelta < 0) return const Color(0xFFDC2626);
    if (peak) return const Color(0xFF14532D);
    return AppConstants.primaryColor.withValues(alpha: 0.8);
  }

  void _drawLine(Canvas canvas, Rect plot, _ChartScale scale) {
    final path = Path();
    final fill = Path();
    for (var i = 0; i < data.length; i++) {
      final day = data[i];
      final point = Offset(
        _chartX(day.date, visibleStart, visibleEnd, plot.width),
        scale.y(day.progress),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
        fill.moveTo(point.dx, plot.bottom);
        fill.lineTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
        fill.lineTo(point.dx, point.dy);
      }
    }
    fill.lineTo(
      _chartX(data.last.date, visibleStart, visibleEnd, plot.width),
      plot.bottom,
    );
    fill.close();
    canvas.drawPath(
      fill,
      Paint()..color = AppConstants.primaryColor.withValues(alpha: 0.12),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppConstants.primaryColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    for (final day in data) {
      final point = Offset(
        _chartX(day.date, visibleStart, visibleEnd, plot.width),
        scale.y(day.progress),
      );
      final peak = _sameDay(day.date, peakDate);
      final selected = _sameDay(day.date, selectedDate);
      if (!peak && !selected && data.length > 12) continue;
      canvas.drawCircle(point, peak || selected ? 5.5 : 3.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        point,
        peak || selected ? 4 : 2.5,
        Paint()..color = peak ? const Color(0xFFB91C1C) : AppConstants.primaryColor,
      );
      if (peak || selected) {
        _paintLabel(
          canvas,
          _compact(day.progress),
          point.translate(0, -8),
          color: peak ? const Color(0xFFB91C1C) : const Color(0xFF374151),
        );
      }
    }
  }

  void _drawXLabels(Canvas canvas, Rect plot, Size size) {
    final labels = <GoalDayProgress>[];
    void add(GoalDayProgress day) {
      if (labels.every((item) => !_sameDay(item.date, day.date))) labels.add(day);
    }

    add(data.first);
    if (data.length > 1) add(data.last);
    for (final day in data) {
      if (_sameDay(day.date, peakDate) || _sameDay(day.date, selectedDate)) add(day);
    }

    final span = visibleEnd.difference(visibleStart).inDays.abs();
    if (span <= 10) {
      for (final day in data) {
        add(day);
      }
    }

    for (final day in labels) {
      final x = _chartX(day.date, visibleStart, visibleEnd, plot.width);
      final peak = _sameDay(day.date, peakDate);
      final text = span <= 10
          ? DateFormat('d').format(day.date)
          : DateFormat('MMM d').format(day.date);
      _paintLabel(
        canvas,
        text,
        Offset(x, size.height - 4),
        color: peak ? const Color(0xFFB91C1C) : const Color(0xFF9CA3AF),
        bold: peak,
      );
    }
  }

  void _paintLabel(
    Canvas canvas,
    String text,
    Offset anchor, {
    required Color color,
    bool bold = true,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    final dx = anchor.dx - painter.width / 2;
    final dy = anchor.dy - painter.height;
    painter.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(covariant _GoalChartPainter oldDelegate) {
    return oldDelegate.mode != mode ||
        oldDelegate.data.length != data.length ||
        oldDelegate.selectedDate != selectedDate ||
        oldDelegate.peakDate != peakDate ||
        oldDelegate.visibleStart != visibleStart ||
        oldDelegate.visibleEnd != visibleEnd ||
        oldDelegate.guideValue != guideValue;
  }
}

class _ChartScale {
  final double minY;
  final double maxY;
  final Rect plot;

  const _ChartScale({
    required this.minY,
    required this.maxY,
    required this.plot,
  });

  double y(double value) {
    final span = maxY - minY;
    final t = span == 0 ? 0.0 : ((value - minY) / span).clamp(0.0, 1.0);
    return plot.bottom - t * plot.height;
  }
}
