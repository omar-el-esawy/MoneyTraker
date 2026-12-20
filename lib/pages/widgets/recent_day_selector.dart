import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Horizontal strip of recent days plus a calendar, matching add and subtract.
class RecentDaySelector extends StatefulWidget {
  final DateTime selectedDate;
  final Color accent;
  final ValueChanged<DateTime> onSelected;
  final bool arabic;

  const RecentDaySelector({
    super.key,
    required this.selectedDate,
    required this.accent,
    required this.onSelected,
    this.arabic = false,
  });

  @override
  State<RecentDaySelector> createState() => _RecentDaySelectorState();
}

class _RecentDaySelectorState extends State<RecentDaySelector> {
  static const int _visibleDayCount = 31;
  static const double _itemExtent = 68;

  final ScrollController _dateController = ScrollController();
  late final List<DateTime> _recentDays;
  late final DateTime _today;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _recentDays = List.generate(
      _visibleDayCount,
      (index) => _today.subtract(Duration(days: _visibleDayCount - index - 1)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
  }

  @override
  void didUpdateWidget(RecentDaySelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isSameDay(oldWidget.selectedDate, widget.selectedDate)) {
      _scrollToSelected(animate: true);
    }
  }

  @override
  void dispose() {
    _dateController.dispose();
    super.dispose();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dateLabel(DateTime date) {
    final formatted = DateFormat('MMM d').format(date);
    if (_isSameDay(date, _today)) {
      return widget.arabic ? 'النهارده، $formatted' : 'Today, $formatted';
    }
    if (_isSameDay(date, _today.subtract(const Duration(days: 1)))) {
      return widget.arabic ? 'امبارح، $formatted' : 'Yesterday, $formatted';
    }
    return DateFormat('EEEE, MMM d').format(date);
  }

  void _scrollToSelected({bool animate = false}) {
    if (!_dateController.hasClients) return;
    final index = _recentDays.indexWhere(
      (day) => _isSameDay(day, widget.selectedDate),
    );
    if (index < 0) return;
    final target = (index * _itemExtent).clamp(
      0.0,
      _dateController.position.maxScrollExtent,
    );
    if (animate) {
      _dateController.animateTo(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    } else {
      _dateController.jumpTo(target);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: widget.selectedDate,
      firstDate: DateTime(_today.year - 3),
      lastDate: _today,
    );
    if (picked == null) return;
    widget.onSelected(DateTime(picked.year, picked.month, picked.day));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = widget.accent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.arabic ? 'اليوم' : 'When?',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _dateLabel(widget.selectedDate),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: widget.arabic
                  ? 'اختار من التقويم'
                  : 'Choose from calendar',
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_month_outlined),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 76,
          child: ListView.separated(
            controller: _dateController,
            scrollDirection: Axis.horizontal,
            itemCount: _recentDays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final day = _recentDays[index];
              final selected = _isSameDay(day, widget.selectedDate);
              final isToday = _isSameDay(day, _today);
              return Semantics(
                selected: selected,
                label: DateFormat('EEEE, MMMM d').format(day),
                child: InkWell(
                  onTap: () => widget.onSelected(day),
                  borderRadius: BorderRadius.circular(16),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 60,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: selected ? accent : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected
                            ? accent
                            : colors.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isToday
                              ? (widget.arabic ? 'اليوم' : 'TODAY')
                              : DateFormat('EEE').format(day).toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: selected
                                ? Colors.white
                                : colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                            fontSize: isToday ? 9 : null,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${day.day}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: selected ? Colors.white : colors.onSurface,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
