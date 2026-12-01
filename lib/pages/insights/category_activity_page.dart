import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/pages/history/day_delta_tagging_sheet.dart';
import 'package:money_traker/pages/insights/insights_period.dart';
import 'package:money_traker/pages/widgets/obscurable_amount.dart';
import 'package:money_traker/store/money_storage.dart';

const _cardBorder = Color(0xFFE6E8EC);

class CategoryActivityPage extends StatefulWidget {
  final String categoryName;
  final bool income;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final String periodLabel;
  final Color accent;
  final bool showAmounts;
  final List<InsightsCategoryDay> initialDays;
  final double initialPeriodTotal;

  const CategoryActivityPage({
    super.key,
    required this.categoryName,
    required this.income,
    required this.rangeStart,
    required this.rangeEnd,
    required this.periodLabel,
    required this.accent,
    required this.showAmounts,
    required this.initialDays,
    required this.initialPeriodTotal,
  });

  @override
  State<CategoryActivityPage> createState() => _CategoryActivityPageState();
}

class _CategoryActivityPageState extends State<CategoryActivityPage> {
  final MoneyStorage _storage = MoneyStorage();
  final NumberFormat _money = NumberFormat('#,##0.00');

  late List<InsightsCategoryDay> _days;
  late double _periodTotal;
  bool _loading = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _days = widget.initialDays;
    _periodTotal = widget.initialPeriodTotal;
  }

  bool get _isOthers => widget.categoryName.trim() == 'Others';

  double get _categoryTotal => _days.fold(0.0, (sum, day) => sum + day.amount);

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final db = await _storage.database;
      final snapshot = await loadInsightsPeriod(
        db,
        start: widget.rangeStart,
        end: widget.rangeEnd,
      );
      if (!mounted) return;
      setState(() {
        _days = snapshot.daysFor(
          name: widget.categoryName,
          income: widget.income,
        );
        _periodTotal = widget.income
            ? snapshot.incomeTotal
            : snapshot.expenseTotal;
        _loading = false;
        _changed = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Couldn\'t refresh this category.';
      });
    }
  }

  Future<void> _openDay(InsightsCategoryDay day) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DayDeltaTaggingSheet(
        dayId: day.dayId,
        delta: day.sheetDelta,
        entryDate: day.date,
        showAmounts: widget.showAmounts,
        autoBalance: day.autoBalance,
      ),
    );
    if (!mounted) return;
    setState(() => _changed = true);
    await _reload();
  }

  void _close() => Navigator.of(context).pop(_changed);

  String _titleFor(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return DateFormat('EEEE').format(day);
  }

  String _subtitleFor(InsightsCategoryDay day) {
    final date = day.date;
    final month = date.year == DateTime.now().year
        ? DateFormat('d MMM').format(date)
        : DateFormat('d MMM yyyy').format(date);
    final time = DateFormat('HH:mm').format(date);
    final note = day.note;
    if (note == null) return '$month · $time';
    return '$month · $time · $note';
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final total = _categoryTotal;
    final countLabel = days.length == 1 ? '1 day' : '${days.length} days';
    final share = shareLabel(total, _periodTotal);
    final ofWhat = widget.income ? 'income' : 'expenses';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _close();
      },
      child: Scaffold(
        backgroundColor: AppConstants.backgroundColor,
        appBar: AppBar(
          backgroundColor: AppConstants.backgroundColor,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          foregroundColor: AppConstants.textPrimary,
          leading: BackButton(onPressed: _close),
          title: Text(
            widget.categoryName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: RefreshIndicator(
          color: widget.accent,
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              if (_loading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(99)),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      color: widget.accent,
                      backgroundColor: const Color(0xFFE5E7EB),
                    ),
                  ),
                ),
              _SummaryCard(
                accent: widget.accent,
                income: widget.income,
                periodLabel: widget.periodLabel,
                amount: _money.format(total),
                showAmounts: widget.showAmounts,
                detail: widget.showAmounts
                    ? '$countLabel · $share of $ofWhat'
                    : countLabel,
                footnote: _isOthers
                    ? 'Includes money that has not been tagged yet.'
                    : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFC62828),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                'Activity',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              if (days.isEmpty)
                _empty(context)
              else
                for (final day in days) ...[
                  _DayCard(
                    day: day,
                    title: _titleFor(day.date),
                    subtitle: _subtitleFor(day),
                    amount: _money.format(day.amount),
                    share: shareLabel(day.amount, total),
                    accent: widget.accent,
                    showAmounts: widget.showAmounts,
                    onTap: () => _openDay(day),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
      decoration: BoxDecoration(
        color: AppConstants.surfaceColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _cardBorder),
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: widget.accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.event_busy_outlined,
              color: widget.accent,
              size: 30,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'No days in this category',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Nothing in ${widget.categoryName} for this period.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final Color accent;
  final bool income;
  final String periodLabel;
  final String amount;
  final bool showAmounts;
  final String detail;
  final String? footnote;

  const _SummaryCard({
    required this.accent,
    required this.income,
    required this.periodLabel,
    required this.amount,
    required this.showAmounts,
    required this.detail,
    required this.footnote,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 4, color: accent),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    income
                        ? Icons.call_received_rounded
                        : Icons.call_made_rounded,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        income ? 'Income' : 'Expenses',
                        style: TextStyle(
                          color: accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        periodLabel,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      ObscurableAmount(
                        amount: amount,
                        visible: showAmounts,
                        style: const TextStyle(
                          color: AppConstants.textPrimary,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: const TextStyle(
                          color: AppConstants.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (footnote != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          footnote!,
                          style: const TextStyle(
                            color: AppConstants.textTertiary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  final InsightsCategoryDay day;
  final String title;
  final String subtitle;
  final String amount;
  final String share;
  final Color accent;
  final bool showAmounts;
  final VoidCallback onTap;

  const _DayCard({
    required this.day,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.share,
    required this.accent,
    required this.showAmounts,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: _cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '${day.date.day}',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppConstants.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppConstants.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    ObscurableAmount(
                      amount: amount,
                      visible: showAmounts,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: AppConstants.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    ObscurableAmount(
                      amount: share,
                      visible: showAmounts,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: AppConstants.textTertiary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppConstants.textTertiary,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
